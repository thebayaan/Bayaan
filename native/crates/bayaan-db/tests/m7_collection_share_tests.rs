//! Comprehensive M7 integration tests verifying:
//! - Strict flat Bookmarks (ZERO bookmark folders in production queries/models)
//! - 5-color Highlights & atomic `apply_annotation_changes` transactions
//! - Multi-verse Notes (CSV `verse_keys`, multiple notes per verse, legacy UNIQUE rebuild)
//! - Favorite Reciters & Loved Surahs (strict upload isolation)
//! - User Playlists (CRUD, 12 colors, 50-char limit, duplicate prevention, exact reorder, cascade)
//! - Saved Adhkar & daily Tasbeeh counts/streaks
//! - Search History (scoped queries + typed `RecentSearchItem` for M5)
//! - Uploaded Audio (`uploads.db` parity, organize, cascade, ShareExtension handoff, orphan detection)
//! - Downloaded Surahs per-reciter & clear-all removal + 7-category `CollectionCounts`
//! - Authoritative fixture verification against `.bayaan-migration/m0_baseline/m7_fixtures`

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::rn_annotations::{
    ALL_CANONICAL_REWAYAH_SLUGS, REWAYAH_PERSISTED_ID_MIGRATIONS, RN_ANNOTATIONS_TABLES,
    RN_BOOKMARK_TINT_RGBA, RN_HIGHLIGHT_COLORS, RnAnnotationChanges, RnAnnotationsDb,
    RnBookmarkInsert, RnHighlightUpsert, canonicalize_persisted_rewayah_id,
    normalize_rn_highlight_color,
};
use bayaan_db::user_v2::{
    AnnotatedHighlight, AnnotationBatchBookmark, AnnotationBatchChanges, AnnotationBatchHighlight,
    BOOKMARK_HIGHLIGHT_COLOR_RGBA, CollectionCounts, CustomReciter, FieldPatch, FlatBookmark,
    HighlightColor, ListeningHistoryEntry, MultiVerseNote, PLAYLIST_MAX_NAME_LENGTH,
    PLAYLIST_PREDEFINED_COLORS, PlaylistTrack, RECENT_SEARCH_ITEMS_MAX, RecentSearchItem,
    RecentSearchItemKind, SHARE_EXTENSION_APP_GROUP, SHARE_EXTENSION_DEFAULTS_KEY,
    SHARE_EXTENSION_MAX_FILES, SHARE_EXTENSION_URL_SCHEME, ShareExtensionPostImportAction,
    UPLOAD_ALLOWED_MIME_TYPES, UPLOAD_LARGE_FILE_WARNING_BYTES, UPLOAD_ORPHAN_CHECK_DELAY_MS,
    UPLOAD_ORPHAN_CHECK_INTERVAL_MS, UPLOAD_ORPHAN_CHECK_META_KEY, UPLOAD_OTHER_TITLE_MAX_LEN,
    UPLOAD_STYLE_OPTIONS, UPLOADS_SUBDIR, UploadRecordingType, UserUpload, UserUploadCategory,
    UserUploadOrganizeUpdate, UserUploadType, parse_share_extension_handoff_url,
    parse_share_extension_payload, pick_next_playlist_color, share_extension_post_import_action,
    upload_requires_large_file_warning, validate_playlist_name,
};
use bayaan_db::{DownloadedSurah, FavoriteReciter, FavoriteSurah, UserDb, UserPlaylist};
use bayaan_models::{BayaanError, Bookmark, LocalTimeContext, RewayahId, VerseKey};
use rusqlite::Connection;

fn migration_root() -> Option<PathBuf> {
    if let Ok(override_dir) = std::env::var("BAYAAN_MIGRATION_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        let path = PathBuf::from(override_dir);
        return path.is_dir().then_some(path);
    }
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    if let Some(parent_root) = manifest
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
    {
        let rel = parent_root.join(".bayaan-migration");
        if rel.is_dir() {
            return Some(rel);
        }
    }
    None
}

fn m7_fixtures_dir() -> Option<PathBuf> {
    migration_root()
        .map(|r| r.join("m0_baseline/m7_fixtures"))
        .filter(|p| p.is_dir())
}

static TEMP_SEQ: AtomicU64 = AtomicU64::new(0);

fn temp_path(tag: &str) -> PathBuf {
    let n = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    std::env::temp_dir().join(format!("bayaan_m7_{tag}_{}_{n}", std::process::id()))
}

fn cleanup_db(path: &Path) {
    let _ = std::fs::remove_file(path);
    let _ = std::fs::remove_file(format!("{}-wal", path.display()));
    let _ = std::fs::remove_file(format!("{}-shm", path.display()));
}

fn load_m7_contract_fixture(fixture_dir: &Path) -> serde_json::Value {
    let path = fixture_dir.join("collection_share_contract_reference.json");
    let raw = std::fs::read_to_string(&path)
        .unwrap_or_else(|e| panic!("failed to read M7 fixture '{}': {e}", path.display()));
    serde_json::from_str(&raw).expect("valid M7 contract JSON")
}

