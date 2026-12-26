//! Unit tests for this module.

use super::*;
use crate::metadata::{hizb_for_verse, juz_for_verse, page_header_labels, rub_for_page};
use bayaan_models::{MushafLineType, VerseKey};
use bayaan_quran::{RewayahVerseUnits, VerseUnitSlot};
use std::fs;
use std::path::PathBuf;

fn build_synthetic_reader() -> MushafReader {
    let layout_conn = Connection::open_in_memory().expect("in-memory layout sqlite should open");
    layout_conn
        .execute_batch(
            "CREATE TABLE info (name TEXT, number_of_pages INTEGER, lines_per_page INTEGER, font_name TEXT);
                 INSERT INTO info VALUES ('Synthetic Madani', 604, 15, 'digitalkhatt');
                 CREATE TABLE pages (
                   page_number INTEGER,
                   line_number INTEGER,
                   line_type TEXT,
                   is_centered INTEGER,
                   first_word_id INTEGER,
                   last_word_id INTEGER,
                   surah_number INTEGER
                 );
                 -- Note: empty strings mirror real Bayaan SQLite DBs!
                 INSERT INTO pages VALUES (1, 1, 'surah_name', 1, '', '', 1);
                 INSERT INTO pages VALUES (1, 2, 'ayah', 1, 1, 5, '');
                 INSERT INTO pages VALUES (1, 3, 'ayah', 1, 6, 10, '');
                 INSERT INTO pages VALUES (2, 1, 'surah_name', 1, '', '', 2);
                 INSERT INTO pages VALUES (2, 2, 'basmallah', 1, '', '', '');
                 INSERT INTO pages VALUES (2, 3, 'ayah', 1, 37, 38, '');",
        )
        .expect("synthetic layout seed");

    let words_conn = Connection::open_in_memory().expect("in-memory words sqlite should open");
    words_conn
        .execute_batch(
            "CREATE TABLE words (
                   id INTEGER PRIMARY KEY,
                   location TEXT,
                   surah INTEGER,
                   ayah INTEGER,
                   word INTEGER,
                   text TEXT
                 );
                 INSERT INTO words VALUES (1, '1:1:1', 1, 1, 1, 'بِسْمِ');
                 INSERT INTO words VALUES (2, '1:1:2', 1, 1, 2, 'ٱللَّهِ');
                 INSERT INTO words VALUES (3, '1:1:3', 1, 1, 3, 'ٱلرَّحْمَٰنِ');
                 INSERT INTO words VALUES (4, '1:1:4', 1, 1, 4, 'ٱلرَّحِيمِ');
                 INSERT INTO words VALUES (5, '1:1:5', 1, 1, 5, '۝١');
                 INSERT INTO words VALUES (6, '1:2:1', 1, 2, 1, 'ٱلْحَمْدُ');
                 INSERT INTO words VALUES (7, '1:2:2', 1, 2, 2, 'لِلَّهِ');
                 INSERT INTO words VALUES (8, '1:2:3', 1, 2, 3, 'رَبِّ');
                 INSERT INTO words VALUES (9, '1:2:4', 1, 2, 4, 'ٱلْعَٰلَمِينَ');
                 INSERT INTO words VALUES (10, '1:2:5', 1, 2, 5, '۝٢');
                 INSERT INTO words VALUES (37, '2:1:1', 2, 1, 1, 'الٓمٓ');
                 INSERT INTO words VALUES (38, '2:1:2', 2, 1, 2, '۝١');",
        )
        .expect("synthetic words seed");

    let readings_conn =
        Connection::open_in_memory().expect("in-memory readings sqlite should open");
    readings_conn
        .execute_batch(
            "CREATE TABLE info (key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
                 INSERT INTO info VALUES ('format', '1');
                 INSERT INTO info VALUES ('rewayat', 'hafs,shubah,al-bazzi,qunbul,warsh,qalun,al-duri-abi-amr,al-susi');
                 CREATE TABLE slots (
                   verse_key TEXT NOT NULL,
                   position INTEGER NOT NULL,
                   word_id INTEGER NOT NULL,
                   data TEXT NOT NULL,
                   PRIMARY KEY (verse_key, position)
                 ) WITHOUT ROWID;
                 INSERT INTO slots VALUES (
                   '1:1', 4, 4,
                   '{\"g\":[[\"h\",0,[0,1,2,3,4,5,6,7]]],\"m\":{\"4\":{\"v\":0},\"5\":{\"v\":0}},\"t\":[\"ٱلرَّحِيمِ\"],\"u\":[4,5,6,7]}'
                 );
                 INSERT INTO slots VALUES (
                   '101:10', 2, 83318,
                   '{\"g\":[[\"h\",0,[0,2,3,4,5,6,7]],[\"d\",1,[1]]],\"t\":[\"أَدْرَىٰكَ\",\"أَدْرٜىٰكَ\"]}'
                 );",
        )
        .expect("synthetic readings seed");

    MushafReader::from_connections(
        MushafScript::Madani1421,
        RewayahId::Hafs,
        layout_conn,
        words_conn,
        Some(readings_conn),
    )
}

