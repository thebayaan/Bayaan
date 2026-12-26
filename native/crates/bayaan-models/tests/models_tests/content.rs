// @ai-generated
//! Audio, study, downloads and recitation.

use super::*;

#[test]
fn recitation_style_and_audio_models_roundtrip() {
    assert_eq!(
        RecitationStyle::from_raw("murattal 1"),
        RecitationStyle::Murattal
    );
    assert_eq!(RecitationStyle::from_raw("4"), RecitationStyle::Murattal);
    assert_eq!(
        RecitationStyle::from_raw("mojawwad"),
        RecitationStyle::Mujawwad
    );
    assert_eq!(RecitationStyle::from_raw("molim"), RecitationStyle::Muallim);
    assert_eq!(RecitationStyle::from_raw("Hadr"), RecitationStyle::Hadr);
    assert_eq!(
        RecitationStyle::from_raw("custom"),
        RecitationStyle::Unknown
    );

    let state = PlaybackState::default();
    assert_eq!(state.status, PlaybackStatus::Idle);
    assert_eq!(state.playback_rate, 1.0);
    assert_eq!(state.repeat_mode, RepeatMode::Off);
    assert!(state.active_source.is_none());

    let track = AudioTrack {
        id: "t1".into(),
        source: AudioSourceKind::Mushaf,
        title: "Al-Fatihah".into(),
        subtitle: "Ayah 1".into(),
        artist: "Al-Husary".into(),
        url: "https://example.com/001.mp3".into(),
        local_path: None,
        artwork_url: None,
        duration_ms: Some(45_000),
        surah: Some(1),
        ayah: Some(1),
        reciter_id: Some("rec-1".into()),
        rewayah_id: Some("hafs".into()),
    };
    let cmd = PlayerCommand::LoadQueue {
        source: AudioSourceKind::Mushaf,
        tracks: vec![track.clone()],
        start_index: 0,
        auto_play: true,
    };
    let encoded = serde_json::to_string(&cmd).unwrap();
    let decoded: PlayerCommand = serde_json::from_str(&encoded).unwrap();
    assert_eq!(decoded, cmd);

    let meta = LockScreenMetadata {
        source: AudioSourceKind::Adhkar,
        title: "Morning Adhkar".into(),
        artist: "Hisnul Muslim".into(),
        album: "Adhkar".into(),
        artwork_url: None,
        duration_ms: 12_000,
        position_ms: 3_000,
        is_playing: true,
        playback_rate: 1.0,
        can_skip_next: true,
        can_skip_previous: false,
    };
    let meta_rt: LockScreenMetadata =
        serde_json::from_str(&serde_json::to_string(&meta).unwrap()).unwrap();
    assert_eq!(meta_rt, meta);

    let reciter = Reciter {
        id: "r1".into(),
        name: "Mahmoud Khalil Al-Husary".into(),
        name_arabic: Some("محمود خليل الحصري".into()),
        image_url: None,
        rewayat: vec![ReciterRewayah {
            id: "rw1".into(),
            reciter_id: "r1".into(),
            name: "Hafs A'n Assem".into(),
            rewayah_id: Some(RewayahId::Hafs),
            style: RecitationStyle::Murattal,
            server_url: "https://server.example/husary/".into(),
            surah_total: 114,
            surah_list: (1..=114).collect(),
        }],
    };
    assert_eq!(reciter.rewayat[0].surah_list.len(), 114);
}

