//! Allah/Rabb name highlighting.

use serde::{Deserialize, Serialize};
use unicode_normalization::UnicodeNormalization;

use super::{is_tashkeel, is_waqf_mark};

/// Selectable accent preset for Allah/Rabb name highlighting (`constants/mushafAllahHighlight.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AllahNameColor {
    Gold,
    Emerald,
    Blue,
    Rose,
}

/// Exact light & dark theme hex values for an [`AllahNameColor`] preset.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AllahNameHighlightOption {
    pub id: AllahNameColor,
    pub label: &'static str,
    pub light_hex: &'static str,
    pub dark_hex: &'static str,
    pub light_argb: u32,
    pub dark_argb: u32,
}

/// Production Bayaan Allah-name highlight presets (`mushafAllahHighlight.ts`).
pub const ALLAH_NAME_HIGHLIGHT_OPTIONS: [AllahNameHighlightOption; 4] = [
    AllahNameHighlightOption {
        id: AllahNameColor::Gold,
        label: "Gold",
        light_hex: "#A86A00",
        dark_hex: "#F6C453",
        light_argb: 0xFFA8_6A00,
        dark_argb: 0xFFF6_C453,
    },
    AllahNameHighlightOption {
        id: AllahNameColor::Emerald,
        label: "Emerald",
        light_hex: "#1F7A52",
        dark_hex: "#68D391",
        light_argb: 0xFF1F_7A52,
        dark_argb: 0xFF68_D391,
    },
    AllahNameHighlightOption {
        id: AllahNameColor::Blue,
        label: "Blue",
        light_hex: "#2B6CB0",
        dark_hex: "#63B3ED",
        light_argb: 0xFF2B_6CB0,
        dark_argb: 0xFF63_B3ED,
    },
    AllahNameHighlightOption {
        id: AllahNameColor::Rose,
        label: "Rose",
        light_hex: "#C05669",
        dark_hex: "#FC8181",
        light_argb: 0xFFC0_5669,
        dark_argb: 0xFFFC_8181,
    },
];

/// Returns the exact hex color for an [`AllahNameColor`] in light or dark mode.
pub const fn allah_name_color_hex(color: AllahNameColor, is_dark_mode: bool) -> &'static str {
    let idx = match color {
        AllahNameColor::Gold => 0,
        AllahNameColor::Emerald => 1,
        AllahNameColor::Blue => 2,
        AllahNameColor::Rose => 3,
    };
    if is_dark_mode {
        ALLAH_NAME_HIGHLIGHT_OPTIONS[idx].dark_hex
    } else {
        ALLAH_NAME_HIGHLIGHT_OPTIONS[idx].light_hex
    }
}

/// Highlight span identifying an occurrence of Allah (`الله`/`اللهم`/`لله`) or Rabb (`رب*`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AllahNameSpan {
    pub start_byte: usize,
    pub end_byte: usize,
    pub start_char: usize,
    pub end_char: usize,
    pub matched_text: String,
}

const ALLAH_MATCHES: [&str; 4] = ["اللهم", "للهم", "الله", "لله"];
const RABB_FORMS: [&str; 12] = [
    "رب",
    "ربي",
    "ربك",
    "ربكم",
    "ربكما",
    "ربكن",
    "ربنا",
    "ربه",
    "ربها",
    "ربهما",
    "ربهم",
    "ربهن",
];
const RABB_PREFIXES: [&str; 5] = ["", "و", "ف", "ب", "ل"];

/// Returns true if `word` contains an Allah or Rabb title form.
pub fn word_contains_allah_name(word: &str) -> bool {
    let (norm, _) = normalize_for_allah(word);
    if ALLAH_MATCHES.iter().any(|form| norm.contains(form)) {
        return true;
    }
    RABB_FORMS.iter().any(|form| {
        RABB_PREFIXES.iter().any(|prefix| {
            norm.len() == prefix.len() + form.len()
                && norm.starts_with(prefix)
                && norm.ends_with(form)
        })
    })
}

/// Finds all Allah / Rabb highlight spans within `text` (handles multi-word lines and verses).
pub fn find_allah_name_spans(text: &str) -> Vec<AllahNameSpan> {
    if text.is_empty() {
        return Vec::new();
    }
    let mut out = Vec::new();
    let mut byte_offset = 0usize;
    let mut char_offset = 0usize;

    for word in text.split(' ') {
        if !word.is_empty() {
            let word_spans = find_allah_name_spans_in_word(word);
            for mut sp in word_spans {
                sp.start_byte += byte_offset;
                sp.end_byte += byte_offset;
                sp.start_char += char_offset;
                sp.end_char += char_offset;
                out.push(sp);
            }
        }
        byte_offset += word.len() + 1;
        char_offset += word.chars().count() + 1;
    }
    out
}

