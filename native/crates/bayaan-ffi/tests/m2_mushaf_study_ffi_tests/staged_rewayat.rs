// @ai-generated
//! The staged data of every rewayah.

use super::*;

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
