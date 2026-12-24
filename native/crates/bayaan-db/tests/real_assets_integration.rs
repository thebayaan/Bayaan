//! Real-database integration tests exercising Bayaan's production SQLite assets
//! in `assets-linked/` byte-for-byte.
//!
//! Skips gracefully in CI environments where git-ignored `assets-linked/` is absent.

use std::path::{Path, PathBuf};
use std::time::Instant;

use bayaan_db::{
    IrabDb, SearchDb, TimestampsDb, WbwCachedTranslation, WbwDb, WordStudyDb, deflate_raw_utf8,
};
use bayaan_models::{RasmBasis, RasmKind, VerseKey};
use rusqlite::Connection;

fn assets_root() -> Option<PathBuf> {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let workspace_root = manifest.parent()?.parent()?;
    let candidate = workspace_root.join("assets-linked");
    if candidate.exists() {
        Some(candidate)
    } else {
        None
    }
}

fn require_asset(rel: &str) -> Option<PathBuf> {
    let root = assets_root()?;
    let path = root.join(rel);
    if path.exists() { Some(path) } else { None }
}

fn require_dir(rel: &str) -> Option<PathBuf> {
    let root = assets_root()?;
    let path = root.join(rel);
    if path.is_dir() { Some(path) } else { None }
}

#[test]
fn real_quran_search_db_exact_phrase_prefix_and_root() {
    let Some(search_path) = require_asset("db/quran-search-v1.db") else {
        eprintln!("skipping real_quran_search_db: assets-linked/db/quran-search-v1.db absent");
        return;
    };
    let words_path = require_asset("mushaf/digitalkhatt/digital-khatt-v2.db");

    let t_open = Instant::now();
    let db = match words_path {
        Some(ref wp) => SearchDb::open_with_text_db(&search_path, wp).expect("open with text db"),
        None => SearchDb::open(&search_path).expect("open search db"),
    };
    let open_ms = t_open.elapsed().as_secs_f64() * 1000.0;

    let meta = db.meta().expect("read meta");
    assert_eq!(meta.format, "2");
    assert_eq!(meta.normalizer, "3");
    assert!(meta.complete);
    assert_eq!(meta.verses, 6236);
    assert_eq!(meta.words, 77432);
    assert_eq!(db.root_count(), 1642);

    // Exact phrase search: Al-Fatihah 1:2
    let t_phrase = Instant::now();
    let fatihah = db
        .search_text("الحمد لله رب العالمين", 20, 0)
        .expect("phrase search");
    let phrase_us = t_phrase.elapsed().as_micros();
    assert!(!fatihah.is_empty());
    assert_eq!(fatihah[0].verse_key, VerseKey { surah: 1, ayah: 2 });
    assert_eq!(fatihah[0].matches[0].position, 1);
    assert_eq!(fatihah[0].matches[0].length, 4);
    if words_path.is_some() {
        let snippet = fatihah[0].snippet.as_deref().expect("snippet attached");
        assert!(!snippet.is_empty());
        assert!(!snippet.contains('\u{06DD}'));
    }

    // Prefix search: "الرحم"
    let t_prefix = Instant::now();
    let prefix_hits = db.search_prefix("الرحم", 50).expect("prefix search");
    let prefix_us = t_prefix.elapsed().as_micros();
    assert!(!prefix_hits.is_empty());
    assert!(
        prefix_hits
            .iter()
            .any(|h| h.verse_key == VerseKey { surah: 1, ayah: 1 })
    );

    // Run-on phrase across one-word ayah 2:1 -> 2:2 (steady-state phrase timing after snippet load)
    let t_runon = Instant::now();
    let runon = db
        .search_text("الم ذلك الكتاب", 10, 0)
        .expect("run-on phrase");
    let phrase_steady_us = t_runon.elapsed().as_micros();
    assert!(
        runon
            .iter()
            .any(|h| h.verse_key == VerseKey { surah: 2, ayah: 2 })
    );

    // Root search: ر ح م (313 ayahs, 339 words) and ك ت ب (279 ayahs)
    let t_root = Instant::now();
    let rahma = db
        .root_details("root:رحم")
        .expect("root:رحم")
        .expect("root exists");
    let root_us = t_root.elapsed().as_micros();
    assert_eq!(rahma.root.root, "ر ح م");
    assert_eq!(rahma.root.words, 339);
    assert_eq!(rahma.root.ayahs, 313);
    assert_eq!(rahma.hits.len(), 313);
    assert!(!rahma.lemmas.is_empty());

    let spaced_ktb = db.search_text("ك ت ب", 500, 0).expect("spaced root ك ت ب");
    assert_eq!(spaced_ktb.len(), 279);

    eprintln!(
        "[real_quran_search_db] open={open_ms:.2}ms first_phrase_with_snippet_load={phrase_us}us steady_phrase={phrase_steady_us}us prefix={prefix_us}us root={root_us}us"
    );
}

