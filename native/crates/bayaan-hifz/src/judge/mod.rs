//! Second-look judge scoring for `quran-asr-small` (a 31-class letter CTC model: blank, 29
//! letters, word separator `▁`), ported directly from `origin/develop`
//! `services/recitation/secondLook/{ctc,judge,slice,corruptOutput}.ts` and `v1/insertSkip.ts`.
//!
//! The ONNX forward pass runs in Swift / Kotlin; everything else — corrupt-output guard,
//! log-prob normalisation, best-path CTC scoring + `word_span` backtracking inside ayah
//! context, mutashabih alternative scoring, Pass-1 `fits`/`wrong`/`absent`/`neither` verdict,
//! Pass-2 padded-word slicing (`[word - 0.3s, word + 0.3s]` + `1.0s` digital silence each side),
//! `inner_gap` cancel step (`<= -3.34`), and v1 `insertion_score` / `skip_gain` — runs here in
//! 100% pure Rust with `unsafe_code = "forbid"`. Failure of any part fails open (keeps the mark).

use crate::reference::JUDGE_ALPHABET;

mod align;
mod insert_skip;
mod slice;
#[cfg(test)]
mod tests;
mod verdict;

pub use align::*;
pub use insert_skip::*;
pub use slice::*;
pub use verdict::*;

/// Output classes of the judge model (`quran-asr-small`).
pub const VOCAB: usize = 31;
/// Word separator token id (`▁`).
pub const WORD: u8 = 30;
const BLANK: usize = 0;
const NONE: f64 = -1e30;
/// No real row of log-probabilities comes near this (`corruptOutput.ts::FLOOR`).
const CORRUPT_FLOOR: f32 = -1000.0;

/// Minimum Arabic letter count required for a Pass-2 padded look (`checkWord.ts::LEAST_LETTERS`).
pub const LEAST_LETTERS: usize = 3;
/// Maximum time (ms) a check may wait before failing open (`secondLook/config.ts::CHECK_TIMEOUT_MS`).
pub const CHECK_TIMEOUT_MS: u64 = 2_000;
/// Maximum Pass-1 slices allowed to queue (`secondLook/config.ts::CHECK_QUEUE_CAP`).
pub const CHECK_QUEUE_CAP: usize = 4;
/// End-of-take budget (ms) to settle in-flight `secondLook` checks before failing open
/// (`RecitationTrackingService.ts::V1_SETTLE_CHECKS_MS`).
pub const V1_SETTLE_CHECKS_MS: u64 = 3_000;
/// Cap on individual word marks emitted for a single skipped passage
/// (`v1/marks.ts`, `tilawa_contract_reference.json::max_skipped_words_marked_individually`).
pub const MAX_SKIPPED_WORDS_MARKED: usize = 20;
/// Minimum log-mel frames required by `quran-asr-small` (`secondLook/slice.ts::MIN_MEL_FRAMES`).
pub const MIN_MEL_FRAMES: usize = 16;
/// Duration of one model output frame in seconds (`secondLook/slice.ts::MODEL_FRAME_SECONDS`).
pub const MODEL_FRAME_SECONDS: f64 = 0.04;
/// Log-mel hop in samples (`secondLook/slice.ts::MEL_SHIFT`).
pub const MEL_SHIFT: usize = 160;
/// Samples a log-mel window extends past its grid point (`secondLook/slice.ts::WINDOW_AFTER_START`).
pub const WINDOW_AFTER_START: usize = 280;

/// Ayat where Tilawa's word segmentation splits one Uthmani word in two (`ayahLetters.ts::ENGINE_SPLITS`).
pub const ENGINE_SPLITS: [(u16, u16); 3] = [(15, 7), (27, 20), (36, 22)];

/// Returns `true` when `(surah, ayah)` is one of the 3 known segmentation-split ayahs.
#[must_use]
pub fn is_engine_split(surah: u16, ayah: u16) -> bool {
    ENGINE_SPLITS.contains(&(surah, ayah))
}

