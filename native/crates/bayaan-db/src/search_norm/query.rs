//! Quran search query preprocessing, parsing and root candidate expansion.

use super::chars::{
    fold_arabic_char, fold_arabic_letters, fold_spelling, is_arabic_letter, is_arabic_mark,
    is_bidi_or_zero_width, is_hamza_char, is_unicode_letter, is_unicode_mark,
};
use super::imlaei::prepare_word;
use super::word_forms::spellings_of;
use super::{
    ParsedQuranQuery, QURAN_OPENINGS, QURAN_QUERY_INPUT_LIMIT, QURAN_QUERY_MAX_LENGTH,
    QURAN_QUERY_MAX_TOKENS, QuranQueryToken,
};
use bayaan_quran::normalize::{swap_keyboard_layout, unicode_nfkc};

// ── Query Preprocessing, Parsing & Root Candidates ──────────────────────────

/// Strips maddah (`\u{0653}`) before NFKC, converts Arabic-Indic/Persian digits to ASCII,
/// strips bidi/zero-width marks, lowercases, and limits input to 2000 chars.
pub(crate) fn preprocess_input(input: &str) -> String {
    let without_maddah: String = input.chars().filter(|&c| c != '\u{0653}').collect();
    let normalized = unicode_nfkc(&without_maddah);
    let mut out = String::with_capacity(normalized.len());
    for c in normalized.chars() {
        if is_bidi_or_zero_width(c) {
            continue;
        }
        let mapped = match c {
            '\u{0660}'..='\u{0669}' => char::from(b'0' + (c as u32 - 0x0660) as u8),
            '\u{06F0}'..='\u{06F9}' => char::from(b'0' + (c as u32 - 0x06F0) as u8),
            other => other,
        };
        for lc in mapped.to_lowercase() {
            out.push(lc);
        }
    }
    out.chars().take(QURAN_QUERY_INPUT_LIMIT).collect()
}

fn query_key(token: &str) -> String {
    spellings_of(&prepare_word(token)).imlaei
}

/// Prepares a single raw token (Uthmani or Imla'i) and folds it to a `quran-search-v1.db` form key.
pub fn fold_quran_query_word(word: &str) -> String {
    let without_maddah: String = word.chars().filter(|&c| c != '\u{0653}').collect();
    let nfkc = unicode_nfkc(&without_maddah);
    let cleaned: String = nfkc
        .chars()
        .filter(|&c| !is_bidi_or_zero_width(c))
        .collect();
    query_key(&cleaned)
}

fn raw_letters(token: &str) -> String {
    prepare_word(token)
        .chars()
        .filter(|&c| !is_arabic_mark(c) && is_unicode_letter(c))
        .collect()
}

fn is_opening_str(folded: &str) -> bool {
    QURAN_OPENINGS.contains(&folded)
}

fn starts_with_drawn_opening(raw_query: &str) -> bool {
    let Some(first) = raw_query.split_whitespace().next() else {
        return false;
    };
    if !first.contains('\u{0653}') {
        return false;
    }
    let folded = fold_spelling(&raw_letters(first));
    is_opening_str(&folded)
}

pub(crate) fn strip_root_prefix(text: &str) -> Option<&str> {
    let trimmed = text.trim_start();
    for prefix in ["root", "جذر"] {
        if let Some(rest) = trimmed.strip_prefix(prefix) {
            let after_ws = rest.trim_start();
            if let Some(after_colon) = after_ws
                .strip_prefix(':')
                .or_else(|| after_ws.strip_prefix('：'))
            {
                return Some(after_colon.trim_start());
            }
        }
    }
    None
}

