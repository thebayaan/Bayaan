//! `judgeGolden.json` parity.

use super::*;
use bayaan_hifz::judge::{self, Answer, JudgeOptions, Judgement, ScoredAlternative, WORD};
use serde::Deserialize;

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
