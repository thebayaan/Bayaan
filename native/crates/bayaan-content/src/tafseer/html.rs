//! Zero-regex tafseer HTML sanitizer and parser into structured sections and plain text.

use super::model::{SanitizedTafseer, TafseerInlineSpan, TafseerSectionNode, TafseerSpanKind};
use crate::translations::{
    decode_html_entities, find_ignore_ascii_case, starts_with_ignore_ascii_case,
};

/// Sanitizes tafseer HTML (removing `<script>`/`<style>` blocks and unsafe markup)
/// and parses it into structured [`TafseerSectionNode`] blocks plus clean `plain_text`.
pub fn sanitize_tafseer_html(html: &str) -> SanitizedTafseer {
    let stripped_unsafe = strip_script_and_style_blocks(html);
    let sections = parse_tafseer_sections(&stripped_unsafe);

    let mut plain_lines = Vec::with_capacity(sections.len());
    for section in &sections {
        match section {
            TafseerSectionNode::Heading { text, .. } => {
                if !text.is_empty() {
                    plain_lines.push(text.clone());
                }
            }
            TafseerSectionNode::Paragraph { spans } => {
                // Spans carry their own spacing, exactly as the apps draw them.
                let text: String = spans.iter().map(|s| s.text.as_str()).collect();
                if !text.is_empty() {
                    plain_lines.push(text);
                }
            }
        }
    }

    SanitizedTafseer {
        sections,
        plain_text: plain_lines.join("\n\n"),
    }
}

/// Parses sanitized tafseer HTML into structured headings & styled inline paragraphs
/// matching `Bayaan/utils/tafseerHtmlParser.ts`.
///
/// Concatenating a paragraph's span texts gives its text: a space next to a span boundary stays
/// in one of the two spans. HTML without block tags (Kurdish edition 804) is laid out with raw
/// newlines, so those are kept as `\n`; next to block tags a newline is only source formatting.
pub fn parse_tafseer_sections(html: &str) -> Vec<TafseerSectionNode> {
    let trimmed = html.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }

    let keep_newlines = find_next_block_tag(trimmed).is_none();
    let mut nodes: Vec<TafseerSectionNode> = Vec::new();
    let mut cursor = 0usize;

    while cursor < trimmed.len() {
        let rest = &trimmed[cursor..];
        let Some((open_rel, tag_name, content_start_rel, close_tag)) = find_next_block_tag(rest)
        else {
            break;
        };

        // Any loose content before this block tag
        let before = &rest[..open_rel];
        push_inline_paragraph(&mut nodes, before, keep_newlines);

        let after_open = &rest[content_start_rel..];
        if let Some(close_rel) = find_ignore_ascii_case(after_open, close_tag) {
            let inner = &after_open[..close_rel];
            match tag_name {
                "h1" => push_heading(&mut nodes, 1, inner),
                "h2" => push_heading(&mut nodes, 2, inner),
                "h3" => push_heading(&mut nodes, 3, inner),
                _ => push_inline_paragraph(&mut nodes, inner, keep_newlines),
            }
            cursor += content_start_rel + close_rel + close_tag.len();
        } else {
            // Unclosed tag — treat remainder gracefully as plain content
            push_inline_paragraph(&mut nodes, after_open, keep_newlines);
            cursor = trimmed.len();
        }
    }

    if cursor < trimmed.len() {
        push_inline_paragraph(&mut nodes, &trimmed[cursor..], keep_newlines);
    }

    nodes
}