#[test]
fn study_and_content_models_construct_and_serialize() {
    assert_eq!(IrabEntryKind::from_code("p"), Some(IrabEntryKind::Prefix));
    assert_eq!(IrabEntryKind::from_code("s"), Some(IrabEntryKind::Stem));
    assert_eq!(IrabEntryKind::from_code("x"), Some(IrabEntryKind::Suffix));
    assert_eq!(IrabEntryKind::from_code("i"), Some(IrabEntryKind::Implied));
    assert_eq!(IrabEntryKind::from_code("h"), Some(IrabEntryKind::Phrase));
    assert_eq!(IrabEntryKind::from_code("a"), Some(IrabEntryKind::Alt));
    assert_eq!(IrabEntryKind::from_code("z"), None);

    assert_eq!(RasmKind::from_code("h"), Some(RasmKind::Hadhf));
    assert_eq!(RasmKind::from_code("f"), Some(RasmKind::Fasl));
    assert!(RasmBasis::from_code("s").is_shown());
    assert!(RasmBasis::from_code("r").is_shown());
    assert!(RasmBasis::from_code("v").is_shown());
    assert!(!RasmBasis::from_code("u").is_shown());
    assert!(!RasmBasis::from_code("?").is_shown());

    let vk = VerseKey::new(1, 1).unwrap();
    let surah = SurahMeta {
        id: 1,
        name: "Al-Fatihah".into(),
        name_arabic: "الفاتحة".into(),
        translated_name_english: "The Opener".into(),
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 5,
        bismillah_pre: false,
        verses_count: 7,
        start_page: 1,
        end_page: 1,
    };
    let page = PageLayout {
        page_number: 1,
        script: MushafScript::Madani1421,
        rewayah: RewayahId::Hafs,
        juz_number: Some(1),
        hizb_number: Some(1),
        lines: vec![MushafLine {
            page_number: 1,
            line_number: 2,
            line_type: MushafLineType::Ayah,
            is_centered: true,
            surah_number: None,
            first_word_id: Some(1),
            last_word_id: Some(5),
            words: vec![MushafWord {
                id: 1,
                location: "1:1:1".into(),
                verse_key: vk,
                position: 1,
                text: "بِسْمِ".into(),
                is_ayah_end: false,
                page_number: 1,
                line_number: 2,
            }],
        }],
    };
    let _pos = WordPosition {
        verse_key: vk,
        position: 1,
        word_id: Some(1),
    };
    let _query = SearchQuery {
        raw: "الرحمن".into(),
        normalized: "الرحمن".into(),
        kind: SearchQueryKind::Text,
        limit: 20,
        offset: 0,
    };
    let _hit = SearchHit {
        verse_key: vk,
        verse_index: 0,
        score: 1,
        matches: vec![SearchMatchSpan {
            position: 3,
            length: 1,
        }],
        snippet: None,
    };
    let _irab_word = IrabWord {
        verse_key: vk,
        position: 1,
        entries: vec![IrabEntry {
            kind: IrabEntryKind::Prefix,
            label: "الباء".into(),
            text: "حرف جر".into(),
            span_from: None,
            span_to: None,
        }],
        agreed: true,
        morph: vec![MorphFact {
            label: "القسم".into(),
            value: "اسم".into(),
        }],
    };
    let _passage = IrabPassage {
        id: 1,
        book_id: 309,
        book_name_ar: "التبيان في إعراب القرآن".into(),
        author_ar: "أبو البقاء العكبري".into(),
        part: Some("1".into()),
        page: Some("5".into()),
        text: "سورة الفاتحة".into(),
    };
    let _src = WordStudySource {
        id: 327,
        ord: 1,
        name_ar: "التبيان".into(),
        name_en: "al-Tibyan".into(),
        author_ar: "ابن الهائم".into(),
        author_en: "Ibn al-Ha'im".into(),
        via_ar: "الموسوعة القرآنية".into(),
        via_en: "Quranpedia".into(),
        url: "https://quranpedia.net".into(),
        version: "2026-11-14".into(),
    };
    let _gharib = GharibEntry {
        verse_key: vk,
        source_id: 327,
        ord: 1,
        word_from: Some(1),
        word_to: Some(1),
        tier: 1,
        headword: "بِسْمِ".into(),
        gloss: "الاسم".into(),
        note: String::new(),
        part: String::new(),
        page: String::new(),
    };
    let _rasm = RasmNote {
        verse_key: VerseKey::new(100, 1).unwrap(),
        word_from: 1,
        word_to: 1,
        imlaei: "وَالْعَادِيَاتِ".into(),
        kind: RasmKind::Hadhf,
        standard: "ا".into(),
        mushaf: String::new(),
        mark_from: Some(7),
        mark_to: Some(8),
        basis: RasmBasis::Sign,
        reviewed: false,
    };
    let _sim = SimilarVerseGroup {
        source_verse_key: vk,
        phrase_id: None,
        source_from: None,
        source_to: None,
        surahs_count: 1,
        ayahs_count: 1,
        matches: vec![SimilarVerseMatch {
            matched_verse_key: VerseKey::new(27, 30).unwrap(),
            matched_words_count: 4,
            coverage: 50,
            score: 80,
            word_ranges: vec![WordRange { from: 5, to: 8 }],
        }],
    };
    let _wbw = WbwWord {
        id: 1,
        verse_key: vk,
        position: 1,
        text_uthmani: Some("بِسْمِ".into()),
        text_indopak: Some("بِسۡمِ".into()),
        translation: "In (the) name".into(),
        transliteration: Some("bis'mi".into()),
        audio_url: Some("wbw/001_001_001.mp3".into()),
    };
    let _tr = TranslationEdition {
        identifier: "en.sahih".into(),
        language: "en".into(),
        name: "Saheeh International".into(),
        english_name: "Saheeh International".into(),
        format: "text".into(),
        direction: TextDirection::Ltr,
    };
    let _tf = TafseerEdition {
        identifier: "169".into(),
        language: "English".into(),
        name: "Ibn Kathir (Abridged)".into(),
        english_name: "Ibn Kathir (Abridged)".into(),
        author_name: "Hafiz Ibn Kathir".into(),
        format: "text".into(),
        direction: TextDirection::Ltr,
    };
    let _cat = AdhkarCategory {
        id: "27".into(),
        title: "Morning & Evening".into(),
        audio_url: None,
        broad_tags: vec!["daily".into()],
        dhikr_count: 30,
    };
    let _dhikr = DhikrItem {
        id: "75".into(),
        category_id: "27".into(),
        category_name: "Morning & Evening".into(),
        arabic: "الله لا إله إلا هو".into(),
        translation: "Allah - there is no deity except Him".into(),
        transliteration: "Allahu la ilaha illa huwa".into(),
        instruction: "Recite once".into(),
        repeat_count: 1,
        audio_url: None,
        audio_file: Some("adhkar_75.mp3".into()),
        order_index: 0,
    };
    let _bm = Bookmark {
        id: "bm-1".into(),
        verse_key: vk,
        page_number: Some(1),
        folder_id: None,
        label: Some("Daily".into()),
        created_at_ms: 1_700_000_000_000,
        updated_at_ms: 1_700_000_000_000,
    };
    let _note = VerseNote {
        id: "n-1".into(),
        verse_key: vk,
        body: "Opening reflection".into(),
        tags: vec!["fatiha".into()],
        created_at_ms: 1_700_000_000_000,
        updated_at_ms: 1_700_000_000_000,
    };
    let _hl = VerseHighlight {
        id: "hl-1".into(),
        verse_key: vk,
        word_from: Some(1),
        word_to: Some(4),
        color_hex: "#E6C77A".into(),
        created_at_ms: 1_700_000_000_000,
        updated_at_ms: 1_700_000_000_000,
    };

    let page_rt: PageLayout = serde_json::from_str(&serde_json::to_string(&page).unwrap()).unwrap();
    assert_eq!(page_rt, page);
    let surah_rt: SurahMeta =
        serde_json::from_str(&serde_json::to_string(&surah).unwrap()).unwrap();
    assert_eq!(surah_rt, surah);
}

