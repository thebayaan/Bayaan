//! Pass-1 judgement of a word, its answer, and the cancel step on the padded look.

use super::*;
use crate::constants::CancelConstants;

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
