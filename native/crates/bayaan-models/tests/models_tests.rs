use std::collections::HashSet;

use bayaan_models::{
    AdhkarCategory, AudioSourceKind, AudioTrack, BayaanError, Bookmark, DhikrItem, GharibEntry,
    IrabEntry, IrabEntryKind, IrabPassage, IrabWord, LanguageCode, LockScreenMetadata, MorphFact,
    MushafLine, MushafLineType, MushafScript, MushafWord, NumberingSystem, PageLayout,
    PlaybackState, PlaybackStatus, PlayerCommand, RasmBasis, RasmKind, RasmNote, RecitationStyle,
    Reciter, ReciterRewayah, RepeatMode, RevelationPlace, RewayahId, SURAH_VERSE_COUNTS, SearchHit,
    SearchMatchSpan, SearchQuery, SearchQueryKind, SimilarVerseGroup, SimilarVerseMatch, SurahMeta,
    TOTAL_SURAHS, TOTAL_VERSES, TafseerEdition, TextDirection, TranslationEdition, VerseHighlight,
    VerseKey, VerseNote, WbwWord, WordPosition, WordRange, WordStudySource,
};

#[test]
fn surah_verse_counts_match_6236_total() {
    assert_eq!(SURAH_VERSE_COUNTS.len(), usize::from(TOTAL_SURAHS));
    let sum: u16 = SURAH_VERSE_COUNTS.iter().copied().sum();
    assert_eq!(sum, TOTAL_VERSES);
    assert_eq!(SURAH_VERSE_COUNTS[0], 7);
    assert_eq!(SURAH_VERSE_COUNTS[1], 286);
    assert_eq!(SURAH_VERSE_COUNTS[113], 6);
}

#[test]
fn verse_key_validation_and_parsing() {
    let fatiha = VerseKey::new(1, 1).unwrap();
    assert_eq!(fatiha.as_key_string(), "1:1");
    assert_eq!(fatiha.to_string(), "1:1");
    assert_eq!("1:1".parse::<VerseKey>().unwrap(), fatiha);

    let kursi = VerseKey::parse(" 2:255 ").unwrap();
    assert_eq!(
        kursi,
        VerseKey {
            surah: 2,
            ayah: 255
        }
    );
    assert!(kursi.validate().is_ok());

    let last = VerseKey::new(114, 6).unwrap();
    assert_eq!(last.to_verse_index().unwrap(), 6235);

    assert_eq!(
        VerseKey::new(0, 1),
        Err(BayaanError::InvalidSurah { surah: 0 })
    );
    assert_eq!(
        VerseKey::new(115, 1),
        Err(BayaanError::InvalidSurah { surah: 115 })
    );
    assert_eq!(
        VerseKey::new(1, 0),
        Err(BayaanError::InvalidAyah {
            surah: 1,
            ayah: 0,
            max_ayah: 7
        })
    );
    assert_eq!(
        VerseKey::new(1, 8),
        Err(BayaanError::InvalidAyah {
            surah: 1,
            ayah: 8,
            max_ayah: 7
        })
    );
    assert_eq!(
        VerseKey::new(2, 287),
        Err(BayaanError::InvalidAyah {
            surah: 2,
            ayah: 287,
            max_ayah: 286
        })
    );

    for bad in ["", "2", "2:", ":255", "-1:1", "2:255:1", "two:one"] {
        assert!(
            matches!(
                VerseKey::parse(bad),
                Err(BayaanError::InvalidVerseKey { .. })
            ),
            "expected InvalidVerseKey for '{bad}'"
        );
    }
}

#[test]
fn verse_index_roundtrips_every_verse_in_quran() {
    for idx in 0..TOTAL_VERSES {
        let key = VerseKey::from_verse_index(idx).unwrap();
        assert!(key.validate().is_ok());
        assert_eq!(key.to_verse_index().unwrap(), idx);
    }
    assert_eq!(
        VerseKey::from_verse_index(TOTAL_VERSES),
        Err(BayaanError::InvalidVerseIndex {
            index: TOTAL_VERSES
        })
    );
}

