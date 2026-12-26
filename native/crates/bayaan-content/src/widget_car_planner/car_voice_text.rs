//! Voice search text handling: vocabulary and aliases, normalization, phonetic
//! matching and scoring.

use super::*;

// ── CarPlay Siri & Android Auto Voice Search (1:1 port of CarVoiceSearch.swift & CarSearch.kt) ──

const VOICE_RECITER_SEPARATORS: [&str; 5] =
    [" recited by ", " read by ", " by ", " with ", " from "];

const VOICE_HONORIFICS: [&str; 10] = [
    "sheikh", "shaykh", "shaikh", "imam", "qari", "al", "el", "ash", "as", "ad",
];

const VOICE_SURAH_PREFIXES: [&str; 10] = [
    "surah ",
    "surat ",
    "suratul ",
    "sura ",
    "soorah ",
    "the ",
    "سورة ",
    "سوره ",
    "سورۃ ",
    "سورہ ",
];

const VOICE_LATIN_ARTICLES: [&str; 10] =
    ["adh", "ash", "al", "an", "ar", "as", "at", "ad", "az", "ul"];

/// Canonical voice-search aliases for built-in Library lists (`CarVoiceSearch.swift` & `CarSearch.kt`).
pub fn car_voice_list_aliases() -> BTreeMap<String, Vec<String>> {
    let mut map = BTreeMap::new();
    map.insert(
        "loved".to_owned(),
        vec![
            "liked".to_owned(),
            "likes".to_owned(),
            "favorites".to_owned(),
            "favourites".to_owned(),
            "lovedsurahs".to_owned(),
            "lovedones".to_owned(),
            "hearts".to_owned(),
        ],
    );
    map.insert(
        "downloads".to_owned(),
        vec![
            "downloaded".to_owned(),
            "offline".to_owned(),
            "downloadedsurahs".to_owned(),
        ],
    );
    map.insert(
        "uploads".to_owned(),
        vec![
            "recitations".to_owned(),
            "recordings".to_owned(),
            "uploaded".to_owned(),
        ],
    );
    map
}

pub(super) fn build_car_voice_search_metadata(
    reciters: &[CarReciter],
    lists: &BTreeMap<String, CarList>,
    surah_count: u16,
) -> CarVoiceSearchMetadata {
    let mut seen_reciters = HashSet::new();
    let mut reciter_vocabulary = Vec::new();
    for r in reciters.iter().filter(|r| r.is_favorite) {
        if seen_reciters.insert(r.name.clone()) {
            reciter_vocabulary.push(r.name.clone());
        }
    }
    for r in reciters.iter().take(100) {
        if seen_reciters.insert(r.name.clone()) {
            reciter_vocabulary.push(r.name.clone());
        }
    }
    let mut seen_playlists = HashSet::new();
    let mut playlist_vocabulary = Vec::new();
    for list in lists.values() {
        if seen_playlists.insert(list.title.clone()) {
            playlist_vocabulary.push(list.title.clone());
        }
    }

    CarVoiceSearchMetadata {
        reciter_vocabulary,
        playlist_vocabulary,
        library_surah_count: surah_count,
        list_aliases: car_voice_list_aliases(),
        reciter_separators: VOICE_RECITER_SEPARATORS
            .iter()
            .map(|s| (*s).to_owned())
            .collect(),
        honorifics: VOICE_HONORIFICS.iter().map(|s| (*s).to_owned()).collect(),
    }
}

/// Kind of matched voice-search target.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum CarVoiceMatchKind {
    Item,
    Playlist,
}

/// One voice-search match playable identically by SiriKit and Android Auto.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarVoiceMatch {
    pub request: CarPlayRequest,
    pub identifier: String,
    pub title: String,
    pub artist: Option<String>,
    pub artwork: CarArtwork,
    pub kind: CarVoiceMatchKind,
    pub score: u32,
}

/// A number the assistant wrote in Arabic-Indic or Persian digits, as the surah ids have it.
fn fold_digit(c: char) -> char {
    match c {
        '\u{0660}'..='\u{0669}' => char::from(b'0' + (c as u32 - 0x0660) as u8),
        '\u{06F0}'..='\u{06F9}' => char::from(b'0' + (c as u32 - 0x06F0) as u8),
        other => other,
    }
}

