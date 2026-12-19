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

use crate::constants::{CancelConstants, SecondJudgeConstants};
use crate::fbank::SAMPLE_RATE;
use crate::reference::JUDGE_ALPHABET;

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

/// One stretch of tokens through time (port of `ctc.ts::stretch`).
///
/// `exit[i]` is the best score with frames `0..i` consumed and the stretch finished at frame
/// `i - 1`. `entry[i]` is what the stretch may start from at frame `i` (`None` = free
/// frames). `cut_start` lets the path start on any token at frame 0.
fn stretch(
    rel: &[f32],
    frames: usize,
    tokens: &[u8],
    entry: Option<&[f64]>,
    cut_start: bool,
    step: i64,
    first: i64,
) -> Vec<f64> {
    let m = tokens.len();
    let mut exit = vec![NONE; frames + 1];
    if m == 0 {
        return exit;
    }
    let mut tok = vec![NONE; m];
    let mut blk = vec![NONE; m];
    let mut new_tok = vec![0.0f64; m];
    let mut new_blk = vec![0.0f64; m];
    exit[0] = if cut_start { 0.0 } else { NONE };
    for i in 0..frames {
        let t = usize::try_from(first + step * i as i64).unwrap_or(0);
        let row = t * VOCAB;
        let blank = f64::from(rel[row + BLANK]);
        let from = entry.map_or(0.0, |e| e[i]);
        for j in 0..m {
            let mut prev = tok[j];
            if j == 0 {
                if from > prev {
                    prev = from;
                }
            } else {
                if blk[j - 1] > prev {
                    prev = blk[j - 1];
                }
                if tokens[j] != tokens[j - 1] && tok[j - 1] > prev {
                    prev = tok[j - 1];
                }
            }
            if cut_start && i == 0 && prev < 0.0 {
                prev = 0.0;
            }
            new_tok[j] = if prev <= NONE {
                NONE
            } else {
                prev + f64::from(rel[row + usize::from(tokens[j])])
            };
            let mut stay = if tok[j] > blk[j] { tok[j] } else { blk[j] };
            if cut_start && i == 0 && stay < 0.0 {
                stay = 0.0;
            }
            new_blk[j] = if stay <= NONE { NONE } else { stay + blank };
        }
        tok.copy_from_slice(&new_tok);
        blk.copy_from_slice(&new_blk);
        exit[i + 1] = if tok[m - 1] > blk[m - 1] {
            tok[m - 1]
        } else {
            blk[m - 1]
        };
    }
    exit
}

fn blanks_from_edge(rel: &[f32], frames: usize, step: i64, first: i64) -> Vec<f64> {
    let mut out = vec![0.0f64; frames + 1];
    for i in 0..frames {
        let t = usize::try_from(first + step * i as i64).unwrap_or(0);
        out[i + 1] = out[i] + f64::from(rel[t * VOCAB + BLANK]);
    }
    out
}

/// One slice prepared for one place in the text (`ctc.ts::PreparedSlice`).
#[derive(Debug)]
pub struct Prepared {
    rel: Vec<f32>,
    frames: usize,
    exit_l: Vec<f64>,
    exit_r: Vec<f64>,
    exit_rest: Vec<f64>,
}

impl Prepared {
    /// Left context exit scores (`len == frames + 1`).
    #[must_use]
    pub fn exit_l(&self) -> &[f64] {
        &self.exit_l
    }

    /// Right context exit scores (`len == frames + 1`).
    #[must_use]
    pub fn exit_r(&self) -> &[f64] {
        &self.exit_r
    }

    /// Right context exit scores for "no word" (`len == frames + 1`).
    #[must_use]
    pub fn exit_rest(&self) -> &[f64] {
        &self.exit_rest
    }
}

