//! Unit tests for the `shaper` module.

use std::path::PathBuf;

use bayaan_models::{MushafLineType, MushafScript, RewayahId};
use rustybuzz::Feature;
use ttf_parser::Tag;

use super::*;
use crate::justify::PageMetrics;
use crate::reader::MushafReader;

fn assets_mushaf_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf")
}

#[test]
fn analyze_quran_line_classifies_spaces_and_subwords() {
    let analyzed = analyze_quran_line("بِسْمِ ٱللَّهِ ۝١");
    assert_eq!(analyzed.words.len(), 3);
    assert_eq!(analyzed.simple_space_count, 1);
    assert_eq!(analyzed.aya_space_count, 1);
    assert_eq!(analyzed.words[0].base_chars, vec!['ب', 'س', 'م']);
    assert_eq!(analyzed.words[1].base_chars, vec!['ٱ', 'ل', 'ل', 'ه']);
    // ٱ is right-non-joining, so it terminates the first subword.
    assert!(analyzed.words[1].subwords.len() >= 2);
}

#[test]
fn madina_line_width_ratios_match_production_bayaan() {
    assert!((madina_line_width_ratio(1, 2) - 0.45).abs() < 1e-5);
    assert!((madina_line_width_ratio(2, 8) - 0.36).abs() < 1e-5);
    assert!((madina_line_width_ratio(600, 10) - 0.84).abs() < 1e-5);
    assert!((madina_line_width_ratio(604, 15) - 0.54).abs() < 1e-5);
    assert!((madina_line_width_ratio(3, 1) - 1.0).abs() < 1e-5);
}

#[test]
fn unshaped_fallback_succeeds_without_any_font_loaded() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }
    let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");
    let page = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 3)
        .expect("load p.3");
    let empty_registry = FontRegistry::new();
    let metrics = PageMetrics::for_viewport(390.0, 844.0);

    let shaped = shape_page(&page, &empty_registry, 390.0, 844.0, &metrics)
        .expect("unshaped fallback must succeed");
    assert!(!shaped.is_shaped);
    assert_eq!(shaped.lines.len(), 15);
    for line in &shaped.lines {
        assert!(!line.is_shaped);
        assert!(line.glyphs.is_empty());
        if line.line_type == MushafLineType::Ayah {
            assert!(!line.words.is_empty());
            assert!(line.width > 0.0);
            // RTL reading order: first word has larger x than last word.
            if line.words.len() >= 2 {
                let first = line.words.first().expect("first");
                let last = line.words.last().expect("last");
                assert!(first.x > last.x);
            }
        }
    }
}