fn fold_voice_text(text: &str) -> String {
    text.nfd()
        .filter(|c| !is_combining_mark(*c))
        .map(fold_digit)
        .collect::<String>()
        .to_lowercase()
        .trim()
        .to_owned()
}

fn is_combining_mark(c: char) -> bool {
    let cp = u32::from(c);
    // Combining Diacritical Marks + Arabic Harakat / Tashkeel / Quranic annotation marks.
    (0x0300..=0x036F).contains(&cp)
        || (0x064B..=0x065F).contains(&cp)
        || cp == 0x0670
        || (0x06D6..=0x06ED).contains(&cp)
}

/// Folds diacritics & case, drops leading `"surah "`/`"the "` and Arabic articles, and keeps
/// alphanumerics only: `"Surat Al-Kahf"` -> `"kahf"`.
pub fn car_voice_normalize(text: &str) -> String {
    let mut s = fold_voice_text(text);
    for prefix in &VOICE_SURAH_PREFIXES {
        if let Some(rest) = s.strip_prefix(prefix) {
            s = rest.to_owned();
            break;
        }
    }
    for art in &VOICE_LATIN_ARTICLES {
        if let Some(rest) = s.strip_prefix(art)
            && rest
                .chars()
                .next()
                .is_some_and(|c| c.is_whitespace() || matches!(c, '-' | '\'' | '\u{2019}'))
        {
            s = rest
                .trim_start_matches(|c: char| {
                    c.is_whitespace() || matches!(c, '-' | '\'' | '\u{2019}')
                })
                .to_owned();
            break;
        }
    }
    if let Some(rest) = s.strip_prefix("ال") {
        s = rest.to_owned();
    }
    s.chars().filter(|c| c.is_alphanumeric()).collect()
}

/// Splits a reciter/query name into non-honorific tokens (`"Sheikh Mishary Al-Afasy"` -> `["mishary", "afasy"]`).
pub fn car_voice_tokens(text: &str) -> Vec<String> {
    fold_voice_text(text)
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .map(|w| {
            if w.chars().count() > 4
                && let Some(rest) = w.strip_prefix("al")
            {
                rest.to_owned()
            } else {
                w.to_owned()
            }
        })
        .filter(|w| !w.is_empty() && !VOICE_HONORIFICS.contains(&w.as_str()))
        .collect()
}

/// Phonetic transliteration fold: `"Yaseen"` and `"Ya-Sin"` -> `"yasin"`, `"Baqarah"` -> `"baqara"`.
pub fn car_voice_phonetic(normalized: &str) -> String {
    let mut s = normalized.to_owned();
    for (from, to) in [
        ("ee", "i"),
        ("ii", "i"),
        ("oo", "u"),
        ("ou", "u"),
        ("uu", "u"),
        ("aa", "a"),
        ("'", ""),
    ] {
        s = s.replace(from, to);
    }
    let mut collapsed = String::with_capacity(s.len());
    let mut prev: Option<char> = None;
    for ch in s.chars() {
        if prev != Some(ch) {
            collapsed.push(ch);
            prev = Some(ch);
        }
    }
    if collapsed.chars().count() > 3 && collapsed.ends_with('h') {
        let _ = collapsed.pop();
    }
    collapsed
}

/// Levenshtein edit distance on Unicode scalar values.
pub fn car_voice_distance(a: &str, b: &str) -> usize {
    let a_chars: Vec<char> = a.chars().collect();
    let b_chars: Vec<char> = b.chars().collect();
    if a_chars.is_empty() {
        return b_chars.len();
    }
    if b_chars.is_empty() {
        return a_chars.len();
    }
    let mut prev: Vec<usize> = (0..=b_chars.len()).collect();
    for (i, &ac) in a_chars.iter().enumerate() {
        let mut curr = vec![0usize; b_chars.len() + 1];
        curr[0] = i + 1;
        for (j, &bc) in b_chars.iter().enumerate() {
            let cost = usize::from(ac != bc);
            curr[j + 1] = (prev[j + 1] + 1).min(curr[j] + 1).min(prev[j] + cost);
        }
        prev = curr;
    }
    prev[b_chars.len()]
}