#[test]
fn download_recitation_adhkar_and_cancelled_error_dtos_roundtrip() {
    use bayaan_models::{
        AdhkarDailyEntry, AdhkarDailySummary, AdhkarTimeWindow, DownloadCommitAction, DownloadKind,
        DownloadPlan, DownloadRetryDecision, DownloadSpec, DownloadState, DownloadStatus,
        OrphanSweepPlan, RecitationAyahHistoryRow, RecitationMistakeKind, RecitationPurpose,
        RecitationShownFlag, RecitationTakeAyah, RecitationTakeFlag, RecitationTakePeek,
        RecitationTakeRecord, RecitationTakeStall, RecitationTakeSummary, RecitationWordResult,
        RecitationWordResultKind,
    };

    assert!(!DownloadState::Pending.is_terminal());
    assert!(!DownloadState::Downloading.is_terminal());
    assert!(!DownloadState::Paused.is_terminal());
    assert!(!DownloadState::Verifying.is_terminal());
    assert!(DownloadState::Completed.is_terminal());
    assert!(DownloadState::Failed.is_terminal());
    assert!(DownloadState::Cancelled.is_terminal());
    assert_eq!(DownloadKind::QcfFont.as_str(), "qcf_font");
    assert_eq!(DownloadKind::TilawaModel.as_str(), "tilawa_model");

    let spec = DownloadSpec {
        task_id: "qcf-v4:p1".into(),
        kind: DownloadKind::QcfFont,
        url: "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p1.ttf".into(),
        part_path: "/docs/qcf-fonts/p1-v4.ttf.part".into(),
        final_path: "/docs/qcf-fonts/p1-v4.ttf".into(),
        relative_path: "qcf-fonts/p1-v4.ttf".into(),
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json: r#"{"page":1}"#.into(),
    };
    let plan = DownloadPlan {
        plan_id: "plan:qcf:1".into(),
        kind: DownloadKind::QcfFont,
        specs: vec![spec.clone()],
        total_expected_bytes: None,
        legacy_cleanup_patterns: vec![r"^QCF2\d{3}\.ttf(\.download)?$".into()],
    };
    let plan_rt: DownloadPlan =
        serde_json::from_str(&serde_json::to_string(&plan).unwrap()).unwrap();
    assert_eq!(plan_rt, plan);

    let _status = DownloadStatus {
        task_id: spec.task_id,
        kind: DownloadKind::QcfFont,
        state: DownloadState::Completed,
        bytes_done: 120_000,
        bytes_total: Some(120_000),
        attempt: 1,
        retry_after_ms: None,
        error_code: None,
        error_message: None,
        final_path: spec.final_path,
        updated_at_ms: 1_700_000_000_000,
    };
    let _commit = DownloadCommitAction::CommitAtomicRename {
        part_path: "/tmp/a.part".into(),
        final_path: "/tmp/a".into(),
        verified_bytes: 10,
        sha256_hex: "00".repeat(32),
    };
    let _retry = DownloadRetryDecision::Retry {
        delay_ms: 1_000,
        next_attempt: 2,
    };
    let _sweep = OrphanSweepPlan::default();

    assert_eq!(
        RecitationPurpose::parse("follow_along"),
        Some(RecitationPurpose::Follow)
    );
    assert_eq!(
        RecitationPurpose::parse("identify"),
        Some(RecitationPurpose::Identify)
    );
    assert_eq!(
        RecitationPurpose::parse("practice"),
        Some(RecitationPurpose::Practice)
    );
    assert_eq!(
        RecitationWordResultKind::parse("corrected"),
        Some(RecitationWordResultKind::Corrected)
    );
    assert_eq!(
        RecitationMistakeKind::parse("added"),
        Some(RecitationMistakeKind::Added)
    );
    assert_eq!(
        RecitationShownFlag::build_key("differentWord", 2, 255, 4),
        "differentWord:2:255:4"
    );

    let take = RecitationTakeRecord {
        id: "take-1".into(),
        purpose: RecitationPurpose::Practice,
        started_at_ms: 1000,
        ended_at_ms: 2500,
        hidden: true,
        stop_reason: "user".into(),
        expected_json: Some(r#"{"surah":1,"startAyah":1,"endAyah":7}"#.into()),
        ayat: vec![RecitationTakeAyah {
            surah: 1,
            ayah: 1,
            confidence: Some(0.95),
        }],
        flags: vec![RecitationTakeFlag {
            kind: "skippedWord".into(),
            surah: 1,
            ayah: 1,
            word: 2,
            source: "word".into(),
        }],
        peeks: vec![RecitationTakePeek {
            surah: 1,
            ayah: 1,
            kind: "word".into(),
            at_ms: 1500,
        }],
        stalls: vec![RecitationTakeStall {
            surah: 1,
            ayah: 1,
            word_index: 1,
            duration_ms: 4200,
            at_ms: 1900,
        }],
        words: vec![
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 1,
                word: 2,
                result: RecitationWordResultKind::Correct,
                kind: None,
                hidden: true,
                at_ms: 1600,
                added: false,
            },
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 1,
                word: 2,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Added),
                hidden: true,
                at_ms: 1550,
                added: true,
            },
        ],
    };
    let take_rt: RecitationTakeRecord =
        serde_json::from_str(&serde_json::to_string(&take).unwrap()).unwrap();
    assert_eq!(take_rt, take);

    let _summary = RecitationTakeSummary {
        id: "take-1".into(),
        purpose: RecitationPurpose::Practice,
        started_at_ms: 1000,
        ended_at_ms: 2500,
        hidden: true,
        ayat_count: 1,
        flag_count: 1,
        peek_count: 1,
        stall_count: 1,
    };
    let _hist = RecitationAyahHistoryRow {
        take_id: "take-1".into(),
        recited_at_ms: 1000,
        recited: true,
        hidden: true,
        flags: 1,
        peeks: 1,
        stalls: 1,
    };

    assert_eq!(
        AdhkarTimeWindow::Morning.super_category_id(),
        "morning-adhkar"
    );
    assert_eq!(
        AdhkarTimeWindow::Evening.super_category_id(),
        "evening-adhkar"
    );
    let daily = AdhkarDailySummary {
        date_ymd: "2026-04-16".into(),
        today_total_taps: 66,
        today_completed_items: 2,
        current_streak_days: 5,
        longest_streak_days: 12,
        lifetime_total_taps: 420,
        active_days_count: 14,
        entries: vec![AdhkarDailyEntry {
            dhikr_key: "75".into(),
            date_ymd: "2026-04-16".into(),
            count: 33,
            target_count: 33,
            completed: true,
            updated_at_ms: 1_700_000_000_000,
        }],
    };
    let daily_rt: AdhkarDailySummary =
        serde_json::from_str(&serde_json::to_string(&daily).unwrap()).unwrap();
    assert_eq!(daily_rt, daily);

    let cancelled = BayaanError::Cancelled;
    assert_eq!(cancelled.to_string(), "operation cancelled");
}