#[test]
fn real_irab_db_words_passages_and_deflate_raw_parity() {
    let Some(irab_path) = require_asset("db/irab-v2.db") else {
        eprintln!("skipping real_irab_db: assets-linked/db/irab-v2.db absent");
        return;
    };

    let t0 = Instant::now();
    let db = IrabDb::open(&irab_path).expect("open real irab-v2.db");
    let open_ms = t0.elapsed().as_secs_f64() * 1000.0;

    assert_eq!(db.interned_text_count(), 13_345);
    let books = db.books();
    assert_eq!(books.len(), 2);
    assert_eq!(books[0].id, 309);
    assert_eq!(books[1].id, 318);

    let k11 = VerseKey::new(1, 1).expect("1:1");
    let words = db.irab_for_verse(k11).expect("irab 1:1");
    assert_eq!(words.len(), 4);
    assert!(words[0].agreed);
    assert!(!words[0].entries.is_empty());
    assert!(words[0].morph.iter().any(|m| m.label == "الجذر"));

    let k2_255 = VerseKey::new(2, 255).expect("2:255");
    let kursi_words = db.irab_for_verse(k2_255).expect("irab 2:255");
    assert_eq!(kursi_words.len(), 50);

    let passages = db.passages_for_verse(k11).expect("passages 1:1");
    assert_eq!(passages.len(), 7); // 4 from book 309 + 3 from book 318
    assert_eq!(passages[0].book_id, 309);
    assert_eq!(passages[4].book_id, 318);
    for p in &passages {
        assert!(!p.text.trim().is_empty());
    }

    // Re-encode the real 1:1 passages into a PR #522 deflate-raw DB and verify byte-for-byte parity!
    let compressed_conn = Connection::open_in_memory().expect("open mem");
    compressed_conn
        .execute_batch(
            "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
             CREATE TABLE texts (id INTEGER PRIMARY KEY, text TEXT NOT NULL);
             CREATE TABLE word_irab (verse_key TEXT, position INTEGER, entries TEXT, agreed INTEGER, morph TEXT, PRIMARY KEY (verse_key, position)) WITHOUT ROWID;
             CREATE TABLE books (id INTEGER PRIMARY KEY, name_ar TEXT NOT NULL, author_ar TEXT NOT NULL);
             CREATE TABLE passages (id INTEGER PRIMARY KEY, book_id INTEGER NOT NULL, part TEXT, page TEXT, text BLOB NOT NULL);
             CREATE TABLE verse_passages (verse_key TEXT NOT NULL, book_id INTEGER NOT NULL, ord INTEGER NOT NULL, passage_id INTEGER NOT NULL, PRIMARY KEY (verse_key, book_id, ord)) WITHOUT ROWID;
             INSERT INTO meta VALUES ('passages_encoding', 'deflate-raw');",
        )
        .expect("create compressed schema");
    for b in &books {
        compressed_conn
            .execute(
                "INSERT INTO books VALUES (?1, ?2, ?3)",
                (i64::from(b.id), &b.name_ar, &b.author_ar),
            )
            .expect("insert book");
    }
    for (ord, p) in passages.iter().enumerate() {
        let blob = deflate_raw_utf8(&p.text).expect("compress real passage");
        compressed_conn
            .execute(
                "INSERT INTO passages VALUES (?1, ?2, ?3, ?4, ?5)",
                (
                    i64::from(p.id),
                    i64::from(p.book_id),
                    p.part.as_deref(),
                    p.page.as_deref(),
                    blob,
                ),
            )
            .expect("insert compressed passage");
        compressed_conn
            .execute(
                "INSERT INTO verse_passages VALUES ('1:1', ?1, ?2, ?3)",
                (i64::from(p.book_id), ord as i64, i64::from(p.id)),
            )
            .expect("insert vp");
    }
    let compressed_db = IrabDb::from_connection(compressed_conn).expect("open compressed irab");
    assert!(compressed_db.is_compressed());
    let roundtrip = compressed_db
        .passages_for_verse(k11)
        .expect("inflate real passages");
    assert_eq!(roundtrip, passages);

    eprintln!(
        "[real_irab_db] open={open_ms:.2}ms passages_1_1={} kursi_words={}",
        passages.len(),
        kursi_words.len()
    );
}

