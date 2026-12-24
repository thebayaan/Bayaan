//! Rewayat metadata, word position mapping and Tajweed rules.

#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

use bayaan_models::{MushafScript, RewayahId, VerseKey};
use bayaan_quran::{
    REWAYAH_CATALOG, all_rewayat, clamp_page, default_script_for_rewayah,
    dk_to_qpc_tajweed_positions, dk_to_qul_position, next_page, page_count_for_script,
    parse_rewayah, prev_page, qul_to_dk_positions, rewayah_meta, supports_script,
};

#[test]
fn all_8_rewayat_metadata_and_navigation_helpers() {
    assert_eq!(REWAYAH_CATALOG.len(), 8);
    assert_eq!(all_rewayat().len(), 8);

    for (idx, &id) in RewayahId::ALL.iter().enumerate() {
        let meta = rewayah_meta(id);
        assert_eq!(meta.id, id);
        assert_eq!(REWAYAH_CATALOG[idx].id, id);
        assert_eq!(meta.slug, id.canonical_slug());
        assert_eq!(meta.readings_member_index, id.readings_member_index());
        assert_eq!(meta.words_db_filename, id.words_db_filename());
        assert_eq!(meta.overlay_prefix, id.overlay_prefix());
        assert_eq!(default_script_for_rewayah(id), MushafScript::Madani1421);
        assert!(supports_script(id, MushafScript::Madani1421));
        assert_eq!(parse_rewayah(meta.slug), Ok(id));
        assert_eq!(parse_rewayah(meta.short_name_arabic), Ok(id));
    }

    // Hafs supports IndoPak & QCF; sibling DK rewayat use Digital Khatt Madani layouts.
    assert!(supports_script(RewayahId::Hafs, MushafScript::IndoPak));
    assert!(supports_script(RewayahId::Hafs, MushafScript::QcfV2));
    assert!(!supports_script(RewayahId::Warsh, MushafScript::IndoPak));

    // Basmala numbering: Kufic/Makki vs Madani/Basri
    assert!(rewayah_meta(RewayahId::Hafs).counts_fatihah_basmala);
    assert!(rewayah_meta(RewayahId::Shubah).counts_fatihah_basmala);
    assert!(rewayah_meta(RewayahId::Bazzi).counts_fatihah_basmala);
    assert!(rewayah_meta(RewayahId::Qunbul).counts_fatihah_basmala);
    assert!(!rewayah_meta(RewayahId::Warsh).counts_fatihah_basmala);
    assert!(!rewayah_meta(RewayahId::Qalun).counts_fatihah_basmala);
    assert!(!rewayah_meta(RewayahId::Duri).counts_fatihah_basmala);
    assert!(!rewayah_meta(RewayahId::Susi).counts_fatihah_basmala);

    // Backend alias parsing from rewayat-slugs.json
    assert_eq!(parse_rewayah("Hafs A'n Assem"), Ok(RewayahId::Hafs));
    assert_eq!(
        parse_rewayah("Warsh A'n Nafi' Men Tariq Alazraq"),
        Ok(RewayahId::Warsh)
    );
    assert_eq!(parse_rewayah("Qalon A'n Nafi'"), Ok(RewayahId::Qalun));
    assert_eq!(parse_rewayah("Aldori A'n Abi Amr"), Ok(RewayahId::Duri));
    assert_eq!(parse_rewayah("Assosi A'n Abi Amr"), Ok(RewayahId::Susi));
    assert_eq!(parse_rewayah("Shu'bah A'n Assem"), Ok(RewayahId::Shubah));
    assert_eq!(
        parse_rewayah("Qunbol A'n Ibn Katheer"),
        Ok(RewayahId::Qunbul)
    );
    assert_eq!(
        parse_rewayah("Albizi A'n Ibn Katheer"),
        Ok(RewayahId::Bazzi)
    );
    assert!(parse_rewayah("unknown-rewayah").is_err());

    // Script page counts and bounds navigation
    assert_eq!(page_count_for_script(MushafScript::Madani1405), 604);
    assert_eq!(page_count_for_script(MushafScript::Madani1421), 604);
    assert_eq!(page_count_for_script(MushafScript::Madani1441), 604);
    assert_eq!(page_count_for_script(MushafScript::QcfV1), 604);
    assert_eq!(page_count_for_script(MushafScript::QcfV2), 604);
    assert_eq!(page_count_for_script(MushafScript::IndoPak), 604);

    assert_eq!(clamp_page(MushafScript::Madani1421, 0), 1);
    assert_eq!(clamp_page(MushafScript::Madani1421, 999), 604);
    assert_eq!(clamp_page(MushafScript::IndoPak, 999), 604);
    assert_eq!(next_page(MushafScript::Madani1421, 1), Some(2));
    assert_eq!(next_page(MushafScript::Madani1421, 604), None);
    assert_eq!(next_page(MushafScript::IndoPak, 604), None);
    assert_eq!(next_page(MushafScript::IndoPak, 603), Some(604));
    assert_eq!(prev_page(MushafScript::Madani1421, 1), None);
    assert_eq!(prev_page(MushafScript::Madani1421, 2), Some(1));
}