/// Judge thresholds (frozen on the bench in `secondLook/config.ts` & `followerConstants.npl.json`).
pub mod rule {
    /// The expected word fits when it scores at least minus this (`JUDGE.fit`).
    pub const FIT: f64 = 2.0;
    /// An alternative must itself score at least minus this (`JUDGE.altFit`).
    pub const ALT_FIT: f64 = 1.0;
    /// "Absent" must beat the expected word by this (`JUDGE.absentMargin`).
    pub const ABSENT_MARGIN: f64 = 10.0;
    /// An alternative must beat the expected word by this (`followerConstants.secondJudge.altMargin`).
    pub const ALT_MARGIN: f64 = 3.0;
    /// Words of left context (`JUDGE.leftWords`).
    pub const LEFT_WORDS: usize = 2;
    /// Words of right context (`JUDGE.rightWords`).
    pub const RIGHT_WORDS: usize = 0;
    /// Longest slice in seconds (`JUDGE.sliceSeconds`).
    pub const SLICE_SECONDS: f32 = 8.0;
    /// Slice cut lead before ayah's first word (`JUDGE.cutSeconds`).
    pub const CUT_SECONDS: f64 = 0.2;
    /// Slice tail after next ayah's first word (`JUDGE.tailSeconds`).
    pub const TAIL_SECONDS: f64 = 0.2;
    /// An ayah's first word must begin within this many frames of the slice start (`JUDGE.firstWithinFrames`).
    pub const FIRST_WITHIN_FRAMES: usize = 50;
    /// Cancel step: at or below this per-letter score the mark is kept without a padded look.
    pub const KEEP_FIRST_PER_LETTER: f64 = -6.0;
    /// Cancel step: padded look keeps the mark when an inner-letter spelling beats it by this.
    pub const KEEP_GAP: f64 = -3.34;
    /// Margin (s) around the word for the padded look.
    pub const MARGIN_SECONDS: f32 = 0.3;
    /// Digital silence (s) added each side of the padded look.
    pub const SILENCE_SECONDS: f32 = 1.0;
    /// Minimum padded look length in seconds.
    pub const MIN_CUT_SECONDS: f32 = 0.2;
}

/// The judge's verdict on one expected word (`wordMarks.ts::JudgeAnswer`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Answer {
    /// The expected word was said.
    Fits,
    /// Another (mutashabih alternative) word was said.
    Wrong,
    /// No word was said here.
    Absent,
    /// Neither (subject to the cancel step / Pass-2 padded look).
    Neither,
}

/// Judge-alphabet letter id (1-based) for an exact judge-alphabet letter char.
#[must_use]
pub fn letter_id(c: char) -> Option<u8> {
    JUDGE_ALPHABET
        .chars()
        .position(|a| a == c)
        .and_then(|i| u8::try_from(i + 1).ok())
}

/// Converts a judge-alphabet letter string into 1-based token IDs (`judge.ts::tokensOf`).
/// Returns `None` if any character is outside `JUDGE_ALPHABET`.
#[must_use]
pub fn tokens_of(letters: &str) -> Option<Vec<u8>> {
    let mut out = Vec::with_capacity(letters.chars().count());
    for c in letters.chars() {
        out.push(letter_id(c)?);
    }
    Some(out)
}

/// Detects corrupted int8 ONNX Runtime output rows (`corruptOutput.ts::corruptRow`).
///
/// Returns the first frame index containing a non-finite value or a value `< -1000.0`,
/// or `None` when every row is healthy.
#[must_use]
pub fn corrupt_row(logp: &[f32], frames: usize, vocab: usize) -> Option<usize> {
    if frames == 0 || vocab == 0 || logp.len() < frames.saturating_mul(vocab) {
        return Some(0);
    }
    for t in 0..frames {
        let row = &logp[t * vocab..(t + 1) * vocab];
        for &v in row {
            if v.is_nan() || v < CORRUPT_FLOOR {
                return Some(t);
            }
        }
    }
    None
}

/// Log-probabilities minus each frame's best: `[frames, 31]` row-major (`ctc.ts::relativeTo`).
#[must_use]
pub fn relative_to(logp: &[f32], frames: usize) -> Vec<f32> {
    let mut rel = vec![0.0f32; frames * VOCAB];
    for t in 0..frames {
        let Some(row) = logp.get(t * VOCAB..(t + 1) * VOCAB) else {
            break;
        };
        let best = row.iter().copied().fold(f32::NEG_INFINITY, f32::max);
        for (k, v) in row.iter().enumerate() {
            rel[t * VOCAB + k] = v - best;
        }
    }
    rel
}
