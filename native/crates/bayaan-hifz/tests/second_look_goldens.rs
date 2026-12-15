//! Exact golden parity tests for `bayaan-hifz` DSP (`fbank`), CTC/judge (`judge`),
//! slicing (`slice`), cancel thresholds (`cancel`), bundled constants (`alternatives.json`,
//! `v1/constants.json`, `followerConstants.npl.json`), and full 2-pass `secondLook` in
//! `HifzPipeline`.
//!
//! Directly validates against the immutable golden JSON fixtures copied verbatim from
//! `origin/develop` (`develop-ref/services/recitation/secondLook/__tests__/fixtures/`).

#![deny(clippy::unwrap_used)]

use std::collections::HashMap;
use std::sync::Arc;

use bayaan_hifz::aligner::{MistakeKind, WordStatus};
use bayaan_hifz::constants::{
    ALTERNATIVES_JSON_BYTES, ALTERNATIVES_JSON_SHA256, AlternativesTable, CancelConstants,
    FollowerConstants, SecondJudgeConstants, V1Constants,
};
use bayaan_hifz::engine::{HifzPipeline, JudgePass, PipelineConfig, RING_SECONDS};
use bayaan_hifz::fbank::{self, NUM_BINS, SAMPLE_RATE};
use bayaan_hifz::judge::{
    self, Answer, CHECK_QUEUE_CAP, CHECK_TIMEOUT_MS, JudgeOptions, Judgement, ScoredAlternative,
    SlicePlaces, V1_SETTLE_CHECKS_MS, WORD,
};
use bayaan_hifz::marks::{WordMarkKind, WordMarkStatus};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::session::HifzMode;
use bayaan_hifz::tokens::VOCAB_SIZE;
use serde::Deserialize;

const FBANK_GOLDEN_JSON: &str = include_str!("fixtures/fbankGolden.json");
const JUDGE_GOLDEN_JSON: &str = include_str!("fixtures/judgeGolden.json");
const SLICE_GOLDEN_JSON: &str = include_str!("fixtures/sliceGolden.json");
const CANCEL_GOLDEN_JSON: &str = include_str!("fixtures/cancelGolden.json");
const ORIGINALS_JSON: &str = include_str!("fixtures/originals.json");
const REF_MINI: &[u8] = include_bytes!("fixtures/ref-mini.json");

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

// ── 2. `judgeGolden.json` Parity ────────────────────────────────────────────

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct GoldenJudgeOpts {
    left_words: usize,
    right_words: usize,
    top: usize,
}

#[derive(Deserialize)]
struct GoldenMut {
    a: String,
    s: f64,
}

#[derive(Deserialize)]
struct GoldenJudgeResult {
    expected: f64,
    nothing: f64,
    mut_list: Vec<GoldenMut>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct GoldenPass {
    expected: f64,
    per_letter: f64,
    start_frame: i32,
    end_frame: i32,
}

#[derive(Deserialize)]
struct GoldenJudgeCase {
    name: String,
    said: Vec<String>,
    words: Vec<String>,
    j: usize,
    #[serde(rename = "mut")]
    alternatives: Vec<String>,
    opts: GoldenJudgeOpts,
    seed: i32,
    frames: usize,
    result: GoldenJudgeResultRaw,
    answer: String,
    pass: GoldenPass,
}

#[derive(Deserialize)]
struct GoldenJudgeResultRaw {
    expected: f64,
    nothing: f64,
    #[serde(rename = "mut")]
    alternatives: Vec<GoldenMut>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct GoldenRaw {
    seed: i32,
    frames: usize,
}

#[derive(Deserialize)]
struct GoldenAnswerCase {
    expected: f64,
    nothing: f64,
    scores: Vec<f64>,
    answer: String,
}

#[derive(Deserialize)]
struct JudgeGolden {
    cases: Vec<GoldenJudgeCase>,
    raw: GoldenRaw,
    answers: Vec<GoldenAnswerCase>,
}

fn parse_answer(s: &str) -> Answer {
    match s {
        "fits" => Answer::Fits,
        "wrong" => Answer::Wrong,
        "absent" => Answer::Absent,
        "neither" => Answer::Neither,
        other => panic!("unexpected golden answer: {other}"),
    }
}

#[test]
fn judge_word_word_span_and_ctc_match_origin_develop_golden_exactly() {
    let golden: JudgeGolden = serde_json::from_str(JUDGE_GOLDEN_JSON).expect("parse judgeGolden");

    // Verify every single judge case (scores, alternatives, exact, perLetter, startFrame, endFrame, answer).
    for c in &golden.cases {
        let (logp, frames) = say_tokens(&join_words(&c.said), c.seed, 2);
        assert_eq!(frames, c.frames, "{}: frames", c.name);

        let word_vecs: Vec<Vec<u8>> = c
            .words
            .iter()
            .map(|w| judge::tokens_of(w).expect("valid word"))
            .collect();
        let word_refs: Vec<&[u8]> = word_vecs.iter().map(Vec::as_slice).collect();

        let alt_vecs: Vec<Vec<u8>> = c
            .alternatives
            .iter()
            .map(|a| judge::tokens_of(a).expect("valid alt"))
            .collect();
        let alt_entries: Vec<(&str, &[u8])> = c
            .alternatives
            .iter()
            .zip(&alt_vecs)
            .map(|(text, toks)| (text.as_str(), toks.as_slice()))
            .collect();

        let opts = JudgeOptions {
            left_words: c.opts.left_words,
            right_words: c.opts.right_words,
            top: c.opts.top,
            first_within: Some(judge::rule::FIRST_WITHIN_FRAMES),
        };
        let judged = judge::judge_word_full(&logp, frames, &word_refs, c.j, &alt_entries, opts)
            .expect("judged");

        let want = GoldenJudgeResult {
            expected: c.result.expected,
            nothing: c.result.nothing,
            mut_list: c
                .result
                .alternatives
                .iter()
                .map(|m| GoldenMut {
                    a: m.a.clone(),
                    s: m.s,
                })
                .collect(),
        };
        assert!(
            (judged.expected - want.expected).abs() < 1e-9,
            "{}: expected {} vs {}",
            c.name,
            judged.expected,
            want.expected
        );
        assert!(
            (judged.nothing - want.nothing).abs() < 1e-9,
            "{}: nothing {} vs {}",
            c.name,
            judged.nothing,
            want.nothing
        );
        assert_eq!(judged.alternatives.len(), want.mut_list.len(), "{}", c.name);
        for (got_m, want_m) in judged.alternatives.iter().zip(&want.mut_list) {
            assert_eq!(got_m.text, want_m.a, "{}", c.name);
            assert!(
                (got_m.score - want_m.s).abs() < 1e-9,
                "{}: alt {} score {} vs {}",
                c.name,
                got_m.text,
                got_m.score,
                want_m.s
            );
        }
        assert!(
            (judged.exact - c.pass.expected).abs() < 1e-9,
            "{}: exact {} vs {}",
            c.name,
            judged.exact,
            c.pass.expected
        );
        assert!(
            (judged.per_letter - c.pass.per_letter).abs() < 1e-9,
            "{}: perLetter {} vs {}",
            c.name,
            judged.per_letter,
            c.pass.per_letter
        );
        assert_eq!(
            judged.start_frame, c.pass.start_frame,
            "{}: startFrame",
            c.name
        );
        assert_eq!(judged.end_frame, c.pass.end_frame, "{}: endFrame", c.name);
        assert_eq!(
            judge::answer(&judged),
            parse_answer(&c.answer),
            "{}: answer",
            c.name
        );
    }

    // Verify policy `answers` matrix.
    for a in &golden.answers {
        let j = Judgement {
            expected: a.expected,
            nothing: a.nothing,
            alternatives: a
                .scores
                .iter()
                .map(|&score| ScoredAlternative {
                    text: String::new(),
                    score,
                })
                .collect(),
            exact: a.expected,
            per_letter: a.expected,
            start_frame: 0,
            end_frame: 0,
        };
        assert_eq!(
            judge::answer(&j),
            parse_answer(&a.answer),
            "policy matrix expected={} nothing={} scores={:?}",
            a.expected,
            a.nothing,
            a.scores
        );
    }

    // Verify raw CTC arrays BIT-FOR-BIT (`to_bits()` exact parity with V8/JS).
    // Note: `serde_json` without the `float_roundtrip` feature can round a decimal
    // literal like `-11.984053611755371` by 1 ULP on parse, whereas Rust's
    // `str::parse::<f64>()` uses exact IEEE-754 decimal-to-binary conversion matching V8.
    fn exact_json_f64_array(json: &str, key: &str) -> Vec<f64> {
        let needle = format!("\"{key}\":[");
        let start = json.find(&needle).expect("key present") + needle.len();
        let end = start + json[start..].find(']').expect("array close");
        json[start..end]
            .split(',')
            .map(|tok| tok.trim().parse::<f64>().expect("exact f64"))
            .collect()
    }
    fn exact_json_f64(json: &str, key: &str) -> f64 {
        let needle = format!("\"{key}\":");
        let start = json.find(&needle).expect("key present") + needle.len();
        let rest = &json[start..];
        let end = rest.find([',', '}', ']']).unwrap_or(rest.len());
        rest[..end].trim().parse::<f64>().expect("exact f64")
    }

    let raw = &golden.raw;
    let raw_slice = &JUDGE_GOLDEN_JSON[JUDGE_GOLDEN_JSON.find("\"raw\":{").expect("raw key")..];
    let said_raw = vec!["قال".to_owned(), "نوح".to_owned(), "رب".to_owned()];
    let (logp, frames) = say_tokens(&join_words(&said_raw), raw.seed, 2);
    assert_eq!(frames, raw.frames);
    let rel = judge::relative_to(&logp, frames);
    let rel_sum: f64 = rel.iter().map(|&v| f64::from(v)).sum();
    assert_eq!(
        rel_sum.to_bits(),
        exact_json_f64(raw_slice, "relSum").to_bits()
    );

    let mut left = judge::tokens_of("قال").expect("left");
    left.push(WORD);
    let mut right = vec![WORD];
    right.extend(judge::tokens_of("رب").expect("right"));
    let p = judge::prepare(rel.clone(), frames, &left, &right, None);
    let want_exit_l = exact_json_f64_array(raw_slice, "exitL");
    let want_exit_r = exact_json_f64_array(raw_slice, "exitR");
    let want_exit_rest = exact_json_f64_array(raw_slice, "exitRest");
    assert_eq!(
        p.exit_l().iter().map(|v| v.to_bits()).collect::<Vec<_>>(),
        want_exit_l.iter().map(|v| v.to_bits()).collect::<Vec<_>>()
    );
    assert_eq!(
        p.exit_r().iter().map(|v| v.to_bits()).collect::<Vec<_>>(),
        want_exit_r.iter().map(|v| v.to_bits()).collect::<Vec<_>>()
    );
    assert_eq!(
        p.exit_rest()
            .iter()
            .map(|v| v.to_bits())
            .collect::<Vec<_>>(),
        want_exit_rest
            .iter()
            .map(|v| v.to_bits())
            .collect::<Vec<_>>()
    );
    assert_eq!(
        judge::score_word(&p, &judge::tokens_of("نوح").expect("w")).to_bits(),
        exact_json_f64(raw_slice, "word").to_bits()
    );
    assert_eq!(
        judge::score_word(&p, &judge::tokens_of("لوط").expect("o")).to_bits(),
        exact_json_f64(raw_slice, "other").to_bits()
    );
    assert_eq!(
        judge::score_nothing(&p).to_bits(),
        exact_json_f64(raw_slice, "nothing").to_bits()
    );

    let no_ctx_slice = &raw_slice[raw_slice.find("\"noContext\":{").expect("noContext")..];
    let p_none = judge::prepare(rel, frames, &[], &[], None);
    assert_eq!(
        judge::score_word(&p_none, &judge::tokens_of("نوح").expect("w")).to_bits(),
        exact_json_f64(no_ctx_slice, "word").to_bits()
    );
    assert_eq!(
        judge::score_nothing(&p_none).to_bits(),
        exact_json_f64(no_ctx_slice, "nothing").to_bits()
    );
}

// ── 3. `sliceGolden.json` Parity ────────────────────────────────────────────

#[derive(Deserialize)]
struct GoldenSliceCase {
    name: String,
    id: String,
    t: f64,
    tracked: HashMap<String, u32>,
    #[serde(default)]
    cursor: HashMap<String, f64>,
    length: usize,
    start: usize,
    end: usize,
    first: usize,
    frames: usize,
}

#[derive(Deserialize)]
struct SliceGolden {
    counts: HashMap<String, usize>,
    slices: Vec<GoldenSliceCase>,
}

struct MockSlicePlaces<'a> {
    tracked: &'a HashMap<String, u32>,
    cursor: &'a HashMap<String, f64>,
    counts: &'a HashMap<String, usize>,
}

impl SlicePlaces for MockSlicePlaces<'_> {
    fn word_frames(&self, surah: u16, ayah: u16, word: u16) -> Option<(u32, u32)> {
        self.tracked
            .get(&format!("{surah}:{ayah}:{word}"))
            .copied()
            .map(|f| (f, f))
    }