/// Prepares a slice: `left` = tokens of the left context (each word followed by `WORD`),
/// `right` = tokens of the right context (each word preceded by `WORD`).
#[must_use]
pub fn prepare(
    rel: Vec<f32>,
    frames: usize,
    left: &[u8],
    right: &[u8],
    first_within: Option<usize>,
) -> Prepared {
    let left_tokens: &[u8] = if left.is_empty() { &[WORD] } else { left };
    let mut exit_l = stretch(&rel, frames, left_tokens, None, true, 1, 0);
    if left.is_empty()
        && let Some(fw) = first_within
    {
        for v in exit_l.iter_mut().skip(fw + 1) {
            *v = NONE;
        }
    }
    let blanks_l = blanks_from_edge(&rel, frames, 1, 0);
    for (e, b) in exit_l.iter_mut().zip(&blanks_l) {
        if *b > *e {
            *e = *b;
        }
    }
    let right_tokens: Vec<u8> = if right.is_empty() {
        vec![WORD]
    } else {
        right.iter().rev().copied().collect()
    };
    let last = frames as i64 - 1;
    let mut exit_r = stretch(&rel, frames, &right_tokens, None, true, -1, last);
    let blanks_r = blanks_from_edge(&rel, frames, -1, last);
    for (e, b) in exit_r.iter_mut().zip(&blanks_r) {
        if *b > *e {
            *e = *b;
        }
    }
    let mut exit_rest = blanks_r.clone();
    if !right.is_empty() {
        let shorter = &right_tokens[..right_tokens.len() - 1];
        exit_rest = stretch(&rel, frames, shorter, None, true, -1, last);
        for (e, b) in exit_rest.iter_mut().zip(&blanks_r) {
            if *b > *e {
                *e = *b;
            }
        }
    }
    Prepared {
        rel,
        frames,
        exit_l,
        exit_r,
        exit_rest,
    }
}

/// Best score of this candidate here: at most 0 (`ctc.ts::scoreWord`).
#[must_use]
pub fn score_word(p: &Prepared, tokens: &[u8]) -> f64 {
    let exit = stretch(&p.rel, p.frames, tokens, Some(&p.exit_l), false, 1, 0);
    let mut best = NONE;
    for (i, &ex) in exit.iter().enumerate().take(p.frames + 1).skip(1) {
        let v = ex + p.exit_r[p.frames - i];
        if v > best {
            best = v;
        }
    }
    best
}

/// Best score with no word here at all (`ctc.ts::scoreNothing`).
#[must_use]
pub fn score_nothing(p: &Prepared) -> f64 {
    let mut best = NONE;
    for i in 0..=p.frames {
        let v = p.exit_l[i] + p.exit_rest[p.frames - i];
        if v > best {
            best = v;
        }
    }
    best
}

/// Where a word sits on its best path inside the Pass-1 slice (`ctc.ts::WordSpan`).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct WordSpan {
    /// Best path score.
    pub score: f64,
    /// First letter's first output frame (0-based).
    pub start_frame: usize,
    /// Last output frame held by the word stretch, including trailing blanks (inclusive).
    pub end_frame: usize,
}

/// Backtracks the best path through `tokens` in `p` to find `[start_frame, end_frame]`
/// (exact port of `secondLook/ctc.ts::wordSpan`).
#[must_use]
pub fn word_span(p: &Prepared, tokens: &[u8]) -> Option<WordSpan> {
    let m = tokens.len();
    let frames = p.frames;
    if m == 0 || frames == 0 {
        return None;
    }
    let s = 2 * m;
    let mut back = vec![-2i32; frames * s];
    let mut tok = vec![NONE; m];
    let mut blk = vec![NONE; m];
    let mut next_tok = vec![0.0f64; m];
    let mut next_blk = vec![0.0f64; m];
    let mut best = NONE;
    let mut best_frame: i32 = -1;
    let mut best_state: i32 = -1;

    for i in 0..frames {
        let row = i * VOCAB;
        let blank = f64::from(p.rel[row + BLANK]);
        let from = p.exit_l[i];
        for j in 0..m {
            let mut prev = tok[j];
            let mut came_from = (2 * j) as i32;
            if j == 0 {
                if from > prev {
                    prev = from;
                    came_from = -1;
                }
            } else {
                if blk[j - 1] > prev {
                    prev = blk[j - 1];
                    came_from = (2 * (j - 1) + 1) as i32;
                }
                if tokens[j] != tokens[j - 1] && tok[j - 1] > prev {
                    prev = tok[j - 1];
                    came_from = (2 * (j - 1)) as i32;
                }
            }
            next_tok[j] = if prev <= NONE {
                NONE
            } else {
                prev + f64::from(p.rel[row + usize::from(tokens[j])])
            };
            back[i * s + 2 * j] = came_from;

            let mut stay = tok[j];
            let mut stay_from = (2 * j) as i32;
            if blk[j] > stay {
                stay = blk[j];
                stay_from = (2 * j + 1) as i32;
            }
            next_blk[j] = if stay <= NONE { NONE } else { stay + blank };
            back[i * s + 2 * j + 1] = stay_from;
        }
        std::mem::swap(&mut tok, &mut next_tok);
        std::mem::swap(&mut blk, &mut next_blk);

        let after = p.exit_r[frames - i - 1];
        if tok[m - 1] + after > best {
            best = tok[m - 1] + after;
            best_frame = i as i32;
            best_state = (2 * (m - 1)) as i32;
        }
        if blk[m - 1] + after > best {
            best = blk[m - 1] + after;
            best_frame = i as i32;
            best_state = (2 * (m - 1) + 1) as i32;
        }
    }

    if best_frame < 0 {
        return None;
    }
    let mut start: i32 = -1;
    let mut state = best_state;
    let mut i = best_frame;
    while i >= 0 && state >= 0 {
        if state == 0 {
            start = i;
        }
        let idx = (i as usize) * s + (state as usize);
        state = *back.get(idx)?;
        i -= 1;
    }
    if start < 0 {
        return None;
    }
    Some(WordSpan {
        score: best,
        start_frame: start as usize,
        end_frame: best_frame as usize,
    })
}

