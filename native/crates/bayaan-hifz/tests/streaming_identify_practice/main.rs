//! Integration tests for Milestone 3 streaming engines & UX state machines:
//! - `drain_tail_windows` recovering trailing ~320–450 ms speech without truncation
//! - Whole-Quran `AyahIdentifyEngine` ("Which Ayah?") PCM -> fbank -> CTC -> `verse_candidate` + `word_progress` + `twins`
//! - `PracticeEngine` (`Correction` retry loops, `structural: correction` flags, `Tracking` mode, `judge_practice`)
//! - Passage reveal (`recitationHideText` boolean, `RevealedThrough`, `peek_word`, `peek_ayah`),
//!   cross-surah ranges, `mark_at_char` (`recitationTap.test.ts` parity), and interruption lifecycle.

#![deny(clippy::unwrap_used)]

use std::sync::Arc;

use bayaan_hifz::fbank::SAMPLE_RATE;
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::{BLANK, VOCAB_SIZE};

mod identify;
mod practice;
mod reveal;

const REF_MINI: &[u8] = include_bytes!("../fixtures/ref-mini.json");

fn load_mini_ref() -> Arc<ReferenceIndex> {
    Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("load ref-mini.json"))
}

/// Builds clean peaked Tilawa 38-class CTC logits emitting `tokens` with 2 active frames +
/// 1 blank separator per token and optional leading/trailing blank frames.
fn synthetic_tilawa_logits(
    tokens: &[u8],
    leading_blanks: usize,
    trailing_blanks: usize,
) -> Vec<f32> {
    let mut seq = Vec::with_capacity(leading_blanks + tokens.len() * 3 + trailing_blanks);
    seq.extend(std::iter::repeat_n(BLANK, leading_blanks));
    for &t in tokens {
        seq.push(t);
        seq.push(t);
        seq.push(BLANK);
    }
    seq.extend(std::iter::repeat_n(BLANK, trailing_blanks));

    let mut out = vec![-12.0f32; seq.len() * VOCAB_SIZE];
    for (frame, &tok) in seq.iter().enumerate() {
        out[frame * VOCAB_SIZE + usize::from(tok)] = -0.02;
    }
    out
}

/// Collects the primary Tilawa phoneme sequence for a list of `(surah, ayah)` ayahs.
fn ayah_phonemes(reference: &ReferenceIndex, ayahs: &[(u16, u16)]) -> Vec<u8> {
    let mut toks = Vec::new();
    for &(surah, ayah) in ayahs {
        let idx = reference.ayah_index(surah, ayah).expect("ayah exists");
        let (_, _, first_word, wc) = reference.ayah_meta(idx).expect("ayah meta");
        for off in 0..u32::from(wc) {
            toks.extend_from_slice(reference.primary_form(first_word + off));
        }
    }
    toks
}

/// Generates a speech-like 16 kHz PCM buffer of `duration_ms` ms.
fn speech_pcm(duration_ms: usize) -> Vec<i16> {
    let samples = (SAMPLE_RATE * duration_ms) / 1_000;
    (0..samples)
        .map(|i| {
            let t = i as f32 / SAMPLE_RATE as f32;
            let wave = 0.25 * (2.0 * std::f32::consts::PI * 240.0 * t).sin()
                + 0.10 * (2.0 * std::f32::consts::PI * 720.0 * t).sin();
            (wave * 32_767.0) as i16
        })
        .collect()
}

/// Calibrates the VAD noise floor with 400 ms of ambient room silence before speech begins.
fn ambient_silence_pcm() -> Vec<i16> {
    vec![0i16; (SAMPLE_RATE * 400) / 1_000]
}
