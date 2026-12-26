//! Segmentation of the English translations into dhikr, narration and reference
//! parts, and the copy text and card label built from them.

use serde::{Deserialize, Serialize};

use super::*;

// ── English Translation Segmentation & Copy Text (`utils/adhkarText.ts:224-600`) ──

/// Semantic kind of a parsed Adhkar English translation segment (`utils/adhkarText.ts:236`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AdhkarTranslationSegmentKind {
    Dhikr,
    Narration,
    Reference,
}

/// Ordered semantic segment of an Adhkar English translation (`utils/adhkarText.ts:238-241`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarTranslationSegment {
    pub kind: AdhkarTranslationSegmentKind,
    pub text: String,
}

/// Collapses self-contained `((x))` pairs to `(x)` while keeping nested parentheses balanced
/// (`utils/adhkarText.ts:224-226`).
pub fn clean_adhkar_translation(translation: &str) -> String {
    let mut out = String::with_capacity(translation.len());
    let bytes = translation.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        if bytes[i] == b'(' && i + 1 < bytes.len() && bytes[i + 1] == b'(' {
            let inner_start = i + 2;
            let mut j = inner_start;
            while j < bytes.len() && bytes[j] != b'(' && bytes[j] != b')' {
                j += 1;
            }
            if j + 1 < bytes.len() && bytes[j] == b')' && bytes[j + 1] == b')' {
                out.push('(');
                out.push_str(&translation[inner_start..j]);
                out.push(')');
                i = j + 2;
                continue;
            }
        }
        let Some(ch) = translation[i..].chars().next() else {
            break;
        };
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

#[derive(Debug, Clone)]
enum TranslationNode {
    Text(String),
    Label(String),
    Group(Vec<TranslationNode>),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum TranslationGroupRole {
    Reference,
    Count,
    Inline,
    Gloss,
    Quote,
    Dhikr,
    Narration,
}

struct TranslationNeighbours {
    before: String,
    previous_role: Option<TranslationGroupRole>,
    after: String,
    at_start: bool,
}

struct TranslationRunPiece {
    reference: bool,
    text: String,
}

fn parse_translation_tree(text: &str) -> Vec<TranslationNode> {
    let mut stack: Vec<Vec<TranslationNode>> = vec![Vec::new()];
    let mut i = 0usize;
    let bytes = text.as_bytes();
    let mut plain_start = 0usize;

    let flush_plain = |stack: &mut [Vec<TranslationNode>], text: &str, start: usize, end: usize| {
        if start < end
            && let Some(children) = stack.last_mut()
        {
            children.push(TranslationNode::Text(text[start..end].to_owned()));
        }
    };

    while i < bytes.len() {
        let b = bytes[i];
        if b == b'(' {
            flush_plain(&mut stack, text, plain_start, i);
            stack.push(Vec::new());
            i += 1;
            plain_start = i;
            continue;
        }
        if b == b')' {
            flush_plain(&mut stack, text, plain_start, i);
            if stack.len() > 1
                && let Some(group_children) = stack.pop()
                && let Some(parent) = stack.last_mut()
            {
                parent.push(TranslationNode::Group(group_children));
            }
            i += 1;
            plain_start = i;
            continue;
        }
        if b == b'['
            && i + 7 <= bytes.len()
            && text[i + 1..i + 7].eq_ignore_ascii_case("soorah")
            && let Some(rel_close) = text[i..].find(']')
        {
            flush_plain(&mut stack, text, plain_start, i);
            let close_end = i + rel_close + 1;
            if let Some(children) = stack.last_mut() {
                children.push(TranslationNode::Label(text[i..close_end].to_owned()));
            }
            i = close_end;
            plain_start = i;
            continue;
        }
        i += 1;
    }
    flush_plain(&mut stack, text, plain_start, bytes.len());

    // Unclosed "(" is dropped and its children remain inline in the parent.
    while stack.len() > 1 {
        if let Some(open_children) = stack.pop()
            && let Some(parent) = stack.last_mut()
        {
            parent.extend(open_children);
        }
    }
    stack.pop().unwrap_or_default()
}

fn tidy_translation(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut prev_ws = false;
    for ch in text.chars() {
        if ch.is_whitespace() {
            if !prev_ws {
                out.push(' ');
                prev_ws = true;
            }
        } else {
            out.push(ch);
            prev_ws = false;
        }
    }
    out.trim().to_owned()
}

fn translation_label_text(label: &str) -> String {
    let replaced: String = label
        .chars()
        .map(|c| {
            if matches!(c, '[' | ']' | '(' | ')') {
                ' '
            } else {
                c
            }
        })
        .collect();
    tidy_translation(&replaced)
}

fn translation_flat_text(nodes: &[TranslationNode]) -> String {
    let mut out = String::new();
    for node in nodes {
        match node {
            TranslationNode::Text(t) => out.push_str(t),
            TranslationNode::Label(l) => out.push_str(&translation_label_text(l)),
            TranslationNode::Group(children) => {
                out.push('(');
                out.push_str(&translation_flat_text(children));
                out.push(')');
            }
        }
    }
    out
}

fn translation_own_text(nodes: &[TranslationNode]) -> String {
    let mut out = String::new();
    for node in nodes {
        match node {
            TranslationNode::Text(t) => out.push_str(t),
            TranslationNode::Label(_) | TranslationNode::Group(_) => out.push(' '),
        }
    }
    out
}

fn is_ascii_word_char(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'_'
}

fn contains_ascii_word_ci(haystack: &str, words: &[&str]) -> bool {
    let lower = haystack.to_ascii_lowercase();
    let bytes = lower.as_bytes();
    for &word in words {
        let wbytes = word.as_bytes();
        let mut start = 0usize;
        while let Some(pos) = lower[start..].find(word) {
            let abs = start + pos;
            let end = abs + wbytes.len();
            let left_ok = abs == 0 || !is_ascii_word_char(bytes[abs - 1]);
            let right_ok = end == bytes.len() || !is_ascii_word_char(bytes[end]);
            if left_ok && right_ok {
                return true;
            }
            start = abs + 1;
        }
    }
    false
}

fn is_translation_honorific(inner: &str) -> bool {
    if inner == "ﷺ" {
        return true;
    }
    let lower = inner.to_ascii_lowercase();
    if matches!(lower.as_str(), "pbuh" | "or prayers of peace") {
        return true;
    }
    for prefix in ["sal-allaahu", "radhi-yallaahu"] {
        if let Some(rest) = lower.strip_prefix(prefix)
            && (rest.is_empty()
                || !rest.as_bytes()[0].is_ascii_alphanumeric() && !rest.starts_with('_'))
        {
            return true;
        }
    }
    false
}

fn is_translation_definition(inner: &str) -> bool {
    let Some(colon_idx) = inner.find(':') else {
        return false;
    };
    let head = inner[..colon_idx].trim_end();
    if head.is_empty() {
        return false;
    }
    let mut token_count = 0usize;
    let mut in_token = false;
    let mut prev_sep = false;
    for ch in head.chars() {
        if ch == ' ' || ch == '-' {
            if !in_token || prev_sep {
                return false;
            }
            in_token = false;
            prev_sep = true;
        } else if ch.is_whitespace() || matches!(ch, ',' | '.' | ':' | ';' | '(' | ')') {
            return false;
        } else {
            if !in_token {
                token_count += 1;
                if token_count > 6 {
                    return false;
                }
                in_token = true;
            }
            prev_sep = false;
        }
    }
    in_token && (1..=6).contains(&token_count)
}

fn is_translation_speech_head(inner: &str) -> bool {
    let Some(colon_idx) = inner.find(':') else {
        return false;
    };
    let head = inner[..colon_idx].trim_end();
    let lower = head.to_ascii_lowercase();
    for verb in [
        "said", "says", "say", "narrated", "reported", "related", "replied",
    ] {
        if let Some(before) = lower.strip_suffix(verb)
            && (before.is_empty() || !is_ascii_word_char(before.as_bytes()[before.len() - 1]))
        {
            return true;
        }
    }
    false
}

fn is_translation_narration_start(inner: &str) -> bool {
    let lower = inner.to_ascii_lowercase();
    lower.starts_with("this supplication")
        || lower.starts_with("e.g.")
        || lower.starts_with("i.e.")
        || inner.starts_with('…')
}

fn is_translation_narration_like(inner: &str) -> bool {
    (is_translation_definition(inner) && !is_translation_speech_head(inner))
        || is_translation_narration_start(inner)
        || inner.ends_with(':')
}

fn is_translation_dhikr_start(inner: &str) -> bool {
    let stripped = inner.trim_start_matches(['\'', '‘', '’', '"']);
    let lower = stripped.to_ascii_lowercase();
    for phrase in [
        "o allah",
        "o our lord",
        "i take refuge",
        "i seek refuge",
        "none has the right",
        "how perfect",
        "all praise",
        "in the name of allah",
    ] {
        if let Some(rest) = lower.strip_prefix(phrase)
            && (rest.is_empty() || !is_ascii_word_char(rest.as_bytes()[0]))
        {
            return true;
        }
    }
    false
}

fn introduces_speech(s: &str) -> bool {
    let trimmed = s
        .trim_end()
        .trim_end_matches(['\'', '‘', '’', '"'])
        .trim_end();
    trimmed.ends_with(':')
}

fn ends_sentence(s: &str) -> bool {
    let trimmed = s.trim_end().trim_end_matches(['\'', '‘', '’', '"']);
    trimmed.ends_with(['.', '!', '?', '…'])
}

fn starts_ascii_word(s: &str) -> bool {
    s.trim_start()
        .chars()
        .next()
        .is_some_and(|c| c.is_ascii_alphabetic())
}

fn after_word_or_comma(s: &str) -> bool {
    s.trim_end()
        .chars()
        .next_back()
        .is_some_and(|c| c.is_alphanumeric() || c == ',')
}

fn translation_neighbours(
    nodes: &[TranslationNode],
    index: usize,
    roles: &HashMap<usize, TranslationGroupRole>,
) -> TranslationNeighbours {
    let mut before = String::new();
    let mut previous_role = None;
    let mut at_start = true;
    for i in (0..index).rev() {
        match &nodes[i] {
            TranslationNode::Group(_) => {
                at_start = false;
                if before.trim().is_empty() {
                    previous_role = roles.get(&i).copied();
                }
                break;
            }
            TranslationNode::Text(t) => {
                before = format!("{t}{before}");
            }
            TranslationNode::Label(l) => {
                let lt = translation_label_text(l);
                before = format!("{lt}{before}");
            }
        }
    }
    if !before.trim().is_empty() {
        at_start = false;
    }
    let mut after = String::new();
    for node in &nodes[(index + 1)..] {
        match node {
            TranslationNode::Group(_) => break,
            TranslationNode::Text(t) => after.push_str(t),
            TranslationNode::Label(l) => after.push_str(&translation_label_text(l)),
        }
    }
    TranslationNeighbours {
        before,
        previous_role,
        after,
        at_start,
    }
}

fn translation_group_role(
    group: &[TranslationNode],
    around: &TranslationNeighbours,
    parent_kind: AdhkarTranslationSegmentKind,
    top_level: bool,
) -> TranslationGroupRole {
    const MAX_COUNT_NOTE: usize = 60;
    const MAX_SPOKEN_GLOSS: usize = 20;

    let inner = tidy_translation(&translation_flat_text(group));
    if !inner.is_empty() && inner.bytes().all(|b| b.is_ascii_digit()) {
        return TranslationGroupRole::Reference;
    }
    let only_labels = group.iter().any(|n| matches!(n, TranslationNode::Label(_)))
        && group.iter().all(|n| match n {
            TranslationNode::Label(_) => true,
            TranslationNode::Text(t) => t.trim().is_empty(),
            TranslationNode::Group(_) => false,
        });
    if only_labels {
        return TranslationGroupRole::Reference;
    }
    if is_translation_honorific(&inner) {
        return TranslationGroupRole::Inline;
    }
    if contains_ascii_word_ci(
        &translation_own_text(group),
        &["time", "times", "once", "twice", "thrice"],
    ) && inner.chars().count() <= MAX_COUNT_NOTE
    {
        return TranslationGroupRole::Count;
    }
    let first_non_empty = group.iter().find(|n| match n {
        TranslationNode::Text(t) => !t.trim().is_empty(),
        _ => true,
    });
    if matches!(first_non_empty, Some(TranslationNode::Label(_))) {
        return TranslationGroupRole::Dhikr;
    }
    if introduces_speech(&around.before) {
        let is_gloss = inner.chars().count() <= MAX_SPOKEN_GLOSS
            && starts_ascii_word(&around.after)
            && !ends_sentence(&inner);
        return if is_gloss {
            TranslationGroupRole::Gloss
        } else {
            TranslationGroupRole::Quote
        };
    }
    if around.at_start {
        if is_translation_narration_like(&inner) {
            return TranslationGroupRole::Narration;
        }
        if top_level {
            return TranslationGroupRole::Dhikr;
        }
        return if parent_kind == AdhkarTranslationSegmentKind::Dhikr {
            TranslationGroupRole::Inline
        } else {
            TranslationGroupRole::Gloss
        };
    }
    if around.previous_role.is_none() && after_word_or_comma(&around.before) {
        return TranslationGroupRole::Gloss;
    }
    if is_translation_narration_like(&inner) {
        return TranslationGroupRole::Narration;
    }
    if around.previous_role == Some(TranslationGroupRole::Quote) {
        return TranslationGroupRole::Quote;
    }
    if is_translation_dhikr_start(&inner) {
        TranslationGroupRole::Dhikr
    } else {
        TranslationGroupRole::Narration
    }
}

fn translation_has_dhikr(
    nodes: &[TranslationNode],
    parent_kind: AdhkarTranslationSegmentKind,
    top_level: bool,
) -> bool {
    let mut roles = HashMap::new();
    for (index, node) in nodes.iter().enumerate() {
        let TranslationNode::Group(children) = node else {
            continue;
        };
        let around = translation_neighbours(nodes, index, &roles);
        let role = translation_group_role(children, &around, parent_kind, top_level);
        roles.insert(index, role);
        if matches!(
            role,
            TranslationGroupRole::Dhikr | TranslationGroupRole::Quote
        ) {
            return true;
        }
        if role == TranslationGroupRole::Narration
            && translation_has_dhikr(children, AdhkarTranslationSegmentKind::Narration, false)
        {
            return true;
        }
    }
    false
}

fn segment_translation_nodes(
    nodes: &[TranslationNode],
    kind: AdhkarTranslationSegmentKind,
    top_level: bool,
    out: &mut Vec<AdhkarTranslationSegment>,
) {
    let mut roles = HashMap::new();
    let mut run: Vec<TranslationRunPiece> = Vec::new();
    let mut after_quote = false;

    let flush = |run: &mut Vec<TranslationRunPiece>,
                 after_quote: bool,
                 out: &mut Vec<AdhkarTranslationSegment>| {
        if run.is_empty() {
            return;
        }
        let non_ref_text: String = run
            .iter()
            .filter(|p| !p.reference)
            .map(|p| p.text.as_str())
            .collect();
        let run_kind = if top_level && run.iter().any(|p| p.reference) {
            AdhkarTranslationSegmentKind::Dhikr
        } else if after_quote || introduces_speech(&non_ref_text) {
            AdhkarTranslationSegmentKind::Narration
        } else {
            kind
        };
        let mut buffer = String::new();
        for piece in run.drain(..) {
            if !piece.reference {
                buffer.push_str(&piece.text);
            } else {
                out.push(AdhkarTranslationSegment {
                    kind: run_kind,
                    text: std::mem::take(&mut buffer),
                });
                out.push(AdhkarTranslationSegment {
                    kind: AdhkarTranslationSegmentKind::Reference,
                    text: piece.text,
                });
            }
        }
        out.push(AdhkarTranslationSegment {
            kind: run_kind,
            text: buffer,
        });
    };

    for (index, node) in nodes.iter().enumerate() {
        match node {
            TranslationNode::Text(t) => run.push(TranslationRunPiece {
                reference: false,
                text: t.clone(),
            }),
            TranslationNode::Label(l) => run.push(TranslationRunPiece {
                reference: true,
                text: translation_label_text(l),
            }),
            TranslationNode::Group(children) => {
                let around = translation_neighbours(nodes, index, &roles);
                let role = translation_group_role(children, &around, kind, top_level);
                roles.insert(index, role);
                let inner = tidy_translation(&translation_flat_text(children));
                match role {
                    TranslationGroupRole::Reference => run.push(TranslationRunPiece {
                        reference: true,
                        text: inner,
                    }),
                    TranslationGroupRole::Inline => run.push(TranslationRunPiece {
                        reference: false,
                        text: inner,
                    }),
                    TranslationGroupRole::Gloss => run.push(TranslationRunPiece {
                        reference: false,
                        text: format!("({inner})"),
                    }),
                    TranslationGroupRole::Count => {
                        flush(&mut run, after_quote, out);
                        let cleaned: String = inner
                            .chars()
                            .map(|c| {
                                if matches!(c, '[' | ']' | '(' | ')') {
                                    ' '
                                } else {
                                    c
                                }
                            })
                            .collect();
                        out.push(AdhkarTranslationSegment {
                            kind: AdhkarTranslationSegmentKind::Narration,
                            text: cleaned,
                        });
                    }
                    TranslationGroupRole::Quote => {
                        flush(&mut run, after_quote, out);
                        segment_translation_nodes(
                            children,
                            AdhkarTranslationSegmentKind::Dhikr,
                            false,
                            out,
                        );
                        after_quote = true;
                    }
                    TranslationGroupRole::Dhikr => {
                        flush(&mut run, after_quote, out);
                        segment_translation_nodes(
                            children,
                            AdhkarTranslationSegmentKind::Dhikr,
                            false,
                            out,
                        );
                    }
                    TranslationGroupRole::Narration => {
                        flush(&mut run, after_quote, out);
                        segment_translation_nodes(
                            children,
                            AdhkarTranslationSegmentKind::Narration,
                            false,
                            out,
                        );
                    }
                }
            }
        }
    }
    flush(&mut run, after_quote, out);
}

fn polish_translation_segment(raw: &str) -> String {
    let tidied = tidy_translation(raw);
    let trimmed = tidied
        .trim_start_matches(|c: char| c.is_whitespace() || matches!(c, ',' | '.' | ';' | ':'));
    let chars: Vec<char> = trimmed.chars().collect();
    let mut out = String::with_capacity(trimmed.len());
    let mut i = 0usize;
    while i < chars.len() {
        let ch = chars[i];
        if ch == ' '
            && chars
                .get(i + 1)
                .is_some_and(|&n| matches!(n, ',' | '.' | ';' | ':' | '!' | '?' | ')'))
        {
            i += 1;
            continue;
        }
        if ch == '(' {
            out.push('(');
            i += 1;
            while i < chars.len() && chars[i].is_whitespace() {
                i += 1;
            }
            continue;
        }
        out.push(ch);
        i += 1;
    }
    out
}

/// Ordered segments of an Adhkar English translation, stripping dhikr wrapper, count, and footnote
/// parentheses (`develop-ref/utils/adhkarText.ts:536-558`).
pub fn segment_adhkar_translation(translation: &str) -> Vec<AdhkarTranslationSegment> {
    let cleaned = clean_adhkar_translation(translation);
    let tree = parse_translation_tree(&cleaned);
    let initial_kind = if translation_has_dhikr(&tree, AdhkarTranslationSegmentKind::Dhikr, true) {
        AdhkarTranslationSegmentKind::Narration
    } else {
        AdhkarTranslationSegmentKind::Dhikr
    };
    let mut raw = Vec::new();
    segment_translation_nodes(&tree, initial_kind, true, &mut raw);

    let mut segments: Vec<AdhkarTranslationSegment> = Vec::new();
    for seg in raw {
        let text = polish_translation_segment(&seg.text);
        if !text.chars().any(|c| c.is_alphanumeric()) {
            continue;
        }
        if let Some(last) = segments.last_mut()
            && last.kind == seg.kind
            && seg.kind != AdhkarTranslationSegmentKind::Reference
        {
            last.text.push(' ');
            last.text.push_str(&text);
        } else {
            segments.push(AdhkarTranslationSegment {
                kind: seg.kind,
                text,
            });
        }
    }
    segments
}

/// Clean English translation for copy and share (`develop-ref/utils/adhkarText.ts:564-579`),
/// omitting `Reference` segments and dropping brief narration wrappers unless narration > 50%.
pub fn adhkar_translation_copy_text(translation: &str) -> String {
    let segments: Vec<AdhkarTranslationSegment> = segment_adhkar_translation(translation)
        .into_iter()
        .filter(|s| s.kind != AdhkarTranslationSegmentKind::Reference)
        .collect();
    let mut narration_len = 0usize;
    let mut total_len = 0usize;
    for seg in &segments {
        let len = seg.text.chars().count();
        total_len += len;
        if seg.kind == AdhkarTranslationSegmentKind::Narration {
            narration_len += len;
        }
    }
    let keep_narration = narration_len.saturating_mul(2) > total_len;
    segments
        .into_iter()
        .filter(|s| keep_narration || s.kind != AdhkarTranslationSegmentKind::Narration)
        .map(|s| s.text)
        .collect::<Vec<_>>()
        .join(" ")
}

/// Screen reader label for a list card (`develop-ref/utils/adhkarText.ts:586-600`).
pub fn adhkar_card_label(arabic: &str, translation: Option<&str>) -> String {
    let spoken_raw: String = adhkar_copy_text(arabic)
        .chars()
        .map(|c| {
            if matches!(c, '\u{FD3E}' | '\u{FD3F}' | '*') {
                ' '
            } else {
                c
            }
        })
        .collect();
    let spoken = tidy_translation(&spoken_raw);
    let Some(trans) = translation.filter(|t| !t.trim().is_empty()) else {
        return spoken;
    };
    let english = segment_adhkar_translation(trans)
        .into_iter()
        .filter(|s| s.kind != AdhkarTranslationSegmentKind::Reference)
        .map(|s| s.text)
        .collect::<Vec<_>>()
        .join(" ");
    if english.is_empty() {
        spoken
    } else {
        format!("{spoken}. {english}")
    }
}
