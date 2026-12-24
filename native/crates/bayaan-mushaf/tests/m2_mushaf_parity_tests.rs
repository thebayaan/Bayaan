use std::collections::HashSet;
use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::thread;

use bayaan_models::{
    MushafLineType, MushafRenderer, MushafScript, NumberingSystem, RewayahId,
    VERSE_HIGHLIGHT_COLORS, VerseKey, all_reading_themes, all_verse_highlight_colors,
};
use bayaan_mushaf::{
    ALLAH_NAME_HIGHLIGHT_OPTIONS, AllahNameColor, BoundedQcfLayoutCache, MemoryTier, MushafEngine,
    MushafFontRole, MushafReader, PageMetrics, QCF_DEFAULT_LINE_EM, QCF_LINE_WIDTH_RATIO,
    QcfFontVariant, QcfLayoutCacheKey, QcfLine, QcfLineType, QcfPageModel, QcfPagesIndex, QcfWord,
    REWAYAH_DIFF_BACKGROUND_ARGB, REWAYAH_TAXONOMY, ReadingEntry, RewayahBasmalaOverlay,
    RewayahDiffOverlay, TajweedConfig, TajweedRule, allah_name_color_hex, digital_khatt_metrics,
    extract_page_decorations_with_basmala, hit_test_qcf_placed_lines, is_unnumbered_fatiha_basmala,
    layout_qcf_page_em, layout_qcf_page_from_ttf_bytes, layout_qcf_page_from_ttf_file,
    measure_qcf_page_advances_from_ttf, patch_qcf_font_bytes, resolve_renderer_for_rewayah,
    resolve_rewayah_taxonomy, shape_page_with_role_and_basmala,
};
use serde_json::Value as JsonValue;

fn assets_mushaf_dir() -> PathBuf {
    let staged = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("ios")
        .join("BayaanApp")
        .join("Resources")
        .join("bayaan_data")
        .join("databases")
        .join("mushaf");
    if staged
        .join("digitalkhatt")
        .join("warsh-diff.json")
        .is_file()
    {
        return staged;
    }
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf")
}

fn m2_fixtures_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("..")
        .join(".bayaan-migration")
        .join("m0_baseline")
        .join("m2_fixtures")
}

fn qcf_pages_json_path() -> PathBuf {
    let staged = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("ios")
        .join("BayaanApp")
        .join("Resources")
        .join("bayaan_data")
        .join("data")
        .join("qcf-pages.json");
    if staged.is_file() {
        return staged;
    }
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf")
        .join("qcf")
        .join("qcf-pages.json")
}

/// Builds a valid minimal TrueType sfnt binary in-memory containing `head`, `hhea`, `maxp`,
/// `cmap` (format 4 mapping `U+FC41`, `U+FC42`, `U+FC43` -> glyph IDs 1, 2, 3), `hmtx`
/// (with caller-specified advances in font design units at `units_per_em = 1000`), `COLR`, and
/// `CPAL` (with light palette 0 and dark palette 1) — parseable by `ttf-parser` AND patchable
/// by `patch_qcf_font_bytes`.
fn build_synthetic_qcf_ttf(advances: [u16; 3]) -> Vec<u8> {
    let mut head = vec![0u8; 54];
    head[0..4].copy_from_slice(&0x0001_0000u32.to_be_bytes()); // major/minor
    head[12..16].copy_from_slice(&0x5F0F_3CF5u32.to_be_bytes()); // magicNumber
    head[18..20].copy_from_slice(&1000u16.to_be_bytes()); // unitsPerEm = 1000
    head[50..52].copy_from_slice(&1i16.to_be_bytes()); // indexToLocFormat

    let mut hhea = vec![0u8; 36];
    hhea[0..4].copy_from_slice(&0x0001_0000u32.to_be_bytes());
    hhea[4..6].copy_from_slice(&800i16.to_be_bytes()); // ascender
    hhea[6..8].copy_from_slice(&(-200i16).to_be_bytes()); // descender
    hhea[34..36].copy_from_slice(&4u16.to_be_bytes()); // numberOfHMetrics = 4 (gid 0..=3)

    let mut maxp = vec![0u8; 6];
    maxp[0..4].copy_from_slice(&0x0000_5000u32.to_be_bytes()); // version 0.5
    maxp[4..6].copy_from_slice(&4u16.to_be_bytes()); // numGlyphs = 4

    // cmap: 1 subtable (platform 3, encoding 1, format 4) mapping 0xFC41..=0xFC43 -> gid 1..=3
    let mut cmap_sub = Vec::new();
    cmap_sub.extend_from_slice(&4u16.to_be_bytes()); // format 4
    cmap_sub.extend_from_slice(&32u16.to_be_bytes()); // length = 32 bytes
    cmap_sub.extend_from_slice(&0u16.to_be_bytes()); // language
    cmap_sub.extend_from_slice(&4u16.to_be_bytes()); // segCountX2 = 2 segments * 2
    cmap_sub.extend_from_slice(&2u16.to_be_bytes()); // searchRange
    cmap_sub.extend_from_slice(&0u16.to_be_bytes()); // entrySelector
    cmap_sub.extend_from_slice(&2u16.to_be_bytes()); // rangeShift
    // endCode[2]
    cmap_sub.extend_from_slice(&0xFC43u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0xFFFFu16.to_be_bytes());
    // reservedPad
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    // startCode[2]
    cmap_sub.extend_from_slice(&0xFC41u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0xFFFFu16.to_be_bytes());
    // idDelta[2]: (0xFC41 + delta) mod 65536 == 1 -> delta = (1 - 0xFC41) mod 65536 = 0x03C0
    let delta0: i16 = 1i32.wrapping_sub(0xFC41) as i16;
    cmap_sub.extend_from_slice(&delta0.to_be_bytes());
    cmap_sub.extend_from_slice(&1i16.to_be_bytes());
    // idRangeOffset[2]
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    assert_eq!(cmap_sub.len(), 32);

    let mut cmap = Vec::new();
    cmap.extend_from_slice(&0u16.to_be_bytes()); // version
    cmap.extend_from_slice(&1u16.to_be_bytes()); // numTables
    cmap.extend_from_slice(&3u16.to_be_bytes()); // platformID = Windows
    cmap.extend_from_slice(&1u16.to_be_bytes()); // encodingID = Unicode BMP
    cmap.extend_from_slice(&12u32.to_be_bytes()); // offset
    cmap.extend_from_slice(&cmap_sub);

    // hmtx: 4 entries * (advanceWidth u16 + lsb i16)
    let mut hmtx = Vec::new();
    hmtx.extend_from_slice(&500u16.to_be_bytes()); // gid 0 (.notdef)
    hmtx.extend_from_slice(&0i16.to_be_bytes());
    for adv in advances {
        hmtx.extend_from_slice(&adv.to_be_bytes());
        hmtx.extend_from_slice(&0i16.to_be_bytes());
    }

    // COLR v0 header (minimal 14 bytes)
    let mut colr = vec![0u8; 14];
    colr[0..2].copy_from_slice(&0u16.to_be_bytes()); // version 0

    // CPAL v0: 2 palettes (light & dark), 1 entry each
    let mut cpal = Vec::new();
    cpal.extend_from_slice(&0u16.to_be_bytes()); // version
    cpal.extend_from_slice(&1u16.to_be_bytes()); // numPaletteEntries
    cpal.extend_from_slice(&2u16.to_be_bytes()); // numPalettes
    cpal.extend_from_slice(&2u16.to_be_bytes()); // numColorRecords
    cpal.extend_from_slice(&16u32.to_be_bytes()); // offsetFirstColorRecord
    cpal.extend_from_slice(&0u16.to_be_bytes()); // palette 0 start idx
    cpal.extend_from_slice(&1u16.to_be_bytes()); // palette 1 start idx
    cpal.extend_from_slice(&[0x11, 0x22, 0x33, 0xFF]); // light BGRA
    cpal.extend_from_slice(&[0xEE, 0xDD, 0xCC, 0xFF]); // dark BGRA

    let mut tables: Vec<([u8; 4], Vec<u8>)> = vec![
        (*b"COLR", colr),
        (*b"CPAL", cpal),
        (*b"cmap", cmap),
        (*b"head", head),
        (*b"hhea", hhea),
        (*b"hmtx", hmtx),
        (*b"maxp", maxp),
    ];
    tables.sort_by_key(|(tag, _)| *tag);

    let num_tables = tables.len() as u16;
    let mut out = Vec::new();
    out.extend_from_slice(&0x0001_0000u32.to_be_bytes());
    out.extend_from_slice(&num_tables.to_be_bytes());
    out.extend_from_slice(&[0u8; 6]);

    let mut offset = 12 + tables.len() * 16;
    let mut padded_tables = Vec::new();
    for (tag, data) in tables {
        let len = data.len() as u32;
        let mut padded = data;
        while padded.len() % 4 != 0 {
            padded.push(0);
        }
        out.extend_from_slice(&tag);
        out.extend_from_slice(&0u32.to_be_bytes()); // checksum placeholder
        out.extend_from_slice(&(offset as u32).to_be_bytes());
        out.extend_from_slice(&len.to_be_bytes());
        offset += padded.len();
        padded_tables.push(padded);
    }
    for t in padded_tables {
        out.extend_from_slice(&t);
    }
    out
}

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