fn split_pasted_ayahs(text: &str) -> Vec<String> {
    let chars: Vec<char> = text.chars().collect();
    let mut segments = Vec::new();
    let mut current = String::new();
    let mut i = 0;

    while i < chars.len() {
        let c = chars[i];
        if c == '\u{06DD}' {
            segments.push(std::mem::take(&mut current));
            i += 1;
            while i < chars.len() && chars[i].is_ascii_digit() {
                i += 1;
            }
            continue;
        }
        if matches!(c, '\u{FD3E}' | '\u{FD3F}' | '(' | '[') {
            let mut j = i + 1;
            while j < chars.len() && chars[j].is_whitespace() {
                j += 1;
            }
            let num_start = j;
            while j < chars.len() && chars[j].is_ascii_digit() {
                j += 1;
            }
            let has_digits = j > num_start;
            while j < chars.len() && chars[j].is_whitespace() {
                j += 1;
            }
            let closes = j < chars.len()
                && match c {
                    '\u{FD3E}' | '\u{FD3F}' => matches!(chars[j], '\u{FD3E}' | '\u{FD3F}'),
                    '(' | '[' => matches!(chars[j], ')' | ']'),
                    _ => false,
                };
            if has_digits && closes {
                segments.push(std::mem::take(&mut current));
                i = j + 1;
                continue;
            }
        }
        current.push(c);
        i += 1;
    }
    segments.push(current);
    segments
}

fn joins_next_word(word: &str) -> bool {
    let letters = raw_letters(word);
    if letters == "إل" {
        return true;
    }
    let folded = fold_arabic_letters(&letters);
    let bare = folded
        .strip_prefix('و')
        .filter(|rest| *rest == "يا")
        .unwrap_or(folded.as_str());
    (bare == "يا" || bare == "ها") && !word.chars().any(is_hamza_char)
}

fn join_proclitic_letters(words: &mut Vec<String>, starts: &mut Vec<bool>, ends: &mut Vec<bool>) {
    if words.len() < 2 {
        return;
    }
    let mut i = words.len() - 2;
    loop {
        let letter = fold_arabic_letters(&raw_letters(&words[i]));
        let next_letters = raw_letters(&words[i + 1]);
        let is_proclitic = matches!(letter.as_str(), "و" | "ف" | "ب" | "ل" | "ك");
        if is_proclitic && next_letters.chars().count() >= 2 && !starts[i + 1] {
            let merged = if letter == "ل"
                && (next_letters.starts_with("ال") || next_letters.starts_with("ٱل"))
            {
                let mut rest = next_letters.chars();
                let _ = rest.next();
                let mut s = String::from('ل');
                s.extend(rest);
                if let Some(after_triple) = s.strip_prefix("للل") {
                    format!("لل{after_triple}")
                } else {
                    s
                }
            } else {
                format!("{}{}", words[i], words[i + 1])
            };
            let start_flag = starts[i];
            let end_flag = ends[i + 1];
            words.splice(i..=i + 1, std::iter::once(merged));
            starts.splice(i..=i + 1, std::iter::once(start_flag));
            ends.splice(i..=i + 1, std::iter::once(end_flag));
        }
        if i == 0 {
            break;
        }
        i -= 1;
    }
}

fn is_pronoun_suffix(s: &str) -> bool {
    matches!(
        s,
        "ه" | "ها" | "هم" | "هما" | "هن" | "ك" | "كم" | "كما" | "كن" | "نا"
    )
}

fn case_seat_at(chars: &[char]) -> Option<usize> {
    let letters: Vec<usize> = chars
        .iter()
        .enumerate()
        .filter(|&(_, &c)| !is_unicode_mark(c) && c != '\u{0640}')
        .map(|(i, _)| i)
        .collect();
    if letters.len() < 4 {
        return None;
    }
    for j in 2..letters.len().saturating_sub(1) {
        let at = letters[j];
        if chars[at] != 'ؤ' && chars[at] != 'ئ' {
            continue;
        }
        if chars[letters[j - 1]] != 'ا' {
            continue;
        }
        let suffix: String = letters[j + 1..].iter().map(|&idx| chars[idx]).collect();
        if is_pronoun_suffix(&suffix) {
            return Some(at);
        }
    }
    None
}

