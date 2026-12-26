// @ai-generated
//! QCF fonts and word audio.

use super::*;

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