#[test]
fn m7_fixture_manifest_and_contract_invariants_match_rust_constants() {
    let Some(fixture_dir) = m7_fixtures_dir() else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m0_baseline/m7_fixtures"
        );
        return;
    };
    let manifest_path = fixture_dir.join("MANIFEST.json");
    let manifest_raw = std::fs::read_to_string(&manifest_path).expect("read MANIFEST.json");
    let manifest: serde_json::Value = serde_json::from_str(&manifest_raw).expect("parse manifest");
    assert_eq!(manifest["milestone"].as_str(), Some("M7"));
    assert_eq!(manifest["immutable"].as_bool(), Some(true));

    let contract = load_m7_contract_fixture(&fixture_dir);

    // 1. Collection root has strictly 7 categories and ZERO Highlights screen
    let categories =
        contract["collection_root_and_ipad_shell"]["phone_collection_home"]["categories_ordered"]
            .as_array()
            .expect("categories_ordered");
    let ids: Vec<&str> = categories.iter().filter_map(|c| c["id"].as_str()).collect();
    assert_eq!(
        ids,
        vec![
            "playlists",
            "reciters",
            "downloads",
            "loved",
            "bookmarks",
            "notes",
            "uploads"
        ]
    );
    assert_eq!(
        contract["collection_root_and_ipad_shell"]["no_highlights_collection_screen_invariant"]
            ["verified"]
            .as_bool(),
        Some(true)
    );

    // 2. Strict flat bookmarks invariant (zero bookmark folders!)
    assert_eq!(
        contract["bookmarks_highlights_and_notes"]["no_bookmark_folders_invariant"]["verified"]
            .as_bool(),
        Some(true)
    );
    let bookmark_tint = contract["bookmarks_highlights_and_notes"]["bookmarks_ui_and_mushaf_integration"]
        ["mushaf_persistent_tint"]["color_rgba"]
        .as_str();
    assert_eq!(bookmark_tint, Some(BOOKMARK_HIGHLIGHT_COLOR_RGBA));
    assert_eq!(bookmark_tint, Some(RN_BOOKMARK_TINT_RGBA));

    // 3. 5-color highlights exact RGBA values
    let palette =
        contract["bookmarks_highlights_and_notes"]["highlights_5_colors"]["palette_ordered"]
            .as_array()
            .expect("5 highlight colors");
    assert_eq!(palette.len(), 5);
    for (idx, color) in HighlightColor::ALL.iter().enumerate() {
        assert_eq!(palette[idx]["id"].as_str(), Some(color.as_name()));
        assert_eq!(palette[idx]["id"].as_str(), Some(RN_HIGHLIGHT_COLORS[idx]));
        assert_eq!(palette[idx]["rgba"].as_str(), Some(color.rgba_overlay()));
    }

    // 4. User playlist contract (12 predefined colors + 50 char max name)
    let pl_contract =
        &contract["playlists_user_and_system"]["user_playlists"]["create_and_edit_contract"];
    assert_eq!(
        pl_contract["max_name_length"].as_u64(),
        Some(PLAYLIST_MAX_NAME_LENGTH as u64)
    );
    let colors: Vec<&str> = pl_contract["predefined_colors_12"]
        .as_array()
        .expect("12 colors")
        .iter()
        .filter_map(|c| c.as_str())
        .collect();
    assert_eq!(colors.as_slice(), &PLAYLIST_PREDEFINED_COLORS);

    // 5. Uploads & iOS ShareExtension contract constants
    let uploads = &contract["uploaded_audio_and_share_extension"];
    assert_eq!(
        uploads["storage_and_database"]["large_file_warning_bytes"].as_u64(),
        Some(UPLOAD_LARGE_FILE_WARNING_BYTES)
    );
    assert_eq!(
        uploads["storage_and_database"]["audio_directory"].as_str(),
        Some("Documents/user-recitations/")
    );
    assert_eq!(UPLOADS_SUBDIR, "user-recitations");
    assert_eq!(
        uploads["metadata_editing"]["fields"]["other_mode"]["title_max_length"].as_u64(),
        Some(UPLOAD_OTHER_TITLE_MAX_LEN as u64)
    );
    let mimes: Vec<&str> = uploads["document_import"]["allowed_mime_types"]
        .as_array()
        .expect("mimes")
        .iter()
        .filter_map(|m| m.as_str())
        .collect();
    assert_eq!(mimes.as_slice(), &UPLOAD_ALLOWED_MIME_TYPES);
    let styles: Vec<&str> =
        uploads["metadata_editing"]["fields"]["more_options_collapsible"]["style_options"]
            .as_array()
            .expect("styles")
            .iter()
            .filter_map(|s| s.as_str())
            .collect();
    assert_eq!(styles.as_slice(), &UPLOAD_STYLE_OPTIONS);

    let orphan = &uploads["orphan_check"];
    assert_eq!(
        orphan["async_storage_key"].as_str(),
        Some(UPLOAD_ORPHAN_CHECK_META_KEY)
    );
    assert_eq!(
        orphan["interval_ms"].as_i64(),
        Some(UPLOAD_ORPHAN_CHECK_INTERVAL_MS)
    );
    assert_eq!(
        orphan["post_boot_delay_ms"].as_u64(),
        Some(UPLOAD_ORPHAN_CHECK_DELAY_MS)
    );

    let ext = &uploads["ios_share_extension_handoff"];
    assert_eq!(
        ext["app_group_identifier"].as_str(),
        Some(SHARE_EXTENSION_APP_GROUP)
    );
    assert_eq!(
        ext["shared_user_defaults_key"].as_str(),
        Some(SHARE_EXTENSION_DEFAULTS_KEY)
    );
    assert_eq!(ext["url_scheme"].as_str(), Some(SHARE_EXTENSION_URL_SCHEME));
    assert_eq!(
        ext["extension_config"]["activation_max_files"].as_u64(),
        Some(SHARE_EXTENSION_MAX_FILES as u64)
    );

    // 6. Share Card Studio contract values (2 themes, 1080 width, zero PHPhotoLibrary)
    let share = &contract["share_card_studio_and_sharing"];
    assert_eq!(share["themes_contract"]["theme_count"].as_u64(), Some(2));
    assert_eq!(
        share["themes_contract"]["theme_picker_exists"].as_bool(),
        Some(false)
    );
    assert_eq!(
        share["themes_contract"]["light"]["background"].as_str(),
        Some("#f4f3ec")
    );
    assert_eq!(
        share["themes_contract"]["dark"]["background"].as_str(),
        Some("#050b10")
    );
    assert_eq!(
        share["canvas_and_aspect_ratio_contract"]["fixed_export_width_px"].as_u64(),
        Some(1080)
    );
    assert_eq!(
        share["canvas_and_aspect_ratio_contract"]["aspect_ratio_selector_exists"].as_bool(),
        Some(false)
    );
    assert_eq!(
        share["export_actions_and_zero_photo_library_invariant"]
            ["zero_phphotolibrary_save_to_photos_verified"]
            .as_bool(),
        Some(true)
    );
}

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

