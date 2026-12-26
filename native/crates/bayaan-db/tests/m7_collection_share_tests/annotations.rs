// @ai-generated
//! Bookmarks, highlights and notes.

use super::*;

#[test]
fn strict_flat_bookmarks_user_db_and_rn_annotations_have_zero_folders() {
    // 1. UserDb flat bookmarks
    let db = UserDb::open_in_memory().expect("user db");

    // Legacy Bookmark with folder_id passed in must STILL be returned flat (folder_id == None)
    // by production list_bookmarks() / bookmarks_for_surah() queries.
    db.add_bookmark(&Bookmark {
        id: "bm-legacy".to_owned(),
        verse_key: VerseKey::new(1, 1).expect("1:1"),
        page_number: Some(1),
        folder_id: Some("ignored-legacy-folder".to_owned()),
        label: Some("Al-Fatihah".to_owned()),
        created_at_ms: 100,
        updated_at_ms: 100,
    })
    .expect("add legacy bookmark");
    let listed_legacy = db.list_bookmarks().expect("list bookmarks");
    assert_eq!(listed_legacy.len(), 1);
    assert_eq!(
        listed_legacy[0].folder_id, None,
        "list_bookmarks MUST return flat bookmarks with folder_id == None"
    );
    let surah1 = db.bookmarks_for_surah(1).expect("surah 1");
    assert_eq!(surah1[0].folder_id, None);

    // FlatBookmark supports both standard "S:A" and non-Hafs split Hafs anchors "S:A:W"
    let inserted1 = db
        .add_flat_bookmark(&FlatBookmark {
            id: "bm-2-255".to_owned(),
            verse_key: "2:255".to_owned(),
            surah_number: 2,
            ayah_number: 255,
            page_number: Some(42),
            label: Some("Ayat al-Kursi".to_owned()),
            rewayah_id: RewayahId::Hafs,
            created_at_ms: 200,
            updated_at_ms: 200,
        })
        .expect("insert 2:255");
    assert!(inserted1);

    // Idempotent INSERT OR IGNORE: re-adding 2:255 does not error and returns false!
    let inserted_dup = db
        .add_flat_bookmark(&FlatBookmark {
            id: "bm-2-255-dup".to_owned(),
            verse_key: "2:255".to_owned(),
            surah_number: 2,
            ayah_number: 255,
            page_number: Some(42),
            label: Some("Should not overwrite".to_owned()),
            rewayah_id: RewayahId::Warsh,
            created_at_ms: 999,
            updated_at_ms: 999,
        })
        .expect("idempotent dup");
    assert!(!inserted_dup);

    // Non-Hafs split verse anchor ("2:1:2" in Warsh)
    assert!(
        db.add_flat_bookmark(&FlatBookmark {
            id: "bm-warsh-split".to_owned(),
            verse_key: "2:1:2".to_owned(),
            surah_number: 2,
            ayah_number: 1,
            page_number: Some(2),
            label: None,
            rewayah_id: RewayahId::Warsh,
            created_at_ms: 300,
            updated_at_ms: 300,
        })
        .expect("insert split anchor")
    );
    assert!(db.is_flat_bookmarked("2:1:2").expect("is bookmarked"));
    assert!(db.is_flat_bookmarked("2:255").expect("is bookmarked"));

    // Flat chronological ordering: created_at_ms DESC (300 -> 200 -> 100)
    let all_flat = db.list_flat_bookmarks().expect("list flat");
    assert_eq!(all_flat.len(), 3);
    assert_eq!(all_flat[0].verse_key, "2:1:2");
    assert_eq!(all_flat[0].rewayah_id, RewayahId::Warsh);
    assert_eq!(all_flat[1].verse_key, "2:255");
    assert_eq!(all_flat[1].id, "bm-2-255"); // original preserved by INSERT OR IGNORE
    assert_eq!(all_flat[2].verse_key, "1:1");
    assert_eq!(db.count_bookmarks().expect("count"), 3);

    // Surah query orders ascending by ayah_number
    let surah2 = db.flat_bookmarks_for_surah(2).expect("surah 2");
    assert_eq!(surah2.len(), 2);
    assert_eq!(surah2[0].verse_key, "2:1:2");
    assert_eq!(surah2[1].verse_key, "2:255");

    assert!(db.remove_flat_bookmark("2:1:2").expect("remove split"));
    assert!(!db.is_flat_bookmarked("2:1:2").expect("after remove"));

    // 2. RnAnnotationsDb (`verse-annotations.db`) schema parity: strictly 3 tables, zero folders!
    let rn_db = RnAnnotationsDb::open_in_memory().expect("rn db");
    let mut expected_tables: Vec<&str> = RN_ANNOTATIONS_TABLES.to_vec();
    expected_tables.sort();
    assert_eq!(
        rn_db.schema_table_names().expect("tables"),
        expected_tables,
        "verse-annotations.db must contain ONLY bookmarks, highlights, notes (zero folder tables)"
    );

    rn_db
        .add_bookmark("2:255", 2, 255, Some("hafs"), 1000)
        .expect("rn bm 1");
    // Pre-canonical TestFlight slug "shouba" is canonicalized to "shubah"
    rn_db
        .add_bookmark("18:10", 18, 10, Some("shouba"), 2000)
        .expect("rn bm 2");
    // Idempotent duplicate add does not fail or alter timestamp
    rn_db
        .add_bookmark("2:255", 2, 255, Some("warsh"), 5000)
        .expect("rn bm dup");
    assert!(rn_db.is_bookmarked("2:255").expect("is bm"));
    let rn_bms = rn_db.list_bookmarks().expect("rn list");
    assert_eq!(rn_bms.len(), 2);
    assert_eq!(rn_bms[0].verse_key, "18:10");
    assert_eq!(rn_bms[0].rewayah_id, "shubah");
    assert_eq!(rn_bms[1].verse_key, "2:255");
    assert_eq!(rn_bms[1].created_at, 1000);
    assert_eq!(rn_bms[1].rewayah_id, "hafs");

    // Verify all 6 pre-canonical TestFlight slug migrations & all 20 canonical slugs
    for (old_slug, new_slug) in REWAYAH_PERSISTED_ID_MIGRATIONS {
        assert_eq!(canonicalize_persisted_rewayah_id(old_slug), new_slug);
    }
    for slug in ALL_CANONICAL_REWAYAH_SLUGS {
        assert_eq!(canonicalize_persisted_rewayah_id(slug), slug);
    }
}

