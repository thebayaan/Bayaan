//! Verse marker deduplication and ayah-adjacent space widening.

use serde::{Deserialize, Serialize};

use super::layout::sane;
use super::*;

// ── Verse Marker Deduplication & Space Widening ─────────────────────────────

pub(super) fn is_arabic_indic_digit(ch: char) -> bool {
    ('\u{0660}'..='\u{0669}').contains(&ch)
}

/// Prepends `U+06DD` (Arabic End of Ayah) before trailing Arabic-Indic digits `[\u0660-\u0669]+`
/// ONLY if not already preceded by `U+06DD` (matching `buildShareCardParagraphs.ts:125-133`).
pub fn studio_add_verse_marker(text: &str) -> String {
    let mut digit_start_byte = text.len();
    for (idx, ch) in text.char_indices().rev() {
        if is_arabic_indic_digit(ch) {
            digit_start_byte = idx;
        } else {
            break;
        }
    }
    if digit_start_byte == text.len() {
        return text.to_owned();
    }
    let prefix = &text[..digit_start_byte];
    let trimmed_prefix = prefix.trim_end();
    if trimmed_prefix.ends_with('\u{06DD}') {
        return text.to_owned();
    }
    let mut out = String::with_capacity(text.len() + 3);
    out.push_str(prefix);
    out.push('\u{06DD}');
    out.push_str(&text[digit_start_byte..]);
    out
}

/// Styled text run emitted for DigitalKhatt verse rendering with exact ayah-adjacent space widening.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct StudioVerseTextRun {
    pub text: String,
    pub letter_spacing: f32,
    pub is_ayah_space: bool,
}

/// Splits a joined verse string into runs applying `100 * (verse_font_size / 1000)` letter spacing
/// to spaces adjacent to Arabic-Indic digits (`0x0660..=0x0669`) or `U+06DD`, and `0.0` to all
/// other text/spaces (`buildShareCardParagraphs.ts:252-285`).
pub fn studio_build_verse_runs(joined_text: &str, verse_font_size: f32) -> Vec<StudioVerseTextRun> {
    if joined_text.is_empty() {
        return Vec::new();
    }
    let chars: Vec<char> = joined_text.chars().collect();
    let aya_spacing = STUDIO_DK_SPACE_UNIT * (sane(verse_font_size) / STUDIO_DK_FONT_UNIT);
    let mut runs: Vec<StudioVerseTextRun> = Vec::new();
    let mut buf = String::new();

    for (i, &ch) in chars.iter().enumerate() {
        if ch == ' ' {
            let prev = if i > 0 { Some(chars[i - 1]) } else { None };
            let next = chars.get(i + 1).copied();
            let is_ayah_space = prev.is_some_and(is_arabic_indic_digit) || next == Some('\u{06DD}');
            if is_ayah_space {
                if !buf.is_empty() {
                    runs.push(StudioVerseTextRun {
                        text: std::mem::take(&mut buf),
                        letter_spacing: 0.0,
                        is_ayah_space: false,
                    });
                }
                runs.push(StudioVerseTextRun {
                    text: " ".to_owned(),
                    letter_spacing: aya_spacing,
                    is_ayah_space: true,
                });
                continue;
            }
        }
        buf.push(ch);
    }
    if !buf.is_empty() {
        runs.push(StudioVerseTextRun {
            text: buf,
            letter_spacing: 0.0,
            is_ayah_space: false,
        });
    }
    runs
}