#[test]
fn qcf_ttf_parser_hmtx_layout_colr_cpal_patching_and_o1_hit_test() {
    // 3 glyphs with distinct known hmtx advances at upem = 1000: 6.0em, 5.0em, 5.1em -> sum = 16.1em
    let raw_ttf = build_synthetic_qcf_ttf([6000, 5000, 5100]);

    // Verify COLR/CPAL binary patching across all 3 variants & ttf-parser validity
    let v4 = patch_qcf_font_bytes(&raw_ttf, QcfFontVariant::V4);
    let v4_mono = patch_qcf_font_bytes(&raw_ttf, QcfFontVariant::V4Mono);
    let v4_dark = patch_qcf_font_bytes(&raw_ttf, QcfFontVariant::V4Dark);
    assert_eq!(v4, raw_ttf);
    assert!(v4_mono.windows(4).any(|w| w == b"COLX"));
    assert!(v4_mono.windows(4).any(|w| w == b"CPAX"));
    assert_ne!(v4_dark, raw_ttf);

    let page = QcfPageModel {
        page_number: 3,
        lines: vec![
            QcfLine {
                line_number: 1,
                line_type: QcfLineType::SurahName,
                is_centered: true,
                surah_number: Some(2),
                words: vec![],
            },
            QcfLine {
                line_number: 2,
                line_type: QcfLineType::Ayah,
                is_centered: false,
                surah_number: None,
                words: vec![
                    QcfWord {
                        id: 101,
                        surah: 2,
                        ayah: 6,
                        position: 1,
                        glyph: "\u{FC41}".to_owned(),
                        is_ayah_end: false,
                    },
                    QcfWord {
                        id: 102,
                        surah: 2,
                        ayah: 6,
                        position: 2,
                        glyph: "\u{FC42}".to_owned(),
                        is_ayah_end: false,
                    },
                    QcfWord {
                        id: 103,
                        surah: 2,
                        ayah: 6,
                        position: 3,
                        glyph: "\u{FC43}".to_owned(),
                        is_ayah_end: true,
                    },
                ],
            },
        ],
    };

    // Single-parse ttf-parser hmtx em advances on all 3 variants produce identical advances
    for bytes in [&v4, &v4_mono, &v4_dark] {
        let advs = measure_qcf_page_advances_from_ttf(&page, bytes).expect("parse synthetic ttf");
        assert_eq!(advs.len(), 2);
        assert!((advs[1][0] - 6.0).abs() < 1e-4);
        assert!((advs[1][1] - 5.0).abs() < 1e-4);
        assert!((advs[1][2] - 5.1).abs() < 1e-4);
    }

    // Off-main-thread layout directly from bytes AND from file
    let laid_out =
        layout_qcf_page_from_ttf_bytes(&page, Some(&v4), 340.0, 600.0, 10.0, 20.0, 40.0, true)
            .expect("layout from ttf bytes");
    assert_eq!(laid_out.lines.len(), 2);
    let expected_line_w = 340.0 * QCF_LINE_WIDTH_RATIO;
    assert!((laid_out.line_width - expected_line_w).abs() < 1e-2);
    let ayah_line = &laid_out.lines[1];
    assert_eq!(ayah_line.word_xs.len(), 3);
    // Strict RTL placement: word 0 rightmost, word 2 leftmost
    assert!(ayah_line.word_xs[0] > ayah_line.word_xs[1]);
    assert!(ayah_line.word_xs[1] > ayah_line.word_xs[2]);
    // Word widths proportional to hmtx advances (6.0 > 5.1 > 5.0)
    assert!(ayah_line.word_widths[0] > ayah_line.word_widths[2]);
    assert!(ayah_line.word_widths[2] > ayah_line.word_widths[1]);

    // File-path variant matches byte variant identically
    let tmp_path = std::env::temp_dir().join("bayaan_m2_synthetic_p3_v4.ttf");
    std::fs::write(&tmp_path, &v4).expect("write temp synthetic ttf");
    let from_file =
        layout_qcf_page_from_ttf_file(&page, Some(&tmp_path), 340.0, 600.0, 10.0, 20.0, 40.0, true)
            .expect("layout from ttf file");
    let _ = std::fs::remove_file(&tmp_path);
    assert_eq!(from_file.lines, laid_out.lines);

    // Bounded 24-entry cache + O(1) QCF hit-testing (`QCFPageLayout.ts::qcfWordAt`)
    let mut cache = BoundedQcfLayoutCache::default();
    let key = QcfLayoutCacheKey::new(3, 340.0, 600.0, 10.0, 20.0, 40.0, true, true);
    let cached_arc = cache.insert(key, Arc::new(laid_out));
    assert!(cache.latest_for_page(3).is_some());

    // Hit center of each of the 3 words
    let mid_y = cached_arc.lines[1].y_top + cached_arc.lines[1].height * 0.5;
    for idx in 0..3 {
        let mid_x = cached_arc.lines[1].word_xs[idx] + cached_arc.lines[1].word_widths[idx] * 0.5;
        let hit = hit_test_qcf_placed_lines(&cached_arc.page, &cached_arc.lines, mid_x, mid_y)
            .expect("should hit word");
        assert_eq!(hit.word_index, idx as u32);
        assert_eq!(hit.word_id, 101 + idx as u32);
    }
    // Tap on surah header line returns None
    let header_y = cached_arc.lines[0].y_top + 10.0;
    assert!(
        hit_test_qcf_placed_lines(&cached_arc.page, &cached_arc.lines, 180.0, header_y).is_none()
    );
    // Tap far outside line bounds returns None
    assert!(hit_test_qcf_placed_lines(&cached_arc.page, &cached_arc.lines, -50.0, mid_y).is_none());

    // Overcrowded line exceeding 2% max squeeze shrinks font_size below page font_size
    let default_page = QcfPageModel {
        page_number: 4,
        lines: vec![
            QcfLine {
                line_number: 1,
                line_type: QcfLineType::Ayah,
                is_centered: false,
                surah_number: None,
                words: vec![
                    QcfWord {
                        id: 1,
                        surah: 2,
                        ayah: 10,
                        position: 1,
                        glyph: "a".to_owned(),
                        is_ayah_end: false,
                    },
                    QcfWord {
                        id: 2,
                        surah: 2,
                        ayah: 10,
                        position: 2,
                        glyph: "b".to_owned(),
                        is_ayah_end: false,
                    },
                ],
            },
            QcfLine {
                line_number: 2,
                line_type: QcfLineType::Ayah,
                is_centered: false,
                surah_number: None,
                words: vec![
                    QcfWord {
                        id: 3,
                        surah: 2,
                        ayah: 11,
                        position: 1,
                        glyph: "c".to_owned(),
                        is_ayah_end: false,
                    },
                    QcfWord {
                        id: 4,
                        surah: 2,
                        ayah: 11,
                        position: 2,
                        glyph: "d".to_owned(),
                        is_ayah_end: false,
                    },
                ],
            },
        ],
    };
    let placed_squeeze = layout_qcf_page_em(
        &default_page,
        &[vec![8.0, 8.0], vec![9.5, 9.5]], // line 2 = 19.0em >> 16.0em median -> must shrink
        340.0,
        600.0,
        0.0,
        0.0,
        40.0,
        false,
    );
    assert!(placed_squeeze[1].font_size < placed_squeeze[0].font_size);
    const {
        assert!(QCF_DEFAULT_LINE_EM > 16.0);
    }
}

