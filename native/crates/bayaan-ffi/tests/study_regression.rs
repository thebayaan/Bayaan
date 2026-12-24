// @ai-generated
//! Regression tests for the study surfaces: word readings, ayah themes, Allah-name highlighting,
//! verse text, the downloads queue and universal search.
//!
//! Each test stages only the assets it needs, cut down from the bundled data.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use bayaan_ffi::{
    BayaanEngine, FfiCancellationToken, FfiDownloadedSurah, FfiDownloadsListRow, FfiMemoryTier,
    FfiQuranSearchOutcome, FfiUnifiedCatalogHit,
};
use bayaan_models::{BayaanError, LanguageCode, MushafScript, RewayahId, VerseKey};
use rusqlite::Connection;

const WORDS_SCHEMA: &str = "CREATE TABLE words (
    id INTEGER PRIMARY KEY, location TEXT, surah INTEGER, ayah INTEGER, word INTEGER, text TEXT
);";
const LAYOUT_SCHEMA: &str = "CREATE TABLE pages (
    page_number INTEGER, line_number INTEGER, line_type TEXT, is_centered INTEGER,
    first_word_id INTEGER, last_word_id INTEGER, surah_number INTEGER
);";

/// An asset root in the `bayaan_data/` layout both apps bundle, removed when the test ends.
struct Assets {
    root: PathBuf,
}

impl Assets {
    fn new(label: &str) -> Self {
        let root = std::env::temp_dir().join(format!(
            "bayaan_study_regression_{label}_{}",
            std::process::id()
        ));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&root).expect("create asset root");
        Self { root }
    }

    fn path(&self, relative: &str) -> PathBuf {
        let path = self.root.join(relative);
        fs::create_dir_all(path.parent().expect("asset parent")).expect("create asset dir");
        path
    }

    fn write(&self, relative: &str, contents: impl AsRef<[u8]>) {
        fs::write(self.path(relative), contents).expect("write asset");
    }

    fn sqlite(&self, relative: &str, sql: &str) {
        Connection::open(self.path(relative))
            .and_then(|conn| conn.execute_batch(sql))
            .expect("write sqlite asset");
    }

    /// Writes a Digital Khatt words database from `(surah, ayah, word, text)` slots, ids from 1.
    fn words(&self, filename: &str, slots: &[(u16, u16, u16, &str)]) {
        let relative = format!("databases/mushaf/digitalkhatt/{filename}");
        self.sqlite(&relative, WORDS_SCHEMA);
        let conn = Connection::open(self.path(&relative)).expect("open words db");
        for (index, (surah, ayah, word, text)) in slots.iter().enumerate() {
            conn.execute(
                "INSERT INTO words VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                (
                    index as i64 + 1,
                    format!("{surah}:{ayah}:{word}"),
                    surah,
                    ayah,
                    word,
                    text,
                ),
            )
            .expect("insert word");
        }
    }

    fn open(&self) -> Arc<BayaanEngine> {
        open_engine(&self.root)
    }
}

impl Drop for Assets {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.root);
    }
}

fn open_engine(root: &Path) -> Arc<BayaanEngine> {
    BayaanEngine::open_fast(
        root.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open engine")
}

/// `assets-linked/`, or `None` on a checkout that has not run `sync-assets.sh`.
fn bundled_assets() -> Option<PathBuf> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../assets-linked");
    root.join("catalogs/quran-themes.json")
        .is_file()
        .then_some(root)
}

fn verse(surah: u16, ayah: u16) -> VerseKey {
    VerseKey { surah, ayah }
}