fn find_next_block_tag(s: &str) -> Option<(usize, &'static str, usize, &'static str)> {
    let candidates: [(&str, &str); 6] = [
        ("h1", "</h1>"),
        ("h2", "</h2>"),
        ("h3", "</h3>"),
        ("p", "</p>"),
        ("li", "</li>"),
        ("blockquote", "</blockquote>"),
    ];

    let mut best: Option<(usize, &'static str, usize, &'static str)> = None;
    let bytes = s.as_bytes();
    let mut i = 0;

    while i < bytes.len() {
        if bytes[i] == b'<' {
            let rest = &s[i..];
            for &(tag, close) in &candidates {
                let open_prefix_len = 1 + tag.len();
                if rest.len() > open_prefix_len
                    && rest.is_char_boundary(open_prefix_len)
                    && rest[1..open_prefix_len].eq_ignore_ascii_case(tag)
                {
                    let next_byte = rest.as_bytes()[open_prefix_len];
                    if (next_byte == b'>' || next_byte.is_ascii_whitespace())
                        && let Some(gt) = rest.find('>')
                    {
                        best = Some((i, tag, i + gt + 1, close));
                        return best;
                    }
                }
            }
        }
        if let Some(ch) = s[i..].chars().next() {
            i += ch.len_utf8();
        } else {
            break;
        }
    }

    best
}

fn push_heading(nodes: &mut Vec<TafseerSectionNode>, level: u8, inner_html: &str) {
    let text = collapse_ws(&decode_html_entities(&strip_all_tags(inner_html)));
    if !text.is_empty() {
        nodes.push(TafseerSectionNode::Heading { level, text });
    }
}

fn push_inline_paragraph(nodes: &mut Vec<TafseerSectionNode>, html: &str, keep_newlines: bool) {
    let spans = parse_inline_spans(html, keep_newlines);
    if !spans.is_empty() {
        nodes.push(TafseerSectionNode::Paragraph { spans });
    }
}

fn parse_inline_spans(html: &str, keep_newlines: bool) -> Vec<TafseerInlineSpan> {
    let mut spans: Vec<TafseerInlineSpan> = Vec::new();
    let mut push = |kind: TafseerSpanKind, piece: &str| {
        let text = decode_html_entities(&strip_all_tags(piece));
        push_span(
            &mut spans,
            kind,
            &collapse_ws_keep_edges(&text, keep_newlines),
        );
    };
    let mut cursor = 0usize;

    while cursor < html.len() {
        let rest = &html[cursor..];
        let Some(span_rel) = find_ignore_ascii_case(rest, "<span") else {
            break;
        };
        push(TafseerSpanKind::Text, &rest[..span_rel]);

        let from_span = &rest[span_rel..];
        let Some(gt_rel) = from_span.find('>') else {
            cursor = html.len();
            break;
        };
        let open_tag = &from_span[..gt_rel];
        let kind = classify_span_class(&extract_class_attr(open_tag).unwrap_or_default());
        let after_open = &from_span[gt_rel + 1..];

        if let Some(close_rel) = find_ignore_ascii_case(after_open, "</span>") {
            push(kind, &after_open[..close_rel]);
            cursor += span_rel + gt_rel + 1 + close_rel + "</span>".len();
        } else {
            push(kind, after_open);
            cursor = html.len();
        }
    }

    if cursor < html.len() {
        push(TafseerSpanKind::Text, &html[cursor..]);
    }

    if let Some(last) = spans.last_mut() {
        last.text.truncate(last.text.trim_end().len());
    }
    spans
}

/// Appends a [`collapse_ws_keep_edges`] piece, keeping exactly one whitespace character between
/// two words on either side of a span boundary and none at the start of the paragraph.
fn push_span(spans: &mut Vec<TafseerInlineSpan>, kind: TafseerSpanKind, piece: &str) {
    let body = piece.trim_start();
    let leading = piece.chars().next().filter(|c| c.is_whitespace());
    let mut text = piece;
    match spans.last_mut() {
        None => text = body,
        Some(prev) if prev.text.ends_with([' ', '\n']) => {
            if leading == Some('\n') {
                prev.text.pop();
                prev.text.push('\n');
            }
            text = body;
        }
        Some(prev) if body.is_empty() => prev.text.extend(leading),
        Some(_) => {}
    }
    if !body.is_empty() {
        spans.push(TafseerInlineSpan {
            kind,
            text: text.to_owned(),
        });
    }
}