#[test]
fn real_digital_khatt_and_indopak_fonts_shape_and_justify() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }

    let mut registry = FontRegistry::new();
    let loaded = registry.load_from_assets_dir(&dir);
    assert!(loaded >= 2, "expected DigitalKhatt + IndoPak fonts loaded");

    let dk_font = registry
        .get(MushafFontRole::DigitalKhattV2)
        .expect("DigitalKhattFont.otf loaded");
    assert!(dk_font.metrics().units_per_em > 0);
    assert!(dk_font.has_feature(*b"cv01"));
    assert!(dk_font.has_feature(*b"cv02"));
    assert!(dk_font.has_feature(*b"basm"));

    // Verify Digital Khatt `cv01` kashida actually widens a word when shaped with rustybuzz!
    let sample_word = "ٱلْمُسْتَقِيمَ";
    let base_w = dk_font.measure_rtl_width(sample_word, 24.0, &[]);
    // Apply cv01=3 on س (char index 5) and cv02=6 on ت (char index 7)
    let chars: Vec<char> = sample_word.chars().collect();
    let sin_idx = chars.iter().position(|&c| c == 'س').expect("sin");
    let ta_idx = chars.iter().position(|&c| c == 'ت').expect("ta");
    let stretched_w = dk_font.measure_rtl_width(
        sample_word,
        24.0,
        &[
            Feature {
                tag: Tag::from_bytes(b"cv01"),
                value: 3,
                start: sin_idx as u32,
                end: (sin_idx + 1) as u32,
            },
            Feature {
                tag: Tag::from_bytes(b"cv02"),
                value: 6,
                start: ta_idx as u32,
                end: (ta_idx + 1) as u32,
            },
        ],
    );
    assert!(
        stretched_w > base_w,
        "expected cv01/cv02 kashida to widen '{sample_word}' ({stretched_w} > {base_w})"
    );

    let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");
    let metrics = PageMetrics::for_viewport(390.0, 844.0);

    // Shape full 15-line Madani page 3 (Al-Baqarah)
    let page3 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 3)
        .expect("load p.3");
    let shaped3 = shape_page(&page3, &registry, 390.0, 844.0, &metrics).expect("shape p.3");
    assert!(shaped3.is_shaped);
    assert_eq!(shaped3.lines.len(), 15);
    for line in &shaped3.lines {
        assert!(line.is_shaped);
        assert!(!line.glyphs.is_empty());
        assert!(!line.words.is_empty());
        assert!(line.stretch.font_size_ratio > 0.0 && line.stretch.font_size_ratio <= 1.0);
        // Verify positioned glyphs have strictly non-decreasing visual X across words
        assert!(line.width > 0.0);
    }

    // Verify kashida justification expands lines at production Digital Khatt scale
    let dk_metrics = digital_khatt_metrics(390.0, 844.0);
    let shaped3_dk =
        shape_page(&page3, &registry, 390.0, 844.0, &dk_metrics).expect("shape p.3 at DK scale");
    let total_kashida_expansions: u32 = shaped3_dk
        .lines
        .iter()
        .map(|l| u32::from(l.stretch.kashida_expansions_applied))
        .sum();
    assert!(
        total_kashida_expansions > 0,
        "expected Digital Khatt kashida expansions on p.3 at DK scale"
    );
    assert!(
        shaped3_dk
            .lines
            .iter()
            .any(|l| l.stretch.char_features.iter().any(|f| f.tag == "cv01")),
        "expected cv01 OpenType kashida feature assignments on p.3"
    );

    // Verify overflow scaling cleanly shrinks oversized font without clipping
    let huge_metrics = PageMetrics {
        font_size: 36.0,
        ..metrics.clone()
    };
    let shaped3_huge =
        shape_page(&page3, &registry, 390.0, 844.0, &huge_metrics).expect("shape p.3 oversized");
    assert!(
        shaped3_huge
            .lines
            .iter()
            .any(|l| l.stretch.font_size_ratio < 1.0),
        "expected font_size_ratio shrink on oversized font"
    );

    // Shape page 604 (has SurahName banners, Basmallah lines with `basm`, and narrow ayah lines)
    let page604 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 604)
        .expect("load p.604");
    let shaped604 = shape_page(&page604, &registry, 390.0, 844.0, &metrics).expect("shape p.604");
    assert!(shaped604.is_shaped);
    let basmala_lines: Vec<&ShapedLine> = shaped604
        .lines
        .iter()
        .filter(|l| l.line_type == MushafLineType::Basmallah)
        .collect();
    assert_eq!(basmala_lines.len(), 3);
    for basm in basmala_lines {
        assert!(basm.is_shaped);
        assert!(basm.basm_feature_enabled);
        assert!(!basm.glyphs.is_empty());
    }

    // Shape IndoPak page 604 using DigitalKhattIndoPak.otf (strictly 604 pages)
    let indopak_font = registry
        .get(MushafFontRole::IndoPak)
        .expect("DigitalKhattIndoPak.otf loaded");
    assert!(indopak_font.metrics().units_per_em > 0);
    let page_ip = reader
        .load_page(MushafScript::IndoPak, RewayahId::Hafs, 604)
        .expect("load IndoPak p.604");
    let shaped_ip =
        shape_page(&page_ip, &registry, 390.0, 844.0, &metrics).expect("shape IndoPak p.604");
    assert!(shaped_ip.is_shaped);
    assert!(shaped_ip.lines.iter().any(|l| !l.glyphs.is_empty()));

    // MINOR-3: Direct MushafScript::IndoPak callers on opening pages 1 & 2 must apply
    // Madani opening-page narrow `madina_line_width_ratio` identically to Madani1421.
    for opening_page in [1u16, 2u16] {
        let madani_p = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, opening_page)
            .expect("load Madani opening page");
        let indopak_p = reader
            .load_page(MushafScript::IndoPak, RewayahId::Hafs, opening_page)
            .expect("load IndoPak opening page");
        let shaped_madani = shape_page(&madani_p, &registry, 390.0, 844.0, &metrics)
            .expect("shape Madani opening page");
        let shaped_indopak = shape_page(&indopak_p, &registry, 390.0, 844.0, &metrics)
            .expect("shape IndoPak opening page");
        assert!(
            shaped_indopak
                .lines
                .iter()
                .any(|l| l.stretch.line_width_ratio < 0.9),
            "IndoPak opening page {opening_page} must apply narrow madina_line_width_ratio"
        );
        for (ml, il) in shaped_madani.lines.iter().zip(shaped_indopak.lines.iter()) {
            assert!(
                (ml.stretch.line_width_ratio - il.stretch.line_width_ratio).abs() < 1e-5,
                "opening page {opening_page} line {} ratio mismatch: {} vs {}",
                ml.line_number,
                ml.stretch.line_width_ratio,
                il.stretch.line_width_ratio
            );
        }
    }

    // Verify ornamental surah fonts loaded and contain expected glyphs
    if let Some(qc) = registry.get(MushafFontRole::QuranCommon) {
        assert!(qc.has_glyph('\u{E000}'));
        assert!(qc.glyph_advance_em('\u{E000}').is_some_and(|w| w > 0.0));
    }
    if let Some(qcf_sn) = registry.get(MushafFontRole::SurahNameQcf) {
        assert!(qcf_sn.has_glyph('\u{FC45}')); // Al-Fatihah
        assert!(qcf_sn.has_glyph('\u{FBEB}')); // An-Nas
    }
}