/// rs-053#0: Digital Khatt writes بَعْدَ مَا as two slots in 2:181, 8:6 and 13:37, so its slot
/// numbers run one ahead of the word-by-word and i'rab numbers for the rest of those verses.
#[test]
fn word_readings_are_numbered_like_the_word_by_word_words() {
    let assets = Assets::new("readings");
    assets.sqlite(
        "databases/mushaf/digitalkhatt/dk_readings.db",
        r#"CREATE TABLE slots (
             verse_key TEXT NOT NULL, position INTEGER NOT NULL, word_id INTEGER NOT NULL,
             data TEXT NOT NULL, PRIMARY KEY (verse_key, position)
           ) WITHOUT ROWID;
           INSERT INTO slots VALUES
             ('1:4', 1, 11, '{"g":[["h",0,[0,1]],["d",1,[2,3,4,5,6,7]]],"t":["مَٰلِكِ","مَلِكِ"]}'),
             ('2:181', 3, 5001, '{"g":[["h",0,[0,1,2,3,4,5,6,7]]],"span":[5001,5002],"t":["بَعْدَ مَا"]}'),
             ('2:181', 4, 5002, '{"g":[["h",0,[0,1,2,3,4,5,6,7]]],"span":[5001,5002],"t":["بَعْدَ مَا"]}'),
             ('8:6', 11, 23787, '{"g":[["h",0,[0,1,2,3,4,5,6,7]]],"m":{"2":{"s":[5,6],"x":1}},"t":["وَهُمْ","وَهُمُۥ"]}'),
             ('13:37', 7, 34300, '{"g":[["h",0,[0,1,2,3,4,5,6,7]]],"m":{"2":{"s":[14,15],"x":1}},"t":["أَهْوَآءَهُم","أَهْوَآءَهُمُۥ"]}'),
             ('13:37', 20, 34313, '{"g":[["h",0,[0,1,2,4,5,6,7]],["d",1,[3]]],"t":["وَاقࣲ","وَاقِۦ"]}');"#,
    );
    let engine = assets.open();
    let positions = |key: VerseKey| -> Vec<(u16, String)> {
        engine
            .get_word_study_words_tab(key, None)
            .expect("words tab")
            .rewayah_readings
            .into_iter()
            .map(|slot| (slot.position, slot.texts[0].clone()))
            .collect()
    };

    // wbw-en.db: 8:6 word 10 is وَهُمْ and word 11 is يَنظُرُونَ; 13:37 ends at word 19, وَاقٍ.
    assert_eq!(positions(verse(8, 6)), [(10, "وَهُمْ".to_owned())]);
    assert_eq!(
        positions(verse(13, 37)),
        [(7, "أَهْوَآءَهُم".to_owned()), (19, "وَاقࣲ".to_owned())]
    );
    // Both slots of بَعْدَ مَا are word 3 of 2:181. (The bundled index has no row for them.)
    assert_eq!(positions(verse(2, 181)), [(3, "بَعْدَ مَا".to_owned())]);
    assert_eq!(positions(verse(1, 4)), [(1, "مَٰلِكِ".to_owned())]);

    let word = |key, position| {
        engine
            .mushaf_word_readings(key, position)
            .expect("word readings")
            .map(|slot| (slot.position, slot.texts[0].clone()))
    };
    assert_eq!(word(verse(8, 6), 10), Some((10, "وَهُمْ".to_owned())));
    assert_eq!(word(verse(8, 6), 11), None);
    assert_eq!(word(verse(13, 37), 19), Some((19, "وَاقࣲ".to_owned())));
}