#[test]
fn rewayah_id_bijections_and_aliases() {
    assert_eq!(RewayahId::ALL.len(), 8);
    let mut seen_indices = HashSet::new();
    let mut seen_dbs = HashSet::new();

    for r in RewayahId::ALL {
        let idx = r.readings_member_index();
        assert!(seen_indices.insert(idx), "duplicate member index {idx}");
        assert_eq!(RewayahId::from_readings_member_index(idx), Some(r));
        assert!(seen_dbs.insert(r.words_db_filename()));
        assert_eq!(RewayahId::parse(r.canonical_slug()).unwrap(), r);
        if r == RewayahId::Hafs {
            assert!(r.overlay_prefix().is_none());
        } else {
            assert!(r.overlay_prefix().is_some());
        }
    }
    assert_eq!(RewayahId::from_readings_member_index(8), None);

    assert_eq!(RewayahId::parse("qalon").unwrap(), RewayahId::Qalun);
    assert_eq!(RewayahId::parse("doori").unwrap(), RewayahId::Duri);
    assert_eq!(RewayahId::parse("soosi").unwrap(), RewayahId::Susi);
    assert_eq!(RewayahId::parse("shouba").unwrap(), RewayahId::Shubah);
    assert_eq!(RewayahId::parse("qumbul").unwrap(), RewayahId::Qunbul);
    assert_eq!(RewayahId::parse("al-bazzi").unwrap(), RewayahId::Bazzi);
    assert!(matches!(
        RewayahId::parse("nonexistent"),
        Err(BayaanError::UnsupportedRewayah { .. })
    ));
}