#[test]
fn favorite_reciters_batch_remap_and_loved_surahs_upload_isolation() {
    let db = UserDb::open_in_memory().expect("user db");

    // Favorite reciters batch preserves original timestamp of kept reciters
    db.add_favorite_reciter(&FavoriteReciter {
        reciter_id: "mishary".to_owned(),
        rewayat_id: Some("hafs".to_owned()),
        created_at_ms: 100,
    })
    .expect("add mishary");
    db.add_favorite_reciter(&FavoriteReciter {
        reciter_id: "husary".to_owned(),
        rewayat_id: None,
        created_at_ms: 200,
    })
    .expect("add husary");

    let updated_favs = db
        .set_favorite_reciters_batch(&["mishary", "minshawi"], 500)
        .expect("batch set");
    assert_eq!(updated_favs.len(), 2);
    assert!(!db.is_favorite_reciter("husary").expect("husary removed"));
    let mishary = updated_favs
        .iter()
        .find(|f| f.reciter_id == "mishary")
        .expect("mishary kept");
    assert_eq!(mishary.created_at_ms, 100);
    assert_eq!(db.count_favorite_reciters().expect("count"), 2);

    // Loved Surahs: exact upload isolation (`lovedStore.ts::isSameLovedRecitation`)
    // 1. Love catalogue recitation (18, mishary, hafs)
    assert!(
        db.toggle_loved_recitation(18, Some("mishary"), Some("hafs"), None, 1000)
            .expect("love catalogue")
    );
    // 2. Love personal upload up-1 tagged with the SAME reciter & surah (and empty rewayat)
    assert!(
        db.toggle_loved_recitation(18, Some("mishary"), None, Some("up-1"), 1100)
            .expect("love upload 1")
    );
    // 3. Love a second personal upload up-2 also tagged with the SAME reciter & surah
    assert!(
        db.toggle_loved_recitation(18, Some("mishary"), None, Some("up-2"), 1200)
            .expect("love upload 2")
    );
    assert_eq!(db.list_favorite_surahs().expect("all 3 coexist").len(), 3);

    // Catalogue check with another rewayat ("warsh") MUST NOT falsely match upload rows!
    assert!(
        !db.is_loved_recitation(18, Some("mishary"), Some("warsh"), None)
            .expect("warsh must not match uploads")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary"), Some("hafs"), None)
            .expect("hafs loved")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary"), None, Some("up-1"))
            .expect("up-1 loved")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary"), None, Some("up-2"))
            .expect("up-2 loved")
    );

    // Unloving upload up-1 MUST NOT unlove catalogue or up-2!
    assert!(
        !db.toggle_loved_recitation(18, Some("mishary"), None, Some("up-1"), 1300)
            .expect("unlove up-1")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary"), Some("hafs"), None)
            .expect("catalogue untouched")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary"), None, Some("up-2"))
            .expect("up-2 untouched")
    );

    // Reciter merge remaps across favorites, loved, playlists, uploads, downloads
    let remap = db
        .remap_reciter_id("mishary", "mishary-canonical")
        .expect("remap");
    assert_eq!(remap.favorite_reciters_updated, 1);
    assert_eq!(remap.favorite_surahs_updated, 2);
    assert!(
        db.is_favorite_reciter("mishary-canonical")
            .expect("remapped fav")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary-canonical"), Some("hafs"), None)
            .expect("remapped loved")
    );

    // Clear all loved surahs
    assert_eq!(db.clear_favorite_surahs().expect("clear loved"), 2);
    assert!(db.list_favorite_surahs().expect("empty loved").is_empty());
}