#[test]
fn real_word_study_all_five_databases() {
    let Some(db_dir) = require_dir("db") else {
        eprintln!("skipping real_word_study: assets-linked/db absent");
        return;
    };

    let t0 = Instant::now();
    let ws = WordStudyDb::open_available(&db_dir).expect("open WordStudyDb");
    let open_ms = t0.elapsed().as_secs_f64() * 1000.0;

    assert!(ws.has_gharib());
    assert!(ws.has_rasm());
    assert!(ws.has_matching_ayah());
    assert!(ws.has_mutashabihat());
    assert!(ws.has_themes());

    // Gharib: word-aligned (100:1) + verse-level (12:12)
    let g_sources = ws.gharib_sources().expect("gharib sources");
    assert_eq!(g_sources.len(), 1);
    assert_eq!(g_sources[0].id, 327);

    let g_100 = ws
        .gharib_for_verse(VerseKey::new(100, 1).expect("100:1"))
        .expect("gharib 100:1");
    assert!(!g_100.is_empty());
    assert!(g_100[0].word_from.is_some());
    assert!(!g_100[0].gloss.is_empty());

    let g_12_12 = ws
        .gharib_for_verse(VerseKey::new(12, 12).expect("12:12"))
        .expect("gharib 12:12");
    assert!(g_12_12.iter().any(|e| e.word_from.is_none()));

    // Rasm: 100:1 has Hadhf of alif, 10:94 hides unconfirmed ("u") note
    let r_100 = ws
        .rasm_for_verse(VerseKey::new(100, 1).expect("100:1"))
        .expect("rasm 100:1");
    assert_eq!(r_100.len(), 2);
    assert!(r_100.iter().all(|n| n.kind == RasmKind::Hadhf));

    let k10_94 = VerseKey::new(10, 94).expect("10:94");
    let r_shown = ws.rasm_for_verse(k10_94).expect("rasm 10:94 shown");
    let r_all = ws
        .rasm_for_verse_filtered(k10_94, false)
        .expect("rasm 10:94 all");
    assert!(r_all.len() > r_shown.len());
    assert!(r_shown.iter().all(|n| n.basis != RasmBasis::Unconfirmed));

    // Matching-ayah + Mutashabihat
    let sim_1_1 = ws
        .similar_verses_for_verse(VerseKey::new(1, 1).expect("1:1"))
        .expect("similar 1:1");
    assert!(!sim_1_1.is_empty());
    assert!(sim_1_1[0].matches.iter().any(|m| m.matched_verse_key
        == VerseKey {
            surah: 27,
            ayah: 30
        }));

    let muta_2_23 = ws
        .mutashabihat_for_verse(VerseKey::new(2, 23).expect("2:23"))
        .expect("mutashabihat 2:23");
    assert!(muta_2_23.iter().any(|g| g.phrase_id == Some(50)));

    // Ayah-themes: Ayat al-Kursi (2:255) & An-Nas (114:4) via global-index auto-detection
    let t_kursi = ws
        .themes_for_verse(VerseKey::new(2, 255).expect("2:255"))
        .expect("themes 2:255");
    assert!(t_kursi.iter().any(|t| t.theme.contains("Ayat-al-Kursi")));

    let t_nas = ws
        .themes_for_verse(VerseKey::new(114, 4).expect("114:4"))
        .expect("themes 114:4");
    assert_eq!(t_nas.len(), 1);
    assert_eq!(t_nas[0].ayah_from, 1);
    assert_eq!(t_nas[0].ayah_to, 6);

    eprintln!("[real_word_study] open={open_ms:.2}ms all 5 DBs verified");
}

