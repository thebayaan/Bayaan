//! Quran line analysis: spaces, words, subwords, joining classes and line width ratios.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use super::{DUAL_JOIN_LETTERS, RIGHT_NO_JOIN_LETTERS};

/// Space classification in a Mushaf line (matching `QuranTextService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum SpaceKind {
    /// Standard inter-word space.
    Simple,
    /// Space adjacent to an Ayah-end medallion (`U+06DD` or Arabic-Indic digit).
    Aya,
}

/// Connected Arabic subword inside a word (split at right-non-joining letters and hamza `ء`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SubWordInfo {
    pub base_chars: Vec<char>,
    /// Character indices relative to the parent word's start.
    pub base_char_indices: Vec<usize>,
}

/// Analyzed Arabic word within a Mushaf line.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AnalyzedWord {
    pub start_char: usize,
    pub end_char: usize,
    pub text: String,
    pub base_chars: Vec<char>,
    pub base_char_indices: Vec<usize>,
    pub subwords: Vec<SubWordInfo>,
}

/// Structural analysis of a Mushaf line for Digital Khatt justification.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AnalyzedLine {
    pub chars: Vec<char>,
    pub words: Vec<AnalyzedWord>,
    /// Map from space character index in `chars` to [`SpaceKind`].
    pub spaces: BTreeMap<usize, SpaceKind>,
    pub simple_space_count: usize,
    pub aya_space_count: usize,
}

/// Returns true if `ch` is a dual-joining Arabic base letter.
pub fn is_dual_join_letter(ch: char) -> bool {
    DUAL_JOIN_LETTERS.contains(ch)
}

/// Returns true if `ch` is a right-only / non-left-joining Arabic base letter.
pub fn is_right_no_join_letter(ch: char) -> bool {
    RIGHT_NO_JOIN_LETTERS.contains(ch)
}

/// Returns true if `ch` is an Arabic base letter (dual-join or right-no-join).
pub fn is_arabic_base_letter(ch: char) -> bool {
    is_dual_join_letter(ch) || is_right_no_join_letter(ch)
}

/// Returns the canonical Digital Khatt line-width ratio (`0.0..=1.0`) for special
/// narrow/centered Madani Mushaf lines (matching `QuranTextService.ts`).
pub fn madina_line_width_ratio(page_number: u16, line_number: u8) -> f32 {
    match (page_number, line_number) {
        (1 | 2, 2) => 0.9 * 0.5,
        (1 | 2, 3) => 0.9 * 0.7,
        (1 | 2, 4) => 0.9 * 0.9,
        (1 | 2, 5) => 0.9,
        (1 | 2, 6) => 0.9 * 0.9,
        (1 | 2, 7) => 0.9 * 0.7,
        (1 | 2, 8) => 0.9 * 0.4,
        (600, 10) => 0.84,
        (602, 5) => 0.61,
        (602, 15) => 0.59,
        (603, 10) => 0.68,
        (604, 4) | (604, 9) => 0.836,
        (604, 14) => 0.717,
        (604, 15) => 0.54,
        _ => 1.0,
    }
}

/// Tokenizes an Arabic Mushaf line into words, subwords, and classified spaces
/// (direct port of `QuranTextService.analyzeText`).
pub fn analyze_quran_line(line_text: &str) -> AnalyzedLine {
    let chars: Vec<char> = line_text.chars().collect();
    let mut words = Vec::new();
    let mut spaces = BTreeMap::new();
    let mut simple_space_count = 0usize;
    let mut aya_space_count = 0usize;

    if chars.is_empty() {
        return AnalyzedLine {
            chars,
            words,
            spaces,
            simple_space_count,
            aya_space_count,
        };
    }

    let mut current = AnalyzedWord {
        start_char: 0,
        end_char: 0,
        text: String::new(),
        base_chars: Vec::new(),
        base_char_indices: Vec::new(),
        subwords: vec![SubWordInfo {
            base_chars: Vec::new(),
            base_char_indices: Vec::new(),
        }],
    };
    let mut has_chars = false;

    for (i, &ch) in chars.iter().enumerate() {
        if ch == ' ' {
            let prev = i.checked_sub(1).and_then(|idx| chars.get(idx)).copied();
            let next = chars.get(i + 1).copied();
            let is_aya_space = prev.is_some_and(|c| ('\u{0660}'..='\u{0669}').contains(&c))
                || next == Some('\u{06DD}');
            if is_aya_space {
                spaces.insert(i, SpaceKind::Aya);
                aya_space_count += 1;
            } else {
                spaces.insert(i, SpaceKind::Simple);
                simple_space_count += 1;
            }

            if has_chars {
                words.push(current);
            }
            current = AnalyzedWord {
                start_char: i + 1,
                end_char: i + 1,
                text: String::new(),
                base_chars: Vec::new(),
                base_char_indices: Vec::new(),
                subwords: vec![SubWordInfo {
                    base_chars: Vec::new(),
                    base_char_indices: Vec::new(),
                }],
            };
            has_chars = false;
        } else {
            if !has_chars {
                current.start_char = i;
                has_chars = true;
            }
            current.end_char = i;
            current.text.push(ch);

            if is_arabic_base_letter(ch) {
                let pos_in_word = i - current.start_char;
                current.base_chars.push(ch);
                current.base_char_indices.push(pos_in_word);

                let is_hamza = ch == 'ء';
                if is_hamza {
                    current.subwords.push(SubWordInfo {
                        base_chars: Vec::new(),
                        base_char_indices: Vec::new(),
                    });
                }

                if let Some(sub) = current.subwords.last_mut() {
                    sub.base_chars.push(ch);
                    sub.base_char_indices.push(pos_in_word);
                }

                if i + 1 < chars.len() && is_right_no_join_letter(ch) && !is_hamza {
                    current.subwords.push(SubWordInfo {
                        base_chars: Vec::new(),
                        base_char_indices: Vec::new(),
                    });
                }
            }
        }
    }

    if has_chars {
        words.push(current);
    }

    AnalyzedLine {
        chars,
        words,
        spaces,
        simple_space_count,
        aya_space_count,
    }
}