#[test]
fn real_assets_all_8_rewayat_diffs_basmalas_tajweed_gating_fatiha_1_0_and_concurrency() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }

    // 1. Validate ALL 7 non-Hafs real *-basmala.json & *-diff.json files parse cleanly
    let dk_dir = dir.join("digitalkhatt");
    for rewayah in RewayahId::ALL.into_iter().filter(|&r| r != RewayahId::Hafs) {
        let prefix = rewayah.overlay_prefix().expect("non-Hafs has prefix");
        let basmala_path = dk_dir.join(format!("{prefix}-basmala.json"));
        let diff_path = dk_dir.join(format!("{prefix}-diff.json"));
        let basmala = RewayahBasmalaOverlay::from_file(rewayah, &basmala_path)
            .unwrap_or_else(|e| panic!("failed to parse {}: {e}", basmala_path.display()));
        assert!(!basmala.dk.is_empty());
        let diff = RewayahDiffOverlay::from_file(rewayah, &diff_path)
            .unwrap_or_else(|e| panic!("failed to parse {}: {e}", diff_path.display()));
        assert!(diff.has_diffs(), "{prefix}-diff.json must have word diffs");
    }

    // 2. Open real MushafEngine with fonts
    let engine = Arc::new(
        MushafEngine::open_assets_dir_with_fonts(&dir, MemoryTier::Standard4Gb)
            .expect("open real assets mushaf engine"),
    );

    // 3. Verify Susi surah 14/15 shadda-on-ba Basmala vs default Susi Basmala
    let susi_default = engine.rewayah_basmala_text(RewayahId::Susi, Some(2));
    let susi_14 = engine.rewayah_basmala_text(RewayahId::Susi, Some(14));
    assert_ne!(
        susi_default, susi_14,
        "Susi surah 14 must use its shadda-on-ba Basmala override"
    );
    assert!(susi_14.starts_with("بِّسْمِ"));

    // 4. All 8 bundled rewayat load pages 1, 2, 604 + Hafs-only Tajweed gating
    let tajweed_cfg = TajweedConfig::for_theme(false);
    for rewayah in RewayahId::ALL {
        for sample_page in [1u16, 2, 604] {
            let (p, res) = engine
                .get_page_for_renderer(MushafRenderer::DkV2, rewayah, sample_page)
                .expect("load sample page");
            assert_eq!(p.page_number, sample_page);
            assert_eq!(res.total_pages, 604);

            let tajweed_spans = engine
                .page_tajweed_spans(MushafScript::Madani1421, rewayah, sample_page, &tajweed_cfg)
                .expect("tajweed spans");
            let total_spans: usize = tajweed_spans.iter().map(|(_, s)| s.len()).sum();
            if rewayah == RewayahId::Hafs {
                assert!(
                    total_spans > 0,
                    "Hafs page {sample_page} must produce Tajweed spans"
                );
            } else {
                assert_eq!(
                    total_spans, 0,
                    "Non-Hafs {rewayah:?} page {sample_page} MUST be strictly Tajweed-gated to zero spans"
                );
            }
        }

        // Reading projection also gates Tajweed strictly to Hafs
        let proj = engine
            .project_page_verses(
                MushafScript::Madani1421,
                rewayah,
                1,
                &tajweed_cfg,
                NumberingSystem::Arab,
                &[],
            )
            .expect("project p1");
        let reading_tajweed: usize = proj.verses().map(|v| v.tajweed_spans.len()).sum();
        if rewayah == RewayahId::Hafs {
            assert!(reading_tajweed > 0);
        } else {
            assert_eq!(reading_tajweed, 0);
        }
    }

    // 5. dk_indopak 604p Hafs shaping vs Warsh auto-gating
    let metrics = digital_khatt_metrics(390.0, 780.0);
    let (indopak_hafs_shaped, indopak_hafs_res) = engine
        .shape_page_for_renderer(
            MushafRenderer::DkIndopak,
            RewayahId::Hafs,
            1,
            390.0,
            780.0,
            &metrics,
        )
        .expect("shape dk_indopak Hafs");
    assert!(!indopak_hafs_res.hafs_only_gated);
    assert_eq!(indopak_hafs_res.dk_font_family, "DigitalKhattIndoPak");
    assert!(indopak_hafs_shaped.is_shaped);

    let (_indopak_warsh_shaped, indopak_warsh_res) = engine
        .shape_page_for_renderer(
            MushafRenderer::DkIndopak,
            RewayahId::Warsh,
            1,
            390.0,
            780.0,
            &metrics,
        )
        .expect("shape dk_indopak Warsh gated");
    assert!(indopak_warsh_res.hafs_only_gated);
    assert_eq!(indopak_warsh_res.effective_renderer, MushafRenderer::DkV2);
    assert_eq!(indopak_warsh_res.dk_font_family, "DigitalKhattV2");

    // 6. Rewayah diffs (#FF6B35 @ 30%) & Silah (#8A4FFF) on real pages
    let hafs_diffs = engine
        .page_rewayah_diffs(MushafScript::Madani1421, RewayahId::Hafs, 1)
        .expect("hafs diffs");
    assert!(hafs_diffs.word_diffs.is_empty());
    assert!(hafs_diffs.silah_spans.is_empty());

    let bazzi_p1 = engine
        .page_rewayah_diffs(MushafScript::Madani1421, RewayahId::Bazzi, 1)
        .expect("bazzi p1 diffs");
    assert!(
        !bazzi_p1.silah_spans.is_empty(),
        "Bazzi page 1 (عَلَيْهِمُ / غَيْرِ) must produce #8A4FFF Silah spans"
    );
    assert!(
        bazzi_p1
            .silah_spans
            .iter()
            .all(|s| s.color_argb == 0xFF8A_4FFF)
    );

    let warsh_p1 = engine
        .page_rewayah_diffs(MushafScript::Madani1421, RewayahId::Warsh, 1)
        .expect("warsh p1 diffs");
    assert!(
        !warsh_p1.word_diffs.is_empty(),
        "Warsh page 1 (مَٰلِكِ -> مَلِكِ) must produce word diffs"
    );
    assert!(
        warsh_p1
            .word_diffs
            .iter()
            .all(|d| d.color_argb == REWAYAH_DIFF_BACKGROUND_ARGB)
    );

    // 7. Fatiha 1:0 unnumbered Basmala rule & forward-only verse-unit drag selection
    assert!(is_unnumbered_fatiha_basmala(RewayahId::Warsh, 1, 1));
    assert!(!is_unnumbered_fatiha_basmala(RewayahId::Hafs, 1, 1));

    let warsh_p1_layout = engine
        .get_page(MushafScript::Madani1421, RewayahId::Warsh, 1)
        .expect("warsh p1");
    let fatiha_basmala_word_id = warsh_p1_layout
        .lines
        .iter()
        .flat_map(|l| l.words.iter())
        .find(|w| w.verse_key == VerseKey { surah: 1, ayah: 1 })
        .expect("word in 1:1")
        .id;

    let warsh_basmala_sel = engine
        .select_verse_units_in_range(
            MushafScript::Madani1421,
            RewayahId::Warsh,
            1,
            fatiha_basmala_word_id,
            Some(fatiha_basmala_word_id),
        )
        .expect("warsh fatiha basmala selection");
    assert!(warsh_basmala_sel.is_unnumbered_fatiha_basmala);
    assert!(
        warsh_basmala_sel.units.is_empty(),
        "Dragging/tapping unnumbered Fatiha Basmala (1:0) in Warsh MUST return empty selection"
    );
    assert!(warsh_basmala_sel.hafs_keys.is_empty());

    let hafs_basmala_sel = engine
        .select_verse_units_in_range(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            1,
            fatiha_basmala_word_id,
            Some(fatiha_basmala_word_id),
        )
        .expect("hafs fatiha basmala selection");
    assert!(!hafs_basmala_sel.is_unnumbered_fatiha_basmala);
    assert_eq!(hafs_basmala_sel.units.len(), 1);
    assert_eq!(hafs_basmala_sel.units[0].0.key, "1:1");

    // Forward-only drag on page 2 (2:1 -> 2:3 selects 3 verses; 2:3 -> 2:1 clamps to 2:3)
    let hafs_p2 = engine
        .get_page(MushafScript::Madani1421, RewayahId::Hafs, 2)
        .expect("hafs p2");
    let w_2_1 = hafs_p2
        .lines
        .iter()
        .flat_map(|l| l.words.iter())
        .find(|w| w.verse_key == VerseKey { surah: 2, ayah: 1 })
        .expect("2:1 word")
        .id;
    let w_2_3 = hafs_p2
        .lines
        .iter()
        .flat_map(|l| l.words.iter())
        .find(|w| w.verse_key == VerseKey { surah: 2, ayah: 3 })
        .expect("2:3 word")
        .id;

    let fwd = engine
        .select_verse_units_in_range(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            2,
            w_2_1,
            Some(w_2_3),
        )
        .expect("forward drag");
    assert_eq!(fwd.hafs_keys, vec!["2:1", "2:2", "2:3"]);
    assert_eq!(fwd.range_label, "2:1-3");

    let bwd = engine
        .select_verse_units_in_range(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            2,
            w_2_3,
            Some(w_2_1),
        )
        .expect("backward drag");
    assert_eq!(bwd.hafs_keys, vec!["2:3"]);
    assert_eq!(bwd.range_label, "2:3");

    // 8. Concurrent non-blocking multi-threaded Mushaf reads across 8 threads
    let mut handles = Vec::new();
    for (idx, rewayah) in RewayahId::ALL.into_iter().enumerate() {
        let eng = Arc::clone(&engine);
        handles.push(thread::spawn(move || {
            let page = (idx as u16) * 50 + 1;
            let layout = eng
                .get_page(MushafScript::Madani1421, rewayah, page)
                .expect("concurrent get_page");
            assert_eq!(layout.page_number, page);
            let m = PageMetrics::for_viewport(390.0, 780.0);
            let _ = eng
                .hit_test_detailed(
                    MushafScript::Madani1421,
                    rewayah,
                    page,
                    390.0,
                    780.0,
                    &m,
                    195.0,
                    300.0,
                )
                .expect("concurrent hit_test_detailed");
            let _ = eng
                .page_rewayah_diffs(MushafScript::Madani1421, rewayah, page)
                .expect("concurrent diffs");
        }));
    }
    for h in handles {
        h.join().expect("thread joined cleanly");
    }
}

