//! Parsing of the Hisn al-Muslim Arabic markers into segments, and the Arabic
//! copy and preview text.

use std::collections::HashSet;

use super::*;

// ── Arabic Marker Parsing & Copy Text (`utils/adhkarText.ts`) ───────────────

const ADHKAR_PREVIEW_CHARS: usize = 60;

/// Parses Hisn al-Muslim `(( ... ))` and `[ ... ]` markers into ordered segments
/// (`utils/adhkarText.ts` `parseAdhkarArabic`).
pub fn parse_adhkar_arabic_segments(
    arabic: &str,
    quran_ranges: &[AdhkarTextRange],
) -> Vec<AdhkarArabicSegment> {
    let has_dhikr_marks = arabic.contains("((");
    let chars: Vec<(usize, char)> = arabic.char_indices().collect();
    let skipped = if has_dhikr_marks {
        HashSet::new()
    } else {
        outer_paren_pair_indices(&chars)
    };

    let mut segments = Vec::new();
    let mut buffer = String::new();
    let mut in_dhikr = false;
    let mut in_addition = false;
    let mut next_range = 0usize;

    let current_kind = |in_addition: bool, in_dhikr: bool| -> AdhkarSegmentKind {
        if in_addition {
            AdhkarSegmentKind::Addition
        } else if in_dhikr || !has_dhikr_marks {
            AdhkarSegmentKind::Dhikr
        } else {
            AdhkarSegmentKind::Narration
        }
    };

    let push_seg = |segments: &mut Vec<AdhkarArabicSegment>,
                    kind: AdhkarSegmentKind,
                    raw: &str,
                    quran_index: Option<usize>| {
        let cleaned = clean_arabic_segment_text(raw, kind);
        if !cleaned.is_empty() {
            segments.push(AdhkarArabicSegment {
                kind,
                text: cleaned,
                quran_index,
            });
        }
    };

    let mut idx = 0usize;
    while idx < chars.len() {
        let (byte_pos, ch) = chars[idx];
        if let Some(range) = quran_ranges.get(next_range)
            && byte_pos >= range.start
        {
            let kind = current_kind(in_addition, in_dhikr);
            push_seg(&mut segments, kind, &buffer, None);
            buffer.clear();
            let slice_end = range.end.min(arabic.len());
            if range.start <= slice_end
                && arabic.is_char_boundary(range.start)
                && arabic.is_char_boundary(slice_end)
            {
                let passage: String = arabic[range.start..slice_end]
                    .chars()
                    .filter(|&c| c != '﴿' && c != '﴾')
                    .collect();
                push_seg(&mut segments, kind, &passage, Some(next_range));
            }
            next_range += 1;
            while idx < chars.len() && chars[idx].0 < slice_end {
                idx += 1;
            }
            continue;
        }

        if skipped.contains(&idx) {
            idx += 1;
            continue;
        }

        if ch == '(' && chars.get(idx + 1).is_some_and(|&(_, next)| next == '(') {
            let run = char_run_len(&chars, idx, '(');
            let flush_kind = if in_dhikr {
                if buffer.trim_end().ends_with(':') {
                    AdhkarSegmentKind::Narration
                } else {
                    AdhkarSegmentKind::Dhikr
                }
            } else {
                current_kind(in_addition, in_dhikr)
            };
            push_seg(&mut segments, flush_kind, &buffer, None);
            buffer.clear();
            in_dhikr = true;
            for _ in 0..run.saturating_sub(2) {
                buffer.push('(');
            }
            idx += run;
            continue;
        }

        if ch == ')' && chars.get(idx + 1).is_some_and(|&(_, next)| next == ')') {
            let run = char_run_len(&chars, idx, ')');
            for _ in 0..run.saturating_sub(2) {
                buffer.push(')');
            }
            if in_dhikr {
                let kind = current_kind(in_addition, in_dhikr);
                push_seg(&mut segments, kind, &buffer, None);
                buffer.clear();
                in_dhikr = false;
            }
            idx += run;
            continue;
        }

        if ch == '[' {
            let kind = current_kind(in_addition, in_dhikr);
            push_seg(&mut segments, kind, &buffer, None);
            buffer.clear();
            in_addition = true;
            idx += 1;
            continue;
        }

        if ch == ']' {
            if in_addition {
                let kind = current_kind(in_addition, in_dhikr);
                push_seg(&mut segments, kind, &buffer, None);
                buffer.clear();
                in_addition = false;
            }
            idx += 1;
            continue;
        }

        buffer.push(ch);
        idx += 1;
    }

    let kind = current_kind(in_addition, in_dhikr);
    push_seg(&mut segments, kind, &buffer, None);
    segments
}

