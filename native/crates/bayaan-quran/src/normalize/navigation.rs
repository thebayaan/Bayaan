//! Multi-language Mushaf navigation command parser.

use super::search::{normalize_search_text, to_search_key};
use super::surah_names::resolve_surah_by_name;
use crate::rewayah::{INDOPAK_TOTAL_PAGES, TOTAL_HIZB, TOTAL_JUZ};
use bayaan_models::{MushafScript, TOTAL_SURAHS, VerseKey};
use serde::{Deserialize, Serialize};

/// Maximum ayah count of any surah (Al-Baqarah has 286 verses).
const MAX_AYAH_IN_ANY_SURAH: u16 = 286;

/// Structured Mushaf navigation intent parsed from free-form multi-language input.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum NavigationCommand {
    /// Navigate directly to a validated verse coordinate (e.g. `"2:255"`, `"سورة البقرة 255"`).
    Verse(VerseKey),
    /// Navigate to a 1-based Mushaf page (`1..=604`, bounded by script via
    /// [`parse_navigation_command_for_script`]).
    Page(u16),
    /// Navigate to a 1-based surah (`1..=114`).
    Surah(u16),
    /// Navigate to a 1-based Juz (`1..=30`).
    Juz(u8),
    /// Navigate to a 1-based Hizb (`1..=60`).
    Hizb(u8),
    /// Navigate to a 1-based ayah within the reader's currently active surah
    /// (e.g. `"ayah 255"`, `"آية ٢٥٥"`, `"verset 18"`).
    AyahInCurrentSurah(u16),
}

// ── Multi-language Mushaf Navigation Command Parser ──────────────────────────

const PAGE_KEYWORDS: &[&str] = &[
    "page",
    "pg",
    "p",
    "صفحه",
    "ص",
    "برك", // Persian برگ (گ -> ك)
    "halaman",
    "hal",
    "muka surat",
    "sayfa",
    "sf",
    "pagina",
    "seite",
    "bladzijde",
    "страница",
    "стр",
    "পৃষ্ঠা",
    "পাতা",
    "पृष्ठ",
    "पेज",
    "stranica",
    "str",
    "ukurasa",
    "shafi",
    "sahifa",
];

const JUZ_KEYWORDS: &[&str] = &[
    "juzuk",
    "juz",
    "juzu",
    "jz",
    "j",
    "dzuz",
    "para",
    "parah",
    "sipara",
    "باره",  // Urdu پارہ (پ -> ب, ہ -> ه)
    "سباره", // Urdu سپارہ
    "cuz",   // Turkish cüz -> cuz
    "পারা",
    "জুজ",
    "पारा",
    "जुज",
    "जु\u{091C}\u{093C}",
    "الجزء",
    "الجز",
    "جزء",
    "جز",
    "ج",
    "джуз",
];

const HIZB_KEYWORDS: &[&str] = &["hizb", "hizib", "حزب", "الحزب", "হিযব", "хизб", "हिज्ब"];

const SURAH_KEYWORDS: &[&str] = &[
    "surah",
    "surat",
    "sura",
    "soorah",
    "chapter",
    "sourate",
    "sure",
    "suresi",
    "সূরা",
    "সুরা",
    "সুরাহ",
    "سوره",
    "سورت",
    "сура",
    "суры",
    "सूरह",
    "सूरा",
    "सूरत",
];

const AYAH_KEYWORDS: &[&str] = &[
    "ayah",
    "ayat",
    "ayet",
    "verse",
    "verset",
    "vers",
    "verso",
    "ايه",
    "ايت",
    "آيه",
    "آيت",
    "আয়াত",
    "আয়াত",
    "аят",
    "आयत",
];

const SURAH_LINK_WORDS: &[&str] = &["e", "no", "number", "رقم", "نمبر"];

/// Parses a multi-language Mushaf navigation command (e.g. `"2:255"`, `"juz 30"`,
/// `"para 30"`, `"cüz 30"`, `"صفحة 50"`, `"سورة البقرة"`, `"sourate 18"`,
/// `"পারা ৩০"`, `"halaman 10"`).
///
/// Accepts page numbers `1..=604` across all Mushaf layouts.
/// Use [`parse_navigation_command_for_script`] to enforce a specific [`MushafScript`]'s page limit.
pub fn parse_navigation_command(input: &str) -> Option<NavigationCommand> {
    parse_navigation_command_with_max_page(input, INDOPAK_TOTAL_PAGES, &hafs_verse)
}

