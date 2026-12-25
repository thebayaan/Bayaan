// @ai-generated
//! Every word of the Quran in all eight rewayat, as the reader gets it, against the bundled word files
//! read here on their own: letters, verse numbers and the Hafs verses behind them.

mod common;

use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;
use std::thread;

use bayaan_models::{MushafRenderer, MushafScript, NumberingSystem, RewayahId};
use bayaan_mushaf::{MemoryTier, MushafEngine, ReadingEntry, TajweedConfig};
use common::assets_mushaf_dir;

const PAGES: std::ops::RangeInclusive<u16> = 1..=604;

fn word_file(rewayah: RewayahId) -> &'static str {
    match rewayah {
        RewayahId::Hafs => "digital-khatt-v2.db",
        RewayahId::Warsh => "dk_words_warsh.db",
        RewayahId::Qalun => "dk_words_qaloon.db",
        RewayahId::Shubah => "dk_words_shouba.db",
        RewayahId::Duri => "dk_words_doori.db",
        RewayahId::Susi => "dk_words_soosi.db",
        RewayahId::Bazzi => "dk_words_bazzi.db",
        RewayahId::Qunbul => "dk_words_qumbul.db",
    }
}

fn arabic_digit(c: char) -> Option<u16> {
    ('\u{0660}'..='\u{0669}')
        .contains(&c)
        .then(|| (u32::from(c) - 0x0660) as u16)
}

/// Letters and marks: no spaces, verse numbers, rub or sajdah signs.
fn letters(text: &str) -> String {
    text.chars()
        .filter(|&c| {
            ('\u{0600}'..='\u{08FF}').contains(&c)
                && arabic_digit(c).is_none()
                && !matches!(c, '\u{06DD}' | '\u{06DE}' | '\u{06E9}')
        })
        .collect()
}

fn without_spaces(text: &str) -> String {
    text.chars().filter(|c| !c.is_whitespace()).collect()
}

#[derive(Default)]
struct FileVerse {
    letters: String,
    hafs_ayahs: BTreeSet<u16>,
}

struct WordFile {
    /// Every word that is not empty, without spaces, in the order of the file.
    words: Vec<String>,
    /// The verses by surah and number, each ending at its printed number.
    verses: BTreeMap<(u16, u16), FileVerse>,
}

fn read_word_file(path: &Path) -> WordFile {
    let connection =
        rusqlite::Connection::open_with_flags(path, rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY)
            .expect("open the word file");
    let mut statement = connection
        .prepare("SELECT surah, ayah, text FROM words ORDER BY id")
        .expect("prepare");
    let rows = statement
        .query_map([], |row| {
            Ok((
                row.get::<_, u16>(0)?,
                row.get::<_, u16>(1)?,
                row.get::<_, String>(2)?,
            ))
        })
        .expect("query");

    let mut file = WordFile {
        words: Vec::new(),
        verses: BTreeMap::new(),
    };
    let mut open = FileVerse::default();
    for row in rows {
        let (surah, hafs_ayah, text) = row.expect("row");
        let word = without_spaces(&text);
        if !word.is_empty() {
            file.words.push(word);
        }
        let word_letters = letters(&text);
        if !word_letters.is_empty() {
            open.hafs_ayahs.insert(hafs_ayah);
            open.letters.push_str(&word_letters);
        }
        let number = text
            .chars()
            .filter_map(arabic_digit)
            .reduce(|number, digit| number * 10 + digit);
        if let Some(number) = number {
            file.verses
                .insert((surah, number), std::mem::take(&mut open));
        }
    }
    assert!(open.letters.is_empty(), "words after the last verse number");
    file
}

/// Runs `check` for each rewayah in a thread of its own, or says why it does not.
fn for_every_rewayah(check: fn(&MushafEngine, RewayahId, &WordFile)) {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        eprintln!(
            "SKIPPED: the Quran text is not checked, {} is missing (run scripts/sync-assets.sh)",
            dir.display()
        );
        return;
    }
    let engine =
        MushafEngine::open_assets_dir(&dir, MemoryTier::Standard4Gb).expect("open the engine");
    thread::scope(|scope| {
        for rewayah in RewayahId::ALL {
            let (engine, dir) = (&engine, &dir);
            scope.spawn(move || {
                let file = read_word_file(&dir.join("digitalkhatt").join(word_file(rewayah)));
                check(engine, rewayah, &file);
            });
        }
    });
}