#[test]
fn synthetic_reader_parses_empty_string_columns_and_builds_page_layout() {
    let reader = build_synthetic_reader();
    let info = reader
        .layout_info(MushafScript::Madani1421)
        .expect("layout info");
    assert_eq!(info.number_of_pages, 604);
    assert_eq!(info.lines_per_page, 15);

    let p1 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
        .expect("load synthetic page 1");
    assert_eq!(p1.page_number, 1);
    assert_eq!(p1.juz_number, Some(1));
    assert_eq!(p1.hizb_number, Some(1));
    assert_eq!(p1.lines.len(), 3);
    assert_eq!(p1.lines[0].line_type, MushafLineType::SurahName);
    assert_eq!(p1.lines[0].surah_number, Some(1));
    assert!(p1.lines[0].words.is_empty());

    assert_eq!(p1.lines[1].line_type, MushafLineType::Ayah);
    assert!(p1.lines[1].is_centered);
    assert_eq!(p1.lines[1].words.len(), 5);
    assert!(!p1.lines[1].words[0].is_ayah_end);
    assert!(p1.lines[1].words[4].is_ayah_end);

    let p2 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 2)
        .expect("load synthetic page 2");
    assert_eq!(p2.lines[0].line_type, MushafLineType::SurahName);
    assert_eq!(p2.lines[1].line_type, MushafLineType::Basmallah);
    assert_eq!(p2.lines[1].surah_number, Some(2));

    let labels = page_header_labels(&p2);
    assert_eq!(labels.primary_surah_number, Some(2));
    assert_eq!(labels.primary_surah_name_en.as_deref(), Some("Al-Baqarah"));
    assert_eq!(labels.primary_surah_name_ar.as_deref(), Some("البقرة"));
    assert_eq!(labels.juz_label_en.as_deref(), Some("Juz 1"));
    assert_eq!(labels.juz_label_ar.as_deref(), Some("الجزء ١"));

    assert_eq!(
        reader
            .page_for_verse(MushafScript::Madani1421, VerseKey { surah: 2, ayah: 1 })
            .expect("page_for_verse"),
        2
    );
}

#[test]
fn synthetic_reader_decodes_dk_readings_slots() {
    let reader = build_synthetic_reader();
    let info = reader.readings_info().expect("readings info");
    assert_eq!(info.format, 1);
    assert_eq!(info.rewayat.len(), 8);
    assert_eq!(info.rewayat[0], RewayahId::Hafs);

    let slot = reader
        .read_word_readings(VerseKey { surah: 1, ayah: 1 }, 4)
        .expect("read slot")
        .expect("slot present");
    assert_eq!(slot.word_id, 4);
    assert_eq!(slot.unnumbered_basmala_members.len(), 4);
    assert!(slot.unnumbered_basmala_members.contains(&RewayahId::Warsh));
    assert_eq!(slot.member_overrides.len(), 2);
    assert_eq!(slot.member_overrides[0].verse_end_override, Some(0));

    let diff_slot = reader
        .read_word_readings(
            VerseKey {
                surah: 101,
                ayah: 10,
            },
            2,
        )
        .expect("read diff slot")
        .expect("diff slot present");
    assert_eq!(diff_slot.groups.len(), 2);
    assert_eq!(diff_slot.groups[1].kind, ReadingGroupKind::Differs);
    assert_eq!(diff_slot.groups[1].members, vec![RewayahId::Shubah]);

    let identical = reader
        .read_word_readings(VerseKey { surah: 1, ayah: 2 }, 1)
        .expect("query identical slot");
    assert!(identical.is_none());

    // Validation guards: invalid page & position 0
    assert!(
        reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 0)
            .is_err()
    );
    assert!(
        reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 605)
            .is_err()
    );
    assert!(
        reader
            .read_word_readings(VerseKey { surah: 1, ayah: 1 }, 0)
            .is_err()
    );
    assert!(MushafReader::open_assets_dir("/nonexistent/mushaf/path").is_err());
}