#[test]
fn real_wbw_en_db_fixes_and_overlay() {
    let Some(wbw_path) = require_asset("wbw/wbw-en.db") else {
        eprintln!("skipping real_wbw_en_db: assets-linked/wbw/wbw-en.db absent");
        return;
    };

    let db = WbwDb::open(&wbw_path, None).expect("open real wbw-en.db");

    // 1:1 has 4 words
    let k11 = VerseKey::new(1, 1).expect("1:1");
    let w11 = db.words_for_verse(k11).expect("wbw 1:1");
    assert_eq!(w11.len(), 4);
    assert_eq!(w11[0].translation, "In (the) name");
    assert_eq!(
        w11[0].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/001_001_001.mp3")
    );

    // Real wbw-en.db 2:2 stop-mark verification: DB column has 006/008/009 for positions 5/6/7,
    // Rust MUST construct word-only 005/006/007 strictly from 1-based position.
    let w22 = db
        .words_for_verse(VerseKey::new(2, 2).expect("2:2"))
        .expect("wbw 2:2");
    assert_eq!(w22.len(), 7);
    assert_eq!(
        w22[4].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/002_002_005.mp3")
    );
    assert_eq!(
        w22[5].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/002_002_006.mp3")
    );
    assert_eq!(
        w22[6].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/002_002_007.mp3")
    );

    // Verify all 3 upstream U+FFFD transliteration patches on the real DB!
    let fix1 = db
        .word_at(VerseKey::new(2, 57).expect("2:57"), 10, None)
        .expect("2:57:10")
        .expect("exists");
    assert_eq!(fix1.transliteration.as_deref(), Some("ṭayyibāti"));

    let fix2 = db
        .word_at(VerseKey::new(5, 2).expect("5:2"), 20, None)
        .expect("5:2:20")
        .expect("exists");
    assert_eq!(fix2.transliteration.as_deref(), Some("faḍlan"));

    let fix3 = db
        .word_at(VerseKey::new(24, 18).expect("24:18"), 6, None)
        .expect("24:18:6")
        .expect("exists");
    assert_eq!(fix3.transliteration.as_deref(), Some("ʿalīmun"));

    // Overlay an in-memory French cache on top of real wbw-en.db
    let fr_cache = Connection::open_in_memory().expect("fr mem");
    db.attach_cache_connection("fr", fr_cache)
        .expect("attach fr");
    db.cache_chapter_translations(
        "fr",
        1,
        &[
            WbwCachedTranslation {
                verse_key: k11,
                position: 1,
                translation: "Au nom".to_owned(),
            },
            WbwCachedTranslation {
                verse_key: k11,
                position: 2,
                translation: "d'Allah".to_owned(),
            },
        ],
        1_700_000_000_000,
    )
    .expect("cache fr");

    let fr_words = db.words_for_verse_in_lang(k11, "fr").expect("fr 1:1");
    assert_eq!(fr_words[0].translation, "Au nom");
    assert_eq!(fr_words[1].translation, "d'Allah");
    assert_eq!(fr_words[2].translation, "the Most Gracious"); // fallback preserved
    assert_eq!(
        fr_words[0].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/001_001_001.mp3")
    );
}

#[test]
fn real_timestamps_db_120hz_binary_search_and_edge_reciters() {
    let Some(ts_path) = require_asset("db/timestamps.db") else {
        eprintln!("skipping real_timestamps_db: assets-linked/db/timestamps.db absent");
        return;
    };

    let t0 = Instant::now();
    let db = TimestampsDb::open(&ts_path).expect("open real timestamps.db");
    let open_ms = t0.elapsed().as_secs_f64() * 1000.0;

    let reciters = db.list_reciters();
    assert_eq!(reciters.len(), 43);

    // Abdul Baset Mujawwad — Surah 1 (7 ayahs)
    let fatihah = db
        .verse_timings("abdul_baset-mujawwad", 1)
        .expect("surah 1 timings");
    assert_eq!(fatihah.len(), 7);
    assert_eq!(fatihah[0].timestamp_from_ms, 0);
    assert_eq!(fatihah[0].timestamp_to_ms, 6300);

    assert_eq!(
        db.verse_at_position_ms("abdul_baset-mujawwad", 1, 0)
            .expect("0ms")
            .expect("1:1")
            .verse_key,
        VerseKey { surah: 1, ayah: 1 }
    );
    assert_eq!(
        db.verse_at_position_ms("abdul_baset-mujawwad", 1, 6300)
            .expect("6300ms")
            .expect("1:2")
            .verse_key,
        VerseKey { surah: 1, ayah: 2 }
    );
    assert_eq!(
        db.verse_at_position_ms("abdul_baset-mujawwad", 1, 53400)
            .expect("53400ms")
            .expect("1:7")
            .verse_key,
        VerseKey { surah: 1, ayah: 7 }
    );

    // Seek Ayat al-Kursi (2:255)
    let kursi = db
        .position_for_verse(
            "abdul_baset-mujawwad",
            VerseKey::new(2, 255).expect("2:255"),
        )
        .expect("seek 2:255")
        .expect("exists");
    assert!(kursi.timestamp_to_ms > kursi.timestamp_from_ms);

    // 10,000 simulated 120 Hz follow-along queries on Al-Baqarah (286 ayahs)
    let t_bench = Instant::now();
    for step in 0u64..10_000 {
        let pos = step * 500;
        let _ = db
            .verse_at_position_ms("abdul_baset-mujawwad", 2, pos)
            .expect("120Hz lookup");
    }
    let bench_ms = t_bench.elapsed().as_secs_f64() * 1000.0;
    let avg_ns = (t_bench.elapsed().as_nanos() as f64) / 10_000.0;

    // Verify reciters with upstream negative timestamps load cleanly with zero error
    let neg_from = db
        .verse_timings("907464eb-bd2f-406d-be4c-bfde74bba3a9", 30)
        .expect("surah 30 negative timestamp_from");
    assert!(!neg_from.is_empty());
    assert_eq!(neg_from[0].timestamp_from_ms, 0);

    let neg_dur = db
        .verse_timings("7603c062-b103-4959-b4d1-dfc2fd437ae9", 2)
        .expect("surah 2 negative duration_ms");
    assert_eq!(neg_dur.len(), 286);

    // Sanity check path helper wasn't dead
    assert!(Path::new(&ts_path).exists());

    eprintln!(
        "[real_timestamps_db] open={open_ms:.2}ms 10k_baqarah_lookups={bench_ms:.2}ms ({avg_ns:.0}ns/lookup)"
    );
}

