//! Streaming greedy CTC decoder for the Tilawa zipformer's `log_probs` output
//! (`[rows, 38]`, one row per 40 ms), a port of Tilawa's listener run-length logic.

use crate::tokens::{BLANK, VOCAB_SIZE};

/// Milliseconds covered by one model output row.
pub const FRAME_MS: u32 = 40;

/// A decoded phoneme run.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct DecodedToken {
    /// Model id (`1..=37`).
    pub id: u8,
    /// First output frame of the run.
    pub start_frame: u32,
    /// Last output frame of the run.
    pub end_frame: u32,
    /// Peak posterior of the run.
    pub conf: f32,
}

/// Stateful decoder carrying run state across model windows.
#[derive(Debug, Default)]
pub struct CtcDecoder {
    prev: u8,
    open: Option<DecodedToken>,
    carried: bool,
    frames: u32,
}

impl CtcDecoder {
    /// Creates a decoder at frame 0.
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// Output frames decoded so far.
    #[must_use]
    pub fn frames(&self) -> u32 {
        self.frames
    }

    /// Clears all state.
    pub fn reset(&mut self) {
        *self = Self::default();
    }

    /// Decodes `rows` rows of log-probabilities (row-major, `VOCAB_SIZE` wide). Closed runs
    /// are appended to `out`. A run open at the window end is emitted with that window and
    /// its continuation in the next window is treated as the same phoneme.
    pub fn push_window(&mut self, log_probs: &[f32], out: &mut Vec<DecodedToken>) {
        let rows = log_probs.len() / VOCAB_SIZE;
        for t in 0..rows {
            let row = &log_probs[t * VOCAB_SIZE..(t + 1) * VOCAB_SIZE];
            let mut best = 0usize;
            let mut best_v = f32::NEG_INFINITY;
            for (i, &v) in row.iter().enumerate() {
                if v > best_v {
                    best_v = v;
                    best = i;
                }
            }
            let id = u8::try_from(best).unwrap_or(BLANK);
            let p = best_v.exp();
            let frame = self.frames + t as u32;
            if id != BLANK && id == self.prev && self.open.is_some() {
                if let Some(open) = self.open.as_mut() {
                    open.end_frame = frame;
                    open.conf = open.conf.max(p);
                }
            } else if !(id != BLANK && id == self.prev && self.carried) {
                if let Some(done) = self.open.take() {
                    out.push(done);
                }
                self.open = (id != BLANK).then_some(DecodedToken {
                    id,
                    start_frame: frame,
                    end_frame: frame,
                    conf: p,
                });
                self.carried = false;
            }
            if id != self.prev {
                self.carried = false;
            }
            self.prev = id;
        }
        self.frames += rows as u32;
        if let Some(done) = self.open.take() {
            out.push(done);
            self.carried = true;
        }
    }

    /// Flushes any run still open (end of session).
    pub fn finish(&mut self, out: &mut Vec<DecodedToken>) {
        if let Some(done) = self.open.take() {
            out.push(done);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn row(id: usize, p: f32) -> Vec<f32> {
        let mut r = vec![(0.001f32 / 37.0).ln(); VOCAB_SIZE];
        r[id] = p.ln();
        r
    }

    #[test]
    fn collapses_repeats_and_blanks() {
        let mut d = CtcDecoder::new();
        let mut lp = Vec::new();
        for id in [0, 5, 5, 0, 5, 7, 7, 7, 0, 0] {
            lp.extend(row(id, 0.99));
        }
        let mut out = Vec::new();
        d.push_window(&lp, &mut out);
        let ids: Vec<u8> = out.iter().map(|t| t.id).collect();
        // 5 5 | blank | 5 → two 5s (blank separates), then 7.
        assert_eq!(ids, vec![5, 5, 7]);
        assert_eq!(out[0].start_frame, 1);
        assert_eq!(out[0].end_frame, 2);
        assert_eq!(out[2].end_frame, 7);
        assert!(out[0].conf > 0.9);
        assert_eq!(d.frames(), 10);
    }

    #[test]
    fn run_cut_by_window_end_continues_as_same_token() {
        let mut d = CtcDecoder::new();
        let mut out = Vec::new();
        let mut w1 = Vec::new();
        for id in [0, 9, 9] {
            w1.extend(row(id, 0.9));
        }
        d.push_window(&w1, &mut out);
        assert_eq!(out.len(), 1);
        let mut w2 = Vec::new();
        for id in [9, 9, 0, 12] {
            w2.extend(row(id, 0.9));
        }
        d.push_window(&w2, &mut out);
        let ids: Vec<u8> = out.iter().map(|t| t.id).collect();
        assert_eq!(
            ids,
            vec![9, 12],
            "continuation must not duplicate the phoneme"
        );
        d.finish(&mut out);
    }
}
