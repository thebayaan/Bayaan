//! `cancelGolden.json` parity.

use std::collections::HashMap;

use super::*;
use bayaan_hifz::constants::CancelConstants;
use bayaan_hifz::fbank::SAMPLE_RATE;
use bayaan_hifz::judge::{self};
use serde::Deserialize;

// ── 4. `cancelGolden.json` Parity ───────────────────────────────────────────

#[derive(Deserialize)]
struct GoldenGapCase {
    name: String,
    said: Vec<String>,
    word: String,
    seed: i32,
    quiet: usize,
    frames: usize,
    gap: Option<f64>,
}

#[derive(Deserialize)]
struct GoldenCutExpected {
    start: usize,
    samples: usize,
    length: usize,
}

#[derive(Deserialize)]
struct GoldenCutCase {
    name: String,
    from: f64,
    to: f64,
    limit: usize,
    cut: Option<GoldenCutExpected>,
}

#[derive(Deserialize)]
struct GoldenCancelCase {
    first: Option<f64>,
    gap: Option<f64>,
    answer: String,
}

#[derive(Deserialize)]
struct CancelGolden {
    gaps: Vec<GoldenGapCase>,
    cuts: Vec<GoldenCutCase>,
    cancels: Vec<GoldenCancelCase>,
    stream: usize,
}

#[test]
fn inner_gap_padded_cut_with_silence_and_cancel_match_cancel_golden_exactly() {
    let golden: CancelGolden =
        serde_json::from_str(CANCEL_GOLDEN_JSON).expect("parse cancelGolden");
    let cancel_cfg = CancelConstants::default();

    for c in &golden.gaps {
        let (logp, frames) = say_tokens(&join_words(&c.said), c.seed, c.quiet);
        assert_eq!(frames, c.frames, "{}: frames", c.name);
        let tokens = judge::tokens_of(&c.word).expect("word tokens");
        let got = judge::inner_gap(&logp, frames, &tokens);
        match (got, c.gap) {
            (None, None) => {}
            (Some(g), Some(w)) => {
                assert!((g - w).abs() < 1e-9, "{}: gap {g} vs {w}", c.name);
            }
            (g, w) => panic!("{}: gap mismatch {g:?} vs {w:?}", c.name),
        }
    }

    for c in &golden.cuts {
        let range = judge::padded_range(c.from, c.to, c.limit, golden.stream, &cancel_cfg);
        match (&range, &c.cut) {
            (None, None) => {}
            (Some(r), Some(want)) => {
                assert_eq!(r.start, want.start, "{}: start", c.name);
                assert_eq!(r.end - r.start, want.samples, "{}: samples", c.name);
                let wave = vec![0.25f32; r.end - r.start];
                let padded = judge::with_silence(&wave, cancel_cfg.silence_seconds);
                assert_eq!(padded.len(), want.length, "{}: padded len", c.name);
                assert!(padded[..SAMPLE_RATE].iter().all(|&v| v == 0.0));
                assert!(
                    padded[padded.len() - SAMPLE_RATE..]
                        .iter()
                        .all(|&v| v == 0.0)
                );
            }
            (got, want) => panic!("{}: cut mismatch {got:?} vs {}", c.name, want.is_some()),
        }
    }

    for c in &golden.cancels {
        let keeps = judge::cancel_keeps(c.first, c.gap);
        assert_eq!(
            keeps,
            c.answer == "keep",
            "cancel first={:?} gap={:?} want={}",
            c.first,
            c.gap,
            c.answer
        );
    }

    // Also verify `originals.json` parses cleanly as provenance record.
    let originals: HashMap<String, String> =
        serde_json::from_str(ORIGINALS_JSON).expect("parse originals.json");
    assert!(originals.contains_key("scripts/second-look/rule.mjs"));
}
