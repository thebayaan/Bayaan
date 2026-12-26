//! Turning recognised text into the token stream the follower reads.

use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::{BLANK, VOCAB_SIZE, id_of};
use bayaan_models::{BayaanError, MushafScript, VerseKey};

pub(super) fn arabic_text_to_tilawa_tokens(text: &str) -> Vec<u8> {
    let mut out = Vec::new();
    for word in text.split_whitespace() {
        let chars: Vec<char> = word.chars().collect();
        let mut prev_mark = '\0';
        for (idx, &ch) in chars.iter().enumerate() {
            match ch {
                // Vowel marks
                '\u{064E}' => {
                    if let Some(id) = id_of('a') {
                        out.push(id);
                    }
                    prev_mark = 'a';
                }
                '\u{0650}' => {
                    if let Some(id) = id_of('i') {
                        out.push(id);
                    }
                    prev_mark = 'i';
                }
                '\u{064F}' => {
                    if let Some(id) = id_of('u') {
                        out.push(id);
                    }
                    prev_mark = 'u';
                }
                '\u{064B}' => {
                    if let Some(id) = id_of('a') {
                        out.push(id);
                    }
                    if let Some(id) = id_of('ن') {
                        out.push(id);
                    }
                    prev_mark = 'a';
                }
                '\u{064D}' => {
                    if let Some(id) = id_of('i') {
                        out.push(id);
                    }
                    if let Some(id) = id_of('ن') {
                        out.push(id);
                    }
                    prev_mark = 'i';
                }
                '\u{064C}' => {
                    if let Some(id) = id_of('u') {
                        out.push(id);
                    }
                    if let Some(id) = id_of('ن') {
                        out.push(id);
                    }
                    prev_mark = 'u';
                }
                // Ignored diacritics, tatweel, and Quranic stop marks
                '\u{0651}'
                | '\u{0652}'
                | '\u{0653}'
                | '\u{0654}'
                | '\u{0655}'
                | '\u{0640}'
                | '\u{06DF}'
                | '\u{06E0}'
                | '\u{06E1}'
                | '\u{06E2}'
                | '\u{06E5}'
                | '\u{06E6}'
                | '\u{06D6}'..='\u{06DD}'
                | '\u{06E9}' => {}
                // Hamza carriers
                'أ' | 'إ' | 'ء' | 'ئ' | 'ؤ' => {
                    if let Some(id) = id_of('ء') {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                'آ' => {
                    if let Some(id) = id_of('ء') {
                        out.push(id);
                    }
                    if let Some(id) = id_of('A') {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                // Alif / Alif Wasl / Dagger Alif
                'ا' | 'ٱ' => {
                    if idx == 0 {
                        if let Some(id) = id_of('ء') {
                            out.push(id);
                        }
                    } else if let Some(id) = id_of('A') {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                '\u{0670}' => {
                    if let Some(id) = id_of('A') {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                'ى' => {
                    let target = if prev_mark == 'i' { 'I' } else { 'A' };
                    if let Some(id) = id_of(target) {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                'ي' => {
                    let target = if prev_mark == 'i' { 'I' } else { 'ي' };
                    if let Some(id) = id_of(target) {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                'و' => {
                    let target = if prev_mark == 'u' { 'U' } else { 'و' };
                    if let Some(id) = id_of(target) {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                'ة' => {
                    if let Some(id) = id_of('ه') {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                other => {
                    if let Some(id) = id_of(other) {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
            }
        }
    }
    out
}

pub(super) fn synthetic_ctc_logits_for(ids: &[u8]) -> Vec<f32> {
    let mut out = Vec::with_capacity(ids.len() * 2 * VOCAB_SIZE);
    for &id in ids {
        let mut row = vec![-12.0f32; VOCAB_SIZE];
        let idx = usize::from(id).min(VOCAB_SIZE - 1);
        row[idx] = -0.01;
        out.extend(row);

        let mut blank = vec![-12.0f32; VOCAB_SIZE];
        blank[usize::from(BLANK)] = -0.01;
        out.extend(blank);
    }
    out
}

/// Resolves the 1-based Mushaf page for `(key, word_in_ayah)`.
///
/// For single-page ayahs (all 6,236 ayahs across the 604-page Khatm-al-Ayah scripts), this
/// returns `bayaan_quran::page_for_verse(script, key)`. When a script's `page_bounds` spans
/// `key` across multiple consecutive pages (`end_page > start_page`), `word_in_ayah` and the
/// ayah's word count advance the page proportionally across `start_page..=end_page`.
pub(super) fn resolve_page_for_word(
    reference: &ReferenceIndex,
    script: MushafScript,
    key: VerseKey,
    word_in_ayah: u16,
) -> Result<u16, BayaanError> {
    let start_page = bayaan_quran::page_for_verse(script, key)?;
    let mut end_page = start_page;
    let total_pages = script.total_pages();
    while end_page < total_pages {
        if let Ok(next_bounds) = bayaan_quran::page_bounds(script, end_page + 1)
            && next_bounds.first_verse == key
        {
            end_page += 1;
        } else {
            break;
        }
    }
    if end_page == start_page {
        return Ok(start_page);
    }
    let total_words = reference.words_in_ayah(key.surah, key.ayah).unwrap_or(1);
    Ok(resolve_page_for_word_span(
        start_page,
        end_page,
        total_words,
        word_in_ayah,
    ))
}

pub(crate) fn resolve_page_for_word_span(
    start_page: u16,
    end_page: u16,
    total_words: u16,
    word_in_ayah: u16,
) -> u16 {
    if end_page <= start_page {
        return start_page;
    }
    let span = u32::from(end_page - start_page) + 1;
    let total = u32::from(total_words.max(1));
    let clamped_word = u32::from(word_in_ayah).min(total.saturating_sub(1));
    let offset = (clamped_word * span / total).min(span - 1) as u16;
    start_page.saturating_add(offset)
}

#[cfg(test)]
mod page_turn_tests {
    use super::*;

    #[test]
    fn multi_page_ayah_word_index_advances_page_proportionally() {
        // Synthetic 2-page ayah (pages 48..=49, 128 words): words 0..64 -> page 48, 64..128 -> page 49.
        assert_eq!(resolve_page_for_word_span(48, 49, 128, 0), 48);
        assert_eq!(resolve_page_for_word_span(48, 49, 128, 63), 48);
        assert_eq!(resolve_page_for_word_span(48, 49, 128, 64), 49);
        assert_eq!(resolve_page_for_word_span(48, 49, 128, 127), 49);
        // Out-of-range word index clamps cleanly to end_page.
        assert_eq!(resolve_page_for_word_span(48, 49, 128, 500), 49);
        // Single-page ayah always stays on start_page.
        assert_eq!(resolve_page_for_word_span(48, 48, 128, 0), 48);
        assert_eq!(resolve_page_for_word_span(48, 48, 128, 127), 48);
    }
}