/// Exhaustive full-Quran sweep: all `1..=604` pages × all 8 bundled rewayat (`4,832` pages).
/// Validates:
/// - Every page loads cleanly with non-empty lines and exact `page_number`.
/// - Exact rewayah verse totals (`6236` Hafs/Shubah, `6220` Bazzi/Qunbul, `6214` Warsh/Qalun, `6217` Duri/Susi).
/// - All 112 `Basmallah` lines (including all 18 line-1 Basmala pages) resolve `surah_number.is_some()`.
/// - `bySurah` Basmala overrides fire on Al-Susi Surah 14 (p.255), Surah 15 (p.262), and line-1 Basmala Page 77 (Surah 4)
///   in BOTH `ShapedPage` and `PageDecorations` (including synthetic `None` `surah_number` fallback).
/// - Rewayah diffs (`#FF6B35`) & Silah (`#8A4FFF`) invariants across all 604 pages, plus strict Hafs-only Tajweed gating.
#[test]
fn full_quran_604_pages_x_8_rewayat_parity_and_basmala_invariants() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }

    let reader = MushafReader::open_assets_dir(&dir).expect("open reader");
    let engine =
        MushafEngine::open_assets_dir_with_fonts(&dir, MemoryTier::Standard4Gb).expect("engine");
    let tajweed_cfg = TajweedConfig::for_theme(false);

    let expected_verse_totals: [(RewayahId, usize); 8] = [
        (RewayahId::Hafs, 6236),
        (RewayahId::Shubah, 6236),
        (RewayahId::Bazzi, 6220),
        (RewayahId::Qunbul, 6220),
        (RewayahId::Warsh, 6214),
        (RewayahId::Qalun, 6214),
        (RewayahId::Duri, 6217),
        (RewayahId::Susi, 6217),
    ];

    let line1_basmala_pages: HashSet<u16> = [
        77, 208, 332, 342, 350, 367, 377, 415, 418, 446, 453, 499, 507, 526, 549, 556, 558, 585,
    ]
    .into_iter()
    .collect();

    let mut total_pages_verified = 0usize;

    for (rewayah, expected_total_verses) in expected_verse_totals {
        let diff_overlay = reader.rewayah_diff(rewayah);
        let mut verse_end_count = 0usize;
        let mut basmala_lines_count = 0usize;
        let mut line1_basmala_hits = 0usize;
        let mut total_word_diffs = 0usize;
        let mut total_silah_spans = 0usize;

        for page_num in 1..=604u16 {
            let layout = reader
                .load_page(MushafScript::Madani1421, rewayah, page_num)
                .unwrap_or_else(|e| panic!("failed {rewayah:?} p.{page_num}: {e}"));
            assert_eq!(layout.page_number, page_num);
            assert!(!layout.lines.is_empty());
            total_pages_verified += 1;

            for line in &layout.lines {
                if line.line_type == MushafLineType::Basmallah {
                    basmala_lines_count += 1;
                    assert!(
                        line.surah_number.is_some(),
                        "{rewayah:?} p.{page_num} line {} Basmallah must resolve surah_number",
                        line.line_number
                    );
                    if line.line_number == 1 {
                        assert!(line1_basmala_pages.contains(&page_num));
                        line1_basmala_hits += 1;
                    }
                }
                for word in &line.words {
                    // @ai-start
                    // A split verse's marker shares its slot with a word, which is no marker token.
                    if word.text.contains('\u{06DD}') {
                        verse_end_count += 1;
                    }
                    // @ai-end
                }
            }

            let diffs = diff_overlay.compute_page_diffs(&layout);
            total_word_diffs += diffs.word_diffs.len();
            total_silah_spans += diffs.silah_spans.len();
        }

        assert_eq!(
            verse_end_count, expected_total_verses,
            "full-Quran verse total mismatch for {rewayah:?}"
        );
        assert_eq!(
            basmala_lines_count, 112,
            "every rewayah must resolve all 112 Basmallah lines"
        );
        assert_eq!(
            line1_basmala_hits, 18,
            "every rewayah must resolve all 18 line-1 Basmallah pages"
        );

        if rewayah == RewayahId::Hafs {
            assert_eq!(total_word_diffs, 0);
            assert_eq!(total_silah_spans, 0);
        } else {
            assert!(
                total_word_diffs > 0,
                "{rewayah:?} must produce whole-word diff spans across the 604-page Quran"
            );
            if matches!(
                rewayah,
                RewayahId::Bazzi | RewayahId::Qunbul | RewayahId::Qalun
            ) {
                assert!(
                    total_silah_spans > 0,
                    "{rewayah:?} must produce Silah (#8A4FFF) spans across the 604-page Quran"
                );
            }
        }

        // Strict Hafs-only Tajweed gating on representative pages across all 8 rewayat
        for p in [1u16, 2, 77, 255, 262, 300, 604] {
            let spans = engine
                .page_tajweed_spans(MushafScript::Madani1421, rewayah, p, &tajweed_cfg)
                .expect("tajweed spans");
            let count: usize = spans.iter().map(|(_, s)| s.len()).sum();
            if rewayah == RewayahId::Hafs {
                assert!(count > 0, "Hafs p.{p} must emit Tajweed spans");
            } else {
                assert_eq!(count, 0, "Non-Hafs {rewayah:?} p.{p} must have 0 Tajweed");
            }
        }
    }

    assert_eq!(total_pages_verified, 604 * 8);

    // BLOCKER-3: Verify Al-Susi Surah 14 (p.255) & Surah 15 (p.262) shadda-on-ba Basmala
    // AND line-1 Basmala Page 77 (Surah 4) even if `line.surah_number` is cleared to `None`!
    let metrics = digital_khatt_metrics(390.0, 780.0);
    for (page_num, expected_surah) in [(255u16, 14u16), (262u16, 15u16)] {
        let (shaped, _) = engine
            .shape_page_for_renderer(
                MushafRenderer::DkV2,
                RewayahId::Susi,
                page_num,
                390.0,
                780.0,
                &metrics,
            )
            .expect("shape Susi page");
        let basm_line = shaped
            .lines
            .iter()
            .find(|l| l.line_type == MushafLineType::Basmallah)
            .expect("Basmallah shaped line");
        assert_eq!(basm_line.surah_number, Some(expected_surah));
        assert!(
            basm_line.text.starts_with("بِّسْمِ"),
            "Susi Surah {expected_surah} shaped Basmala must have shadda on ba, got '{}'",
            basm_line.text
        );

        let dec = engine
            .page_decorations(
                MushafScript::Madani1421,
                RewayahId::Susi,
                page_num,
                390.0,
                780.0,
                &metrics,
                NumberingSystem::Arab,
            )
            .expect("Susi page decorations");
        let marker = dec
            .basmala_markers
            .iter()
            .find(|m| m.surah_number == Some(expected_surah))
            .expect("Susi Basmala marker");
        assert!(marker.text.starts_with("بِّسْمِ"));
    }

    // Defensive check: clear `surah_number` on Page 77 (line-1 Basmala, Surah 4) & Page 255
    // (Surah 14) and verify BOTH `shape_page_with_role_and_basmala` and
    // `extract_page_decorations_with_basmala` STILL resolve the exact surah & bySurah override!
    let susi_overlay = reader.rewayah_basmala(RewayahId::Susi);
    let mut p77_synthetic = (*engine
        .get_page(MushafScript::Madani1421, RewayahId::Susi, 77)
        .expect("p77"))
    .clone();
    p77_synthetic.lines[0].surah_number = None;
    let dec77 = extract_page_decorations_with_basmala(
        &p77_synthetic,
        None,
        NumberingSystem::Arab,
        Some(&susi_overlay),
    );
    assert_eq!(dec77.basmala_markers[0].surah_number, Some(4));
    assert!(dec77.basmala_markers[0].text.starts_with("بِسْمِ"));

    let mut p255_synthetic = (*engine
        .get_page(MushafScript::Madani1421, RewayahId::Susi, 255)
        .expect("p255"))
    .clone();
    for l in &mut p255_synthetic.lines {
        if l.line_type == MushafLineType::Basmallah {
            l.surah_number = None;
        }
    }
    let shaped255 = shape_page_with_role_and_basmala(
        &p255_synthetic,
        engine.fonts(),
        MushafFontRole::DigitalKhattV2,
        Some(&susi_overlay),
        390.0,
        780.0,
        &metrics,
    )
    .expect("shape synthetic p255");
    let b255 = shaped255
        .lines
        .iter()
        .find(|l| l.line_type == MushafLineType::Basmallah)
        .expect("b255");
    assert_eq!(b255.surah_number, Some(14));
    assert!(b255.text.starts_with("بِّسْمِ"));
}

