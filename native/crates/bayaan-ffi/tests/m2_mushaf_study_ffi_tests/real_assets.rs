// @ai-generated
//! The bundled study databases.

use super::*;

#[test]
fn real_assets_end_to_end_m2_study_wbw_2_2_qcf_layout_fatiha_1_0_and_concurrency() {
    let assets_dir = assets_linked_dir();
    if !assets_dir.is_dir() {
        return;
    }

    let engine = BayaanEngine::open_assets_dir(
        assets_dir.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open real assets engine");

    // 1. CRITICAL 2:2 WBW Word-Only Audio URL Fix (skips stop marks!)
    let v_2_2 = VerseKey::new(2, 2).expect("2:2");
    let wbw_2_2 = engine
        .wbw_for_verse(v_2_2, Some(LanguageCode::En))
        .expect("wbw 2:2");
    assert_eq!(wbw_2_2.len(), 7, "2:2 has 7 content words in wbw-en.db");
    // Word 5 (`فِيهِ ۛ`) MUST be 002_002_005.mp3 (NOT DB's broken 006!)
    assert_eq!(
        wbw_2_2[4].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/002_002_005.mp3")
    );
    // Word 6 (`هُدًۭى`) MUST be 002_002_006.mp3 (NOT DB's broken 008!)
    assert_eq!(
        wbw_2_2[5].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/002_002_006.mp3")
    );
    // Word 7 (`لِّلْمُتَّقِينَ`) MUST be 002_002_007.mp3 (NOT DB's broken 009!)
    assert_eq!(
        wbw_2_2[6].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/002_002_007.mp3")
    );

    // 2. Transliteration
    let translit = engine
        .get_verse_transliteration(v_2_2)
        .expect("transliteration 2:2");
    assert!(!translit.is_empty());

    // 3. Separate 'similar' (matching-ayah) AND 'phrases' (mutashabihat)
    let v_2_1 = VerseKey::new(2, 1).expect("2:1");
    let v_2_255 = VerseKey::new(2, 255).expect("2:255");
    assert!(
        engine
            .study_has_similar_verses(v_2_1)
            .expect("has_similar 2:1")
    );
    let similar = engine
        .study_similar_verses(v_2_1, 0)
        .expect("similar verses 2:1");
    assert!(!similar.is_empty());

    assert!(
        engine
            .study_has_shared_phrases(v_2_255)
            .expect("has_phrases 2:255")
    );
    let phrases = engine
        .study_shared_phrases(v_2_255)
        .expect("shared phrases 2:255");
    assert!(!phrases.is_empty());
    assert!(phrases.iter().all(|g| g.total_occurrences >= 2));

    // 4. Word Study 'words' AND 'books' (classical I'rab) tabs
    let words_tab = engine
        .get_word_study_words_tab(v_2_2, Some(LanguageCode::En))
        .expect("words tab 2:2");
    assert_eq!(words_tab.wbw_words.len(), 7);
    assert!(!words_tab.irab_words.is_empty());
    assert!(!words_tab.transliteration.is_empty());
    assert_eq!(
        words_tab.wbw_words[4].audio_url.as_deref(),
        Some("https://audio.qurancdn.com/wbw/002_002_005.mp3")
    );

    let books = engine.irab_books().expect("irab books");
    assert!(!books.is_empty());
    let books_tab = engine
        .get_word_study_books_tab(vec![VerseKey::new(1, 1).expect("1:1"), v_2_255])
        .expect("books tab");
    assert!(!books_tab.books.is_empty());
    assert!(
        books_tab
            .books
            .iter()
            .all(|b| !b.passages.is_empty() && !b.book_name_ar.is_empty())
    );
    assert!(!engine.gharib_sources().expect("gharib sources").is_empty());
    assert!(!engine.rasm_sources().expect("rasm sources").is_empty());

    // 5. Off-Main-Thread QCF Layout (bytes + file path) & O(1) QCF Hit-Testing
    let ttf_bytes = build_minimal_valid_qcf_ttf();
    let tmp_font = std::env::temp_dir().join(format!("bayaan_m2_p1_v4_{}.ttf", std::process::id()));
    fs::write(&tmp_font, &ttf_bytes).expect("write temp p1 ttf");

    let placed_from_file = engine
        .layout_qcf_page_from_font_file(
            1,
            Some(tmp_font.to_string_lossy().into_owned()),
            350.0,
            600.0,
            15.0,
            20.0,
            40.0,
            true,
        )
        .expect("layout_qcf_page_from_font_file");
    let _ = fs::remove_file(&tmp_font);
    assert!(!placed_from_file.is_empty());

    let first_ayah_line = placed_from_file
        .iter()
        .find(|l| !l.word_xs.is_empty())
        .expect("ayah line on QCF page 1");
    let tap_x = first_ayah_line.word_xs[0] + first_ayah_line.word_widths[0] * 0.5;
    let tap_y = first_ayah_line.y_top + first_ayah_line.height * 0.5;
    let qcf_hit = engine
        .hit_test_qcf_page(1, tap_x, tap_y)
        .expect("hit_test_qcf_page")
        .expect("should hit word 0 on QCF page 1");
    assert_eq!(qcf_hit.line_number, first_ayah_line.line_number);
    assert_eq!(qcf_hit.word_index, 0);

    // 6. 4-Renderer Loading, Rewayah Diffs/Silah, Basmala, Allah-Name Colored Spans, Fatiha 1:0 Selection
    let bundle_indopak_hafs = engine
        .shape_mushaf_page_for_renderer(
            MushafRenderer::DkIndopak,
            RewayahId::Hafs,
            1,
            390.0,
            780.0,
            false,
            true,
            Some(24.0),
            None,
        )
        .expect("shape dk_indopak Hafs");
    assert!(!bundle_indopak_hafs.resolution.hafs_only_gated);
    assert_eq!(
        bundle_indopak_hafs.resolution.dk_font_family,
        "DigitalKhattIndoPak"
    );
    assert!(
        bundle_indopak_hafs
            .page
            .lines
            .iter()
            .any(|l| !l.tajweed_spans.is_empty())
    );
    // Explicit font_size_px must be honored (Settings Font Size slider) and horizontal padding zeroed.
    let bundle_indopak_large = engine
        .shape_mushaf_page_for_renderer(
            MushafRenderer::DkIndopak,
            RewayahId::Hafs,
            3,
            360.0,
            720.0,
            false,
            false,
            Some(30.0),
            None,
        )
        .expect("shape dk_indopak large font");
    let bundle_indopak_small = engine
        .shape_mushaf_page_for_renderer(
            MushafRenderer::DkIndopak,
            RewayahId::Hafs,
            3,
            360.0,
            720.0,
            false,
            false,
            Some(18.0),
            None,
        )
        .expect("shape dk_indopak small font");
    let large_ayah = bundle_indopak_large
        .page
        .lines
        .iter()
        .find(|l| !l.words.is_empty())
        .expect("ayah line large");
    let small_ayah = bundle_indopak_small
        .page
        .lines
        .iter()
        .find(|l| !l.words.is_empty())
        .expect("ayah line small");
    assert!((large_ayah.font_size - 30.0).abs() < 0.01);
    assert!((small_ayah.font_size - 18.0).abs() < 0.01);
    assert!(
        (large_ayah.stretch.desired_width - 360.0).abs() < 1.0,
        "desired_width must not double-subtract horizontal padding (got {})",
        large_ayah.stretch.desired_width
    );

    // Cooperative cancellation on shape_mushaf_page_for_renderer
    let shape_cancel = FfiCancellationToken::new();
    shape_cancel.cancel();
    assert!(matches!(
        engine.shape_mushaf_page_for_renderer(
            MushafRenderer::DkV2,
            RewayahId::Hafs,
            3,
            360.0,
            720.0,
            false,
            true,
            Some(22.0),
            Some(shape_cancel),
        ),
        Err(BayaanError::Cancelled)
    ));

    let bundle_indopak_warsh = engine
        .shape_mushaf_page_for_renderer(
            MushafRenderer::DkIndopak,
            RewayahId::Warsh,
            1,
            390.0,
            780.0,
            false,
            true,
            None,
            None,
        )
        .expect("shape dk_indopak Warsh gated");
    assert!(bundle_indopak_warsh.resolution.hafs_only_gated);
    assert_eq!(
        bundle_indopak_warsh.resolution.effective_renderer,
        MushafRenderer::DkV2
    );
    assert!(
        bundle_indopak_warsh
            .page
            .lines
            .iter()
            .all(|l| l.tajweed_spans.is_empty())
    );

    let susi_basmala_14 = engine
        .get_rewayah_basmala_text(RewayahId::Susi, Some(14))
        .expect("susi basmala 14");
    assert!(susi_basmala_14.starts_with("بِّسْمِ"));

    let bazzi_diffs = engine
        .get_page_rewayah_diffs(MushafScript::Madani1421, RewayahId::Bazzi, 1)
        .expect("bazzi diffs");
    assert!(!bazzi_diffs.silah_spans.is_empty());

    let allah_spans = engine
        .get_page_allah_name_spans_colored(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            1,
            "gold".into(),
            true,
        )
        .expect("allah spans colored");
    assert!(!allah_spans.is_empty());
    assert!(allah_spans.iter().all(|l| l.color_hex == "#F6C453"));

    // Fatiha 1:0 selection rule via FFI
    let warsh_p1 = engine
        .load_page_for_renderer(MushafRenderer::DkV2, RewayahId::Warsh, 1)
        .expect("warsh p1");
    let fatiha_1_1_word_id = warsh_p1
        .layout
        .lines
        .iter()
        .flat_map(|l| l.words.iter())
        .find(|w| w.verse_key == VerseKey { surah: 1, ayah: 1 })
        .expect("1:1 word")
        .id;
    let empty_sel = engine
        .select_verse_units_in_range(
            MushafScript::Madani1421,
            RewayahId::Warsh,
            1,
            fatiha_1_1_word_id,
            None,
        )
        .expect("warsh 1:0 sel");
    assert!(empty_sel.is_unnumbered_fatiha_basmala);
    assert!(empty_sel.units.is_empty());

    // 7. Reading List page-range projection & cooperative cancellation
    let range = engine
        .get_verse_by_verse_page_range(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            1,
            3,
            false,
            true,
            NumberingSystem::Arab,
            None,
        )
        .expect("page range 1..=3");
    assert_eq!(range.len(), 3);

    let cancel_token = FfiCancellationToken::new();
    cancel_token.cancel();
    let cancelled_res = engine.get_verse_by_verse_page_range(
        MushafScript::Madani1421,
        RewayahId::Hafs,
        1,
        5,
        false,
        true,
        NumberingSystem::Arab,
        Some(cancel_token),
    );
    assert!(matches!(cancelled_res, Err(BayaanError::Cancelled)));

    // 8. Translations, Tafaseer, Search Highlighting Ranges & Deep-Link Page/Verse Resolution
    let alquran_en = r#"{"code":200,"status":"OK","data":{"edition":{"identifier":"en.sahih","language":"en","name":"Saheeh International","englishName":"Saheeh International"},"surahs":[{"number":2,"ayahs":[{"number":262,"numberInSurah":255,"text":"Allah - there is no deity except Him, the Ever-Living, the Sustainer of all existence."}]}]}}"#;
    engine
        .import_translation_json("en.sahih".into(), alquran_en.into())
        .expect("import translation");
    let translations = engine
        .get_verse_translations(2, 255, vec!["en.sahih".into()])
        .expect("translations 2:255");
    assert_eq!(translations.len(), 1);
    assert!(translations[0].text.contains("Ever-Living"));

    let tf_ch2 = r#"{"tafsirs":[{"verse_key":"2:255","text":"<p>Ayat al-Kursi is the greatest verse in the Quran.</p>"}]}"#;
    engine
        .import_tafseer_chapter_json("169".into(), 2, tf_ch2.into())
        .expect("import tafseer ch2");
    let tafaseer = engine
        .get_verse_tafaseer(2, 255, vec!["169".into()])
        .expect("tafaseer 2:255");
    assert_eq!(tafaseer.len(), 1);
    assert!(tafaseer[0].plain_text.contains("Ayat al-Kursi"));

    let search_hits = engine
        .search_quran_text("الرحمن".into(), 10, 0, None)
        .expect("search الرحمن");
    assert!(!search_hits.is_empty());
    assert!(search_hits.iter().any(|h| !h.matches.is_empty()));

    let nav_verse = engine.parse_navigation_command("2:255".into(), None);
    assert!(matches!(
        nav_verse,
        Some(FfiNavigationCommand::Verse {
            verse_key: VerseKey {
                surah: 2,
                ayah: 255
            }
        })
    ));
    let nav_page = engine.parse_navigation_command("page 604".into(), None);
    assert!(matches!(
        nav_page,
        Some(FfiNavigationCommand::Page { page: 604 })
    ));
    assert_eq!(
        engine
            .page_for_verse(MushafScript::Madani1421, v_2_255)
            .expect("page for 2:255"),
        42
    );

    // 9. Concurrent non-blocking multi-threaded FFI Mushaf + Study reads
    let mut handles = Vec::new();
    for idx in 0..8usize {
        let eng = Arc::clone(&engine);
        let rewayah = RewayahId::ALL[idx];
        handles.push(thread::spawn(move || {
            let page = (idx as u16) * 40 + 1;
            let b = eng
                .load_page_for_renderer(MushafRenderer::DkV2, rewayah, page)
                .expect("concurrent load_page_for_renderer");
            assert_eq!(b.layout.page_number, page);
            let _ = eng
                .get_page_rewayah_diffs(MushafScript::Madani1421, rewayah, page)
                .expect("concurrent diffs");
            let _ = eng
                .get_word_study_words_tab(VerseKey { surah: 2, ayah: 2 }, Some(LanguageCode::En))
                .expect("concurrent word study");
        }));
    }
    for h in handles {
        h.join().expect("ffi worker thread joined");
    }

    // 10. MAJOR-4: Morphological Root Search via search_root_by_id & search_root (spaced + compact)
    let rahim_spaced = engine
        .search_root("ر ح م".into())
        .expect("search_root spaced")
        .expect("root ر ح م must exist");
    let rahim_compact = engine
        .search_root("رحم".into())
        .expect("search_root compact")
        .expect("compact root رحم must resolve identically");
    assert_eq!(rahim_spaced.root.id, rahim_compact.root.id);
    assert!(
        rahim_spaced.hits.len() > 100,
        "root ر ح م should match >100 Quranic ayahs across derivatives (got {})",
        rahim_spaced.hits.len()
    );
    assert!(
        rahim_spaced
            .hits
            .iter()
            .any(|h| h.verse_key == VerseKey { surah: 1, ayah: 1 }),
        "root ر ح م must match 1:1 (الرحمن / الرحيم)"
    );
    assert!(!rahim_spaced.lemmas.is_empty());

    let by_id_all = engine
        .search_root_by_id(rahim_spaced.root.id, None)
        .expect("search_root_by_id all lemmas");
    assert_eq!(by_id_all.hits.len(), rahim_spaced.hits.len());

    let first_lemma_id = by_id_all.lemmas[0].id;
    let by_id_lemma = engine
        .search_root_by_id(rahim_spaced.root.id, Some(first_lemma_id))
        .expect("search_root_by_id filtered by lemma");
    assert!(!by_id_lemma.hits.is_empty());
    assert!(by_id_lemma.hits.len() <= by_id_all.hits.len());

    // 11. MAJOR-2: Reading List Rewayah VerseUnit projection (Warsh p.1 1:0 + 1:1..1:7 split & p.2 2:1 merge)
    let warsh_vbv_p1 = engine
        .get_verse_by_verse_page_for_rewayah(
            MushafScript::Madani1421,
            RewayahId::Warsh,
            1,
            false,
            true,
            NumberingSystem::Arab,
        )
        .expect("warsh reading list p1");
    let warsh_rows_p1: Vec<_> = warsh_vbv_p1
        .entries
        .iter()
        .filter_map(|e| match e {
            FfiReadingEntry::Verse { verse } => Some(verse),
            FfiReadingEntry::SurahHeader { .. } => None,
        })
        .collect();
    // 1 unnumbered Fatiha Basmala + 7 numbered Warsh verses (1:1..1:7, splitting Hafs 1:7 into 1:6 & 1:7)
    assert_eq!(warsh_rows_p1.len(), 8);
    assert!(warsh_rows_p1[0].is_unnumbered_basmala);
    assert_eq!(warsh_rows_p1[0].row_key, "basmala");
    assert!(warsh_rows_p1[0].unit_key.is_none());
    assert!(warsh_rows_p1[0].ayah_medallion.is_none());
    assert_eq!(warsh_rows_p1[1].row_key, "1:1");
    assert_eq!(warsh_rows_p1[1].rewayah_ayah, Some(1));
    assert_eq!(warsh_rows_p1[1].hafs_keys, vec!["1:2".to_owned()]);
    assert_eq!(
        warsh_rows_p1[1]
            .ayah_medallion
            .as_ref()
            .map(|m| m.ayah_number),
        Some(1)
    );
    assert_eq!(warsh_rows_p1[6].row_key, "1:6");
    assert_eq!(warsh_rows_p1[6].hafs_keys, vec!["1:7".to_owned()]);
    assert!(
        warsh_rows_p1[6].arabic_text.contains("عَلَي۟هِم۟"),
        "inline-medallion word عَلَي۟هِم۟ must stay in Warsh 1:6 arabic_text"
    );
    assert_eq!(
        warsh_rows_p1[6]
            .ayah_medallion
            .as_ref()
            .map(|m| m.ayah_number),
        Some(6)
    );
    assert_eq!(warsh_rows_p1[7].row_key, "1:7");
    assert_eq!(warsh_rows_p1[7].hafs_keys, vec!["1:7".to_owned()]);
    assert_eq!(
        warsh_rows_p1[7]
            .ayah_medallion
            .as_ref()
            .map(|m| m.ayah_number),
        Some(7)
    );

    let warsh_vbv_p2 = engine
        .get_verse_by_verse_page_for_rewayah(
            MushafScript::Madani1421,
            RewayahId::Warsh,
            2,
            false,
            false,
            NumberingSystem::Arab,
        )
        .expect("warsh reading list p2");
    let warsh_rows_p2: Vec<_> = warsh_vbv_p2
        .entries
        .iter()
        .filter_map(|e| match e {
            FfiReadingEntry::Verse { verse } => Some(verse),
            FfiReadingEntry::SurahHeader { .. } => None,
        })
        .collect();
    assert_eq!(warsh_rows_p2[0].row_key, "2:1");
    assert_eq!(
        warsh_rows_p2[0].hafs_keys,
        vec!["2:1".to_owned(), "2:2".to_owned()]
    );

    // 12. Proactive Rust FFI exports: Tajweed text spans (no Hafs .silah!), Allah word keys & Theme Zebra
    let hafs_small_waw = "إِنَّهُۥ لَهُوَ";
    let tj_spans = analyze_text_tajweed_spans(hafs_small_waw.into(), false);
    assert!(!tj_spans.is_empty());
    assert!(
        tj_spans
            .iter()
            .all(|s| s.rule_id != 20 && s.color_argb != 0xFF8A_4FFF),
        "Hafs U+06E5/U+06E6 must NEVER be tagged as non-Hafs .silah (rule_id=20, #8A4FFF)"
    );
    assert!(is_divine_name_word("ٱللَّهِ".into()));
    assert!(!find_text_allah_name_spans("بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ".into()).is_empty());

    let qcf_allah_keys = engine
        .get_page_allah_name_word_keys(MushafScript::QcfV2, RewayahId::Hafs, 1)
        .expect("qcf page 1 allah word keys");
    assert!(qcf_allah_keys.contains(&"1:1:2".to_owned()));
    assert!(qcf_allah_keys.contains(&"1:2:2".to_owned()));

    let surah2_themes = engine.themes_for_surah(2).expect("themes_for_surah(2)");
    assert!(!surah2_themes.is_empty());
    let zebra_p2 = engine
        .get_page_theme_zebra_entries(MushafScript::Madani1421, RewayahId::Hafs, 2)
        .expect("page 2 theme zebra");
    assert!(!zebra_p2.is_empty());
    assert_eq!(zebra_p2[0].theme_index, 0);
    assert!(zebra_p2[0].is_even_theme);
}

#[test]
fn ffi_get_word_and_verse_tajweed_spans_align_compound_wbw_and_37_130() {
    let tmp_dir =
        std::env::temp_dir().join(format!("bayaan_ffi_minor2_tajweed_{}", std::process::id()));
    let _ = fs::remove_dir_all(&tmp_dir);
    let assets_dir = tmp_dir.join("bayaan_data");
    let mushaf_dir = assets_dir.join("mushaf/digitalkhatt");
    let data_dir = assets_dir.join("data");
    fs::create_dir_all(&mushaf_dir).expect("mkdir mushaf");
    fs::create_dir_all(&data_dir).expect("mkdir data");

    // Minimal valid Digital Khatt DBs so `BayaanEngine::ensure_mushaf` loads our synthetic QPC JSON.
    let words_conn = rusqlite::Connection::open(mushaf_dir.join("digital-khatt-v2.db"))
        .expect("open synthetic words db");
    words_conn
        .execute_batch(
            "CREATE TABLE words (id INTEGER PRIMARY KEY, location TEXT, surah INTEGER, ayah INTEGER, word INTEGER, text TEXT);
             INSERT INTO words VALUES (1, '1:1:1', 1, 1, 1, 'بِسْمِ');",
        )
        .expect("seed words");
    drop(words_conn);

    let pages_conn = rusqlite::Connection::open(mushaf_dir.join("digital-khatt-15-lines.db"))
        .expect("open synthetic pages db");
    pages_conn
        .execute_batch(
            "CREATE TABLE pages (page_number INTEGER, line_number INTEGER, line_type TEXT, is_centered INTEGER, first_word_id INTEGER, last_word_id INTEGER, surah_number INTEGER);
             INSERT INTO pages VALUES (1, 1, 'ayah', 1, 1, 1, 1);",
        )
        .expect("seed pages");
    drop(pages_conn);

    fs::write(
        data_dir.join("qpc-hafs-tajweed.json"),
        r#"{
            "2:181:3": {"word_index": 3476, "location": "2:181:3", "text": "بَعۡدَ"},
            "2:181:4": {"word_index": 3477, "location": "2:181:4", "text": "مَا"},
            "2:181:5": {"word_index": 3478, "location": "2:181:5", "text": "سَمِعَهُ<rule class=madda_normal>ۥ</rule>"},
            "2:181:14": {"word_index": 3487, "location": "2:181:14", "text": "عَل<rule class=madda_permissible>ِي</rule>مٌ"},
            "8:6:4": {"word_index": 23780, "location": "8:6:4", "text": "بَعۡدَ"},
            "8:6:5": {"word_index": 23781, "location": "8:6:5", "text": "مَا"},
            "8:6:7": {"word_index": 23783, "location": "8:6:7", "text": "كَأَ<rule class=ghunnah>نّ</rule>َمَا"},
            "8:6:12": {"word_index": 23788, "location": "8:6:12", "text": "يَ<rule class=ikhafa>نظ</rule>ُر<rule class=madda_permissible>ُو</rule>نَ"},
            "13:37:8": {"word_index": 34301, "location": "13:37:8", "text": "<rule class=\"ikhafa_shafawi\">ب</rule>َعۡدَ"},
            "13:37:9": {"word_index": 34302, "location": "13:37:9", "text": "مَا"},
            "13:37:10": {"word_index": 34303, "location": "13:37:10", "text": "ج<rule class=madda_obligatory_mottasel>َا</rule>ٓءَكَ"},
            "13:37:20": {"word_index": 34313, "location": "13:37:20", "text": "و<rule class=madda_permissible>َا</rule><rule class=qalaqah>ق</rule>ٍ"},
            "37:130:1": {"word_index": 61956, "location": "37:130:1", "text": "سَلَ<rule class=madda_normal>ـٰ</rule>مٌ"},
            "37:130:2": {"word_index": 61957, "location": "37:130:2", "text": "عَلَ<rule class=madda_obligatory_monfasel>ىٰٓ</rule>"},
            "37:130:3": {"word_index": 61958, "location": "37:130:3", "text": "إِلۡ"},
            "37:130:4": {"word_index": 61959, "location": "37:130:4", "text": "يَاس<rule class=madda_permissible>ِي</rule>نَ"}
        }"#,
    )
    .expect("write synthetic qpc-hafs-tajweed.json");

    let user_db = tmp_dir.join("user.db");
    let engine = BayaanEngine::open_fast(
        assets_dir.to_string_lossy().into_owned(),
        Some(user_db.to_string_lossy().into_owned()),
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_fast synthetic");

    let v2_181 = VerseKey {
        surah: 2,
        ayah: 181,
    };
    assert!(
        engine
            .get_word_tajweed_spans(v2_181, 3, "بَعْدَ مَا".to_owned(), false)
            .expect("2:181:3")
            .is_empty()
    );
    assert!(
        engine
            .get_word_tajweed_spans(v2_181, 4, "سَمِعَهُۥ".to_owned(), false)
            .expect("2:181:4")
            .iter()
            .any(|s| s.rule_id == 4)
    );
    assert!(
        engine
            .get_word_tajweed_spans(v2_181, 13, "عَلِيمٌۭ".to_owned(), false)
            .expect("2:181:13")
            .iter()
            .any(|s| s.rule_id == 3)
    );

    let v8_6 = VerseKey { surah: 8, ayah: 6 };
    assert!(
        engine
            .get_word_tajweed_spans(v8_6, 4, "بَعْدَ مَا".to_owned(), false)
            .expect("8:6:4")
            .is_empty()
    );
    assert!(
        engine
            .get_word_tajweed_spans(v8_6, 6, "كَأَنَّمَا".to_owned(), false)
            .expect("8:6:6")
            .iter()
            .any(|s| s.rule_id == 6)
    );
    let sp_8_6_11 = engine
        .get_word_tajweed_spans(v8_6, 11, "يَنظُرُونَ".to_owned(), false)
        .expect("8:6:11");
    assert!(sp_8_6_11.iter().any(|s| s.rule_id == 9));
    assert!(sp_8_6_11.iter().any(|s| s.rule_id == 3));

    let v13_37 = VerseKey {
        surah: 13,
        ayah: 37,
    };
    let sp_13_37_8 = engine
        .get_word_tajweed_spans(v13_37, 8, "بَعْدَ مَا".to_owned(), false)
        .expect("13:37:8");
    assert!(
        sp_13_37_8
            .iter()
            .any(|s| s.rule_id == 10 && s.start_char == 0 && s.end_char == 1)
    );
    assert!(
        engine
            .get_word_tajweed_spans(v13_37, 9, "جَآءَكَ".to_owned(), false)
            .expect("13:37:9")
            .iter()
            .any(|s| s.rule_id == 1)
    );
    assert!(
        engine
            .get_word_tajweed_spans(v13_37, 19, "وَاقٍۢ".to_owned(), false)
            .expect("13:37:19")
            .iter()
            .any(|s| s.rule_id == 3)
    );

    let v37_130 = VerseKey {
        surah: 37,
        ayah: 130,
    };
    let unsplit = "سَلَٰمٌ عَلَىٰٓ إِلْيَاسِينَ".to_owned();
    let unsplit_chars: Vec<char> = unsplit.chars().collect();
    let unsplit_spans = engine
        .get_verse_tajweed_spans(v37_130, unsplit, false)
        .expect("37:130 unsplit");
    assert!(unsplit_spans.iter().any(|s| {
        s.rule_id == 3
            && unsplit_chars[s.start_char as usize..s.end_char as usize]
                .iter()
                .collect::<String>()
                == "ِي"
    }));
    let spaced = "سَلَٰمٌ عَلَىٰٓ إِلْ يَاسِينَ".to_owned();
    let spaced_chars: Vec<char> = spaced.chars().collect();
    let spaced_spans = engine
        .get_verse_tajweed_spans(v37_130, spaced, false)
        .expect("37:130 spaced");
    assert!(spaced_spans.iter().any(|s| {
        s.rule_id == 3
            && spaced_chars[s.start_char as usize..s.end_char as usize]
                .iter()
                .collect::<String>()
                == "ِي"
    }));

    let _ = fs::remove_dir_all(&tmp_dir);
}