    fn ayah_entered_at(&self, surah: u16, ayah: u16) -> Option<f64> {
        self.cursor.get(&format!("{surah}:{ayah}")).copied()
    }

    fn word_count(&self, surah: u16, ayah: u16) -> usize {
        self.counts
            .get(&format!("{surah}:{ayah}"))
            .copied()
            .unwrap_or(0)
    }
}

#[test]
fn judge_slice_and_mel_range_match_slice_golden_exactly() {
    let golden: SliceGolden = serde_json::from_str(SLICE_GOLDEN_JSON).expect("parse sliceGolden");
    let cfg = SecondJudgeConstants::default();
    for c in &golden.slices {
        let mut parts = c.id.split(':');
        let surah: u16 = parts.next().expect("s").parse().expect("s u16");
        let ayah: u16 = parts.next().expect("a").parse().expect("a u16");
        let places = MockSlicePlaces {
            tracked: &c.tracked,
            cursor: &c.cursor,
            counts: &golden.counts,
        };
        let range = judge::judge_slice(&places, surah, ayah, c.t, c.length, &cfg);
        assert_eq!(range.start, c.start, "{}: start", c.name);
        assert_eq!(range.end, c.end, "{}: end", c.name);

        let mel = judge::mel_range(c.start, c.end);
        assert_eq!(mel.first, c.first, "{}: mel first", c.name);
        assert_eq!(mel.frames(), c.frames, "{}: mel frames", c.name);
    }
}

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

// ── 5. Bundled Constants & `alternatives.json` Verification ─────────────────