/// Options controlling Pass-1 context window (`judge.ts::JudgeOptions`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct JudgeOptions {
    pub left_words: usize,
    pub right_words: usize,
    pub top: usize,
    pub first_within: Option<usize>,
}

impl Default for JudgeOptions {
    fn default() -> Self {
        Self {
            left_words: rule::LEFT_WORDS,
            right_words: rule::RIGHT_WORDS,
            top: 3,
            first_within: Some(rule::FIRST_WITHIN_FRAMES),
        }
    }
}

/// One scored mutashabih alternative (`judge.ts::ScoredAlternative`).
#[derive(Debug, Clone, PartialEq)]
pub struct ScoredAlternative {
    pub text: String,
    pub score: f64,
}

/// Full Pass-1 judgement of an expected word inside its ayah context (`judge.ts::WordJudgement`).
#[derive(Debug, Clone, PartialEq)]
pub struct Judgement {
    /// Expected word's score rounded to 3 decimals (as `judgeAnswer` reads it).
    pub expected: f64,
    /// Score with no word here rounded to 3 decimals.
    pub nothing: f64,
    /// Top mutashabih alternatives, best first (scores rounded to 3 decimals).
    pub alternatives: Vec<ScoredAlternative>,
    /// Unrounded expected word score.
    pub exact: f64,
    /// Unrounded expected score divided by the word's letter count.
    pub per_letter: f64,
    /// Word start frame in the slice (`-1` when no path holds it).
    pub start_frame: i32,
    /// Word end frame in the slice (`-1` when no path holds it).
    pub end_frame: i32,
}

fn to_three(v: f64) -> f64 {
    let rounded = (v * 1000.0).round() / 1000.0;
    if rounded == 0.0 { 0.0 } else { rounded }
}