/// Parses a multi-language Mushaf navigation command enforcing `script`'s
/// exact maximum page number (`604`).
pub fn parse_navigation_command_for_script(
    input: &str,
    script: MushafScript,
) -> Option<NavigationCommand> {
    parse_navigation_command_with_max_page(input, script.total_pages(), &hafs_verse)
}

/// Reads a typed surah and ayah, returning the Hafs key of the verse they name, or `None` when
/// there is no such verse.
pub type VerseResolver<'a> = dyn Fn(u16, u16) -> Option<VerseKey> + 'a;

/// [`parse_navigation_command`] with every typed verse number read by `verse_at`, for a reader
/// whose verses are not numbered as Hafs numbers them. A verse nickname stays its Hafs verse.
pub fn parse_navigation_command_with(
    input: &str,
    script: Option<MushafScript>,
    verse_at: &VerseResolver<'_>,
) -> Option<NavigationCommand> {
    let max_page = script.map_or(INDOPAK_TOTAL_PAGES, MushafScript::total_pages);
    parse_navigation_command_with_max_page(input, max_page, verse_at)
}

fn hafs_verse(surah: u16, ayah: u16) -> Option<VerseKey> {
    VerseKey::new(surah, ayah).ok()
}

fn parse_navigation_command_with_max_page(
    input: &str,
    max_page: u16,
    verse_at: &VerseResolver<'_>,
) -> Option<NavigationCommand> {
    let norm = normalize_search_text(input);
    if norm.is_empty() {
        return None;
    }

    // 1. Direct verse coordinate: "2:255", "2 : 255", "2/255".
    if let Some(verse) = parse_verse_coordinate(&norm, verse_at) {
        return Some(NavigationCommand::Verse(verse));
    }

    // 2. Well-known verse nicknames (Ayat al-Kursi).
    let key = to_search_key(&norm);
    if matches!(
        key.as_str(),
        "ayatul kursi" | "ayat al kursi" | "ayat kursi" | "ايه الكرسي" | "ايت الكرسي"
    ) {
        return Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255,
        }));
    }

    // 3. Explicit page command across languages ("page 50", "صفحة 50", "halaman 10", "পৃষ্ঠা ৫০").
    if let Some(num) = match_prefixed_number(&norm, PAGE_KEYWORDS) {
        return if (1..=max_page).contains(&num) {
            Some(NavigationCommand::Page(num))
        } else {
            None
        };
    }

    // 4. Named Juz shortcuts ("juz amma", "cüz amme", "جزء عم", "পারা আম্মা", "juz tabarak").
    if let Some(juz) = match_named_juz(&key) {
        return Some(NavigationCommand::Juz(juz));
    }

    // 5. Explicit Juz command ("juz 30", "para 30", "cüz 30", "পারা ৩০", "جزء ٣٠").
    if let Some(num) = match_prefixed_number(&norm, JUZ_KEYWORDS) {
        return if num >= 1 && num <= u16::from(TOTAL_JUZ) {
            Some(NavigationCommand::Juz(num as u8))
        } else {
            None
        };
    }

    // 6. Explicit Hizb command ("hizb 60", "حزب ٦٠").
    if let Some(num) = match_prefixed_number(&norm, HIZB_KEYWORDS) {
        return if num >= 1 && num <= u16::from(TOTAL_HIZB) {
            Some(NavigationCommand::Hizb(num as u8))
        } else {
            None
        };
    }

    // 7. Explicit Ayah command ("ayah 2:255", "ayah 255", "آية ٢٥٥", "verset 18").
    if let Some(rest) = strip_keyword_prefix(&norm, AYAH_KEYWORDS) {
        if let Some(verse) = parse_verse_coordinate(rest, verse_at) {
            return Some(NavigationCommand::Verse(verse));
        }
        if let Ok(ayah) = rest.parse::<u16>() {
            return if (1..=MAX_AYAH_IN_ANY_SURAH).contains(&ayah) {
                Some(NavigationCommand::AyahInCurrentSurah(ayah))
            } else {
                None
            };
        }
    }

    // 8. Explicit Surah command ("sourate 18", "سورة البقرة", "surah 2 ayah 255", "سورة البقرة 255").
    if let Some(rest) = strip_keyword_prefix(&norm, SURAH_KEYWORDS) {
        return parse_surah_target(rest, verse_at);
    }

    // 8b. Suffixed Surah command ("yasin surah", "bakara suresi", "fatiha suresi").
    if let Some(prefix) = strip_keyword_suffix(&norm, SURAH_KEYWORDS) {
        return parse_surah_target(prefix, verse_at);
    }

    // 9. Bare "<surah-name> <ayah>" or "<surah-name> ayah <ayah>" (e.g. "al-baqarah 255", "البقرة ٢٥٥").
    if let Some(cmd) = parse_surah_and_optional_ayah(&norm, verse_at) {
        return Some(cmd);
    }

    None
}