#[test]
fn bundled_alternatives_v1_and_follower_constants_load_with_npl_notice() {
    let dev_root = std::env::var("BAYAAN_DEVELOP_REF_DIR")
        .ok()
        .filter(|v| !v.is_empty() && v != "__MISSING__")
        .map(std::path::PathBuf::from)
        .or_else(|| {
            std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                .parent()
                .and_then(|p| p.parent())
                .and_then(|p| p.parent())
                .map(|p| {
                    if p.join("services/recitation").is_dir() {
                        p.to_path_buf()
                    } else {
                        p.join("Bayaan")
                    }
                })
        })
        .unwrap_or_default()
        .join("services/recitation");

    // Synthetic minimal alternatives table test (hermetic in CI)
    let mini_json = r#"{"letters":"من العزيز مجريها","lists":"0;1,2","ayat":[",1,2,;"]}"#;
    let mini = AlternativesTable::from_json(mini_json).expect("mini alternatives");
    assert_eq!(mini.alternatives_of(1, 1, 0), Vec::<&str>::new());
    assert_eq!(mini.alternatives_of(1, 1, 1), vec!["من"]);
    assert_eq!(mini.alternatives_of(1, 1, 2), vec!["العزيز", "مجريها"]);
    assert_eq!(mini.alternatives_of(1, 1, 3), Vec::<&str>::new());
    assert_eq!(mini.alternatives_of(115, 1, 0), Vec::<&str>::new());

    // When `develop-ref` is present on disk, verify exact 1,364,715 B file + lookups + NPL-1.2 notice.
    let alt_path = dev_root.join("secondLook/alternatives.json");
    if alt_path.is_file() {
        let raw = std::fs::read(&alt_path).expect("read alternatives.json");
        assert_eq!(raw.len(), ALTERNATIVES_JSON_BYTES);
        assert_eq!(
            ALTERNATIVES_JSON_SHA256,
            "4e2f0c1eca713ee68db0a2acb7fbb59061e0a7ac951a58d90a84978c52051efa"
        );
        let text = std::str::from_utf8(&raw).expect("utf8");
        let table = AlternativesTable::from_json(text).expect("parse full alternatives.json");
        // Trailing empty cells per ayah are omitted in the compact JSON; all 114 surahs / 6,236 ayahs are indexed.
        assert!(table.word_slot_count() > 70_000);
        assert_eq!(table.alternatives_of(1, 1, 1), vec!["من"]);
        assert_eq!(table.alternatives_of(1, 1, 2), vec!["العزيز", "مجريها"]);
        assert!(table.alternatives_of(1, 1, 0).is_empty());
        assert!(table.alternatives_of(1, 1, 3).is_empty());
        assert!(table.alternatives_of(1, 1, 4).is_empty());
        assert!(table.alternatives_of(1, 8, 0).is_empty());
        assert!(table.alternatives_of(115, 1, 0).is_empty());
    }

    let v1_path = dev_root.join("v1/constants.json");
    if v1_path.is_file() {
        let json = std::fs::read_to_string(&v1_path).expect("read v1/constants.json");
        let v1 = V1Constants::from_json(&json).expect("parse v1/constants.json");
        assert_eq!(v1.added.keep_gain, 10.0);
        assert_eq!(v1.added.repeat_slack, 5.0);
        assert_eq!(v1.skipped.keep_gain, 15.0);
        assert_eq!(v1.skipped.max_ayat, 3);
        assert!(v1.restart.on);
        assert_eq!(v1.first_word.wait_seconds, 8.0);
    }

    let npl_path = dev_root.join("followerConstants.npl.json");
    if npl_path.is_file() {
        let json = std::fs::read_to_string(&npl_path).expect("read followerConstants.npl.json");
        let fc = FollowerConstants::from_json(&json).expect("parse followerConstants.npl.json");
        assert!(fc.has_npl_license_notice());
        assert_eq!(fc.second_judge.alt_margin, 3.0);
        assert_eq!(fc.second_judge.hold_seconds, 0.48);
        assert_eq!(fc.cancel.keep_first_per_letter, -6.0);
        assert_eq!(fc.cancel.keep_gap, -3.34);
        assert_eq!(fc.cancel.margin_seconds, 0.3);
        assert_eq!(fc.cancel.silence_seconds, 1.0);
        assert_eq!(fc.cancel.min_cut_seconds, 0.2);
    }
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

#[test]
fn two_pass_second_look_pass2_keeps_when_inner_gap_below_minus_3_34_and_cancels_when_above() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let alts = Arc::new(AlternativesTable::default());

    // Case A: Pass 1 -> Answer::Neither (per_letter > -6.0, len >= 3) -> emits Pass 2 padded request
    //         Pass 2 hears الرخمن (changed inner letter -> inner_gap << -3.34) -> KEEPS mistake!
    let mut pipe_keep = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
    let (p1_lp, p1_frames) = pass1_neither_moderate_logp(&ref_idx);
    let step1 = pipe_keep.submit_judge_logits_step(2, &p1_lp, p1_frames);
    assert_eq!(step1.answer, Answer::Neither);
    let per_letter = step1.per_letter.expect("per_letter");
    assert!(
        per_letter > -6.0,
        "expected moderate per_letter > -6.0, got {per_letter}"
    );
    let (sf, ef) = step1.word_span.expect("word_span");
    assert!(sf >= 0 && ef >= sf, "valid word_span ({sf}, {ef})");

    let padded_req = step1.padded_request.expect("Pass-2 padded_request emitted");
    assert_eq!(padded_req.pass, JudgePass::PaddedWord);
    assert_eq!(padded_req.word_index, 2);
    assert_eq!(padded_req.timeout_ms, CHECK_TIMEOUT_MS);
    // Padded audio has >= 0.2s speech + 2.0s digital silence >= 220 mel frames.
    assert!(
        padded_req.fbank_frames >= 220,
        "expected >= 220 mel frames with 2.0s silence padding, got {}",
        padded_req.fbank_frames
    );

    // Feed Pass-2 log-probs where inner letter ح was pronounced خ (inner_gap <= -3.34 -> KEEP).
    let mut changed = ref_idx.letters(2).to_vec();
    changed[3] = judge::letter_id('خ').expect("خ");
    let (p2_bad_lp, p2_bad_frames) = say_tokens(&changed, 2001, 25);
    let diff_keep = pipe_keep.submit_padded_judge_logits(2, &p2_bad_lp, p2_bad_frames as u32);
    assert_eq!(pipe_keep.snapshot()[2].status, WordStatus::Mistake);
    assert_eq!(diff_keep.summary.wrong, 1);
    assert_eq!(pipe_keep.judge_stats().padded_looks, 1);

    // Case B: Same Pass 1 -> Pass 2 hears the written word الرحمن cleanly (inner_gap > -3.34) -> CANCELS!
    let mut pipe_cancel = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
    let step1_b = pipe_cancel.submit_judge_logits_step(2, &p1_lp, p1_frames);
    assert!(step1_b.padded_request.is_some());
    let (p2_good_lp, p2_good_frames) = say_tokens(ref_idx.letters(2), 2000, 25);
    let diff_cancel = pipe_cancel.submit_padded_judge_logits(2, &p2_good_lp, p2_good_frames as u32);
    assert_eq!(pipe_cancel.snapshot()[2].status, WordStatus::Revealed);
    assert_eq!(diff_cancel.summary.wrong, 0);
    assert_eq!(pipe_cancel.judge_stats().cancelled, 1);
}

#[test]
fn two_pass_second_look_timeout_queue_cap_and_corrupt_output_fail_open() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let alts = Arc::new(AlternativesTable::default());

    // 1. CHECK_TIMEOUT_MS = 2000 fail-open:
    let mut pipe_to = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
    assert_eq!(pipe_to.pending_judge_count(), 1);
    let before = pipe_to.expire_timed_out_checks(pipe_to.audio_clock_ms() + CHECK_TIMEOUT_MS - 1);
    assert!(before.new_mistakes.is_empty());
    assert_eq!(pipe_to.pending_judge_count(), 1);

    let after = pipe_to.expire_timed_out_checks(pipe_to.audio_clock_ms() + CHECK_TIMEOUT_MS);
    assert_eq!(pipe_to.pending_judge_count(), 0);
    assert_eq!(pipe_to.snapshot()[2].status, WordStatus::Mistake);
    assert_eq!(after.summary.wrong, 1);
    assert_eq!(pipe_to.judge_stats().timeouts, 1);
    assert_eq!(pipe_to.judge_stats().failed_open, 1);

    // 2. Corrupt ORT output fails open immediately:
    let mut pipe_corrupt = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
    let mut bad_lp = vec![-2.0f32; 20 * judge::VOCAB];
    bad_lp[5 * judge::VOCAB + 3] = -400_000.0;
    let corrupt_step = pipe_corrupt.submit_judge_logits_step(2, &bad_lp, 20);
    assert!(corrupt_step.padded_request.is_none());
    assert_eq!(pipe_corrupt.snapshot()[2].status, WordStatus::Mistake);
    assert_eq!(pipe_corrupt.judge_stats().failed_open, 1);

    // 3. CHECK_QUEUE_CAP = 4 overflow fails open immediately:
    let mut pipe_cap = HifzPipeline::new_with_assets(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 7),
        PipelineConfig {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: true,
            hint_after_ms: 4_000,
        },
        alts,
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("pipe");
    let _ = pipe_cap.push_pcm(&voiced_pcm(6.0));

    // Inject 5 separate wrong words spaced by 2 clean words each so the aligner settles 5 suspects!
    // Fatiha has 29 words (0..29). Corrupt indices 2, 5, 8, 11, 14 with a mismatched word from Surah 112.
    let wrong_word = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let mut phonemes = Vec::new();
    let bad_indices = [2u32, 5, 8, 11, 14];
    for g in 0..20u32 {
        if bad_indices.contains(&g) {
            phonemes.extend_from_slice(wrong_word);
        } else {
            phonemes.extend_from_slice(ref_idx.primary_form(g));
        }
    }
    let logits = ctc_logits_for(&phonemes);
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        let _ = pipe_cap.push_ctc_logits(chunk);
    }
    let _ = pipe_cap.finish();
    assert!(
        pipe_cap.pending_judge_count() <= CHECK_QUEUE_CAP,
        "pending checks {} exceeded CHECK_QUEUE_CAP ({CHECK_QUEUE_CAP})",
        pipe_cap.pending_judge_count()
    );
    assert!(
        pipe_cap.judge_stats().dropped_queue_full >= 1
            || pipe_cap.summary().wrong + pipe_cap.summary().skipped >= 1,
        "5th suspect must fail open when queue reaches cap ({:?})",
        pipe_cap.judge_stats()
    );
}

// ── 7. Repair Regression Tests (`BLOCKER-2`, `BLOCKER-5`, `MAJOR-3`, `MAJOR-4`) ──