fn build_token_keys(parts: &[String]) -> (Vec<String>, Vec<String>) {
    let mut chars = Vec::new();
    let mut seats = Vec::new();
    for word in parts {
        for (i, c) in word.chars().enumerate() {
            if c == 'ؤ' || c == 'ئ' || ((c == 'أ' || c == 'إ') && i > 0) {
                seats.push(chars.len());
            }
            chars.push(c);
        }
    }
    seats.truncate(2);

    let mut keys = Vec::new();
    let seat_count = seats.len();
    let combos = 1usize << seat_count;
    for mask in 0..combos {
        let mut candidate = String::with_capacity(chars.len() * 2);
        for (idx, &c) in chars.iter().enumerate() {
            let dropped = seats.iter().enumerate().any(|(j, &seat_idx)| {
                let bit = seat_count - 1 - j;
                seat_idx == idx && ((mask >> bit) & 1) == 1
            });
            if !dropped {
                candidate.push(c);
            }
        }
        let key = query_key(&candidate);
        if !key.is_empty() && !keys.contains(&key) {
            keys.push(key);
        }
    }

    let mut case_keys = Vec::new();
    if let Some(at) = case_seat_at(&chars) {
        for seat in ['ء', 'ؤ', 'ئ'] {
            if seat == chars[at] {
                continue;
            }
            let mut copy = chars.clone();
            copy[at] = seat;
            let candidate: String = copy.into_iter().collect();
            let key = query_key(&candidate);
            if !key.is_empty()
                && keys.first().map(String::as_str) != Some(key.as_str())
                && !case_keys.contains(&key)
            {
                case_keys.push(key);
            }
        }
    }

    let first_key = keys.first().cloned();
    keys.retain(|k| first_key.as_deref() == Some(k.as_str()) || !case_keys.contains(k));
    (keys, case_keys)
}

fn root_letter_options(c: char) -> Vec<char> {
    match c {
        'أ' | 'إ' | 'آ' | 'ء' => vec!['ء'],
        'ا' | 'ٱ' => vec!['ء', 'و', 'ي'],
        'ؤ' => vec!['ء', 'و'],
        'ئ' => vec!['ء', 'ي'],
        'ى' => vec!['ي', 'و'],
        other => {
            let folded = fold_arabic_char(other);
            if matches!(folded, '\u{0628}'..='\u{063A}' | '\u{0641}'..='\u{064A}')
                && folded != 'ة'
                && folded != 'ى'
            {
                vec![folded]
            } else {
                Vec::new()
            }
        }
    }
}

/// Expands 3-4 typed Arabic letters into all matching known Quran roots in canonical
/// spaced form (`"ر ح م"`), matching `utils/search/quranText.ts` `rootCandidates`.
pub fn root_candidates<F>(letters: &str, is_known_root: F) -> Vec<String>
where
    F: Fn(&str) -> bool,
{
    let chars: Vec<char> = raw_letters(letters).chars().collect();
    if !(3..=4).contains(&chars.len()) {
        return Vec::new();
    }
    let mut combos: Vec<Vec<char>> = vec![Vec::new()];
    for c in chars {
        let options = root_letter_options(c);
        if options.is_empty() {
            return Vec::new();
        }
        let mut next = Vec::with_capacity(combos.len() * options.len());
        for prefix in &combos {
            for &opt in &options {
                let mut row = prefix.clone();
                row.push(opt);
                next.push(row);
            }
        }
        combos = next;
    }

    let mut out = Vec::new();
    for combo in combos {
        let spaced: String = combo
            .iter()
            .enumerate()
            .fold(String::new(), |mut acc, (idx, &ch)| {
                if idx > 0 {
                    acc.push(' ');
                }
                acc.push(ch);
                acc
            });
        let mapped = match spaced.as_str() {
            "ط م ء ن" => "ط م ن".to_owned(),
            "ش م ء ز" => "ش م ز".to_owned(),
            _ => spaced,
        };
        if !out.contains(&mapped) && is_known_root(&mapped) {
            out.push(mapped);
        }
    }
    out
}

/// Formats an explicit root search query (`rootQuery('ر ح م') -> "root:ر ح م"`).
pub fn root_query_string(root: &str, keyword: Option<&str>) -> String {
    let kw = keyword.unwrap_or("root");
    format!("{kw}:{root}")
}

