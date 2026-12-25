//! `fbankGolden.json` parity.

use std::collections::HashMap;

use super::*;
use bayaan_hifz::fbank::{self, NUM_BINS};
use serde::Deserialize;

// ── 1. `fbankGolden.json` Parity ────────────────────────────────────────────

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct FbankSummary {
    samples: usize,
    frames: usize,
    num_frames: usize,
    rows: HashMap<String, Vec<f64>>,
    frame_means: Vec<f64>,
    bin_means: Vec<f64>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct FbankGolden {
    five_and_a_half_seconds: FbankSummary,
    one_second_cut_anywhere: FbankSummary,
    shorter_than_one_window: FbankSummary,
    silence: FbankSummary,
    empty: FbankSummary,
}

#[test]
fn fbank_matches_origin_develop_golden_within_2e_5() {
    const TOLERANCE: f64 = 2e-5;
    let golden: FbankGolden = serde_json::from_str(FBANK_GOLDEN_JSON).expect("parse fbankGolden");
    let whole = test_wave(88_000);
    let cases: [(&str, &[f32], &FbankSummary); 5] = [
        ("5.5 s", &whole, &golden.five_and_a_half_seconds),
        (
            "1 s cut anywhere",
            &whole[12_345..12_345 + 16_000],
            &golden.one_second_cut_anywhere,
        ),
        (
            "shorter than one window",
            &whole[..100],
            &golden.shorter_than_one_window,
        ),
        ("digital silence", &vec![0.0f32; 1_600], &golden.silence),
        ("no audio", &[], &golden.empty),
    ];

    for (name, wave, summary) in cases {
        assert_eq!(wave.len(), summary.samples, "{name}: sample count");
        assert_eq!(
            fbank::num_frames(wave.len()),
            summary.num_frames,
            "{name}: numFrames"
        );
        let data = fbank::compute_offline(wave, false);
        let frames = data.len() / NUM_BINS;
        assert_eq!(frames, summary.frames, "{name}: frame count");
        assert_eq!(data.len(), summary.frames * NUM_BINS, "{name}: data len");

        for (at_str, row) in &summary.rows {
            let at: usize = at_str.parse().expect("frame idx");
            for (b, &want) in row.iter().enumerate() {
                let got = f64::from(data[at * NUM_BINS + b]);
                assert!(
                    (got - want).abs() <= TOLERANCE,
                    "{name} frame {at} bin {b}: got {got}, want {want}"
                );
            }
        }
        for (t, &want) in summary.frame_means.iter().enumerate() {
            let sum: f64 = (0..NUM_BINS)
                .map(|b| f64::from(data[t * NUM_BINS + b]))
                .sum();
            let got = sum / NUM_BINS as f64;
            assert!(
                (got - want).abs() <= TOLERANCE,
                "{name} frame {t} mean: got {got}, want {want}"
            );
        }
        for (b, &want) in summary.bin_means.iter().enumerate() {
            let sum: f64 = (0..frames).map(|t| f64::from(data[t * NUM_BINS + b])).sum();
            let got = sum / frames.max(1) as f64;
            assert!(
                (got - want).abs() <= TOLERANCE,
                "{name} bin {b} mean: got {got}, want {want}"
            );
        }
    }
}