/// Judges word `j` of an ayah with mutashabih alternatives and configurable context
/// (exact port of `secondLook/judge.ts::judgeWord`).
#[must_use]
pub fn judge_word_full(
    logp: &[f32],
    frames: usize,
    words: &[&[u8]],
    j: usize,
    alternatives: &[(&str, &[u8])],
    opts: JudgeOptions,
) -> Option<Judgement> {
    let target = *words.get(j)?;
    if target.is_empty() || frames == 0 || logp.len() < frames * VOCAB {
        return None;
    }
    let rel = relative_to(logp, frames);
    let mut left = Vec::new();
    for w in words.iter().take(j).skip(j.saturating_sub(opts.left_words)) {
        left.extend_from_slice(w);
        left.push(WORD);
    }
    let right_of = |n: usize| {
        let mut out = Vec::new();
        let last = words.len().saturating_sub(1).min(j + n);
        for w in words.iter().take(last + 1).skip(j + 1) {
            out.push(WORD);
            out.extend_from_slice(w);
        }
        out
    };
    let right_main = right_of(opts.right_words);
    let p = prepare(rel.clone(), frames, &left, &right_main, opts.first_within);
    let nothing = if opts.right_words > 0 {
        score_nothing(&p)
    } else {
        let right_one = right_of(1);
        let p_nothing = prepare(rel, frames, &left, &right_one, opts.first_within);
        score_nothing(&p_nothing)
    };
    let exact = score_word(&p, target);
    let span = word_span(&p, target);

    let mut scored: Vec<(String, f64)> = alternatives
        .iter()
        .filter(|(_, toks)| !toks.is_empty())
        .map(|&(text, toks)| (text.to_owned(), score_word(&p, toks)))
        .collect();
    scored.sort_by(|x, y| y.1.total_cmp(&x.1));
    let top_alts = scored
        .into_iter()
        .take(opts.top)
        .map(|(text, s)| ScoredAlternative {
            text,
            score: to_three(s),
        })
        .collect();

    let (start_frame, end_frame) = match span {
        Some(s) => (
            i32::try_from(s.start_frame).unwrap_or(-1),
            i32::try_from(s.end_frame).unwrap_or(-1),
        ),
        None => (-1, -1),
    };

    Some(Judgement {
        expected: to_three(exact),
        nothing: to_three(nothing),
        alternatives: top_alts,
        exact,
        per_letter: exact / target.len() as f64,
        start_frame,
        end_frame,
    })
}

/// Judges word `j` of an ayah with default frozen options and no alternatives.
#[must_use]
pub fn judge_word(logp: &[f32], frames: usize, words: &[&[u8]], j: usize) -> Option<Judgement> {
    judge_word_full(logp, frames, words, j, &[], JudgeOptions::default())
}

/// Derives `Fits` / `Wrong` / `Absent` / `Neither` with explicit `alt_margin`
/// (`secondLook/judge.ts::judgeAnswer`).
#[must_use]
pub fn answer_with_margin(j: &Judgement, alt_margin: f64) -> Answer {
    if let Some(best) = j.alternatives.first()
        && best.score - j.expected >= alt_margin
        && best.score >= -rule::ALT_FIT
    {
        return Answer::Wrong;
    }
    if j.nothing - j.expected >= rule::ABSENT_MARGIN && j.nothing >= -rule::ALT_FIT {
        return Answer::Absent;
    }
    if j.expected >= -rule::FIT {
        return Answer::Fits;
    }
    Answer::Neither
}

/// Derives `Fits` / `Wrong` / `Absent` / `Neither` using default frozen `alt_margin = 3.0`.
#[must_use]
pub fn answer(j: &Judgement) -> Answer {
    answer_with_margin(j, rule::ALT_MARGIN)
}

/// True when Pass 1's per-letter score is low enough to keep the mark without a padded look
/// (`judge.ts::scoresFarTooLow`).
#[must_use]
pub fn scores_far_too_low(per_letter: f64, keep_first_per_letter: f64) -> bool {
    per_letter <= keep_first_per_letter
}

/// How far the best spelling with one inner letter changed beats the written word, on the
/// padded look (word alone with free frames round it). Lower = that spelling won by more.
/// `None` with fewer than three letters (`judge.ts::innerGap`).
#[must_use]
pub fn inner_gap(logp: &[f32], frames: usize, tokens: &[u8]) -> Option<f64> {
    if tokens.len() < LEAST_LETTERS || frames == 0 || logp.len() < frames * VOCAB {
        return None;
    }
    let rel = relative_to(logp, frames);
    let free = vec![0.0f64; frames + 1];
    let p = Prepared {
        rel,
        frames,
        exit_l: free.clone(),
        exit_r: free.clone(),
        exit_rest: free,
    };
    let written = score_word(&p, tokens);
    let mut spelling = tokens.to_vec();
    let mut best = f64::INFINITY;
    for i in 1..tokens.len() - 1 {
        for letter in 1..=29u8 {
            if letter == tokens[i] {
                continue;
            }
            spelling[i] = letter;
            let gap = written - score_word(&p, &spelling);
            if gap < best {
                best = gap;
            }
        }
        spelling[i] = tokens[i];
    }
    Some(best)
}

