// @ai-generated
//! Rules that hold across search, Home and the collection.

use super::*;

#[test]
fn m5_m6_m7_repair_r1_end_to_end_remediation_invariants() -> TestResult {
    let temp = TempDirGuard::new("r1_invariants")?;
    let docs_dir = temp.path().join("Documents");
    fs::create_dir_all(&docs_dir)?;
    let user_db_path = temp.path().join("user.db");

    let bayaan_data =
        PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../ios/BayaanApp/Resources/bayaan_data");
    if !bayaan_data.is_dir() {
        eprintln!(
            "skipping external fixture test (path not present in CI): ios/BayaanApp/Resources/bayaan_data"
        );
        return Ok(());
    }

    let engine = BayaanEngine::open_fast(
        bayaan_data.to_string_lossy().into_owned(),
        Some(user_db_path.to_string_lossy().into_owned()),
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )?;

    // ── M5-B1: build_surah_list_items sorts surah_ids_override for Asc/Desc/Revelation ──
    let subset = vec![1, 2, 18, 96, 114];
    let desc_built =
        engine.build_surah_list_items(FfiSurahSortMode::Desc, Some(subset.clone()), true, 1, false);
    let desc_ids: Vec<u16> = desc_built
        .items
        .iter()
        .flat_map(|row| match row {
            FfiSurahListRow::SurahRow { surah_ids, .. } => surah_ids.clone(),
            FfiSurahListRow::JuzHeader { .. } => Vec::new(),
        })
        .collect();
    assert_eq!(desc_ids, vec![114, 96, 18, 2, 1]);

    let rev_built = engine.build_surah_list_items(
        FfiSurahSortMode::Revelation,
        Some(subset.clone()),
        true,
        1,
        true,
    );
    let rev_ids: Vec<u16> = rev_built
        .items
        .iter()
        .flat_map(|row| match row {
            FfiSurahListRow::SurahRow { surah_ids, .. } => surah_ids.clone(),
            FfiSurahListRow::JuzHeader { .. } => Vec::new(),
        })
        .collect();
    assert_eq!(rev_ids.first().copied(), Some(96)); // Al-'Alaq revealed first
    assert!(rev_built.sticky_indices.is_empty());

    let relevance_built =
        engine.build_surah_list_items_preserving_order(vec![18, 1, 114], true, 1, false);
    let rel_ids: Vec<u16> = relevance_built
        .items
        .iter()
        .flat_map(|row| match row {
            FfiSurahListRow::SurahRow { surah_ids, .. } => surah_ids.clone(),
            FfiSurahListRow::JuzHeader { .. } => Vec::new(),
        })
        .collect();
    assert_eq!(rel_ids, vec![18, 1, 114]);

    // ── M5-B2: get_reciter_by_slug resolves RECITER_MERGES (`yaser-salamah` -> `yasser-salamah`) ──
    let merged = engine
        .get_reciter_by_slug("yaser-salamah".to_owned())?
        .ok_or("expected yaser-salamah to resolve via RECITER_MERGES")?;
    assert_eq!(merged.slug, "yasser-salamah");
    assert!(!merged.rewayat.is_empty());

    // ── M5-B3 & M5-M4: Canonical Qira'at registry & exact filtering across all 224 reciters ──
    let teachers = engine.qiraat_teachers();
    assert_eq!(teachers.len(), 10);
    assert_eq!(teachers[0].key, "Nafi'");
    assert_eq!(teachers[4].key, "Asim");
    assert_eq!(teachers[9].key, "Khalaf al-Bazzar");

    let yaqub_students = engine.qiraat_students_for_teacher("Ya'qub".to_owned())?;
    assert!(yaqub_students.iter().any(|s| s == "Ruwais and Rawh"));
    let yaqub_reciters = engine.browse_reciters(
        FfiBrowseRecitersFilter {
            teacher: Some("Ya'qub".to_owned()),
            student: Some("Ruwais and Rawh".to_owned()),
            ..FfiBrowseRecitersFilter::default()
        },
        false,
        None,
    )?;
    assert_eq!(yaqub_reciters.len(), 2);

    let abu_amr_duri = engine.browse_reciters(
        FfiBrowseRecitersFilter {
            teacher: Some("Abu Amr".to_owned()),
            student: Some("Al-Duri".to_owned()),
            ..FfiBrowseRecitersFilter::default()
        },
        false,
        None,
    )?;
    assert_eq!(abu_amr_duri.len(), 5);
    assert!(
        abu_amr_duri
            .iter()
            .all(|r| !r.name.contains("Abdulrasheed Soufi")),
        "Abdulrasheed Soufi only recites Assosi and must NOT match Abu Amr / Al-Duri"
    );

    let ibn_kathir_qunbul = engine.browse_reciters(
        FfiBrowseRecitersFilter {
            teacher: Some("Ibn Kathir".to_owned()),
            student: Some("Qunbul".to_owned()),
            ..FfiBrowseRecitersFilter::default()
        },
        false,
        None,
    )?;
    assert_eq!(ibn_kathir_qunbul.len(), 1);
    assert!(
        ibn_kathir_qunbul
            .iter()
            .all(|r| !r.name.contains("Mohammad Al-Abdullah")),
        "Albizi and Qunbol alias maps to Al-Bazzi, not Qunbul"
    );

    let chips = engine.available_rewayat_chips()?;
    assert!(!chips.is_empty());
    assert!(chips.iter().all(|c| c.reciter_count > 0));

    // Verify BrowseReciters sort modes (`Featured` / `Alphabetical` / `Favorites`)
    engine.set_favorite_reciters_batch(vec![merged.id.clone()], 1_000)?;
    let fav_sorted = engine.browse_reciters(
        FfiBrowseRecitersFilter {
            sort_by: FfiReciterBrowseSortMode::Favorites,
            ..FfiBrowseRecitersFilter::default()
        },
        false,
        None,
    )?;
    assert_eq!(
        fav_sorted.first().map(|r| r.id.as_str()),
        Some(merged.id.as_str())
    );

    // ── M5-M1, M5-M2, M5-B4: root_query_string, root hides catalog_hits, Surah of the Day & last_read ──
    assert_eq!(
        engine.root_query_string("ر ح م".to_owned(), Some("root".to_owned())),
        "root:ر ح م"
    );
    assert_eq!(
        engine.root_query_string("ر   ح   م".to_owned(), Some("جذر".to_owned())),
        "جذر:ر ح م"
    );
    let root_univ = engine.search_universal("root:ر ح م".to_owned(), None)?;
    assert!(
        matches!(root_univ.quran_outcome, FfiQuranSearchOutcome::Root { .. }),
        "expected root outcome for explicit root:ر ح م"
    );
    assert!(
        root_univ.catalog_hits.is_empty(),
        "root search outcomes MUST hide catalog hits"
    );
    if let FfiQuranSearchOutcome::Root {
        result: Some(root_res),
        ..
    } = root_univ.quran_outcome
    {
        assert!(!root_res.hits.is_empty());
        assert!(root_res.hits.iter().all(|h| !h.matches.is_empty()));
        let lemma_id = root_res.lemmas.first().map(|l| l.id);
        let narrowed = engine.search_root_by_id(root_res.root.id, lemma_id)?;
        assert!(!narrowed.hits.is_empty());
        assert!(narrowed.hits.iter().all(|h| !h.matches.is_empty()));
    }

    let jan1 = FfiLocalTimeContext {
        now_unix_ms: 1_767_225_600_000,
        local_ymd: "2026-01-01".to_owned(),
        local_hour: 9,
        local_weekday: 5,
        tz_offset_minutes: 0,
    };
    assert_eq!(engine.surah_of_the_day(jan1.clone())?, 2);
    assert_eq!(engine.last_read_surah_for_page(440, None), 36);
    assert_eq!(engine.last_read_surah_for_page(440, Some(35)), 35);

    // ── M6-MAJOR-4: Production startup adhkar.json verifies v9 SHA-256 automatically ──
    assert!(engine.adhkar_is_verified_v9()?);

    // ── M6-BLOCKER-1: Restored session strictly coerces status = Paused + re-hydrates items ──
    let queue =
        engine.adhkar_build_play_all_queue_for_super_category("morning-adhkar".to_owned())?;
    let started = engine
        .adhkar_reduce_session(None, FfiAdhkarSessionEvent::PressPlayAll { queue }, 10_000)
        .ok_or("expected started session")?;
    let mut playing = engine
        .adhkar_reduce_session(
            Some(started.clone()),
            FfiAdhkarSessionEvent::PlayStarted {
                token: started.track_token,
            },
            11_000,
        )
        .ok_or("expected playing session")?;
    playing.position_sec = 12.5;
    assert_eq!(playing.status, FfiAdhkarPlaybackStatus::Playing);

    let reduced_restored = engine
        .adhkar_reduce_session(
            None,
            FfiAdhkarSessionEvent::Restored {
                session: Some(playing.clone()),
            },
            12_000,
        )
        .ok_or("expected restored session")?;
    assert_eq!(reduced_restored.status, FfiAdhkarPlaybackStatus::Paused);

    let hydrated = engine
        .adhkar_restore_session(playing, 0, 15_000)?
        .ok_or("expected hydrated restored session")?;
    assert_eq!(hydrated.status, FfiAdhkarPlaybackStatus::Paused);
    assert!((hydrated.position_sec - 12.5).abs() < 0.01);

    // ── M6-BLOCKER-3: Tasbeeh single-item reset preserves target_count & never increments 0 -> 1 ──
    let inc1 = engine.increment_adhkar_progress(
        "morning-adhkar:76".to_owned(),
        jan1.clone(),
        33,
        false,
    )?;
    assert_eq!(inc1.count, 1);
    assert_eq!(inc1.target_count, 33);
    engine.reset_adhkar_progress("morning-adhkar:76".to_owned(), jan1.clone())?;
    let after_reset = engine.increment_adhkar_progress(
        "morning-adhkar:76".to_owned(),
        jan1.clone(),
        33,
        false,
    )?;
    assert_eq!(after_reset.count, 1);
    assert_eq!(after_reset.target_count, 33);
    // Resetting an untouched key stays at 0 (does not create a completed count=1 row)
    engine.reset_adhkar_progress("untouched:999".to_owned(), jan1.clone())?;
    let summary = engine.get_adhkar_daily_summary(jan1)?;
    assert!(
        !summary
            .entries
            .iter()
            .any(|e| e.dhikr_key == "untouched:999")
    );

    // ── M6-BLOCKER-4: All 55 Quran-mapped Adhkar rows resolve exact Hafs Digital Khatt words ──
    for mapped_id in bayaan_content::all_quran_mapped_dhikr_ids() {
        let resolved = engine
            .adhkar_resolved_quran_passages(mapped_id.to_owned())?
            .ok_or_else(|| {
                format!("expected resolved Quran passages for mapped dhikr '{mapped_id}'")
            })?;
        assert_eq!(resolved.spans.len(), resolved.resolved_texts.len());
        assert!(
            resolved.resolved_texts.iter().all(|t| !t.trim().is_empty()),
            "mapped dhikr '{mapped_id}' resolved empty Digital Khatt text"
        );
    }
    let kursi = engine
        .adhkar_resolved_quran_passages("75".to_owned())?
        .ok_or("expected resolved passage for 75")?;
    assert_eq!(kursi.resolved_texts.len(), 1);
    assert!(kursi.resolved_texts[0].contains('\u{06DD}'));
    let quls = engine
        .adhkar_resolved_quran_passages("76".to_owned())?
        .ok_or("expected resolved passages for 76")?;
    assert_eq!(quls.resolved_texts.len(), 3);
    assert!(quls.resolved_texts.iter().all(|t| t.contains('\u{06DD}')));
    let partial_safa = engine
        .adhkar_resolved_quran_passages("236".to_owned())?
        .ok_or("expected resolved partial passage for 236")?;
    assert!(!partial_safa.resolved_texts[0].is_empty());
    assert!(!partial_safa.resolved_texts[0].contains('\u{06DD}'));

    // ── M6-MAJOR-3 & M6-MINOR-1: get_adhkar_by_ids + translation segmentation & copy text ──
    let fetched = engine.get_adhkar_by_ids(vec!["76".to_owned(), "75".to_owned()])?;
    assert_eq!(
        fetched.iter().map(|d| d.id.as_str()).collect::<Vec<_>>(),
        vec!["76", "75"]
    );
    let trans_segs = engine.adhkar_segment_translation(
        "([Soorah al-Ikhlaas (112)] Say: He is Allah, the One ( 1 )) (Three times)".to_owned(),
    );
    assert!(
        trans_segs
            .iter()
            .any(|s| s.kind == FfiAdhkarTranslationSegmentKind::Reference)
    );
    assert!(
        trans_segs
            .iter()
            .any(|s| s.kind == FfiAdhkarTranslationSegmentKind::Dhikr)
    );
    let trans_copy = engine.adhkar_translation_copy_text(
        "([Soorah al-Ikhlaas (112)] Say: He is Allah, the One ( 1 )) (Three times)".to_owned(),
    );
    assert!(trans_copy.contains("Say: He is Allah, the One"));
    assert!(!trans_copy.contains("Three times"));
    assert!(!trans_copy.contains("112"));

    // ── M7-B1: download_on_completed automatically persists SurahAudio into UserDb.downloaded_surahs ──
    let dl_plan = engine.download_plan_surah_with_server(
        "https://server8.mp3quran.net/afs".to_owned(),
        "mishary-rashid-alafasy".to_owned(),
        Some("hafs".to_owned()),
        1,
        docs_dir.to_string_lossy().into_owned(),
    )?;
    let spec = dl_plan
        .specs
        .first()
        .ok_or("expected surah download spec")?;
    let _ = engine.download_enqueue_plan(dl_plan.clone())?;
    let _ = engine.download_mark_started(spec.task_id.clone())?;
    fs::write(&spec.part_path, vec![0xFFu8; 2048])?;
    let _ = engine.download_on_completed(spec.task_id.clone(), Some(2048))?;
    let dls = engine.list_downloaded_surahs()?;
    assert_eq!(dls.len(), 1);
    assert_eq!(dls[0].reciter_id, "mishary-rashid-alafasy");
    assert_eq!(dls[0].rewayat_id, "hafs");
    assert_eq!(dls[0].surah_number, 1);
    assert_eq!(dls[0].file_size_bytes, 2048);
    assert_eq!(engine.collection_counts()?.downloads, 1);

    // ── M7-B5: Share Card Studio preserves rewayah-accurate ayah-end markers & font selection ──
    let hafs_share = engine.get_verse_share_text(RewayahId::Hafs, VerseKey::new(2, 3)?)?;
    assert!(
        hafs_share.ends_with("\u{06DD}٣"),
        "Hafs 2:3 share text must end with ayah rosette 3, got: {hafs_share}"
    );
    let warsh_share = engine.get_verse_share_text(RewayahId::Warsh, VerseKey::new(2, 3)?)?;
    assert!(
        warsh_share.ends_with("\u{06DD}٢"),
        "Warsh 2:3 share text must end with Warsh ayah rosette 2, got: {warsh_share}"
    );

    // Even when a caller passes stripped verse text (without trailing digits),
    // plan_studio_share_card_for_rewayah restores the rewayah-accurate ayah-end marker!
    let stripped_hafs = engine.get_verse_arabic_text(RewayahId::Hafs, VerseKey::new(2, 3)?)?;
    let auto_plan = engine.plan_studio_share_card_for_rewayah(
        RewayahId::Hafs,
        FfiStudioShareCardRequest {
            verses: vec![FfiStudioVerseEntry {
                surah_number: 2,
                verse_key: "2:3".to_owned(),
                text: stripped_hafs,
                basmallah_text: None,
            }],
            canvas_width: 1080.0,
            is_dark_mode: false,
            show_watermark: true,
            show_basmallah: true,
            rewayah_slug: String::new(),
            rewayah_short_label: None,
            watermark_text: "made with Bayaan".to_owned(),
            metrics: FfiStudioHostMetrics::default(),
        },
    );
    assert!(
        auto_plan.sections[0].verse_text.contains("\u{06DD}٣"),
        "Studio plan must contain ayah-end rosette 3 even when given stripped text"
    );
    assert!(
        auto_plan.sections[0]
            .verse_runs
            .iter()
            .any(|r| r.is_ayah_space)
    );
    // @ai-start
    // Warsh reads Hafs 4:44 on into 4:45 as its verse 44, so 4:44 ends without a number.
    let mut verses = Vec::new();
    for ayah in [44, 45] {
        verses.push(FfiStudioVerseEntry {
            surah_number: 4,
            verse_key: format!("4:{ayah}"),
            text: engine.get_verse_arabic_text(RewayahId::Warsh, VerseKey::new(4, ayah)?)?,
            basmallah_text: None,
        });
    }
    let merged_plan = engine.plan_studio_share_card_for_rewayah(
        RewayahId::Warsh,
        FfiStudioShareCardRequest {
            verses,
            canvas_width: 1080.0,
            is_dark_mode: false,
            show_watermark: true,
            show_basmallah: true,
            rewayah_slug: String::new(),
            rewayah_short_label: None,
            watermark_text: "made with Bayaan".to_owned(),
            metrics: FfiStudioHostMetrics::default(),
        },
    );
    let merged_text = &merged_plan.sections[0].verse_text;
    assert_eq!(merged_text.matches('\u{06DD}').count(), 1, "{merged_text}");
    assert!(merged_text.ends_with("\u{06DD}٤٤"), "{merged_text}");
    // @ai-end
    assert_eq!(
        engine.studio_font_filename_for_rewayah(RewayahId::Hafs, Some(MushafScript::Madani1405)),
        "DigitalKhattQuranicV1.otf"
    );
    assert_eq!(
        engine.studio_font_filename_for_rewayah(RewayahId::Hafs, Some(MushafScript::IndoPak)),
        "DigitalKhattIndoPak.otf"
    );
    assert_eq!(
        engine.studio_font_filename_for_rewayah(RewayahId::Warsh, Some(MushafScript::IndoPak)),
        "DigitalKhattFont.otf"
    );

    Ok(())
}