/// Clean Arabic dhikr text for copy, share, and playback previews (`utils/adhkarText.ts` `adhkarCopyText`).
pub fn adhkar_copy_text(arabic: &str) -> String {
    let segments = parse_adhkar_arabic_segments(arabic, &[]);
    let mut narration_chars = 0usize;
    let mut total_chars = 0usize;
    for seg in &segments {
        let len = seg.text.chars().count();
        total_chars += len;
        if seg.kind == AdhkarSegmentKind::Narration {
            narration_chars += len;
        }
    }
    let keep_narration = narration_chars.saturating_mul(2) > total_chars;
    segments
        .into_iter()
        .filter(|s| keep_narration || s.kind != AdhkarSegmentKind::Narration)
        .map(|s| s.text)
        .collect::<Vec<_>>()
        .join(" ")
}

/// 60-character clean Arabic preview matching `sessionReducer.ts:14,32`.
pub fn adhkar_preview_text(arabic: &str) -> String {
    adhkar_copy_text(arabic)
        .chars()
        .take(ADHKAR_PREVIEW_CHARS)
        .collect()
}

fn char_run_len(chars: &[(usize, char)], start: usize, target: char) -> usize {
    let mut n = 0usize;
    while chars.get(start + n).is_some_and(|&(_, c)| c == target) {
        n += 1;
    }
    n
}

fn outer_paren_pair_indices(chars: &[(usize, char)]) -> HashSet<usize> {
    let Some(start) = chars.iter().position(|&(_, c)| !c.is_whitespace()) else {
        return HashSet::new();
    };
    if chars[start].1 != '(' {
        return HashSet::new();
    }
    let mut depth = 0u32;
    for (i, &(_, ch)) in chars.iter().enumerate().skip(start) {
        if ch == '(' {
            depth += 1;
        } else if ch == ')' {
            depth = depth.saturating_sub(1);
            if depth == 0 {
                let trailing_only_dot_or_ws = chars[i + 1..]
                    .iter()
                    .all(|&(_, c)| c.is_whitespace() || c == '.');
                if trailing_only_dot_or_ws {
                    let mut set = HashSet::with_capacity(2);
                    set.insert(start);
                    set.insert(i);
                    return set;
                }
                return HashSet::new();
            }
        }
    }
    HashSet::new()
}

fn without_unpaired(text: &str, open_char: char, close_char: char) -> String {
    let chars: Vec<char> = text.chars().collect();
    let mut open_stack = Vec::new();
    let mut drop_indices = HashSet::new();
    for (i, &c) in chars.iter().enumerate() {
        if c == open_char {
            open_stack.push(i);
        } else if c == close_char && open_stack.pop().is_none() {
            drop_indices.insert(i);
        }
    }
    for i in open_stack {
        drop_indices.insert(i);
    }
    if drop_indices.is_empty() {
        return text.to_owned();
    }
    chars
        .into_iter()
        .enumerate()
        .filter_map(|(i, c)| (!drop_indices.contains(&i)).then_some(c))
        .collect()
}

fn clean_arabic_segment_text(raw: &str, kind: AdhkarSegmentKind) -> String {
    let paired_parens = without_unpaired(raw, '(', ')');
    let paired = without_unpaired(&paired_parens, '﴿', '﴾');
    let base: String = if kind == AdhkarSegmentKind::Narration {
        paired
            .chars()
            .map(|c| if c == '(' || c == ')' { ' ' } else { c })
            .collect()
    } else {
        paired
    };

    // Collapse whitespace
    let mut collapsed = String::with_capacity(base.len());
    let mut prev_ws = false;
    for ch in base.chars() {
        if ch.is_whitespace() {
            if !prev_ws {
                collapsed.push(' ');
                prev_ws = true;
            }
        } else {
            collapsed.push(ch);
            prev_ws = false;
        }
    }

    // Tighten "( ." -> "(" and " )" -> ")"
    let mut tightened = String::with_capacity(collapsed.len());
    let cvec: Vec<char> = collapsed.chars().collect();
    let mut i = 0usize;
    while i < cvec.len() {
        let ch = cvec[i];
        if ch == '(' {
            tightened.push('(');
            i += 1;
            while i < cvec.len() && cvec[i].is_whitespace() {
                i += 1;
            }
            if i < cvec.len() && cvec[i] == '.' {
                i += 1;
                while i < cvec.len() && cvec[i].is_whitespace() {
                    i += 1;
                }
            }
            continue;
        }
        if ch == ' ' && cvec.get(i + 1) == Some(&')') {
            i += 1;
            continue;
        }
        if ch == ' '
            && cvec
                .get(i + 1)
                .is_some_and(|&n| matches!(n, '،' | ',' | '.' | ':' | ';' | '؛'))
        {
            i += 1;
            continue;
        }
        tightened.push(ch);
        i += 1;
    }

    let trimmed = tightened.trim_start_matches(|c: char| {
        c.is_whitespace() || matches!(c, '،' | ',' | '.' | ':' | ';' | '؛' | '-' | '–')
    });
    let final_str = trimmed.trim();
    if final_str.chars().any(|c| c.is_alphanumeric()) {
        final_str.to_owned()
    } else {
        String::new()
    }
}
