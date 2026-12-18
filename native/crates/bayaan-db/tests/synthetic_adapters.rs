//! Synthetic CI-safe integration tests covering every `bayaan-db` adapter with zero external assets.

use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::{
    AyahTiming, DownloadedSurah, FavoriteReciter, IrabDb, PASSAGES_ENCODING_DEFLATE_RAW,
    QuranPosting, ReadingProgress, SearchDb, TimestampsDb, USER_DB_SCHEMA_VERSION, UserDb,
    UserPlaylist, UserPlaylistItem, WbwCachedTranslation, WbwDb, WordStudyConnections, WordStudyDb,
    WordStudyPaths, decode_postings, deflate_raw_utf8, encode_postings, find_timing_at_position,
    pack_posting, parse_quran_com_chapter_json, unpack_posting,
};
use bayaan_models::{
    BayaanError, Bookmark, IrabEntryKind, RasmBasis, RasmKind, RewayahId, SearchMatchSpan,
    SearchQuery, SearchQueryKind, VerseHighlight, VerseKey, VerseNote, WordRange,
};
use rusqlite::Connection;

static TEMP_COUNTER: AtomicU64 = AtomicU64::new(0);

fn unique_temp_db(tag: &str) -> PathBuf {
    let n = TEMP_COUNTER.fetch_add(1, Ordering::Relaxed);
    let pid = std::process::id();
    std::env::temp_dir().join(format!("bayaan_db_test_{tag}_{pid}_{n}.db"))
}

fn cleanup_sqlite_files(path: &PathBuf) {
    let _ = std::fs::remove_file(path);
    let _ = std::fs::remove_file(format!("{}-wal", path.display()));
    let _ = std::fs::remove_file(format!("{}-shm", path.display()));
}

// ── SearchDb Synthetic Tests ────────────────────────────────────────────────

#[test]
fn postings_pack_unpack_and_base36_delta_round_trip() {
    let p1 = QuranPosting {
        verse_index: 0,
        position: 1,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    };
    let p2 = QuranPosting {
        verse_index: 7,
        position: 2,
        tier: 2,
        has_hamza: true,
        rasm_only: false,
    };
    let p3 = QuranPosting {
        verse_index: 6235,
        position: 6,
        tier: 1,
        has_hamza: false,
        rasm_only: true,
    };

    let c1 = pack_posting(p1).expect("pack p1");
    let c2 = pack_posting(p2).expect("pack p2");
    let c3 = pack_posting(p3).expect("pack p3");

    assert_eq!(unpack_posting(c1).expect("unpack c1"), p1);
    assert_eq!(unpack_posting(c2).expect("unpack c2"), p2);
    assert_eq!(unpack_posting(c3).expect("unpack c3"), p3);

    let encoded = encode_postings(&[c1, c2, c3]).expect("encode postings");
    let decoded = decode_postings(&encoded).expect("decode postings");
    assert_eq!(decoded, vec![c1, c2, c3]);

    // Empty postings
    assert_eq!(encode_postings(&[]).expect("encode empty"), "");
    assert!(decode_postings("").expect("decode empty").is_empty());

    // Error handling: non-ascending, invalid base36, tier 0
    assert!(encode_postings(&[c2, c1]).is_err());
    assert!(decode_postings("abc,INVALID!").is_err());
    assert!(unpack_posting(32).is_err()); // tier 0
}