/// Fuzzy speech tolerance: 1 edit for names of length 4..=7, 2 edits for length >= 8.
pub fn car_voice_is_near(a: &str, b: &str) -> bool {
    let la = a.chars().count();
    let lb = b.chars().count();
    if la.min(lb) < 4 {
        return false;
    }
    let limit = if la.max(lb) >= 8 { 2 } else { 1 };
    car_voice_distance(a, b) <= limit
}

/// Splits `"Al-Kahf by Mishary"` into `("Al-Kahf", Some("Mishary"))`.
pub fn car_voice_split_reciter(text: &str) -> (String, Option<String>) {
    let lower = text.to_lowercase();
    for sep in &VOICE_RECITER_SEPARATORS {
        if let Some(pos) = lower.find(sep)
            && pos > 0
            && text.is_char_boundary(pos)
            && text.is_char_boundary(pos + sep.len())
        {
            let head = &text[..pos];
            let tail = &text[pos + sep.len()..];
            if !head.trim().is_empty() {
                return (head.to_owned(), Some(tail.to_owned()));
            }
        }
    }
    (text.to_owned(), None)
}

/// Scores a voice query against a [`CarSurah`] (`0..=100`).
pub fn car_voice_surah_score(query: &str, surah: &CarSurah) -> u32 {
    let q = car_voice_normalize(query);
    if q.is_empty() {
        return 0;
    }
    if q == surah.id.to_string() {
        return 100;
    }
    let names = [
        car_voice_normalize(&surah.name),
        car_voice_normalize(&surah.name_arabic),
    ];
    if names.iter().any(|n| n == &q) {
        return 100;
    }
    let translation = car_voice_normalize(&surah.translation);
    if q == translation {
        return 95;
    }
    let pq = car_voice_phonetic(&q);
    if names.iter().any(|n| car_voice_phonetic(n) == pq) {
        return 90;
    }
    if names.iter().any(|n| car_voice_is_near(n, &q)) {
        return 85;
    }
    if q.chars().count() >= 4 && names.iter().any(|n| n.starts_with(&q) || n.contains(&q)) {
        return 75;
    }
    if car_voice_is_near(&translation, &q) {
        return 70;
    }
    0
}

/// Scores a voice query against a [`CarReciter`] (`0..=100`).
pub fn car_voice_reciter_score(query: &str, reciter: &CarReciter) -> u32 {
    let q = car_voice_normalize(query);
    let name = car_voice_normalize(&reciter.name);
    if q.is_empty() {
        return 0;
    }
    if q == name {
        return 100;
    }
    let q_tokens = car_voice_tokens(query);
    let n_tokens = car_voice_tokens(&reciter.name);
    if q_tokens.is_empty() {
        return 0;
    }
    let all_found = q_tokens.iter().all(|qt| {
        n_tokens
            .iter()
            .any(|nt| nt == qt || car_voice_is_near(nt, qt))
    });
    if all_found {
        return if q_tokens.len() > 1 { 90 } else { 80 };
    }
    if q.chars().count() >= 4 && name.contains(&q) {
        return 75;
    }
    let some_found = q_tokens.iter().any(|qt| {
        qt.chars().count() >= 4
            && n_tokens
                .iter()
                .any(|nt| nt == qt || car_voice_is_near(nt, qt))
    });
    if some_found { 60 } else { 0 }
}

/// Scores a voice query against a [`CarList`] including canonical aliases (`0..=100`).
pub fn car_voice_list_score(
    query: &str,
    list: &CarList,
    aliases: &BTreeMap<String, Vec<String>>,
) -> u32 {
    let mut q = car_voice_normalize(query);
    if q.chars().count() > 4
        && let Some(rest) = q.strip_prefix("my")
    {
        q = rest.to_owned();
    }
    let title = car_voice_normalize(&list.title);
    if q.is_empty() {
        return 0;
    }
    if q == title {
        return 100;
    }
    if aliases
        .get(&list.id)
        .is_some_and(|list_aliases| list_aliases.iter().any(|a| a == &q))
    {
        return 95;
    }
    if car_voice_is_near(&title, &q) {
        return 85;
    }
    if q.chars().count() >= 5 && title.starts_with(&q) {
        return 70;
    }
    0
}