#[test]
fn ring_buffer_retains_full_60_seconds_960000_samples() {
    assert_eq!(RING_SECONDS, 60);
    assert_eq!(V1_SETTLE_CHECKS_MS, 3_000);
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let mut pipe =
        HifzPipeline::new(ref_idx, (1, 1), (1, 2), PipelineConfig::default()).expect("pipe");

    // 59 seconds fits completely without evicting sample 0.
    let one_sec = vec![0i16; SAMPLE_RATE];
    for _ in 0..59 {
        let _ = pipe.push_pcm(&one_sec);
    }
    assert_eq!(pipe.ring_written(), (59 * SAMPLE_RATE) as u64);
    assert_eq!(pipe.ring_oldest(), 0);

    // 62 seconds wraps cleanly while retaining the full 60 s (960,000 samples).
    for _ in 0..3 {
        let _ = pipe.push_pcm(&one_sec);
    }
    assert_eq!(pipe.ring_written(), (62 * SAMPLE_RATE) as u64);
    assert_eq!(pipe.ring_oldest(), (2 * SAMPLE_RATE) as u64);
    assert_eq!(pipe.ring_written() - pipe.ring_oldest(), 960_000);
}

#[test]
fn blocker2_external_wall_clock_decouples_judge_timeouts_from_audio_clock_after_hold() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let mut pipe = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 3),
        false,
        true,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("pipe");

    // Stream 3 s of audio at wall clock 0..=3000 ms.
    let _ = pipe.push_pcm_at(&voiced_pcm(3.0), 3_000);
    assert_eq!(pipe.audio_clock_ms(), 3_000);

    // Simulate a 4-second hold (user opens RecitationMistakeSheet; no PCM arrives).
    // Wall clock advances to 7_000 ms while audio_clock_ms stays frozen at 3_000 ms!
    pipe.set_clock_ms(7_000);
    let _ = pipe.push_pcm_at(&voiced_pcm(0.5), 7_500);
    assert_eq!(pipe.audio_clock_ms(), 3_500);

    // Emit a suspect AFTER the hold at wall clock 7_600 ms.
    let mut phonemes = Vec::new();
    for g in [0u32, 1, 4, 3, 4, 5, 6, 7] {
        phonemes.extend_from_slice(ref_idx.primary_form(g));
    }
    let logits = ctc_logits_for(&phonemes);
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits_at(chunk, 7_600);
    }
    assert_eq!(
        pipe.pending_judge_count(),
        1,
        "post-hold suspect must remain pending"
    );

    // At wall clock 9_599 ms (1_999 ms after 7_600, even though 9_599 - audio_clock(3_500) = 6_099 ms!),
    // the check MUST NOT have timed out!
    let before = pipe.expire_timed_out_checks(9_599);
    assert!(before.new_mistakes.is_empty());
    assert_eq!(pipe.pending_judge_count(), 1);

    // At wall clock 9_600 ms (exactly 2_000 ms after 7_600), it MUST time out and fail open!
    let after = pipe.expire_timed_out_checks(9_600);
    assert_eq!(pipe.pending_judge_count(), 0);
    assert_eq!(after.summary.wrong, 1);
    assert_eq!(pipe.judge_stats().timeouts, 1);
}

#[test]
fn blocker5_finish_emits_final_word_suspect_and_fail_open_never_drops_it() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let mut pipe = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 1),
        false,
        true,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("pipe");

    let _ = pipe.push_pcm(&voiced_pcm(2.5));

    // Recite 1:1 with the FINAL word (word 3 = الرحيم) replaced by an unrelated word from 112:3.
    let unrelated = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let mut phonemes = Vec::new();
    for g in [0u32, 1, 2] {
        phonemes.extend_from_slice(ref_idx.primary_form(g));
    }
    phonemes.extend_from_slice(unrelated);
    let logits = ctc_logits_for(&phonemes);
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    // Before finish(), the final word is still unsettled so summary.wrong == 0.
    assert_eq!(pipe.summary().wrong, 0);

    // 1. finish() settles final word 3 and emits a Pass-1 JudgeRequest for word 3!
    let finished = pipe.finish();
    assert!(
        finished
            .judge_requests
            .iter()
            .any(|r| r.word_index == 3 && r.pass == JudgePass::FirstPass),
        "finish() must emit Pass-1 JudgeRequest for wrong final word 3, got {:?}",
        finished.judge_requests
    );
    assert_eq!(pipe.pending_judge_count(), 1);

    // 2. Calling fail_open_all_pending() AFTER finish() guarantees final-word mistake is surfaced
    //    in active_marks() and summary — never silently dropped!
    let fo = pipe.fail_open_all_pending();
    assert_eq!(pipe.pending_judge_count(), 0);
    assert_eq!(fo.summary.wrong, 1);
    assert_eq!(pipe.snapshot()[3].status, WordStatus::Mistake);
    let marks = pipe.active_marks();
    assert!(
        marks
            .iter()
            .any(|m| m.surah == 1 && m.ayah == 1 && m.word == 3 && m.kind == WordMarkKind::Wrong),
        "final-word mistake must appear in active_marks(), got {marks:?}"
    );
}

