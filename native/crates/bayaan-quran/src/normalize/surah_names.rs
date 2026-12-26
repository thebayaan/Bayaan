//! Surah name and transliteration index.

use super::search::to_search_key;
use crate::catalog::SURAH_ENTRIES;
use std::collections::HashMap;
use std::sync::LazyLock;

const LATIN_ARTICLES: &[&str] = &[
    "al", "an", "ar", "as", "ash", "at", "ad", "adh", "az", "el", "ul",
];

/// Pre-indexed normalized lookup map from surah names and common transliteration
/// spellings to 1-based surah IDs (`1..=114`).
static SURAH_NAME_INDEX: LazyLock<HashMap<String, u16>> = LazyLock::new(build_surah_name_index);

fn insert_surah_alias(map: &mut HashMap<String, u16>, raw: &str, id: u16) {
    let key = to_search_key(raw);
    if !key.is_empty() {
        map.entry(key.clone()).or_insert(id);
        let compact = key.replace(' ', "");
        if !compact.is_empty() {
            map.entry(compact).or_insert(id);
        }
    }
}

/// Returns `key` without its leading romanized article ("al baqarah" -> "baqarah").
fn without_latin_article(key: &str) -> Option<&str> {
    let (first, rest) = key.split_once(' ')?;
    (LATIN_ARTICLES.contains(&first) && !rest.is_empty()).then_some(rest)
}

/// Indexes `raw` both as written and without its leading Latin article or Arabic `ال`.
fn insert_surah_name(map: &mut HashMap<String, u16>, raw: &str, id: u16) {
    insert_surah_alias(map, raw, id);
    let key = to_search_key(raw);
    if let Some(rest) = without_latin_article(&key) {
        insert_surah_alias(map, rest, id);
    }
    if let Some(rest) = key.strip_prefix("ال")
        && rest.chars().count() >= 2
    {
        insert_surah_alias(map, rest, id);
    }
}

fn build_surah_name_index() -> HashMap<String, u16> {
    let mut map = HashMap::with_capacity(640);

    for entry in &SURAH_ENTRIES {
        insert_surah_name(&mut map, entry.name, entry.id);
        insert_surah_name(&mut map, entry.name_arabic, entry.id);
    }

    // High-frequency everyday transliteration & multilingual spelling variants.
    const EXTRA_ALIASES: &[(&str, u16)] = &[
        ("fatiha", 1),
        ("al fatiha", 1),
        ("baqara", 2),
        ("al baqara", 2),
        ("bakara", 2),
        ("imran", 3),
        ("al imran", 3),
        ("aal imran", 3),
        ("nisa", 4),
        ("nisaa", 4),
        ("maida", 5),
        ("maidah", 5),
        ("anam", 6),
        ("araf", 7),
        ("anfal", 8),
        ("tawba", 9),
        ("tauba", 9),
        ("taubah", 9),
        ("baraah", 9),
        ("براءه", 9),
        ("rad", 13),
        ("isra", 17),
        ("bani israil", 17),
        ("kahf", 18),
        ("kehf", 18),
        ("meryem", 19),
        ("taha", 20),
        ("ta ha", 20),
        ("anbiya", 21),
        ("muminun", 23),
        ("noor", 24),
        ("shuara", 26),
        ("ankabut", 29),
        ("room", 30),
        ("lokman", 31),
        ("sajda", 32),
        ("yasin", 36),
        ("yaseen", 36),
        ("ya seen", 36),
        ("ياسين", 36),
        ("mumin", 40),
        ("shura", 42),
        ("jathiya", 45),
        ("waqia", 56),
        ("waqiah", 56),
        ("hadeed", 57),
        ("mujadala", 58),
        ("mujadilah", 58),
        ("mumtahina", 60),
        ("saff", 61),
        ("juma", 62),
        ("jumua", 62),
        ("haqqa", 69),
        ("qiyama", 75),
        ("dahr", 76),
        ("nabaa", 78),
        ("naziat", 79),
        ("ghashiya", 88),
        ("duha", 93),
        ("sharh", 94),
        ("inshirah", 94),
        ("alam nashrah", 94),
        ("teen", 95),
        ("bayyina", 98),
        ("zalzala", 99),
        ("qaria", 101),
        ("kauthar", 108),
        ("kafiroon", 109),
        ("lahab", 111),
        ("ikhlaas", 112),
        ("ihlas", 112),
        ("felak", 113),
        ("naas", 114),
        // Alternate names (`data/searchAliases.ts` `SURAH_ALIASES`).
        ("Al-Hamd", 1),
        ("Umm al-Kitab", 1),
        ("The Opening", 1),
        ("الحمد", 1),
        ("أم الكتاب", 1),
        ("بني إسرائيل", 17),
        ("Al-Ambiya", 21),
        ("المؤمن", 40),
        ("Ha-Mim Sajdah", 41),
        ("حم السجدة", 41),
        ("Al-Jasiya", 45),
        ("Al-Qital", 47),
        ("القتال", 47),
        ("Az-Zariyat", 51),
        ("Al-Waqiya", 56),
        ("Tabarak", 67),
        ("تبارك", 67),
        ("Al-Mudassir", 74),
        ("Al-Muddassir", 74),
        ("الدهر", 76),
        ("Amma", 78),
        ("عم", 78),
        ("Ad-Dhuha", 93),
        ("Az-Zuha", 93),
        ("الانشراح", 94),
        ("Iqra", 96),
        ("اقرأ", 96),
        ("At-Takasur", 102),
        ("Al-Kausar", 108),
        ("Al-Kawsar", 108),
        ("Tabbat", 111),
        ("اللهب", 111),
        ("تبت", 111),
        ("At-Tawhid", 112),
        ("التوحيد", 112),
    ];

    for &(alias, id) in EXTRA_ALIASES {
        insert_surah_name(&mut map, alias, id);
    }

    map
}

/// Resolves a surah name or transliteration (Arabic or Latin) to its 1-based ID (`1..=114`).
pub fn resolve_surah_by_name(name: &str) -> Option<u16> {
    let key = to_search_key(name);
    if key.is_empty() {
        return None;
    }
    // The typed article may be spelled differently from the catalogue's
    // ("al rahman" for "Ar-Rahman"), so it is dropped when the full name misses.
    lookup_surah_key(&key)
        .or_else(|| lookup_surah_key(without_latin_article(&key)?))
        .or_else(|| {
            // Joined to the name: "alwaqia", "adduha".
            LATIN_ARTICLES
                .iter()
                .filter_map(|article| key.strip_prefix(article))
                .find_map(lookup_surah_key)
        })
}

fn lookup_surah_key(key: &str) -> Option<u16> {
    SURAH_NAME_INDEX
        .get(key)
        .or_else(|| SURAH_NAME_INDEX.get(&key.replace(' ', "")))
        .copied()
}
