//! Exact golden parity tests for `bayaan-hifz` DSP (`fbank`), CTC/judge (`judge`),
//! slicing (`slice`), cancel thresholds (`cancel`), bundled constants (`alternatives.json`,
//! `v1/constants.json`, `followerConstants.npl.json`), and full 2-pass `secondLook` in
//! `HifzPipeline`.
//!
//! Directly validates against the immutable golden JSON fixtures copied verbatim from
//! `origin/develop` (`develop-ref/services/recitation/secondLook/__tests__/fixtures/`).

#![deny(clippy::unwrap_used)]

use std::sync::Arc;

use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::{HifzPipeline, JudgePass, PipelineConfig};
use bayaan_hifz::fbank::SAMPLE_RATE;
use bayaan_hifz::judge::{self, WORD};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::session::HifzMode;
use bayaan_hifz::tokens::VOCAB_SIZE;

mod bundled_constants;
mod cancel_golden;
mod fbank_golden;
mod judge_golden;
mod mark_guards;
mod slice_golden;
mod timing;
mod two_pass;
mod v1_checks;

const FBANK_GOLDEN_JSON: &str = include_str!("../fixtures/fbankGolden.json");
const JUDGE_GOLDEN_JSON: &str = include_str!("../fixtures/judgeGolden.json");
const SLICE_GOLDEN_JSON: &str = include_str!("../fixtures/sliceGolden.json");
const CANCEL_GOLDEN_JSON: &str = include_str!("../fixtures/cancelGolden.json");
const ORIGINALS_JSON: &str = include_str!("../fixtures/originals.json");
const REF_MINI: &[u8] = include_bytes!("../fixtures/ref-mini.json");

// ── Exact Port of `test-utils/secondLookSignals.ts` ─────────────────────────

const SURE: f64 = -0.030_459_21;
const REST: f64 = -6.907_755_4;

/// Exact port of `secondLookSignals.ts::testWave`.
fn test_wave(samples: usize) -> Vec<f32> {
    let mut out = vec![0.0f32; samples];
    let mut seed: i32 = 12_345;
    for (i, slot) in out.iter_mut().enumerate() {
        seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12_345);
        let noise = f64::from((seed as u32 >> 16) & 0x7fff) / 32_768.0 - 0.5;
        let t = i as f64 / 16_000.0;
        let sway = 0.5 + 0.5 * (2.0 * std::f64::consts::PI * 3.0 * t).sin();
        let val = sway * 0.3 * (2.0 * std::f64::consts::PI * 220.0 * t).sin()
            + (1.0 - sway) * 0.2 * (2.0 * std::f64::consts::PI * 1760.0 * t).sin()
            + 0.05 * noise;
        *slot = val as f32;
    }
    out
}

/// Exact port of `secondLookSignals.ts::sayTokens`.
fn say_tokens(tokens: &[u8], seed_start: i32, quiet: usize) -> (Vec<f32>, usize) {
    let mut sequence = vec![0u8; quiet];
    for &tok in tokens {
        sequence.push(tok);
        sequence.push(tok);
        sequence.push(0);
    }
    sequence.extend(std::iter::repeat_n(0u8, quiet));
    let frames = sequence.len();
    let mut logp = vec![0.0f32; frames * judge::VOCAB];
    let mut seed = seed_start;
    for (t, &said) in sequence.iter().enumerate() {
        for v in 0..judge::VOCAB {
            seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12_345);
            let noise = f64::from((seed as u32 >> 16) & 0x7fff) / 32_768.0;
            let val = if v == usize::from(said) {
                SURE - 0.25 * noise
            } else {
                REST + 1.5 * noise
            };
            logp[t * judge::VOCAB + v] = val as f32;
        }
    }
    (logp, frames)
}

/// Exact port of `secondLookSignals.ts::joinWords`.
fn join_words(words: &[String]) -> Vec<u8> {
    let mut out = Vec::new();
    for (i, w) in words.iter().enumerate() {
        if i > 0 {
            out.push(WORD);
        }
        out.extend(judge::tokens_of(w).expect("valid judge letters"));
    }
    out
}