fn build_synthetic_search_db() -> SearchDb {
    let conn = Connection::open_in_memory().expect("open search mem db");
    conn.execute_batch(
        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
         CREATE TABLE forms (form TEXT PRIMARY KEY, postings TEXT NOT NULL, whole INTEGER NOT NULL) WITHOUT ROWID;
         CREATE TABLE roots (id INTEGER PRIMARY KEY, root TEXT NOT NULL UNIQUE, words INTEGER NOT NULL, ayahs INTEGER NOT NULL);
         CREATE TABLE lemmas (id INTEGER PRIMARY KEY, root_id INTEGER NOT NULL, lemma TEXT, words INTEGER NOT NULL, ayahs INTEGER NOT NULL, postings TEXT NOT NULL);",
    )
    .expect("create search schema");

    conn.execute_batch(
        "INSERT INTO meta VALUES ('format','2'),('normalizer','3'),('complete','1'),('verses','6236'),('words','10'),('forms','6'),('roots','1'),('lemmas','2');",
    )
    .expect("seed meta");

    // 1:1 (verse_index=0): بسم(1) الله(2) الرحمن(3) الرحيم(4)
    // 2:1 (verse_index=7): الم(1) [one-word ayah]
    // 2:2 (verse_index=8): ذلك(1) الكتاب(2) ...
    // 2:3 (verse_index=9): الم(1, has_hamza=true -> ألم)
    let p_bism = pack_posting(QuranPosting {
        verse_index: 0,
        position: 1,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("p_bism");
    let p_allah = pack_posting(QuranPosting {
        verse_index: 0,
        position: 2,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("p_allah");
    let p_rahman = pack_posting(QuranPosting {
        verse_index: 0,
        position: 3,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("p_rahman");
    let p_rahim = pack_posting(QuranPosting {
        verse_index: 0,
        position: 4,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("p_rahim");
    let p_alm_open = pack_posting(QuranPosting {
        verse_index: 7,
        position: 1,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("p_alm_open");
    let p_dhalika = pack_posting(QuranPosting {
        verse_index: 8,
        position: 1,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("p_dhalika");
    let p_kitab = pack_posting(QuranPosting {
        verse_index: 8,
        position: 2,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("p_kitab");
    let p_alam_hamza = pack_posting(QuranPosting {
        verse_index: 9,
        position: 1,
        tier: 3,
        has_hamza: true,
        rasm_only: false,
    })
    .expect("p_alam_hamza");
    let p_whole_only = pack_posting(QuranPosting {
        verse_index: 9,
        position: 2,
        tier: 3,
        has_hamza: false,
        rasm_only: true,
    })
    .expect("p_whole_only");

    let insert_form = |form: &str, codes: &[u32], whole: i64| {
        let enc = encode_postings(codes).expect("encode");
        conn.execute(
            "INSERT INTO forms (form, postings, whole) VALUES (?1, ?2, ?3)",
            (form, enc, whole),
        )
        .expect("insert form");
    };

    insert_form("بسم", &[p_bism], 0);
    insert_form("الله", &[p_allah], 0);
    insert_form("الرحمن", &[p_rahman], 0);
    insert_form("الرحيم", &[p_rahim], 0);
    insert_form("الرحمه", &[p_whole_only], 1); // whole=1 must NOT match prefix!
    insert_form("الم", &[p_alm_open, p_alam_hamza], 0);
    insert_form("ذلك", &[p_dhalika], 0);
    insert_form("الكتاب", &[p_kitab], 0);

    conn.execute(
        "INSERT INTO roots (id, root, words, ayahs) VALUES (1, 'ر ح م', 2, 1)",
        [],
    )
    .expect("insert root");
    conn.execute(
        "INSERT INTO lemmas (id, root_id, lemma, words, ayahs, postings) VALUES (10, 1, 'رَحْمَٰن', 1, 1, ?1)",
        [encode_postings(&[p_rahman]).expect("enc")],
    )
    .expect("insert lemma 1");
    conn.execute(
        "INSERT INTO lemmas (id, root_id, lemma, words, ayahs, postings) VALUES (11, 1, 'رَحِيم', 1, 1, ?1)",
        [encode_postings(&[p_rahim]).expect("enc")],
    )
    .expect("insert lemma 2");

    // Synthetic words DB for snippet testing
    let words_conn = Connection::open_in_memory().expect("open words mem db");
    words_conn
        .execute_batch(
            "CREATE TABLE words (id INTEGER PRIMARY KEY, location TEXT, surah INTEGER, ayah INTEGER, word INTEGER, text TEXT);
             INSERT INTO words VALUES (1,'1:1:1',1,1,1,'بِسْمِ'),(2,'1:1:2',1,1,2,'ٱللَّهِ'),(3,'1:1:3',1,1,3,'ٱلرَّحْمَٰنِ'),(4,'1:1:4',1,1,4,'ٱلرَّحِيمِ'),(5,'1:1:5',1,1,5,'۝١');
             INSERT INTO words VALUES (6,'2:2:1',2,2,1,'ذَٰلِكَ'),(7,'2:2:2',2,2,2,'ٱلْكِتَٰبُ');",
        )
        .expect("seed words");

    SearchDb::from_connections(conn, Some(words_conn)).expect("build SearchDb")
}

#[test]
fn search_db_exact_phrase_prefix_runon_hamza_and_root() {
    let db = build_synthetic_search_db();

    let meta = db.meta().expect("meta");
    assert_eq!(meta.format, "2");
    assert_eq!(meta.normalizer, "3");
    assert!(meta.complete);
    assert_eq!(db.root_count(), 1);

    // Exact phrase with diacritics & snippet verification (ayah marker stripped)
    let phrase_hits = db.search_text("بِسْمِ اللهِ الرَّحْمَنِ", 10, 0).expect("phrase");
    assert_eq!(phrase_hits.len(), 1);
    assert_eq!(phrase_hits[0].verse_key, VerseKey { surah: 1, ayah: 1 });
    assert_eq!(
        phrase_hits[0].matches,
        vec![SearchMatchSpan {
            position: 1,
            length: 3
        }]
    );
    assert_eq!(
        phrase_hits[0].snippet.as_deref(),
        Some("بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ")
    );

    // Prefix search: "الرح" matches "الرحمن" & "الرحيم", skips "الرحمه" (whole=1)
    let prefix_hits = db.search_prefix("الرح", 10).expect("prefix");
    assert_eq!(prefix_hits.len(), 1);
    assert_eq!(prefix_hits[0].verse_key, VerseKey { surah: 1, ayah: 1 });
    assert_eq!(prefix_hits[0].matches.len(), 2);

    // Hamza filtering: opening `ا ل م` matches 2:1 (no hamza), NOT 2:3 (has_hamza=true)
    let opening_hits = db.search_text("ا ل م", 10, 0).expect("opening");
    assert_eq!(opening_hits.len(), 1);
    assert_eq!(opening_hits[0].verse_key, VerseKey { surah: 2, ayah: 1 });

    // Typed with hamza: `ألم` matches 2:3 (has_hamza=true), NOT 2:1
    let hamza_hits = db.search_text("ألم", 10, 0).expect("hamza");
    assert_eq!(hamza_hits.len(), 1);
    assert_eq!(hamza_hits[0].verse_key, VerseKey { surah: 2, ayah: 3 });

    // Run-on from one-word ayah 2:1 (`الم`) into 2:2 (`ذلك الكتاب`)
    let runon_hits = db.search_text("الم ذلك الكتاب", 10, 0).expect("runon");
    assert_eq!(runon_hits.len(), 1);
    assert_eq!(runon_hits[0].verse_key, VerseKey { surah: 2, ayah: 2 });
    assert_eq!(
        runon_hits[0].matches,
        vec![SearchMatchSpan {
            position: 1,
            length: 2
        }]
    );

    // All-words proximity fallback (words in same verse but non-consecutive: بسم + الرحيم)
    let fallback_hits = db.search_text("بسم الرحيم", 10, 0).expect("allWords");
    assert_eq!(fallback_hits.len(), 1);
    assert_eq!(fallback_hits[0].verse_key, VerseKey { surah: 1, ayah: 1 });
    assert_eq!(fallback_hits[0].matches.len(), 2);

    // Root search: explicit prefix and spaced letters
    let root_hits = db.search_text("root:رحم", 10, 0).expect("root prefix");
    assert_eq!(root_hits.len(), 1);
    assert_eq!(root_hits[0].matches.len(), 2);

    let spaced_root_hits = db.search_text("ر ح م", 10, 0).expect("spaced root");
    assert_eq!(spaced_root_hits.len(), 1);

    // Lemma-filtered root search
    let lemma_res = db.search_root_by_id(1, Some(10)).expect("lemma 10");
    assert_eq!(lemma_res.lemmas.len(), 2);
    assert_eq!(lemma_res.hits.len(), 1);
    assert_eq!(
        lemma_res.hits[0].matches,
        vec![SearchMatchSpan {
            position: 3,
            length: 1
        }]
    );

    // Structured SearchQuery dispatch (SurahRef)
    let ref_hits = db
        .search(&SearchQuery {
            raw: "1:1".to_owned(),
            normalized: "1:1".to_owned(),
            kind: SearchQueryKind::SurahRef,
            limit: 10,
            offset: 0,
        })
        .expect("surah ref");
    assert_eq!(ref_hits.len(), 1);
    assert_eq!(ref_hits[0].verse_key, VerseKey { surah: 1, ayah: 1 });
    assert!(ref_hits[0].snippet.is_some());

    // Cache eviction clears both exact_cache and prefix_cache
    assert!(db.cached_postings_count() > 0);
    let (evicted, freed_bytes) = db.clear_caches();
    assert!(evicted > 0);
    assert!(freed_bytes > 0);
    assert_eq!(db.cached_postings_count(), 0);
    // Subsequent searches still succeed after eviction
    assert_eq!(
        db.search_text("بِسْمِ اللهِ الرَّحْمَنِ", 10, 0)
            .expect("post-eviction search")
            .len(),
        1
    );
}

// ── IrabDb Synthetic Tests (Plain UTF-8 AND PR #522 deflate-raw) ────────────

fn create_synthetic_irab_db(compressed: bool) -> IrabDb {
    let conn = Connection::open_in_memory().expect("open irab mem");
    let passages_col_type = if compressed { "BLOB" } else { "TEXT" };
    let vp_pk = if compressed {
        "(verse_key, book_id, ord)"
    } else {
        "(book_id, verse_key, ord)"
    };
    let ddl = format!(
        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
         CREATE TABLE texts (id INTEGER PRIMARY KEY, text TEXT NOT NULL);
         CREATE TABLE word_irab (
             verse_key TEXT NOT NULL,
             position INTEGER NOT NULL,
             entries TEXT NOT NULL,
             agreed INTEGER NOT NULL,
             morph TEXT NOT NULL,
             PRIMARY KEY (verse_key, position)
         ) WITHOUT ROWID;
         CREATE TABLE books (id INTEGER PRIMARY KEY, name_ar TEXT NOT NULL, author_ar TEXT NOT NULL);
         CREATE TABLE passages (id INTEGER PRIMARY KEY, book_id INTEGER NOT NULL, part TEXT, page TEXT, text {passages_col_type} NOT NULL);
         CREATE TABLE verse_passages (
             verse_key TEXT NOT NULL,
             book_id INTEGER NOT NULL,
             ord INTEGER NOT NULL,
             passage_id INTEGER NOT NULL,
             PRIMARY KEY {vp_pk}
         ) WITHOUT ROWID;"
    );
    conn.execute_batch(&ddl).expect("create irab schema");

    if compressed {
        conn.execute(
            "INSERT INTO meta (key, value) VALUES ('passages_encoding', ?1)",
            [PASSAGES_ENCODING_DEFLATE_RAW],
        )
        .expect("insert encoding meta");
    }

    conn.execute_batch(
        "INSERT INTO texts VALUES (0,''),(1,'الباء'),(2,'حرف جر'),(3,'اسم مجرور'),(4,'الجذر'),(5,'س م و'),(6,'جملة');
         INSERT INTO word_irab VALUES ('1:1', 1, '[[\"p\",1,2],[\"s\",0,3],[\"h\",6,3,\"1:1:1\",\"1:1:2\"]]', 1, '[[4,5]]');
         INSERT INTO books VALUES (309, 'التبيان في إعراب القرآن', 'العكبري'), (318, 'إعراب القرآن', 'النحاس');",
    )
    .expect("seed irab rows");

    let text_309_0 = "قوله تعالى بسم الله الرحمن الرحيم — الجزء الأول";
    let text_309_1 = "تتمة إعراب البسملة عند العكبري";
    let text_318_0 = "إعراب البسملة عند أبي جعفر النحاس";

    if compressed {
        let b1 = deflate_raw_utf8(text_309_0).expect("deflate 1");
        let b2 = deflate_raw_utf8(text_309_1).expect("deflate 2");
        let b3 = deflate_raw_utf8(text_318_0).expect("deflate 3");
        conn.execute(
            "INSERT INTO passages (id, book_id, part, page, text) VALUES (10, 309, '1', '5', ?1)",
            [b1],
        )
        .expect("insert blob 1");
        conn.execute(
            "INSERT INTO passages (id, book_id, part, page, text) VALUES (11, 309, '1', '6', ?1)",
            [b2],
        )
        .expect("insert blob 2");
        conn.execute(
            "INSERT INTO passages (id, book_id, part, page, text) VALUES (20, 318, '1', '12', ?1)",
            [b3],
        )
        .expect("insert blob 3");
    } else {
        conn.execute(
            "INSERT INTO passages (id, book_id, part, page, text) VALUES (10, 309, '1', '5', ?1)",
            [text_309_0],
        )
        .expect("insert text 1");
        conn.execute(
            "INSERT INTO passages (id, book_id, part, page, text) VALUES (11, 309, '1', '6', ?1)",
            [text_309_1],
        )
        .expect("insert text 2");
        conn.execute(
            "INSERT INTO passages (id, book_id, part, page, text) VALUES (20, 318, '1', '12', ?1)",
            [text_318_0],
        )
        .expect("insert text 3");
    }

    conn.execute_batch(
        "INSERT INTO verse_passages (verse_key, book_id, ord, passage_id) VALUES
            ('1:1', 318, 0, 20),
            ('1:1', 309, 1, 11),
            ('1:1', 309, 0, 10);",
    )
    .expect("seed verse_passages");

    IrabDb::from_connection(conn).expect("IrabDb::from_connection")
}

#[test]
fn irab_db_supports_both_uncompressed_and_deflate_raw_passages() {
    for compressed in [false, true] {
        let db = create_synthetic_irab_db(compressed);
        assert_eq!(db.is_compressed(), compressed);
        assert_eq!(db.books().len(), 2);

        let k11 = VerseKey::new(1, 1).expect("1:1");
        let words = db.irab_for_verse(k11).expect("irab_for_verse");
        assert_eq!(words.len(), 1);
        assert!(words[0].agreed);
        assert_eq!(words[0].entries.len(), 3);
        assert_eq!(words[0].entries[0].kind, IrabEntryKind::Prefix);
        assert_eq!(words[0].entries[0].label, "الباء");
        assert_eq!(words[0].entries[2].kind, IrabEntryKind::Phrase);
        assert_eq!(words[0].entries[2].span_from.as_deref(), Some("1:1:1"));
        assert_eq!(words[0].entries[2].span_to.as_deref(), Some("1:1:2"));
        assert_eq!(words[0].morph.len(), 1);
        assert_eq!(words[0].morph[0].label, "الجذر");
        assert_eq!(words[0].morph[0].value, "س م و");

        // Passages strictly ordered by (book_id, ord)
        let passages = db.passages_for_verse(k11).expect("passages");
        assert_eq!(passages.len(), 3);
        assert_eq!(passages[0].id, 10);
        assert_eq!(passages[0].book_id, 309);
        assert_eq!(
            passages[0].text,
            "قوله تعالى بسم الله الرحمن الرحيم — الجزء الأول"
        );
        assert_eq!(passages[1].id, 11);
        assert_eq!(passages[2].id, 20);
        assert_eq!(passages[2].book_id, 318);

        let single = db.passage_by_id(20).expect("by id").expect("exists");
        assert_eq!(single.text, "إعراب البسملة عند أبي جعفر النحاس");
    }
}

#[test]
fn irab_db_reports_decompression_error_on_corrupt_blob() {
    let conn = Connection::open_in_memory().expect("open mem");
    conn.execute_batch(
        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
         CREATE TABLE texts (id INTEGER PRIMARY KEY, text TEXT NOT NULL);
         CREATE TABLE word_irab (verse_key TEXT, position INTEGER, entries TEXT, agreed INTEGER, morph TEXT, PRIMARY KEY (verse_key, position)) WITHOUT ROWID;
         CREATE TABLE books (id INTEGER PRIMARY KEY, name_ar TEXT NOT NULL, author_ar TEXT NOT NULL);
         CREATE TABLE passages (id INTEGER PRIMARY KEY, book_id INTEGER NOT NULL, part TEXT, page TEXT, text BLOB NOT NULL);
         CREATE TABLE verse_passages (verse_key TEXT NOT NULL, book_id INTEGER NOT NULL, ord INTEGER NOT NULL, passage_id INTEGER NOT NULL, PRIMARY KEY (verse_key, book_id, ord)) WITHOUT ROWID;
         INSERT INTO meta VALUES ('passages_encoding', 'deflate-raw');
         INSERT INTO books VALUES (309, 'book', 'author');
         INSERT INTO passages VALUES (1, 309, '1', '1', X'DEADBEEF00FF');
         INSERT INTO verse_passages VALUES ('1:1', 309, 0, 1);",
    )
    .expect("seed corrupt");

    let db = IrabDb::from_connection(conn).expect("open");
    let err = db
        .passages_for_verse(VerseKey::new(1, 1).expect("1:1"))
        .expect_err("corrupt deflate blob must fail");
    assert!(matches!(err, BayaanError::DecompressionError { .. }));
}

// ── WordStudyDb Synthetic Tests ─────────────────────────────────────────────

#[test]
fn word_study_db_optional_handles_and_all_five_schemas() {
    // 1. All optional DBs absent -> clean empty results
    let empty_db = WordStudyDb::open(WordStudyPaths::default()).expect("open empty");
    assert!(!empty_db.has_gharib());
    assert!(!empty_db.has_rasm());
    assert!(!empty_db.has_matching_ayah());
    assert!(!empty_db.has_mutashabihat());
    assert!(!empty_db.has_themes());
    let k11 = VerseKey::new(1, 1).expect("1:1");
    assert!(empty_db.gharib_for_verse(k11).expect("gharib").is_empty());
    assert!(empty_db.rasm_for_verse(k11).expect("rasm").is_empty());
    assert!(
        empty_db
            .similar_verses_for_verse(k11)
            .expect("similar")
            .is_empty()
    );
    assert!(empty_db.themes_for_verse(k11).expect("themes").is_empty());

    // 2. Full synthetic 5-DB bundle
    let gharib = Connection::open_in_memory().expect("gharib");
    gharib
        .execute_batch(
            "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
             CREATE TABLE sources (id INTEGER PRIMARY KEY, ord INTEGER NOT NULL, name_ar TEXT NOT NULL, name_en TEXT NOT NULL, author_ar TEXT NOT NULL, author_en TEXT NOT NULL, via_ar TEXT NOT NULL, via_en TEXT NOT NULL, url TEXT NOT NULL, version TEXT NOT NULL);
             CREATE TABLE texts (id INTEGER PRIMARY KEY, text TEXT NOT NULL);
             CREATE TABLE gharib (verse_key TEXT NOT NULL, source_id INTEGER NOT NULL, ord INTEGER NOT NULL, word_from INTEGER, word_to INTEGER, tier INTEGER NOT NULL, candidate TEXT NOT NULL, headword_id INTEGER NOT NULL, gloss_id INTEGER NOT NULL, note_id INTEGER NOT NULL, part TEXT NOT NULL, page TEXT NOT NULL, PRIMARY KEY (verse_key, source_id, ord)) WITHOUT ROWID;
             INSERT INTO sources VALUES (327, 1, 'التبيان', 'al-Tibyan', 'ابن الهائم', 'Ibn al-Haim', 'via', 'via', 'https://example.com', '1');
             INSERT INTO texts VALUES (0,''),(1,'وَالْعَادِيَاتِ'),(2,'الخيل تعدو'),(3,'ملحوظة');
             INSERT INTO gharib VALUES ('100:1', 327, 1, 1, 2, 1, '', 1, 2, 0, '', '');
             INSERT INTO gharib VALUES ('100:1', 327, 2, NULL, NULL, 0, '', 1, 3, 0, '', '');",
        )
        .expect("seed gharib");

    let rasm = Connection::open_in_memory().expect("rasm");
    rasm.execute_batch(
        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
         CREATE TABLE sources (id INTEGER PRIMARY KEY, ord INTEGER NOT NULL, name_ar TEXT NOT NULL, name_en TEXT NOT NULL, author_ar TEXT NOT NULL, author_en TEXT NOT NULL, via_ar TEXT NOT NULL, via_en TEXT NOT NULL, url TEXT NOT NULL, version TEXT NOT NULL);
         CREATE TABLE rasm (verse_key TEXT NOT NULL, word_from INTEGER NOT NULL, word_to INTEGER NOT NULL, imlaei TEXT NOT NULL, notes TEXT NOT NULL, reviewed INTEGER NOT NULL, PRIMARY KEY (verse_key, word_from)) WITHOUT ROWID;
         INSERT INTO sources VALUES (1, 1, 'التنزيل', 'Tanzil', 'التنزيل', 'Tanzil', 'tanzil', 'tanzil', 'https://tanzil.net', '1.1');
         INSERT INTO rasm VALUES ('100:1', 1, 1, 'وَالْعَادِيَاتِ', '[[\"h\",\"ا\",\"\",7,8,\"s\"],[\"w\",\"\",\"\",-1,-1,\"r\"],[\"b\",\"ى\",\"ا\",4,6,\"u\"]]', 1);",
    )
    .expect("seed rasm");

    let matching = Connection::open_in_memory().expect("matching");
    matching
        .execute_batch(
            "CREATE TABLE similar_ayahs (verse_key TEXT, matched_ayah_key TEXT, matched_words_count INTEGER, coverage INTEGER, score INTEGER, match_words_range TEXT);
             INSERT INTO similar_ayahs VALUES ('1:1', '27:30', 4, 50, 80, '[[5,8]]'), ('1:1', '1:3', 2, 100, 50, '[[1,2]]');",
        )
        .expect("seed matching");

    let muta = Connection::open_in_memory().expect("mutashabihat");
    muta.execute_batch(
        "CREATE TABLE phrases (id INTEGER PRIMARY KEY, source_verse TEXT NOT NULL, source_from INTEGER NOT NULL, source_to INTEGER NOT NULL, surahs INTEGER NOT NULL, ayahs INTEGER NOT NULL, count INTEGER NOT NULL);
         CREATE TABLE phrase_matches (phrase_id INTEGER NOT NULL, verse_key TEXT NOT NULL, word_from INTEGER NOT NULL, word_to INTEGER NOT NULL);
         CREATE TABLE phrase_verses (verse_key TEXT NOT NULL, phrase_id INTEGER NOT NULL);
         INSERT INTO phrases VALUES (50, '1:1', 1, 4, 2, 2, 2);
         INSERT INTO phrase_matches VALUES (50, '1:1', 1, 4), (50, '27:30', 5, 8);
         INSERT INTO phrase_verses VALUES ('1:1', 50);",
    )
    .expect("seed mutashabihat");

    // Test global QUL theme coordinates (surah 114 starts at global 6231)
    let themes = Connection::open_in_memory().expect("themes");
    themes
        .execute_batch(
            "CREATE TABLE themes (theme TEXT, surah_number INTEGER, ayah_from INTEGER, ayah_to INTEGER, keywords TEXT, total_ayahs INTEGER);
             INSERT INTO themes VALUES ('Seek refuge', 114, 6231, 6231, 'Allah, Refuge', 6);",
        )
        .expect("seed themes");

    let db = WordStudyDb::from_connections(WordStudyConnections {
        gharib: Some(gharib),
        rasm: Some(rasm),
        matching_ayah: Some(matching),
        mutashabihat: Some(muta),
        ayah_themes: Some(themes),
    })
    .expect("build WordStudyDb");

    // Gharib word-level vs verse-level
    let k100_1 = VerseKey::new(100, 1).expect("100:1");
    let g_all = db.gharib_for_verse(k100_1).expect("gharib all");
    assert_eq!(g_all.len(), 2);
    assert_eq!(g_all[0].word_from, Some(1));
    assert_eq!(g_all[1].word_from, None);
    let g_word = db.gharib_for_word(k100_1, 2).expect("gharib word");
    assert_eq!(g_word.len(), 1);
    assert_eq!(g_word[0].gloss, "الخيل تعدو");

    // Rasm filtering: unconfirmed 'u' hidden by default, -1 marks become None
    let r_shown = db.rasm_for_verse(k100_1).expect("rasm shown");
    assert_eq!(r_shown.len(), 2);
    assert_eq!(r_shown[0].kind, RasmKind::Hadhf);
    assert_eq!(r_shown[0].mark_from, Some(7));
    assert_eq!(r_shown[0].mark_to, Some(8));
    assert_eq!(r_shown[1].kind, RasmKind::Wasl);
    assert_eq!(r_shown[1].mark_from, None);
    assert_eq!(r_shown[1].basis, RasmBasis::Rule);
    let r_all = db.rasm_for_verse_filtered(k100_1, false).expect("rasm all");
    assert_eq!(r_all.len(), 3);
    assert_eq!(r_all[2].basis, RasmBasis::Unconfirmed);

    // Similar verses combines matching-ayah + mutashabihat, while dedicated 'similar' & 'phrases' stay clean
    assert!(db.has_similar_verses(k11).expect("has similar"));
    assert!(db.has_shared_phrases(k11).expect("has phrases"));
    assert!(!db.has_similar_verses(k100_1).expect("no similar 100:1"));
    assert!(!db.has_shared_phrases(k100_1).expect("no phrases 100:1"));
    let shared_phrases = db.shared_phrases_for_verse(k11).expect("shared phrases");
    assert_eq!(shared_phrases.len(), 1);
    assert_eq!(shared_phrases[0].phrase_id, 50);
    assert_eq!(shared_phrases[0].total_occurrences, 2);

    let sim = db.similar_verses_for_verse(k11).expect("similar");
    assert_eq!(sim.len(), 2);
    assert_eq!(sim[0].phrase_id, None);
    assert_eq!(sim[0].matches.len(), 2);
    assert_eq!(
        sim[0].matches[0].word_ranges,
        vec![WordRange { from: 5, to: 8 }]
    );
    assert_eq!(sim[1].phrase_id, Some(50));
    assert_eq!(sim[1].matches.len(), 2);

    // Global-indexed themes normalized to surah-relative ayahs 1..=6
    let t = db
        .themes_for_verse(VerseKey::new(114, 5).expect("114:5"))
        .expect("themes 114:5");
    assert_eq!(t.len(), 1);
    assert_eq!(t[0].ayah_from, 1);
    assert_eq!(t[0].ayah_to, 6);
    assert_eq!(t[0].keywords, vec!["Allah", "Refuge"]);
}

// ── WbwDb Synthetic Tests ───────────────────────────────────────────────────

#[test]
fn wbw_db_base_fixes_overlay_caching_and_quran_com_parser() {
    let base = Connection::open_in_memory().expect("wbw base");
    base.execute_batch(
        "CREATE TABLE words (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            verse_key TEXT NOT NULL,
            position INTEGER NOT NULL,
            text_uthmani TEXT,
            text_indopak TEXT,
            translation TEXT NOT NULL,
            transliteration TEXT,
            audio_url TEXT
         );
         INSERT INTO words VALUES (1,'1:1',1,'بِسْمِ','بِسۡمِ','In (the) name','bis''mi','wbw/001_001_001.mp3');
         INSERT INTO words VALUES (2,'1:1',2,'ٱللَّهِ','اللهِ','(of) Allah','l-lahi','wbw/001_001_002.mp3');
         INSERT INTO words VALUES (3,'2:57',10,'طَيِّبَٰتِ','طَيِّبٰتِ','good things','\u{FFFD}ayyibāti','wbw/002_057_010.mp3');
         INSERT INTO words VALUES (4,'2:2',4,'رَيْبَ ۛ','رَيْبَ ۛ','doubt','rayba','wbw/002_002_004.mp3');
         INSERT INTO words VALUES (5,'2:2',5,'فِيهِ ۛ','فِيهِ ۛ','in it','fīhi','wbw/002_002_006.mp3');
         INSERT INTO words VALUES (6,'2:2',6,'هُدًۭى','هُدًى','a Guidance','hudan','wbw/002_002_008.mp3');
         INSERT INTO words VALUES (7,'2:2',7,'لِّلْمُتَّقِينَ','لِلْمُتَّقِينَ','for the God-conscious','lilmuttaqīna','wbw/002_002_009.mp3');",
    )
    .expect("seed wbw base");

    let db = WbwDb::from_connection(base);

    // Base lookup + U+FFFD transliteration patch
    let k11 = VerseKey::new(1, 1).expect("1:1");
    let en_words = db.words_for_verse(k11).expect("en words");
    assert_eq!(en_words.len(), 2);
    assert_eq!(en_words[0].translation, "In (the) name");

    let fixed_word = db
        .word_at(VerseKey::new(2, 57).expect("2:57"), 10, None)
        .expect("word_at")
        .expect("exists");
    assert_eq!(fixed_word.transliteration.as_deref(), Some("ṭayyibāti"));

    // Attach Urdu overlay cache
    let ur_conn = Connection::open_in_memory().expect("ur cache");
    db.attach_cache_connection("ur", ur_conn)
        .expect("attach ur");
    assert!(!db.is_chapter_cached("ur", 1).expect("not cached yet"));

    // Uncached surah gracefully falls back to English
    let fallback = db.words_for_verse_in_lang(k11, "ur").expect("fallback");
    assert_eq!(fallback[0].translation, "In (the) name");

    // Parse & cache Quran.com v4 JSON (skips char_type_name="end" and U+FFFD)
    let quran_com_json = r#"{
        "verses": [{
            "verse_key": "1:1",
            "words": [
                {"position": 1, "char_type_name": "word", "translation": {"text": "شروع نام سے"}},
                {"position": 2, "char_type_name": "word", "translation": {"text": "اللہ کے"}},
                {"position": 3, "char_type_name": "end", "translation": {"text": "١"}}
            ]
        }]
    }"#;
    let parsed = parse_quran_com_chapter_json(1, quran_com_json).expect("parse json");
    assert_eq!(parsed.len(), 2);

    let written = db
        .cache_quran_com_chapter_json("ur", 1, quran_com_json, 1_700_000_000_000)
        .expect("cache chapter");
    assert_eq!(written, 2);
    assert!(db.is_chapter_cached("ur", 1).expect("cached"));
    assert_eq!(db.cached_chapters("ur").expect("list"), vec![1]);

    // Overlaid Urdu words preserve base Arabic, transliteration, and canonical position-derived audio_url
    let ur_words = db.words_for_verse_in_lang(k11, "ur-PK").expect("ur words");
    assert_eq!(ur_words[0].translation, "شروع نام سے");
    assert_eq!(ur_words[1].translation, "اللہ کے");
    assert_eq!(ur_words[0].text_uthmani.as_deref(), Some("بِسْمِ"));
    assert_eq!(
        ur_words[0].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/001_001_001.mp3")
    );
    assert_eq!(
        db.verse_transliteration(k11).expect("translit 1:1"),
        "bis'mi l-lahi"
    );

    // Critical 2:2 stop-mark skipping check: DB column has shifted 006/008/009,
    // but WbwDb MUST ignore the DB column and construct 005/006/007 from word-only position!
    let k2_2 = VerseKey::new(2, 2).expect("2:2");
    let w2_2 = db.words_for_verse(k2_2).expect("2:2 words");
    assert_eq!(
        w2_2[1].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/002_002_005.mp3")
    );
    assert_eq!(
        w2_2[2].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/002_002_006.mp3")
    );
    assert_eq!(
        w2_2[3].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/002_002_007.mp3")
    );
    assert!(bayaan_db::word_audio_url(2, 2, 0).is_err());
    assert_eq!(
        bayaan_db::word_audio_url(2, 2, 5).expect("2:2:5"),
        "https://audio.qurancdn.com/wbw/002_002_005.mp3"
    );

    // Direct entry cache overwrite + eviction
    db.cache_chapter_translations(
        "ur",
        1,
        &[WbwCachedTranslation {
            verse_key: k11,
            position: 1,
            translation: "نام سے".to_owned(),
        }],
        1_700_000_001_000,
    )
    .expect("overwrite");
    let updated = db.words_for_verse_in_lang(k11, "ur").expect("updated");
    assert_eq!(updated[0].translation, "نام سے");
    assert_eq!(updated[1].translation, "(of) Allah"); // missing word falls back to base!

    db.evict_cached_chapter("ur", 1).expect("evict");
    assert!(!db.is_chapter_cached("ur", 1).expect("evicted"));
}

// ── TimestampsDb Synthetic Tests ────────────────────────────────────────────

#[test]
fn timestamps_db_binary_search_edges_and_negative_clamping() {
    let conn = Connection::open_in_memory().expect("ts mem");
    conn.execute_batch(
        "CREATE TABLE timestamp_meta (
            rewayat_id TEXT PRIMARY KEY,
            slug TEXT NOT NULL,
            source TEXT NOT NULL DEFAULT 'qurancom',
            audio_source TEXT NOT NULL DEFAULT 'quranicaudio',
            version INTEGER NOT NULL DEFAULT 1,
            total_ayahs INTEGER NOT NULL,
            has_word_segments INTEGER NOT NULL DEFAULT 0,
            audio_url_pattern TEXT,
            url_padding TEXT NOT NULL DEFAULT 'padded'
         );
         CREATE TABLE ayah_timestamps (
            rewayat_id TEXT NOT NULL,
            surah_number INTEGER NOT NULL,
            ayah_number INTEGER NOT NULL,
            timestamp_from INTEGER NOT NULL,
            timestamp_to INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL,
            PRIMARY KEY (rewayat_id, surah_number, ayah_number)
         );
         INSERT INTO timestamp_meta VALUES ('rec-uuid-1', 'alafasy-murattal', 'qurancom', 'quranicaudio', 1, 6236, 0, NULL, 'padded');
         INSERT INTO ayah_timestamps VALUES
            ('rec-uuid-1', 2, 1, 4000, 8000, 4000),
            ('rec-uuid-1', 2, 2, 8000, 15000, 7000),
            ('rec-uuid-1', 2, 3, 15000, 22000, 7000),
            ('rec-uuid-1', 19, 1, -170, 12296, 12466),
            ('rec-uuid-1', 19, 2, 12296, 10000, -2296);",
    )
    .expect("seed ts");

    let db = TimestampsDb::from_connection(conn).expect("TimestampsDb");
    assert_eq!(db.list_reciters().len(), 1);
    assert!(db.reciter_meta("alafasy-murattal").is_some());

    // Both UUID and slug resolve identically
    let t_uuid = db.verse_timings("rec-uuid-1", 2).expect("uuid timings");
    let t_slug = db
        .verse_timings("alafasy-murattal", 2)
        .expect("slug timings");
    assert_eq!(t_uuid, t_slug);
    assert_eq!(t_uuid.len(), 3);

    // Before first ayah (Bismillah intro: 0..3999ms) -> None
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 0)
            .expect("0ms"),
        None
    );
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 3999)
            .expect("3999ms"),
        None
    );
    // Exact boundary and mid-ayah checks
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 4000)
            .expect("4000ms")
            .expect("2:1")
            .verse_key,
        VerseKey { surah: 2, ayah: 1 }
    );
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 7999)
            .expect("7999ms")
            .expect("2:1")
            .verse_key,
        VerseKey { surah: 2, ayah: 1 }
    );
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 8000)
            .expect("8000ms")
            .expect("2:2")
            .verse_key,
        VerseKey { surah: 2, ayah: 2 }
    );
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 99999)
            .expect("past end")
            .expect("2:3")
            .verse_key,
        VerseKey { surah: 2, ayah: 3 }
    );

    // Direct seek lookup
    let seek = db
        .position_for_verse("alafasy-murattal", VerseKey::new(2, 2).expect("2:2"))
        .expect("seek")
        .expect("exists");
    assert_eq!(seek.timestamp_from_ms, 8000);

    // Negative upstream values clamped safely to 0
    let neg_timings = db.verse_timings("rec-uuid-1", 19).expect("surah 19");
    assert_eq!(neg_timings[0].timestamp_from_ms, 0);
    assert_eq!(neg_timings[1].duration_ms, 0);
    assert_eq!(
        find_timing_at_position(&neg_timings, 0)
            .expect("0ms")
            .verse_key,
        VerseKey { surah: 19, ayah: 1 }
    );

    // Empty slice edge case
    let empty: [AyahTiming; 0] = [];
    assert_eq!(find_timing_at_position(&empty, 100), None);

    // Cache eviction clears surah_cache LRU cleanly
    assert!(db.cached_surah_count() >= 2);
    let (evicted, freed_bytes) = db.clear_caches();
    assert!(evicted >= 2);
    assert!(freed_bytes > 0);
    assert_eq!(db.cached_surah_count(), 0);
    // Subsequent lookups still succeed after eviction
    assert_eq!(
        db.verse_timings("alafasy-murattal", 2)
            .expect("post-eviction timings")
            .len(),
        3
    );
}

