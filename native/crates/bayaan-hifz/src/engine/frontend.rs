//! The audio frontend: PCM ring, VAD, fbank and Tilawa window framing.

use super::*;

/// Tilawa `outputsFor(fbank_frames)` formula: exact output CTC frame count for `frames` fbank
/// frames through the 4x Zipformer subsampling stack.
#[must_use]
pub fn tilawa_output_frames(fbank_frames: usize) -> usize {
    if fbank_frames < 7 {
        0
    } else {
        ((fbank_frames - 7) / 2).div_ceil(2)
    }
}

/// Shared 16 kHz PCM -> VAD -> Kaldi fbank -> Tilawa `[1, 45, 80]` window frontend reused by
/// [`HifzPipeline`], [`crate::identify::AyahIdentifyEngine`], and [`crate::practice::PracticeEngine`].
#[derive(Debug)]
pub(crate) struct AudioFrontend {
    pub(crate) ring: PcmRing,
    vad: Vad,
    fbank: Fbank,
    feat_buf: Vec<f32>,
    /// Exact `ring` sample index of each 10 ms fbank frame currently in `feat_buf`.
    feat_frame_samples: Vec<u64>,
    /// Exact `ring` sample index that will be assigned to the next produced fbank frame.
    next_fbank_sample: u64,
    /// Exact `ring` sample index of each emitted Tilawa `[1, 45, 80]` window (8 CTC frames/window).
    ctc_window_start_samples: Vec<u64>,
    feat_consumed: usize,
    fbank_frames_total: usize,
    pub(super) windows_emitted: usize,
    pcm_scratch: Vec<f32>,
    silent_frames: u32,
    paused_by_vad: bool,
    last_level: f32,
    last_snr_db: f32,
}

pub(crate) struct FrontendStep {
    pub(crate) level: f32,
    pub(crate) is_speech: bool,
    pub(crate) snr_db: f32,
    pub(crate) fbank_windows: Vec<f32>,
    pub(crate) window_count: u32,
    pub(crate) triggered_pause: bool,
}

impl AudioFrontend {
    pub(crate) fn new() -> Self {
        Self {
            ring: PcmRing::new(SAMPLE_RATE * RING_SECONDS),
            vad: Vad::new(VadConfig::default()),
            fbank: Fbank::new(),
            feat_buf: Vec::with_capacity(TILAWA_WINDOW_FRAMES * 4 * NUM_BINS),
            feat_frame_samples: Vec::with_capacity(TILAWA_WINDOW_FRAMES * 4),
            next_fbank_sample: 0,
            ctc_window_start_samples: Vec::with_capacity(256),
            feat_consumed: 0,
            fbank_frames_total: 0,
            windows_emitted: 0,
            pcm_scratch: Vec::with_capacity(SAMPLE_RATE / 4),
            silent_frames: 0,
            paused_by_vad: true,
            last_level: 0.0,
            last_snr_db: 0.0,
        }
    }

    pub(crate) fn reset(&mut self) {
        self.ring.clear();
        self.vad.reset();
        self.fbank.reset();
        self.feat_buf.clear();
        self.feat_frame_samples.clear();
        self.next_fbank_sample = 0;
        self.ctc_window_start_samples.clear();
        self.feat_consumed = 0;
        self.fbank_frames_total = 0;
        self.windows_emitted = 0;
        self.silent_frames = 0;
        self.paused_by_vad = true;
        self.last_level = 0.0;
        self.last_snr_db = 0.0;
    }

    #[must_use]
    pub(crate) fn audio_clock_ms(&self) -> u64 {
        self.ring.written() * 1000 / SAMPLE_RATE as u64
    }

    /// Maps a CTC decoder output frame index to its true 16 kHz sample position in `self.ring`,
    /// preserving exact alignment across initial silence and VAD pauses. Falls back to linear
    /// `frame * 640` when CTC logits are fed synthetically without PCM windows.
    #[must_use]
    pub(crate) fn ctc_frame_to_sample(&self, frame: u32) -> u64 {
        let win = (frame / 8) as usize;
        let sub = u64::from(frame % 8);
        if let Some(&win_start) = self.ctc_window_start_samples.get(win) {
            win_start + sub * CTC_FRAME_SAMPLES
        } else if let Some(&last_start) = self.ctc_window_start_samples.last() {
            let last_win = self.ctc_window_start_samples.len() - 1;
            let extra_wins = win.saturating_sub(last_win) as u64;
            last_start + (extra_wins * 8 + sub) * CTC_FRAME_SAMPLES
        } else {
            u64::from(frame) * CTC_FRAME_SAMPLES
        }
    }

    /// Maps a CTC decoder output frame index to its true 40 ms audio-ring frame index.
    #[must_use]
    pub(crate) fn ctc_frame_to_audio_frame(&self, frame: u32) -> u32 {
        (self.ctc_frame_to_sample(frame) / CTC_FRAME_SAMPLES) as u32
    }

    /// Maps a CTC decoder output frame index to seconds in the audio-ring stream.
    #[must_use]
    pub(crate) fn ctc_frame_to_s(&self, frame: u32) -> f64 {
        self.ctc_frame_to_sample(frame) as f64 / SAMPLE_RATE as f64
    }