#[test]
fn user_playlists_crud_dedup_exact_reorder_and_upload_cascade() {
    let db = UserDb::open_in_memory().expect("user db");

    // Playlist name validation & 12-color automatic picker
    assert!(validate_playlist_name("   ").is_err());
    assert!(validate_playlist_name(&"a".repeat(PLAYLIST_MAX_NAME_LENGTH + 1)).is_err());
    assert_eq!(
        validate_playlist_name("  Friday Reflections  ").expect("valid"),
        "Friday Reflections"
    );
    assert_eq!(pick_next_playlist_color(&[]), PLAYLIST_PREDEFINED_COLORS[0]);
    assert_eq!(
        pick_next_playlist_color(&[PLAYLIST_PREDEFINED_COLORS[0]]),
        PLAYLIST_PREDEFINED_COLORS[1]
    );
    // All 12 used wraps deterministically
    let all12: Vec<&str> = PLAYLIST_PREDEFINED_COLORS.to_vec();
    assert_eq!(
        pick_next_playlist_color(&all12),
        PLAYLIST_PREDEFINED_COLORS[0]
    );

    db.create_playlist(&UserPlaylist {
        id: "pl-friday".to_owned(),
        name: "Friday".to_owned(),
        description: None,
        color: PLAYLIST_PREDEFINED_COLORS[0].to_owned(),
        created_at_ms: 100,
        updated_at_ms: 100,
        item_count: 0,
    })
    .expect("create playlist");

    // Deduplicated adds: catalogue track + duplicate rejected + upload of SAME surah ALLOWED!
    assert!(
        db.add_playlist_track_dedup(
            &PlaylistTrack {
                id: "item-1".to_owned(),
                playlist_id: "pl-friday".to_owned(),
                surah_number: 18,
                reciter_id: "mishary".to_owned(),
                rewayat_id: Some("hafs".to_owned()),
                user_recitation_id: None,
                order_index: 0,
                added_at_ms: 101,
            },
            101,
        )
        .expect("add catalogue")
    );
    assert!(
        !db.add_playlist_track_dedup(
            &PlaylistTrack {
                id: "item-1-dup".to_owned(),
                playlist_id: "pl-friday".to_owned(),
                surah_number: 18,
                reciter_id: "mishary".to_owned(),
                rewayat_id: Some("hafs".to_owned()),
                user_recitation_id: None,
                order_index: 0,
                added_at_ms: 102,
            },
            102,
        )
        .expect("dup blocked")
    );
    assert!(
        db.add_playlist_track_dedup(
            &PlaylistTrack {
                id: "item-2".to_owned(),
                playlist_id: "pl-friday".to_owned(),
                surah_number: 18,
                reciter_id: "mishary".to_owned(),
                rewayat_id: Some("hafs".to_owned()),
                user_recitation_id: Some("up-1".to_owned()),
                order_index: 0,
                added_at_ms: 103,
            },
            103,
        )
        .expect("upload allowed alongside catalogue")
    );
    assert!(
        db.add_playlist_track_dedup(
            &PlaylistTrack {
                id: "item-3".to_owned(),
                playlist_id: "pl-friday".to_owned(),
                surah_number: 67,
                reciter_id: "husary".to_owned(),
                rewayat_id: Some("hafs".to_owned()),
                user_recitation_id: None,
                order_index: 0,
                added_at_ms: 104,
            },
            104,
        )
        .expect("add item-3")
    );
    assert_eq!(db.next_playlist_order_index("pl-friday").expect("next"), 3);

    // Newly added tracks appear at top (`ORDER BY order_index DESC`, DatabaseService.ts:357)
    let initial_desc = db.list_playlist_tracks("pl-friday").expect("initial desc");
    let initial_ids: Vec<&str> = initial_desc.iter().map(|t| t.id.as_str()).collect();
    assert_eq!(initial_ids, vec!["item-3", "item-2", "item-1"]);

    // Exact reorder including duplicate ID + partial list (omitted item-1 appended cleanly!)
    db.reorder_playlist_items("pl-friday", &["item-3", "item-3", "item-2"], 500)
        .expect("reorder");
    let reordered = db.list_playlist_tracks("pl-friday").expect("tracks");
    let ids: Vec<&str> = reordered.iter().map(|t| t.id.as_str()).collect();
    let indices: Vec<u32> = reordered.iter().map(|t| t.order_index).collect();
    assert_eq!(ids, vec!["item-3", "item-2", "item-1"]);
    assert_eq!(indices, vec![2, 1, 0]);
    assert_eq!(
        db.get_playlist("pl-friday")
            .expect("get pl")
            .expect("exists")
            .updated_at_ms,
        500
    );

    // Remove deleted uploads from all playlists
    assert_eq!(
        db.remove_playlist_items_for_uploads(&["up-1"])
            .expect("remove upload items"),
        1
    );
    assert_eq!(
        db.list_playlist_tracks("pl-friday").expect("after").len(),
        2
    );
}

#[test]
fn saved_adhkar_and_daily_tasbeeh_counts_prefix_and_wrapping() {
    let db = UserDb::open_in_memory().expect("user db");

    assert!(db.toggle_favorite_dhikr("75", 100).expect("fav on"));
    assert!(db.toggle_favorite_dhikr("82", 200).expect("fav on 2"));
    assert_eq!(db.count_favorite_adhkar().expect("count"), 2);
    assert!(!db.toggle_favorite_dhikr("75", 300).expect("fav off"));
    assert_eq!(db.count_favorite_adhkar().expect("count after"), 1);

    let ctx = LocalTimeContext {
        year: 2026,
        month: 6,
        day: 10,
        hour: 7,
        minute: 30,
        weekday: 3,
        tz_offset_seconds: 0,
    };
    let e1 = db
        .increment_adhkar_progress("morning-adhkar:75", &ctx, 2, true, 1000)
        .expect("tap 1");
    assert_eq!(e1.count, 1);
    assert!(!e1.completed);
    let e2 = db
        .increment_adhkar_progress("morning-adhkar:75", &ctx, 2, true, 1100)
        .expect("tap 2");
    assert_eq!(e2.count, 2);
    assert!(e2.completed);
    // Wrapping at target resets to 0!
    let e3 = db
        .increment_adhkar_progress("morning-adhkar:75", &ctx, 2, true, 1200)
        .expect("wrap");
    assert_eq!(e3.count, 0);
    assert!(!e3.completed);

    // Super-category prefix isolation
    db.set_tasbih_count("morning-adhkar:80", "2026-06-10", 3, 3, 1300)
        .expect("morning 80");
    db.set_tasbih_count("evening-adhkar:80", "2026-06-10", 1, 3, 1400)
        .expect("evening 80");
    let morning = db
        .list_tasbih_for_prefix("morning-adhkar:", "2026-06-10")
        .expect("prefix");
    assert_eq!(morning.len(), 2);
    assert!(
        morning
            .iter()
            .all(|p| p.dhikr_key.starts_with("morning-adhkar:"))
    );
}

