// @ai-generated
//! I'rab, word study and word-by-word databases.

use super::*;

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