// @ai-start
/// The 55 words that `wbw-en.db` holds with U+FFFD come from the mushaf's own words, and every
/// other word keeps its stored text.
#[test]
fn real_wbw_damaged_arabic_words_come_from_the_mushaf() {
    let (Some(wbw_path), Some(mushaf_path)) = (
        require_asset("wbw/wbw-en.db"),
        require_asset("mushaf/digitalkhatt/digital-khatt-v2.db"),
    ) else {
        eprintln!("skipping: wbw-en.db or digital-khatt-v2.db absent");
        return;
    };
    let raw = rusqlite::Connection::open_with_flags(
        &wbw_path,
        rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY,
    )
    .expect("raw wbw");
    let mushaf = rusqlite::Connection::open_with_flags(
        &mushaf_path,
        rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY,
    )
    .expect("raw mushaf");
    let db = WbwDb::open(&wbw_path, Some(&mushaf_path)).expect("open");
    let without_mushaf = WbwDb::open(&wbw_path, None).expect("open");

    // Bare letters. The two sources encode a hamza seat differently (one code point, or the seat
    // and a combining hamza), so a seat counts as its plain letter.
    let letters = |text: &str| -> Vec<char> {
        text.chars()
            .filter_map(|c| match c {
                '\u{0622}' | '\u{0623}' | '\u{0625}' | '\u{0671}' => Some('\u{0627}'),
                '\u{0624}' => Some('\u{0648}'),
                '\u{0626}' | '\u{0649}' => Some('\u{064A}'),
                '\u{0627}'..='\u{063A}' | '\u{0641}'..='\u{064A}' | '\u{FFFD}' => Some(c),
                _ => None,
            })
            .collect()
    };
    let mut damaged = 0;
    let mut stmt = raw
        .prepare("SELECT verse_key, position, text_uthmani FROM words")
        .expect("prepare");
    let rows: Vec<(String, u16, String)> = stmt
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
        .expect("query")
        .collect::<Result<_, _>>()
        .expect("rows");
    let mut current: Option<(String, Vec<bayaan_models::WbwWord>)> = None;
    for (key, position, stored) in rows {
        let verse = VerseKey::parse(&key).expect("key");
        if current.as_ref().is_none_or(|(k, _)| *k != key) {
            current = Some((key.clone(), db.words_for_verse(verse).expect("words")));
        }
        let word = current
            .as_ref()
            .and_then(|(_, words)| words.iter().find(|w| w.position == position))
            .expect("word");
        let shown = word.text_uthmani.as_deref().expect("every word has text");
        assert!(!shown.contains('\u{FFFD}'), "{key}:{position}");
        if let Some(indopak) = word.text_indopak.as_deref() {
            assert!(!indopak.contains('\u{FFFD}'), "{key}:{position}");
        }
        if !stored.contains('\u{FFFD}') {
            assert_eq!(shown, stored, "{key}:{position}");
            continue;
        }
        damaged += 1;
        let slot: String = mushaf
            .query_row(
                "SELECT text FROM words WHERE location = ?1",
                [format!("{key}:{position}")],
                |r| r.get(0),
            )
            .expect("slot");
        assert_eq!(shown, slot, "{key}:{position}");
        // The letters that survived in wbw-en.db before the damage are the slot's first letters.
        let before: Vec<char> = letters(&stored)
            .into_iter()
            .take_while(|c| *c != '\u{FFFD}')
            .collect();
        assert!(
            letters(&slot).starts_with(&before),
            "{key}:{position} is another word"
        );
        assert_eq!(
            without_mushaf
                .word_at(verse, position, None)
                .expect("word_at")
                .expect("exists")
                .text_uthmani,
            None,
            "{key}:{position} must not show damaged text"
        );
    }
    assert_eq!(damaged, 55);
}
// @ai-end