#[test]
fn real_assets_integration_all_scripts_and_rewayat() {
    let assets_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf");
    if !assets_dir.is_dir() {
        // Skip gracefully in CI environments without linked binary assets.
        return;
    }

    let reader = MushafReader::open_assets_dir(&assets_dir).expect("open real mushaf assets");

    // 1. Madani 1421H (604 pages) — p.1 (Al-Fatiha), p.2 (Al-Baqara), p.604 (An-Nas)
    let p1 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
        .expect("Madani1421 p.1");
    assert_eq!(p1.juz_number, Some(1));
    assert_eq!(p1.hizb_number, Some(1));
    assert_eq!(p1.lines.len(), 8);
    assert_eq!(p1.lines[0].line_type, MushafLineType::SurahName);
    assert_eq!(p1.lines[0].surah_number, Some(1));

    let p604 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 604)
        .expect("Madani1421 p.604");
    assert_eq!(p604.juz_number, Some(30));
    assert_eq!(p604.hizb_number, Some(60));
    let p604_labels = page_header_labels(&p604);
    assert_eq!(p604_labels.surah_header_banners, vec![112, 113, 114]);

    // 2. Madani 1441H via qcf-pages.json + Digital Khatt Hafs words
    let p1_1441 = reader
        .load_page(MushafScript::Madani1441, RewayahId::Hafs, 1)
        .expect("Madani1441 p.1");
    assert_eq!(p1_1441.script, MushafScript::Madani1441);
    assert_eq!(p1_1441.lines.len(), 8);
    assert_eq!(p1_1441.lines[1].words[0].text, "بِسْمِ");

    // 3. Madani 1405H
    let p2_1405 = reader
        .load_page(MushafScript::Madani1405, RewayahId::Hafs, 2)
        .expect("Madani1405 p.2");
    assert_eq!(p2_1405.lines[0].line_type, MushafLineType::SurahName);
    assert_eq!(p2_1405.lines[1].line_type, MushafLineType::Basmallah);

    // 4. IndoPak strictly 604-page Digital Khatt layout (page 604 holds 112..114; page 605 rejected)
    let indopak_info = reader
        .layout_info(MushafScript::IndoPak)
        .expect("IndoPak layout info");
    assert_eq!(indopak_info.number_of_pages, 604);
    assert!(
        reader
            .load_page(MushafScript::IndoPak, RewayahId::Hafs, 605)
            .is_err()
    );
    let p604_ip = reader
        .load_page(MushafScript::IndoPak, RewayahId::Hafs, 604)
        .expect("IndoPak p.604");
    assert_eq!(p604_ip.page_number, 604);
    assert_eq!(p604_ip.juz_number, Some(30));
    let p604_labels = page_header_labels(&p604_ip);
    assert_eq!(p604_labels.surah_header_banners, vec![112, 113, 114]);

    // 5. QCF V2 layout + Digital Khatt words
    let qcf_p1 = reader
        .load_page(MushafScript::QcfV2, RewayahId::Hafs, 1)
        .expect("QcfV2 p.1");
    assert_eq!(qcf_p1.lines.len(), 8);
    assert_eq!(qcf_p1.lines[1].words.len(), 5);
    assert!(qcf_p1.lines[1].words[4].is_ayah_end);

    // @ai-start
    // Word text is Arabic, never the page-font glyph codes of qpc-quran-script.db, and the
    // lines are the 1441H print's: an-Nisa's title opens page 77 instead of closing page 76.
    assert_eq!(qcf_p1.lines[1].words[0].text, "بِسْمِ");
    for page_number in 1..=604 {
        let page = reader
            .load_page(MushafScript::QcfV2, RewayahId::Hafs, page_number)
            .expect("QcfV2 page");
        for word in page.lines.iter().flat_map(|l| &l.words) {
            assert!(
                !word
                    .text
                    .chars()
                    .any(|c| ('\u{E000}'..='\u{FDFF}').contains(&c)),
                "glyph codes in {} on page {page_number}",
                word.location
            );
        }
    }
    let qcf_p77 = reader
        .load_page(MushafScript::QcfV2, RewayahId::Hafs, 77)
        .expect("QcfV2 p.77");
    assert_eq!(qcf_p77.lines[0].line_type, MushafLineType::SurahName);
    assert_eq!(qcf_p77.lines[0].surah_number, Some(4));
    // @ai-end

    // @ai-start
    // The page tables hold for every script's layout, and the labels follow them.
    for script in [
        MushafScript::Madani1405,
        MushafScript::Madani1421,
        MushafScript::Madani1441,
        MushafScript::QcfV2,
        MushafScript::IndoPak,
    ] {
        for page_number in 1..=604 {
            let page = reader
                .load_page(script, RewayahId::Hafs, page_number)
                .expect("page");
            let last = page
                .lines
                .iter()
                .flat_map(|l| &l.words)
                .next_back()
                .expect("page has words")
                .verse_key;
            let at = format!("{script:?} page {page_number}");
            assert_eq!(page.juz_number, Some(juz_for_verse(last)), "{at}");
            assert_eq!(page.hizb_number, Some(hizb_for_verse(last)), "{at}");
            assert_eq!(
                rub_for_page(page_number),
                bayaan_quran::rub_for_verse(last).ok(),
                "{at}"
            );
            assert_eq!(
                page_header_labels(&page).primary_surah_number,
                Some(last.surah),
                "{at}"
            );
        }
    }
    // @ai-end

    // 6. All 8 Digital Khatt Rewayat load cleanly on page 1
    for rewayah in RewayahId::ALL {
        let page = reader
            .load_page(MushafScript::Madani1421, rewayah, 1)
            .expect("load all 8 rewayat p.1");
        assert_eq!(page.rewayah, rewayah);
        assert!(!page.lines[1].words.is_empty());
    }

    // Warsh suppresses 1:1:5 ayah-end marker (empty string filtered out)
    let warsh_p1 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Warsh, 1)
        .expect("Warsh p.1");
    assert_eq!(warsh_p1.lines[1].words.len(), 4);
    assert!(warsh_p1.lines[1].words.iter().all(|w| !w.text.is_empty()));

    // 7. dk_readings.db real queries
    let readings_info = reader.readings_info().expect("real dk_readings info");
    assert_eq!(readings_info.format, 1);
    assert_eq!(readings_info.rewayat.len(), 8);
    let verse_readings = reader
        .read_verse_readings(VerseKey { surah: 1, ayah: 1 })
        .expect("real 1:1 readings");
    assert_eq!(verse_readings.len(), 4);

    // 8. Verse -> page lookup
    assert_eq!(
        reader
            .page_for_verse(
                MushafScript::Madani1421,
                VerseKey {
                    surah: 2,
                    ayah: 255
                }
            )
            .expect("Ayat al-Kursi page"),
        42
    );
}