#[test]
fn five_color_highlights_and_atomic_batch_changes_with_created_at_carryover() {
    // 1. UserDb 5-color highlights + atomic apply_annotation_changes
    let db = UserDb::open_in_memory().expect("user db");

    for (idx, &color) in HighlightColor::ALL.iter().enumerate() {
        let vk = format!("2:{}", idx + 1);
        let saved = db
            .upsert_annotated_highlight(&AnnotatedHighlight {
                id: format!("hl-{idx}"),
                verse_key: vk.clone(),
                surah_number: 2,
                ayah_number: (idx + 1) as u16,
                color,
                page_number: Some(2),
                rewayah_id: RewayahId::Hafs,
                created_at_ms: 1000 + idx as i64,
                updated_at_ms: 1000 + idx as i64,
            })
            .expect("upsert highlight");
        assert_eq!(saved.color, color);
    }

    // Re-coloring preserves original id and created_at_ms
    let updated = db
        .upsert_annotated_highlight(&AnnotatedHighlight {
            id: "hl-new-id-ignored".to_owned(),
            verse_key: "2:1".to_owned(),
            surah_number: 2,
            ayah_number: 1,
            color: HighlightColor::Purple,
            page_number: Some(2),
            rewayah_id: RewayahId::Warsh,
            created_at_ms: 9999,
            updated_at_ms: 2500,
        })
        .expect("recolor");
    assert_eq!(updated.id, "hl-0");
    assert_eq!(updated.created_at_ms, 1000);
    assert_eq!(updated.updated_at_ms, 2500);
    assert_eq!(updated.color, HighlightColor::Purple);
    assert_eq!(updated.rewayah_id, RewayahId::Warsh);

    // Atomic batch: remove highlight on 2:2, upsert split anchor 2:2:3 carrying over 2:2's created_at_ms (1001),
    // and add bookmark on 2:2:3 in one transaction!
    db.apply_annotation_changes(
        &AnnotationBatchChanges {
            remove_bookmarks: vec![],
            add_bookmarks: vec![AnnotationBatchBookmark {
                verse_key: "2:2:3".to_owned(),
                page_number: Some(2),
                label: None,
                rewayah_id: RewayahId::Warsh,
            }],
            remove_highlights: vec!["2:2".to_owned()],
            upsert_highlights: vec![AnnotationBatchHighlight {
                verse_key: "2:2:3".to_owned(),
                color: HighlightColor::Green,
                page_number: Some(2),
                rewayah_id: RewayahId::Warsh,
                created_at_of: Some("2:2".to_owned()),
            }],
        },
        5000,
    )
    .expect("atomic batch");

    assert!(db.is_flat_bookmarked("2:2:3").expect("bm added"));
    let surah2_hls = db.annotated_highlights_for_surah(2).expect("hls");
    assert!(!surah2_hls.iter().any(|h| h.verse_key == "2:2"));
    let carried = surah2_hls
        .iter()
        .find(|h| h.verse_key == "2:2:3")
        .expect("split hl present");
    assert_eq!(carried.color, HighlightColor::Green);
    assert_eq!(
        carried.created_at_ms, 1001,
        "created_at_of must carry over deleted highlight's original created_at_ms"
    );

    // 2. RnAnnotationsDb 5-color validation & atomic batch
    let rn = RnAnnotationsDb::open_in_memory().expect("rn db");
    assert!(normalize_rn_highlight_color("neon-pink").is_err());
    assert!(
        rn.upsert_highlight("2:1", 2, 1, "not-a-color", Some("hafs"), 100)
            .is_err()
    );

    rn.upsert_highlight("2:10", 2, 10, "blue", Some("hafs"), 1234)
        .expect("rn hl 2:10");
    rn.apply_annotation_changes(
        &RnAnnotationChanges {
            remove_bookmarks: vec![],
            add_bookmarks: vec![RnBookmarkInsert {
                verse_key: "2:10:2".to_owned(),
                surah_number: 2,
                ayah_number: 10,
                rewayah_id: "qaloon".to_owned(), // canonicalized -> "qalun"
            }],
            remove_highlights: vec!["2:10".to_owned()],
            upsert_highlights: vec![RnHighlightUpsert {
                verse_key: "2:10:2".to_owned(),
                surah_number: 2,
                ayah_number: 10,
                color: "orange".to_owned(),
                rewayah_id: "qaloon".to_owned(),
                created_at_of: Some("2:10".to_owned()),
            }],
        },
        9000,
    )
    .expect("rn batch");

    let bundle = rn.get_annotations_for_surah(2).expect("rn surah bundle");
    assert_eq!(bundle.bookmarks.len(), 1);
    assert_eq!(bundle.bookmarks[0].rewayah_id, "qalun");
    assert_eq!(bundle.highlights.len(), 1);
    assert_eq!(bundle.highlights[0].verse_key, "2:10:2");
    assert_eq!(bundle.highlights[0].color, "orange");
    assert_eq!(bundle.highlights[0].created_at, 1234);
}