fn find_allah_name_spans_in_word(word: &str) -> Vec<AllahNameSpan> {
    let (normalized, norm_to_orig_char) = normalize_for_allah(word);
    if normalized.is_empty() {
        return Vec::new();
    }
    let orig_chars: Vec<(usize, char)> = word.char_indices().collect();
    let norm_chars: Vec<char> = normalized.chars().collect();
    let mut ranges: Vec<(usize, usize)> = Vec::new();

    // 1. Allah forms (`اللهم`, `للهم`, `الله`, `لله`)
    let mut search_idx = 0usize;
    while search_idx < norm_chars.len() {
        let mut found: Option<(usize, &str, usize)> = None;
        for i in search_idx..norm_chars.len() {
            let slice_str: String = norm_chars[i..].iter().collect();
            if let Some(&form) = ALLAH_MATCHES.iter().find(|&&f| slice_str.starts_with(f)) {
                found = Some((i, form, form.chars().count()));
                break;
            }
        }
        let Some((match_idx, form, form_len)) = found else {
            break;
        };
        let dropped_alif = matches!(form, "للهم" | "لله");
        let norm_start = match_idx + usize::from(dropped_alif);
        let norm_end = match_idx + form_len - 1;
        if let (Some(&orig_start), Some(&orig_end_base)) = (
            norm_to_orig_char.get(norm_start),
            norm_to_orig_char.get(norm_end),
        ) {
            let orig_end = extend_over_marks(&orig_chars, orig_end_base);
            ranges.push((orig_start, orig_end));
        }
        search_idx = match_idx + form_len;
    }

    // 2. Rabb forms (`رب`, `ربك`, `ربنا`, ... with optional `و/ف/ب/ل` prefix)
    'rabb: for form in RABB_FORMS {
        for prefix in RABB_PREFIXES {
            let candidate = format!("{prefix}{form}");
            if normalized == candidate {
                let prefix_chars = prefix.chars().count();
                let cand_chars = candidate.chars().count();
                if let (Some(&orig_start), Some(&orig_end_base)) = (
                    norm_to_orig_char.get(prefix_chars),
                    norm_to_orig_char.get(cand_chars - 1),
                ) {
                    let orig_end = extend_over_marks(&orig_chars, orig_end_base);
                    ranges.push((orig_start, orig_end));
                }
                break 'rabb;
            }
        }
    }

    ranges
        .into_iter()
        .filter_map(|(start_c, end_c)| {
            let &(start_b, _) = orig_chars.get(start_c)?;
            let &(end_b_start, end_ch) = orig_chars.get(end_c)?;
            let end_b = end_b_start + end_ch.len_utf8();
            Some(AllahNameSpan {
                start_byte: start_b,
                end_byte: end_b,
                start_char: start_c,
                end_char: end_c + 1,
                matched_text: word[start_b..end_b].to_owned(),
            })
        })
        .collect()
}

fn normalize_for_allah(word: &str) -> (String, Vec<usize>) {
    let mut normalized = String::new();
    let mut norm_to_orig = Vec::new();
    for (orig_idx, ch) in word.chars().enumerate() {
        for decomp in ch.nfkd() {
            if is_combining_mark_or_tatweel(decomp) {
                continue;
            }
            let folded = match decomp {
                'ٱ' | 'أ' | 'إ' | 'آ' => 'ا',
                other => other,
            };
            normalized.push(folded);
            norm_to_orig.push(orig_idx);
        }
    }
    (normalized, norm_to_orig)
}

fn extend_over_marks(orig_chars: &[(usize, char)], mut end_c: usize) -> usize {
    while let Some(&(_, next_ch)) = orig_chars.get(end_c + 1) {
        if is_combining_mark_or_tatweel(next_ch) {
            end_c += 1;
        } else {
            break;
        }
    }
    end_c
}

fn is_combining_mark_or_tatweel(ch: char) -> bool {
    ch == '\u{0640}' || is_tashkeel(ch) || is_waqf_mark(ch)
}

// ---------------------------------------------------------------------------
// Character Classification Helpers
// ---------------------------------------------------------------------------
