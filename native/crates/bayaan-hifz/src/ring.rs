//! Fixed-capacity 16 kHz mono PCM ring buffer addressed by absolute sample index.
//!
//! Holds the last N seconds of raw `i16` audio (30 s = 960 KB) so the second-look judge can
//! slice a word's audio after the aligner decided about it, without extra copies on the hot
//! path.

/// Ring of `i16` samples with a monotonically increasing absolute write cursor.
#[derive(Debug)]
pub struct PcmRing {
    buf: Vec<i16>,
    written: u64,
}

impl PcmRing {
    /// Creates a ring that retains the most recent `capacity` samples (min 1).
    #[must_use]
    pub fn new(capacity: usize) -> Self {
        Self {
            buf: vec![0; capacity.max(1)],
            written: 0,
        }
    }

    /// Total samples ever pushed (absolute end index).
    #[must_use]
    pub fn written(&self) -> u64 {
        self.written
    }

    /// Absolute index of the oldest retained sample.
    #[must_use]
    pub fn oldest(&self) -> u64 {
        self.written.saturating_sub(self.buf.len() as u64)
    }

    /// Appends samples, overwriting the oldest when full.
    pub fn push(&mut self, samples: &[i16]) {
        let cap = self.buf.len();
        // Only the last `cap` samples can survive.
        let skip = samples.len().saturating_sub(cap);
        self.written += skip as u64;
        for &s in &samples[skip..] {
            let idx = (self.written % cap as u64) as usize;
            self.buf[idx] = s;
            self.written += 1;
        }
    }

    /// Copies `[start, end)` (absolute, clipped to what is retained) as `[-1, 1]` floats into
    /// `out` (cleared first). Returns the absolute start actually copied.
    pub fn copy_f32(&self, start: u64, end: u64, out: &mut Vec<f32>) -> u64 {
        out.clear();
        let start = start.max(self.oldest());
        let end = end.min(self.written);
        if end <= start {
            return start;
        }
        let cap = self.buf.len() as u64;
        out.reserve((end - start) as usize);
        for i in start..end {
            out.push(f32::from(self.buf[(i % cap) as usize]) / 32768.0);
        }
        start
    }

    /// Clears all history.
    pub fn clear(&mut self) {
        self.written = 0;
        self.buf.fill(0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_most_recent_samples() {
        let mut r = PcmRing::new(4);
        r.push(&[1, 2, 3]);
        assert_eq!((r.oldest(), r.written()), (0, 3));
        r.push(&[4, 5, 6]);
        assert_eq!((r.oldest(), r.written()), (2, 6));
        let mut out = Vec::new();
        let at = r.copy_f32(0, 100, &mut out);
        assert_eq!(at, 2);
        let ints: Vec<i32> = out.iter().map(|v| (v * 32768.0).round() as i32).collect();
        assert_eq!(ints, vec![3, 4, 5, 6]);
    }

    #[test]
    fn oversized_push_and_empty_ranges() {
        let mut r = PcmRing::new(3);
        r.push(&[1, 2, 3, 4, 5, 6, 7]);
        assert_eq!(r.written(), 7);
        let mut out = Vec::new();
        r.copy_f32(5, 7, &mut out);
        assert_eq!(out.len(), 2);
        r.copy_f32(10, 12, &mut out);
        assert!(out.is_empty());
        r.clear();
        assert_eq!(r.written(), 0);
    }
}