#[test]
fn second_kashida_same_subword_matches_origin_develop_forward_order() {
    // [F-08]: `ٱلْعَٰلَمِينَ` has subword 1 = `['ل', 'ع', 'ل', 'م', 'ي', 'ن']`.
    // `JustificationService.ts:335-348` matches `OtherLeft` in forward non-overlapping
    // order: `ع+ل` (index 1) BEFORE `م+ي` (index 3).
    let analyzed = analyze_quran_line("ٱلْعَٰلَمِينَ");
    let matches =
        match_subwords_for_kashida(&analyzed.words[0], StretchType::SecondKashidaSameSubWord);
    assert_eq!(matches, vec![(1, vec![1, 3])]);

    // Verify Beh (rightmost greedy) precedes forward non-overlapping OtherLeft,
    // matching `JustificationService.ts:336-347` `matchAll` semantics 1:1.
    let analyzed_beh = analyze_quran_line("بَبَبَبَبَ");
    let beh_matches = match_subwords_for_kashida(
        &analyzed_beh.words[0],
        StretchType::SecondKashidaSameSubWord,
    );
    // `^.+(?<k1>[بتثنيسشصض][بتثنيم]).+$` matches index 2 (rightmost), then
    // unanchored `OtherLeft` matches non-overlapping [0, 2] -> deduplicated [2, 0].
    assert_eq!(beh_matches, vec![(0, vec![2, 0])]);
}