#[test]
fn multi_verse_notes_and_legacy_unique_constraint_rebuild() {
    // 1. UserDb multi-verse notes + multiple notes per verse
    let db = UserDb::open_in_memory().expect("user db");
    db.add_multi_verse_note(&MultiVerseNote {
        id: "n-1".to_owned(),
        verse_key: "2:255".to_owned(),
        surah_number: 2,
        ayah_number: 255,
        content: "Ayat al-Kursi through 2:257 reflection".to_owned(),
        verse_keys: vec!["2:255".to_owned(), "2:256".to_owned(), "2:257".to_owned()],
        tags: vec!["aqeedah".to_owned()],
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1000,
        updated_at_ms: 1000,
    })
    .expect("multi-verse note");

    // Second independent note on the same primary verse 2:255
    db.add_multi_verse_note(&MultiVerseNote {
        id: "n-2".to_owned(),
        verse_key: "2:255".to_owned(),
        surah_number: 2,
        ayah_number: 255,
        content: "Second note on 2:255".to_owned(),
        verse_keys: vec![],
        tags: vec![],
        rewayah_id: RewayahId::Warsh,
        created_at_ms: 2000,
        updated_at_ms: 2000,
    })
    .expect("second note on 2:255");

    // Querying secondary verses 2:256 and 2:257 finds the multi-verse note!
    let for_256 = db.multi_verse_notes_for_verse("2:256").expect("for 2:256");
    assert_eq!(for_256.len(), 1);
    assert_eq!(for_256[0].id, "n-1");
    assert_eq!(for_256[0].verse_keys, vec!["2:255", "2:256", "2:257"]);
    assert_eq!(
        db.multi_verse_notes_count_for_verse("2:257")
            .expect("count 2:257"),
        1
    );
    assert_eq!(
        db.notes_count_for_verse(VerseKey::new(2, 256).expect("2:256"))
            .expect("legacy count"),
        1
    );
    assert_eq!(
        db.notes_for_verse(VerseKey::new(2, 257).expect("2:257"))
            .expect("legacy list")
            .len(),
        1
    );
    assert_eq!(
        db.multi_verse_notes_count_for_verse("2:255")
            .expect("count 2:255"),
        2
    );

    // Updating content bumps updated_at_ms and moves n-1 ahead of n-2 in list_multi_verse_notes
    assert!(
        db.update_note_content("n-1", "Updated reflection", 5000)
            .expect("update")
    );
    let ordered = db.list_multi_verse_notes().expect("list notes");
    assert_eq!(ordered[0].id, "n-1");
    assert_eq!(ordered[0].content, "Updated reflection");
    assert_eq!(ordered[1].id, "n-2");

    // 2. RnAnnotationsDb legacy schema rebuild: UNIQUE(verse_key) on notes + empty orphan notes_new
    //    + NULL rewayah_id backfill + pre-canonical TestFlight slug migration
    let rn_path = temp_path("legacy_rn_annotations.db");
    cleanup_db(&rn_path);
    {
        let conn = Connection::open(&rn_path).expect("seed legacy rn db");
        conn.execute_batch(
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
                 verse_key TEXT NOT NULL UNIQUE,
                 surah_number INTEGER NOT NULL,
                 ayah_number INTEGER NOT NULL,
                 content TEXT NOT NULL,
                 created_at INTEGER NOT NULL,
                 updated_at INTEGER NOT NULL,
                 verse_keys TEXT,
                 rewayah_id TEXT
             );
             CREATE TABLE notes_new (
                 id TEXT PRIMARY KEY,
                 verse_key TEXT NOT NULL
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
             INSERT INTO bookmarks VALUES ('b1', '1:1', 1, 1, 100, NULL);
             INSERT INTO bookmarks VALUES ('b2', '1:2', 1, 2, 200, 'doori');
             INSERT INTO notes VALUES ('n1', '2:255', 2, 255, 'Old note', 100, 100, '2:255,2:256', 'soosi');
             INSERT INTO highlights VALUES ('h1', '2:255', 2, 255, 'yellow', 100, 'bazzi');",
        )
        .expect("seed legacy");
    }

    let rn = RnAnnotationsDb::open(&rn_path).expect("open migrated rn db");
    // Empty orphan `notes_new` was dropped; strictly 3 tables remain!
    assert_eq!(
        rn.schema_table_names().expect("tables"),
        vec!["bookmarks", "highlights", "notes"]
    );

    // NULL rewayah_id backfilled to 'hafs' and pre-canonical slugs renamed!
    let bms = rn.list_bookmarks().expect("bms");
    assert_eq!(bms[0].rewayah_id, "al-duri-abi-amr");
    assert_eq!(bms[1].rewayah_id, "hafs");
    let hls = rn.list_highlights().expect("hls");
    assert_eq!(hls[0].rewayah_id, "al-bazzi");

    // Existing multi-verse CSV note preserved & migrated, and SECOND note on 2:255 now succeeds!
    let note2 = rn
        .add_note(
            "2:255",
            2,
            255,
            "Second note after UNIQUE drop",
            &["2:255".to_owned(), "2:257".to_owned()],
            Some("qumbul"),
            500,
        )
        .expect("second note after unique drop");
    assert_eq!(note2.rewayah_id, "qunbul");
    assert_eq!(rn.get_notes_count_for_verse("2:255").expect("count"), 2);
    assert_eq!(rn.get_notes_count_for_verse("2:256").expect("count 256"), 1);
    assert_eq!(rn.get_notes_count_for_verse("2:257").expect("count 257"), 1);
    let for_256 = rn.get_notes_for_verse("2:256").expect("rn for 256");
    assert_eq!(for_256[0].rewayah_id, "al-susi");
    assert_eq!(for_256[0].verse_keys, vec!["2:255", "2:256"]);

    drop(rn);
    cleanup_db(&rn_path);
}