    pub(crate) fn push_pcm(&mut self, pcm: &[i16]) -> FrontendStep {
        let prev_written = self.ring.written();
        self.ring.push(pcm);

        let mut saw_speech = false;
        let mut triggered_pause = false;
        let mut level = self.last_level;
        let mut snr = self.last_snr_db;
        let mut silent_run = self.silent_frames;

        self.vad.process(pcm, |f| {
            level = f.level;
            snr = f.snr_db;
            if f.speech {
                saw_speech = true;
                silent_run = 0;
                triggered_pause = false;
            } else {
                silent_run = silent_run.saturating_add(1);
                if silent_run == PAUSE_SILENT_FRAMES {
                    triggered_pause = true;
                }
            }
        });
        self.last_level = level;
        self.last_snr_db = snr;
        self.silent_frames = silent_run;

        if saw_speech && self.paused_by_vad {
            self.paused_by_vad = false;
            self.fbank.reset();
            // Discard any stale unemitted `< 45` partial frames left over from before the 1.6 s
            // VAD pause so post-pause audio is never spliced to a pre-pause window.
            self.feat_buf.clear();
            self.feat_frame_samples.clear();
            self.feat_consumed = 0;
            let preroll_start = prev_written.saturating_sub(PREROLL_SAMPLES);
            self.next_fbank_sample = preroll_start;
            self.ring
                .copy_f32(preroll_start, self.ring.written(), &mut self.pcm_scratch);
            let produced = self.fbank.push(&self.pcm_scratch, &mut self.feat_buf);
            for _ in 0..produced {
                self.feat_frame_samples.push(self.next_fbank_sample);
                self.next_fbank_sample += HOP as u64;
            }
            self.fbank_frames_total = self.windows_emitted * TILAWA_SHIFT_FRAMES + produced;
        } else if !self.paused_by_vad {
            self.pcm_scratch.clear();
            self.pcm_scratch
                .extend(pcm.iter().map(|&s| f32::from(s) / 32768.0));
            let produced = self.fbank.push(&self.pcm_scratch, &mut self.feat_buf);
            for _ in 0..produced {
                self.feat_frame_samples.push(self.next_fbank_sample);
                self.next_fbank_sample += HOP as u64;
            }
            self.fbank_frames_total += produced;
        }

        let did_pause = triggered_pause && !self.paused_by_vad && !self.vad.is_speech();
        if did_pause {
            self.paused_by_vad = true;
        }

        let (fbank_windows, window_count) = self.drain_ready_windows();
        FrontendStep {
            level,
            is_speech: self.vad.is_speech(),
            snr_db: snr,
            fbank_windows,
            window_count,
            triggered_pause: did_pause,
        }
    }

    fn drain_ready_windows(&mut self) -> (Vec<f32>, u32) {
        let total_buffered = self.feat_buf.len() / NUM_BINS;
        let avail = total_buffered.saturating_sub(self.feat_consumed);
        if avail < TILAWA_WINDOW_FRAMES {
            return (Vec::new(), 0);
        }
        let win_floats = TILAWA_WINDOW_FRAMES * NUM_BINS;
        let mut out = Vec::new();
        let mut count = 0u32;
        while total_buffered - self.feat_consumed >= TILAWA_WINDOW_FRAMES {
            let start = self.feat_consumed * NUM_BINS;
            let win_sample = self
                .feat_frame_samples
                .get(self.feat_consumed)
                .copied()
                .unwrap_or(0);
            self.ctc_window_start_samples.push(win_sample);
            out.extend_from_slice(&self.feat_buf[start..start + win_floats]);
            self.feat_consumed += TILAWA_SHIFT_FRAMES;
            self.windows_emitted += 1;
            count += 1;
        }
        if self.feat_consumed > 4 * TILAWA_WINDOW_FRAMES {
            self.feat_buf.drain(..self.feat_consumed * NUM_BINS);
            let drop_samples = self.feat_consumed.min(self.feat_frame_samples.len());
            self.feat_frame_samples.drain(..drop_samples);
            self.feat_consumed = 0;
        }
        (out, count)
    }

    /// Drains any trailing padded Tilawa fbank windows at end-of-take (idempotent).
    pub(crate) fn drain_tail_windows(&mut self, ctc_frames_emitted: usize) -> (Vec<f32>, u32) {
        let target_out = tilawa_output_frames(self.fbank_frames_total);
        let covered = ctc_frames_emitted.max(self.windows_emitted * 8);
        if covered >= target_out {
            return (Vec::new(), 0);
        }
        let needed_windows = (target_out - covered).div_ceil(8);
        let mut out = Vec::with_capacity(needed_windows * TILAWA_WINDOW_FRAMES * NUM_BINS);
        let mut count = 0u32;
        for _ in 0..needed_windows {
            let total_buffered = self.feat_buf.len() / NUM_BINS;
            let have = total_buffered.saturating_sub(self.feat_consumed);
            if have < TILAWA_WINDOW_FRAMES {
                let pad_floats = (TILAWA_WINDOW_FRAMES - have) * NUM_BINS;
                self.feat_buf
                    .extend(std::iter::repeat_n(TILAWA_PAD_VALUE, pad_floats));
            }
            let win_sample = self
                .feat_frame_samples
                .get(self.feat_consumed)
                .copied()
                .or_else(|| {
                    self.ctc_window_start_samples
                        .last()
                        .map(|&s| s + (TILAWA_SHIFT_FRAMES * HOP) as u64)
                })
                .unwrap_or(0);
            self.ctc_window_start_samples.push(win_sample);
            let start = self.feat_consumed * NUM_BINS;
            out.extend_from_slice(&self.feat_buf[start..start + TILAWA_WINDOW_FRAMES * NUM_BINS]);
            self.feat_consumed += TILAWA_SHIFT_FRAMES;
            self.windows_emitted += 1;
            count += 1;
        }
        (out, count)
    }
}