/// rs-053#1, rs-053#2, rs-064#3: themes come from the catalogs React Native reads, because the
/// bundled ayah-themes.db lacks the last passage of surah 54 and has no Arabic titles.
#[test]
fn ayah_themes_come_from_the_react_native_catalogs() {
    let assets = Assets::new("themes");
    assets.sqlite(
        "databases/ayah-themes.db",
        "CREATE TABLE themes (theme TEXT, surah_number INTEGER, ayah_from INTEGER, ayah_to INTEGER, keywords TEXT, total_ayahs INTEGER);
         INSERT INTO themes VALUES ('People of Fir''on were seized', 54, 4887, 4887, 'Fir''on,Allah', 4);",
    );
    assets.sqlite(
        "databases/mushaf/digitalkhatt/digital-khatt-15-lines.db",
        &format!("{LAYOUT_SCHEMA} INSERT INTO pages VALUES (530, 1, 'ayah', 0, 1, 3, '');"),
    );
    assets.words(
        "digital-khatt-v2.db",
        &[
            (54, 44, 1, "أَمْ"),
            (54, 45, 1, "سَيُهْزَمُ"),
            (54, 45, 2, "ٱلْجَمْعُ"),
        ],
    );
    let engine = assets.open();
    let bands = |engine: &BayaanEngine| -> Vec<_> {
        engine
            .get_page_theme_zebra_entries(MushafScript::Madani1421, RewayahId::Hafs, 530)
            .expect("theme bands")
            .into_iter()
            .map(|e| (e.verse_key, e.theme_index, e.is_even_theme, e.ayah_from))
            .collect()
    };

    // Until the JSON is staged, the database is all there is.
    let passages = engine.themes_for_surah(54).expect("themes from db");
    assert_eq!(passages.len(), 1);
    assert!(
        engine
            .themes_for_verse(verse(54, 50))
            .expect("54:50 from db")
            .is_empty()
    );
    assert_eq!(bands(&engine), [(verse(54, 44), 0, true, 41)]);

    assets.write(
        "data/quran-themes.json",
        r#"{"metadata":{"totalThemes":2},"themes":[
             {"theme":"People of Fir'on were seized","surah":54,"ayahFrom":41,"ayahTo":44,"verseKeyFrom":"54:41","verseKeyTo":"54:44","totalAyahs":4,"keywords":["Fir'on","Allah"]},
             {"theme":"Defeat and retreat of the disbelievers","surah":54,"ayahFrom":45,"ayahTo":55,"verseKeyFrom":"54:45","verseKeyTo":"54:55","totalAyahs":11}
           ]}"#,
    );
    assets.write(
        "data/quran-themes.ar.json",
        r#"{"metadata":{"totalThemes":2},"themes":{"54:41":"أخذ آل فرعون","54:45":""}}"#,
    );

    let engine = assets.open();
    let titles = || -> Vec<_> {
        engine
            .themes_for_surah(54)
            .expect("themes from json")
            .into_iter()
            .map(|p| (p.ayah_from, p.ayah_to, p.theme))
            .collect()
    };
    engine.set_language(LanguageCode::Ar);
    // As in RN, an empty Arabic title is no title: the English one is shown.
    let disbelievers = "Defeat and retreat of the disbelievers".to_owned();
    assert_eq!(
        titles(),
        [
            (41, 44, "أخذ آل فرعون".to_owned()),
            (45, 55, disbelievers.clone()),
        ]
    );
    engine.set_language(LanguageCode::En);
    assert_eq!(
        titles(),
        [
            (41, 44, "People of Fir'on were seized".to_owned()),
            (45, 55, disbelievers),
        ]
    );
    let passages = engine.themes_for_surah(54).expect("themes from json");
    assert_eq!(passages[0].keywords, ["Fir'on", "Allah"]);
    assert_eq!(passages[1].total_ayahs, 11);
    assert_eq!(
        engine.themes_for_verse(verse(54, 50)).expect("54:50"),
        passages[1..]
    );
    assert!(
        engine
            .themes_for_verse(verse(54, 40))
            .expect("54:40")
            .is_empty()
    );
    assert_eq!(
        bands(&engine),
        [(verse(54, 44), 0, true, 41), (verse(54, 45), 1, false, 45)]
    );
    assert_eq!(
        engine.themes_for_surah(115),
        Err(BayaanError::InvalidSurah { surah: 115 })
    );
}

/// rs-053#1 against the bundled catalogs: RN has a theme, with an Arabic title, for every verse.
#[test]
fn every_verse_has_a_theme_in_the_bundled_assets() {
    let Some(root) = bundled_assets() else {
        return;
    };
    let engine = open_engine(&root);
    engine.set_language(LanguageCode::Ar);
    let mut passages = 0;
    for surah in 1..=114 {
        let themes = engine.themes_for_surah(surah).expect("surah themes");
        passages += themes.len();
        let mut next_ayah = 1;
        for theme in &themes {
            assert_eq!(theme.ayah_from, next_ayah, "gap or overlap in {theme:?}");
            assert!(
                !theme.theme.contains(|c: char| c.is_ascii_alphabetic()),
                "no Arabic title in {theme:?}"
            );
            next_ayah = theme.ayah_to + 1;
        }
        let last_ayah = VerseKey::max_ayah_for_surah(surah).expect("ayah count");
        assert_eq!(next_ayah, last_ayah + 1, "surah {surah} ends uncovered");
    }
    assert_eq!(passages, 1051);

    // 54:45 is on page 530: its passage is the fifth of the surah, so RN paints it.
    let zebra = engine
        .get_page_theme_zebra_entries(MushafScript::Madani1421, RewayahId::Hafs, 530)
        .expect("page 530 themes");
    let entry = zebra
        .iter()
        .find(|e| e.verse_key == verse(54, 45))
        .expect("54:45 is banded");
    assert_eq!((entry.theme_index, entry.is_even_theme), (4, true));
}