#[test]
fn search_history_scoped_queries_and_typed_recent_search_items_for_m5() {
    let db = UserDb::open_in_memory().expect("user db");

    // Push with case-insensitive dedup + cap pruning
    db.push_search_history("quran", "Al-Kursi", None, 3, 100)
        .expect("p1");
    db.push_search_history("quran", "الرحمن", None, 3, 200)
        .expect("p2");
    db.push_search_history("quran", "Kahf", None, 3, 300)
        .expect("p3");
    db.push_search_history("adhkar", "morning", None, 10, 350)
        .expect("adhkar scope");

    // Case-insensitive repeat promotes "al-kursi" to front without adding a 4th item
    let promoted = db
        .push_search_history("quran", "al-kursi", None, 3, 400)
        .expect("promote");
    let qs: Vec<&str> = promoted.iter().map(|e| e.query.as_str()).collect();
    assert_eq!(qs, vec!["al-kursi", "Kahf", "الرحمن"]);

    // Pushing a 4th distinct query prunes the oldest ("الرحمن")
    let pruned = db
        .push_search_history("quran", "Yaseen", None, 3, 500)
        .expect("prune");
    let qs2: Vec<&str> = pruned.iter().map(|e| e.query.as_str()).collect();
    assert_eq!(qs2, vec!["Yaseen", "al-kursi", "Kahf"]);

    // Clearing "quran" leaves "adhkar" intact
    assert_eq!(db.clear_search_history("quran").expect("clear quran"), 3);
    assert!(
        db.list_search_history("quran", 10)
            .expect("empty quran")
            .is_empty()
    );
    assert_eq!(
        db.list_search_history("adhkar", 10)
            .expect("adhkar intact")
            .len(),
        1
    );

    // Typed RecentSearchItem (SearchView.tsx capped at MAX_RECENT_SEARCHES = 10)
    for i in 1..=12u32 {
        db.push_recent_search_item(&RecentSearchItem {
            kind: RecentSearchItemKind::Verse,
            target_id: format!("2:{i}"),
            positions: vec![1, 4],
            display_label: Some(format!("Al-Baqarah 2:{i}")),
            payload_json: None,
            timestamp_ms: i64::from(i) * 100,
        })
        .expect("push recent");
    }
    let recents = db.list_recent_search_items().expect("list recents");
    assert_eq!(recents.len(), RECENT_SEARCH_ITEMS_MAX);
    assert_eq!(recents[0].target_id, "2:12");
    assert_eq!(recents[0].positions, vec![1, 4]);
    assert!(
        db.remove_recent_search_item(RecentSearchItemKind::Verse, "2:12")
            .expect("remove")
    );
    assert_eq!(
        db.list_recent_search_items().expect("after remove").len(),
        9
    );
}