/// Validates Rust Mushaf engine outputs directly against the 3 frozen immutable M2 baseline
/// golden fixtures under `.bayaan-migration/m0_baseline/m2_fixtures/`:
/// 1. `rewayahOverlayFixture.json` (11 pages × 8 rewayat words, 5 sampled pages `VerseUnit`s & Basmalas, QCF sampled pages)
/// 2. `readingViewsHafs.golden.json` (Pages 1, 371, 403 Reading List entries)
/// 3. `mushaf_contract_reference.json` (4 × 604p renderers, 20 canonical rewayah slugs, 14 themes, 4 Allah palettes)
#[test]
fn frozen_m2_fixtures_golden_parity_rewayah_overlay_qcf_reading_and_contract() {
    let fixtures_dir = m2_fixtures_dir();
    let mushaf_dir = assets_mushaf_dir();
    if !fixtures_dir.is_dir() || !mushaf_dir.is_dir() {
        return;
    }

    let reader = MushafReader::open_assets_dir(&mushaf_dir).expect("open reader");
    let engine = MushafEngine::open_assets_dir_with_fonts(&mushaf_dir, MemoryTier::Standard4Gb)
        .expect("eng");

    // ── 1. Validate against `rewayahOverlayFixture.json` ─────────────────────
    let overlay_raw =
        fs::read_to_string(fixtures_dir.join("rewayahOverlayFixture.json")).expect("read overlay");
    let overlay_json: JsonValue = serde_json::from_str(&overlay_raw).expect("parse overlay");

    let db_key_to_rewayah = |k: &str| -> RewayahId {
        match k {
            "hafs" => RewayahId::Hafs,
            "shouba" => RewayahId::Shubah,
            "bazzi" => RewayahId::Bazzi,
            "qumbul" => RewayahId::Qunbul,
            "warsh" => RewayahId::Warsh,
            "qaloon" => RewayahId::Qalun,
            "doori" => RewayahId::Duri,
            "soosi" => RewayahId::Susi,
            other => panic!("unexpected fixture db key {other}"),
        }
    };

    // 1a. All 11 fixture pages × all 8 rewayat: exact line counts and non-empty word texts
    let pages_arr = overlay_json["pages"]
        .as_array()
        .expect("fixture pages array");
    assert_eq!(pages_arr.len(), 11);
    for page_obj in pages_arr {
        let page_num = page_obj["page"].as_u64().expect("page num") as u16;
        let expected_lines = page_obj["lines"].as_array().expect("lines").len();
        let texts_map = page_obj["texts"].as_object().expect("texts map");

        for (db_key, expected_words_val) in texts_map {
            let rewayah = db_key_to_rewayah(db_key);
            let layout = reader
                .load_page(MushafScript::Madani1421, rewayah, page_num)
                .expect("load fixture page");
            assert_eq!(
                layout.lines.len(),
                expected_lines,
                "line count mismatch on p.{page_num} {rewayah:?}"
            );

            let expected_non_empty: Vec<&str> = expected_words_val
                .as_array()
                .expect("words array")
                .iter()
                .filter_map(JsonValue::as_str)
                .filter(|s| !s.is_empty())
                .collect();
            let actual_words: Vec<&str> = layout
                .lines
                .iter()
                .flat_map(|l| l.words.iter().map(|w| w.text.as_str()))
                .collect();
            assert_eq!(
                actual_words, expected_non_empty,
                "word text mismatch vs rewayahOverlayFixture.json on p.{page_num} {rewayah:?}"
            );
        }
    }

    // 1b. All 5 `sampledPagesVerseUnits` (pages 1, 2, 50, 300, 604) × all 8 rewayat
    let sampled_units = overlay_json["sampledPagesVerseUnits"]
        .as_object()
        .expect("sampledPagesVerseUnits");
    assert_eq!(sampled_units.len(), 5);
    for (page_str, page_entry) in sampled_units {
        let page_num: u16 = page_str.parse().expect("page number");
        let by_rewayah = page_entry["byRewayah"].as_object().expect("byRewayah");
        for (slug, rew_entry) in by_rewayah {
            let rewayah = RewayahId::parse(slug).expect("parse rewayah slug");
            let expected_unit_keys: Vec<&str> = rew_entry["orderedUnitKeys"]
                .as_array()
                .expect("orderedUnitKeys")
                .iter()
                .filter_map(JsonValue::as_str)
                .collect();

            let layout = engine
                .get_page(MushafScript::Madani1421, rewayah, page_num)
                .expect("get_page");
            let first_word_id = layout
                .lines
                .iter()
                .flat_map(|l| l.words.iter())
                .find(|w| {
                    !is_unnumbered_fatiha_basmala(rewayah, w.verse_key.surah, w.verse_key.ayah)
                })
                .expect("first selectable word")
                .id;
            let sel = engine
                .select_verse_units_in_range(
                    MushafScript::Madani1421,
                    rewayah,
                    page_num,
                    first_word_id,
                    None,
                )
                .expect("select_verse_units_in_range");
            let actual_unit_keys: Vec<&str> = sel
                .ordered_page_unit_keys
                .iter()
                .map(String::as_str)
                .collect();
            assert_eq!(
                actual_unit_keys, expected_unit_keys,
                "orderedUnitKeys mismatch vs frozen fixture on p.{page_num} {rewayah:?}"
            );

            // Also verify Reading List projection produces the exact same ordered numbered unit keys!
            let proj = engine
                .project_page_verses(
                    MushafScript::Madani1421,
                    rewayah,
                    page_num,
                    &TajweedConfig::disabled(),
                    NumberingSystem::Arab,
                    &[],
                )
                .expect("project_page_verses");
            let reading_unit_keys: Vec<&str> = proj
                .verses()
                .filter_map(|v| v.unit_key.as_deref())
                .collect();
            assert_eq!(
                reading_unit_keys, expected_unit_keys,
                "Reading List unit_keys mismatch vs frozen fixture on p.{page_num} {rewayah:?}"
            );
        }
    }

    // 1c. Real `qcf-pages.json` parity against `qcfSampledPages` + 6,236 `is_ayah_end` invariant (MAJOR-1)
    let qcf_path = qcf_pages_json_path();
    if qcf_path.is_file() {
        let qcf_index = QcfPagesIndex::from_file(&qcf_path).expect("parse real qcf-pages.json");
        assert_eq!(qcf_index.page_count(), 604);

        let total_qcf_ends: usize = (1..=604u16)
            .filter_map(|p| qcf_index.page(p))
            .flat_map(|p| p.lines.iter())
            .flat_map(|l| l.words.iter())
            .filter(|w| w.is_ayah_end)
            .count();
        assert_eq!(
            total_qcf_ends, 6236,
            "compact qcf-pages.json must mark all 6,236 ayah-end medallions as is_ayah_end = true"
        );

        let p1 = qcf_index.page(1).expect("QCF page 1");
        let p1_l2 = &p1.lines[1];
        assert_eq!(p1_l2.words.len(), 5);
        assert!(p1_l2.words[0..4].iter().all(|w| !w.is_ayah_end));
        assert!(p1_l2.words[4].is_ayah_end);

        let qcf_sampled = overlay_json["qcfSampledPages"]
            .as_object()
            .expect("qcfSampledPages");
        for (page_str, sample) in qcf_sampled {
            let page_num: u16 = page_str.parse().expect("page num");
            let page = qcf_index.page(page_num).expect("sampled QCF page");
            assert_eq!(
                page.lines.len(),
                sample["lineCount"].as_u64().expect("lineCount") as usize
            );
            let word_count: usize = page.lines.iter().map(|l| l.words.len()).sum();
            assert_eq!(
                word_count,
                sample["wordCount"].as_u64().expect("wordCount") as usize
            );
        }
    }

    // ── 2. Validate against `readingViewsHafs.golden.json` ───────────────────
    // Note: In RN's `readingViews.hafsGolden.test.tsx`, synthetic test keys `reading 1 idle`
    // (Surah 1, page 1), `reading 371 idle` (Surah 71, page 570), and `reading 403 idle`
    // (Surah 103, page 601) capture the Reading List rows for Surahs 1, 71, and 103.
    let reading_raw =
        fs::read_to_string(fixtures_dir.join("readingViewsHafs.golden.json")).expect("read golden");
    let reading_json: JsonValue = serde_json::from_str(&reading_raw).expect("parse golden");
    for (golden_key, real_page_num) in [
        ("reading 1 idle", 1u16),
        ("reading 371 idle", 570u16),
        ("reading 403 idle", 601u16),
    ] {
        let head = reading_json[golden_key]["head"]
            .as_array()
            .expect("golden head array");
        let expected_vks: Vec<&str> = head
            .iter()
            .filter_map(|item| {
                let arr = item.as_array()?;
                match arr.first()?.as_str()? {
                    "VerseItem" => arr.get(1)?["verse"]["verse_key"].as_str(),
                    "getThemeForVerse" => arr.get(1)?.as_str(),
                    _ => None,
                }
            })
            .collect();
        assert!(!expected_vks.is_empty());
        let proj = engine
            .project_page_verses(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                real_page_num,
                &TajweedConfig::disabled(),
                NumberingSystem::Arab,
                &[],
            )
            .expect("project golden page");
        let actual_vks: Vec<String> = proj
            .entries
            .iter()
            .filter_map(|e| match e {
                ReadingEntry::Verse(v) => Some(v.row_key.clone()),
                ReadingEntry::SurahHeader { .. } => None,
            })
            .collect();
        for expected_vk in &expected_vks {
            assert!(
                actual_vks.iter().any(|k| k == expected_vk),
                "readingViewsHafs.golden.json {golden_key}: expected {expected_vk} on page {real_page_num}, got {actual_vks:?}"
            );
        }
        // Verify ordering matches reading order
        let positions: Vec<usize> = expected_vks
            .iter()
            .map(|exp| {
                actual_vks
                    .iter()
                    .position(|k| k == exp)
                    .expect("expected verse present")
            })
            .collect();
        assert!(
            positions.windows(2).all(|w| w[0] < w[1]),
            "readingViewsHafs.golden.json {golden_key}: verse ordering mismatch"
        );
    }

    // ── 3. Validate against `mushaf_contract_reference.json` ─────────────────
    let contract_raw = fs::read_to_string(fixtures_dir.join("mushaf_contract_reference.json"))
        .expect("read contract");
    let contract_json: JsonValue = serde_json::from_str(&contract_raw).expect("parse contract");

    assert_eq!(
        contract_json["renderers"]["total_pages_all_renderers"]
            .as_u64()
            .expect("total pages"),
        604
    );
    for r in MushafRenderer::ALL {
        assert_eq!(r.total_pages(), 604);
    }
    assert_eq!(MushafScript::IndoPak.total_pages(), 604);

    // 20 canonical rewayah taxonomy slugs
    let bundled_ids: Vec<&str> = contract_json["rewayat"]["bundled_dk_rewayat"]
        .as_array()
        .expect("bundled_dk_rewayat")
        .iter()
        .filter_map(|r| r["id"].as_str())
        .collect();
    let rust_bundled_ids: Vec<&str> = REWAYAH_TAXONOMY
        .iter()
        .filter(|e| e.has_text_data)
        .map(|e| e.slug)
        .collect();
    assert_eq!(rust_bundled_ids, bundled_ids);

    // All 14 reading themes match hex-for-hex
    let rust_themes = all_reading_themes();
    assert_eq!(rust_themes.len(), 14);
    for mode_key in ["light", "dark"] {
        let items = contract_json["colors"]["reading_themes"][mode_key]
            .as_array()
            .expect("themes mode array");
        for item in items {
            let id = item["id"].as_str().expect("theme id");
            let bg = item["colors"]["background"].as_str().expect("bg");
            let text = item["colors"]["text"].as_str().expect("text");
            let found = rust_themes
                .iter()
                .find(|t| t.id == id)
                .unwrap_or_else(|| panic!("missing theme {id} in Rust all_reading_themes()"));
            assert!(
                found.background_hex.eq_ignore_ascii_case(bg),
                "theme {id} background mismatch: {} vs {bg}",
                found.background_hex
            );
            assert!(
                found.text_hex.eq_ignore_ascii_case(text),
                "theme {id} text mismatch: {} vs {text}",
                found.text_hex
            );
        }
    }
}