#[test]
fn madani_1441_loads_from_staged_bayaan_data_qcf_pages_json() {
    let root =
        std::env::temp_dir().join(format!("bayaan-mushaf-qcf-staged-{}", std::process::id()));
    let _ = fs::remove_dir_all(&root);
    let dk_dir = root.join("databases").join("mushaf").join("digitalkhatt");
    let data_dir = root.join("data");
    fs::create_dir_all(&dk_dir).expect("mkdir dk");
    fs::create_dir_all(&data_dir).expect("mkdir data");

    // Digital Khatt 15-lines DB has only 2 lines on page 1 (to prove Madani1441 does NOT
    // silently fall back to it when data/qcf-pages.json is staged!).
    let layout_conn =
        Connection::open(dk_dir.join("digital-khatt-15-lines.db")).expect("layout db");
    layout_conn
        .execute_batch(
            "CREATE TABLE info (name TEXT, value TEXT);
                 INSERT INTO info VALUES ('name', '1405H fallback');
                 CREATE TABLE pages (
                     page_number INTEGER,
                     line_number INTEGER,
                     line_type TEXT,
                     is_centered INTEGER,
                     first_word_id INTEGER,
                     last_word_id INTEGER,
                     surah_number INTEGER
                 );
                 INSERT INTO pages VALUES (1, 1, 'surah_name', 1, NULL, NULL, 1);
                 INSERT INTO pages VALUES (1, 2, 'ayah', 1, 1, 2, 1);",
        )
        .expect("seed layout");

    let words_conn =
        Connection::open(dk_dir.join(RewayahId::Hafs.words_db_filename())).expect("words db");
    words_conn
        .execute_batch(
            "CREATE TABLE words (
                     id INTEGER PRIMARY KEY,
                     location TEXT,
                     surah INTEGER,
                     ayah INTEGER,
                     word INTEGER,
                     text TEXT
                 );
                 INSERT INTO words VALUES (1, '1:1:1', 1, 1, 1, 'بِسْمِ');
                 INSERT INTO words VALUES (2, '1:1:2', 1, 1, 2, 'ٱللَّهِ');
                 INSERT INTO words VALUES (3, '1:2:1', 1, 2, 1, 'ٱلْحَمْدُ');",
        )
        .expect("seed words");
    drop(layout_conn);
    drop(words_conn);

    // Stage qcf-pages.json ONLY at bayaan_data/data/qcf-pages.json (exact staging script layout)
    // with 3 lines on page 1 and distinct layout name so we can verify 1441H used it!
    fs::write(
        data_dir.join("qcf-pages.json"),
        r#"{
              "format": 2,
              "layout": "KFGQPC V4 layout (1441H print)",
              "pages": [
                {
                  "p": 1,
                  "l": [
                    {"n": 1, "k": "s", "s": 1},
                    {"n": 2, "k": "a", "c": 1, "w": [[1, "1:1:1", "\uFC41"], [2, "1:1:2", "\uFC42"]]},
                    {"n": 3, "k": "a", "c": 1, "w": [[3, "1:2:1", "\uFC43"]]}
                  ]
                }
              ]
            }"#,
    )
    .expect("write qcf-pages.json");

    let mushaf_dir = root.join("databases").join("mushaf");
    let reader = MushafReader::open_assets_dir(&mushaf_dir).expect("open staged mushaf_dir");

    let info_1441 = reader
        .layout_info(MushafScript::Madani1441)
        .expect("1441 info");
    assert_eq!(info_1441.name, "KFGQPC V4 layout (1441H print)");

    let page_1441 = reader
        .load_page(MushafScript::Madani1441, RewayahId::Hafs, 1)
        .expect("1441 p1");
    assert_eq!(page_1441.lines.len(), 3);
    assert_eq!(page_1441.lines[1].words[0].text, "بِسْمِ");
    assert_eq!(page_1441.lines[2].words[0].text, "ٱلْحَمْدُ");

    assert_eq!(
        reader
            .page_line_count(MushafScript::Madani1441, 1)
            .expect("line count"),
        3
    );
    assert_eq!(
        reader
            .page_for_verse(MushafScript::Madani1441, VerseKey { surah: 1, ayah: 2 })
            .expect("page for verse 1:2"),
        1
    );

    // RE-02: QcfV2 must also use staged qcf-pages.json when qpc-mushaf-layout.db is absent
    // (iOS bundle layout), returning accurate Juz/Hizb/layout metadata instead of failing.
    let info_qcf = reader.layout_info(MushafScript::QcfV2).expect("qcfv2 info");
    assert_eq!(info_qcf.name, "KFGQPC V4 layout (1441H print)");
    let page_qcf = reader
        .load_page(MushafScript::QcfV2, RewayahId::Hafs, 1)
        .expect("qcfv2 p1");
    assert_eq!(page_qcf.lines.len(), 3);
    assert_eq!(page_qcf.juz_number, Some(1));
    assert_eq!(
        reader
            .page_line_count(MushafScript::QcfV2, 1)
            .expect("qcfv2 line count"),
        3
    );
    assert_eq!(
        reader
            .page_for_verse(MushafScript::QcfV2, VerseKey { surah: 1, ayah: 2 })
            .expect("qcfv2 page for verse 1:2"),
        1
    );

    let _ = fs::remove_dir_all(&root);
}