fn parse_verse_coordinate(text: &str, verse_at: &VerseResolver<'_>) -> Option<VerseKey> {
    let (left, right) = text.split_once(':').or_else(|| text.split_once('/'))?;
    let s_str = left.trim();
    let a_str = right.trim();
    if s_str.is_empty()
        || a_str.is_empty()
        || !s_str.bytes().all(|b| b.is_ascii_digit())
        || !a_str.bytes().all(|b| b.is_ascii_digit())
    {
        return None;
    }
    let surah = s_str.parse::<u16>().ok()?;
    let ayah = a_str.parse::<u16>().ok()?;
    verse_at(surah, ayah)
}

/// Strips a leading keyword from `keywords` when followed by whitespace, digits,
/// or a punctuation separator (e.g. `"page 50"`, `"page50"`, `"muka surat 10"`).
fn strip_keyword_prefix<'a>(text: &'a str, keywords: &[&str]) -> Option<&'a str> {
    for &kw in keywords {
        if let Some(rest) = text.strip_prefix(kw) {
            let trimmed = rest.trim_start();
            if trimmed.is_empty() {
                continue;
            }
            // Require a boundary: either whitespace existed after keyword or the
            // next character is a digit (supporting compact `"p50"`, `"j30"`, `"ص50"`).
            let had_separator = rest.len() != trimmed.len();
            let starts_with_digit = trimmed.bytes().next().is_some_and(|b| b.is_ascii_digit());
            if had_separator || starts_with_digit {
                return Some(trimmed);
            }
        }
    }
    None
}

fn strip_keyword_suffix<'a>(text: &'a str, keywords: &[&str]) -> Option<&'a str> {
    for &kw in keywords {
        if let Some(prefix) = text.strip_suffix(kw) {
            let trimmed = prefix.trim_end();
            if !trimmed.is_empty() && prefix.len() != trimmed.len() {
                return Some(trimmed);
            }
        }
    }
    None
}

fn match_prefixed_number(text: &str, keywords: &[&str]) -> Option<u16> {
    let rest = strip_keyword_prefix(text, keywords)?;
    let rest = strip_optional_link_word(rest);
    if !rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit()) {
        rest.parse::<u16>().ok()
    } else {
        None
    }
}

fn strip_optional_link_word(text: &str) -> &str {
    let trimmed = text.trim_start_matches([':', '#', '-', '.']).trim_start();
    for &link in SURAH_LINK_WORDS {
        if let Some(after) = trimmed.strip_prefix(link) {
            let next = after.trim_start();
            if after.len() != next.len() && !next.is_empty() {
                return next;
            }
        }
    }
    trimmed
}

fn match_named_juz(key: &str) -> Option<u8> {
    match key {
        "amma"
        | "amme"
        | "juz amma"
        | "para amma"
        | "cuz amme"
        | "عم"
        | "جز عم"
        | "باره عم"
        | "পারা আম্মা" => Some(30),
        "tabarak" | "juz tabarak" | "para tabarak" | "تبارك" | "جز تبارك" | "باره تبارك" => {
            Some(29)
        }
        _ => None,
    }
}