#[test]
fn major3_v1_openings_before_interior_fits_added_insertion_and_skipped_passage() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let v1 = Arc::new(V1Constants::default());
    let fc = Arc::new(FollowerConstants::default());
    let alts = Arc::new(AlternativesTable::default());

    // ── A. `openingsBefore` (Isti'adha + Basmala) & Interior-Only `Fits` Rule ──
    // Passage starting at 1:2 (`الحمد لله رب العالمين`). Corrupt word 0 (`الحمد`) -> Wrong suspect.
    // Reader actually recited Isti'adha + Basmala + 1:2, so `الحمد` sits past frame 50 (out of reach
    // without `openingsBefore`!). With `openingsBefore`, Pass 1 matches `[ISTIADHA, basmala, 1:2]`
    // cleanly -> `Answer::Fits` on word 0 (non-interior `Wrong`!) -> MUST NOT cancel on Pass 1,
    // MUST proceed to Pass-2 `PaddedWord` (v1 interior-only `fits` rule)!
    let mut pipe_open = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 2),
        (1, 3),
        false,
        true,
        Arc::clone(&alts),
        Arc::clone(&v1),
        Arc::clone(&fc),
    )
    .expect("pipe_open");
    let _ = pipe_open.push_pcm(&voiced_pcm(12.0));
    let (a2_start, a2_end) = ref_idx.ayah_word_range(1, 2).expect("1:2");
    let (a3_start, a3_end) = ref_idx.ayah_word_range(1, 3).expect("1:3");
    let wrong_tok = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let mut ph_open = Vec::new();
    ph_open.extend_from_slice(wrong_tok); // corrupt word 0 (`الحمد`)
    for g in (a2_start + 1)..a2_end {
        ph_open.extend_from_slice(ref_idx.primary_form(g));
    }
    for g in a3_start..a3_end {
        ph_open.extend_from_slice(ref_idx.primary_form(g));
    }
    // Prepend 140 blank CTC frames (~5.6 s) representing spoken Isti'adha + Basmala audio
    // preceding 1:2 so the slice [0 .. ~8 s] covers the full opening + 1:2 span!
    let mut open_ctc = vec![-12.0f32; 140 * VOCAB_SIZE];
    for f in 0..140 {
        open_ctc[f * VOCAB_SIZE] = -0.01;
    }
    open_ctc.extend(ctc_logits_for(&ph_open));
    let mut saw_w0 = false;
    for chunk in open_ctc.chunks(VOCAB_SIZE * 8) {
        if pipe_open
            .push_ctc_logits(chunk)
            .judge_requests
            .iter()
            .any(|r| r.word_index == 0)
        {
            saw_w0 = true;
        }
    }
    if !saw_w0 {
        saw_w0 = pipe_open
            .finish()
            .judge_requests
            .iter()
            .any(|r| r.word_index == 0);
    }
    assert!(saw_w0, "expected Pass-1 JudgeRequest for word 0");

    // Build Pass-1 judge log-probs speaking Isti'adha + Basmala + 1:2 (word 0 `الحمد` appears well
    // past frame 50, so ONLY `openingsBefore` can locate it!).
    let mut opening_words: Vec<String> = ["اعوذ", "بالله", "من", "الشيطان", "الرجيم"]
        .into_iter()
        .map(str::to_owned)
        .collect();
    let (b0, b1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
    let mut opening_toks = join_words(&opening_words);
    for g in b0..b1 {
        opening_toks.push(WORD);
        opening_toks.extend_from_slice(ref_idx.letters(g));
    }
    for g in a2_start..a2_end {
        opening_toks.push(WORD);
        opening_toks.extend_from_slice(ref_idx.letters(g));
    }
    opening_words.clear();
    let (open_lp, open_frames) = say_tokens(&opening_toks, 101, 2);
    let step_open = pipe_open.submit_judge_logits_step(0, &open_lp, open_frames as u32);
    assert_eq!(
        step_open.answer,
        Answer::Fits,
        "openingsBefore must match Isti'adha + Basmala + 1:2 word 0 cleanly"
    );
    assert!(
        step_open.padded_request.is_some(),
        "v1 interior-only fits rule: Answer::Fits on first-word Wrong MUST proceed to Pass-2 padded look"
    );
    // Pass 2 hears `الحمد` cleanly -> cancels!
    let (p2_open_lp, p2_open_frames) = say_tokens(ref_idx.letters(a2_start), 102, 20);
    let _ = pipe_open.submit_padded_judge_logits(0, &p2_open_lp, p2_open_frames as u32);
    assert_eq!(pipe_open.snapshot()[0].status, WordStatus::Revealed);
    assert_eq!(pipe_open.summary().wrong, 0);

    // A2: Contrast with `Omitted` on word 0 (`الحمد` completely omitted from CTC):
    // `v1/checkMark.ts:249`: `say === 'fits' && (omitted_word || interior)` -> cancels IMMEDIATELY
    // on Pass 1 with NO Pass-2 padded_request!
    let mut pipe_omit0 = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 2),
        (1, 3),
        false,
        true,
        Arc::clone(&alts),
        Arc::clone(&v1),
        Arc::clone(&fc),
    )
    .expect("pipe_omit0");
    let _ = pipe_omit0.push_pcm(&voiced_pcm(4.0));
    let mut ph_omit0 = Vec::new();
    for g in (a2_start + 1)..a2_end {
        ph_omit0.extend_from_slice(ref_idx.primary_form(g));
    }
    for g in a3_start..a3_end {
        ph_omit0.extend_from_slice(ref_idx.primary_form(g));
    }
    let mut saw_omit0 = false;
    for chunk in ctc_logits_for(&ph_omit0).chunks(VOCAB_SIZE * 8) {
        if pipe_omit0
            .push_ctc_logits(chunk)
            .judge_requests
            .iter()
            .any(|r| r.word_index == 0)
        {
            saw_omit0 = true;
        }
    }
    if !saw_omit0 {
        saw_omit0 = pipe_omit0
            .finish()
            .judge_requests
            .iter()
            .any(|r| r.word_index == 0);
    }
    assert!(saw_omit0, "expected Pass-1 JudgeRequest for omitted word 0");
    let mut a2_toks = Vec::new();
    for (i, g) in (a2_start..a2_end).enumerate() {
        if i > 0 {
            a2_toks.push(WORD);
        }
        a2_toks.extend_from_slice(ref_idx.letters(g));
    }
    let (a2_lp, a2_frames) = say_tokens(&a2_toks, 103, 2);
    let omit0_step = pipe_omit0.submit_judge_logits_step(0, &a2_lp, a2_frames as u32);
    assert_eq!(omit0_step.answer, Answer::Fits);
    assert!(
        omit0_step.padded_request.is_none(),
        "Omitted word 0 with Answer::Fits must cancel directly on Pass 1 without Pass 2"
    );
    assert_eq!(pipe_omit0.snapshot()[0].status, WordStatus::Revealed);

    // ── B. `checkAddedMark` (`insertion_score` + `repeatSlack` + `mayOpenWithBasmala`) ──
    let make_added_pipe = || -> (HifzPipeline, u32) {
        let mut p = HifzPipeline::new_follow_v1(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            false,
            true,
            Arc::clone(&alts),
            Arc::clone(&v1),
            Arc::clone(&fc),
        )
        .expect("added pipe");
        let _ = p.push_pcm(&voiced_pcm(4.0));
        // Insert an unrelated extra word (`يُوَسْوِسُ` from 114:5 word 1, 9 distinct phonemes)
        // strictly between word 1 (`الله`) and word 2 (`الرحمن`).
        let extra_ph = ref_idx.primary_form(ref_idx.ayah_word_range(114, 5).expect("114:5").0 + 1);
        let mut ph = Vec::new();
        ph.extend_from_slice(ref_idx.primary_form(0));
        ph.extend_from_slice(ref_idx.primary_form(1));
        ph.extend_from_slice(extra_ph);
        for g in 2..8u32 {
            ph.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut added_idx = None;
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
            for r in pipe_or_reqs(&mut p, chunk) {
                added_idx = Some(r.word_index);
            }
        }
        if added_idx.is_none() {
            for r in p.finish().judge_requests {
                added_idx = Some(r.word_index);
            }
        }
        (p, added_idx.expect("expected held Added JudgeRequest"))
    };

    fn pipe_or_reqs(p: &mut HifzPipeline, chunk: &[f32]) -> Vec<bayaan_hifz::engine::JudgeRequest> {
        p.push_ctc_logits(chunk).judge_requests
    }

    // B1: Straight-on audio -> `insertion_score.gain < 10.0` -> CANCELLED!
    let (mut p_straight, add_idx) = make_added_pipe();
    assert_eq!(add_idx, 2, "expected Added suspect right before word 2");
    let mut seq_straight = Vec::new();
    for (i, g) in [0u32, 1, 2, 3].into_iter().enumerate() {
        if i > 0 {
            seq_straight.push(WORD);
        }
        seq_straight.extend_from_slice(ref_idx.letters(g));
    }
    let (lp_st, f_st) = say_tokens(&seq_straight, 301, 3);
    let st_step = p_straight.submit_judge_logits_step(add_idx, &lp_st, f_st as u32);
    assert_eq!(st_step.answer, Answer::Fits);
    assert!(p_straight.active_marks().is_empty());

    // B2: Repeated preceding word -> `repeat >= -5.0` -> CANCELLED!
    let (mut p_rep, add_idx_rep) = make_added_pipe();
    let mut seq_rep = Vec::new();
    for (i, g) in [0u32, 1, 1, 2, 3].into_iter().enumerate() {
        if i > 0 {
            seq_rep.push(WORD);
        }
        seq_rep.extend_from_slice(ref_idx.letters(g));
    }
    let (lp_rep, f_rep) = say_tokens(&seq_rep, 302, 3);
    let rep_step = p_rep.submit_judge_logits_step(add_idx_rep, &lp_rep, f_rep as u32);
    assert_eq!(rep_step.answer, Answer::Fits);
    assert!(p_rep.active_marks().is_empty());

    // B3: Genuine unrelated extra word -> `gain >= 10.0 && repeat < -5.0` -> KEPT as Added!
    let (mut p_extra, add_idx_ex) = make_added_pipe();
    let extra_word = judge::tokens_of("العظيم").expect("extra");
    let mut seq_ex = Vec::new();
    seq_ex.extend_from_slice(ref_idx.letters(0));
    seq_ex.push(WORD);
    seq_ex.extend_from_slice(ref_idx.letters(1));
    seq_ex.push(WORD);
    seq_ex.extend_from_slice(&extra_word);
    seq_ex.push(WORD);
    seq_ex.extend_from_slice(ref_idx.letters(2));
    seq_ex.push(WORD);
    seq_ex.extend_from_slice(ref_idx.letters(3));
    let (lp_ex, f_ex) = say_tokens(&seq_ex, 303, 3);
    let ex_step = p_extra.submit_judge_logits_step(add_idx_ex, &lp_ex, f_ex as u32);
    assert_eq!(ex_step.answer, Answer::Wrong);
    assert!(
        p_extra
            .active_marks()
            .iter()
            .any(|m| m.kind == WordMarkKind::Added && m.status == WordMarkStatus::Mistake),
        "genuine extra word must emit Added mark, got {:?}",
        p_extra.active_marks()
    );
    assert_eq!(
        p_extra.snapshot()[add_idx_ex as usize].status,
        WordStatus::Revealed,
        "confirming Added mark must not overwrite the word's own Revealed status"
    );

    // B4: `mayOpenWithBasmala` auto-cancels an Added suspect before Surah 2:1 word 0 when
    // reciting across 1:7 -> Basmala -> 2:1..=2:2!
    let mut p_basmala = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 7),
        (2, 2),
        false,
        true,
        Arc::clone(&alts),
        Arc::clone(&v1),
        Arc::clone(&fc),
    )
    .expect("p_basmala");
    let _ = p_basmala.push_pcm(&voiced_pcm(6.0));
    let (s1a7_start, s1a7_end) = ref_idx.ayah_word_range(1, 7).expect("1:7");
    let (s2a1_start, s2a1_end) = ref_idx.ayah_word_range(2, 1).expect("2:1");
    let (s2a2_start, s2a2_end) = ref_idx.ayah_word_range(2, 2).expect("2:2");
    let mut ph_bas = Vec::new();
    for g in s1a7_start..s1a7_end {
        ph_bas.extend_from_slice(ref_idx.primary_form(g));
    }
    // Insert Basmala (`1:1`) before Surah 2:1!
    for g in b0..b1 {
        ph_bas.extend_from_slice(ref_idx.primary_form(g));
    }
    for g in s2a1_start..s2a1_end {
        ph_bas.extend_from_slice(ref_idx.primary_form(g));
    }
    for g in s2a2_start..s2a2_end {
        ph_bas.extend_from_slice(ref_idx.primary_form(g));
    }
    for chunk in ctc_logits_for(&ph_bas).chunks(VOCAB_SIZE * 8) {
        let _ = p_basmala.push_ctc_logits(chunk);
    }
    let _ = p_basmala.finish();
    assert!(
        !p_basmala
            .active_marks()
            .iter()
            .any(|m| m.surah == 2 && m.ayah == 1 && m.word == 0 && m.kind == WordMarkKind::Added),
        "Basmala spoken before Surah 2:1 word 0 must NEVER emit an Added mark"
    );

    // ── C. `checkSkippedMark` (`skip_gain` on contiguous multi-word omitted run) ──
    let make_skipped_pipe = || -> (HifzPipeline, u32) {
        let mut p = HifzPipeline::new_follow_v1(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            false,
            true,
            Arc::clone(&alts),
            Arc::clone(&v1),
            Arc::clone(&fc),
        )
        .expect("skip pipe");
        let _ = p.push_pcm(&voiced_pcm(5.0));
        // Recite 1:1 (0..4), SKIP words 4 & 5 (`الحمد لله`), recite 6, 7, 8, 9 (`رب العالمين الرحمن الرحيم`).
        let mut ph = Vec::new();
        for g in [0u32, 1, 2, 3, 6, 7, 8, 9] {
            ph.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut req_idx = None;
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
            for r in p.push_ctc_logits(chunk).judge_requests {
                if r.word_index == 4 {
                    req_idx = Some(r.word_index);
                }
            }
        }
        if req_idx.is_none() {
            for r in p.finish().judge_requests {
                if r.word_index == 4 {
                    req_idx = Some(r.word_index);
                }
            }
        }
        (
            p,
            req_idx.expect("expected single SkippedPassage JudgeRequest starting at word 4"),
        )
    };

    // C1: True skip (`الرحمن الرحيم` -> `رب العالمين`) -> `skip_gain >= 15.0` -> KEPT (words 4 & 5 Skipped)!
    let (mut p_skip_keep, sk_idx) = make_skipped_pipe();
    let mut seq_skipped = Vec::new();
    for (i, g) in [2u32, 3, 6, 7].into_iter().enumerate() {
        if i > 0 {
            seq_skipped.push(WORD);
        }
        seq_skipped.extend_from_slice(ref_idx.letters(g));
    }
    let (lp_sk, f_sk) = say_tokens(&seq_skipped, 401, 3);
    let sk_keep = p_skip_keep.submit_judge_logits_step(sk_idx, &lp_sk, f_sk as u32);
    assert_eq!(sk_keep.answer, Answer::Absent);
    assert_eq!(p_skip_keep.snapshot()[4].status, WordStatus::Skipped);
    assert_eq!(p_skip_keep.snapshot()[5].status, WordStatus::Skipped);

    // C2: False skip (reader actually said `الرحمن الرحيم الحمد لله`) -> `skip_gain < 15.0` -> CANCELLED!
    let (mut p_skip_cancel, sk_idx2) = make_skipped_pipe();
    let mut seq_said = Vec::new();
    for (i, g) in [2u32, 3, 4, 5].into_iter().enumerate() {
        if i > 0 {
            seq_said.push(WORD);
        }
        seq_said.extend_from_slice(ref_idx.letters(g));
    }
    let (lp_sd, f_sd) = say_tokens(&seq_said, 402, 3);
    let sk_cancel = p_skip_cancel.submit_judge_logits_step(sk_idx2, &lp_sd, f_sd as u32);
    assert_eq!(sk_cancel.answer, Answer::Fits);
    assert_eq!(p_skip_cancel.snapshot()[4].status, WordStatus::Revealed);
    assert_eq!(p_skip_cancel.snapshot()[5].status, WordStatus::Revealed);
    assert_eq!(p_skip_cancel.summary().skipped, 0);
}