#[test]
fn bounded_rewayah_units_cache_enforces_lru_cap_and_clears_cleanly() {
    let mut cache = BoundedRewayahUnitsCache::default();
    assert_eq!(cache.capacity(), REWAYAH_UNITS_CACHE_CAPACITY);

    for surah in 1..=(REWAYAH_UNITS_CACHE_CAPACITY as u16 + 10) {
        let base_id = u32::from(surah) * 2;
        let units = Arc::new(
            RewayahVerseUnits::build(
                RewayahId::Hafs,
                &[
                    VerseUnitSlot {
                        id: base_id,
                        surah,
                        ayah: 1,
                        word: 1,
                        text: "بِسْمِ".to_owned(),
                    },
                    VerseUnitSlot {
                        id: base_id + 1,
                        surah,
                        ayah: 1,
                        word: 2,
                        text: "۝١".to_owned(),
                    },
                ],
                format!("hafs:{surah}"),
            )
            .expect("build unit"),
        );
        cache.insert((RewayahId::Hafs, surah), units);
        assert!(
            cache.len() <= REWAYAH_UNITS_CACHE_CAPACITY,
            "LRU cache must never exceed capacity {REWAYAH_UNITS_CACHE_CAPACITY}"
        );
    }

    assert_eq!(cache.len(), REWAYAH_UNITS_CACHE_CAPACITY);
    assert!(
        cache.get(&(RewayahId::Hafs, 1)).is_none(),
        "oldest surah must have been evicted"
    );
    assert!(
        cache
            .get(&(RewayahId::Hafs, REWAYAH_UNITS_CACHE_CAPACITY as u16 + 10))
            .is_some(),
        "most recently inserted surah must be retained"
    );
    let evicted = cache.clear();
    assert_eq!(evicted, REWAYAH_UNITS_CACHE_CAPACITY);
    assert!(cache.is_empty());
}
