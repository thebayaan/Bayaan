//! QCF hmtx layout, COLR/CPAL patching and hit-testing against a synthetic font.

use bayaan_mushaf::{
    BoundedQcfLayoutCache, QCF_DEFAULT_LINE_EM, QCF_LINE_WIDTH_RATIO, QcfFontVariant,
    QcfLayoutCacheKey, QcfLine, QcfLineType, QcfPageModel, QcfWord, hit_test_qcf_placed_lines,
    layout_qcf_page_em, layout_qcf_page_from_ttf_bytes, layout_qcf_page_from_ttf_file,
    measure_qcf_page_advances_from_ttf, patch_qcf_font_bytes,
};
use std::sync::Arc;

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