/// Parses a Quran text/root search query using `is_known_root` to disambiguate 3-4 spaced
/// Arabic letters (`utils/search/quranText.ts` `parseQuranQuery`).
pub fn parse_quran_query_with<F>(query: &str, is_known_root: F) -> ParsedQuranQuery
where
    F: Fn(&str) -> bool,
{
    let drawn_opening = starts_with_drawn_opening(query);
    let text = preprocess_input(query);

    if let Some(after_prefix) = strip_root_prefix(&text) {
        if text.chars().any(|c| c.is_ascii_digit()) {
            return ParsedQuranQuery::None;
        }
        let letters = raw_letters(after_prefix);
        if letters.is_empty() {
            return ParsedQuranQuery::None;
        }
        return ParsedQuranQuery::Root {
            letters,
            explicit: true,
        };
    }

    let ayahs = split_pasted_ayahs(&text);
    if ayahs
        .iter()
        .any(|seg| seg.chars().any(|c| c.is_ascii_digit()))
    {
        return ParsedQuranQuery::None;
    }

    let mut words: Vec<String> = Vec::new();
    let mut starts: Vec<bool> = Vec::new();
    let mut ends: Vec<bool> = Vec::new();

    for (a_idx, ayah) in ayahs.iter().enumerate() {
        let before = words.len();
        let prepared = prepare_word(ayah);
        let mut cur = String::new();
        let mut seg_words = Vec::new();
        for c in prepared.chars() {
            if is_unicode_letter(c) || is_unicode_mark(c) {
                cur.push(c);
            } else if !cur.is_empty() {
                let w = std::mem::take(&mut cur);
                if w.chars().any(is_arabic_letter) {
                    seg_words.push(w);
                }
            }
        }
        if !cur.is_empty() && cur.chars().any(is_arabic_letter) {
            seg_words.push(cur);
        }
        for (k, w) in seg_words.into_iter().enumerate() {
            starts.push(k == 0 && !words.is_empty());
            ends.push(false);
            words.push(w);
        }
        if a_idx + 1 < ayahs.len()
            && words.len() > before
            && let Some(last_end) = ends.last_mut()
        {
            *last_end = true;
        }
    }

    if words.is_empty() {
        return ParsedQuranQuery::None;
    }

    join_proclitic_letters(&mut words, &mut starts, &mut ends);

    let is_opening_slice = |slice: &[String]| -> bool {
        if slice.iter().any(|w| w.chars().any(is_hamza_char)) {
            return false;
        }
        let joined: String = slice.iter().map(|w| raw_letters(w)).collect();
        let folded = fold_spelling(&joined);
        is_opening_str(&folded)
    };

    let two_openings = |slice: &[String]| -> Option<usize> {
        (1..slice.len()).find(|&k| is_opening_slice(&slice[..k]) && is_opening_slice(&slice[k..]))
    };

    let mut openings = 0usize;
    let spell_openings = |words: &mut Vec<String>,
                          starts: &mut Vec<bool>,
                          ends: &mut Vec<bool>,
                          count: usize,
                          split: Option<usize>|
     -> usize {
        if let Some(k) = split {
            let first = words[..k].concat();
            let second = words[k..count].concat();
            let s0 = starts[0];
            let sk = starts[k];
            let ek = ends[k - 1];
            let ec = ends[count - 1];
            words.splice(0..count, [first, second]);
            starts.splice(0..count, [s0, sk]);
            ends.splice(0..count, [ek, ec]);
            2
        } else {
            let joined = words[..count].concat();
            let s0 = starts[0];
            let ec = ends[count - 1];
            words.splice(0..count, std::iter::once(joined));
            starts.splice(0..count, std::iter::once(s0));
            ends.splice(0..count, std::iter::once(ec));
            1
        }
    };

    if words.len() <= 5 && words.iter().all(|w| raw_letters(w).chars().count() == 1) {
        let letters: String = words.iter().map(|w| raw_letters(w)).collect();
        if is_opening_slice(&words) {
            let count = words.len();
            openings = spell_openings(&mut words, &mut starts, &mut ends, count, None);
        } else if (3..=4).contains(&words.len())
            && !root_candidates(&letters, &is_known_root).is_empty()
        {
            return ParsedQuranQuery::Root {
                letters,
                explicit: false,
            };
        } else if let Some(k) = two_openings(&words) {
            let count = words.len();
            openings = spell_openings(&mut words, &mut starts, &mut ends, count, Some(k));
        } else {
            let joined = words.concat();
            let s0 = starts[0];
            let e_last = *ends.last().unwrap_or(&false);
            words = vec![joined];
            starts = vec![s0];
            ends = vec![e_last];
        }
    } else {
        let mut lead = 0usize;
        while lead < words.len() && raw_letters(&words[lead]).chars().count() == 1 {
            lead += 1;
        }
        if (1..=5).contains(&lead) {
            let leading = &words[..lead];
            if is_opening_slice(leading) {
                openings = spell_openings(&mut words, &mut starts, &mut ends, lead, None);
            } else if let Some(k) = two_openings(leading) {
                openings = spell_openings(&mut words, &mut starts, &mut ends, lead, Some(k));
            } else if drawn_opening {
                openings = 1;
            }
        } else if drawn_opening {
            openings = 1;
        }
    }

    let mut merged: Vec<(Vec<String>, bool, bool)> = Vec::new();
    let mut i = 0;
    while i < words.len() {
        if i + 1 < words.len() && joins_next_word(&words[i]) && !starts[i + 1] {
            merged.push((
                vec![words[i].clone(), words[i + 1].clone()],
                starts[i],
                ends[i + 1],
            ));
            i += 2;
        } else {
            merged.push((vec![words[i].clone()], starts[i], ends[i]));
            i += 1;
        }
    }

    let mut tokens = Vec::new();
    let mut token_words = Vec::new();
    let mut total_letters = 0usize;
    for (idx, (parts, ayah_start, ayah_end)) in merged.into_iter().enumerate() {
        if tokens.len() >= QURAN_QUERY_MAX_TOKENS {
            break;
        }
        let (keys, case_keys) = build_token_keys(&parts);
        let Some(primary) = keys.first() else {
            continue;
        };
        total_letters += primary.chars().count();
        if total_letters > QURAN_QUERY_MAX_LENGTH {
            break;
        }
        let combined = parts.concat();
        let needs_hamza = prepare_word(&combined).chars().any(is_hamza_char);
        tokens.push(QuranQueryToken {
            keys,
            case_keys,
            needs_hamza,
            opening: idx < openings,
            ayah_start: ayah_start && !tokens.is_empty(),
            ayah_end,
        });
        token_words.push(combined);
    }

    if tokens.is_empty() {
        return ParsedQuranQuery::None;
    }

    let root_letters = if tokens.len() == 1 {
        let single = raw_letters(&token_words[0]);
        let count = single.chars().count();
        if (3..=4).contains(&count) {
            Some(single)
        } else {
            None
        }
    } else {
        None
    };

    ParsedQuranQuery::Text {
        tokens,
        root_letters,
    }
}

/// Returns `true` when `query` parses to a Quran text or root query (`isQuranQuery`).
pub fn is_quran_query(query: &str) -> bool {
    !matches!(
        parse_quran_query_with(query, |_| false),
        ParsedQuranQuery::None
    )
}

/// Returns `true` when `query` may resolve as a root query (`mayBeRootQuery`).
pub fn may_be_root_query(query: &str) -> bool {
    matches!(
        parse_quran_query_with(query, |_| true),
        ParsedQuranQuery::Root { .. }
    )
}

/// Returns a keyboard-swapped Arabic Quran query when `catalog_hit_count == 0` and
/// `query` is not already a Quran query (`SearchView.tsx` `swappedQuranQuery`).
pub fn swapped_quran_query(query: &str, catalog_hit_count: usize) -> Option<String> {
    if catalog_hit_count > 0 || is_quran_query(query) {
        return None;
    }
    swap_keyboard_layout(query).filter(|swapped| is_quran_query(swapped))
}