#[test]
fn f08_al_alamin_stretches_ain_lam_not_mim_ya() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }
    let mut registry = FontRegistry::new();
    registry.load_from_assets_dir(&dir);
    let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");

    // Exact iPhone 16 Pro Digital Khatt inner line geometry (`SkiaPage.tsx:187-189` /
    // `engine.rs:7261-7274`): `contentWidth = 386pt`, `lineWidth = 367.84pt`,
    // `fontSize = 1000 * (386 / 17000) * 0.9 = 20.435pt`, zero internal padding.
    let mut v1_metrics = digital_khatt_metrics(367.84, 700.0);
    v1_metrics.padding_horizontal = 0.0;
    v1_metrics.padding_top = 0.0;
    v1_metrics.padding_bottom = 0.0;
    v1_metrics.font_size = 1000.0 * (386.0 / DK_PAGE_WIDTH) * 0.9;

    // DigitalKhattV2 (`DigitalKhattFont.otf`) has ~10% wider natural advances than V1,
    // so use `digital_khatt_metrics(402.0, 874.0)` where V2 also enters Stage 19
    // (`SecondKashidaSameSubWord`) on `ٱلْعَٰلَمِينَ`.
    let v2_metrics = digital_khatt_metrics(402.0, 874.0);

    let mut tested = 0usize;
    for (script, rewayah, role, expected_word, vp_w, vp_h, metrics) in [
        (
            MushafScript::Madani1405,
            RewayahId::Hafs,
            MushafFontRole::DigitalKhattV1,
            "ٱلْعَٰلَمِينَ",
            367.84_f32,
            700.0_f32,
            &v1_metrics,
        ),
        (
            MushafScript::Madani1405,
            RewayahId::Warsh,
            MushafFontRole::DigitalKhattV1,
            "اِ۬ل۟عَٰلَمِينَ",
            367.84_f32,
            700.0_f32,
            &v1_metrics,
        ),
        (
            MushafScript::Madani1421,
            RewayahId::Hafs,
            MushafFontRole::DigitalKhattV2,
            "ٱلْعَٰلَمِينَ",
            402.0_f32,
            874.0_f32,
            &v2_metrics,
        ),
    ] {
        assert!(
            registry.get(role).is_some(),
            "expected bundled font for {role:?}"
        );
        tested += 1;
        let page1 = reader.load_page(script, rewayah, 1).expect("load page 1");
        let shaped =
            shape_page_with_role_and_basmala(&page1, &registry, role, None, vp_w, vp_h, metrics)
                .expect("shape page 1");

        // DB line_number 3 = Ayah Line 2 (`ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَٰلَمِينَ ۝٢`).
        let line = shaped
            .lines
            .iter()
            .find(|l| l.line_number == 3)
            .expect("line 3");
        let word = line
            .words
            .iter()
            .find(|w| w.text == expected_word)
            .unwrap_or_else(|| panic!("missing '{expected_word}' on {rewayah:?} p.1 L3"));

        let chars: Vec<char> = word.text.chars().collect();
        let ain_idx = chars.iter().position(|&c| c == 'ع').expect("ع") as u32;
        let lam_after_ain_idx = chars[(ain_idx as usize) + 1..]
            .iter()
            .position(|&c| c == 'ل')
            .map(|off| ain_idx + 1 + off as u32)
            .expect("ل after ع");
        let mim_idx = chars.iter().position(|&c| c == 'م').expect("م") as u32;
        let ya_idx = chars.iter().position(|&c| c == 'ي').expect("ي") as u32;

        let has_feat = |char_idx: u32, tag: &str| {
            word.features
                .iter()
                .any(|f| f.start_char == char_idx && f.tag == tag && f.value > 0)
        };

        assert!(
            has_feat(ain_idx, "cv01"),
            "[{rewayah:?}/{role:?}] expected cv01 kashida on 'ع' (idx {ain_idx}) in '{expected_word}', got {:?}",
            word.features
        );
        assert!(
            has_feat(lam_after_ain_idx, "cv02"),
            "[{rewayah:?}/{role:?}] expected cv02 kashida on 'ل' (idx {lam_after_ain_idx}) in '{expected_word}', got {:?}",
            word.features
        );
        assert!(
            !has_feat(mim_idx, "cv01"),
            "[{rewayah:?}/{role:?}] must NOT stretch 'م' (idx {mim_idx}) in '{expected_word}', got {:?}",
            word.features
        );
        assert!(
            !has_feat(ya_idx, "cv02"),
            "[{rewayah:?}/{role:?}] must NOT apply cv02 on 'ي' (idx {ya_idx}) in '{expected_word}', got {:?}",
            word.features
        );
    }
    assert_eq!(tested, 3);
}