fn classify_span_class(class_name: &str) -> TafseerSpanKind {
    let lower = class_name.to_ascii_lowercase();
    if lower.contains("blue") {
        TafseerSpanKind::Narrator
    } else if lower.contains("red") {
        TafseerSpanKind::Hadith
    } else if lower.contains("arabic") || lower.contains("qpc-hafs") {
        TafseerSpanKind::QuranQuote
    } else if lower.contains("brown") || lower.contains("reference") {
        TafseerSpanKind::Reference
    } else {
        TafseerSpanKind::Text
    }
}

fn extract_class_attr(open_tag: &str) -> Option<String> {
    let idx = find_ignore_ascii_case(open_tag, "class=")?;
    let after = &open_tag[idx + "class=".len()..].trim_start();
    let quote = after.as_bytes().first().copied()?;
    if quote == b'"' || quote == b'\'' {
        let rest = &after[1..];
        let end = rest.find(quote as char)?;
        Some(rest[..end].to_owned())
    } else {
        let end = after
            .find(|c: char| c.is_whitespace() || c == '>')
            .unwrap_or(after.len());
        Some(after[..end].to_owned())
    }
}

fn strip_script_and_style_blocks(html: &str) -> String {
    let mut out = String::with_capacity(html.len());
    let mut cursor = 0usize;
    let bytes = html.as_bytes();

    while cursor < bytes.len() {
        if bytes[cursor] == b'<' {
            let rest = &html[cursor..];
            if starts_with_ignore_ascii_case(rest, "<script") {
                if let Some(end) = find_ignore_ascii_case(rest, "</script>") {
                    cursor += end + "</script>".len();
                    continue;
                } else {
                    break;
                }
            }
            if starts_with_ignore_ascii_case(rest, "<style") {
                if let Some(end) = find_ignore_ascii_case(rest, "</style>") {
                    cursor += end + "</style>".len();
                    continue;
                } else {
                    break;
                }
            }
        }
        if let Some(ch) = html[cursor..].chars().next() {
            out.push(ch);
            cursor += ch.len_utf8();
        } else {
            break;
        }
    }
    out
}

/// Tags that only style text: RN drops them without adding a space, so `(<b>x</b>)` stays tight.
const INLINE_TAGS: [&str; 12] = [
    "span", "b", "strong", "i", "em", "u", "a", "sup", "sub", "small", "font", "mark",
];

/// Removes every tag. A tag that is not in [`INLINE_TAGS`] (`<br>`, `<div>`) leaves a space.
fn strip_all_tags(html: &str) -> String {
    let mut out = String::with_capacity(html.len());
    let mut rest = html;
    while let Some(lt) = rest.find('<') {
        out.push_str(&rest[..lt]);
        let after = &rest[lt + 1..];
        let (tag, tail) = after.split_once('>').unwrap_or((after, ""));
        let name = tag
            .trim_start_matches('/')
            .split(|c: char| !c.is_ascii_alphanumeric())
            .next()
            .unwrap_or_default();
        if !INLINE_TAGS.iter().any(|t| t.eq_ignore_ascii_case(name)) {
            out.push(' ');
        }
        rest = tail;
    }
    out.push_str(rest);
    out
}

fn collapse_ws(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Collapses each whitespace run to one space without trimming the ends. With `keep_newlines`, a
/// run that contains a newline becomes one `\n` instead.
fn collapse_ws_keep_edges(s: &str, keep_newlines: bool) -> String {
    let mut out = String::with_capacity(s.len());
    let mut run: Option<char> = None;
    for ch in s.chars() {
        if ch.is_whitespace() {
            if keep_newlines && ch == '\n' {
                run = Some('\n');
            } else {
                run.get_or_insert(' ');
            }
        } else {
            out.extend(run.take());
            out.push(ch);
        }
    }
    out.extend(run);
    out
}
