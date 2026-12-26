//! 80-bin Kaldi log-mel filterbank at 16 kHz (identical recipe to Tilawa's listener and to
//! `quran-asr-small`): 25 ms povey window, 10 ms shift, per-frame DC removal, 0.97
//! pre-emphasis, 512-point FFT, 80 triangular mel bins 20 Hz – 7600 Hz, log floored at the
//! `f32` epsilon, no dither, samples in `[-1, 1]`.
//!
//! The streaming [`Fbank`] (snip-edges, as the listener is trained) never allocates after
//! construction except for the caller-owned output vector.

use std::f64::consts::PI as PI64;
use std::sync::OnceLock;

/// Input sample rate.
pub const SAMPLE_RATE: usize = 16_000;
/// Mel bins per frame.
pub const NUM_BINS: usize = 80;
/// Window length in samples (25 ms).
pub const WIN: usize = 400;
/// Hop in samples (10 ms).
pub const HOP: usize = 160;
const NFFT: usize = 512;
const HALF: usize = NFFT / 2;
const EPS: f64 = 1.192_092_895_507_812_5e-7;

/// Offline (`snip_edges = false`) frame count for `num_samples` samples (matches `fbank.ts::numFrames`).
#[must_use]
pub fn num_frames(num_samples: usize) -> usize {
    (num_samples + HOP / 2) / HOP
}

fn mel(hz: f64) -> f64 {
    1127.0 * (1.0 + hz / 700.0).ln()
}

/// Shared immutable DSP tables (computed once process-wide via `OnceLock`, zero per-call allocs).
#[derive(Debug)]
struct Tables {
    window: [f32; WIN],
    bitrev: [u16; NFFT],
    cos: [f64; HALF],
    sin: [f64; HALF],
    /// Per mel bin `(first_fft_bin, weights_start, weights_len)`.
    banks: [(u16, u32, u16); NUM_BINS],
    weights: Vec<f32>,
}

static SHARED_TABLES: OnceLock<Tables> = OnceLock::new();

impl Tables {
    fn shared() -> &'static Self {
        SHARED_TABLES.get_or_init(Self::new)
    }

    fn new() -> Self {
        let mut window = [0.0f32; WIN];
        for (i, w) in window.iter_mut().enumerate() {
            let v = 0.5 - 0.5 * (2.0 * PI64 * i as f64 / (WIN - 1) as f64).cos();
            *w = v.powf(0.85) as f32;
        }
        let mut bitrev = [0u16; NFFT];
        for (i, rev) in bitrev.iter_mut().enumerate() {
            let mut r = 0u16;
            let mut x = i;
            let mut b = 1usize;
            while b < NFFT {
                r = (r << 1) | (x & 1) as u16;
                x >>= 1;
                b <<= 1;
            }
            *rev = r;
        }
        let mut cos = [0.0f64; HALF];
        let mut sin = [0.0f64; HALF];
        for k in 0..HALF {
            let angle = -2.0 * PI64 * k as f64 / NFFT as f64;
            cos[k] = angle.cos();
            sin[k] = angle.sin();
        }
        let lo = mel(20.0);
        let hi = mel(SAMPLE_RATE as f64 / 2.0 - 400.0);
        let step = (hi - lo) / (NUM_BINS + 1) as f64;
        let mut banks = [(0u16, 0u32, 0u16); NUM_BINS];
        let mut weights = Vec::with_capacity(512);
        for (m, bank) in banks.iter_mut().enumerate() {
            let (l, c, r) = (
                lo + m as f64 * step,
                lo + (m + 1) as f64 * step,
                lo + (m + 2) as f64 * step,
            );
            let mut first: Option<usize> = None;
            let w0 = weights.len();
            for k in 0..HALF {
                let f = mel(k as f64 * SAMPLE_RATE as f64 / NFFT as f64);
                let v = ((f - l) / (c - l)).min((r - f) / (r - c));
                if v > 0.0 {
                    first.get_or_insert(k);
                    weights.push(v as f32);
                }
            }
            let len = weights.len() - w0;
            *bank = (
                u16::try_from(first.unwrap_or(0)).unwrap_or(0),
                u32::try_from(w0).unwrap_or(0),
                u16::try_from(len).unwrap_or(0),
            );
        }
        Self {
            window,
            bitrev,
            cos,
            sin,
            banks,
            weights,
        }
    }
}

/// Reusable frame extractor holding stack scratch buffers (zero heap allocations).
#[derive(Debug)]
struct FrameDsp {
    tables: &'static Tables,
    frame_buf: [f32; WIN],
    re: [f64; NFFT],
    im: [f64; NFFT],
    power: [f64; HALF],
}

impl FrameDsp {
    fn new() -> Self {
        Self {
            tables: Tables::shared(),
            frame_buf: [0.0; WIN],
            re: [0.0; NFFT],
            im: [0.0; NFFT],
            power: [0.0; HALF],
        }
    }

