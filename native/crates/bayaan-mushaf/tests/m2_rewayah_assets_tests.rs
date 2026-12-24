//! Real-asset parity across all 8 bundled rewayat and all 604 pages.

mod common;

use bayaan_models::{
    MushafLineType, MushafRenderer, MushafScript, NumberingSystem, RewayahId, VerseKey,
};
use bayaan_mushaf::{
    MemoryTier, MushafEngine, MushafFontRole, MushafReader, PageMetrics,
    REWAYAH_DIFF_BACKGROUND_ARGB, RewayahBasmalaOverlay, RewayahDiffOverlay, TajweedConfig,
    digital_khatt_metrics, extract_page_decorations_with_basmala, is_unnumbered_fatiha_basmala,
    shape_page_with_role_and_basmala,
};
use common::assets_mushaf_dir;
use std::collections::HashSet;
use std::sync::Arc;
use std::thread;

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