fn parse_surah_target(raw_rest: &str, verse_at: &VerseResolver<'_>) -> Option<NavigationCommand> {
    let rest = strip_optional_link_word(raw_rest);
    if rest.is_empty() {
        return None;
    }

    // "surah 2:255"
    if let Some(verse) = parse_verse_coordinate(rest, verse_at) {
        return Some(NavigationCommand::Verse(verse));
    }

    // "surah 18" / "sourate 18"
    if rest.bytes().all(|b| b.is_ascii_digit()) {
        let num = rest.parse::<u16>().ok()?;
        return if (1..=TOTAL_SURAHS).contains(&num) {
            Some(NavigationCommand::Surah(num))
        } else {
            None
        };
    }

    // "surah 2 ayah 255" / "surah 2 255"
    let tokens: Vec<&str> = rest.split_whitespace().collect();
    if let Some(&first) = tokens.first()
        && first.bytes().all(|b| b.is_ascii_digit())
    {
        let surah_num = first.parse::<u16>().ok()?;
        if let Some(ayah_num) = parse_trailing_ayah(&tokens[1..]) {
            return verse_at(surah_num, ayah_num).map(NavigationCommand::Verse);
        }
    }

    parse_surah_and_optional_ayah(rest, verse_at)
}

fn parse_surah_and_optional_ayah(
    text: &str,
    verse_at: &VerseResolver<'_>,
) -> Option<NavigationCommand> {
    // First try full text as a surah name ("سورة البقرة" -> rest "البقره", or bare "Al-Baqarah").
    if let Some(surah_id) = resolve_surah_by_name(text) {
        return Some(NavigationCommand::Surah(surah_id));
    }

    if let Some(verse) = parse_named_verse_coordinate(text, verse_at) {
        return Some(NavigationCommand::Verse(verse));
    }

    // Next try `<surah-name> [ayah-keyword] <ayah-number>` (e.g. "البقرة 255", "al-baqarah ayah 255").
    let tokens: Vec<&str> = text.split_whitespace().collect();
    if tokens.len() >= 2 {
        // Case A: `<surah-name> <ayah>`
        if let Some(&last) = tokens.last()
            && last.bytes().all(|b| b.is_ascii_digit())
            && let Ok(ayah_num) = last.parse::<u16>()
        {
            // Check if penultimate token is an ayah keyword ("البقرة آية 255").
            let name_end = if tokens.len() >= 3
                && tokens
                    .get(tokens.len() - 2)
                    .is_some_and(|&kw| AYAH_KEYWORDS.contains(&kw))
            {
                tokens.len() - 2
            } else {
                tokens.len() - 1
            };
            let name_part = tokens[..name_end].join(" ");
            if let Some(surah_id) = resolve_surah_by_name(&name_part) {
                return verse_at(surah_id, ayah_num).map(NavigationCommand::Verse);
            }
        }
    }

    None
}

/// Parses `"<surah-name>:<ayah>"` and `"<surah-name> <surah>:<ayah>"`, the latter
/// only when the name and the number are the same surah.
fn parse_named_verse_coordinate(text: &str, verse_at: &VerseResolver<'_>) -> Option<VerseKey> {
    let (left, ayah) = text.rsplit_once(':')?;
    let ayah = ayah.trim();
    if !ayah.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let ayah = ayah.parse::<u16>().ok()?;
    let left = left.trim_end();
    let surah = resolve_surah_by_name(left).or_else(|| {
        let (name, number) = left.rsplit_once(' ')?;
        let number = number.parse::<u16>().ok()?;
        resolve_surah_by_name(name).filter(|&id| id == number)
    })?;
    verse_at(surah, ayah)
}

fn parse_trailing_ayah(tail: &[&str]) -> Option<u16> {
    match tail {
        [num] if num.bytes().all(|b| b.is_ascii_digit()) => num.parse::<u16>().ok(),
        [kw, num] if AYAH_KEYWORDS.contains(kw) && num.bytes().all(|b| b.is_ascii_digit()) => {
            num.parse::<u16>().ok()
        }
        _ => None,
    }
}
