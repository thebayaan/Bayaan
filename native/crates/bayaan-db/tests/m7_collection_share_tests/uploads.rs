// @ai-generated
//! The user's own recordings.

use super::*;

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