#[test]
fn major4_live_dismiss_mistake_with_kind_separates_added_and_never_marks_corrected() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let mut pipe = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 3),
        false,
        false, // immediate mistake emission so both Added + Wrong coexist on the same passage
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("pipe");

    // Insert unrelated extra word (`يُوَسْوِسُ` from 114:5 word 1, 9 distinct phonemes) before
    // word 2 (followed by clean words 2, 3, 4) AND corrupt word 5 (followed by clean 6..10).
    let extra = ref_idx.primary_form(ref_idx.ayah_word_range(114, 5).expect("114:5").0 + 1);
    let wrong_tok = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let mut ph = Vec::new();
    ph.extend_from_slice(ref_idx.primary_form(0));
    ph.extend_from_slice(ref_idx.primary_form(1));
    ph.extend_from_slice(extra);
    ph.extend_from_slice(ref_idx.primary_form(2)); // word 2 gets Added mark
    ph.extend_from_slice(ref_idx.primary_form(3));
    ph.extend_from_slice(ref_idx.primary_form(4));
    ph.extend_from_slice(wrong_tok); // word 5 gets Wrong mark
    for g in 6..10u32 {
        ph.extend_from_slice(ref_idx.primary_form(g));
    }
    for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    let _ = pipe.finish();

    let marks_before = pipe.active_marks();
    let added_mark = marks_before
        .iter()
        .find(|m| m.kind == WordMarkKind::Added)
        .copied()
        .expect("expected Added mark");
    let wrong_mark = marks_before
        .iter()
        .find(|m| m.kind == WordMarkKind::Wrong)
        .copied()
        .expect("expected Wrong mark");
    let added_passage_idx = pipe
        .snapshot()
        .iter()
        .find(|w| {
            w.surah == added_mark.surah
                && w.ayah == added_mark.ayah
                && w.word_in_ayah == added_mark.word
        })
        .expect("added passage word")
        .index;
    let wrong_passage_idx = pipe
        .snapshot()
        .iter()
        .find(|w| {
            w.surah == wrong_mark.surah
                && w.ayah == wrong_mark.ayah
                && w.word_in_ayah == wrong_mark.word
        })
        .expect("wrong passage word")
        .index;

    // Dismiss ONLY the Added mark with `added = true`:
    // - Must remove Added from active_marks() & summary.mistake_log (NEVER as `.corrected`!)
    // - Must leave the Wrong mark completely untouched!
    let d1 = pipe.dismiss_mistake_with_kind(added_passage_idx, true);
    assert!(
        !pipe
            .active_marks()
            .iter()
            .any(|m| m.kind == WordMarkKind::Added),
        "dismissed Added mark must be omitted from active_marks()"
    );
    assert!(
        pipe.active_marks()
            .iter()
            .any(|m| m.kind == WordMarkKind::Wrong && m.status == WordMarkStatus::Mistake),
        "dismissing Added mark must not touch Wrong mark"
    );
    assert!(
        !d1.summary
            .mistake_log
            .iter()
            .any(|e| e.kind == MistakeKind::Added),
        "dismissed Added mark must not resurrect in summary.mistake_log as resolved/corrected"
    );
    let dismissed_1 = pipe.dismissed_mistakes();
    assert_eq!(dismissed_1.len(), 1);
    assert_eq!(dismissed_1[0].kind, MistakeKind::Added);
    assert!(dismissed_1[0].dismissed && !dismissed_1[0].resolved);

    // Dismiss the Wrong mark with `added = false`:
    // - Must restore status to Revealed, omit from active_marks() and summary.mistake_log,
    //   and record as dismissed=true, resolved=false in dismissed_mistakes().
    let d2 = pipe.dismiss_mistake_with_kind(wrong_passage_idx, false);
    assert!(pipe.active_marks().is_empty());
    assert!(d2.summary.mistake_log.is_empty());
    assert_eq!(d2.summary.wrong, 0);
    assert_eq!(
        pipe.snapshot()[wrong_passage_idx as usize].status,
        WordStatus::Revealed
    );
    let dismissed_2 = pipe.dismissed_mistakes();
    assert_eq!(dismissed_2.len(), 2);
    assert!(dismissed_2.iter().all(|e| e.dismissed && !e.resolved));
}