/// The cancel step using explicit [`CancelConstants`]: `true` keeps the mark, `false` cancels it.
#[must_use]
pub fn cancel_keeps_with(
    first_per_letter: Option<f64>,
    gap: Option<f64>,
    cancel: &CancelConstants,
) -> bool {
    match first_per_letter {
        None => true,
        Some(p) if scores_far_too_low(p, cancel.keep_first_per_letter) => true,
        Some(_) => gap.is_some_and(|g| g <= cancel.keep_gap),
    }
}

/// The cancel step with default frozen thresholds (`-6.0`, `-3.34`): `true` keeps, `false` cancels.
#[must_use]
pub fn cancel_keeps(first_per_letter: Option<f64>, gap: Option<f64>) -> bool {
    cancel_keeps_with(first_per_letter, gap, &CancelConstants::default())
}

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

// ── Tilawa v1 Insertion & Skip Checks (`v1/insertSkip.ts`) ──────────────────

/// Result of checking an added-word mark between `left` and `right` (`v1/insertSkip.ts::InsertionScore`).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct InsertionScore {
    /// Extra letters between `left` and `right` vs. straight-on reading (higher = more extra speech).
    pub gain: f64,
    /// Best repeat of the trailing words of `left` minus extra-letters score (`>= -repeatSlack` = repeat).
    pub repeat: f64,
}

fn concat_left_tokens(words: &[&[u8]]) -> Vec<u8> {
    let mut out = Vec::new();
    for w in words {
        out.extend_from_slice(w);
        out.push(WORD);
    }
    out
}

fn concat_right_tokens(words: &[&[u8]]) -> Vec<u8> {
    let mut out = Vec::new();
    for w in words {
        out.push(WORD);
        out.extend_from_slice(w);
    }
    out
}

fn straight_on(rel: &[f32], frames: usize, left: &[&[u8]], right: &[&[u8]]) -> f64 {
    let l = concat_left_tokens(left);
    let r = concat_right_tokens(right);
    score_nothing(&prepare(rel.to_vec(), frames, &l, &r, None))
}

fn right_exits(rel: &[f32], frames: usize, right: &[&[u8]]) -> (Vec<f64>, Vec<f64>) {
    let last = frames as i64 - 1;
    let rest = if right.len() > 1 {
        concat_right_tokens(&right[1..])
    } else {
        Vec::new()
    };
    let rest_rev: Vec<u8> = if rest.is_empty() {
        vec![WORD]
    } else {
        rest.iter().rev().copied().collect()
    };
    let mut rest_exit = stretch(rel, frames, &rest_rev, None, true, -1, last);
    let blanks = blanks_from_edge(rel, frames, -1, last);
    for (e, b) in rest_exit.iter_mut().zip(&blanks) {
        if *b > *e {
            *e = *b;
        }
    }
    let first_rev: Vec<u8> = right[0].iter().rev().copied().collect();
    let mut with_sep_tokens = first_rev.clone();
    with_sep_tokens.push(WORD);
    let with_sep = stretch(
        rel,
        frames,
        &with_sep_tokens,
        Some(&rest_exit),
        false,
        -1,
        last,
    );
    let without = stretch(rel, frames, &first_rev, Some(&rest_exit), false, -1, last);
    (with_sep, without)
}

fn straight_into(exit_l: &[f64], without: &[f64], frames: usize) -> f64 {
    let mut best = NONE;
    for i in 0..=frames {
        let v = exit_l[i] + without[frames - i];
        if v > best {
            best = v;
        }
    }
    best
}