#[test]
fn uploaded_audio_organize_cascade_share_extension_and_orphan_detection() {
    let db = UserDb::open_in_memory().expect("user db");

    // 1. Custom reciter + untagged upload -> organize Surah mode -> organize Other mode
    db.upsert_custom_reciter(&CustomReciter {
        id: "cr-teacher".to_owned(),
        name: "Sheikh Ahmad".to_owned(),
        image_uri: None,
        created_at_ms: 100,
    })
    .expect("custom reciter");
    assert_eq!(
        db.get_custom_reciter("cr-teacher")
            .expect("get cr")
            .expect("exists")
            .name,
        "Sheikh Ahmad"
    );

    db.upsert_user_upload(&UserUpload {
        id: "up-1".to_owned(),
        local_path: "u1.mp3".to_owned(),
        original_filename: "voice_memo.mp3".to_owned(),
        title: None,
        reciter_id: None,
        custom_reciter_id: None,
        surah_number: None,
        start_verse: None,
        end_verse: None,
        duration_ms: Some(120_000),
        upload_type: None,
        category: None,
        rewayah: None,
        style: None,
        recording_type: None,
        is_personal: false,
        created_at_ms: 200,
        updated_at_ms: 200,
    })
    .expect("insert untagged");
    assert_eq!(db.list_untagged_user_uploads().expect("untagged").len(), 1);
    assert_eq!(db.count_user_uploads().expect("count"), 1);

    // Organize as Surah recitation
    let organized = db
        .organize_user_upload(
            "up-1",
            &UserUploadOrganizeUpdate {
                upload_type: FieldPatch::Set(UserUploadType::Surah),
                surah_number: FieldPatch::Set(18),
                start_verse: FieldPatch::Set(1),
                end_verse: FieldPatch::Set(10),
                custom_reciter_id: FieldPatch::Set("cr-teacher".to_owned()),
                rewayah: FieldPatch::Set("Hafs A'n Assem".to_owned()),
                style: FieldPatch::Set("murattal".to_owned()),
                recording_type: FieldPatch::Set(UploadRecordingType::Salah),
                is_personal: Some(true),
                ..Default::default()
            },
            300,
        )
        .expect("organize surah")
        .expect("present");
    assert_eq!(organized.upload_type, Some(UserUploadType::Surah));
    assert_eq!(organized.surah_number, Some(18));
    assert_eq!(organized.recording_type, Some(UploadRecordingType::Salah));
    assert_eq!(
        db.list_user_uploads_by_custom_reciter("cr-teacher")
            .expect("by cr")
            .len(),
        1
    );
    assert_eq!(
        db.list_user_uploads_by_type(UserUploadType::Surah)
            .expect("by type")
            .len(),
        1
    );

    // Invalid verse range (start > end) rejected!
    assert!(
        db.organize_user_upload(
            "up-1",
            &UserUploadOrganizeUpdate {
                start_verse: FieldPatch::Set(20),
                end_verse: FieldPatch::Set(5),
                ..Default::default()
            },
            350,
        )
        .is_err()
    );

    // Re-organize into "other" mode (title + category, clearing surah/verses)
    let other = db
        .organize_user_upload(
            "up-1",
            &UserUploadOrganizeUpdate {
                upload_type: FieldPatch::Set(UserUploadType::Other),
                title: FieldPatch::Set("Ramadan Qunoot Dua".to_owned()),
                category: FieldPatch::Set(UserUploadCategory::Dua),
                surah_number: FieldPatch::Clear,
                start_verse: FieldPatch::Clear,
                end_verse: FieldPatch::Clear,
                ..Default::default()
            },
            400,
        )
        .expect("organize other")
        .expect("present");
    assert_eq!(other.surah_number, None);
    assert_eq!(other.category, Some(UserUploadCategory::Dua));
    assert_eq!(db.list_other_user_uploads().expect("other").len(), 1);

    // @ai-start
    // A title over 100 chars is cut, as the RN text field does; saving never fails on it.
    let capped = db
        .organize_user_upload(
            "up-1",
            &UserUploadOrganizeUpdate {
                title: FieldPatch::Set("x".repeat(UPLOAD_OTHER_TITLE_MAX_LEN + 1)),
                ..Default::default()
            },
            450,
        )
        .expect("organize long title")
        .expect("present");
    assert_eq!(
        capped.title.as_deref(),
        Some("x".repeat(UPLOAD_OTHER_TITLE_MAX_LEN).as_str())
    );
    // @ai-end

    // 2. Orphan file detection + 7-day cadence + storage accounting
    let docs_dir = temp_path("uploads_docs");
    let uploads_dir = docs_dir.join(UPLOADS_SUBDIR);
    std::fs::create_dir_all(&uploads_dir).expect("mkdir uploads");
    std::fs::write(uploads_dir.join("u1.mp3"), vec![7u8; 2048]).expect("write tracked");
    std::fs::write(uploads_dir.join("stray_orphan.m4a"), vec![9u8; 512]).expect("write orphan");

    assert!(
        db.should_run_upload_orphan_check(10_000)
            .expect("first check")
    );
    db.mark_upload_orphan_check_ran(10_000).expect("mark ran");
    assert!(
        !db.should_run_upload_orphan_check(10_000 + UPLOAD_ORPHAN_CHECK_INTERVAL_MS - 1)
            .expect("within 7d")
    );
    assert!(
        db.should_run_upload_orphan_check(10_000 + UPLOAD_ORPHAN_CHECK_INTERVAL_MS + 1)
            .expect("after 7d")
    );

    let orphan_report = db
        .detect_orphan_upload_files(&uploads_dir)
        .expect("detect orphans");
    assert_eq!(orphan_report.tracked_file_count, 1);
    assert_eq!(orphan_report.tracked_total_bytes, 2048);
    assert_eq!(orphan_report.orphan_paths.len(), 1);
    assert!(orphan_report.orphan_paths[0].ends_with("stray_orphan.m4a"));
    assert_eq!(orphan_report.orphan_bytes, 512);
    assert_eq!(
        db.compute_uploads_storage_bytes(&docs_dir)
            .expect("storage"),
        2048
    );

    // 3. Large file soft warning boundary (100 MiB)
    assert!(!upload_requires_large_file_warning(
        UPLOAD_LARGE_FILE_WARNING_BYTES
    ));
    assert!(upload_requires_large_file_warning(
        UPLOAD_LARGE_FILE_WARNING_BYTES + 1
    ));

    // 4. ShareExtension handoff URL + JSON payload parsing, audio filtering, nonce dedup & post-import UX
    let handoff_url = "bayaan://dataUrl=bayaanShareKey?nonce=1111-2222#file";
    let (key, nonce, rtype) =
        parse_share_extension_handoff_url(handoff_url).expect("parse handoff url");
    assert_eq!(key, SHARE_EXTENSION_DEFAULTS_KEY);
    assert_eq!(nonce.as_deref(), Some("1111-2222"));
    assert_eq!(rtype.as_deref(), Some("file"));

    let payload_json = r#"[
        {"path":"/group/a.mp3","mimeType":"audio/mpeg","fileName":"a.mp3","fileSize":12345},
        {"path":"/group/photo.jpg","mimeType":"image/jpeg","fileName":"photo.jpg","fileSize":999},
        {"path":"/group/b.m4a","mimeType":"audio/x-m4a","fileName":"b.m4a","fileSize":54321}
    ]"#;
    let handoff =
        parse_share_extension_payload(payload_json, Some(handoff_url)).expect("parse payload");
    assert_eq!(handoff.app_group_id, SHARE_EXTENSION_APP_GROUP);
    assert_eq!(handoff.audio_files.len(), 2);
    assert_eq!(handoff.skipped_non_audio_count, 1);

    assert!(
        db.record_share_extension_handoff("ho-1", &handoff, 1000)
            .expect("record handoff")
    );
    // Duplicate nonce rejected cleanly (re-render guard)
    assert!(
        !db.record_share_extension_handoff("ho-1-dup", &handoff, 1001)
            .expect("dedup nonce")
    );
    let pending = db
        .list_pending_share_extension_handoffs()
        .expect("list pending");
    assert_eq!(pending.len(), 1);
    assert_eq!(pending[0].handoff.audio_files.len(), 2);
    assert!(
        db.mark_share_extension_handoff_processed("ho-1", 1500)
            .expect("mark processed")
    );
    assert!(
        db.list_pending_share_extension_handoffs()
            .expect("none pending")
            .is_empty()
    );

    assert_eq!(
        share_extension_post_import_action(&[]),
        ShareExtensionPostImportAction::None
    );
    assert_eq!(
        share_extension_post_import_action(&["up-1".to_owned()]),
        ShareExtensionPostImportAction::OpenOrganizeSheet {
            upload_id: "up-1".to_owned()
        }
    );
    assert_eq!(
        share_extension_post_import_action(&["up-1".to_owned(), "up-2".to_owned()]),
        ShareExtensionPostImportAction::NavigateToUploadsList { imported_count: 2 }
    );

    // 5. Deletion cascade across uploads + Loved + playlists + listening history
    db.toggle_loved_recitation(18, Some("mishary"), None, Some("up-1"), 500)
        .expect("love up-1");
    db.create_playlist(&UserPlaylist {
        id: "pl-u".to_owned(),
        name: "My Uploads".to_owned(),
        description: None,
        color: "#6366F1".to_owned(),
        created_at_ms: 500,
        updated_at_ms: 500,
        item_count: 0,
    })
    .expect("create pl");
    db.add_playlist_track_dedup(
        &PlaylistTrack {
            id: "pi-u1".to_owned(),
            playlist_id: "pl-u".to_owned(),
            surah_number: 0,
            reciter_id: "custom".to_owned(),
            rewayat_id: None,
            user_recitation_id: Some("up-1".to_owned()),
            order_index: 0,
            added_at_ms: 501,
        },
        501,
    )
    .expect("add upload to playlist");
    db.record_listening_history(
        &ListeningHistoryEntry {
            id: "lh-u1".to_owned(),
            reciter_id: "custom".to_owned(),
            rewayat_id: None,
            surah_number: None,
            position_ms: 30_000,
            duration_ms: 120_000,
            is_user_upload: true,
            user_recitation_id: Some("up-1".to_owned()),
            title_override: Some("Ramadan Qunoot Dua".to_owned()),
            artist_override: Some("Sheikh Ahmad".to_owned()),
            play_count: 1,
            updated_at_ms: 502,
        },
        true,
    )
    .expect("lh");

    let cascade = db
        .delete_user_uploads_cascade(&["up-1"])
        .expect("cascade delete");
    assert_eq!(cascade.uploads_deleted, 1);
    assert_eq!(cascade.loved_removed, 1);
    assert_eq!(cascade.playlist_items_removed, 1);
    assert_eq!(cascade.listening_history_removed, 1);
    assert_eq!(cascade.file_paths_to_delete, vec!["u1.mp3"]);
    assert_eq!(db.count_user_uploads().expect("0 uploads"), 0);
    assert!(db.list_favorite_surahs().expect("0 loved").is_empty());
    assert!(
        db.list_playlist_tracks("pl-u")
            .expect("0 tracks")
            .is_empty()
    );

    let _ = std::fs::remove_dir_all(&docs_dir);
}