#[test]
fn word_position_mapping_matches_dk_and_qul_splits() {
    // Normal verse: 1-to-1 identity
    let fatihah = VerseKey { surah: 1, ayah: 1 };
    assert_eq!(dk_to_qul_position(fatihah, 3), 3);
    assert_eq!(qul_to_dk_positions(fatihah, 3), vec![3]);

    // Split verses: 2:181 (slot 4), 8:6 (slot 5), 13:37 (slot 9)
    let v2 = VerseKey {
        surah: 2,
        ayah: 181,
    };
    assert_eq!(dk_to_qul_position(v2, 3), 3);
    assert_eq!(dk_to_qul_position(v2, 4), 3);
    assert_eq!(dk_to_qul_position(v2, 5), 4);
    assert_eq!(qul_to_dk_positions(v2, 2), vec![2]);
    assert_eq!(qul_to_dk_positions(v2, 3), vec![3, 4]);
    assert_eq!(qul_to_dk_positions(v2, 4), vec![5]);

    let v8 = VerseKey { surah: 8, ayah: 6 };
    assert_eq!(dk_to_qul_position(v8, 5), 4);
    assert_eq!(qul_to_dk_positions(v8, 4), vec![4, 5]);

    let v13 = VerseKey {
        surah: 13,
        ayah: 37,
    };
    assert_eq!(dk_to_qul_position(v13, 9), 8);
    assert_eq!(qul_to_dk_positions(v13, 8), vec![8, 9]);

    // QPC Tajweed 37:130 exception
    let v37 = VerseKey {
        surah: 37,
        ayah: 130,
    };
    assert_eq!(dk_to_qpc_tajweed_positions(v37, 3), vec![3, 4]);
    assert_eq!(dk_to_qpc_tajweed_positions(v37, 4), Vec::<u16>::new());
    assert_eq!(dk_to_qpc_tajweed_positions(fatihah, 2), vec![2]);
}

