// @ai-generated
//! Annotations, playlists, downloads, uploads and share cards.

use super::*;

#[test]
fn m7_collection_annotations_loved_playlists_downloads_uploads_and_studio_share() -> TestResult {
    let temp = TempDirGuard::new("m7")?;
    let docs_dir = temp.path().join("Documents");
    let caches_dir = temp.path().join("Caches");
    let uploads_dir = docs_dir.join("user-recitations");
    fs::create_dir_all(&uploads_dir)?;
    fs::create_dir_all(&caches_dir)?;

    let engine = BayaanEngine::in_memory()?;

    // 1. Strict Flat Bookmarks (zero folders), 5-color Highlights, Multi-Verse Notes, Batch Apply.
    let bm = FfiFlatBookmark {
        id: "bm_1".to_owned(),
        verse_key: "2:255".to_owned(),
        surah_number: 2,
        ayah_number: 255,
        page_number: Some(42),
        label: Some("Ayat al-Kursi".to_owned()),
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1000,
        updated_at_ms: 1000,
    };
    assert!(engine.add_flat_bookmark(bm)?);
    assert!(engine.is_flat_bookmarked("2:255".to_owned())?);
    assert_eq!(engine.list_flat_bookmarks()?.len(), 1);
    assert_eq!(engine.flat_bookmarks_for_surah(2)?.len(), 1);

    let hl = engine.upsert_annotated_highlight(FfiAnnotatedHighlight {
        id: "hl_1".to_owned(),
        verse_key: "2:255".to_owned(),
        surah_number: 2,
        ayah_number: 255,
        color: FfiHighlightColor::Yellow,
        page_number: Some(42),
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1100,
        updated_at_ms: 1100,
    })?;
    assert_eq!(hl.color, FfiHighlightColor::Yellow);
    assert_eq!(engine.annotated_highlights_for_surah(2)?.len(), 1);

    // Atomic batch annotation changes.
    engine.apply_annotation_changes(
        FfiAnnotationBatchChanges {
            remove_bookmarks: Vec::new(),
            add_bookmarks: vec![FfiAnnotationBatchBookmark {
                verse_key: "2:256".to_owned(),
                page_number: Some(42),
                label: None,
                rewayah_id: RewayahId::Hafs,
            }],
            remove_highlights: Vec::new(),
            upsert_highlights: vec![FfiAnnotationBatchHighlight {
                verse_key: "2:256".to_owned(),
                color: FfiHighlightColor::Green,
                page_number: Some(42),
                rewayah_id: RewayahId::Hafs,
                created_at_of: None,
            }],
        },
        1200,
    )?;
    assert!(engine.is_flat_bookmarked("2:256".to_owned())?);
    assert_eq!(engine.list_annotated_highlights()?.len(), 2);

    // Multi-verse note covering 2:255 and 2:256.
    engine.add_multi_verse_note(FfiMultiVerseNote {
        id: "note_1".to_owned(),
        verse_key: "2:255".to_owned(),
        surah_number: 2,
        ayah_number: 255,
        content: "Greatest verse and no compulsion in religion".to_owned(),
        verse_keys: vec!["2:255".to_owned(), "2:256".to_owned()],
        tags: vec!["aqidah".to_owned()],
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1300,
        updated_at_ms: 1300,
    })?;
    assert_eq!(
        engine.multi_verse_notes_count_for_verse("2:256".to_owned())?,
        1
    );
    assert!(engine.update_note_content(
        "note_1".to_owned(),
        "Updated reflection".to_owned(),
        1400
    )?);
    let note = engine
        .get_multi_verse_note("note_1".to_owned())?
        .ok_or("expected note")?;
    assert_eq!(note.content, "Updated reflection");
    assert_eq!(
        engine
            .multi_verse_notes_for_verse("2:256".to_owned())?
            .len(),
        1
    );
    assert_eq!(engine.multi_verse_notes_for_surah(2)?.len(), 1);

    let bundle = engine.annotations_for_surah(2)?;
    assert_eq!(bundle.bookmarks.len(), 2);
    assert_eq!(bundle.highlights.len(), 2);
    assert_eq!(bundle.notes.len(), 1);

    // 2. Favorite reciters batch + Loved upload isolation + Playlists dedup/color/validation.
    engine
        .set_favorite_reciters_batch(vec!["reciter_a".to_owned(), "reciter_b".to_owned()], 2000)?;
    assert!(engine.toggle_loved_recitation(
        18,
        Some("reciter_a".to_owned()),
        Some("hafs".to_owned()),
        None,
        2100
    )?);
    assert!(engine.is_loved_recitation(
        18,
        Some("reciter_a".to_owned()),
        Some("hafs".to_owned()),
        None
    )?);
    // Upload for the same surah+reciter is strictly isolated from catalog Loved state!
    assert!(!engine.is_loved_recitation(
        18,
        Some("reciter_a".to_owned()),
        Some("hafs".to_owned()),
        Some("upload_1".to_owned())
    )?);
    assert!(engine.toggle_loved_recitation(
        18,
        Some("reciter_a".to_owned()),
        Some("hafs".to_owned()),
        Some("upload_1".to_owned()),
        2200
    )?);

    let next_color = engine.pick_next_playlist_color(Vec::new());
    assert!(next_color.starts_with('#'));
    assert_eq!(
        engine.validate_playlist_name("  Friday Mix  ".to_owned())?,
        "Friday Mix"
    );
    assert!(engine.validate_playlist_name("   ".to_owned()).is_err());

    engine.create_playlist(FfiUserPlaylist {
        id: "pl_1".to_owned(),
        name: "Friday Mix".to_owned(),
        description: None,
        color: next_color,
        created_at_ms: 2300,
        updated_at_ms: 2300,
        item_count: 0,
    })?;
    let pl_track = FfiPlaylistTrack {
        id: "pt_1".to_owned(),
        playlist_id: "pl_1".to_owned(),
        surah_number: 18,
        reciter_id: "reciter_a".to_owned(),
        rewayat_id: Some("hafs".to_owned()),
        user_recitation_id: Some("upload_1".to_owned()),
        order_index: 0,
        added_at_ms: 2400,
    };
    assert!(engine.add_playlist_track_dedup(pl_track.clone(), 2400)?);
    assert!(!engine.add_playlist_track_dedup(
        FfiPlaylistTrack {
            id: "pt_2".to_owned(),
            ..pl_track
        },
        2500
    )?);

    // 3. Downloads grouping (1 -> SingleTrack, >=2 -> ReciterGroup), queues, deletion & storage bar.
    let dl_dir = docs_dir.join("downloads");
    fs::create_dir_all(&dl_dir)?;
    let f1 = dl_dir.join("reciter_a_hafs_001.mp3");
    let f2 = dl_dir.join("reciter_a_hafs_018.mp3");
    let f3 = dl_dir.join("reciter_b_hafs_067.mp3");
    fs::write(&f1, vec![0u8; 4096])?;
    fs::write(&f2, vec![0u8; 8192])?;
    fs::write(&f3, vec![0u8; 2048])?;

    engine.upsert_downloaded_surah(FfiDownloadedSurah {
        reciter_id: "reciter_a".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 18,
        local_path: "downloads/reciter_a_hafs_018.mp3".to_owned(),
        file_size_bytes: 8192,
        downloaded_at_ms: 3000,
    })?;
    engine.upsert_downloaded_surah(FfiDownloadedSurah {
        reciter_id: "reciter_a".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 1,
        local_path: "downloads/reciter_a_hafs_001.mp3".to_owned(),
        file_size_bytes: 4096,
        downloaded_at_ms: 3100,
    })?;
    engine.upsert_downloaded_surah(FfiDownloadedSurah {
        reciter_id: "reciter_b".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 67,
        local_path: "downloads/reciter_b_hafs_067.mp3".to_owned(),
        file_size_bytes: 2048,
        downloaded_at_ms: 3200,
    })?;

    let rows = engine.group_downloads_for_view()?;
    assert_eq!(rows.len(), 2);
    assert!(rows.iter().any(|r| matches!(
        r,
        FfiDownloadsListRow::ReciterGroup { group }
            if group.reciter_id == "reciter_a" && group.download_count == 2
    )));
    assert!(rows.iter().any(|r| matches!(
        r,
        FfiDownloadsListRow::SingleTrack { reciter_id, .. } if reciter_id == "reciter_b"
    )));

    let sorted_a = engine.downloads_for_reciter_sorted("reciter_a".to_owned())?;
    assert_eq!(
        sorted_a.iter().map(|d| d.surah_number).collect::<Vec<_>>(),
        vec![1, 18]
    );

    let docs_str = docs_dir.to_string_lossy().into_owned();
    let rotated = engine.build_reciter_downloads_queue_from_track(
        "reciter_a".to_owned(),
        18,
        "hafs".to_owned(),
        docs_str.clone(),
    )?;
    assert_eq!(
        rotated.iter().map(|q| q.surah_number).collect::<Vec<_>>(),
        vec![18, 1]
    );

    let shuffled = engine.build_downloads_shuffle_queue(None, docs_str.clone(), 99)?;
    assert_eq!(shuffled.len(), 3);
    assert_eq!(
        engine.compute_downloads_storage_bytes(docs_str.clone())?,
        14336
    );

    // Cache safe clear preserves protected entries (`bayaan-car`, `io.sentry`, `sentry`, `com.apple.nsurlsessiond`).
    fs::create_dir_all(caches_dir.join("bayaan-car"))?;
    fs::write(caches_dir.join("bayaan-car/cover.png"), vec![1u8; 512])?;
    fs::write(caches_dir.join("temp_thumb.jpg"), vec![2u8; 1024])?;
    let caches_str = caches_dir.to_string_lossy().into_owned();
    assert_eq!(engine.compute_cache_storage_bytes(caches_str.clone()), 1024);
    assert_eq!(engine.clear_cache_directory_safe(caches_str)?, 1024);
    assert!(caches_dir.join("bayaan-car/cover.png").exists());

    let bar = engine.compute_storage_bar_segments(FfiStorageUsageBreakdownInput {
        downloads_bytes: 1_000,
        uploads_bytes: 500,
        cache_bytes: 500,
        device_total_bytes: 100_000_000,
        device_free_bytes: 50_000_000,
        other_apps_bytes: 49_998_000,
    });
    assert!(bar.downloads_pct >= 2.0);
    let total_pct =
        bar.other_apps_pct + bar.downloads_pct + bar.uploads_pct + bar.cache_pct + bar.free_pct;
    assert!((total_pct - 100.0).abs() < 0.01);

    // 4. Uploads organize, orphan detection, ShareExtension handoff, cascade deletion & 7-category counts.
    let up_file = uploads_dir.join("rec_1.mp3");
    let orphan_file = uploads_dir.join("orphan.mp3");
    fs::write(&up_file, vec![3u8; 3000])?;
    fs::write(&orphan_file, vec![4u8; 700])?;
    engine.upsert_user_upload(FfiUserUpload {
        id: "upload_1".to_owned(),
        local_path: "user-recitations/rec_1.mp3".to_owned(),
        original_filename: "rec_1.mp3".to_owned(),
        title: Some("Original".to_owned()),
        reciter_id: Some("reciter_a".to_owned()),
        custom_reciter_id: None,
        surah_number: Some(18),
        start_verse: None,
        end_verse: None,
        duration_ms: Some(45_000),
        rewayah: Some("hafs".to_owned()),
        style: None,
        is_personal: true,
        upload_type: Some(FfiUserUploadType::Surah),
        category: None,
        recording_type: None,
        created_at_ms: 4000,
        updated_at_ms: 4000,
    })?;
    engine.record_listening_history(
        FfiListeningHistoryEntry {
            id: "lh_upload_1".to_owned(),
            reciter_id: "reciter_a".to_owned(),
            rewayat_id: Some("hafs".to_owned()),
            surah_number: Some(18),
            position_ms: 10_000,
            duration_ms: 45_000,
            is_user_upload: true,
            user_recitation_id: Some("upload_1".to_owned()),
            title_override: None,
            artist_override: None,
            play_count: 1,
            updated_at_ms: 4100,
        },
        // @ai-start
        // The upload's own play makes its row; a position report alone does not, as in RN.
        true,
        // @ai-end
    )?;

    // Exact 7-category Collection counts (zero Highlights category).
    let counts = engine.collection_counts()?;
    assert_eq!(counts.playlists, 1);
    assert_eq!(counts.favorite_reciters, 2);
    assert_eq!(counts.downloads, 3);
    assert_eq!(counts.loved_surahs, 2);
    assert_eq!(counts.bookmarks, 2);
    assert_eq!(counts.notes, 1);
    assert_eq!(counts.uploads, 1);

    let organized = engine
        .organize_user_upload(
            "upload_1".to_owned(),
            FfiUserUploadOrganizeUpdate {
                upload_type: FfiUploadTypePatch::Set {
                    value: FfiUserUploadType::Other,
                },
                title: FfiStringPatch::Set {
                    value: "Jumuah Khutbah".to_owned(),
                },
                category: FfiUploadCategoryPatch::Set {
                    value: FfiUserUploadCategory::Lecture,
                },
                surah_number: FfiU16Patch::Clear,
                ..FfiUserUploadOrganizeUpdate::default()
            },
            4200,
        )?
        .ok_or("expected organized upload")?;
    assert_eq!(organized.upload_type, Some(FfiUserUploadType::Other));
    assert_eq!(organized.title.as_deref(), Some("Jumuah Khutbah"));
    assert_eq!(engine.list_other_user_uploads()?.len(), 1);

    let orphan_report = engine.detect_orphan_upload_files(docs_str.clone())?;
    assert_eq!(orphan_report.orphan_paths.len(), 1);
    assert_eq!(orphan_report.orphan_bytes, 700);
    assert_eq!(orphan_report.tracked_file_count, 1);
    assert!(engine.upload_requires_large_file_warning(101 * 1024 * 1024));
    assert!(!engine.upload_requires_large_file_warning(10 * 1024 * 1024));

    // ShareExtension handoff parsing + nonce dedup + post-import routing.
    let handoff = engine.parse_share_extension_handoff(
        Some("bayaan://dataUrl=bayaanShareKey?nonce=abc-123".to_owned()),
        r#"[{"path":"/tmp/clip.mp3","mimeType":"audio/mpeg","fileName":"clip.mp3","fileSize":1234},{"path":"/tmp/pic.png","mimeType":"image/png"}]"#.to_owned(),
    )?;
    assert_eq!(handoff.audio_files.len(), 1);
    assert_eq!(handoff.skipped_non_audio_count, 1);
    assert!(engine.record_share_extension_handoff("h1".to_owned(), handoff.clone(), 5000)?);
    assert!(!engine.record_share_extension_handoff("h2".to_owned(), handoff, 5001)?);
    assert_eq!(engine.list_pending_share_extension_handoffs()?.len(), 1);
    assert!(engine.mark_share_extension_handoff_processed("h1".to_owned(), 5002)?);
    assert!(engine.list_pending_share_extension_handoffs()?.is_empty());
    assert_eq!(
        engine.share_extension_post_import_action(vec!["upload_1".to_owned()]),
        FfiShareExtensionPostImportAction::OpenOrganizeSheet {
            upload_id: "upload_1".to_owned(),
        }
    );

    // Cascade deletion cleans up Loved, Playlist tracks, and Listening History!
    let cascade = engine.delete_user_uploads_cascade(vec!["upload_1".to_owned()])?;
    assert_eq!(cascade.uploads_deleted, 1);
    assert_eq!(cascade.loved_removed, 1);
    assert_eq!(cascade.playlist_items_removed, 1);
    assert_eq!(cascade.listening_history_removed, 1);

    // Delete reciter downloads & files.
    let del_report = engine.delete_reciter_downloads_and_files("reciter_a".to_owned(), docs_str)?;
    assert_eq!(del_report.deleted_files, 2);
    assert!(!f1.exists() && !f2.exists());
    assert!(f3.exists());

    // 5. Share Card Studio (2 themes #f4f3ec/#050b10, dynamic-height 1080px, URLs & citations).
    let light_colors = studio_share_card_colors(false);
    let dark_colors = studio_share_card_colors(true);
    assert_eq!(light_colors.background_hex, "#f4f3ec");
    assert_eq!(dark_colors.background_hex, "#050b10");
    assert_eq!(studio_qcf_surah_name_char(1).as_deref(), Some("\u{FC45}"));
    assert_eq!(
        studio_add_verse_marker("قل هو الله أحد ١".to_owned()),
        "قل هو الله أحد \u{06DD}١"
    );
    assert_eq!(
        studio_add_verse_marker("قل هو الله أحد \u{06DD}١".to_owned()),
        "قل هو الله أحد \u{06DD}١"
    );

    let studio_plan = plan_studio_share_card(FfiStudioShareCardRequest {
        verses: vec![
            FfiStudioVerseEntry {
                surah_number: 1,
                verse_key: "1:1".to_owned(),
                text: "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ ١".to_owned(),
                basmallah_text: Some("بِسۡمِ ٱللَّهِ".to_owned()),
            },
            FfiStudioVerseEntry {
                surah_number: 2,
                verse_key: "2:255".to_owned(),
                text: "ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ ٱلۡحَيُّ ٱلۡقَيُّومُ ٢٥٥".to_owned(),
                basmallah_text: Some("بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ".to_owned()),
            },
        ],
        canvas_width: 1080.0,
        is_dark_mode: false,
        show_watermark: true,
        show_basmallah: true,
        rewayah_slug: "warsh".to_owned(),
        rewayah_short_label: Some("Warsh".to_owned()),
        watermark_text: "Bayaan".to_owned(),
        metrics: FfiStudioHostMetrics::default(),
    });
    assert!((studio_plan.width - 1080.0).abs() < 0.01);
    assert!((studio_plan.content_width - 960.0).abs() < 0.01);
    assert_eq!(studio_plan.colors.background_hex, "#f4f3ec");
    assert_eq!(studio_plan.sections.len(), 2);
    // Surah 1 excludes Basmallah; Surah 2 includes Basmallah with OpenType basm=1!
    assert!(studio_plan.sections[0].basmallah.is_none());
    let basm = studio_plan.sections[1]
        .basmallah
        .as_ref()
        .ok_or("expected basmallah on surah 2")?;
    assert!(basm.opentype_basm_feature);
    assert!(studio_plan.sections[1].name_recolor_src_in);
    assert!(
        studio_plan.sections[1]
            .verse_runs
            .iter()
            .any(|r| r.is_ayah_space)
    );
    // Non-Hafs Warsh label rendered above centered watermark.
    assert_eq!(
        studio_plan.rewayah_label.as_ref().map(|r| r.text.as_str()),
        Some("Warsh")
    );
    assert!(studio_plan.watermark.is_some());

    // Rewayah-aware engine helper populates short label & canonical slug automatically.
    let warsh_plan = engine.plan_studio_share_card_for_rewayah(
        RewayahId::Warsh,
        FfiStudioShareCardRequest {
            verses: vec![FfiStudioVerseEntry {
                surah_number: 112,
                verse_key: "112:1".to_owned(),
                text: "قُلۡ هُوَ ٱللَّهُ أَحَدٌ ١".to_owned(),
                basmallah_text: None,
            }],
            canvas_width: 1080.0,
            is_dark_mode: true,
            show_watermark: true,
            show_basmallah: true,
            rewayah_slug: String::new(),
            rewayah_short_label: None,
            watermark_text: "Bayaan".to_owned(),
            metrics: FfiStudioHostMetrics::default(),
        },
    );
    assert_eq!(warsh_plan.colors.background_hex, "#050b10");
    assert!(warsh_plan.rewayah_label.is_some());

    // App-wide URL & Share-as-Text builders.
    assert_eq!(
        share_reciter_url("alafasy".to_owned()),
        "https://app.thebayaan.com/reciter/alafasy"
    );
    assert_eq!(
        share_recitation_url("alafasy".to_owned(), 18, Some("warsh".to_owned()), Some(42)),
        "https://app.thebayaan.com/reciter/alafasy/18?rewayah=warsh&t=42"
    );
    assert_eq!(
        share_surah_url(18, Some(10)),
        "https://app.thebayaan.com/quran/18?v=10"
    );
    let verse_url = share_verse_url(2, 255, true, Some("warsh".to_owned()));
    assert_eq!(
        verse_url,
        "https://app.thebayaan.com/quran/2/255?theme=light&rewayah=warsh"
    );
    assert_eq!(
        share_anchor_url("2:255:3".to_owned(), false, Some("warsh".to_owned())).as_deref(),
        Some("https://app.thebayaan.com/quran/2/255?rewayah=warsh&word=3")
    );
    assert_eq!(
        share_mushaf_url(42, true),
        "https://app.thebayaan.com/mushaf/42?theme=light"
    );
    assert_eq!(
        share_adhkar_url("morning-adhkar".to_owned()),
        "https://app.thebayaan.com/adhkar/morning-adhkar"
    );
    assert_eq!(
        share_dhikr_url("morning-adhkar".to_owned(), "d1".to_owned()),
        "https://app.thebayaan.com/adhkar/morning-adhkar/d1"
    );
    assert_eq!(
        share_infer_content_type(verse_url.clone()),
        FfiShareUrlContentType::Verse
    );
    assert_eq!(share_extract_surah_id_from_url(verse_url), Some(2));
    assert_eq!(
        share_format_quran_text_citation(
            "2:255".to_owned(),
            Some("warsh".to_owned()),
            Some("Warsh".to_owned())
        ),
        "Quran 2:255 \u{00B7} Warsh"
    );
    let share_msg = share_format_as_text_message(
        vec!["ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ".to_owned()],
        Some("Allah - there is no deity except Him.".to_owned()),
        "2:255".to_owned(),
        Some("hafs".to_owned()),
        None,
    );
    assert!(share_msg.ends_with("-- Quran 2:255"));

    Ok(())
}
