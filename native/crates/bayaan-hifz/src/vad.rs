//! Energy + spectral-shape voice activity detector on 20 ms frames (320 samples @ 16 kHz).
//!
//! Cheap enough to run on every audio callback of a $60 phone: one pass over the samples per
//! frame computing RMS energy, zero-crossing rate and a first-difference (high-pass) energy
//! ratio. An adaptive noise floor and onset/hangover counters give stable `Speech`/`Silence`
//! transitions. The engine uses the gate to skip ONNX inference during long pauses.

/// Samples per VAD frame (20 ms).
pub const FRAME: usize = 320;
/// Maximum noise-floor ceiling permitted during the 500 ms startup priming window so immediate
/// speech right after tapping Mic never poisons `noise_db` to voice level (e.g. `-18 dBFS`).
const PRIMING_NOISE_CEILING_DB: f32 = -44.0;
/// Hard ceiling on the adaptive noise floor so sustained speech or loud rooms can never
/// permanently lock out voice activity detection.
const MAX_NOISE_FLOOR_DB: f32 = -32.0;
/// Clearly audible non-hissy speech threshold (dBFS) that remains speech-like even when the
/// adaptive ambient noise floor has drifted high.
const CLEAR_SPEECH_DB: f32 = -36.0;
/// Frames (4 s) whose quietest one is taken as ambient even while the gate is open: recitation dips
/// between syllables, steady noise does not.
const AMBIENT_WINDOW_FRAMES: u32 = 200;
/// Frames at or below this dBFS come from a muted or not yet started microphone, not the room.
const DIGITAL_SILENCE_DB: f32 = -90.0;

/// Per-frame VAD output.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct VadFrame {
    /// Debounced speech decision (includes hangover).
    pub speech: bool,
    /// Normalised loudness in `0..=1` for the live waveform pill.
    pub level: f32,
    /// Estimated SNR over the adaptive noise floor in dB.
    pub snr_db: f32,
}

/// Tunables (defaults chosen for phone microphones at conversational distance).
#[derive(Debug, Clone, Copy)]
pub struct VadConfig {
    /// Speech must exceed the noise floor by this many dB.
    pub snr_threshold_db: f32,
    /// Absolute floor: frames below this dBFS are never speech.
    pub min_speech_db: f32,
    /// Consecutive speech-like frames required to open.
    pub onset_frames: u32,
    /// Consecutive non-speech frames required to close (hangover).
    pub hangover_frames: u32,
}

impl Default for VadConfig {
    fn default() -> Self {
        Self {
            snr_threshold_db: 9.0,
            min_speech_db: -52.0,
            onset_frames: 2,
            hangover_frames: 12,
        }
    }
}

/// Streaming VAD.
#[derive(Debug)]
pub struct Vad {
    cfg: VadConfig,
    frame: [i16; FRAME],
    filled: usize,
    noise_db: f32,
    speech: bool,
    run: u32,
    primed: u32,
    window_min_db: f32,
    window_frames: u32,
}

impl Default for Vad {
    fn default() -> Self {
        Self::new(VadConfig::default())
    }
}

impl Vad {
    /// Creates a VAD with the given configuration.
    #[must_use]
    pub fn new(cfg: VadConfig) -> Self {
        Self {
            cfg,
            frame: [0; FRAME],
            filled: 0,
            noise_db: -60.0,
            speech: false,
            run: 0,
            primed: 0,
            window_min_db: f32::INFINITY,
            window_frames: 0,
        }
    }

    /// Current debounced decision.
    #[must_use]
    pub fn is_speech(&self) -> bool {
        self.speech
    }

    /// Current noise floor estimate (dBFS).
    #[must_use]
    pub fn noise_floor_db(&self) -> f32 {
        self.noise_db
    }

    /// Resets all state (new session).
    pub fn reset(&mut self) {
        *self = Self::new(self.cfg);
    }

    /// Feeds PCM; `sink` is called once per completed 20 ms frame.
    pub fn process(&mut self, pcm: &[i16], mut sink: impl FnMut(VadFrame)) {
        let mut rest = pcm;
        while !rest.is_empty() {
            let take = (FRAME - self.filled).min(rest.len());
            self.frame[self.filled..self.filled + take].copy_from_slice(&rest[..take]);
            self.filled += take;
            rest = &rest[take..];
            if self.filled == FRAME {
                self.filled = 0;
                let f = self.analyse();
                sink(f);
            }
        }
    }