/// Evaluates whether extra speech occurred between `left` and `right` (`v1/insertSkip.ts::insertionScore`).
#[must_use]
pub fn insertion_score(
    logp: &[f32],
    frames: usize,
    left: &[&[u8]],
    right: &[&[u8]],
) -> Option<InsertionScore> {
    if frames == 0
        || logp.len() < frames * VOCAB
        || left.is_empty()
        || right.is_empty()
        || right[0].is_empty()
    {
        return None;
    }
    let rel = relative_to(logp, frames);
    let l_toks = concat_left_tokens(left);
    let p_left = prepare(rel.clone(), frames, &l_toks, &[], None);
    let (with_sep, without) = right_exits(&rel, frames, right);
    let none_score = straight_into(&p_left.exit_l, &without, frames);

    let mut blanks_only = NONE;
    let mut with_letter = NONE;
    let mut extra = NONE;
    for k in 0..frames {
        let row = k * VOCAB;
        let open = p_left.exit_l[k].max(blanks_only);
        let mut best_letter = NONE;
        let mut best_any = f64::from(rel[row + BLANK]);
        for c in 1..VOCAB {
            let v = f64::from(rel[row + c]);
            if c != usize::from(WORD) && v > best_letter {
                best_letter = v;
            }
            if v > best_any {
                best_any = v;
            }
        }
        let from_letter = if with_letter <= NONE {
            NONE
        } else {
            with_letter + best_any
        };
        let from_open = if open <= NONE {
            NONE
        } else {
            open + best_letter
        };
        let next_letter = from_letter.max(from_open);
        blanks_only = if open <= NONE {
            NONE
        } else {
            open + f64::from(rel[row + BLANK])
        };
        with_letter = next_letter;
        let after = with_sep[frames - k - 1];
        if with_letter > NONE && with_letter + after > extra {
            extra = with_letter + after;
        }
    }

    let mut repeat = NONE;
    for r in 1..=left.len() {
        let mut repeated: Vec<&[u8]> = Vec::with_capacity(left.len() + r);
        repeated.extend_from_slice(left);
        repeated.extend_from_slice(&left[left.len() - r..]);
        let rep_toks = concat_left_tokens(&repeated);
        let again = prepare(rel.clone(), frames, &rep_toks, &[], None);
        let v = straight_into(&again.exit_l, &without, frames);
        if v > repeat {
            repeat = v;
        }
    }

    Some(InsertionScore {
        gain: extra - none_score,
        repeat: repeat - extra,
    })
}