#[test]
fn mushaf_script_pages_and_line_types() {
    assert_eq!(MushafScript::Madani1405.total_pages(), 604);
    assert_eq!(MushafScript::Madani1421.total_pages(), 604);
    assert_eq!(MushafScript::Madani1441.total_pages(), 604);
    assert_eq!(MushafScript::QcfV1.total_pages(), 604);
    assert_eq!(MushafScript::QcfV2.total_pages(), 604);
    assert_eq!(MushafScript::IndoPak.total_pages(), 604);
    assert_eq!(MushafScript::Madani1421.lines_per_page(), 15);

    assert!(MushafScript::Madani1421.validate_page(604).is_ok());
    assert_eq!(
        MushafScript::Madani1421.validate_page(605),
        Err(BayaanError::InvalidPage {
            page: 605,
            max_page: 604
        })
    );
    assert!(MushafScript::IndoPak.validate_page(604).is_ok());
    assert_eq!(
        MushafScript::IndoPak.validate_page(605),
        Err(BayaanError::InvalidPage {
            page: 605,
            max_page: 604
        })
    );
    assert_eq!(
        MushafScript::IndoPak.validate_page(0),
        Err(BayaanError::InvalidPage {
            page: 0,
            max_page: 604
        })
    );

    assert_eq!(
        MushafLineType::from_db_str("ayah").unwrap(),
        MushafLineType::Ayah
    );
    assert_eq!(
        MushafLineType::from_db_str("basmallah").unwrap(),
        MushafLineType::Basmallah
    );
    assert_eq!(
        MushafLineType::from_db_str("surah_name").unwrap(),
        MushafLineType::SurahName
    );
    assert!(MushafLineType::from_db_str("footer").is_err());
}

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
fn language_code_properties_and_bcp47_roundtrip() {
    assert_eq!(LanguageCode::ALL.len(), 20);
    for lang in LanguageCode::ALL {
        assert_eq!(LanguageCode::from_bcp47(lang.as_bcp47()), Some(lang));
    }
    assert_eq!(LanguageCode::from_bcp47("ar-SA"), Some(LanguageCode::Ar));
    assert_eq!(LanguageCode::from_bcp47("en_US"), Some(LanguageCode::En));
    assert_eq!(LanguageCode::from_bcp47("in-ID"), Some(LanguageCode::Id));
    assert_eq!(LanguageCode::from_bcp47("zz"), None);

    assert_eq!(LanguageCode::Ar.text_direction(), TextDirection::Rtl);
    assert_eq!(LanguageCode::Ur.text_direction(), TextDirection::Rtl);
    assert_eq!(LanguageCode::Fa.text_direction(), TextDirection::Rtl);
    assert_eq!(LanguageCode::En.text_direction(), TextDirection::Ltr);
    assert_eq!(LanguageCode::Tr.text_direction(), TextDirection::Ltr);

    assert!(!LanguageCode::Ar.allows_letter_spacing());
    assert!(!LanguageCode::Bn.allows_letter_spacing());
    assert!(LanguageCode::En.allows_letter_spacing());
    assert!(LanguageCode::Ar.uses_arabic_script());
    assert!(!LanguageCode::Id.uses_arabic_script());

    assert_eq!(LanguageCode::Ar.numbering_system(), NumberingSystem::Arab);
    assert_eq!(NumberingSystem::Arab.digit_zero(), '\u{0660}');
    assert_eq!(NumberingSystem::ArabExt.digit_zero(), '\u{06F0}');
    assert_eq!(NumberingSystem::Deva.digit_zero(), '\u{0966}');
    assert_eq!(NumberingSystem::Beng.digit_zero(), '\u{09E6}');
    assert_eq!(NumberingSystem::Latn.digit_zero(), '0');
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
fn canonical_14_reading_themes_match_develop_baseline() {
    use bayaan_models::{
        AllahNameHighlightColor, BOOKMARK_HIGHLIGHT_ARGB, BOOKMARK_HIGHLIGHT_HEX,
        DARK_READING_THEMES, DEFAULT_DARK_THEME_ID, DEFAULT_LIGHT_THEME_ID, LIGHT_READING_THEMES,
        REWAYAH_DIFF_HIGHLIGHT_ARGB, REWAYAH_DIFF_HIGHLIGHT_HEX, ReadingThemeMode,
        TOTAL_READING_THEMES, all_reading_themes, dark_reading_themes, light_reading_themes,
        reading_theme_by_id, resolve_reading_theme,
    };

    let all = all_reading_themes();
    assert_eq!(all.len(), TOTAL_READING_THEMES);
    assert_eq!(light_reading_themes().len(), 7);
    assert_eq!(dark_reading_themes().len(), 7);
    assert_eq!(LIGHT_READING_THEMES.len(), 7);
    assert_eq!(DARK_READING_THEMES.len(), 7);

    let expected_ids = [
        "default",
        "parchment",
        "white",
        "sage",
        "rose",
        "cool",
        "sand",
        "dark-default",
        "dark-sepia",
        "oled",
        "dark-sage",
        "charcoal",
        "indigo",
        "dark-amber",
    ];
    let actual_ids: Vec<&str> = all.iter().map(|t| t.id.as_str()).collect();
    assert_eq!(actual_ids, expected_ids);

    // Every light theme is positionally paired with its dark counterpart symmetrically.
    let mut seen_ids = HashSet::new();
    for theme in &all {
        assert!(seen_ids.insert(theme.id.clone()));
        assert_eq!(theme.is_dark, theme.mode == ReadingThemeMode::Dark);
        assert_eq!(theme.bookmark_tint_hex, BOOKMARK_HIGHLIGHT_HEX);
        assert_eq!(
            bayaan_models::reading_theme_english_label(&theme.id),
            Some(theme.name.as_str()),
            "StaticReadingTheme.name must match canonical en/content.json label for '{}'",
            theme.id
        );
        let paired = reading_theme_by_id(&theme.paired_theme_id).unwrap();
        assert_eq!(paired.paired_theme_id, theme.id);
        assert_ne!(paired.is_dark, theme.is_dark);
    }

    // Spot-check exact canonical hexes & packed ARGB values from readingThemes.ts.
    let cream = reading_theme_by_id(DEFAULT_LIGHT_THEME_ID).unwrap();
    assert_eq!(cream.name, "Cream");
    assert_eq!(cream.background_hex, "#f4f3ec");
    assert_eq!(cream.background_secondary_hex, "#edebe3");
    assert_eq!(cream.text_hex, "#06151C");
    assert_eq!(cream.text_secondary_hex, "#052c39");
    assert_eq!(cream.card_hex, "#dcdeda");
    assert_eq!(cream.background_argb, 0xFFF4_F3EC);
    assert_eq!(cream.text_argb, 0xFF06_151C);

    let navy = reading_theme_by_id(DEFAULT_DARK_THEME_ID).unwrap();
    assert_eq!(navy.name, "Dark Navy");
    assert!(navy.is_dark);
    assert_eq!(navy.background_hex, "#050b10");
    assert_eq!(navy.background_secondary_hex, "#06151C");
    assert_eq!(navy.text_hex, "#ffffff");
    assert_eq!(navy.text_secondary_hex, "#B0B0B0");
    assert_eq!(navy.card_hex, "#050b10");
    assert_eq!(navy.background_argb, 0xFF05_0B10);

    let oled = reading_theme_by_id("oled").unwrap();
    assert_eq!(oled.background_hex, "#000000");
    assert_eq!(oled.background_argb, 0xFF00_0000);
    assert_eq!(oled.paired_theme_id, "white");

    // Fallback resolution for unknown theme IDs.
    assert_eq!(
        resolve_reading_theme("unknown-theme", false).id,
        DEFAULT_LIGHT_THEME_ID
    );
    assert_eq!(
        resolve_reading_theme("unknown-theme", true).id,
        DEFAULT_DARK_THEME_ID
    );
    assert_eq!(resolve_reading_theme("dark-amber", false).id, "dark-amber");

    // Allah-name highlights & annotation constants.
    assert_eq!(BOOKMARK_HIGHLIGHT_HEX, "#40BEBE");
    assert_eq!(BOOKMARK_HIGHLIGHT_ARGB, 0x5740_BEBE);
    assert_eq!(REWAYAH_DIFF_HIGHLIGHT_HEX, "#FF6B35");
    assert_eq!(REWAYAH_DIFF_HIGHLIGHT_ARGB, 0x4DFF_6B35);
    assert_eq!(AllahNameHighlightColor::ALL.len(), 4);
    for color in AllahNameHighlightColor::ALL {
        assert_eq!(AllahNameHighlightColor::parse(color.as_id()), Some(color));
        assert!(color.light_hex().starts_with('#'));
        assert!(color.dark_hex().starts_with('#'));
        assert_eq!(color.hex_for_mode(false), color.light_hex());
        assert_eq!(color.hex_for_mode(true), color.dark_hex());
    }
    assert_eq!(AllahNameHighlightColor::parse("invalid"), None);
}

#[test]
fn local_time_context_validation_windows_and_unix_roundtrip() {
    use bayaan_models::{AdhkarTimeWindow, LocalTimeContext};

    let thu_before = LocalTimeContext {
        year: 2026,
        month: 4,
        day: 16,
        weekday: 5, // Thursday
        hour: 17,
        minute: 59,
        tz_offset_seconds: -25_200,
    };
    assert!(thu_before.validate().is_ok());
    assert_eq!(thu_before.date_ymd(), "2026-04-16");
    assert_eq!(thu_before.tz_offset_minutes(), -420);
    assert!(!thu_before.is_friday_kahf_window());
    assert!(thu_before.is_situational_evening_adhkar());
    assert_eq!(thu_before.adhkar_clock_window(), AdhkarTimeWindow::Evening);

    let thu_maghrib = LocalTimeContext {
        hour: 18,
        minute: 0,
        ..thu_before
    };
    assert!(thu_maghrib.is_friday_kahf_window());

    let fri_afternoon = LocalTimeContext {
        day: 17,
        weekday: 6, // Friday
        hour: 18,
        minute: 59,
        ..thu_before
    };
    assert!(fri_afternoon.is_friday_kahf_window());

    let fri_evening = LocalTimeContext {
        hour: 19,
        minute: 0,
        ..fri_afternoon
    };
    assert!(!fri_evening.is_friday_kahf_window());

    // Bedtime Al-Mulk window: 21:00..=03:59
    assert!(
        !LocalTimeContext {
            hour: 20,
            ..thu_before
        }
        .is_bedtime_mulk_window()
    );
    assert!(
        LocalTimeContext {
            hour: 21,
            ..thu_before
        }
        .is_bedtime_mulk_window()
    );
    assert!(
        LocalTimeContext {
            hour: 0,
            ..thu_before
        }
        .is_bedtime_mulk_window()
    );
    assert!(
        LocalTimeContext {
            hour: 3,
            ..thu_before
        }
        .is_bedtime_mulk_window()
    );
    assert!(
        !LocalTimeContext {
            hour: 4,
            ..thu_before
        }
        .is_bedtime_mulk_window()
    );

    // Morning vs Evening Adhkar clock boundaries (04:00..=14:59 Morning, 15:00..=03:59 Evening).
    assert_eq!(
        LocalTimeContext {
            hour: 4,
            ..thu_before
        }
        .adhkar_clock_window(),
        AdhkarTimeWindow::Morning
    );
    assert!(
        LocalTimeContext {
            hour: 4,
            ..thu_before
        }
        .is_situational_morning_adhkar()
    );
    assert!(
        !LocalTimeContext {
            hour: 11,
            ..thu_before
        }
        .is_situational_morning_adhkar()
    );
    assert_eq!(
        LocalTimeContext {
            hour: 14,
            ..thu_before
        }
        .adhkar_clock_window(),
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        LocalTimeContext {
            hour: 15,
            ..thu_before
        }
        .adhkar_clock_window(),
        AdhkarTimeWindow::Evening
    );

    // Leap year validation + Unix roundtrip across positive and negative timezone offsets.
    let leap = LocalTimeContext {
        year: 2024,
        month: 2,
        day: 29,
        weekday: 5, // 2024-02-29 was Thursday
        hour: 23,
        minute: 45,
        tz_offset_seconds: 10_800, // UTC+3
    };
    assert!(leap.validate().is_ok());
    let roundtrip = LocalTimeContext::from_unix_ms_with_offset(leap.to_unix_ms(), 10_800);
    assert_eq!(roundtrip, leap);

    let non_leap_feb29 = LocalTimeContext { year: 2025, ..leap };
    assert!(non_leap_feb29.validate().is_err());
    assert!(
        LocalTimeContext {
            month: 13,
            ..thu_before
        }
        .validate()
        .is_err()
    );
    assert!(
        LocalTimeContext {
            weekday: 0,
            ..thu_before
        }
        .validate()
        .is_err()
    );
    assert!(
        LocalTimeContext {
            hour: 24,
            ..thu_before
        }
        .validate()
        .is_err()
    );
    assert!(
        LocalTimeContext {
            minute: 60,
            ..thu_before
        }
        .validate()
        .is_err()
    );
    assert!(
        LocalTimeContext {
            tz_offset_seconds: 70_000,
            ..thu_before
        }
        .validate()
        .is_err()
    );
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
