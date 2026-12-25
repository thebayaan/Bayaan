// @ai-generated
//! Postings and the search database.

use super::*;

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