// ── UserDb WAL CRUD + Non-Destructive RN v2 Migration Tests ─────────────────

#[test]
fn user_db_wal_crud_fk_cascade_and_khatm_progress() {
    let path = unique_temp_db("user_wal");
    cleanup_sqlite_files(&path);

    let db = UserDb::open(&path).expect("open UserDb WAL");
    assert_eq!(
        db.journal_mode()
            .expect("journal_mode")
            .to_ascii_lowercase(),
        "wal"
    );
    assert!(db.foreign_keys_enabled().expect("fk on"));
    assert_eq!(
        db.schema_version().expect("user_version"),
        USER_DB_SCHEMA_VERSION
    );

    // Bookmarks
    let k2_255 = VerseKey::new(2, 255).expect("2:255");
    assert!(!db.is_bookmarked(k2_255).expect("not bookmarked"));
    db.add_bookmark(&Bookmark {
        id: "bm-1".to_owned(),
        verse_key: k2_255,
        page_number: Some(42),
        folder_id: Some("favorites".to_owned()),
        label: Some("Ayat al-Kursi".to_owned()),
        created_at_ms: 1000,
        updated_at_ms: 1000,
    })
    .expect("add bm");
    assert!(db.is_bookmarked(k2_255).expect("is bookmarked"));
    assert_eq!(db.bookmarks_for_surah(2).expect("surah 2").len(), 1);
    assert!(db.remove_bookmark(k2_255).expect("remove bm"));
    assert!(!db.is_bookmarked(k2_255).expect("removed"));

    // Multiple notes per verse + upsert
    db.upsert_note(&VerseNote {
        id: "n-1".to_owned(),
        verse_key: k2_255,
        body: "First reflection".to_owned(),
        tags: vec!["aqeedah".to_owned(), "memorize".to_owned()],
        created_at_ms: 100,
        updated_at_ms: 100,
    })
    .expect("insert note 1");
    db.upsert_note(&VerseNote {
        id: "n-2".to_owned(),
        verse_key: k2_255,
        body: "Second reflection".to_owned(),
        tags: vec![],
        created_at_ms: 200,
        updated_at_ms: 200,
    })
    .expect("insert note 2");
    db.upsert_note(&VerseNote {
        id: "n-1".to_owned(),
        verse_key: k2_255,
        body: "Updated reflection".to_owned(),
        tags: vec!["updated".to_owned()],
        created_at_ms: 100,
        updated_at_ms: 300,
    })
    .expect("update note 1");
    let fetched = db.get_note("n-1").expect("get").expect("exists");
    assert_eq!(fetched.body, "Updated reflection");
    assert_eq!(fetched.tags, vec!["updated"]);
    assert_eq!(db.notes_for_verse(k2_255).expect("verse notes").len(), 2);
    assert!(db.delete_note("n-2").expect("del note"));
    assert_eq!(db.list_notes().expect("list").len(), 1);

    // Highlights by surah and page
    db.upsert_highlight(
        &VerseHighlight {
            id: "hl-1".to_owned(),
            verse_key: k2_255,
            word_from: Some(1),
            word_to: Some(5),
            color_hex: "#FFF3B0".to_owned(),
            created_at_ms: 500,
            updated_at_ms: 500,
        },
        Some(42),
    )
    .expect("upsert hl");
    assert_eq!(db.highlights_for_surah(2).expect("hl surah").len(), 1);
    assert_eq!(db.highlights_for_page(42).expect("hl page").len(), 1);
    assert!(db.delete_highlight("hl-1").expect("del hl"));

    // Reading progress + Khatm rollover
    db.save_reading_progress(&ReadingProgress {
        id: "default".to_owned(),
        last_page: 1,
        last_verse_key: Some(VerseKey::new(1, 1).expect("1:1")),
        rewayah: RewayahId::Warsh,
        scroll_offset: 120.5,
        pages_read: vec![1, 2],
        khatm_count: 0,
        updated_at_ms: 1000,
    })
    .expect("save progress");
    let prog = db
        .mark_page_read("default", 3, 3, 2000)
        .expect("complete 3-page khatm");
    assert_eq!(prog.khatm_count, 1);
    assert!(prog.pages_read.is_empty());
    assert_eq!(prog.rewayah, RewayahId::Warsh);

    // Favorite reciters
    db.add_favorite_reciter(&FavoriteReciter {
        reciter_id: "husary".to_owned(),
        rewayat_id: Some("hafs".to_owned()),
        created_at_ms: 100,
    })
    .expect("add fav");
    assert!(db.is_favorite_reciter("husary").expect("is fav"));
    assert_eq!(db.list_favorite_reciters().expect("list favs").len(), 1);
    assert!(db.remove_favorite_reciter("husary").expect("rm fav"));

    // Playlists + FK ON DELETE CASCADE verification
    db.create_playlist(&UserPlaylist {
        id: "pl-1".to_owned(),
        name: "Night Recitations".to_owned(),
        description: Some("Calm surahs".to_owned()),
        color: "#1B5E20".to_owned(),
        created_at_ms: 100,
        updated_at_ms: 100,
        item_count: 0,
    })
    .expect("create pl");
    db.add_playlist_item(&UserPlaylistItem {
        id: "pli-1".to_owned(),
        playlist_id: "pl-1".to_owned(),
        surah_number: 67,
        reciter_id: "alafasy".to_owned(),
        rewayat_id: Some("hafs".to_owned()),
        order_index: 0,
        added_at_ms: 101,
    })
    .expect("add item");
    assert_eq!(
        db.get_playlist("pl-1")
            .expect("get pl")
            .expect("exists")
            .item_count,
        1
    );
    // Deleting playlist cascades items via foreign_keys = ON
    assert!(db.delete_playlist("pl-1").expect("delete pl"));
    assert!(db.list_playlist_items("pl-1").expect("cascaded").is_empty());

    // Downloaded surahs
    db.record_downloaded_surah(&DownloadedSurah {
        reciter_id: "alafasy".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 18,
        local_path: "/data/audio/alafasy/018.mp3".to_owned(),
        file_size_bytes: 12_345_678,
        downloaded_at_ms: 5000,
    })
    .expect("record dl");
    let dl = db
        .get_downloaded_surah("alafasy", "hafs", 18)
        .expect("get dl")
        .expect("exists");
    assert_eq!(dl.file_size_bytes, 12_345_678);
    assert_eq!(
        db.list_downloaded_surahs_for_reciter("alafasy")
            .expect("list reciter")
            .len(),
        1
    );
    assert!(
        db.remove_downloaded_surah("alafasy", "hafs", 18)
            .expect("rm dl")
    );

    // Concurrent Send + Sync access across threads
    let shared = Arc::new(db);
    let mut handles = Vec::new();
    for i in 1u16..=4 {
        let clone = Arc::clone(&shared);
        handles.push(std::thread::spawn(move || {
            let vk = VerseKey::new(1, i).expect("vk");
            clone
                .add_bookmark(&Bookmark {
                    id: format!("t-bm-{i}"),
                    verse_key: vk,
                    page_number: Some(1),
                    folder_id: None,
                    label: None,
                    created_at_ms: i64::from(i),
                    updated_at_ms: i64::from(i),
                })
                .expect("thread bookmark");
        }));
    }
    for h in handles {
        h.join().expect("join thread");
    }
    assert_eq!(shared.list_bookmarks().expect("threaded bms").len(), 4);

    drop(shared);
    cleanup_sqlite_files(&path);
}

