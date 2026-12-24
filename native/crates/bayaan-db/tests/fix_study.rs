// @ai-generated
//! Regression tests for Word Study: shared phrases, similar verses, themes and i'rab books.
//!
//! Tests that read `assets-linked/` skip when it is absent.

use std::path::{Path, PathBuf};

use bayaan_db::{IrabDb, IrabVerseBooksGroup, WbwDb, WordStudyConnections, WordStudyDb};
use bayaan_models::VerseKey;
use bayaan_quran::qul_to_dk_positions;
use rusqlite::Connection;

fn key(text: &str) -> VerseKey {
    VerseKey::parse(text).expect("verse key")
}

fn asset(rel: &str) -> Option<PathBuf> {
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../assets-linked")
        .join(rel);
    if path.exists() {
        Some(path)
    } else {
        eprintln!("skipping: assets-linked/{rel} absent");
        None
    }
}

fn real_word_study() -> Option<WordStudyDb> {
    let dir = asset("db")?;
    asset("catalogs/quran-themes.json")?;
    Some(WordStudyDb::open_available(dir).expect("open word study databases"))
}

struct TempRoot(PathBuf);

impl TempRoot {
    /// A staged app layout with a one-row `databases/ayah-themes.db`.
    fn with_themes_db(tag: &str) -> Self {
        let root =
            std::env::temp_dir().join(format!("bayaan_fix_study_{tag}_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(root.join("databases")).expect("databases dir");
        std::fs::create_dir_all(root.join("data")).expect("data dir");
        Connection::open(root.join("databases/ayah-themes.db"))
            .expect("themes db")
            .execute_batch(
                "CREATE TABLE themes (theme TEXT, surah_number INTEGER, ayah_from INTEGER, ayah_to INTEGER, keywords TEXT, total_ayahs INTEGER);
                 INSERT INTO themes VALUES ('from database', 1, 1, 6, 'a, b', 6);",
            )
            .expect("seed themes db");
        Self(root)
    }

    fn write(&self, rel: &str, text: &str) {
        std::fs::write(self.0.join(rel), text).expect("write json");
    }

    fn open(&self) -> WordStudyDb {
        WordStudyDb::open_available(self.0.join("databases")).expect("open")
    }
}

impl Drop for TempRoot {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

const THEMES_JSON: &str = r#"{"themes": [
    {"theme": "first", "surah": 1, "ayahFrom": 1, "ayahTo": 4, "verseKeyFrom": "1:1", "verseKeyTo": "1:4", "totalAyahs": 4, "keywords": ["x"]},
    {"theme": "second", "surah": 1, "ayahFrom": 5, "ayahTo": 7, "verseKeyFrom": "1:5", "verseKeyTo": "1:7", "totalAyahs": 3}
]}"#;

#[test]
fn themes_come_from_the_json_beside_the_database() {
    let root = TempRoot::with_themes_db("json");
    root.write("data/quran-themes.json", THEMES_JSON);
    root.write(
        "data/quran-themes.ar.json",
        r#"{"themes": {"1:1": "arabic first", "1:5": " "}}"#,
    );
    let db = root.open();

    let themes = db.themes_for_surah(1).expect("themes");
    assert_eq!(themes.len(), 2);
    assert_eq!(themes[0].theme, "first");
    assert_eq!(themes[0].theme_ar.as_deref(), Some("arabic first"));
    assert_eq!(themes[0].keywords, ["x"]);
    assert_eq!(themes[1].theme_ar, None, "a blank Arabic title is no title");
    assert!(themes[1].keywords.is_empty());

    let last = db.themes_for_verse(key("1:7")).expect("1:7");
    assert_eq!(last.len(), 1);
    assert_eq!(last[0].theme, "second");
    assert!(db.themes_for_surah(115).is_err());
}

#[test]
fn unusable_theme_json_falls_back_to_the_database() {
    let root = TempRoot::with_themes_db("fallback");
    for bad in [
        None,
        Some("not json"),
        Some(r#"{"themes": []}"#),
        Some(
            r#"{"themes": [{"theme": "t", "surah": 1, "ayahFrom": 5, "ayahTo": 8, "totalAyahs": 4}]}"#,
        ),
    ] {
        if let Some(text) = bad {
            root.write("data/quran-themes.json", text);
        }
        let themes = root.open().themes_for_surah(1).expect("themes");
        assert_eq!(themes.len(), 1, "{bad:?}");
        assert_eq!(themes[0].theme, "from database", "{bad:?}");
        assert_eq!(themes[0].theme_ar, None);
    }
}

#[test]
fn every_verse_has_one_theme_with_an_arabic_title() {
    let Some(db) = real_word_study() else { return };
    let mut total = 0;
    for surah in 1..=114 {
        let themes = db.themes_for_surah(surah).expect("themes");
        total += themes.len();
        assert!(themes.iter().all(|t| t.theme_ar.is_some()), "surah {surah}");
        for ayah in 1..=VerseKey::max_ayah_for_surah(surah).expect("max ayah") {
            let holding = themes
                .iter()
                .filter(|t| (t.ayah_from..=t.ayah_to).contains(&ayah));
            assert_eq!(holding.count(), 1, "{surah}:{ayah}");
        }
    }
    assert_eq!(total, 1051);

    for (verse, from, to) in [
        ("55:60", 56, 78),
        ("54:49", 45, 55),
        ("2:134", 133, 134),
        ("40:61", 51, 61),
    ] {
        let themes = db.themes_for_verse(key(verse)).expect("theme");
        assert_eq!(
            (themes[0].ayah_from, themes[0].ayah_to),
            (from, to),
            "{verse}"
        );
    }

    let fatiha = &db.themes_for_verse(key("1:1")).expect("1:1")[0];
    assert_eq!(
        fatiha.theme,
        "Supplication to Allah for guidance taught by Allah Himself"
    );
    assert_eq!(
        fatiha.theme_ar.as_deref(),
        Some("دعاء بطلب الهداية علّمه الله لعباده")
    );
}

#[test]
fn equal_scores_and_phrases_keep_the_dataset_order() {
    let matching = Connection::open_in_memory().expect("matching");
    matching
        .execute_batch(
            "CREATE TABLE similar_ayahs (verse_key TEXT, matched_ayah_key TEXT, matched_words_count INTEGER, coverage INTEGER, score INTEGER, match_words_range TEXT);
             INSERT INTO similar_ayahs VALUES
                ('1:6', '48:2', 1, 50, 60, '[]'),
                ('1:6', '24:46', 1, 50, 60, '[]'),
                ('1:6', '10:25', 1, 50, 60, '[]'),
                ('1:6', '37:118', 1, 50, 90, '[]');",
        )
        .expect("seed matching");
    let phrases = Connection::open_in_memory().expect("phrases");
    phrases
        .execute_batch(
            "CREATE TABLE phrases (id INTEGER PRIMARY KEY, source_verse TEXT, source_from INTEGER, source_to INTEGER, surahs INTEGER, ayahs INTEGER, count INTEGER);
             CREATE TABLE phrase_matches (phrase_id INTEGER, verse_key TEXT, word_from INTEGER, word_to INTEGER);
             CREATE TABLE phrase_verses (verse_key TEXT, phrase_id INTEGER);
             INSERT INTO phrases VALUES (50, '2:23', 1, 2, 2, 2, 3), (90, '19:48', 3, 4, 1, 1, 1);
             INSERT INTO phrase_verses VALUES ('1:6', 90), ('1:6', 50), ('1:6', 90);
             INSERT INTO phrase_matches VALUES (50, '19:48', 7, 8), (50, '2:23', 1, 2), (50, '19:48', 1, 2);",
        )
        .expect("seed phrases");
    let db = WordStudyDb::from_connections(WordStudyConnections {
        matching_ayah: Some(matching),
        mutashabihat: Some(phrases),
        ..Default::default()
    })
    .expect("open");

    let similar: Vec<String> = db
        .matching_ayahs_for_verse(key("1:6"), 0)
        .expect("similar")
        .iter()
        .map(|m| m.matched_verse_key.as_key_string())
        .collect();
    assert_eq!(similar, ["37:118", "48:2", "24:46", "10:25"]);

    let groups = db.shared_phrases_for_verse(key("1:6")).expect("phrases");
    assert_eq!(
        groups.iter().map(|g| g.phrase_id).collect::<Vec<_>>(),
        [90, 50]
    );
    let matches: Vec<(String, Vec<u16>)> = groups[1]
        .matches
        .iter()
        .map(|m| {
            let starts = m.word_ranges.iter().map(|r| r.from).collect();
            (m.matched_verse_key.as_key_string(), starts)
        })
        .collect();
    assert_eq!(
        matches,
        [
            ("19:48".to_owned(), vec![7, 1]),
            ("2:23".to_owned(), vec![1])
        ]
    );

    let clusters = db.mutashabihat_for_verse(key("1:6")).expect("clusters");
    assert_eq!(
        clusters.iter().map(|g| g.phrase_id).collect::<Vec<_>>(),
        [Some(90), Some(50)]
    );
    assert_eq!(clusters[1].source_verse_key, key("2:23"));
    assert_eq!(
        (clusters[1].source_from, clusters[1].source_to),
        (Some(1), Some(2))
    );
    assert_eq!(clusters[1].matches, groups[1].matches);
}

#[test]
fn real_similar_verses_and_phrases_keep_the_dataset_order() {
    let Some(db) = real_word_study() else { return };
    let similar: Vec<String> = db
        .matching_ayahs_for_verse(key("1:6"), 0)
        .expect("similar")
        .iter()
        .map(|m| m.matched_verse_key.as_key_string())
        .collect();
    assert_eq!(
        similar,
        [
            "37:118", "48:2", "24:46", "10:25", "6:87", "67:22", "4:68", "48:20", "16:121"
        ]
    );
    let phrases: Vec<u32> = db
        .shared_phrases_for_verse(key("10:72"))
        .expect("phrases")
        .iter()
        .map(|g| g.phrase_id)
        .collect();
    assert_eq!(phrases, [10355, 1725]);
}

/// The words of a phrase are at `source_from..=source_to` of `source_verse_key`. In the verse
/// that was asked about they are at that verse's own range in `matches`.
#[test]
fn shared_phrase_source_range_indexes_the_source_verse() {
    let Some(db) = real_word_study() else { return };
    let Some(wbw_path) = asset("wbw/wbw-en.db") else {
        return;
    };
    let wbw = WbwDb::open(wbw_path, None).expect("open wbw");
    let words = |verse: VerseKey, from: u16, to: u16| -> Vec<String> {
        wbw.words_for_verse(verse)
            .expect("words")
            .into_iter()
            .filter(|w| (from..=to).contains(&w.position))
            .filter_map(|w| w.text_uthmani)
            .collect()
    };

    let open_verse = key("2:107");
    let groups = db.shared_phrases_for_verse(open_verse).expect("phrases");
    let group = groups
        .iter()
        .find(|g| g.phrase_id == 50)
        .expect("phrase 50");
    assert_eq!(group.source_verse_key, key("2:23"));
    let here = group
        .matches
        .iter()
        .find(|m| m.matched_verse_key == open_verse)
        .expect("range in the open verse");
    let range = &here.word_ranges[0];

    let phrase = words(group.source_verse_key, group.source_from, group.source_to);
    assert_eq!(phrase.len(), 3);
    assert_eq!(phrase, words(open_verse, range.from, range.to));
    assert_ne!(
        phrase,
        words(open_verse, group.source_from, group.source_to)
    );
}

/// The mushaf words of a phrase, read at its Digital Khatt slots.
fn mushaf_phrase(words_db: &str, verse: VerseKey, from: u16, to: u16) -> Option<Vec<String>> {
    let path = asset(&format!("mushaf/digitalkhatt/{words_db}"))?;
    let conn = Connection::open_with_flags(path, rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY)
        .expect("open mushaf words");
    let words = (from..=to)
        .flat_map(|position| qul_to_dk_positions(verse, position))
        .map(|slot| {
            conn.query_row(
                "SELECT text FROM words WHERE surah = ?1 AND ayah = ?2 AND word = ?3",
                (verse.surah, verse.ayah, slot),
                |row| row.get(0),
            )
            .expect("slot")
        })
        .collect();
    Some(words)
}

/// Phrase 3629 is read differently in Warsh, so its text must come from the rewayah on screen.
#[test]
fn shared_phrase_text_depends_on_the_rewayah() {
    let Some(db) = real_word_study() else { return };
    let groups = db.shared_phrases_for_verse(key("31:30")).expect("phrases");
    let group = groups
        .iter()
        .find(|g| g.phrase_id == 3629)
        .expect("phrase 3629");
    assert_eq!(group.source_verse_key, key("22:62"));
    assert_eq!((group.source_from, group.source_to), (6, 8));

    let phrase = |words_db| {
        mushaf_phrase(
            words_db,
            group.source_verse_key,
            group.source_from,
            group.source_to,
        )
    };
    let (Some(hafs), Some(warsh)) = (phrase("digital-khatt-v2.db"), phrase("dk_words_warsh.db"))
    else {
        return;
    };
    // The verb is "they call" in Hafs and "you call" in Warsh.
    assert!(hafs[2].starts_with('\u{064A}'), "{}", hafs[2]);
    assert!(warsh[2].starts_with('\u{062A}'), "{}", warsh[2]);
}

/// Phrase 15774 comes from 2:181, where the mushaf has one slot more than the phrase positions.
#[test]
fn shared_phrase_positions_map_to_mushaf_slots() {
    let Some(db) = real_word_study() else { return };
    let groups = db.shared_phrases_for_verse(key("8:17")).expect("phrases");
    let group = groups
        .iter()
        .find(|g| g.phrase_id == 15774)
        .expect("phrase 15774");
    assert_eq!(group.source_verse_key, key("2:181"));
    let here = group
        .matches
        .iter()
        .find(|m| m.matched_verse_key == key("8:17"))
        .expect("range in 8:17");
    let range = &here.word_ranges[0];

    let words_db = "digital-khatt-v2.db";
    let source = mushaf_phrase(
        words_db,
        group.source_verse_key,
        group.source_from,
        group.source_to,
    );
    assert_eq!(source.as_ref().map_or(4, Vec::len), 4);
    assert_eq!(
        source,
        mushaf_phrase(words_db, key("8:17"), range.from, range.to)
    );
}

type GroupIds = (Vec<String>, Vec<(u32, Vec<u32>)>);

fn ids(groups: &[IrabVerseBooksGroup]) -> Vec<GroupIds> {
    groups
        .iter()
        .map(|group| {
            let books = group.books.iter();
            (
                group.verse_keys.iter().map(|k| k.as_key_string()).collect(),
                books
                    .map(|b| (b.book_id, b.passages.iter().map(|p| p.id).collect()))
                    .collect(),
            )
        })
        .collect()
}

fn group(verses: &[&str], books: &[(u32, &[u32])]) -> GroupIds {
    (
        verses.iter().map(|v| (*v).to_owned()).collect(),
        books.iter().map(|(id, p)| (*id, p.to_vec())).collect(),
    )
}

#[test]
fn irab_passages_are_grouped_by_the_verses_they_discuss() {
    let conn = Connection::open_in_memory().expect("irab");
    conn.execute_batch(
        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
         CREATE TABLE texts (id INTEGER PRIMARY KEY, text TEXT NOT NULL);
         CREATE TABLE books (id INTEGER PRIMARY KEY, name_ar TEXT NOT NULL, author_ar TEXT NOT NULL);
         CREATE TABLE passages (id INTEGER PRIMARY KEY, book_id INTEGER NOT NULL, part TEXT, page TEXT, text TEXT NOT NULL);
         CREATE TABLE verse_passages (verse_key TEXT NOT NULL, book_id INTEGER NOT NULL, ord INTEGER NOT NULL, passage_id INTEGER NOT NULL, PRIMARY KEY (verse_key, book_id, ord)) WITHOUT ROWID;
         INSERT INTO books VALUES (1, 'b1', 'a1'), (2, 'b2', 'a2');
         INSERT INTO passages VALUES (1, 1, '', '', 'p1'), (2, 2, '', '', 'p2'), (3, 2, '', '', 'p3');
         INSERT INTO verse_passages VALUES ('1:1', 1, 0, 1), ('1:1', 2, 0, 2), ('1:2', 1, 0, 1), ('1:2', 2, 0, 3);",
    )
    .expect("seed irab");
    let db = IrabDb::from_connection(conn).expect("open");

    let groups = db
        .book_passage_groups_for_verses(&[key("1:1"), key("1:2"), key("1:3")])
        .expect("groups");
    assert_eq!(
        ids(&groups),
        [
            group(&["1:1", "1:2"], &[(1, &[1])]),
            group(&["1:1"], &[(2, &[2])]),
            group(&["1:2"], &[(2, &[3])]),
        ]
    );
    assert_eq!(groups[0].books[0].book_name_ar, "b1");

    let repeated = db
        .book_passage_groups_for_verses(&[key("1:1"), key("1:1")])
        .expect("repeated");
    assert_eq!(ids(&repeated), [group(&["1:1"], &[(1, &[1]), (2, &[2])])]);
}

#[test]
fn real_irab_passages_are_grouped_by_the_verses_they_discuss() {
    let Some(path) = asset("db/irab-v2.db") else {
        return;
    };
    let db = IrabDb::open(path).expect("open irab");
    let groups = |verses: &[&str]| {
        let keys: Vec<VerseKey> = verses.iter().map(|v| key(v)).collect();
        ids(&db.book_passage_groups_for_verses(&keys).expect("groups"))
    };
    assert_eq!(
        groups(&["2:255", "2:256", "2:257"]),
        [
            group(&["2:255"], &[(309, &[439, 440, 441])]),
            group(&["2:255", "2:256"], &[(309, &[442]), (318, &[1642])]),
            group(&["2:256", "2:257"], &[(309, &[443])]),
            group(&["2:257"], &[(318, &[1643])]),
        ]
    );
    assert_eq!(
        groups(&["2:3", "2:4"]),
        [
            group(&["2:3"], &[(309, &[253]), (318, &[1541])]),
            group(&["2:4"], &[(318, &[1542])]),
        ]
    );
}