// ── 6. Full 2-Pass `secondLook` Integration inside `HifzPipeline` ───────────

fn voiced_pcm(secs: f32) -> Vec<i16> {
    (0..(SAMPLE_RATE as f32 * secs) as usize)
        .map(|i| {
            let t = i as f32 / SAMPLE_RATE as f32;
            let v = 0.25 * (2.0 * std::f32::consts::PI * 240.0 * t).sin()
                + 0.1 * (2.0 * std::f32::consts::PI * 720.0 * t).sin();
            (v * 32_767.0) as i16
        })
        .collect()
}

fn ctc_logits_for(ids: &[u8]) -> Vec<f32> {
    let mut out = Vec::new();
    for &id in ids {
        let mut row = vec![-12.0f32; VOCAB_SIZE];
        row[usize::from(id)] = -0.01;
        out.extend(row);
        let mut blank = vec![-12.0f32; VOCAB_SIZE];
        blank[0] = -0.01;
        out.extend(blank);
    }
    out
}

/// Builds Pass-1 log-probs for 1:1 (`بسم الله الرحمن الرحيم`) where word 2 (`الرحمن`, 6 letters)
/// scores in the `Answer::Neither` range with `per_letter > -6.0` (e.g. ~ -1.8/letter),
/// triggering Pass 2 padded-look!
fn pass1_neither_moderate_logp(ref_idx: &ReferenceIndex) -> (Vec<f32>, u32) {
    // Say بسم الله الرخمن الرحيم (one inner letter changed: ح -> خ -> expected ~ -11 nats,
    // per_letter ~ -1.8 > -6.0, nothing ~ -25 -> Answer::Neither -> triggers Pass 2!).
    let w0 = ref_idx.letters(0);
    let w1 = ref_idx.letters(1);
    let mut w2_changed = ref_idx.letters(2).to_vec();
    let kha = judge::letter_id('خ').expect("خ");
    w2_changed[3] = kha; // الرحمن -> الرخمن
    let w3 = ref_idx.letters(3);

    let mut toks = Vec::new();
    toks.extend_from_slice(w0);
    toks.push(WORD);
    toks.extend_from_slice(w1);
    toks.push(WORD);
    toks.extend_from_slice(&w2_changed);
    toks.push(WORD);
    toks.extend_from_slice(w3);

    let (lp, frames) = say_tokens(&toks, 42, 4);
    (lp, frames as u32)
}

fn setup_suspect_word2(
    ref_idx: &Arc<ReferenceIndex>,
    alternatives: Arc<AlternativesTable>,
) -> HifzPipeline {
    let mut pipe = HifzPipeline::new_with_assets(
        Arc::clone(ref_idx),
        (1, 1),
        (1, 3),
        PipelineConfig {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: true,
            hint_after_ms: 4_000,
        },
        alternatives,
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("pipe");

    // Push 3.5 seconds of voiced PCM so Pass 1 AND Pass 2 padded cuts have plenty of samples.
    let _ = pipe.push_pcm(&voiced_pcm(3.5));

    // Corrupt word 2 in Tilawa CTC output so aligner emits `Suspect` on word 2.
    let mut phonemes = Vec::new();
    for g in [0u32, 1, 4, 3, 4, 5, 6, 7] {
        phonemes.extend_from_slice(ref_idx.primary_form(g));
    }
    let logits = ctc_logits_for(&phonemes);
    let mut saw_pass1 = false;
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        let diff = pipe.push_ctc_logits(chunk);
        if diff
            .judge_requests
            .iter()
            .any(|r| r.word_index == 2 && r.pass == JudgePass::FirstPass)
        {
            saw_pass1 = true;
        }
    }
    if !saw_pass1 {
        let fin = pipe.finish();
        assert!(
            fin.judge_requests
                .iter()
                .any(|r| r.word_index == 2 && r.pass == JudgePass::FirstPass),
            "expected Pass-1 JudgeRequest for word 2"
        );
    }
    pipe
}
