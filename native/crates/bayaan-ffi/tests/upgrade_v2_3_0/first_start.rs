// @ai-generated
//! What is there on the first start of the native app.

use super::*;

#[test]
fn everything_a_v2_3_0_user_saved_is_there_on_the_first_native_start() {
    let install = Install::new("full");
    install.fill();
    let engine = install.upgrade();
    let pref = |key: &str| engine.get_preference(key.to_owned()).expect("preference");

    // The annotations keep their rewayah.
    let bookmarks = engine.list_flat_bookmarks().expect("bookmarks");
    assert_eq!(bookmarks.len(), 15);
    let warsh = bookmarks.iter().find(|b| b.verse_key == "2:2");
    assert_eq!(warsh.map(|b| b.rewayah_id), Some(RewayahId::Warsh));
    assert_eq!(
        engine
            .list_annotated_highlights()
            .expect("highlights")
            .len(),
        5
    );
    let notes = engine.list_multi_verse_notes().expect("notes");
    assert_eq!(notes.len(), 6);
    assert!(notes.iter().any(|n| n.verse_keys == ["2:1", "2:2", "2:3"]));

    // The library.
    let playlists = engine.list_playlists().expect("playlists");
    assert_eq!(playlists.iter().map(|p| p.item_count).sum::<u32>(), 6);
    assert_eq!(engine.list_favorite_adhkar().expect("adhkar").len(), 2);
    let favorites = engine.list_favorite_reciters().expect("reciters");
    assert_eq!(favorites[0].reciter_id, "reciter-2");
    let loved = engine.list_favorite_surahs().expect("loved");
    assert_eq!(loved.len(), 2);
    assert_eq!(
        loved[1].user_recitation_id.as_deref(),
        Some("user-recitation-1")
    );
    assert_eq!(engine.list_user_uploads().expect("uploads").len(), 3);
    let downloads = engine.list_downloaded_surahs().expect("downloads");
    assert_eq!(downloads.len(), 1);
    assert_eq!(downloads[0].local_path, "reciter-1_reciter-1-hafs_2.mp3");
    assert_eq!(downloads[0].file_size_bytes, 10);

    // Where the user stopped listening and reading.
    let history = engine.list_listening_history(50).expect("history");
    assert_eq!(history.len(), 2);
    assert_eq!(history[0].position_ms, 3_600_000);
    let session: Value =
        serde_json::from_str(&pref("bayaan.mainPlayerSession.v1").expect("queue")).expect("json");
    assert_eq!(session["tracks"].as_array().map(Vec::len), Some(3));
    assert_eq!(session["currentIndex"], 1);
    assert_eq!(session["positionMs"], 3_600_500);
    assert_eq!(session["repeatModeRaw"], "all");
    let reading = engine.get_mushaf_session_state().expect("session");
    assert_eq!(reading.map(|s| s.page), Some(293));
    assert_eq!(engine.list_recent_reads().expect("reads").len(), 2);

    // The settings.
    let settings = engine.get_app_settings().expect("settings");
    assert_eq!(settings.mushaf_script, MushafScript::IndoPak);
    assert_eq!(settings.reading_theme_id, "sand");
    assert_eq!(settings.dark_reading_theme_id, "dark-amber");
    assert_eq!(settings.appearance_mode, "dark");
    assert_eq!(settings.default_reciter_id.as_deref(), Some("reciter-2"));
    assert_eq!(settings.active_translation_ids, ["clear-quran"]);
    assert_eq!(settings.active_tafseer_id.as_deref(), Some("16"));
    assert_eq!(settings.view_mode, "list");
    assert_eq!(settings.page_design, "fullscreen");
    assert!(!settings.tajweed_enabled);
    assert!(!settings.analytics_consent);
    assert_eq!(pref("ui.accentColor").as_deref(), Some("Green"));
    assert_eq!(pref("browseSortOption").as_deref(), Some("revelation"));
    assert_eq!(
        pref("reciterPreferences:reciter-1").as_deref(),
        Some("reciter-1-hafs")
    );
}

#[test]
fn a_bookmark_still_in_the_write_ahead_log_is_imported() {
    let install = Install::new("wal");
    let live = install.0.join("live.db");
    std::fs::copy(Install::golden("verse-annotations.db"), &live).expect("golden database");
    let db = Connection::open(&live).expect("open");
    db.pragma_update(None, "journal_mode", "WAL").expect("wal");
    db.execute(
        "INSERT INTO bookmarks (id, verse_key, surah_number, ayah_number, created_at, rewayah_id)
         VALUES ('new', '3:3', 3, 3, 1791410422999, 'hafs')",
        [],
    )
    .expect("bookmark");
    // The files as they stand when the system kills the app.
    let source = install.sqlite("verse-annotations.db");
    std::fs::copy(&live, &source).expect("database");
    std::fs::copy(
        install.0.join("live.db-wal"),
        install.sqlite("verse-annotations.db-wal"),
    )
    .expect("log");
    drop(db);
    let saved = |name: &str| std::fs::read(install.sqlite(name)).expect("saved by the old app");
    let before = [
        saved("verse-annotations.db"),
        saved("verse-annotations.db-wal"),
    ];

    let engine = install.upgrade();
    // Android calls this at every start, before the import.
    #[expect(deprecated)]
    engine
        .configure_rn_sqlite_dir(install.0.join("Documents/SQLite").to_string_lossy().into())
        .expect("timings of the old app");
    let after = [
        saved("verse-annotations.db"),
        saved("verse-annotations.db-wal"),
    ];
    assert!(before == after, "the old app's files were written to");
    let bookmarks = engine.list_flat_bookmarks().expect("bookmarks");
    assert!(bookmarks.iter().any(|b| b.id == "new"));
    assert_eq!(bookmarks.len(), 16);
}