    fn analyse(&mut self) -> VadFrame {
        let n = FRAME as f32;
        let mut energy = 0.0f32;
        let mut diff_energy = 0.0f32;
        let mut zc = 0u32;
        let mut prev = f32::from(self.frame[0]) / 32768.0;
        for &s in &self.frame {
            let x = f32::from(s) / 32768.0;
            energy += x * x;
            let d = x - prev;
            diff_energy += d * d;
            if (x >= 0.0) != (prev >= 0.0) {
                zc += 1;
            }
            prev = x;
        }
        let rms = (energy / n).sqrt();
        let db = 20.0 * rms.max(1e-6).log10();
        let zcr = zc as f32 / n;
        // Fraction of energy in the "differentiated" signal: ≈ 0.5 for white hiss (4 max), ≪ 0.1 for
        // voiced speech whose energy sits below ~1.5 kHz.
        let hi_ratio = if energy > 1e-9 {
            diff_energy / (4.0 * energy)
        } else {
            0.0
        };
        let snr = db - self.noise_db;
        let hissy = zcr > 0.35 && hi_ratio > 0.35;
        let speechlike = !hissy
            && ((snr >= self.cfg.snr_threshold_db && db >= self.cfg.min_speech_db)
                || db >= CLEAR_SPEECH_DB);

        // Noise floor: fast fall, slow rise, frozen while speech is active, and capped during
        // startup priming so immediate speech right after tapping Mic never poisons `noise_db`.
        // Digital silence never seeds or lowers it.
        let audible = db > DIGITAL_SILENCE_DB;
        if audible && self.primed < 25 {
            let capped_db = db.min(PRIMING_NOISE_CEILING_DB);
            self.noise_db = if self.primed == 0 {
                capped_db
            } else {
                (self.noise_db.min(capped_db) * 0.5 + self.noise_db * 0.5)
                    .min(PRIMING_NOISE_CEILING_DB)
            };
            self.primed += 1;
        } else if audible && !self.speech && !speechlike {
            let rate = if db < self.noise_db { 0.2 } else { 0.01 };
            self.noise_db = (self.noise_db + (db - self.noise_db) * rate).min(MAX_NOISE_FLOOR_DB);
        }
        // Noise that opened the gate froze the floor above; this is what closes it again.
        self.window_min_db = self.window_min_db.min(db);
        self.window_frames += 1;
        if self.window_frames == AMBIENT_WINDOW_FRAMES {
            self.noise_db = self
                .noise_db
                .max(self.window_min_db.min(MAX_NOISE_FLOOR_DB));
            self.window_min_db = f32::INFINITY;
            self.window_frames = 0;
        }

        if speechlike {
            self.run = if self.run > 0 { self.run + 1 } else { 1 };
            if !self.speech && self.run >= self.cfg.onset_frames {
                self.speech = true;
            }
        } else {
            if self.speech {
                self.run = self.run.saturating_sub(1).min(self.cfg.hangover_frames);
                // `run` counts down remaining hangover once speech has stopped.
                if self.run == 0 {
                    self.speech = false;
                }
            } else {
                self.run = 0;
            }
            if self.speech && self.run == 0 {
                self.speech = false;
            }
        }
        if speechlike && self.speech {
            self.run = self.cfg.hangover_frames;
        }

        VadFrame {
            speech: self.speech,
            level: ((db + 60.0) / 50.0).clamp(0.0, 1.0),
            snr_db: snr,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tone(amp: f32, samples: usize, phase: usize) -> Vec<i16> {
        (0..samples)
            .map(|i| {
                let t = (i + phase) as f32 / 16_000.0;
                let v = amp * (2.0 * std::f32::consts::PI * 220.0 * t).sin()
                    + 0.3 * amp * (2.0 * std::f32::consts::PI * 660.0 * t).sin();
                (v * 32767.0) as i16
            })
            .collect()
    }

    fn noise(amp: f32, samples: usize) -> Vec<i16> {
        let mut x = 0x1234_5678u32;
        (0..samples)
            .map(|_| {
                x ^= x << 13;
                x ^= x >> 17;
                x ^= x << 5;
                (((x % 2000) as f32 / 1000.0 - 1.0) * amp * 32767.0) as i16
            })
            .collect()
    }

    fn run(v: &mut Vad, pcm: &[i16]) -> Vec<VadFrame> {
        let mut out = Vec::new();
        v.process(pcm, |f| out.push(f));
        out
    }

    #[test]
    fn silence_stays_silent_and_learns_floor() {
        let mut v = Vad::default();
        let frames = run(&mut v, &noise(0.002, 16_000));
        assert!(frames.iter().all(|f| !f.speech));
        assert!(v.noise_floor_db() < -45.0);
    }

    #[test]
    fn speech_opens_after_onset_and_closes_after_hangover() {
        let mut v = Vad::default();
        run(&mut v, &noise(0.002, 8_000));
        let speech = run(&mut v, &tone(0.2, 8_000, 0));
        assert!(!speech[0].speech, "needs onset frames");
        assert!(speech.iter().skip(3).all(|f| f.speech));
        assert!(speech.last().expect("frames").level > 0.5);
        let tail = run(&mut v, &noise(0.002, 16_000));
        let first_off = tail.iter().position(|f| !f.speech).expect("closes");
        assert!(first_off >= 8, "hangover keeps gate open: {first_off}");
        assert!(tail.iter().skip(first_off).all(|f| !f.speech));
    }

    #[test]
    fn white_hiss_is_not_speech() {
        let mut v = Vad::default();
        run(&mut v, &noise(0.001, 8_000));
        let frames = run(&mut v, &noise(0.15, 8_000));
        assert!(frames.iter().filter(|f| f.speech).count() < 3);
    }

    #[test]
    fn frames_assemble_across_odd_chunks() {
        let mut v = Vad::default();
        let pcm = noise(0.002, 1000);
        let mut count = 0;
        for c in pcm.chunks(77) {
            v.process(c, |_| count += 1);
        }
        assert_eq!(count, 1000 / FRAME);
    }

    #[test]
    fn immediate_loud_speech_at_sample_zero_triggers_within_two_frames_and_emits_windows() {
        // Regression test for real-device startup noise-floor poisoning:
        // reciting immediately at sample 0 (no preceding silence) MUST trigger speech within
        // 2 frames (40 ms) and emit Tilawa fbank windows instead of poisoning `noise_db`.
        let mut v = Vad::default();
        let onset = run(&mut v, &tone(0.2, FRAME * 2, 0));
        assert_eq!(onset.len(), 2);
        assert!(!onset[0].speech, "onset requires 2 consecutive frames");
        assert!(
            onset[1].speech,
            "immediate loud speech at sample 0 must trigger speech on frame 2 (40 ms)"
        );
        assert!(
            v.noise_floor_db() <= PRIMING_NOISE_CEILING_DB,
            "priming noise floor must remain <= {PRIMING_NOISE_CEILING_DB} dBFS, got {}",
            v.noise_floor_db()
        );

        let sustained = run(&mut v, &tone(0.2, 16_000, FRAME * 2));
        assert!(
            sustained.iter().all(|f| f.speech),
            "sustained speech after immediate onset must remain active"
        );

        // Verify the streaming frontend immediately opens the VAD gate and emits fbank windows.
        let mut frontend = crate::engine::AudioFrontend::new();
        let step = frontend.push_pcm(&tone(0.2, 16_000, 0));
        assert!(step.is_speech, "frontend must detect immediate speech");
        assert!(
            step.window_count >= 2,
            "immediate 1s speech must emit >= 2 Tilawa fbank windows, got {}",
            step.window_count
        );
        assert!(
            step.fbank_windows.iter().all(|x| x.is_finite()),
            "emitted fbank windows must be finite"
        );
    }

    // @ai-start
    /// A 120 Hz hum at `dbfs` RMS.
    fn hum(dbfs: f32, samples: usize) -> Vec<i16> {
        let amp = 10f32.powf(dbfs / 20.0) * std::f32::consts::SQRT_2;
        (0..samples)
            .map(|i| {
                let t = i as f32 / 16_000.0;
                (amp * (2.0 * std::f32::consts::PI * 120.0 * t).sin() * 32767.0) as i16
            })
            .collect()
    }

    #[test]
    fn steady_noise_that_starts_later_does_not_hold_the_gate_open() {
        let mut v = Vad::default();
        run(&mut v, &hum(-58.0, 16_000));
        run(&mut v, &tone(0.2, 32_000, 0));
        run(&mut v, &hum(-46.0, 20 * 16_000));
        assert!(!v.is_speech(), "floor {}", v.noise_floor_db());
    }

    #[test]
    fn digital_silence_at_start_does_not_sink_the_floor() {
        let mut v = Vad::default();
        run(&mut v, &vec![0; FRAME]);
        run(&mut v, &hum(-46.0, 20 * 16_000));
        assert!(!v.is_speech(), "floor {}", v.noise_floor_db());
    }

    #[test]
    fn quiet_recitation_with_short_gaps_stays_speech() {
        let mut v = Vad::default();
        run(&mut v, &hum(-62.0, 16_000));
        for _ in 0..50 {
            run(&mut v, &hum(-45.0, 4_800));
            assert!(v.is_speech(), "floor {}", v.noise_floor_db());
            run(&mut v, &hum(-62.0, 1_600));
        }
    }
    // @ai-end

    #[test]
    fn digital_silence_emits_zero_speech_and_zero_windows() {
        let mut v = Vad::default();
        let frames = run(&mut v, &vec![0i16; 16_000]);
        assert!(frames.iter().all(|f| !f.speech));

        let mut frontend = crate::engine::AudioFrontend::new();
        let step = frontend.push_pcm(&vec![0i16; 16_000]);
        assert!(!step.is_speech);
        assert_eq!(step.window_count, 0);
        assert!(step.fbank_windows.is_empty());
    }
}