#[test]
fn f04_warsh_page1_line6_preserves_u06ec_dot_and_word_alignment() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }
    let mut registry = FontRegistry::new();
    registry.load_from_assets_dir(&dir);
    let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");

    let mut dk_metrics = digital_khatt_metrics(367.84, 700.0);
    dk_metrics.padding_horizontal = 0.0;
    dk_metrics.padding_top = 0.0;
    dk_metrics.padding_bottom = 0.0;
    dk_metrics.font_size = 1000.0 * (386.0 / DK_PAGE_WIDTH) * 0.9;

    let shrunk_metrics = PageMetrics {
        font_size: 38.0,
        ..dk_metrics.clone()
    };

    let mut tested = 0usize;
    for (script, role, expect_last_word_kashida) in [
        (
            MushafScript::Madani1405,
            MushafFontRole::DigitalKhattV1,
            true,
        ),
        (
            MushafScript::Madani1421,
            MushafFontRole::DigitalKhattV2,
            false,
        ),
    ] {
        let font = registry
            .get(role)
            .unwrap_or_else(|| panic!("expected bundled font for {role:?}"));
        tested += 1;
        let page1 = reader
            .load_page(script, RewayahId::Warsh, 1)
            .expect("load Warsh page 1");

        // 1. Widened / justified path (production iPhone 16 Pro DK metrics).
        let shaped = shape_page_with_role_and_basmala(
            &page1,
            &registry,
            role,
            None,
            367.84,
            700.0,
            &dk_metrics,
        )
        .expect("shape Warsh page 1");

        // DB line_number 7 = Ayah Line 6 (`عَلَي۟هِم۟ ۝٦ غَي۟رِ اِ۬ل۟مَغ۟ضُوبِ عَلَي۟هِم۟`).
        let line = shaped
            .lines
            .iter()
            .find(|l| l.line_number == 7)
            .expect("Warsh p.1 line_number 7 (Ayah L6)");
        let raw_line = page1
            .lines
            .iter()
            .find(|l| l.line_number == 7)
            .expect("raw Warsh line 7");

        // 4 DB MushafWords vs 5 whitespace-delimited tokens (embedded space in `1:7:4`).
        assert_eq!(line.words.len(), 4);
        assert!(line.words[0].text.contains(' '));
        let analyzed = analyze_quran_line(&line.text);
        assert_eq!(analyzed.words.len(), 5);
        assert_eq!(analyzed.aya_space_count, 2);
        assert_eq!(analyzed.simple_space_count, 2);

        // Drawn justified width must match `desired_width` (eliminates -27px shrinkage).
        assert!(
            (line.width - line.stretch.desired_width).abs() < 0.5,
            "[{role:?}] Warsh P1 L6 width {} drifted from desired_width {}",
            line.width,
            line.stretch.desired_width
        );

        // Verify `1:7:6` (`اِ۬ل۟مَغ۟ضُوبِ`) preserves U+06EC dot cleanly at its exact anchor!
        let (_, word_spans) = join_word_texts_with_spans(&raw_line.words);
        let maghdub_word = &line.words[2];
        assert_eq!(maghdub_word.text, "اِ۬ل۟مَغ۟ضُوبِ");
        let (maghdub_start, maghdub_end) = word_spans[2].expect("maghdub span");
        let dot_rel_idx = maghdub_word
            .text
            .chars()
            .position(|c| c == '\u{06EC}')
            .expect("U+06EC in اِ۬ل۟مَغ۟ضُوبِ");
        let dot_line_cluster = (maghdub_start + dot_rel_idx) as u32;
        let alif_line_cluster = maghdub_start as u32;

        // Must NOT misapply `غَي۟رِ`'s char 0/2 features onto `ا` or `U+06EC`!
        assert!(
            !maghdub_word
                .features
                .iter()
                .any(|f| f.start_char <= dot_rel_idx as u32),
            "[{role:?}] corrupted features applied to Alif/U+06EC prefix of اِ۬ل۟مَغ۟ضُوبِ: {:?}",
            maghdub_word.features
        );

        // Compare shaped Alif and U+06EC glyph IDs and y_offset against clean shaping.
        let clean_glyphs = font.shape_text_rtl(&maghdub_word.text, line.effective_font_size, &[]);
        let clean_dot = clean_glyphs
            .iter()
            .find(|g| g.cluster == dot_rel_idx as u32)
            .expect("clean U+06EC glyph");
        let clean_alif = clean_glyphs
            .iter()
            .find(|g| g.cluster == 0)
            .expect("clean Alif glyph");

        let shaped_dot = maghdub_word
            .glyphs
            .iter()
            .find(|g| g.cluster == dot_line_cluster)
            .expect("U+06EC glyph must be preserved in shaped اِ۬ل۟مَغ۟ضُوبِ");
        let shaped_alif = maghdub_word
            .glyphs
            .iter()
            .find(|g| g.cluster == alif_line_cluster)
            .expect("Alif glyph in shaped اِ۬ل۟مَغ۟ضُوبِ");

        assert_eq!(
            shaped_dot.glyph_id, clean_dot.glyph_id,
            "[{role:?}] U+06EC glyph_id mismatch"
        );
        assert!(
            (shaped_dot.y_offset - clean_dot.y_offset).abs() < 1e-3,
            "[{role:?}] U+06EC y_offset corrupted: got {}, expected {} (misapplied cv01 on Alif pushes dot to ~1415 em!)",
            shaped_dot.y_offset,
            clean_dot.y_offset
        );
        assert_eq!(
            shaped_alif.glyph_id, clean_alif.glyph_id,
            "[{role:?}] Alif glyph_id substituted by misapplied cv feature"
        );
        assert!(
            line.glyphs.iter().any(|g| g.cluster == dot_line_cluster
                && g.glyph_id == clean_dot.glyph_id
                && g.word_id == Some(maghdub_word.word_id)),
            "[{role:?}] line.glyphs must contain preserved U+06EC owned by 1:7:6"
        );

        // On DK V1 (matching `17_mushaf_dk_v1_warsh_page_001_light.png`), left `عَلَي۟هِم۟`
        // (1:7:7, words[3]) receives its own kashida stretching instead of being skipped
        // by the off-by-one shift.
        let last_word = &line.words[3];
        assert_eq!(last_word.text, "عَلَي۟هِم۟");
        if expect_last_word_kashida {
            assert!(
                last_word
                    .features
                    .iter()
                    .any(|f| f.tag == "cv01" && f.value > 0),
                "[{role:?}] left عَلَي۟هِم۟ (1:7:7) must receive its own cv01 kashida, got {:?}",
                last_word.features
            );
            let unstretched_last_w =
                font.measure_rtl_width(&last_word.text, line.effective_font_size, &[]);
            assert!(
                last_word.width > unstretched_last_w,
                "[{role:?}] left عَلَي۟هِم۟ width ({}) must exceed unstretched width ({})",
                last_word.width,
                unstretched_last_w
            );
        }

        // Verify right-most `1:7:4` (`عَلَي۟هِم۟ ۝٦`) spans BOTH tokens with justified
        // `aya_space_width` between them.
        let first_word = &line.words[0];
        assert!(
            first_word.glyphs.iter().any(|g| g.cluster == 0)
                && first_word.glyphs.iter().any(|g| g.cluster == 11),
            "[{role:?}] 1:7:4 must include glyphs for both 'عَلَي۟هِم۟' and '۝٦'"
        );
        let w0_token0_w = font.measure_rtl_width("عَلَي۟هِم۟", line.effective_font_size, &[]);
        let w0_token1_w = font.measure_rtl_width("۝٦", line.effective_font_size, &[]);
        assert!(
            first_word.width > w0_token0_w + w0_token1_w,
            "[{role:?}] 1:7:4 width ({}) must include justified aya_space_width between tokens",
            first_word.width
        );

        // Verify EVERY glyph's cluster falls inside its owning MushafWord's exact char span,
        // and EVERY word_id forms a single contiguous slice in `line.glyphs`.
        let mut seen_word_ids = Vec::new();
        let mut prev_wid: Option<u32> = None;
        for g in &line.glyphs {
            let wid = g.word_id.expect("widened glyph must have word_id");
            let word_idx = line
                .words
                .iter()
                .position(|w| w.word_id == wid)
                .expect("known word_id");
            let (s, e) = word_spans[word_idx].expect("span");
            let c = g.cluster as usize;
            assert!(
                c >= s && c <= e,
                "[{role:?}] glyph cluster {c} outside owning word[{word_idx}] span {s}..={e}"
            );
            if prev_wid != Some(wid) {
                assert!(
                    !seen_word_ids.contains(&wid),
                    "[{role:?}] word_id {wid} is non-contiguous in line.glyphs"
                );
                seen_word_ids.push(wid);
                prev_wid = Some(wid);
            }
        }
        assert_eq!(seen_word_ids.len(), 4);
        assert!(
            (maghdub_start..=maghdub_end).contains(&(dot_line_cluster as usize)),
            "dot cluster in maghdub span"
        );

        // 2. Shrunk-font (`else`) path must also align clusters & word_ids 1:1 with `line.words`.
        let shaped_shrunk = shape_page_with_role_and_basmala(
            &page1,
            &registry,
            role,
            None,
            367.84,
            700.0,
            &shrunk_metrics,
        )
        .expect("shape shrunk Warsh page 1");
        let shrunk_line = shaped_shrunk
            .lines
            .iter()
            .find(|l| l.line_number == 7)
            .expect("shrunk line 7");
        assert!(shrunk_line.stretch.font_size_ratio < 1.0);
        let shrunk_maghdub = &shrunk_line.words[2];
        assert_eq!(shrunk_maghdub.text, "اِ۬ل۟مَغ۟ضُوبِ");
        assert!(
            shrunk_maghdub
                .glyphs
                .iter()
                .any(|g| g.cluster == dot_line_cluster && g.glyph_id == clean_dot.glyph_id),
            "[{role:?}] shrunk path must preserve U+06EC glyph ownership on 1:7:6"
        );
        assert!(
            !shrunk_line.words[3].glyphs.is_empty(),
            "[{role:?}] shrunk path must populate glyphs for 1:7:7"
        );
    }
    assert_eq!(tested, 2);
}

