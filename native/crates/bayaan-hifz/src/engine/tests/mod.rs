//! Engine tests, one file per subject, and the helpers they share.

mod basmala;
mod free_follow;
mod frontend;
mod long_takes;
mod marks;
mod outcomes;
mod second_look;

use super::*;
use crate::aligner::WordStatus;
use crate::session::WordVisibility;
use crate::tokens::VOCAB_SIZE;

const MINI: &[u8] = include_bytes!("../../../tests/fixtures/ref-mini.json");

fn voiced_pcm(secs: f32) -> Vec<i16> {
    (0..(SAMPLE_RATE as f32 * secs) as usize)
        .map(|i| {
            let t = i as f32 / SAMPLE_RATE as f32;
            let v = 0.25 * (2.0 * std::f32::consts::PI * 240.0 * t).sin()
                + 0.1 * (2.0 * std::f32::consts::PI * 720.0 * t).sin();
            (v * 32767.0) as i16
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

/// Helper building a valid `ref-v3.json` corpus with `num_ayahs` distinct ayahs of
/// `words_per_ayah` phonetically distinct words each (for D3-11 window rollover tests).
fn synthetic_long_corpus_json(surah: u16, num_ayahs: u16, words_per_ayah: usize) -> Vec<u8> {
    const CONS: [char; 12] = ['ب', 'ج', 'د', 'ر', 'ف', 'ل', 'م', 'ن', 'و', 'ي', 'ح', 'ك'];
    const VOWS: [char; 3] = ['a', 'i', 'u'];
    let mut ayahs_json = Vec::with_capacity(usize::from(num_ayahs));
    for a in 1..=num_ayahs {
        let mut w_list = Vec::with_capacity(words_per_ayah);
        let mut p_parts = Vec::with_capacity(words_per_ayah);
        let mut offsets = Vec::with_capacity(words_per_ayah);
        let mut cursor = 0usize;
        for w in 0..words_per_ayah {
            let code = usize::from(a) * 131 + w * 17 + 5;
            let c0 = CONS[code % CONS.len()];
            let c1 = CONS[(code / 12 + 3) % CONS.len()];
            let c2 = CONS[(code / 144 + 7) % CONS.len()];
            let v0 = VOWS[w % VOWS.len()];
            let v1 = VOWS[(usize::from(a) + w) % VOWS.len()];
            let v2 = VOWS[(usize::from(a) + 2) % VOWS.len()];
            let ph = format!("{c0}{v0}{c1}{v1}{c2}{v2}");
            let ar = format!("{c0}{c1}{c2}");
            offsets.push(cursor);
            cursor += ph.chars().count() + 1;
            w_list.push(format!("\"{ar}\""));
            p_parts.push(ph);
        }
        let p_joined = p_parts.join("|");
        let o_joined = offsets
            .iter()
            .map(usize::to_string)
            .collect::<Vec<_>>()
            .join(",");
        ayahs_json.push(format!(
            r#"{{"s":{surah},"a":{a},"w":[{}],"p":"{p_joined}","o":[{o_joined}]}}"#,
            w_list.join(",")
        ));
    }
    format!(
        r#"{{"version":"ref-v3","inventory":{{"id":"tilawa-atomic-v3","size":38,"compact_tokens":"|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"}},"ayahs":[{}]}}"#,
        ayahs_json.join(",")
    )
    .into_bytes()
}

// @ai-start
fn second_look_pipe(ref_idx: &Arc<ReferenceIndex>, to: (u16, u16)) -> HifzPipeline {
    HifzPipeline::new(
        Arc::clone(ref_idx),
        (1, 1),
        to,
        PipelineConfig {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: true,
            hint_after_ms: 4_000,
        },
    )
    .expect("pipe")
}

/// Phonemes of the passage words `range`, with the words `wrong` says replaced by a word of
/// 112:3 and the words in `slips` said with one other consonant.
fn recited(
    ref_idx: &ReferenceIndex,
    range: std::ops::Range<u32>,
    wrong: &[u32],
    slips: &[u32],
) -> Vec<u8> {
    let other = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let qaf = crate::tokens::id_of('ق').expect("qaf");
    range
        .flat_map(|g| {
            if wrong.contains(&g) {
                return other.to_vec();
            }
            let mut form = ref_idx.primary_form(g).to_vec();
            if slips.contains(&g)
                && let Some(slot) = form
                    .iter_mut()
                    .rev()
                    .find(|p| !crate::tokens::is_soft_token(**p) && **p != qaf)
            {
                *slot = qaf;
            }
            form
        })
        .collect()
}

/// Each phoneme for one frame followed by four blank frames (0.2 s per phoneme).
fn slow_logits_for(ids: &[u8]) -> Vec<f32> {
    let mut out = Vec::new();
    for &id in ids {
        for hot in [id, 0, 0, 0, 0] {
            let mut row = vec![-12.0f32; VOCAB_SIZE];
            row[usize::from(hot)] = -0.01;
            out.extend(row);
        }
    }
    out
}

fn feed(pipe: &mut HifzPipeline, logits: &[f32]) -> Vec<JudgeRequest> {
    logits
        .chunks(VOCAB_SIZE * 8)
        .flat_map(|chunk| pipe.push_ctc_logits(chunk).judge_requests)
        .collect()
}

/// A checking free-recitation take on the mini corpus, without a second model.
fn free_take(ref_idx: &Arc<ReferenceIndex>) -> HifzPipeline {
    HifzPipeline::new_free_follow_v1(
        Arc::clone(ref_idx),
        Arc::new(IdentifyIndex::build(ref_idx)),
        Some((1, 1)),
        vec![(1, 1), (1, 2), (1, 3)],
        true,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
}

/// Feeds `ids` and returns what every step raised.
fn say(pipe: &mut HifzPipeline, ids: &[u8]) -> Vec<MistakeLogEntry> {
    ctc_logits_for(ids)
        .chunks(VOCAB_SIZE * 8)
        .flat_map(|chunk| pipe.push_ctc_logits(chunk).new_mistakes)
        .collect()
}

/// The words of 112:1..112:4, with word 1 of 112:3 said wrongly when `slip`.
fn ikhlas(ref_idx: &ReferenceIndex, slip: bool) -> Vec<u8> {
    let (from, to) = ref_idx.passage_range((112, 1), (112, 4)).expect("112");
    let wrong = ref_idx.ayah_word_range(112, 3).expect("112:3").0 + 1;
    (from..to)
        .flat_map(|g| {
            if slip && g == wrong {
                "قaتuفaض".chars().filter_map(crate::tokens::id_of).collect()
            } else {
                ref_idx.primary_form(g).to_vec()
            }
        })
        .collect()
}

fn basmala(ref_idx: &ReferenceIndex) -> Vec<u8> {
    let (from, to) = ref_idx.ayah_word_range(1, 1).expect("1:1");
    (from..to)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect()
}

/// The live passage index of `(surah, ayah, word)`.
fn passage_index(pipe: &HifzPipeline, surah: u16, ayah: u16, word: u16) -> u32 {
    pipe.snapshot()
        .iter()
        .find(|w| (w.surah, w.ayah, w.word_in_ayah) == (surah, ayah, word))
        .expect("word in passage")
        .index
}

/// The words of 112 with its last word replaced, then `after`.
fn ikhlas_with_a_wrong_end(ref_idx: &ReferenceIndex) -> Vec<u8> {
    let mut said = ikhlas(ref_idx, false);
    let last = ref_idx.ayah_word_range(112, 4).expect("112:4").1 - 1;
    said.truncate(said.len() - ref_idx.primary_form(last).len());
    said.extend("قaتuفaض".chars().filter_map(crate::tokens::id_of));
    said
}

fn last_word_of_ikhlas(ref_idx: &ReferenceIndex) -> u16 {
    ref_idx.words_in_ayah(112, 4).expect("112:4") - 1
}

fn marked(pipe: &HifzPipeline) -> Vec<(u16, u16, u16)> {
    pipe.active_marks()
        .iter()
        .map(|m| (m.surah, m.ayah, m.word))
        .collect()
}

fn nas(ref_idx: &ReferenceIndex) -> Vec<u8> {
    let (from, to) = ref_idx.passage_range((114, 1), (114, 2)).expect("114");
    (from..to)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect()
}

fn passage(ref_idx: &ReferenceIndex, from: (u16, u16), to: (u16, u16)) -> Vec<u8> {
    let (a, b) = ref_idx.passage_range(from, to).expect("range");
    (a..b)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect()
}
// @ai-end