    fn fft(&mut self) {
        let t = self.tables;
        let (re, im) = (&mut self.re, &mut self.im);
        for (i, &rev) in t.bitrev.iter().enumerate() {
            let j = usize::from(rev);
            if i < j {
                re.swap(i, j);
                im.swap(i, j);
            }
        }
        let mut len = 2;
        while len <= NFFT {
            let half = len >> 1;
            let stride = NFFT / len;
            for k in 0..half {
                let (wr, wi) = (t.cos[k * stride], t.sin[k * stride]);
                let mut a = k;
                while a < NFFT {
                    let b = a + half;
                    let xr = re[b] * wr - im[b] * wi;
                    let xi = re[b] * wi + im[b] * wr;
                    re[b] = re[a] - xr;
                    im[b] = im[a] - xi;
                    re[a] += xr;
                    im[a] += xi;
                    a += len;
                }
            }
            len <<= 1;
        }
    }

    /// Computes one log-mel frame from exactly [`WIN`] samples.
    ///
    /// Matches `secondLook/fbank.ts::writeFrame` to float32 rounding: `f32` DC removal &
    /// backwards pre-emphasis followed by `f64` FFT, power spectrum, mel sum, and `ln(max(e, EPS))`.
    fn frame(&mut self, samples: &[f32], out: &mut [f32]) {
        let mut sum = 0.0f64;
        for (dst, &sample) in self.frame_buf.iter_mut().zip(samples.iter().take(WIN)) {
            *dst = sample;
            sum += f64::from(sample);
        }
        let mean = sum / WIN as f64;
        for v in &mut self.frame_buf {
            *v = (f64::from(*v) - mean) as f32;
        }
        for i in (1..WIN).rev() {
            self.frame_buf[i] =
                (f64::from(self.frame_buf[i]) - 0.97 * f64::from(self.frame_buf[i - 1])) as f32;
        }
        self.frame_buf[0] = (f64::from(self.frame_buf[0]) * (1.0 - 0.97)) as f32;

        let win = &self.tables.window;
        for ((dst, &sample), &w) in self
            .re
            .iter_mut()
            .zip(self.frame_buf.iter())
            .zip(win.iter())
        {
            *dst = f64::from(sample) * f64::from(w);
        }
        self.re[WIN..NFFT].fill(0.0);
        self.im.fill(0.0);
        self.fft();
        for k in 0..HALF {
            let r = self.re[k];
            let im = self.im[k];
            self.power[k] = r * r + im * im;
        }
        for (m, o) in out.iter_mut().enumerate().take(NUM_BINS) {
            let (first, w0, len) = self.tables.banks[m];
            let (first, w0, len) = (usize::from(first), w0 as usize, usize::from(len));
            let mut e = 0.0f64;
            for (&w, &p) in self.tables.weights[w0..w0 + len]
                .iter()
                .zip(self.power[first..first + len].iter())
            {
                e += f64::from(w) * p;
            }
            *o = e.max(EPS).ln() as f32;
        }
    }
}

/// Streaming (snip-edges) fbank: push PCM, receive every newly complete 80-dim frame.
#[derive(Debug)]
pub struct Fbank {
    dsp: FrameDsp,
    pending: Vec<f32>,
}

impl Default for Fbank {
    fn default() -> Self {
        Self::new()
    }
}

impl Fbank {
    /// Creates a fresh extractor.
    #[must_use]
    pub fn new() -> Self {
        Self {
            dsp: FrameDsp::new(),
            pending: Vec::with_capacity(WIN * 4),
        }
    }

    /// Drops buffered partial-frame samples (used when the VAD gate reopens after a pause).
    pub fn reset(&mut self) {
        self.pending.clear();
    }

    /// Appends `[-1, 1]` samples; completed frames (80 floats each) are appended to `out`.
    /// Returns the number of frames produced.
    pub fn push(&mut self, samples: &[f32], out: &mut Vec<f32>) -> usize {
        self.pending.extend_from_slice(samples);
        let mut frames = 0;
        let mut off = 0;
        while off + WIN <= self.pending.len() {
            let start = out.len();
            out.resize(start + NUM_BINS, 0.0);
            let (dsp, pending) = (&mut self.dsp, &self.pending);
            dsp.frame(&pending[off..off + WIN], &mut out[start..]);
            frames += 1;
            off += HOP;
        }
        self.pending.drain(..off);
        frames
    }
}