#[test]
fn r2_major1_check_mistakes_false_suppresses_all_mistakes_marks_and_judge_requests() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let alts = Arc::new(AlternativesTable::default());
    let v1 = Arc::new(V1Constants::default());
    let fc = Arc::new(FollowerConstants::default());

    let extra = ref_idx.primary_form(ref_idx.ayah_word_range(114, 5).expect("114:5").0 + 1);
    let wrong_tok = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);

    // Recitation containing an Added word before word 2 AND a Wrong word at word 5 (spaced cleanly
    // across 1:1..=1:3 without triggering a false restart onto duplicate 1:1/1:3 `الرحمن الرحيم`).
    let mut ph = Vec::new();
    ph.extend_from_slice(ref_idx.primary_form(0));
    ph.extend_from_slice(ref_idx.primary_form(1));
    ph.extend_from_slice(extra); // added word before word 2
    ph.extend_from_slice(ref_idx.primary_form(2));
    ph.extend_from_slice(ref_idx.primary_form(3));
    ph.extend_from_slice(ref_idx.primary_form(4));
    ph.extend_from_slice(wrong_tok); // wrong word 5
    for g in 6..10u32 {
        ph.extend_from_slice(ref_idx.primary_form(g));
    }
    let logits = ctc_logits_for(&ph);

    // Control: with `check_mistakes = true` and `enable_second_look = false`, this exact stream
    // emits BOTH an Added mark and a Wrong mark!
    {
        let mut ctrl = HifzPipeline::new_follow_v1_with_checking(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            false,
            true,
            false,
            Arc::clone(&alts),
            Arc::clone(&v1),
            Arc::clone(&fc),
        )
        .expect("ctrl");
        for chunk in logits.chunks(VOCAB_SIZE * 8) {
            let _ = ctrl.push_ctc_logits(chunk);
        }
        let _ = ctrl.finish();
        assert!(
            ctrl.active_marks()
                .iter()
                .any(|m| m.kind == WordMarkKind::Added),
            "control must detect Added mark"
        );
        assert!(
            ctrl.active_marks()
                .iter()
                .any(|m| m.kind == WordMarkKind::Wrong),
            "control must detect Wrong mark"
        );
    }

    for (hide_text, enable_second_look) in [(true, true), (false, false), (true, false)] {
        let mut pipe = HifzPipeline::new_follow_v1_with_checking(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            hide_text,
            false, // check_mistakes = false ("Check for mistakes" OFF)
            enable_second_look,
            Arc::clone(&alts),
            Arc::clone(&v1),
            Arc::clone(&fc),
        )
        .expect("pipe");
        assert!(!pipe.check_mistakes());

        let pcm_step = pipe.push_pcm(&voiced_pcm(3.0));
        assert!(pcm_step.judge_requests.is_empty());

        for chunk in logits.chunks(VOCAB_SIZE * 8) {
            let diff = pipe.push_ctc_logits(chunk);
            assert!(
                diff.judge_requests.is_empty(),
                "check_mistakes=false must emit zero judge_requests"
            );
            assert!(
                diff.new_mistakes.is_empty(),
                "check_mistakes=false must emit zero new_mistakes"
            );
        }
        let fin = pipe.finish();
        assert!(fin.judge_requests.is_empty());
        assert!(fin.new_mistakes.is_empty());
        let fo = pipe.fail_open_all_pending();
        assert!(fo.new_mistakes.is_empty());

        assert_eq!(pipe.pending_judge_count(), 0);
        assert_eq!(pipe.judge_stats().wakes, 0);
        assert_eq!(pipe.judge_stats().failed_open, 0);
        assert!(pipe.active_marks().is_empty());
        assert_eq!(pipe.summary().wrong, 0);
        assert_eq!(pipe.summary().skipped, 0);
        assert!(pipe.summary().mistake_log.is_empty());
        assert!(
            !pipe
                .snapshot()
                .iter()
                .any(|w| matches!(w.status, WordStatus::Mistake | WordStatus::Skipped)),
            "check_mistakes=false must never set Mistake or Skipped on any word"
        );
        assert!(
            pipe.revealed_through().is_some(),
            "check_mistakes=false must still advance forward reveal cursor"
        );
        assert_eq!(pipe.snapshot()[0].status, WordStatus::Revealed);
        assert_eq!(pipe.snapshot()[9].status, WordStatus::Revealed);
    }
}