#[test]
fn downloaded_surahs_per_reciter_clear_all_and_collection_counts() {
    let db = UserDb::open_in_memory().expect("user db");

    db.record_downloaded_surah(&DownloadedSurah {
        reciter_id: "mishary".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 18,
        local_path: "018_mishary_hafs.mp3".to_owned(),
        file_size_bytes: 5_000,
        downloaded_at_ms: 100,
    })
    .expect("dl 1");
    db.record_downloaded_surah(&DownloadedSurah {
        reciter_id: "mishary".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 36,
        local_path: "036_mishary_hafs.mp3".to_owned(),
        file_size_bytes: 3_000,
        downloaded_at_ms: 200,
    })
    .expect("dl 2");
    db.record_downloaded_surah(&DownloadedSurah {
        reciter_id: "husary".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 1,
        local_path: "001_husary_hafs.mp3".to_owned(),
        file_size_bytes: 1_000,
        downloaded_at_ms: 300,
    })
    .expect("dl 3");

    assert_eq!(db.count_downloaded_surahs().expect("count"), 3);
    assert_eq!(db.total_downloaded_surahs_bytes().expect("bytes"), 9_000);

    // Seed one item in each of the other 6 Collection categories to verify 7-category counts
    db.create_playlist(&UserPlaylist {
        id: "pl-1".to_owned(),
        name: "Daily".to_owned(),
        description: None,
        color: "#6366F1".to_owned(),
        created_at_ms: 1,
        updated_at_ms: 1,
        item_count: 0,
    })
    .expect("pl");
    db.add_favorite_reciter(&FavoriteReciter {
        reciter_id: "mishary".to_owned(),
        rewayat_id: None,
        created_at_ms: 1,
    })
    .expect("rec");
    db.toggle_loved_recitation(1, Some("mishary"), Some("hafs"), None, 1)
        .expect("loved");
    db.add_flat_bookmark(&FlatBookmark {
        id: "bm-1".to_owned(),
        verse_key: "1:1".to_owned(),
        surah_number: 1,
        ayah_number: 1,
        page_number: Some(1),
        label: None,
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1,
        updated_at_ms: 1,
    })
    .expect("bm");
    db.add_multi_verse_note(&MultiVerseNote {
        id: "n-1".to_owned(),
        verse_key: "1:1".to_owned(),
        surah_number: 1,
        ayah_number: 1,
        content: "Opening".to_owned(),
        verse_keys: vec![],
        tags: vec![],
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1,
        updated_at_ms: 1,
    })
    .expect("note");
    db.upsert_user_upload(&UserUpload {
        id: "u-1".to_owned(),
        local_path: "u1.mp3".to_owned(),
        original_filename: "u1.mp3".to_owned(),
        title: None,
        reciter_id: None,
        custom_reciter_id: None,
        surah_number: None,
        start_verse: None,
        end_verse: None,
        duration_ms: None,
        upload_type: None,
        category: None,
        rewayah: None,
        style: None,
        recording_type: None,
        is_personal: false,
        created_at_ms: 1,
        updated_at_ms: 1,
    })
    .expect("upload");

    assert_eq!(
        db.collection_counts().expect("counts"),
        CollectionCounts {
            playlists: 1,
            favorite_reciters: 1,
            downloads: 3,
            loved_surahs: 1,
            bookmarks: 1,
            notes: 1,
            uploads: 1,
        }
    );

    // Per-reciter delete removes only mishary's 2 downloads (sorted by surah)
    let removed_mishary = db
        .remove_downloaded_surahs_for_reciter("mishary")
        .expect("remove mishary");
    assert_eq!(removed_mishary.len(), 2);
    assert_eq!(removed_mishary[0].surah_number, 18);
    assert_eq!(removed_mishary[1].surah_number, 36);
    assert_eq!(db.count_downloaded_surahs().expect("1 left"), 1);

    // Clear all removes husary too
    let removed_all = db.clear_all_downloaded_surahs().expect("clear all");
    assert_eq!(removed_all.len(), 1);
    assert_eq!(removed_all[0].reciter_id, "husary");
    assert_eq!(db.count_downloaded_surahs().expect("0 left"), 0);
}