/// rs-053#3: a basmallah line has no words of its own, it draws the rewayah's basmala.
#[test]
fn allah_name_is_highlighted_in_the_surah_opening_basmala() {
    let assets = Assets::new("basmala");
    assets.sqlite(
        "databases/mushaf/digitalkhatt/digital-khatt-15-lines.db",
        &format!(
            "{LAYOUT_SCHEMA}
             INSERT INTO pages VALUES
               (255, 1, 'surah_name', 1, '', '', 14),
               (255, 2, 'basmallah', 1, '', '', ''),
               (255, 3, 'ayah', 0, 1, 3, '');"
        ),
    );
    let slots = [(14, 1, 1, "الٓرۚ"), (14, 1, 2, "كِتَٰبٌ"), (14, 1, 3, "رَبِّهِمْ")];
    assets.words("digital-khatt-v2.db", &slots);
    assets.words("dk_words_soosi.db", &slots);
    // al-Susi writes the basmala of surah 14 with a shadda, which moves the name one character on.
    assets.write(
        "databases/mushaf/digitalkhatt/soosi-basmala.json",
        r#"{"__format":1,"rewayah":"al-susi",
            "official":"بِسۡمِ اِ۬للَّهِ اِ۬لرَّحۡمَٰنِ اِ۬لرَّحِيمِ",
            "dk":"بِسْمِ اِ۬للَّهِ اِ۬لرَّحْمَٰنِ اِ۬لرَّحِيمِ",
            "bySurah":{"14":{
              "official":"بِّسۡمِ اِ۬للَّهِ اِ۬لرَّحۡمَٰنِ اِ۬لرَّحِيمِ",
              "dk":"بِّسْمِ اِ۬للَّهِ اِ۬لرَّحْمَٰنِ اِ۬لرَّحِيمِ"}},
            "source":{"file":"uthmanic_sousi_v20.docx",
              "sha256":"149e30d33a98e50c042b4744e1262521461e06a6ecf87a1be86cc5a3d638d126"}}"#,
    );
    assets.write(
        "data/qcf-pages.json",
        r#"{"format":2,"layout":"qcf-v2","pages":[{"p":255,"l":[
             {"n":1,"k":"s","s":14},{"n":2,"k":"b"},{"n":3,"k":"a","w":[[1,"14:1:1","a"],[2,"14:1:2","b"],[3,"14:1:3","c"]]}
           ]}]}"#,
    );
    let engine = assets.open();
    // What the spans cover of the text each line draws, by line number.
    let highlighted = |script, rewayah| -> Vec<(u8, String)> {
        let basmala = engine
            .get_rewayah_basmala_text(rewayah, Some(14))
            .expect("basmala");
        let mut out = Vec::new();
        for line in engine
            .get_page_allah_name_spans_colored(script, rewayah, 255, "gold".to_owned(), false)
            .expect("Allah-name spans")
        {
            let drawn = if line.line_number == 2 {
                basmala.as_str()
            } else {
                "الٓرۚ كِتَٰبٌ رَبِّهِمْ"
            };
            for span in line.spans {
                let (from, to) = (span.start_char as usize, span.end_char as usize);
                let covered = drawn.chars().skip(from).take(to - from).collect();
                out.push((line.line_number, covered));
            }
        }
        out
    };

    let rabb = (3, "رَبِّهِمْ".to_owned());
    let hafs = [(2, "ٱللَّهِ".to_owned()), rabb.clone()];
    assert_eq!(highlighted(MushafScript::Madani1421, RewayahId::Hafs), hafs);
    assert_eq!(highlighted(MushafScript::QcfV2, RewayahId::Hafs), hafs);
    assert_eq!(
        highlighted(MushafScript::Madani1421, RewayahId::Susi),
        [(2, "اِ۬للَّهِ".to_owned()), rabb]
    );
}

/// rs-048#1: a non-Hafs verse that ends inside a Hafs one keeps its marker in the word's own slot
/// (Warsh 2:253 ends at `اُ۬ل۟قَيُّومُ ۝٢٥٣`, inside Hafs 2:255).
#[test]
fn verse_text_leaves_out_ayah_markers_inside_words() {
    let assets = Assets::new("verse_text");
    assets.words(
        "dk_words_warsh.db",
        &[
            (2, 255, 1, "هُوَ"),
            (2, 255, 2, "اَ۬ل۟حَيُّ"),
            (2, 255, 3, "اُ۬ل۟قَيُّومُ \u{06DD}٢٥٣"),
            (2, 255, 4, ""),
            (2, 255, 5, "لَا"),
            (2, 255, 6, "تَاخُذُهُۥ"),
            (2, 255, 7, "\u{06DD}٢٥٤"),
        ],
    );
    let engine = assets.open();
    assert_eq!(
        engine
            .get_verse_arabic_text(RewayahId::Warsh, verse(2, 255))
            .expect("verse text"),
        "هُوَ اَ۬ل۟حَيُّ اُ۬ل۟قَيُّومُ لَا تَاخُذُهُۥ"
    );
    assert_eq!(
        engine
            .get_verse_share_text(RewayahId::Warsh, verse(2, 255))
            .expect("share text"),
        "هُوَ اَ۬ل۟حَيُّ اُ۬ل۟قَيُّومُ \u{06DD}٢٥٣ لَا تَاخُذُهُۥ \u{06DD}٢٥٤"
    );
}

