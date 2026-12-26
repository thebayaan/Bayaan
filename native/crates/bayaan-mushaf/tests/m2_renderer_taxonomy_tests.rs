//! Renderer gating, rewayah taxonomy and colour palette parity.

use bayaan_models::{
    MushafRenderer, RewayahId, VERSE_HIGHLIGHT_COLORS, all_verse_highlight_colors,
};
use bayaan_mushaf::{
    ALLAH_NAME_HIGHLIGHT_OPTIONS, AllahNameColor, MushafFontRole, REWAYAH_DIFF_BACKGROUND_ARGB,
    REWAYAH_TAXONOMY, TajweedRule, allah_name_color_hex, resolve_renderer_for_rewayah,
    resolve_rewayah_taxonomy,
};

#[test]
fn all_4_renderers_604p_and_20_rewayah_taxonomy_match_develop_parity() {
    // 20 canonical rewayat: 8 bundled + 12 taxonomy-only
    assert_eq!(REWAYAH_TAXONOMY.len(), 20);
    assert_eq!(
        REWAYAH_TAXONOMY.iter().filter(|e| e.has_text_data).count(),
        8
    );
    assert_eq!(
        REWAYAH_TAXONOMY.iter().filter(|e| e.has_diff_data).count(),
        7
    );
    assert_eq!(
        REWAYAH_TAXONOMY
            .iter()
            .filter(|e| e.bundled_id.is_none())
            .count(),
        12
    );

    // Alias resolution matches RewayahIdentity.ts
    assert_eq!(
        resolve_rewayah_taxonomy("soosi").map(|e| e.slug),
        Some("al-susi")
    );
    assert_eq!(
        resolve_rewayah_taxonomy("doori").map(|e| e.slug),
        Some("al-duri-abi-amr")
    );
    assert_eq!(
        resolve_rewayah_taxonomy("hesham-an-ibn-amer").map(|e| e.slug),
        Some("hisham")
    );
    assert_eq!(
        resolve_rewayah_taxonomy("ruways").map(|e| e.slug),
        Some("ruwais")
    );

    // All 4 renderers enforce strictly 604 pages
    for renderer in MushafRenderer::ALL {
        assert_eq!(MushafRenderer::TOTAL_PAGES, 604);
        assert!(renderer.validate_page(1).is_ok());
        assert!(renderer.validate_page(604).is_ok());
        assert!(renderer.validate_page(0).is_err());
        assert!(renderer.validate_page(605).is_err());
    }

    // dk_indopak: strictly Hafs-only gated!
    let indopak_hafs = resolve_renderer_for_rewayah(MushafRenderer::DkIndopak, RewayahId::Hafs);
    assert!(indopak_hafs.is_compatible);
    assert!(!indopak_hafs.hafs_only_gated);
    assert_eq!(indopak_hafs.effective_renderer, MushafRenderer::DkIndopak);
    assert_eq!(indopak_hafs.dk_font_family, "DigitalKhattIndoPak");
    assert_eq!(indopak_hafs.total_pages, 604);
    assert!(indopak_hafs.tajweed_allowed);
    assert_eq!(
        MushafFontRole::for_renderer_and_rewayah(MushafRenderer::DkIndopak, RewayahId::Hafs),
        MushafFontRole::IndoPak
    );

    for non_hafs in RewayahId::ALL.into_iter().filter(|&r| r != RewayahId::Hafs) {
        let res = resolve_renderer_for_rewayah(MushafRenderer::DkIndopak, non_hafs);
        assert!(!res.is_compatible, "dk_indopak must reject {non_hafs:?}");
        assert!(res.hafs_only_gated);
        assert_eq!(res.effective_renderer, MushafRenderer::DkV2);
        assert_eq!(res.dk_font_family, "DigitalKhattV2");
        assert_eq!(res.fallback_reason.as_deref(), Some("dk_indopak_hafs_only"));
        assert!(!res.tajweed_allowed);
        assert_eq!(res.total_pages, 604);
        assert_eq!(
            MushafFontRole::for_renderer_and_rewayah(MushafRenderer::DkIndopak, non_hafs),
            MushafFontRole::DigitalKhattV2
        );

        // qcf_v2: automatic non-Hafs DK fallback!
        let qcf_res = resolve_renderer_for_rewayah(MushafRenderer::QcfV2, non_hafs);
        assert!(qcf_res.is_compatible);
        assert!(!qcf_res.uses_qcf_glyphs);
        assert!(qcf_res.uses_dk_fallback);
        assert_eq!(
            qcf_res.fallback_reason.as_deref(),
            Some("qcf_non_hafs_dk_fallback")
        );
        assert_eq!(qcf_res.dk_font_family, "DigitalKhattV2");
        assert_eq!(qcf_res.total_pages, 604);
    }

    let qcf_hafs = resolve_renderer_for_rewayah(MushafRenderer::QcfV2, RewayahId::Hafs);
    assert!(qcf_hafs.uses_qcf_glyphs);
    assert!(!qcf_hafs.uses_dk_fallback);
    assert!(qcf_hafs.fallback_reason.is_none());
}

#[test]
fn tajweed_20_plus_silah_allah_4_colors_and_verse_highlight_5_plus_bookmark_teal() {
    assert_eq!(TajweedRule::HAFS_RULES.len(), 20);
    assert_eq!(TajweedRule::CANONICAL_DEVELOP_RULES.len(), 21);
    assert!(TajweedRule::HAFS_RULES.iter().all(|r| r.is_hafs_tajweed()));
    assert!(!TajweedRule::Silah.is_hafs_tajweed());
    assert!(TajweedRule::Silah.is_canonical_develop_rule());
    assert_eq!(TajweedRule::Silah.default_color_hex(), "#8A4FFF");
    assert_eq!(TajweedRule::Silah.default_color_argb(), 0xFF8A_4FFF);
    assert_eq!(REWAYAH_DIFF_BACKGROUND_ARGB, 0x4DFF_6B35);

    // 4 Allah/Rabb highlight colors
    assert_eq!(ALLAH_NAME_HIGHLIGHT_OPTIONS.len(), 4);
    assert_eq!(allah_name_color_hex(AllahNameColor::Gold, false), "#A86A00");
    assert_eq!(allah_name_color_hex(AllahNameColor::Gold, true), "#F6C453");
    assert_eq!(
        allah_name_color_hex(AllahNameColor::Emerald, false),
        "#1F7A52"
    );
    assert_eq!(allah_name_color_hex(AllahNameColor::Blue, false), "#2B6CB0");
    assert_eq!(allah_name_color_hex(AllahNameColor::Rose, true), "#FC8181");

    // 5 Verse highlight colors + Bookmark teal (#40BEBE)
    assert_eq!(VERSE_HIGHLIGHT_COLORS.len(), 5);
    let palette = all_verse_highlight_colors();
    assert_eq!(palette.len(), 6);
    assert_eq!(palette.iter().filter(|e| e.is_bookmark_tint).count(), 1);
    let teal = palette
        .iter()
        .find(|e| e.is_bookmark_tint)
        .expect("bookmark teal entry");
    assert_eq!(teal.rgb_hex, "#40BEBE");
    assert_eq!(teal.argb, 0x5740_BEBE);
}