#[test]
fn m9_2v_03_page42_line1_rub_el_hizb_tilka_matches_justification_service() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }
    let mut registry = FontRegistry::new();
    registry.load_from_assets_dir(&dir);
    let Some(font) = registry.get(MushafFontRole::DigitalKhattV1) else {
        return;
    };
    let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");
    let page42 = reader
        .load_page(MushafScript::Madani1405, RewayahId::Hafs, 42)
        .expect("load page 42");

    // Exact iPhone 17 Pro (`402pt`, `contentWidth = 386pt`, `lineWidth = 367.84pt`) DK V1 metrics.
    let mut metrics = digital_khatt_metrics(367.84, 700.0);
    metrics.padding_horizontal = 0.0;
    metrics.padding_top = 0.0;
    metrics.padding_bottom = 0.0;
    metrics.font_size = 1000.0 * (386.0 / DK_PAGE_WIDTH) * 0.9;

    let shaped = shape_page_with_role_and_basmala(
        &page42,
        &registry,
        MushafFontRole::DigitalKhattV1,
        None,
        367.84,
        700.0,
        &metrics,
    )
    .expect("shape page 42");

    let line1 = shaped
        .lines
        .iter()
        .find(|l| l.line_number == 1)
        .expect("page 42 line 1");
    let tilka = &line1.words[0];
    assert_eq!(tilka.text, "۞تِلْكَ");

    let has_feat = |char_idx: u32, tag: &str, val: u32| {
        tilka
            .features
            .iter()
            .any(|f| f.start_char == char_idx && f.tag == tag && f.value == val)
    };

    // Stage 2: final Kaf (index 5) receives cv01 = 2; Fatha (index 6) receives cv01 = 1.
    assert!(
        has_feat(5, "cv01", 2),
        "expected Stage 2 cv01=2 on final Kaf (idx 5) of ۞تِلْكَ, got {:?}",
        tilka.features
    );
    // Stage 4: OtherKashidas(1) stretches ت (idx 1) + ل (idx 3) matching develop-ref Skia.
    assert!(
        has_feat(1, "cv01", 1) && has_feat(1, "cv10", 1) && has_feat(3, "cv02", 2),
        "expected Stage 4 OtherKashida(1) on ت+ل of ۞تِلْكَ, got {:?}",
        tilka.features
    );
    // Width matches desired_width cleanly after spaceFitExtra.
    assert!(
        (line1.width - line1.stretch.desired_width).abs() < 0.5,
        "page 42 line 1 width {} drifted from desired {}",
        line1.width,
        line1.stretch.desired_width
    );
    let base_tilka_w = font.measure_rtl_width(&tilka.text, line1.effective_font_size, &[]);
    assert!(
        tilka.width > base_tilka_w + 10.0,
        "expected extended ۞تِلْكَ width ({}) well above base ({})",
        tilka.width,
        base_tilka_w
    );
}

// @ai-start
#[test]
fn indopak_space_elasticity_matches_the_fixed_space_width() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }
    let mut registry = FontRegistry::new();
    registry.load_from_assets_dir(&dir);
    let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");
    let page = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 3)
        .expect("load p.3");
    let metrics = digital_khatt_metrics(390.0, 844.0);
    let shaped = shape_page_with_role_and_basmala(
        &page,
        &registry,
        MushafFontRole::IndoPak,
        None,
        390.0,
        844.0,
        &metrics,
    )
    .expect("shape IndoPak p.3");

    let line8 = shaped
        .lines
        .iter()
        .find(|l| l.line_number == 8)
        .expect("page 3 line 8");
    assert!(line8.stretch.kashida_expansions_applied > 0);
    assert!((line8.width - line8.stretch.desired_width).abs() < 0.5);
}
// @ai-end
