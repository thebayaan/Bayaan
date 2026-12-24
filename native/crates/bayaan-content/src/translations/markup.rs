//! Text helpers: translation markup stripping, HTML entity decoding and FTS5 query escaping.

/// Strips footnote `<sup ...>...</sup>` elements and inline HTML tags from translation text
/// and decodes common HTML entities.
pub fn strip_translation_markup(raw: &str) -> String {
    let mut no_sup = String::with_capacity(raw.len());
    let bytes = raw.as_bytes();
    let mut i = 0;

    while i < bytes.len() {
        if bytes[i] == b'<' {
            let rest = &raw[i..];
            if starts_with_ignore_ascii_case(rest, "<sup")
                && let Some(close_idx) = find_ignore_ascii_case(rest, "</sup>")
            {
                i += close_idx + "</sup>".len();
                continue;
            }
            if let Some(gt) = rest.find('>') {
                i += gt + 1;
                continue;
            }
        }
        if let Some(ch) = raw[i..].chars().next() {
            no_sup.push(ch);
            i += ch.len_utf8();
        } else {
            break;
        }
    }

    let decoded = decode_html_entities(&no_sup);
    decoded.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Decodes common named and numeric HTML entities (`&amp;`, `&nbsp;`, `&#39;`, `&#x...;`).
pub(crate) fn decode_html_entities(input: &str) -> String {
    if !input.contains('&') {
        return input.replace('\u{00A0}', " ");
    }
    let mut out = String::with_capacity(input.len());
    let mut rest = input;

    while let Some(amp) = rest.find('&') {
        out.push_str(&rest[..amp]);
        rest = &rest[amp..];
        if let Some(semi) = rest.as_bytes()[..rest.len().min(16)]
            .iter()
            .position(|&b| b == b';')
        {
            let entity = &rest[1..semi];
            let replacement = match entity {
                "amp" => Some("&".to_owned()),
                "lt" => Some("<".to_owned()),
                "gt" => Some(">".to_owned()),
                "quot" => Some("\"".to_owned()),
                "apos" | "#39" => Some("'".to_owned()),
                "nbsp" | "#160" => Some(" ".to_owned()),
                "mdash" => Some("—".to_owned()),
                "ndash" => Some("–".to_owned()),
                "lsquo" => Some("‘".to_owned()),
                "rsquo" => Some("’".to_owned()),
                "ldquo" => Some("“".to_owned()),
                "rdquo" => Some("”".to_owned()),
                s if s.starts_with("#x") || s.starts_with("#X") => u32::from_str_radix(&s[2..], 16)
                    .ok()
                    .and_then(char::from_u32)
                    .map(|c| c.to_string()),
                s if s.starts_with('#') => s[1..]
                    .parse::<u32>()
                    .ok()
                    .and_then(char::from_u32)
                    .map(|c| c.to_string()),
                _ => None,
            };
            if let Some(rep) = replacement {
                out.push_str(&rep);
                rest = &rest[semi + 1..];
                continue;
            }
        }
        out.push('&');
        rest = &rest[1..];
    }
    out.push_str(rest);
    out.replace('\u{00A0}', " ")
}

/// Safely escapes a user query into a valid SQLite FTS5 `MATCH` expression.
///
/// Each word is quoted verbatim, so FTS5 splits its punctuation and combining marks exactly as
/// it did when it indexed the text.
pub(crate) fn build_fts5_query(raw: &str) -> Option<String> {
    let quoted: Vec<String> = raw
        .split_whitespace()
        .filter(|tok| tok.chars().any(char::is_alphanumeric))
        // FTS5 reads the expression as a C string, so a NUL would cut it short.
        .map(|tok| format!("\"{}\"*", tok.replace('\0', "").replace('"', "\"\"")))
        .collect();
    (!quoted.is_empty()).then(|| quoted.join(" "))
}

pub(crate) fn starts_with_ignore_ascii_case(haystack: &str, needle: &str) -> bool {
    haystack.len() >= needle.len()
        && haystack.is_char_boundary(needle.len())
        && haystack[..needle.len()].eq_ignore_ascii_case(needle)
}

pub(crate) fn find_ignore_ascii_case(haystack: &str, needle: &str) -> Option<usize> {
    if needle.is_empty() {
        return Some(0);
    }
    let lower_h = haystack.to_ascii_lowercase();
    let lower_n = needle.to_ascii_lowercase();
    lower_h.find(&lower_n)
}
