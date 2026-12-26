//! QPC Tajweed markup parsing and word alignment.

use serde::{Deserialize, Serialize};

use super::{
    TajweedConfig, TajweedRule, TajweedSpan, apply_tafkhim, build_spans_from_char_rules,
    is_dk_qpc_equiv, is_waqf_mark, strip_waqf_and_markers,
};

/// One parsed segment from QPC `<rule class=...>` markup.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QpcTajweedSegment {
    pub text: String,
    pub rule: Option<TajweedRule>,
}

/// Pre-parsed QPC Tajweed word entry (matching `utils/tajweedLoader.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QpcTajweedWord {
    pub word_index: u32,
    pub location: String,
    pub position_in_verse: u16,
    pub segments: Vec<QpcTajweedSegment>,
}

#[derive(Debug, Deserialize)]
pub(super) struct RawQpcTajweedWord {
    pub(super) word_index: u32,
    pub(super) location: String,
    pub(super) text: String,
}

/// Parses QPC `<rule class=...>...</rule>` HTML-like markup into flat segments,
/// handling nested `<rule>` tags and extra attributes (e.g. `data-bs-...`).
pub fn parse_qpc_tajweed_markup(raw_word_text: &str) -> Vec<QpcTajweedSegment> {
    let mut segments = Vec::new();
    let mut rule_stack: Vec<Option<TajweedRule>> = Vec::new();
    let bytes = raw_word_text.as_bytes();
    let mut cursor = 0usize;

    while cursor < bytes.len() {
        let Some(rel_lt) = raw_word_text[cursor..].find('<') else {
            let tail = &raw_word_text[cursor..];
            if !tail.is_empty() {
                segments.push(QpcTajweedSegment {
                    text: tail.to_owned(),
                    rule: current_stack_rule(&rule_stack),
                });
            }
            break;
        };

        let tag_start = cursor + rel_lt;
        if tag_start > cursor {
            segments.push(QpcTajweedSegment {
                text: raw_word_text[cursor..tag_start].to_owned(),
                rule: current_stack_rule(&rule_stack),
            });
        }

        let Some(rel_gt) = raw_word_text[tag_start..].find('>') else {
            // Unclosed `<`, emit remaining literal text.
            segments.push(QpcTajweedSegment {
                text: raw_word_text[tag_start..].to_owned(),
                rule: current_stack_rule(&rule_stack),
            });
            break;
        };
        let tag_end = tag_start + rel_gt + 1;
        let tag_body = &raw_word_text[tag_start + 1..tag_end - 1];

        if tag_body.trim_start().starts_with("/rule") {
            let _ = rule_stack.pop();
        } else if let Some(after_rule) = tag_body.trim_start().strip_prefix("rule") {
            let parsed_rule = extract_rule_class(after_rule).and_then(TajweedRule::from_qpc_class);
            rule_stack.push(parsed_rule);
        }

        cursor = tag_end;
    }

    segments
}

fn current_stack_rule(stack: &[Option<TajweedRule>]) -> Option<TajweedRule> {
    stack.iter().rev().copied().flatten().next()
}

fn extract_rule_class(attrs: &str) -> Option<&str> {
    let idx = attrs.find("class=")?;
    let rest = &attrs[idx + "class=".len()..];
    if let Some(quoted) = rest.strip_prefix('"') {
        let end = quoted.find('"').unwrap_or(quoted.len());
        Some(&quoted[..end])
    } else if let Some(quoted) = rest.strip_prefix('\'') {
        let end = quoted.find('\'').unwrap_or(quoted.len());
        Some(&quoted[..end])
    } else {
        let end = rest
            .find(|c: char| c.is_whitespace() || c == '>' || c == '/')
            .unwrap_or(rest.len());
        Some(&rest[..end])
    }
}