#[test]
fn user_db_non_destructive_rn_v2_migration_and_idempotency() {
    let legacy_path = unique_temp_db("legacy_rn_v2");
    let v3_path = unique_temp_db("v3_target");
    cleanup_sqlite_files(&legacy_path);
    cleanup_sqlite_files(&v3_path);

    // Build a realistic RN v2 DB matching VerseAnnotationDatabaseService.ts + DatabaseService.ts
    {
        let legacy = Connection::open(&legacy_path).expect("create legacy db");
        legacy
            .execute_batch(
                "CREATE TABLE bookmarks (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL UNIQUE,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    created_at INTEGER NOT NULL,
                    rewayah_id TEXT
                 );
                 CREATE TABLE notes (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    content TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL,
                    verse_keys TEXT,
                    rewayah_id TEXT
                 );
                 CREATE TABLE highlights (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL UNIQUE,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    color TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    rewayah_id TEXT
                 );
                 CREATE TABLE user_playlists (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    description TEXT,
                    color TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                 );
                 CREATE TABLE playlist_items (
                    id TEXT PRIMARY KEY,
                    playlist_id TEXT NOT NULL,
                    surah_id TEXT NOT NULL,
                    reciter_id TEXT NOT NULL,
                    rewayat_id TEXT,
                    order_index INTEGER NOT NULL,
                    added_at INTEGER NOT NULL
                 );

                 INSERT INTO bookmarks VALUES
                    ('b1', '2:255', 2, 255, 1700000001, 'hafs'),
                    ('b2', '18:10', 18, 10, 1700000002, 'warsh'),
                    ('b_bad', '999:999', 999, 999, 1700000003, 'hafs');
                 INSERT INTO notes VALUES
                    ('n1', '2:255', 2, 255, 'Greatest verse', 1700000010, 1700000020, '2:255,2:256', 'hafs');
                 INSERT INTO highlights VALUES
                    ('h1', '1:1', 1, 1, 'yellow', 1700000030, 'hafs'),
                    ('h2', '1:2', 1, 2, '#AABBCC', 1700000031, 'hafs');
                 INSERT INTO user_playlists VALUES
                    ('p1', 'Friday Kahf', 'Weekly', '#004D40', 1700000040, 1700000045);
                 INSERT INTO playlist_items VALUES
                    ('pi1', 'p1', '18', 'rec-1', 'hafs', 0, 1700000041);",
            )
            .expect("seed legacy rn v2");
    }

    let bytes_before = std::fs::read(&legacy_path).expect("read legacy bytes before");

    let user_db = UserDb::open(&v3_path).expect("open v3 UserDb");
    assert!(!user_db.is_v2_migration_completed().expect("not yet"));

    let report1 = user_db
        .migrate_from_rn_v2(&legacy_path)
        .expect("first v2 migration");
    assert_eq!(report1.bookmarks_imported, 2);
    assert_eq!(report1.notes_imported, 1);
    assert_eq!(report1.highlights_imported, 2);
    assert_eq!(report1.playlists_imported, 1);
    assert_eq!(report1.playlist_items_imported, 1);
    assert_eq!(report1.skipped_invalid, 1);
    assert!(user_db.is_v2_migration_completed().expect("completed"));

    // Non-destructive proof: legacy file bytes are 100% identical!
    let bytes_after = std::fs::read(&legacy_path).expect("read legacy bytes after");
    assert_eq!(bytes_before, bytes_after);

    // Verify migrated records & color normalization
    let hls = user_db.highlights_for_surah(1).expect("migrated hl");
    assert_eq!(hls.len(), 2);
    assert_eq!(hls[0].color_hex, "#FFF3B0"); // yellow -> canonical hex
    assert_eq!(hls[1].color_hex, "#AABBCC"); // hex preserved verbatim

    let note = user_db.get_note("n1").expect("note").expect("exists");
    assert_eq!(note.body, "Greatest verse");
    assert!(note.tags.contains(&"rewayah:hafs".to_owned()));
    assert!(note.tags.contains(&"verse:2:256".to_owned()));

    let pls = user_db.list_playlists().expect("playlists");
    assert_eq!(pls.len(), 1);
    assert_eq!(pls[0].item_count, 1);

    // Second run is 100% idempotent (0 duplicates imported)
    let report2 = user_db
        .migrate_from_rn_v2(&legacy_path)
        .expect("second migration");
    assert_eq!(report2.bookmarks_imported, 0);
    assert_eq!(report2.notes_imported, 0);
    assert_eq!(report2.highlights_imported, 0);
    assert_eq!(report2.playlists_imported, 0);
    assert_eq!(report2.playlist_items_imported, 0);
    assert_eq!(user_db.list_bookmarks().expect("no dup bms").len(), 2);

    drop(user_db);
    cleanup_sqlite_files(&legacy_path);
    cleanup_sqlite_files(&v3_path);
}