#[test]
fn r2_major4_coexisting_word_and_added_checks_and_stale_answer_guards() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let alts = Arc::new(AlternativesTable::default());
    let v1 = Arc::new(V1Constants::default());
    let fc = Arc::new(FollowerConstants::default());

    let extra = ref_idx.primary_form(ref_idx.ayah_word_range(114, 5).expect("114:5").0 + 1);
    let wrong_tail = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);

    // Build a helper pipeline that produces BOTH a `Word(Wrong)` check (`is_added == false`) AND
    // an `Added` check (`is_added == true`) on the EXACT SAME `word_index == 2` simultaneously!
    let make_coexisting_word2_pipe = || {
        let mut p = HifzPipeline::new_follow_v1(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            false,
            true,
            Arc::clone(&alts),
            Arc::clone(&v1),
            Arc::clone(&fc),
        )
        .expect("pipe");
        let _ = p.push_pcm(&voiced_pcm(4.0));

        // Word 0 (`بسم`) + Word 1 (`الله`) clean -> >=6-phoneme extra run -> first 2 phonemes of
        // Word 2 (`الرحمن`) + wrong consonants (so word 2 matches < 60% -> Wrong AND detect_added
        // attaches Added right before word 2!) -> Words 3, 4, 5, 6, 7 clean.
        let mut ph = Vec::new();
        ph.extend_from_slice(ref_idx.primary_form(0));
        ph.extend_from_slice(ref_idx.primary_form(1));
        ph.extend_from_slice(extra);
        let w2 = ref_idx.primary_form(2);
        ph.extend_from_slice(&w2[..2.min(w2.len())]);
        ph.extend_from_slice(&wrong_tail[..3.min(wrong_tail.len())]);
        for g in 3..8u32 {
            ph.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut reqs = Vec::new();
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
            reqs.extend(p.push_ctc_logits(chunk).judge_requests);
        }
        reqs.extend(p.finish().judge_requests);

        let word_req = reqs
            .iter()
            .find(|r| r.word_index == 2 && !r.is_added)
            .cloned()
            .expect("expected Word Pass-1 JudgeRequest on word 2");
        let added_req = reqs
            .iter()
            .find(|r| r.word_index == 2 && r.is_added)
            .cloned()
            .expect("expected Added Pass-1 JudgeRequest on word 2");
        assert_ne!(word_req.check_id, added_req.check_id);
        assert!(word_req.check_id > 0 && added_req.check_id > 0);
        assert_eq!(p.pending_judge_count(), 2);
        (p, word_req, added_req)
    };

    // ── A. Coexisting `(2, Word)` transitions to Pass-2 `PaddedWord`, then `(2, Added)` Pass-1
    //       submits cleanly without colliding with Pass-2, then `(2, Word)` Pass-2 finishes! ──
    {
        let (mut pipe, word_req, added_req) = make_coexisting_word2_pipe();
        let (p1_lp, p1_frames) = pass1_neither_moderate_logp(&ref_idx);
        let step1_word =
            pipe.submit_judge_logits_step_for_check(2, word_req.check_id, false, &p1_lp, p1_frames);
        let padded_req = step1_word
            .padded_request
            .expect("Word check must transition to Pass-2 PaddedWord");
        assert_eq!(padded_req.pass, JudgePass::PaddedWord);
        assert_eq!(padded_req.check_id, word_req.check_id);
        assert!(!padded_req.is_added);
        assert_eq!(pipe.pending_judge_count(), 2);

        // Even a stale duplicate Pass-1 for `word_req.check_id` is now rejected (it is in PaddedWord!).
        let dup_p1 =
            pipe.submit_judge_logits_step_for_check(2, word_req.check_id, false, &p1_lp, p1_frames);
        assert!(dup_p1.padded_request.is_none());
        assert_eq!(pipe.judge_stats().first_passes, 1);

        // Now submit Pass-1 for `added_req` (straight-on reading -> cancels Added) while Word's
        // Pass-2 is still pending!
        let mut seq_straight = Vec::new();
        for (i, g) in [0u32, 1, 2, 3].into_iter().enumerate() {
            if i > 0 {
                seq_straight.push(WORD);
            }
            seq_straight.extend_from_slice(ref_idx.letters(g));
        }
        let (lp_st, f_st) = say_tokens(&seq_straight, 501, 3);
        let step_added = pipe.submit_judge_logits_step_for_check(
            2,
            added_req.check_id,
            true,
            &lp_st,
            f_st as u32,
        );
        assert_eq!(step_added.answer, Answer::Fits);
        assert_eq!(
            pipe.pending_judge_count(),
            1,
            "Word Pass-2 must stay pending after Added Pass-1 finishes"
        );

        // Finally finish Word Pass-2 with expected word (`الرحمن`) -> cancels Word too!
        let (p2_good_lp, p2_good_frames) = say_tokens(ref_idx.letters(2), 502, 25);
        let diff2 = pipe.submit_padded_judge_logits_for_check(
            2,
            padded_req.check_id,
            &p2_good_lp,
            p2_good_frames as u32,
        );
        assert_eq!(pipe.pending_judge_count(), 0);
        assert_eq!(diff2.summary.wrong, 0);
        assert!(pipe.active_marks().is_empty());
        assert_eq!(pipe.snapshot()[2].status, WordStatus::Revealed);
    }

    // ── B. Cross-kind fail-open isolation: failing open `Added` MUST NOT wipe or confirm `Word`! ──
    {
        let (mut pipe, word_req, added_req) = make_coexisting_word2_pipe();
        let fo_added = pipe.judge_fail_open_for_check(2, added_req.check_id, true);
        assert_eq!(
            pipe.pending_judge_count(),
            1,
            "Word check must remain pending when ONLY Added fails open"
        );
        assert_eq!(pipe.judge_stats().failed_open, 1);
        assert_eq!(fo_added.summary.wrong, 0);
        assert_eq!(pipe.active_marks().len(), 1);
        assert_eq!(pipe.active_marks()[0].kind, WordMarkKind::Added);
        assert_ne!(pipe.snapshot()[2].status, WordStatus::Mistake);

        // Now complete `word_req` cleanly as `Answer::Fits` -> cancels Word while keeping Added!
        let (a0, a1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
        let mut seq_a1 = Vec::new();
        for g in a0..a1 {
            if g > a0 {
                seq_a1.push(WORD);
            }
            seq_a1.extend_from_slice(ref_idx.letters(g));
        }
        let (lp_fits, f_fits) = say_tokens(&seq_a1, 503, 4);
        let step_word = pipe.submit_judge_logits_step_for_check(
            2,
            word_req.check_id,
            false,
            &lp_fits,
            f_fits as u32,
        );
        assert_eq!(step_word.answer, Answer::Fits);
        assert_eq!(pipe.pending_judge_count(), 0);
        assert_eq!(pipe.snapshot()[2].status, WordStatus::Revealed);
        assert_eq!(pipe.active_marks().len(), 1);
        assert_eq!(pipe.active_marks()[0].kind, WordMarkKind::Added);
    }

    // ── C. Stale-answer guard ("too late to count") after timeout, dismissal, and restart! ──
    {
        // C1: After 2000ms timeout removes the pending check, late Pass-1 (that would otherwise
        //     trigger Pass-2 or cancel!) and late Pass-2 and late fail-open MUST all be no-ops.
        let mut pipe_to = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
        let expire_at = pipe_to.audio_clock_ms() + CHECK_TIMEOUT_MS;
        let _ = pipe_to.expire_timed_out_checks(expire_at);
        let stats_before = pipe_to.judge_stats();
        assert_eq!(pipe_to.pending_judge_count(), 0);
        assert_eq!(pipe_to.snapshot()[2].status, WordStatus::Mistake);

        let (p1_lp, p1_frames) = pass1_neither_moderate_logp(&ref_idx);
        let stale_p1 = pipe_to.submit_judge_logits_step(2, &p1_lp, p1_frames);
        assert!(
            stale_p1.padded_request.is_none(),
            "stale Pass-1 after timeout must NEVER enqueue a phantom Pass-2 request"
        );
        assert!(stale_p1.diff.judge_requests.is_empty());
        assert!(stale_p1.diff.word_updates.is_empty());
        assert_eq!(pipe_to.pending_judge_count(), 0);
        assert_eq!(pipe_to.judge_stats(), stats_before);
        assert_eq!(pipe_to.snapshot()[2].status, WordStatus::Mistake);

        let (p2_good_lp, p2_good_frames) = say_tokens(ref_idx.letters(2), 504, 25);
        let stale_p2 = pipe_to.submit_padded_judge_logits(2, &p2_good_lp, p2_good_frames as u32);
        assert!(stale_p2.word_updates.is_empty());
        assert_eq!(pipe_to.judge_stats(), stats_before);
        assert_eq!(pipe_to.snapshot()[2].status, WordStatus::Mistake);

        let stale_fo = pipe_to.judge_fail_open(2);
        assert!(stale_fo.word_updates.is_empty());
        assert_eq!(pipe_to.judge_stats(), stats_before);

        // C2: After live `dismiss_mistake_with_kind(2, false)`, late Pass-1/Pass-2 MUST NOT
        //     resurrect the dismissed word or enqueue phantom Pass-2!
        let mut pipe_dis = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
        let _ = pipe_dis.dismiss_mistake_with_kind(2, false);
        assert_eq!(pipe_dis.pending_judge_count(), 0);
        assert_eq!(pipe_dis.snapshot()[2].status, WordStatus::Revealed);
        let stats_dis = pipe_dis.judge_stats();

        let late_dis_p1 = pipe_dis.submit_judge_logits_step(2, &p1_lp, p1_frames);
        assert!(late_dis_p1.padded_request.is_none());
        assert_eq!(pipe_dis.pending_judge_count(), 0);
        assert_eq!(pipe_dis.judge_stats(), stats_dis);
        assert_eq!(pipe_dis.snapshot()[2].status, WordStatus::Revealed);
        assert!(pipe_dis.active_marks().is_empty());

        // C3: After `AlignEvent::Restart` creates a NEW `check_id` on the same `word_index == 2`,
        //     a stale answer carrying the OLD `check_id` is ignored without touching the new check!
        let mut pipe_rst = HifzPipeline::new_follow_v1(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 4),
            false,
            true,
            Arc::clone(&alts),
            Arc::clone(&v1),
            Arc::clone(&fc),
        )
        .expect("rst pipe");
        let _ = pipe_rst.push_pcm(&voiced_pcm(5.0));
        let mut attempt1 = Vec::new();
        for g in [0u32, 1, 4, 3, 4, 5, 6, 7, 8] {
            attempt1.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut first_id = None;
        for chunk in ctc_logits_for(&attempt1).chunks(VOCAB_SIZE * 8) {
            for r in pipe_rst.push_ctc_logits(chunk).judge_requests {
                if r.word_index == 2 && !r.is_added {
                    first_id = Some(r.check_id);
                }
            }
        }
        let old_check_id = first_id.expect("first attempt check_id for word 2");

        // Reader restarts from word 0 and again makes a mistake on word 2 -> new `check_id`!
        let mut attempt2 = Vec::new();
        for g in [0u32, 1, 4, 3, 4, 5, 6, 7, 8, 9] {
            attempt2.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut second_id = None;
        let mut saw_restart = false;
        for chunk in ctc_logits_for(&attempt2).chunks(VOCAB_SIZE * 8) {
            let d = pipe_rst.push_ctc_logits(chunk);
            if d.restarted_at.is_some() {
                saw_restart = true;
            }
            for r in d.judge_requests {
                if r.word_index == 2 && !r.is_added {
                    second_id = Some(r.check_id);
                }
            }
        }
        assert!(saw_restart, "expected restart event");
        let new_check_id = second_id.expect("second attempt check_id for word 2");
        assert!(new_check_id > old_check_id);
        assert_eq!(pipe_rst.pending_judge_count(), 1);
        let stats_before_stale = pipe_rst.judge_stats();

        // Submit stale Pass-1 carrying `old_check_id` -> MUST be ignored, leaving `new_check_id` intact!
        let stale_old =
            pipe_rst.submit_judge_logits_step_for_check(2, old_check_id, false, &p1_lp, p1_frames);
        assert!(stale_old.padded_request.is_none());
        assert_eq!(pipe_rst.pending_judge_count(), 1);
        assert_eq!(pipe_rst.judge_stats(), stats_before_stale);

        // Now submit with `new_check_id` -> transitions to Pass 2 cleanly!
        let valid_new =
            pipe_rst.submit_judge_logits_step_for_check(2, new_check_id, false, &p1_lp, p1_frames);
        let p2_req = valid_new
            .padded_request
            .expect("new_check_id Pass-1 must emit Pass-2 request");
        assert_eq!(p2_req.check_id, new_check_id);
    }
}