#[test]
fn tajweed_20_rules_plus_silah_match_develop_colors_and_hafs_gating() {
    use bayaan_quran::{
        HAFS_TAJWEED_RULE_COUNT, REWAYAH_DIFF_BACKGROUND_ARGB, REWAYAH_DIFF_BACKGROUND_CSS,
        REWAYAH_DIFF_BACKGROUND_HEX, TOTAL_TAJWEED_RULES, all_tajweed_rules, hafs_tajweed_rules,
        is_silah_rewayah, is_tajweed_allowed_for_rewayah, is_tajweed_rule_active, silah_rule,
        tajweed_color_argb, tajweed_color_hex, tajweed_rule_by_key,
    };

    assert_eq!(HAFS_TAJWEED_RULE_COUNT, 20);
    assert_eq!(TOTAL_TAJWEED_RULES, 21);
    assert_eq!(all_tajweed_rules().len(), 21);
    assert_eq!(hafs_tajweed_rules().len(), 20);

    let expected_pairs = [
        ("madda_necessary", "#BF0100", 0xFFBF_0100u32, true),
        ("madda_obligatory_mottasel", "#FF3EAE", 0xFFFF_3EAE, true),
        ("madda_obligatory_monfasel", "#FF3EAE", 0xFFFF_3EAE, true),
        ("madda_permissible", "#F47215", 0xFFF4_7215, true),
        ("madda_normal", "#C38A07", 0xFFC3_8A07, true),
        ("custom-alef-maksora", "#C38A07", 0xFFC3_8A07, true),
        ("ghunnah", "#0CBF71", 0xFF0C_BF71, true),
        ("idgham_ghunnah", "#0CBF71", 0xFF0C_BF71, true),
        ("idgham_shafawi", "#0CBF71", 0xFF0C_BF71, true),
        ("ikhafa", "#0CBF71", 0xFF0C_BF71, true),
        ("ikhafa_shafawi", "#0CBF71", 0xFF0C_BF71, true),
        ("iqlab", "#0CBF71", 0xFF0C_BF71, true),
        ("qalaqah", "#57CFFF", 0xFF57_CFFF, true),
        ("tafkhim", "#0088C7", 0xFF00_88C7, true),
        ("idgham_mutajanisayn", "#0088C7", 0xFF00_88C7, true),
        ("idgham_mutaqaribayn", "#0088C7", 0xFF00_88C7, true),
        ("idgham_wo_ghunnah", "#0088C7", 0xFF00_88C7, true),
        ("slnt", "#AAAAAA", 0xFFAA_AAAA, true),
        ("ham_wasl", "#AAAAAA", 0xFFAA_AAAA, true),
        ("laam_shamsiyah", "#AAAAAA", 0xFFAA_AAAA, true),
        ("silah", "#8A4FFF", 0xFF8A_4FFF, false),
    ];

    for (key, hex, argb, hafs_only) in expected_pairs {
        let meta = match tajweed_rule_by_key(key) {
            Some(m) => m,
            None => panic!("missing rule {key}"),
        };
        assert_eq!(meta.color_hex, hex);
        assert_eq!(meta.color_argb, argb);
        assert_eq!(meta.hafs_only, hafs_only);
        assert_eq!(tajweed_color_hex(key), Some(hex));
        assert_eq!(tajweed_color_argb(key), Some(argb));
    }

    assert_eq!(silah_rule().key, "silah");
    assert_eq!(silah_rule().color_hex, "#8A4FFF");
    assert!(!silah_rule().hafs_only);

    // Explicitly removed legacy diff categories must never resolve.
    for removed in ["tashil", "madd", "ibdal", "taghliz", "minor"] {
        assert!(tajweed_rule_by_key(removed).is_none());
        assert!(!is_tajweed_rule_active(
            removed,
            RewayahId::Warsh,
            true,
            true
        ));
    }

    assert_eq!(REWAYAH_DIFF_BACKGROUND_CSS, "rgba(255, 107, 53, 0.3)");
    assert_eq!(REWAYAH_DIFF_BACKGROUND_HEX, "#FF6B35");
    assert_eq!(REWAYAH_DIFF_BACKGROUND_ARGB, 0x4DFF_6B35);

    // Hafs gating
    assert!(is_tajweed_allowed_for_rewayah(RewayahId::Hafs));
    for r in RewayahId::ALL {
        if r != RewayahId::Hafs {
            assert!(!is_tajweed_allowed_for_rewayah(r));
        }
    }
    assert!(is_silah_rewayah(RewayahId::Bazzi));
    assert!(is_silah_rewayah(RewayahId::Qunbul));
    assert!(!is_silah_rewayah(RewayahId::Hafs));
    assert!(!is_silah_rewayah(RewayahId::Warsh));

    assert!(is_tajweed_rule_active(
        "ghunnah",
        RewayahId::Hafs,
        true,
        false
    ));
    assert!(!is_tajweed_rule_active(
        "ghunnah",
        RewayahId::Hafs,
        false,
        true
    ));
    assert!(!is_tajweed_rule_active(
        "ghunnah",
        RewayahId::Warsh,
        true,
        true
    ));
    assert!(!is_tajweed_rule_active(
        "silah",
        RewayahId::Hafs,
        true,
        true
    ));
    assert!(is_tajweed_rule_active(
        "silah",
        RewayahId::Bazzi,
        false,
        true
    ));
    assert!(!is_tajweed_rule_active(
        "silah",
        RewayahId::Bazzi,
        true,
        false
    ));
}