/// Aligns QPC Tajweed segments onto Digital Khatt Unicode text (exact Rust port of
/// `Bayaan/services/mushaf/TajweedAlignmentService.ts`).
///
/// Handles all known Digital Khatt <-> QPC Unicode divergences:
/// - Sukun `U+0652 <-> U+06E1` and small high rounded zero `U+06DF <-> U+06E1`
/// - QPC-inserted Tatweel (`U+0640`) and ZWNJ (`U+200C`)
/// - DK-inserted Fatha (`U+064E`) before superscript alef (`U+0670`)
/// - Decomposed hamza (`ا + ٔ/ٕ` <-> `أ/إ`, `و + ٔ` <-> `ؤ`)
/// - Waqf mark exclusion (`U+06D6..=U+06DB`)
/// - Optional Tafkhim pass on heavy letters (`خ ص ض غ ط ق ظ` and non-kasra `ر`)
pub fn align_word_tajweed(
    dk_text: &str,
    segments: &[QpcTajweedSegment],
    config: &TajweedConfig,
) -> Vec<TajweedSpan> {
    if !config.enabled || dk_text.is_empty() {
        return Vec::new();
    }

    let dk_chars: Vec<char> = dk_text.chars().collect();
    let mut qpc_chars: Vec<(char, Option<TajweedRule>)> = Vec::new();
    for seg in segments {
        for ch in seg.text.chars() {
            qpc_chars.push((ch, seg.rule));
        }
    }

    let mut per_char: Vec<Option<TajweedRule>> = vec![None; dk_chars.len()];
    let mut di = 0usize;
    let mut qi = 0usize;

    while di < dk_chars.len() && qi < qpc_chars.len() {
        let dk_ch = dk_chars[di];
        let (qpc_ch, qpc_rule) = qpc_chars[qi];

        if is_waqf_mark(dk_ch) || (dk_ch.is_whitespace() && !qpc_ch.is_whitespace()) {
            di += 1;
            continue;
        }

        // WBW Uthmani text writes iqlab as tanween + small meem, QPC as short vowel + small meem.
        let iqlab_meem = match (dk_ch, qpc_ch) {
            ('\u{064B}', '\u{064E}') | ('\u{064C}', '\u{064F}') => Some('\u{06E2}'),
            ('\u{064D}', '\u{0650}') => Some('\u{06ED}'),
            _ => None,
        };
        let iqlab_tanween_equiv = iqlab_meem.is_some()
            && dk_chars.get(di + 1).copied() == iqlab_meem
            && qpc_chars.get(qi + 1).map(|&(c, _)| c) == iqlab_meem;

        if dk_ch == qpc_ch || is_dk_qpc_equiv(dk_ch, qpc_ch) || iqlab_tanween_equiv {
            per_char[di] = qpc_rule;
            di += 1;
            qi += 1;
            continue;
        }

        if matches!(qpc_ch, '\u{0640}' | '\u{200C}') || is_waqf_mark(qpc_ch) {
            qi += 1;
            continue;
        }

        // DK has extra fatha U+064E before superscript alef U+0670.
        if dk_ch == '\u{064E}' && dk_chars.get(di + 1) == Some(&'\u{0670}') {
            di += 1;
            continue;
        }

        // WBW Uthmani text encodes open tanween as `tanween + U+06ED/U+06E2` (absent in QPC)
        // and occasionally inserts tatweel `U+0640` (e.g. `ٱلْـَٔاخِرَةِ`) omitted in QPC.
        if matches!(dk_ch, '\u{06ED}' | '\u{06E2}') {
            if di > 0 {
                per_char[di] = per_char[di - 1];
            }
            di += 1;
            continue;
        }
        if dk_ch == '\u{0640}' {
            di += 1;
            continue;
        }

        // Decomposed hamza above/below/waw in DK vs precomposed in QPC.
        let decomposed_match = (dk_ch == '\u{0627}'
            && dk_chars.get(di + 1) == Some(&'\u{0654}')
            && qpc_ch == '\u{0623}')
            || (dk_ch == '\u{0627}'
                && dk_chars.get(di + 1) == Some(&'\u{0655}')
                && qpc_ch == '\u{0625}')
            || (dk_ch == '\u{0648}'
                && dk_chars.get(di + 1) == Some(&'\u{0654}')
                && qpc_ch == '\u{0624}');
        if decomposed_match {
            per_char[di] = qpc_rule;
            if di + 1 < per_char.len() {
                per_char[di + 1] = qpc_rule;
            }
            di += 2;
            qi += 1;
            continue;
        }

        // Unknown mismatch: advance both to stay synchronized.
        di += 1;
        qi += 1;
    }

    // Carry preceding tanween rule onto trailing WBW `U+06ED`/`U+06E2` marks omitted by QPC.
    while di < dk_chars.len() && matches!(dk_chars[di], '\u{06ED}' | '\u{06E2}') {
        if di > 0 {
            per_char[di] = per_char[di - 1];
        }
        di += 1;
    }

    if config.include_tafkhim {
        apply_tafkhim(&dk_chars, &mut per_char, true);
    }
    strip_waqf_and_markers(&dk_chars, &mut per_char);

    build_spans_from_char_rules(dk_text, &per_char, config)
}

// ---------------------------------------------------------------------------
// Pure-Rust Algorithmic Quranic Tajweed Analyzer (Zero-Asset)
// ---------------------------------------------------------------------------
