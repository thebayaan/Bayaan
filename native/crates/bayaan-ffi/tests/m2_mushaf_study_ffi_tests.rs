use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::thread;

use bayaan_ffi::{
    BayaanEngine, FfiCancellationToken, FfiMemoryTier, FfiNavigationCommand, FfiReadingEntry,
    analyze_text_tajweed_spans, find_text_allah_name_spans, is_divine_name_word,
    patch_qcf_font_variant, word_audio_url,
};
use bayaan_models::{
    BayaanError, LanguageCode, MushafRenderer, MushafScript, NumberingSystem, RewayahId, VerseKey,
};

fn assets_linked_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
}

/// Builds a minimal valid TrueType sfnt font with `head`, `hhea`, `maxp`, `cmap`, `hmtx`,
/// `COLR`, `CPAL` (for testing QCF V4 atomic commit, `COLR`/`CPAL` patching, and `ttf-parser` layout).
fn build_minimal_valid_qcf_ttf() -> Vec<u8> {
    let mut head = vec![0u8; 54];
    head[0..4].copy_from_slice(&0x0001_0000u32.to_be_bytes());
    head[12..16].copy_from_slice(&0x5F0F_3CF5u32.to_be_bytes());
    head[18..20].copy_from_slice(&1000u16.to_be_bytes());
    head[50..52].copy_from_slice(&1i16.to_be_bytes());

    let mut hhea = vec![0u8; 36];
    hhea[0..4].copy_from_slice(&0x0001_0000u32.to_be_bytes());
    hhea[4..6].copy_from_slice(&800i16.to_be_bytes());
    hhea[6..8].copy_from_slice(&(-200i16).to_be_bytes());
    hhea[34..36].copy_from_slice(&2u16.to_be_bytes());

    let mut maxp = vec![0u8; 6];
    maxp[0..4].copy_from_slice(&0x0000_5000u32.to_be_bytes());
    maxp[4..6].copy_from_slice(&2u16.to_be_bytes());

    // Map U+FC41 -> gid 1
    let mut cmap_sub = Vec::new();
    cmap_sub.extend_from_slice(&4u16.to_be_bytes());
    cmap_sub.extend_from_slice(&32u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    cmap_sub.extend_from_slice(&4u16.to_be_bytes());
    cmap_sub.extend_from_slice(&2u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    cmap_sub.extend_from_slice(&2u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0xFC41u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0xFFFFu16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0xFC41u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0xFFFFu16.to_be_bytes());
    let delta0: i16 = 1i32.wrapping_sub(0xFC41) as i16;
    cmap_sub.extend_from_slice(&delta0.to_be_bytes());
    cmap_sub.extend_from_slice(&1i16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());

    let mut cmap = Vec::new();
    cmap.extend_from_slice(&0u16.to_be_bytes());
    cmap.extend_from_slice(&1u16.to_be_bytes());
    cmap.extend_from_slice(&3u16.to_be_bytes());
    cmap.extend_from_slice(&1u16.to_be_bytes());
    cmap.extend_from_slice(&12u32.to_be_bytes());
    cmap.extend_from_slice(&cmap_sub);

    let mut hmtx = Vec::new();
    hmtx.extend_from_slice(&950u16.to_be_bytes());
    hmtx.extend_from_slice(&0i16.to_be_bytes());
    hmtx.extend_from_slice(&1450u16.to_be_bytes());
    hmtx.extend_from_slice(&0i16.to_be_bytes());

    let mut colr = vec![0u8; 14];
    colr[0..2].copy_from_slice(&0u16.to_be_bytes());

    let mut cpal = Vec::new();
    cpal.extend_from_slice(&0u16.to_be_bytes());
    cpal.extend_from_slice(&1u16.to_be_bytes());
    cpal.extend_from_slice(&2u16.to_be_bytes());
    cpal.extend_from_slice(&2u16.to_be_bytes());
    cpal.extend_from_slice(&16u32.to_be_bytes());
    cpal.extend_from_slice(&0u16.to_be_bytes());
    cpal.extend_from_slice(&1u16.to_be_bytes());
    cpal.extend_from_slice(&[0x10, 0x20, 0x30, 0xFF]);
    cpal.extend_from_slice(&[0xAA, 0xBB, 0xCC, 0xFF]);

    // Pad with an extra dummy table so file length >= QCF_MIN_VALID_FONT_BYTES (1024 bytes)
    let pad_table = vec![0u8; 1024];

    let mut tables: Vec<([u8; 4], Vec<u8>)> = vec![
        (*b"COLR", colr),
        (*b"CPAL", cpal),
        (*b"cmap", cmap),
        (*b"head", head),
        (*b"hhea", hhea),
        (*b"hmtx", hmtx),
        (*b"maxp", maxp),
        (*b"zzzz", pad_table),
    ];
    tables.sort_by_key(|(tag, _)| *tag);

    let mut out = Vec::new();
    out.extend_from_slice(&0x0001_0000u32.to_be_bytes());
    out.extend_from_slice(&(tables.len() as u16).to_be_bytes());
    out.extend_from_slice(&[0u8; 6]);

    let mut offset = 12 + tables.len() * 16;
    let mut payloads = Vec::new();
    for (tag, mut data) in tables {
        let len = data.len() as u32;
        while data.len() % 4 != 0 {
            data.push(0);
        }
        out.extend_from_slice(&tag);
        out.extend_from_slice(&0u32.to_be_bytes());
        out.extend_from_slice(&(offset as u32).to_be_bytes());
        out.extend_from_slice(&len.to_be_bytes());
        offset += data.len();
        payloads.push(data);
    }
    for p in payloads {
        out.extend_from_slice(&p);
    }
    out
}

#[test]
fn qcf_v4_font_manager_paths_legacy_sweep_lru_and_word_audio_url_ffi() {
    // 1. Word Audio URL (top-level + engine method) strictly from 1-based word-only position
    assert_eq!(
        word_audio_url(2, 2, 5).expect("valid 2:2 word 5"),
        "https://audio.qurancdn.com/wbw/002_002_005.mp3"
    );
    assert_eq!(
        word_audio_url(114, 6, 3).expect("valid 114:6 word 3"),
        "https://audio.qurancdn.com/wbw/114_006_003.mp3"
    );
    assert!(word_audio_url(2, 2, 0).is_err());

    let engine = BayaanEngine::in_memory().expect("in-memory engine");
    assert_eq!(
        engine
            .word_audio_url(2, 2, 5)
            .expect("engine word_audio_url"),
        "https://audio.qurancdn.com/wbw/002_002_005.mp3"
    );

    // 2. Renderer resolution, 20-rewayah taxonomy, 4 Allah colors, 5+1 verse highlight palette
    assert_eq!(engine.rewayah_taxonomy().len(), 20);
    assert_eq!(
        engine
            .resolve_rewayah_slug("al-susi".into())
            .expect("al-susi")
            .bundled_id,
        Some(RewayahId::Susi)
    );
    assert_eq!(
        engine
            .resolve_rewayah_slug("hisham".into())
            .expect("hisham")
            .bundled_id,
        None
    );

    let indopak_warsh = engine.resolve_mushaf_renderer(MushafRenderer::DkIndopak, RewayahId::Warsh);
    assert!(indopak_warsh.hafs_only_gated);
    assert_eq!(indopak_warsh.effective_renderer, MushafRenderer::DkV2);
    assert_eq!(indopak_warsh.total_pages, 604);

    let qcf_bazzi = engine.resolve_mushaf_renderer(MushafRenderer::QcfV2, RewayahId::Bazzi);
    assert!(qcf_bazzi.uses_dk_fallback);
    assert!(!qcf_bazzi.uses_qcf_glyphs);
    assert_eq!(qcf_bazzi.total_pages, 604);

    assert_eq!(engine.allah_name_highlight_options().len(), 4);
    let palette = engine.verse_highlight_palette();
    assert_eq!(palette.len(), 6);
    assert!(
        palette
            .iter()
            .any(|c| c.is_bookmark_tint && c.rgb_hex == "#40BEBE")
    );

    // 3. QCF V4 Font Manager: URL, Documents/qcf-fonts/p{page}-v4.ttf, .part atomic commit,
    //    legacy QCF2 sweep, and 24-typeface LRU across v4 / v4-dark / v4-mono
    let docs_dir =
        std::env::temp_dir().join(format!("bayaan_m2_qcf_ffi_test_{}", std::process::id()));
    let _ = fs::remove_dir_all(&docs_dir);
    fs::create_dir_all(&docs_dir).expect("create temp docs dir");
    let docs_str = docs_dir.to_string_lossy().into_owned();

    let path_p1 = engine
        .qcf_font_path_for_page(docs_str.clone(), 1)
        .expect("p1 path");
    assert!(
        path_p1.ends_with("/qcf-fonts/p1-v4.ttf") || path_p1.ends_with("\\qcf-fonts\\p1-v4.ttf"),
        "expected Documents/qcf-fonts/p1-v4.ttf, got {path_p1}"
    );
    assert!(
        !engine
            .is_qcf_page_ready(docs_str.clone(), 1)
            .expect("ready check")
    );

    let plan = engine
        .plan_qcf_page_download(docs_str.clone(), 1)
        .expect("plan p1");
    assert_eq!(plan.specs.len(), 1);
    assert_eq!(
        plan.specs[0].url,
        "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p1.ttf"
    );
    assert!(plan.specs[0].part_path.ends_with("p1-v4.ttf.part"));
    assert_eq!(plan.specs[0].final_path, path_p1);

    // Write valid synthetic QCF TTF to .part and commit atomically
    let qcf_dir = docs_dir.join("qcf-fonts");
    fs::create_dir_all(&qcf_dir).expect("create qcf-fonts dir");
    let ttf_bytes = build_minimal_valid_qcf_ttf();
    fs::write(&plan.specs[0].part_path, &ttf_bytes).expect("write .part");
    let committed = engine
        .qcf_commit_staged_font(docs_str.clone(), 1)
        .expect("commit atomic");
    assert_eq!(committed, path_p1);
    assert!(
        engine
            .is_qcf_page_ready(docs_str.clone(), 1)
            .expect("p1 ready")
    );

    // Verify COLR/CPAL variant patching via FFI
    let mono = patch_qcf_font_variant(ttf_bytes.clone(), "v4-mono".into());
    let dark = patch_qcf_font_variant(ttf_bytes.clone(), "v4-dark".into());
    assert!(mono.windows(4).any(|w| w == b"COLX"));
    assert_ne!(dark, ttf_bytes);

    // Place legacy QCF2 files + stale part and sweep while preserving p1-v4.ttf
    fs::write(qcf_dir.join("QCF2001.ttf"), b"legacy-v2-font").expect("write legacy");
    fs::write(qcf_dir.join("QCF2002.ttf.download"), b"legacy-partial").expect("write legacy dl");
    let cleanup_plan = engine.qcf_plan_legacy_cleanup(docs_str.clone());
    assert_eq!(cleanup_plan.legacy_files_to_remove.len(), 2);
    let report = engine
        .qcf_sweep_legacy_fonts(docs_str.clone())
        .expect("sweep legacy");
    assert_eq!(report.removed_legacy_files, 2);
    assert!(
        engine
            .is_qcf_page_ready(docs_str.clone(), 1)
            .expect("v4 preserved")
    );

    // 24-typeface LRU across v4 / v4-dark / v4-mono
    for i in 1..=24u16 {
        let variant = match i % 3 {
            0 => "v4-mono",
            1 => "v4",
            _ => "v4-dark",
        };
        let res = engine
            .qcf_record_typeface_loaded(i, variant.into(), 120_000)
            .expect("record typeface");
        assert!(res.evicted_page.is_none());
        assert_eq!(res.capacity, 24);
    }
    let res25 = engine
        .qcf_record_typeface_loaded(25, "v4".into(), 120_000)
        .expect("record 25th typeface");
    assert_eq!(res25.evicted_page, Some(1));
    assert_eq!(res25.evicted_variant.as_deref(), Some("v4"));
    assert_eq!(res25.live_count, 24);

    let stats = engine
        .qcf_cache_stats(docs_str.clone())
        .expect("cache stats");
    assert_eq!(stats.loaded_typefaces, 24);
    assert_eq!(stats.downloaded_pages_on_disk, 1);
    assert_eq!(stats.evictions, 1);

    let _ = fs::remove_dir_all(&docs_dir);
}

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
fn staged_ios_bayaan_data_loads_all_14_rewayah_overlays_and_by_surah_basmalas() {
    let staged_root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("ios")
        .join("BayaanApp")
        .join("Resources")
        .join("bayaan_data");
    if !staged_root.is_dir() {
        return;
    }

    let dk_dir = staged_root
        .join("databases")
        .join("mushaf")
        .join("digitalkhatt");
    for prefix in [
        "bazzi", "doori", "qaloon", "qumbul", "shouba", "soosi", "warsh",
    ] {
        assert!(
            dk_dir.join(format!("{prefix}-diff.json")).is_file(),
            "staged iOS bundle missing {prefix}-diff.json"
        );
        assert!(
            dk_dir.join(format!("{prefix}-basmala.json")).is_file(),
            "staged iOS bundle missing {prefix}-basmala.json"
        );
    }

    let tmp_dir = std::env::temp_dir().join(format!(
        "bayaan_staged_test_{}_{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0)
    ));
    fs::create_dir_all(&tmp_dir).expect("create temp dir");
    let user_db = tmp_dir.join("staged_user.db");
    let engine = BayaanEngine::open_assets_dir(
        staged_root.display().to_string(),
        Some(user_db.display().to_string()),
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open staged bayaan_data");

    // Verify diffs & Silah load live from staged bayaan_data (never empty fallback!)
    let bazzi_p1 = engine
        .get_page_rewayah_diffs(MushafScript::Madani1421, RewayahId::Bazzi, 1)
        .expect("staged bazzi p1 diffs");
    assert!(
        !bazzi_p1.silah_spans.is_empty(),
        "staged bayaan_data must yield live Bazzi #8A4FFF Silah spans"
    );
    assert!(
        !bazzi_p1.word_diffs.is_empty(),
        "staged bayaan_data must yield live Bazzi #FF6B35 word diffs"
    );

    // Verify Al-Susi bySurah Basmala overrides fire on shaped Surah 14 (p.255) & Surah 15 (p.262)
    for (page, expected_surah) in [(255u16, 14u16), (262u16, 15u16)] {
        let shaped = engine
            .shape_mushaf_page_for_renderer(
                MushafRenderer::DkV2,
                RewayahId::Susi,
                page,
                390.0,
                780.0,
                false,
                false,
                Some(22.0),
                None,
            )
            .expect("shape staged Susi page");
        let basmala_line = shaped
            .page
            .lines
            .iter()
            .find(|l| l.line_type == bayaan_models::MushafLineType::Basmallah)
            .unwrap_or_else(|| panic!("expected Basmallah line on page {page}"));
        assert_eq!(basmala_line.surah_number, Some(expected_surah));
        assert!(
            basmala_line.text.starts_with("بِّسْمِ"),
            "Susi surah {expected_surah} on page {page} must shape shadda-on-ba Basmala, got '{}'",
            basmala_line.text
        );

        let dec = engine
            .get_page_decorations_for_rewayah(
                MushafScript::Madani1421,
                RewayahId::Susi,
                page,
                NumberingSystem::Arab,
            )
            .expect("staged Susi decorations");
        let marker = dec
            .basmala_markers
            .iter()
            .find(|m| m.surah_number == Some(expected_surah))
            .unwrap_or_else(|| panic!("expected Basmala marker for surah {expected_surah}"));
        assert!(marker.text.starts_with("بِّسْمِ"));
    }

    // Verify line-1 Basmala page (Page 77 = Surah 4) resolves surah_number & rewayah Basmala
    let p77_dec = engine
        .get_page_decorations_for_rewayah(
            MushafScript::Madani1421,
            RewayahId::Warsh,
            77,
            NumberingSystem::Arab,
        )
        .expect("staged Warsh p77 decorations");
    assert_eq!(p77_dec.basmala_markers.len(), 1);
    assert_eq!(p77_dec.basmala_markers[0].line_number, 1);
    assert_eq!(p77_dec.basmala_markers[0].surah_number, Some(4));
    assert!(p77_dec.basmala_markers[0].text.starts_with("بِس۟مِ"));

    // MAJOR-1 live-asset regression: QPC Tajweed MUST be loaded and `get_word_tajweed_spans`
    // must align words 2..N against their exact QPC word positions (never pos 1).
    let status = engine.asset_status().expect("staged asset_status");
    assert!(
        status.qpc_tajweed_loaded,
        "staged bayaan_data must load data/qpc-hafs-tajweed.json"
    );

    // Canonical rule IDs (`crates/bayaan-ffi/src/mushaf_types.rs`):
    // 3 = madda_permissible, 4 = madda_normal, 5 = custom-alef-maksora,
    // 13 = tafkhim, 16 = idgham_wo_ghunnah, 18 = ham_wasl, 19 = laam_shamsiyah.
    let uthmani = |w: &bayaan_models::WbwWord| w.text_uthmani.clone().expect("text_uthmani");
    let v1_1 = VerseKey { surah: 1, ayah: 1 };
    let wbw_1_1 = engine
        .wbw_for_verse(v1_1, Some(LanguageCode::En))
        .expect("live wbw 1:1");
    assert_eq!(wbw_1_1.len(), 4);
    let sp_1_1_1 = engine
        .get_word_tajweed_spans(v1_1, 1, uthmani(&wbw_1_1[0]), false)
        .expect("1:1:1 spans");
    assert!(sp_1_1_1.is_empty(), "1:1:1 بِسْمِ has 0 QPC Tajweed rules");

    let sp_1_1_2 = engine
        .get_word_tajweed_spans(v1_1, 2, uthmani(&wbw_1_1[1]), false)
        .expect("1:1:2 spans");
    assert!(
        sp_1_1_2.iter().any(|s| s.rule_id == 18),
        "1:1:2 ٱللَّهِ must emit ham_wasl (18), got {sp_1_1_2:?}"
    );

    let sp_1_1_3 = engine
        .get_word_tajweed_spans(v1_1, 3, uthmani(&wbw_1_1[2]), false)
        .expect("1:1:3 spans");
    assert!(
        sp_1_1_3.iter().any(|s| s.rule_id == 18),
        "1:1:3 ٱلرَّحْمَـٰنِ must emit ham_wasl (18), got {sp_1_1_3:?}"
    );
    assert!(
        sp_1_1_3.iter().any(|s| s.rule_id == 19),
        "1:1:3 ٱلرَّحْمَـٰنِ must emit laam_shamsiyah (19), got {sp_1_1_3:?}"
    );
    assert!(
        sp_1_1_3.iter().any(|s| s.rule_id == 4),
        "1:1:3 ٱلرَّحْمَـٰنِ must emit madda_normal (4), got {sp_1_1_3:?}"
    );

    let sp_1_1_4 = engine
        .get_word_tajweed_spans(v1_1, 4, uthmani(&wbw_1_1[3]), false)
        .expect("1:1:4 spans");
    assert!(
        sp_1_1_4.iter().any(|s| s.rule_id == 18),
        "1:1:4 ٱلرَّحِيمِ must emit ham_wasl (18), got {sp_1_1_4:?}"
    );
    assert!(
        sp_1_1_4.iter().any(|s| s.rule_id == 19),
        "1:1:4 ٱلرَّحِيمِ must emit laam_shamsiyah (19), got {sp_1_1_4:?}"
    );
    assert!(
        sp_1_1_4.iter().any(|s| s.rule_id == 3),
        "1:1:4 ٱلرَّحِيمِ must emit madda_permissible (3), got {sp_1_1_4:?}"
    );

    // Verify 2:2 across all 7 live `wbw-en.db` words (including waqf-bearing pos 4-5 & U+06ED pos 6).
    let v2_2 = VerseKey { surah: 2, ayah: 2 };
    let wbw_2_2 = engine
        .wbw_for_verse(v2_2, Some(LanguageCode::En))
        .expect("live wbw 2:2");
    assert_eq!(wbw_2_2.len(), 7);

    let sp_2_2_2 = engine
        .get_word_tajweed_spans(v2_2, 2, uthmani(&wbw_2_2[1]), false)
        .expect("2:2:2 spans");
    assert!(
        sp_2_2_2.iter().any(|s| s.rule_id == 18),
        "2:2:2 ٱلْكِتَـٰبُ must emit ham_wasl (18), got {sp_2_2_2:?}"
    );
    assert!(
        sp_2_2_2.iter().any(|s| s.rule_id == 4),
        "2:2:2 ٱلْكِتَـٰبُ must emit madda_normal (4), got {sp_2_2_2:?}"
    );

    let sp_2_2_3 = engine
        .get_word_tajweed_spans(v2_2, 3, uthmani(&wbw_2_2[2]), false)
        .expect("2:2:3 spans");
    assert!(
        sp_2_2_3.is_empty(),
        "2:2:3 لَا must emit 0 spans (no bogus madda_normal from pos 1), got {sp_2_2_3:?}"
    );

    let sp_2_2_6 = engine
        .get_word_tajweed_spans(v2_2, 6, uthmani(&wbw_2_2[5]), false)
        .expect("2:2:6 spans");
    assert!(
        sp_2_2_6.iter().any(|s| s.rule_id == 16),
        "2:2:6 هُدًۭى must emit idgham_wo_ghunnah (16), got {sp_2_2_6:?}"
    );
    assert!(
        sp_2_2_6.iter().all(|s| s.rule_id != 4 && s.rule_id != 5),
        "2:2:6 هُدًۭى must NOT receive bogus madda_normal from pos 1, got {sp_2_2_6:?}"
    );

    let sp_2_2_7 = engine
        .get_word_tajweed_spans(v2_2, 7, uthmani(&wbw_2_2[6]), false)
        .expect("2:2:7 spans");
    assert!(
        sp_2_2_7.iter().any(|s| s.rule_id == 16),
        "2:2:7 لِّلْمُتَّقِينَ must emit idgham_wo_ghunnah (16), got {sp_2_2_7:?}"
    );
    assert!(
        sp_2_2_7.iter().any(|s| s.rule_id == 3),
        "2:2:7 لِّلْمُتَّقِينَ must emit madda_permissible (3), got {sp_2_2_7:?}"
    );
    assert!(
        sp_2_2_7.iter().all(|s| s.rule_id != 4 && s.rule_id != 5),
        "2:2:7 لِّلْمُتَّقِينَ must NOT receive bogus madda_normal from pos 1, got {sp_2_2_7:?}"
    );

    // @ai-start
    // Painted text keeps the same Tajweed colors in dark mode, as in the RN reader.
    let sp_2_2_7_dark = engine
        .get_word_tajweed_spans(v2_2, 7, uthmani(&wbw_2_2[6]), true)
        .expect("2:2:7 dark spans");
    assert_eq!(sp_2_2_7.len(), sp_2_2_7_dark.len());
    for (light, dark) in sp_2_2_7.iter().zip(&sp_2_2_7_dark) {
        assert_eq!(light.color_argb, dark.color_argb);
    }
    // @ai-end

    // Full-verse `get_verse_tajweed_spans` on WBW space-joined 2:2 (contains standalone `ۛ`
    // waqf tokens after pos 4 & pos 5) must keep pos 6 & pos 7 aligned!
    let full_2_2: String = wbw_2_2.iter().map(uthmani).collect::<Vec<_>>().join(" ");
    let verse_2_2_spans = engine
        .get_verse_tajweed_spans(v2_2, full_2_2.clone(), false)
        .expect("full 2:2 verse tajweed spans");
    let full_2_2_chars: Vec<char> = full_2_2.chars().collect();
    assert!(
        verse_2_2_spans.iter().any(|s| s.rule_id == 16),
        "full 2:2 verse spans must retain idgham_wo_ghunnah after space-separated waqf marks"
    );
    assert!(
        verse_2_2_spans.iter().any(|s| s.rule_id == 3),
        "full 2:2 verse spans must retain madda_permissible on final word"
    );
    for sp in &verse_2_2_spans {
        assert!((sp.end_char as usize) <= full_2_2_chars.len());
        let slice: String = full_2_2_chars[sp.start_char as usize..sp.end_char as usize]
            .iter()
            .collect();
        assert!(
            !slice.contains('\u{06DB}'),
            "waqf mark U+06DB must never be colored in full verse spans"
        );
    }

    // 37:130 word 3 (`إِلْ يَاسِينَ`) multi-token slot aligns across QPC [3, 4], and
    // `get_verse_tajweed_spans` aligns both 4-token (`إِلْ يَاسِينَ`) and unsplit 3-token
    // (`إِلْيَاسِينَ`) forms accurately via QPC.
    let v37_130 = VerseKey {
        surah: 37,
        ayah: 130,
    };
    let wbw_37_130 = engine
        .wbw_for_verse(v37_130, Some(LanguageCode::En))
        .expect("live wbw 37:130");
    let sp_37_130_3 = engine
        .get_word_tajweed_spans(v37_130, 3, uthmani(&wbw_37_130[2]), false)
        .expect("37:130:3 spans");
    assert!(
        sp_37_130_3.iter().any(|s| s.rule_id == 3),
        "37:130:3 إِلْ يَاسِينَ must emit madda_permissible (3), got {sp_37_130_3:?}"
    );
    let full_37_130_spaced: String = wbw_37_130.iter().map(uthmani).collect::<Vec<_>>().join(" ");
    let v37_130_spaced_chars: Vec<char> = full_37_130_spaced.chars().collect();
    let v37_130_spaced_spans = engine
        .get_verse_tajweed_spans(v37_130, full_37_130_spaced.clone(), false)
        .expect("37:130 spaced verse spans");
    assert!(
        v37_130_spaced_spans.iter().any(|s| {
            s.rule_id == 3
                && v37_130_spaced_chars[s.start_char as usize..s.end_char as usize]
                    .iter()
                    .collect::<String>()
                    == "ِي"
        }),
        "37:130 spaced verse spans must QPC-align يَاسِينَ as ِي, got {v37_130_spaced_spans:?}"
    );
    let full_37_130_unsplit = "سَلَـٰمٌ عَلَىٰٓ إِلْيَاسِينَ".to_owned();
    let v37_130_unsplit_chars: Vec<char> = full_37_130_unsplit.chars().collect();
    let v37_130_unsplit_spans = engine
        .get_verse_tajweed_spans(v37_130, full_37_130_unsplit.clone(), false)
        .expect("37:130 unsplit verse spans");
    assert!(
        v37_130_unsplit_spans.iter().any(|s| {
            s.rule_id == 3
                && v37_130_unsplit_chars[s.start_char as usize..s.end_char as usize]
                    .iter()
                    .collect::<String>()
                    == "ِي"
        }),
        "37:130 unsplit verse spans must QPC-align token 3 via dk_to_qpc [3,4] as ِي, got {v37_130_unsplit_spans:?}"
    );

    // MINOR-2 live-asset regression: 3 compound-word verses (`2:181`, `8:6`, `13:37`) map WBW/QUL
    // `word_position` through `qul_to_dk_positions` so compound `بَعْدَ مَا` and every subsequent
    // WBW word align with exact QPC Tajweed rules.
    let v2_181 = VerseKey {
        surah: 2,
        ayah: 181,
    };
    let wbw_2_181 = engine
        .wbw_for_verse(v2_181, Some(LanguageCode::En))
        .expect("live wbw 2:181");
    assert_eq!(wbw_2_181.len(), 13);
    let sp_2_181_3 = engine
        .get_word_tajweed_spans(v2_181, 3, uthmani(&wbw_2_181[2]), false)
        .expect("2:181:3 spans");
    assert!(
        sp_2_181_3.is_empty(),
        "2:181:3 بَعْدَ مَا has 0 QPC Tajweed rules, got {sp_2_181_3:?}"
    );
    let sp_2_181_4 = engine
        .get_word_tajweed_spans(v2_181, 4, uthmani(&wbw_2_181[3]), false)
        .expect("2:181:4 spans");
    assert!(
        sp_2_181_4.iter().any(|s| s.rule_id == 4),
        "2:181:4 سَمِعَهُۥ (DK 5) must emit madda_normal (4), got {sp_2_181_4:?}"
    );
    let sp_2_181_5 = engine
        .get_word_tajweed_spans(v2_181, 5, uthmani(&wbw_2_181[4]), false)
        .expect("2:181:5 spans");
    assert!(
        sp_2_181_5.iter().any(|s| s.rule_id == 6),
        "2:181:5 فَإِنَّمَآ (DK 6) must emit ghunnah (6), got {sp_2_181_5:?}"
    );
    assert!(
        sp_2_181_5.iter().any(|s| s.rule_id == 2),
        "2:181:5 فَإِنَّمَآ (DK 6) must emit madda_obligatory_monfasel (2), got {sp_2_181_5:?}"
    );
    let sp_2_181_13 = engine
        .get_word_tajweed_spans(v2_181, 13, uthmani(&wbw_2_181[12]), false)
        .expect("2:181:13 spans");
    assert!(
        sp_2_181_13.iter().any(|s| s.rule_id == 3),
        "2:181:13 عَلِيمٌۭ (DK 14) must emit madda_permissible (3), got {sp_2_181_13:?}"
    );

    let v8_6 = VerseKey { surah: 8, ayah: 6 };
    let wbw_8_6 = engine
        .wbw_for_verse(v8_6, Some(LanguageCode::En))
        .expect("live wbw 8:6");
    assert_eq!(wbw_8_6.len(), 11);
    let sp_8_6_4 = engine
        .get_word_tajweed_spans(v8_6, 4, uthmani(&wbw_8_6[3]), false)
        .expect("8:6:4 spans");
    assert!(
        sp_8_6_4.is_empty(),
        "8:6:4 بَعْدَ مَا has 0 QPC Tajweed rules, got {sp_8_6_4:?}"
    );
    let sp_8_6_6 = engine
        .get_word_tajweed_spans(v8_6, 6, uthmani(&wbw_8_6[5]), false)
        .expect("8:6:6 spans");
    assert!(
        sp_8_6_6.iter().any(|s| s.rule_id == 6),
        "8:6:6 كَأَنَّمَا (DK 7) must emit ghunnah (6), got {sp_8_6_6:?}"
    );
    let sp_8_6_11 = engine
        .get_word_tajweed_spans(v8_6, 11, uthmani(&wbw_8_6[10]), false)
        .expect("8:6:11 spans");
    assert!(
        sp_8_6_11.iter().any(|s| s.rule_id == 9),
        "8:6:11 يَنظُرُونَ (DK 12) must emit ikhafa (9), got {sp_8_6_11:?}"
    );
    assert!(
        sp_8_6_11.iter().any(|s| s.rule_id == 3),
        "8:6:11 يَنظُرُونَ (DK 12) must emit madda_permissible (3), got {sp_8_6_11:?}"
    );

    let v13_37 = VerseKey {
        surah: 13,
        ayah: 37,
    };
    let wbw_13_37 = engine
        .wbw_for_verse(v13_37, Some(LanguageCode::En))
        .expect("live wbw 13:37");
    assert_eq!(wbw_13_37.len(), 19);
    let sp_13_37_8 = engine
        .get_word_tajweed_spans(v13_37, 8, uthmani(&wbw_13_37[7]), false)
        .expect("13:37:8 spans");
    assert!(
        sp_13_37_8
            .iter()
            .any(|s| s.rule_id == 10 && s.start_char == 0 && s.end_char == 1),
        "13:37:8 بَعْدَ مَا (DK [8,9]) must emit ikhafa_shafawi (10) on ب, got {sp_13_37_8:?}"
    );
    let sp_13_37_9 = engine
        .get_word_tajweed_spans(v13_37, 9, uthmani(&wbw_13_37[8]), false)
        .expect("13:37:9 spans");
    assert!(
        sp_13_37_9.iter().any(|s| s.rule_id == 1),
        "13:37:9 جَآءَكَ (DK 10) must emit madda_obligatory_mottasel (1), got {sp_13_37_9:?}"
    );
    let sp_13_37_19 = engine
        .get_word_tajweed_spans(v13_37, 19, uthmani(&wbw_13_37[18]), false)
        .expect("13:37:19 spans");
    assert!(
        sp_13_37_19.iter().any(|s| s.rule_id == 3),
        "13:37:19 وَاقٍۢ (DK 20) must emit madda_permissible (3), got {sp_13_37_19:?}"
    );
    let _ = fs::remove_dir_all(&tmp_dir);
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