#[test]
fn every_verse_of_the_list_has_the_words_and_number_of_the_file() {
    for_every_rewayah(|engine, rewayah, file| {
        let mut seen = BTreeSet::new();
        for page in PAGES {
            let projection = engine
                .project_page_verses(
                    MushafScript::Madani1421,
                    rewayah,
                    page,
                    &TajweedConfig::disabled(),
                    NumberingSystem::Arab,
                    &[],
                )
                .expect("project the page");
            let basmala = projection
                .verses()
                .find(|v| v.is_unnumbered_basmala)
                .map(|v| letters(&v.arabic_text));

            for verse in projection.verses().filter(|v| !v.is_unnumbered_basmala) {
                let label = verse.display_label.as_deref().expect("a verse number");
                let at = format!("{rewayah:?} {label} on page {page}");
                let (surah, number) = label.split_once(':').expect("surah and number");
                let key = (
                    surah.parse::<u16>().expect("surah"),
                    number.parse::<u16>().expect("number"),
                );
                let expected = file.verses.get(&key).expect(&at);
                seen.insert(key);

                let mut words = expected.letters.as_str();
                let mut hafs_ayahs = expected.hafs_ayahs.clone();
                if let (Some(basmala), (1, 1)) = (&basmala, key) {
                    // Not counted as a verse there: a row of its own before the first one.
                    words = words.strip_prefix(basmala.as_str()).expect(&at);
                    hafs_ayahs.remove(&1);
                }
                assert_eq!(letters(&verse.arabic_text), words, "{at}");
                let from_words: String = verse
                    .words
                    .iter()
                    .filter(|w| !w.is_ayah_end)
                    .map(|w| letters(&w.text))
                    .collect();
                assert_eq!(from_words, words, "the single words of {at}");
                assert_eq!(
                    verse.ayah_medallion.as_ref().map(|m| m.ayah_number),
                    Some(key.1),
                    "the printed number of {at}"
                );
                let shown: BTreeSet<u16> = verse
                    .hafs_keys
                    .iter()
                    .map(|k| k.split_once(':').expect("a key").1.parse().expect("ayah"))
                    .collect();
                assert_eq!(shown, hafs_ayahs, "the Hafs verses of {at}");
            }
        }
        assert!(
            seen.iter().eq(file.verses.keys()),
            "{rewayah:?}: the pages show {} verses, the file has {}",
            seen.len(),
            file.verses.len()
        );
    });
}

/// 18 surahs, such as Al-Hajj, have their title on the last line of the page before their first verse.
#[test]
fn every_surah_of_the_list_opens_with_its_title_and_basmala() {
    for_every_rewayah(|engine, rewayah, _| {
        let mut titles = Vec::new();
        for page in PAGES {
            let entries = engine
                .project_page_verses(
                    MushafScript::Madani1421,
                    rewayah,
                    page,
                    &TajweedConfig::disabled(),
                    NumberingSystem::Arab,
                    &[],
                )
                .expect("project the page")
                .entries;
            for (index, entry) in entries.iter().enumerate() {
                let ReadingEntry::SurahHeader { banner, basmala } = entry else {
                    continue;
                };
                let surah = banner.surah_number;
                titles.push(surah);
                assert_eq!(
                    basmala.is_some(),
                    !matches!(surah, 1 | 9),
                    "{rewayah:?}: the basmala of surah {surah}"
                );
                let Some(ReadingEntry::Verse(first)) = entries.get(index + 1) else {
                    panic!("{rewayah:?}: no verse under the title of surah {surah}");
                };
                assert_eq!(
                    (first.verse_key.surah, first.verse_key.ayah),
                    (surah, 1),
                    "{rewayah:?}: the verse under the title on page {page}"
                );
            }
        }
        assert!(
            titles.iter().copied().eq(1..=114),
            "{rewayah:?}: titles {titles:?}"
        );
    });
}

#[test]
fn every_page_has_the_words_of_the_file_in_order() {
    for_every_rewayah(|engine, rewayah, file| {
        for renderer in [
            MushafRenderer::DkV1,
            MushafRenderer::DkV2,
            MushafRenderer::DkIndopak,
        ] {
            let mut expected = file.words.iter();
            for page in PAGES {
                let (layout, _) = engine
                    .get_page_for_renderer(renderer, rewayah, page)
                    .expect("load the page");
                for word in layout.lines.iter().flat_map(|line| &line.words) {
                    let text = without_spaces(&word.text);
                    if !text.is_empty() {
                        assert_eq!(
                            Some(&text),
                            expected.next(),
                            "{rewayah:?} {renderer:?} {} on page {page}",
                            word.location
                        );
                    }
                }
            }
            assert_eq!(
                expected.next(),
                None,
                "{rewayah:?} {renderer:?} leaves words out"
            );
        }
    });
}
