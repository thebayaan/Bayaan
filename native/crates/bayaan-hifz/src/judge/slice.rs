//! Audio slicing and the padded look (`secondLook/slice.ts`).

use super::*;
use crate::constants::{CancelConstants, SecondJudgeConstants};
use crate::fbank::SAMPLE_RATE;

// ── Audio Slicing & Padded Look (`secondLook/slice.ts`) ─────────────────────

/// Follower word placement facts consumed by [`judge_slice`] (`slice.ts::SlicePlaces`).
pub trait SlicePlaces {
    /// Decoder `(from_frame, to_frame)` recorded for `(surah, ayah, word)` (0-based word).
    fn word_frames(&self, surah: u16, ayah: u16, word: u16) -> Option<(u32, u32)>;
    /// Audio time in seconds when the cursor first entered `(surah, ayah)`.
    fn ayah_entered_at(&self, surah: u16, ayah: u16) -> Option<f64>;
    /// Number of words in `(surah, ayah)`.
    fn word_count(&self, surah: u16, ayah: u16) -> usize;
}

/// Half-open audio sample range `[start, end)` at 16 kHz.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SampleRange {
    pub start: usize,
    pub end: usize,
}

/// Half-open log-mel frame range `[first, last)`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MelRange {
    pub first: usize,
    pub last: usize,
}

impl MelRange {
    /// Number of mel frames covered (`last - first`).
    #[must_use]
    pub fn frames(self) -> usize {
        self.last.saturating_sub(self.first)
    }
}

fn ayah_start(
    places: &dyn SlicePlaces,
    surah: u16,
    ayah: u16,
    cfg: &SecondJudgeConstants,
) -> Option<f64> {
    if let Some((from, _)) = places.word_frames(surah, ayah, 0) {
        return Some(f64::from(from) * MODEL_FRAME_SECONDS - cfg.tracker_lag_seconds);
    }
    places
        .ayah_entered_at(surah, ayah)
        .map(|entered| entered - cfg.cursor_lag_seconds)
}

fn slice_from(
    places: &dyn SlicePlaces,
    surah: u16,
    ayah: u16,
    cfg: &SecondJudgeConstants,
) -> Option<f64> {
    let first = ayah_start(places, surah, ayah, cfg);
    let count = if ayah > 1 {
        places.word_count(surah, ayah - 1)
    } else {
        0
    };
    let previous = if count > 0 {
        u16::try_from(count - 1)
            .ok()
            .and_then(|w| places.word_frames(surah, ayah - 1, w))
    } else {
        None
    };
    let after =
        previous.map(|(_, to)| f64::from(to) * MODEL_FRAME_SECONDS + cfg.after_previous_seconds);
    match (first, after) {
        (None, a) => a,
        (Some(f), None) => Some(f - cfg.no_previous_seconds),
        (Some(f), Some(a)) => Some(a.min(f - rule::CUT_SECONDS)),
    }
}

/// Computes the Pass-1 audio slice `[start, end)` in samples (`secondLook/slice.ts::judgeSlice`).
#[must_use]
pub fn judge_slice(
    places: &dyn SlicePlaces,
    surah: u16,
    ayah: u16,
    t: f64,
    heard: usize,
    cfg: &SecondJudgeConstants,
) -> SampleRange {
    let sr = SAMPLE_RATE as f64;
    let mut end_seconds = t + cfg.hold_seconds;
    if let Some(next) = ayah_start(places, surah, ayah.saturating_add(1), cfg)
        && next > 0.0
    {
        end_seconds = end_seconds.min(t.max(next + rule::TAIL_SECONDS));
    }
    let end = heard.min((end_seconds * sr).round().max(0.0) as usize);
    let max_slice = (f64::from(rule::SLICE_SECONDS) * sr).round() as usize;
    let mut start_i = end as i64 - max_slice as i64;
    if start_i < 0 {
        start_i = 0;
    }
    if let Some(here) = slice_from(places, surah, ayah, cfg) {
        let here_samples = (here * sr).round() as i64;
        if here_samples > start_i {
            start_i = here_samples;
        }
    }
    let min_samples = (cfg.min_slice_seconds * sr).round() as i64;
    if (end as i64) - start_i < min_samples {
        let fallback = (cfg.fallback_seconds * sr).round() as i64;
        start_i = (end as i64 - fallback).max(0);
    }
    SampleRange {
        start: usize::try_from(start_i.max(0)).unwrap_or(0),
        end,
    }
}

/// Computes the log-mel frame range `[first, last)` for sample range `[start, end)`
/// (`secondLook/slice.ts::melRange`).
#[must_use]
pub fn mel_range(start: usize, end: usize) -> MelRange {
    let first = (start as f64 / MEL_SHIFT as f64).round().max(0.0) as usize;
    let last_i = ((end as isize - WINDOW_AFTER_START as isize) as f64 / MEL_SHIFT as f64).floor()
        as isize
        + 1;
    let last = usize::try_from(last_i).unwrap_or(0).max(first);
    MelRange { first, last }
}

/// Seconds of the slice's start as the model's first frame sees it (`slice.ts::sliceStartSeconds`).
#[must_use]
pub fn slice_start_seconds(start: usize) -> f64 {
    (start as f64 / MEL_SHIFT as f64).round() * 0.01
}

/// Last sample the padded look may read (`slice.ts::heardAtHold`).
#[must_use]
pub fn heard_at_hold(t: f64, hold_seconds: f64) -> usize {
    ((t + hold_seconds) * SAMPLE_RATE as f64).round().max(0.0) as usize
}

/// Computes the Pass-2 padded-word sample cut `[word - 0.3s, word + 0.3s]` clipped to
/// `min(heard, limit)`, returning `None` when shorter than `min_cut_seconds`
/// (`secondLook/slice.ts::paddedRange`).
#[must_use]
pub fn padded_range(
    word_start_s: f64,
    word_end_s: f64,
    limit_samples: usize,
    heard_samples: usize,
    cancel: &CancelConstants,
) -> Option<SampleRange> {
    let sr = SAMPLE_RATE as f64;
    let start = ((word_start_s - cancel.margin_seconds) * sr)
        .floor()
        .max(0.0) as usize;
    let end_raw = ((word_end_s + cancel.margin_seconds) * sr).ceil().max(0.0) as usize;
    let end = end_raw.min(heard_samples).min(limit_samples);
    let min_samples = (cancel.min_cut_seconds * sr).round() as usize;
    if end <= start || (end - start) < min_samples {
        None
    } else {
        Some(SampleRange { start, end })
    }
}

/// Pads `silence_seconds` (1.0 s = 16,000 samples) of digital silence on each side of `cut`
/// (`secondLook/slice.ts::withSilence`).
#[must_use]
pub fn with_silence(cut: &[f32], silence_seconds: f64) -> Vec<f32> {
    let quiet = (silence_seconds * SAMPLE_RATE as f64).round().max(0.0) as usize;
    let mut out = vec![0.0f32; cut.len() + 2 * quiet];
    out[quiet..quiet + cut.len()].copy_from_slice(cut);
    out
}