/// Evaluates whether the reader jumped from `left` straight to `resumed`, skipping `said`
/// (`v1/insertSkip.ts::skipGain`).
#[must_use]
pub fn skip_gain(
    logp: &[f32],
    frames: usize,
    left: &[&[u8]],
    said: &[&[u8]],
    resumed: &[&[u8]],
) -> Option<f64> {
    if frames == 0
        || logp.len() < frames * VOCAB
        || left.is_empty()
        || said.is_empty()
        || resumed.is_empty()
    {
        return None;
    }
    let rel = relative_to(logp, frames);
    Some(straight_on(&rel, frames, left, resumed) - straight_on(&rel, frames, left, said))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Log-probs of a model that says exactly `tokens` with one frame per token + blanks.
    fn say(tokens: &[u8], lead: usize, trail: usize) -> (Vec<f32>, usize) {
        let mut seq: Vec<usize> = vec![BLANK; lead];
        for &t in tokens {
            seq.push(usize::from(t));
            seq.push(BLANK);
        }
        seq.extend(std::iter::repeat_n(BLANK, trail));
        let mut lp = Vec::new();
        for &c in &seq {
            let mut row = vec![-12.0f32; VOCAB];
            row[c] = -0.01;
            lp.extend(row);
        }
        (lp, seq.len())
    }

    fn word(s: &str) -> Vec<u8> {
        s.chars().filter_map(letter_id).collect()
    }

    #[test]
    fn expected_word_fits_and_wrong_word_does_not() {
        let w1 = word("بسم");
        let w2 = word("الله");
        let w3 = word("الرحمن");
        let words: Vec<&[u8]> = vec![&w1, &w2, &w3];
        let mut said = w1.clone();
        said.push(WORD);
        said.extend(&w2);
        said.push(WORD);
        said.extend(&w3);
        let (lp, frames) = say(&said, 3, 3);
        let ok = judge_word(&lp, frames, &words, 1).expect("judged");
        assert!(ok.expected >= -rule::FIT, "{ok:?}");
        assert!(ok.start_frame >= 0 && ok.end_frame >= ok.start_frame);
        assert_eq!(answer(&ok), Answer::Fits);

        let other = word("ملك");
        let mut said2 = w1.clone();
        said2.push(WORD);
        said2.extend(&other);
        said2.push(WORD);
        said2.extend(&w3);
        let (lp2, frames2) = say(&said2, 3, 3);
        let bad = judge_word(&lp2, frames2, &words, 1).expect("judged");
        assert!(bad.expected < -rule::FIT, "{bad:?}");
        assert_ne!(answer(&bad), Answer::Fits);
    }

    #[test]
    fn alternative_causes_wrong_verdict() {
        let w1 = word("قال");
        let w2 = word("نوح");
        let w3 = word("رب");
        let alt = word("لوط");
        let words: Vec<&[u8]> = vec![&w1, &w2, &w3];
        let mut said = w1.clone();
        said.push(WORD);
        said.extend(&alt);
        said.push(WORD);
        said.extend(&w3);
        let (lp, frames) = say(&said, 3, 3);
        let j = judge_word_full(
            &lp,
            frames,
            &words,
            1,
            &[("لوط", &alt)],
            JudgeOptions::default(),
        )
        .expect("judged");
        assert_eq!(j.alternatives.first().map(|a| a.text.as_str()), Some("لوط"));
        assert_eq!(answer(&j), Answer::Wrong);
    }

    #[test]
    fn omitted_word_is_absent() {
        let w1 = word("بسم");
        let w2 = word("الله");
        let w3 = word("الرحمن");
        let words: Vec<&[u8]> = vec![&w1, &w2, &w3];
        let mut said = w1.clone();
        said.push(WORD);
        said.extend(&w3);
        let (lp, frames) = say(&said, 3, 3);
        let j = judge_word(&lp, frames, &words, 1).expect("judged");
        assert_eq!(answer(&j), Answer::Absent, "{j:?}");
    }

    #[test]
    fn cancel_step_keeps_far_too_low_and_inner_letter_changes() {
        assert!(cancel_keeps(None, None));
        assert!(cancel_keeps(Some(-7.0), None));
        assert!(!cancel_keeps(Some(-3.0), None));
        assert!(!cancel_keeps(Some(-3.0), Some(-1.0)));
        assert!(cancel_keeps(Some(-3.0), Some(-4.0)));
    }

    #[test]
    fn inner_gap_detects_changed_letter() {
        let written = word("الرحمن");
        let said = word("الرخمن");
        let (lp, frames) = say(&said, 2, 2);
        let gap = inner_gap(&lp, frames, &written).expect("gap");
        assert!(gap < rule::KEEP_GAP, "{gap}");
        let (lp2, frames2) = say(&written, 2, 2);
        let gap2 = inner_gap(&lp2, frames2, &written).expect("gap");
        assert!(gap2 > rule::KEEP_GAP, "{gap2}");
        assert_eq!(inner_gap(&lp2, frames2, &word("من")), None);
    }

    #[test]
    fn corrupt_row_guard_detects_spoiled_and_nan_rows() {
        let mut lp = vec![-2.0f32; 4 * VOCAB];
        assert_eq!(corrupt_row(&lp, 4, VOCAB), None);
        lp[2 * VOCAB + 5] = -400_000.0;
        assert_eq!(corrupt_row(&lp, 4, VOCAB), Some(2));
        lp[2 * VOCAB + 5] = -2.0;
        lp[VOCAB + 1] = f32::NAN;
        assert_eq!(corrupt_row(&lp, 4, VOCAB), Some(1));
    }

    #[test]
    fn degenerate_inputs_fail_open() {
        let w = word("بسم");
        let words: Vec<&[u8]> = vec![&w];
        assert!(judge_word(&[], 0, &words, 0).is_none());
        assert!(judge_word(&[0.0; 10], 3, &words, 5).is_none());
    }

    #[test]
    fn insertion_score_distinguishes_straight_on_repeat_and_extra_word() {
        let w1 = word("بسم");
        let w2 = word("الله");
        let w3 = word("الرحمن");
        let w4 = word("الرحيم");
        let extra = word("العظيم");
        let left: Vec<&[u8]> = vec![&w1, &w2];
        let right: Vec<&[u8]> = vec![&w3, &w4];

        // 1. Straight-on reading (no extra word) -> low gain (< 10.0)
        let mut straight_seq = w1.clone();
        straight_seq.push(WORD);
        straight_seq.extend(&w2);
        straight_seq.push(WORD);
        straight_seq.extend(&w3);
        straight_seq.push(WORD);
        straight_seq.extend(&w4);
        let (lp_straight, f_straight) = say(&straight_seq, 3, 3);
        let s_straight = insertion_score(&lp_straight, f_straight, &left, &right).expect("score");
        assert!(
            s_straight.gain < 10.0,
            "straight-on reading must have low gain, got {s_straight:?}"
        );

        // 2. Repeating `w2` (`الله`) between `left` and `right` -> high gain, but repeat >= -5.0!
        let mut rep_seq = w1.clone();
        rep_seq.push(WORD);
        rep_seq.extend(&w2);
        rep_seq.push(WORD);
        rep_seq.extend(&w2);
        rep_seq.push(WORD);
        rep_seq.extend(&w3);
        rep_seq.push(WORD);
        rep_seq.extend(&w4);
        let (lp_rep, f_rep) = say(&rep_seq, 3, 3);
        let s_rep = insertion_score(&lp_rep, f_rep, &left, &right).expect("score");
        assert!(
            s_rep.gain >= 10.0,
            "repeated word has extra audio gain, got {s_rep:?}"
        );
        assert!(
            s_rep.repeat >= -5.0,
            "repeat must explain extra audio within repeat_slack, got {s_rep:?}"
        );

        // 3. Genuine unrelated extra word (`العظيم`) -> gain >= 10.0 AND repeat < -5.0!
        let mut extra_seq = w1.clone();
        extra_seq.push(WORD);
        extra_seq.extend(&w2);
        extra_seq.push(WORD);
        extra_seq.extend(&extra);
        extra_seq.push(WORD);
        extra_seq.extend(&w3);
        extra_seq.push(WORD);
        extra_seq.extend(&w4);
        let (lp_extra, f_extra) = say(&extra_seq, 3, 3);
        let s_extra = insertion_score(&lp_extra, f_extra, &left, &right).expect("score");
        assert!(
            s_extra.gain >= 10.0,
            "genuine extra word must have gain >= 10.0, got {s_extra:?}"
        );
        assert!(
            s_extra.repeat < -5.0,
            "genuine extra word must NOT look like a repeat, got {s_extra:?}"
        );
    }

    #[test]
    fn skip_gain_separates_true_skip_from_recited_words() {
        let l1 = word("الرحمن");
        let l2 = word("الرحيم");
        let s1 = word("الحمد");
        let s2 = word("لله");
        let r1 = word("رب");
        let r2 = word("العالمين");
        let left: Vec<&[u8]> = vec![&l1, &l2];
        let said: Vec<&[u8]> = vec![&s1, &s2];
        let resumed: Vec<&[u8]> = vec![&r1, &r2];

        // True skip: reader jumped straight from `الرحمن الرحيم` to `رب العالمين`.
        let mut skipped_seq = l1.clone();
        skipped_seq.push(WORD);
        skipped_seq.extend(&l2);
        skipped_seq.push(WORD);
        skipped_seq.extend(&r1);
        skipped_seq.push(WORD);
        skipped_seq.extend(&r2);
        let (lp_skip, f_skip) = say(&skipped_seq, 3, 3);
        let g_skip = skip_gain(&lp_skip, f_skip, &left, &said, &resumed).expect("skip_gain");
        assert!(
            g_skip >= 15.0,
            "true skipped passage must exceed keep_gain=15.0, got {g_skip}"
        );

        // False skip: reader actually said `الرحمن الرحيم الحمد لله`.
        let mut spoken_seq = l1.clone();
        spoken_seq.push(WORD);
        spoken_seq.extend(&l2);
        spoken_seq.push(WORD);
        spoken_seq.extend(&s1);
        spoken_seq.push(WORD);
        spoken_seq.extend(&s2);
        let (lp_said, f_said) = say(&spoken_seq, 3, 3);
        let g_said = skip_gain(&lp_said, f_said, &left, &said, &resumed).expect("skip_gain");
        assert!(
            g_said < 15.0,
            "recited words must stay well below keep_gain=15.0, got {g_said}"
        );
    }
}