/// rs-056#1: React Native appends each finished download and plays the list in that order.
#[test]
fn downloads_play_and_group_in_the_order_they_finished() {
    let engine = BayaanEngine::in_memory().expect("in-memory engine");
    let downloads = [
        ("husary", 1, 1_000),
        ("alafasy", 79, 3_000),
        ("alafasy", 78, 2_000),
        // Finished in the same millisecond: by surah.
        ("alafasy", 81, 4_000),
        ("alafasy", 80, 4_000),
    ];
    for (reciter, surah, downloaded_at_ms) in downloads {
        engine
            .upsert_downloaded_surah(FfiDownloadedSurah {
                reciter_id: reciter.to_owned(),
                rewayat_id: "hafs".to_owned(),
                surah_number: surah,
                local_path: format!("downloads/{reciter}_{surah}.mp3"),
                file_size_bytes: 1,
                downloaded_at_ms,
            })
            .expect("record download");
    }

    let queue: Vec<u16> = engine
        .build_downloads_play_all_queue("/documents".to_owned())
        .expect("play all queue")
        .into_iter()
        .map(|item| item.surah_number)
        .collect();
    assert_eq!(queue, [1, 78, 79, 80, 81]);

    let rows: Vec<String> = engine
        .group_downloads_for_view()
        .expect("download rows")
        .into_iter()
        .map(|row| match row {
            FfiDownloadsListRow::SingleTrack { reciter_id, .. } => reciter_id,
            FfiDownloadsListRow::ReciterGroup { group } => group.reciter_id,
        })
        .collect();
    assert_eq!(rows, ["husary", "alafasy"]);

    // Callers that want the newest first still get it.
    assert_eq!(
        engine.list_downloaded_surahs().expect("downloads")[4].surah_number,
        1
    );
}

/// and-068#3: a Quran search that could not run is reported, and the catalog hits stay.
#[test]
fn universal_search_reports_a_quran_search_that_could_not_run() {
    let kahf = |engine: &BayaanEngine| {
        let result = engine
            .search_universal("الكهف".to_owned(), None)
            .expect("the catalog hits survive");
        assert!(result.is_quran_query);
        assert!(
            result
                .catalog_hits
                .iter()
                .any(|hit| matches!(hit, FfiUnifiedCatalogHit::Surah { surah_id: 18, .. })),
            "surah al-Kahf is missing from {:?}",
            result.catalog_hits
        );
        (result.quran_outcome, result.quran_search_failed)
    };

    // The index is an unreadable file, as an interrupted extraction leaves it.
    let assets = Assets::new("search_unreadable");
    assets.write("databases/quran-search-v1.db", [0x42; 4096]);
    let engine = assets.open();
    assert_eq!(kahf(&engine), (FfiQuranSearchOutcome::None, true));
    // A query that never reaches the Quran text did not fail.
    let latin = engine
        .search_universal("kahf".to_owned(), None)
        .expect("catalog search");
    assert!(!latin.catalog_hits.is_empty());
    assert!(!latin.quran_search_failed);

    // The index opens, but its postings are gone.
    let assets = Assets::new("search_partial");
    assets.sqlite(
        "databases/quran-search-v1.db",
        "CREATE TABLE roots (id INTEGER, root TEXT, words INTEGER, ayahs INTEGER);",
    );
    let engine = assets.open();
    assert_eq!(kahf(&engine), (FfiQuranSearchOutcome::None, true));
    let cancelled = FfiCancellationToken::new();
    cancelled.cancel();
    assert_eq!(
        engine.search_universal("الكهف".to_owned(), Some(cancelled)),
        Err(BayaanError::Cancelled)
    );

    // The index is not there at all.
    let assets = Assets::new("search_missing");
    let engine = assets.open();
    assert_eq!(kahf(&engine), (FfiQuranSearchOutcome::None, true));

    // An index that answers "nothing found" did not fail.
    let assets = Assets::new("search_empty");
    assets.sqlite(
        "databases/quran-search-v1.db",
        "CREATE TABLE roots (id INTEGER, root TEXT, words INTEGER, ayahs INTEGER);
         CREATE TABLE forms (form TEXT PRIMARY KEY, postings TEXT NOT NULL, whole INTEGER NOT NULL);",
    );
    let engine = assets.open();
    let (outcome, failed) = kahf(&engine);
    assert!(matches!(outcome, FfiQuranSearchOutcome::Text { .. }));
    assert!(!failed);
}