#[test]
fn non_surah_uploaded_audio_love_is_loved_list_unlove_and_cascade_delete() {
    let db = UserDb::open_in_memory().expect("open memory db");

    // Seed two non-surah ("other") uploads with `surah_number: None` (stored as 0 in favorite_surahs).
    for (id, file, title) in [
        ("upload-123", "dua_qunoot.mp3", "Dua Al-Qunoot"),
        ("upload-456", "khutbah.mp3", "Friday Khutbah"),
    ] {
        db.upsert_user_upload(&UserUpload {
            id: id.to_owned(),
            local_path: file.to_owned(),
            original_filename: file.to_owned(),
            title: Some(title.to_owned()),
            reciter_id: None,
            custom_reciter_id: None,
            surah_number: None,
            start_verse: None,
            end_verse: None,
            duration_ms: Some(180_000),
            upload_type: Some(UserUploadType::Other),
            category: Some(UserUploadCategory::Dua),
            rewayah: None,
            style: None,
            recording_type: None,
            is_personal: true,
            created_at_ms: 1_000,
            updated_at_ms: 1_000,
        })
        .expect("seed non-surah upload");
    }

    // 1. Catalogue tracks (no upload_id or whitespace-only upload_id) MUST still reject surah 0.
    assert!(matches!(
        db.is_loved_recitation(0, Some("mishary"), Some("hafs"), None),
        Err(BayaanError::InvalidSurah { surah: 0 })
    ));
    assert!(matches!(
        db.toggle_loved_recitation(0, Some("mishary"), Some("hafs"), Some("   "), 2_000),
        Err(BayaanError::InvalidSurah { surah: 0 })
    ));
    // Non-zero out-of-range surah number on an upload MUST still reject.
    assert!(matches!(
        db.toggle_loved_recitation(115, None, None, Some("upload-123"), 2_000),
        Err(BayaanError::InvalidSurah { surah: 115 })
    ));

    // 2. Non-surah upload (`surah_number = 0, user_recitation_id = Some("upload-123")`):
    //    initially not loved -> love -> is_loved -> list_loved -> unlove -> is_loved(false).
    assert!(
        !db.is_loved_recitation(0, None, None, Some("upload-123"))
            .expect("is_loved initially false")
    );
    assert!(
        db.toggle_loved_recitation(0, None, None, Some("upload-123"), 2_100)
            .expect("love non-surah upload")
    );
    assert!(
        db.is_loved_recitation(0, None, None, Some("upload-123"))
            .expect("is_loved true after toggle")
    );
    // Second non-surah upload via `add_favorite_surah` coexists cleanly with surah_number = 0.
    db.add_favorite_surah(&FavoriteSurah {
        id: "fav-upload:upload-456".to_owned(),
        surah_number: 0,
        reciter_id: None,
        rewayat_id: None,
        user_recitation_id: Some("upload-456".to_owned()),
        created_at_ms: 2_200,
    })
    .expect("add_favorite_surah non-surah upload");

    let loved = db.list_favorite_surahs().expect("list loved");
    assert_eq!(loved.len(), 2);
    assert_eq!(loved[0].user_recitation_id.as_deref(), Some("upload-456"));
    assert_eq!(loved[0].surah_number, 0);
    assert_eq!(loved[1].user_recitation_id.as_deref(), Some("upload-123"));
    assert_eq!(loved[1].surah_number, 0);

    // Unlove upload-123 leaves upload-456 untouched.
    assert!(
        !db.toggle_loved_recitation(0, None, None, Some("upload-123"), 2_300)
            .expect("unlove non-surah upload")
    );
    assert!(
        !db.is_loved_recitation(0, None, None, Some("upload-123"))
            .expect("is_loved false after unlove")
    );
    assert!(
        db.is_loved_recitation(0, None, None, Some("upload-456"))
            .expect("other upload stays loved")
    );

    // Re-love upload-123, then cascade-delete it and confirm loved row + upload row are cleaned.
    assert!(
        db.toggle_loved_recitation(0, None, None, Some("upload-123"), 2_400)
            .expect("re-love non-surah upload")
    );
    let report = db
        .delete_user_uploads_cascade(&["upload-123"])
        .expect("cascade delete non-surah upload");
    assert_eq!(report.uploads_deleted, 1);
    assert_eq!(report.loved_removed, 1);
    assert_eq!(report.file_paths_to_delete, vec!["dua_qunoot.mp3"]);
    assert!(
        !db.is_loved_recitation(0, None, None, Some("upload-123"))
            .expect("is_loved false after cascade delete")
    );
    assert_eq!(db.list_favorite_surahs().expect("1 loved remains").len(), 1);
}