/// Offline fbank for a whole slice. `snip_edges = false` centres frames and reflects the
/// signal at both ends (as `quran-asr-small` expects); `true` matches the streaming listener.
#[must_use]
pub fn compute_offline(samples: &[f32], snip_edges: bool) -> Vec<f32> {
    let n = samples.len();
    if n == 0 {
        return Vec::new();
    }
    let mut dsp = FrameDsp::new();
    let frames = if snip_edges {
        if n < WIN { 0 } else { 1 + (n - WIN) / HOP }
    } else {
        num_frames(n)
    };
    let mut out = vec![0.0f32; frames * NUM_BINS];
    let mut buf = [0.0f32; WIN];
    let ni = n as isize;
    for f in 0..frames {
        let start = if snip_edges {
            (f * HOP) as isize
        } else {
            (f * HOP) as isize + (HOP / 2) as isize - (WIN / 2) as isize
        };
        let out_slice = &mut out[f * NUM_BINS..(f + 1) * NUM_BINS];
        // Fast path: interior frame requires zero boundary reflection or copy.
        if start >= 0 && (start as usize) + WIN <= n {
            let s = start as usize;
            dsp.frame(&samples[s..s + WIN], out_slice);
        } else {
            for (i, b) in buf.iter_mut().enumerate() {
                let mut idx = start + i as isize;
                if idx < 0 {
                    idx = -idx - 1;
                }
                if idx >= ni {
                    idx = 2 * ni - 1 - idx;
                }
                if idx < 0 {
                    idx = 0;
                }
                if idx > ni - 1 {
                    idx = ni - 1;
                }
                *b = usize::try_from(idx)
                    .ok()
                    .and_then(|k| samples.get(k))
                    .copied()
                    .unwrap_or(0.0);
            }
            dsp.frame(&buf, out_slice);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f32::consts::PI;

    fn sine(hz: f32, secs: f32) -> Vec<f32> {
        (0..(SAMPLE_RATE as f32 * secs) as usize)
            .map(|i| 0.5 * (2.0 * PI * hz * i as f32 / SAMPLE_RATE as f32).sin())
            .collect()
    }

    #[test]
    fn frame_count_matches_snip_edges() {
        let s = sine(440.0, 1.0);
        let mut fb = Fbank::new();
        let mut out = Vec::new();
        let n = fb.push(&s, &mut out);
        assert_eq!(n, 1 + (16_000 - WIN) / HOP);
        assert_eq!(out.len(), n * NUM_BINS);
        assert_eq!(compute_offline(&s, true).len(), out.len());
        assert_eq!(compute_offline(&s, false).len() / NUM_BINS, 100);
    }

    #[test]
    fn chunking_does_not_change_features() {
        let s = sine(300.0, 0.7);
        let mut whole = Vec::new();
        Fbank::new().push(&s, &mut whole);
        let mut fb = Fbank::new();
        let mut parts = Vec::new();
        for c in s.chunks(333) {
            fb.push(c, &mut parts);
        }
        assert_eq!(whole.len(), parts.len());
        for (a, b) in whole.iter().zip(&parts) {
            assert!((a - b).abs() < 1e-4);
        }
    }

    #[test]
    fn tone_peaks_in_the_expected_mel_bin() {
        let s = sine(1000.0, 0.2);
        let f = compute_offline(&s, true);
        let frame = &f[..NUM_BINS];
        let (peak, _) = frame
            .iter()
            .enumerate()
            .max_by(|a, b| a.1.total_cmp(b.1))
            .expect("non-empty");
        // 1 kHz sits at mel ≈ 1000 → between 20 Hz (mel≈31) and 7600 Hz (mel≈2735).
        let expected = ((mel(1000.0) - mel(20.0)) / (mel(7600.0) - mel(20.0)) * 81.0) as usize;
        assert!(
            peak.abs_diff(expected.saturating_sub(1)) <= 2,
            "{peak} vs {expected}"
        );
        let silence = compute_offline(&vec![0.0; 4000], true);
        assert!(silence.iter().all(|v| (*v - EPS.ln() as f32).abs() < 1e-3));
    }

    /// Cross-checked against Tilawa's JavaScript `Fbank` (node) on a 440 Hz + 1.3 kHz signal.
    #[test]
    fn matches_tilawa_js_reference() {
        let s: Vec<f32> = (0..1600)
            .map(|i| {
                let t = i as f32 / 16_000.0;
                0.4 * (2.0 * PI * 440.0 * t).sin() + 0.2 * (2.0 * PI * 1300.0 * t).sin()
            })
            .collect();
        let f = compute_offline(&s, true);
        assert_eq!(f.len(), 8 * NUM_BINS);
        let frame0 = [(0, -11.0292), (20, -7.2941), (40, -10.9376), (79, -15.9424)];
        let frame2 = [(0, -10.0218), (20, -7.4333), (40, -10.9855), (79, -15.9424)];
        for (frame, table) in [(0usize, frame0), (2, frame2)] {
            for (bin, want) in table {
                let got = f[frame * NUM_BINS + bin];
                assert!(
                    (got - want).abs() < 0.05,
                    "frame {frame} bin {bin}: {got} vs {want}"
                );
            }
        }
    }
}
