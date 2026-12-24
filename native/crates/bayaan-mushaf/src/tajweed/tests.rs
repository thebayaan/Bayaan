//! Unit tests for the `tajweed` module.

use std::path::PathBuf;

use bayaan_models::{MushafLine, MushafLineType, MushafScript, RewayahId, VerseKey};
use bayaan_quran::qul_to_dk_positions;

use super::*;
use crate::reader::MushafReader;

#[test]
fn palette_matches_production_bayaan_tajweed_colors_hex_for_hex() {
    let palette = TajweedPalette::bayaan_default();
    assert_eq!(palette.color_hex(TajweedRule::MaddNecessary), "#BF0100");
    assert_eq!(
        palette.color_hex(TajweedRule::MaddObligatoryMuttasil),
        "#FF3EAE"
    );
    assert_eq!(
        palette.color_hex(TajweedRule::MaddObligatoryMunfasil),
        "#FF3EAE"
    );
    assert_eq!(palette.color_hex(TajweedRule::MaddPermissible), "#F47215");
    assert_eq!(palette.color_hex(TajweedRule::MaddNormal), "#C38A07");
    assert_eq!(palette.color_hex(TajweedRule::Ghunnah), "#0CBF71");
    assert_eq!(palette.color_hex(TajweedRule::IdghamGhunnah), "#0CBF71");
    assert_eq!(palette.color_hex(TajweedRule::IdghamShafawi), "#0CBF71");
    assert_eq!(palette.color_hex(TajweedRule::Ikhfa), "#0CBF71");
    assert_eq!(palette.color_hex(TajweedRule::IkhfaShafawi), "#0CBF71");
    assert_eq!(palette.color_hex(TajweedRule::Iqlab), "#0CBF71");
    assert_eq!(palette.color_hex(TajweedRule::Qalqalah), "#57CFFF");
    assert_eq!(palette.color_hex(TajweedRule::Tafkhim), "#0088C7");
    assert_eq!(
        palette.color_hex(TajweedRule::IdghamWithoutGhunnah),
        "#0088C7"
    );
    assert_eq!(palette.color_hex(TajweedRule::Silent), "#AAAAAA");
    assert_eq!(palette.color_hex(TajweedRule::HamzatWasl), "#AAAAAA");
    assert_eq!(palette.color_hex(TajweedRule::LamShamsiyyah), "#AAAAAA");
    assert_eq!(palette.color_hex(TajweedRule::Silah), "#8A4FFF");
    assert_eq!(palette.color_hex(TajweedRule::Taghliz), "#1A46D0");
    assert_eq!(palette.color_argb(TajweedRule::MaddNecessary), 0xFFBF_0100);

    // Dark-mode palette lightens every rule for dark/OLED readability.
    let dark = TajweedPalette::bayaan_dark();
    for rule in TajweedRule::ALL {
        let light_hex = palette.color_hex(rule);
        let dark_hex = dark.color_hex(rule);
        assert!(dark_hex.starts_with('#') && dark_hex.len() == 7);
        assert_ne!(light_hex, dark_hex, "dark palette should lighten {rule:?}");
        let light_argb = palette.color_argb(rule);
        let dark_argb = dark.color_argb(rule);
        let light_sum =
            ((light_argb >> 16) & 0xFF) + ((light_argb >> 8) & 0xFF) + (light_argb & 0xFF);
        let dark_sum = ((dark_argb >> 16) & 0xFF) + ((dark_argb >> 8) & 0xFF) + (dark_argb & 0xFF);
        assert!(
            dark_sum > light_sum,
            "dark color for {rule:?} ({dark_hex}) should be brighter than light ({light_hex})"
        );
    }
}

#[test]
fn toggle_off_emits_zero_spans() {
    let off = TajweedConfig::disabled();
    let spans = analyze_text_tajweed("ٱلضَّآلِّينَ وَمِمَّا لَيُنۢبَذَنَّ", &off);
    assert!(spans.is_empty());
}

#[test]
fn algorithmic_analyzer_detects_all_core_tajweed_rules() {
    let cfg = TajweedConfig::default();

    // 1. Hamzat Wasl + Lam Shamsiyyah + Madd Necessary + Madd Permissible (1:7 ٱلضَّآلِّينَ)
    let fatiha_end = analyze_text_tajweed("ٱلضَّآلِّينَ ۝٧", &cfg);
    assert!(fatiha_end.iter().any(|s| s.rule == TajweedRule::HamzatWasl));
    assert!(
        fatiha_end
            .iter()
            .any(|s| s.rule == TajweedRule::LamShamsiyyah)
    );
    assert!(
        fatiha_end
            .iter()
            .any(|s| s.rule == TajweedRule::MaddNecessary)
    );
    assert!(
        fatiha_end
            .iter()
            .any(|s| s.rule == TajweedRule::MaddPermissible)
    );

    // 2. Ghunnah (إِنَّ / وَمِمَّا)
    let ghunnah = analyze_text_tajweed("وَمِمَّا", &cfg);
    assert!(ghunnah.iter().any(|s| s.rule == TajweedRule::Ghunnah));

    // 3. Idgham with Ghunnah (مِن نَّفْسٍ وَاحِدَةٍ)
    let idgham_g = analyze_text_tajweed("مِن نَّفْسٍ", &cfg);
    assert!(
        idgham_g
            .iter()
            .any(|s| s.rule == TajweedRule::IdghamGhunnah)
    );

    // 4. Idgham without Ghunnah (هُدࣰى لِّلْمُتَّقِينَ from real DK 2:2)
    let idgham_wo = analyze_text_tajweed("هُدࣰى لِّلْمُتَّقِينَ", &cfg);
    assert!(
        idgham_wo
            .iter()
            .any(|s| s.rule == TajweedRule::IdghamWithoutGhunnah)
    );

    // 5. Idgham Shafawi (قُلُوبِهِم مَّرَضࣱ from real DK 2:10)
    let shafawi = analyze_text_tajweed("قُلُوبِهِم مَّرَضࣱ", &cfg);
    assert!(shafawi.iter().any(|s| s.rule == TajweedRule::IdghamShafawi));

    // 6. Ikhfa (مِن قَبْلِكَ & يُنفِقُونَ from real DK 2:3-4)
    let ikhfa = analyze_text_tajweed("مِن قَبْلِكَ يُنفِقُونَ", &cfg);
    assert!(ikhfa.iter().any(|s| s.rule == TajweedRule::Ikhfa));
    // Qalqalah on بْ in قَبْلِكَ
    assert!(ikhfa.iter().any(|s| s.rule == TajweedRule::Qalqalah));

    // 7. Ikhfa Shafawi (تَرْمِيهِم بِحِجَارَةٍ)
    let ikhfa_shaf = analyze_text_tajweed("تَرْمِيهِم بِحِجَارَةٍ", &cfg);
    assert!(
        ikhfa_shaf
            .iter()
            .any(|s| s.rule == TajweedRule::IkhfaShafawi)
    );

    // 8. Iqlab (لَيُنۢبَذَنَّ & أَلِيمُۢ بِمَا from real DK 104:4 & 2:10)
    let iqlab = analyze_text_tajweed("لَيُنۢبَذَنَّ أَلِيمُۢ بِمَا", &cfg);
    assert!(iqlab.iter().any(|s| s.rule == TajweedRule::Iqlab));

    // 9. Madd Obligatory Muttasil (جَآءَ) and Munfasil (بِمَآ أُنزِلَ)
    let muttasil = analyze_text_tajweed("جَآءَ", &cfg);
    assert!(
        muttasil
            .iter()
            .any(|s| s.rule == TajweedRule::MaddObligatoryMuttasil)
    );
    let munfasil = analyze_text_tajweed("بِمَآ أُنزِلَ", &cfg);
    assert!(
        munfasil
            .iter()
            .any(|s| s.rule == TajweedRule::MaddObligatoryMunfasil)
    );

    // 10. Silent alif (كَانُوا۟) & Madd Normal (ذَٰلِكَ)
    let silent_madd = analyze_text_tajweed("كَانُوا۟ ذَٰلِكَ", &cfg);
    assert!(silent_madd.iter().any(|s| s.rule == TajweedRule::Silent));
    assert!(
        silent_madd
            .iter()
            .any(|s| s.rule == TajweedRule::MaddNormal)
    );

    // 11. Waqf marks must NEVER be colored (مَرَضࣰاۖ)
    let with_waqf = "مَرَضࣰاۖ";
    let waqf_byte = with_waqf.find('\u{06D6}').expect("waqf mark");
    let spans = analyze_text_tajweed(with_waqf, &cfg);
    assert!(
        spans
            .iter()
            .all(|s| !(s.start_byte <= waqf_byte && waqf_byte < s.end_byte)),
        "waqf mark U+06D6 must never be colored"
    );
}

#[test]
fn qpc_markup_parser_and_dk_aligner_handle_nested_and_divergent_codepoints() {
    let raw = r#"<rule class=ham_wasl>ٱ</rule><rule class=laam_shamsiyah>ل</rule>رَّحۡمَ<rule class=madda_normal><rule class="custom-alef-maksora" data-x="1">ـٰ</rule></rule>نِ"#;
    let segs = parse_qpc_tajweed_markup(raw);
    assert!(segs.iter().any(|s| s.rule == Some(TajweedRule::HamzatWasl)));
    assert!(
        segs.iter()
            .any(|s| s.rule == Some(TajweedRule::LamShamsiyyah))
    );
    assert!(
        segs.iter()
            .any(|s| s.rule == Some(TajweedRule::CustomAlefMaksora))
    );

    // Align onto Digital Khatt text (which uses U+0652 sukun and inserts fatha before U+0670)
    let dk_word = "ٱلرَّحْمَٰنِ";
    let spans = align_word_tajweed(dk_word, &segs, &TajweedConfig::default());
    assert!(spans.iter().any(|s| s.rule == TajweedRule::HamzatWasl));
    assert!(spans.iter().any(|s| s.rule == TajweedRule::LamShamsiyyah));
    assert!(
        spans
            .iter()
            .any(|s| s.rule == TajweedRule::CustomAlefMaksora)
    );
    // Valid UTF-8 char boundaries for every emitted span
    for sp in &spans {
        assert!(dk_word.is_char_boundary(sp.start_byte));
        assert!(dk_word.is_char_boundary(sp.end_byte));
        assert!(sp.start_byte < sp.end_byte);
    }
}

#[test]
fn allah_name_highlighter_matches_bayaan_test_suite() {
    assert!(word_contains_allah_name("اللّٰهِ"));
    assert!(word_contains_allah_name("بِاللّٰهِ"));
    assert!(word_contains_allah_name("تَاللّٰهِ"));
    assert!(word_contains_allah_name("اللَّهُمَّ"));
    assert!(word_contains_allah_name("رَبِّ"));
    assert!(word_contains_allah_name("وَرَبِّكَ"));

    let spans_bi = find_allah_name_spans("بِاللّٰهِ");
    assert_eq!(spans_bi.len(), 1);
    assert_eq!(spans_bi[0].matched_text, "اللّٰهِ");

    let spans_li = find_allah_name_spans("لِلّٰهِ");
    assert_eq!(spans_li.len(), 1);
    assert_eq!(spans_li[0].matched_text, "لّٰهِ");

    let spans_rabb = find_allah_name_spans("وَرَبِّكَ");
    assert_eq!(spans_rabb.len(), 1);
    assert_eq!(spans_rabb[0].matched_text, "رَبِّكَ");
}

#[test]
fn real_mushaf_page_tajweed_analysis_and_optional_qpc_json_parity() {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf");
    if !dir.is_dir() {
        return;
    }
    let reader = MushafReader::open_assets_dir(&dir).expect("open reader");
    let page1 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
        .expect("load p.1");
    let engine = TajweedEngine::new_algorithmic();
    let cfg = TajweedConfig::default();

    let total_spans: usize = page1
        .lines
        .iter()
        .map(|line| engine.analyze_line(line, &cfg).len())
        .sum();
    assert!(
        total_spans > 10,
        "expected rich tajweed spans on Al-Fatihah"
    );

    // Verify toggle off returns 0 spans on the exact same page.
    let total_off: usize = page1
        .lines
        .iter()
        .map(|line| engine.analyze_line(line, &TajweedConfig::disabled()).len())
        .sum();
    assert_eq!(total_off, 0);

    // If sibling Bayaan QPC Tajweed JSON exists locally, verify full parse + DK alignment!
    let qpc_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("..")
        .join("Bayaan")
        .join("data")
        .join("QPC Hafs Tajweed 2.json");
    if qpc_path.is_file() {
        let qpc_engine =
            TajweedEngine::from_qpc_json_file(&qpc_path).expect("parse real QPC Tajweed JSON");
        assert!(qpc_engine.has_qpc_data());
        assert_eq!(qpc_engine.loaded_verse_count(), 6236);
        let qpc_spans: usize = page1
            .lines
            .iter()
            .map(|line| qpc_engine.analyze_line(line, &cfg).len())
            .sum();
        assert!(qpc_spans > 15);
    }
}

#[test]
fn qpc_word_and_verse_text_alignment_skips_waqf_and_preserves_exact_offsets() {
    let qpc_json = r#"{
            "1:1:1": {"word_index": 1, "location": "1:1:1", "text": "بِسۡمِ"},
            "1:1:2": {"word_index": 2, "location": "1:1:2", "text": "<rule class=ham_wasl>ٱ</rule>للَّهِ"},
            "1:1:3": {"word_index": 3, "location": "1:1:3", "text": "<rule class=ham_wasl>ٱ</rule><rule class=laam_shamsiyah>ل</rule>رَّحۡمَ<rule class=madda_normal>ـٰ</rule>نِ"},
            "1:1:4": {"word_index": 4, "location": "1:1:4", "text": "<rule class=ham_wasl>ٱ</rule><rule class=laam_shamsiyah>ل</rule>رَّح<rule class=madda_permissible>ِي</rule>مِ"},
            "2:2:1": {"word_index": 38, "location": "2:2:1", "text": "ذ<rule class=madda_normal><rule class=custom-alef-maksora>ٰ</rule></rule>لِكَ"},
            "2:2:2": {"word_index": 39, "location": "2:2:2", "text": "<rule class=ham_wasl>ٱ</rule>لۡكِتَ<rule class=madda_normal>ـٰ</rule>بُ"},
            "2:2:3": {"word_index": 40, "location": "2:2:3", "text": "لَا"},
            "2:2:4": {"word_index": 41, "location": "2:2:4", "text": "رَيۡبَ\u200cۛ"},
            "2:2:5": {"word_index": 42, "location": "2:2:5", "text": "فِيهِ\u200cۛ"},
            "2:2:6": {"word_index": 43, "location": "2:2:6", "text": "هُ<rule class=idgham_wo_ghunnah>دًى</rule>"},
            "2:2:7": {"word_index": 44, "location": "2:2:7", "text": "<rule class=idgham_wo_ghunnah>ل</rule>ِّلۡمُتَّق<rule class=madda_permissible>ِي</rule>نَ"},
            "37:130:3": {"word_index": 60000, "location": "37:130:3", "text": "إِلۡ"},
            "37:130:4": {"word_index": 60001, "location": "37:130:4", "text": "يَاس<rule class=madda_permissible>ِي</rule>نَ"}
        }"#;
    let engine = TajweedEngine::from_qpc_json_str(qpc_json).expect("parse QPC sample");
    let cfg = TajweedConfig::for_theme(false);

    let v1_1 = VerseKey { surah: 1, ayah: 1 };
    assert!(engine.analyze_word(v1_1, 1, "بِسْمِ", &cfg).is_empty());
    let w1_2 = engine.analyze_word(v1_1, 2, "ٱللَّهِ", &cfg);
    assert!(w1_2.iter().any(|s| s.rule == TajweedRule::HamzatWasl));
    let w1_3 = engine.analyze_word(v1_1, 3, "ٱلرَّحْمَـٰنِ", &cfg);
    assert!(w1_3.iter().any(|s| s.rule == TajweedRule::HamzatWasl));
    assert!(w1_3.iter().any(|s| s.rule == TajweedRule::LamShamsiyyah));
    assert!(w1_3.iter().any(|s| s.rule == TajweedRule::MaddNormal));
    let w1_4 = engine.analyze_word(v1_1, 4, "ٱلرَّحِيمِ", &cfg);
    assert!(w1_4.iter().any(|s| s.rule == TajweedRule::HamzatWasl));
    assert!(w1_4.iter().any(|s| s.rule == TajweedRule::LamShamsiyyah));
    assert!(w1_4.iter().any(|s| s.rule == TajweedRule::MaddPermissible));

    let v2_2 = VerseKey { surah: 2, ayah: 2 };
    // Word 3 (`لَا`) MUST emit zero spans (no bogus madda_normal from pos 1).
    assert!(engine.analyze_word(v2_2, 3, "لَا", &cfg).is_empty());
    // Word 6 (`هُدًۭى` with WBW U+06ED and `هُدࣰى` with DK U+08F0) must color entire `د..ى`.
    let w2_6_wbw = engine.analyze_word(v2_2, 6, "هُدًۭى", &cfg);
    assert_eq!(w2_6_wbw.len(), 1);
    assert_eq!(w2_6_wbw[0].rule, TajweedRule::IdghamWithoutGhunnah);
    assert_eq!((w2_6_wbw[0].start_char, w2_6_wbw[0].end_char), (2, 6));
    let w2_6_dk = engine.analyze_word(v2_2, 6, "هُدࣰى", &cfg);
    assert_eq!(w2_6_dk.len(), 1);
    assert_eq!(w2_6_dk[0].rule, TajweedRule::IdghamWithoutGhunnah);
    assert_eq!((w2_6_dk[0].start_char, w2_6_dk[0].end_char), (2, 5));

    // Full verse text with standalone waqf tokens (`ۛ`), leading Rub el-Hizb (`۞`), and NBSP
    // (`\u{00A0}`) must not shift QPC word positions and must preserve exact char/byte slices.
    let verse_2_2 = "۞  ذَٰلِكَ ٱلْكِتَـٰبُ لَا رَيْبَ ۛ فِيهِ ۛ هُدًۭى لِّلْمُتَّقِينَ\u{00A0}٢";
    let verse_spans = engine.analyze_verse_text(v2_2, verse_2_2, &cfg);
    let chars: Vec<char> = verse_2_2.chars().collect();
    for sp in &verse_spans {
        assert!(verse_2_2.is_char_boundary(sp.start_byte));
        assert!(verse_2_2.is_char_boundary(sp.end_byte));
        let slice_by_char: String = chars[sp.start_char..sp.end_char].iter().collect();
        assert_eq!(&verse_2_2[sp.start_byte..sp.end_byte], slice_by_char);
    }
    let huda_spans: Vec<&TajweedSpan> = verse_spans
        .iter()
        .filter(|s| {
            s.rule == TajweedRule::IdghamWithoutGhunnah
                && &verse_2_2[s.start_byte..s.end_byte] == "دًۭى"
        })
        .collect();
    assert_eq!(
        huda_spans.len(),
        1,
        "standalone waqf marks must not shift word 6 (هُدًۭى) QPC alignment"
    );
    assert!(
        verse_spans
            .iter()
            .any(|s| s.rule == TajweedRule::MaddPermissible
                && &verse_2_2[s.start_byte..s.end_byte] == "ي"),
        "word 7 (لِّلْمُتَّقِينَ) must retain madda_permissible after waqf marks"
    );

    // Multi-token DK slot (`37:130:3` = `إِلْ يَاسِينَ`) spans both QPC positions [3, 4].
    let v37_130 = VerseKey {
        surah: 37,
        ayah: 130,
    };
    let ilyasin = engine.analyze_word(v37_130, 3, "إِلْ يَاسِينَ", &cfg);
    assert!(
        ilyasin
            .iter()
            .any(|s| s.rule == TajweedRule::MaddPermissible),
        "space inside 37:130 slot 3 must not desync QPC alignment for يَاسِينَ"
    );
}

#[test]
fn compound_word_verses_and_37_130_qpc_alignment() {
    let qpc_json = r#"{
            "2:181:1": {"word_index": 3474, "location": "2:181:1", "text": "فَم<rule class=iqlab>َنۢ</rule>"},
            "2:181:2": {"word_index": 3475, "location": "2:181:2", "text": "<rule class=iqlab>ب</rule>َدَّلَهُ<rule class=madda_normal>ۥ</rule>"},
            "2:181:3": {"word_index": 3476, "location": "2:181:3", "text": "بَعۡدَ"},
            "2:181:4": {"word_index": 3477, "location": "2:181:4", "text": "مَا"},
            "2:181:5": {"word_index": 3478, "location": "2:181:5", "text": "سَمِعَهُ<rule class=madda_normal>ۥ</rule>"},
            "2:181:6": {"word_index": 3479, "location": "2:181:6", "text": "فَإِ<rule class=ghunnah>نّ</rule>َم<rule class=madda_obligatory_monfasel>َآ</rule>"},
            "2:181:7": {"word_index": 3480, "location": "2:181:7", "text": "إِثۡمُهُ<rule class=madda_normal>ۥ</rule>"},
            "2:181:8": {"word_index": 3481, "location": "2:181:8", "text": "عَلَى"},
            "2:181:9": {"word_index": 3482, "location": "2:181:9", "text": "<rule class=ham_wasl>ٱ</rule>لَّذِينَ"},
            "2:181:10": {"word_index": 3483, "location": "2:181:10", "text": "يُبَدِّلُونَهُ<rule class=madda_obligatory_monfasel>ۥٓ\u200cۚ</rule>"},
            "2:181:11": {"word_index": 3484, "location": "2:181:11", "text": "إِ<rule class=ghunnah>نّ</rule>َ"},
            "2:181:12": {"word_index": 3485, "location": "2:181:12", "text": "<rule class=ham_wasl>ٱ</rule>للَّهَ"},
            "2:181:13": {"word_index": 3486, "location": "2:181:13", "text": "سَمِيعٌ"},
            "2:181:14": {"word_index": 3487, "location": "2:181:14", "text": "عَل<rule class=madda_permissible>ِي</rule>مٌ"},
            "2:181:15": {"word_index": 3488, "location": "2:181:15", "text": "١٨١"},

            "8:6:1": {"word_index": 23777, "location": "8:6:1", "text": "يُجَ<rule class=madda_normal>ـٰ</rule>دِلُونَكَ"},
            "8:6:2": {"word_index": 23778, "location": "8:6:2", "text": "فِى"},
            "8:6:3": {"word_index": 23779, "location": "8:6:3", "text": "<rule class=ham_wasl>ٱ</rule>لۡحَقِّ"},
            "8:6:4": {"word_index": 23780, "location": "8:6:4", "text": "بَعۡدَ"},
            "8:6:5": {"word_index": 23781, "location": "8:6:5", "text": "مَا"},
            "8:6:6": {"word_index": 23782, "location": "8:6:6", "text": "تَبَيَّنَ"},
            "8:6:7": {"word_index": 23783, "location": "8:6:7", "text": "كَأَ<rule class=ghunnah>نّ</rule>َمَا"},
            "8:6:8": {"word_index": 23784, "location": "8:6:8", "text": "يُسَاقُونَ"},
            "8:6:9": {"word_index": 23785, "location": "8:6:9", "text": "إِلَى"},
            "8:6:10": {"word_index": 23786, "location": "8:6:10", "text": "<rule class=ham_wasl>ٱ</rule>لۡمَوۡتِ"},
            "8:6:11": {"word_index": 23787, "location": "8:6:11", "text": "وَهُمۡ"},
            "8:6:12": {"word_index": 23788, "location": "8:6:12", "text": "يَ<rule class=ikhafa>نظ</rule>ُر<rule class=madda_permissible>ُو</rule>نَ"},
            "8:6:13": {"word_index": 23789, "location": "8:6:13", "text": "٦"},

            "13:37:1": {"word_index": 34294, "location": "13:37:1", "text": "وَكَذ<rule class=madda_normal><rule class=custom-alef-maksora>ٰ</rule></rule>لِكَ"},
            "13:37:2": {"word_index": 34295, "location": "13:37:2", "text": "أَ<rule class=ikhafa>نز</rule>َلۡنَ<rule class=madda_normal>ـٰ</rule>هُ"},
            "13:37:3": {"word_index": 34296, "location": "13:37:3", "text": "حُكۡمًا"},
            "13:37:4": {"word_index": 34297, "location": "13:37:4", "text": "عَرَبِي<rule class=idgham_ghunnah>ًّا\u200cۚ</rule>"},
            "13:37:5": {"word_index": 34298, "location": "13:37:5", "text": "<rule class=idgham_ghunnah>و</rule>َلَئِنِ"},
            "13:37:6": {"word_index": 34299, "location": "13:37:6", "text": "<rule class=ham_wasl>ٱ</rule>تَّبَعۡتَ"},
            "13:37:7": {"word_index": 34300, "location": "13:37:7", "text": "أَهۡو<rule class=madda_obligatory_mottasel>َا</rule>ٓءَه<rule class=ikhafa_shafawi>ُم</rule>"},
            "13:37:8": {"word_index": 34301, "location": "13:37:8", "text": "<rule class=\"ikhafa_shafawi\" data-bs-original-title=\"\" title=\"\">ب</rule>َعۡدَ"},
            "13:37:9": {"word_index": 34302, "location": "13:37:9", "text": "مَا"},
            "13:37:10": {"word_index": 34303, "location": "13:37:10", "text": "ج<rule class=madda_obligatory_mottasel>َا</rule>ٓءَكَ"},
            "13:37:11": {"word_index": 34304, "location": "13:37:11", "text": "مِنَ"},
            "13:37:12": {"word_index": 34305, "location": "13:37:12", "text": "<rule class=ham_wasl>ٱ</rule>لۡعِلۡمِ"},
            "13:37:13": {"word_index": 34306, "location": "13:37:13", "text": "مَا"},
            "13:37:14": {"word_index": 34307, "location": "13:37:14", "text": "لَكَ"},
            "13:37:15": {"word_index": 34308, "location": "13:37:15", "text": "مِنَ"},
            "13:37:16": {"word_index": 34309, "location": "13:37:16", "text": "<rule class=ham_wasl>ٱ</rule>للَّهِ"},
            "13:37:17": {"word_index": 34310, "location": "13:37:17", "text": "م<rule class=idgham_ghunnah>ِن</rule>"},
            "13:37:18": {"word_index": 34311, "location": "13:37:18", "text": "<rule class=idgham_ghunnah>و</rule>َلِ<rule class=idgham_ghunnah>ىٍّ</rule>"},
            "13:37:19": {"word_index": 34312, "location": "13:37:19", "text": "<rule class=idgham_ghunnah>و</rule>َلَا"},
            "13:37:20": {"word_index": 34313, "location": "13:37:20", "text": "و<rule class=madda_permissible>َا</rule><rule class=qalaqah>ق</rule>ٍ"},
            "13:37:21": {"word_index": 34314, "location": "13:37:21", "text": "٣٧"},

            "37:130:1": {"word_index": 61956, "location": "37:130:1", "text": "سَلَ<rule class=madda_normal>ـٰ</rule>مٌ"},
            "37:130:2": {"word_index": 61957, "location": "37:130:2", "text": "عَلَ<rule class=madda_obligatory_monfasel>ىٰٓ</rule>"},
            "37:130:3": {"word_index": 61958, "location": "37:130:3", "text": "إِلۡ"},
            "37:130:4": {"word_index": 61959, "location": "37:130:4", "text": "يَاس<rule class=madda_permissible>ِي</rule>نَ"}
        }"#;
    let engine = TajweedEngine::from_qpc_json_str(qpc_json).expect("parse QPC sample");
    let cfg = TajweedConfig::for_theme(false);
    let assert_valid_slices = |text: &str, spans: &[TajweedSpan]| {
        let chars: Vec<char> = text.chars().collect();
        for sp in spans {
            assert!(text.is_char_boundary(sp.start_byte));
            assert!(text.is_char_boundary(sp.end_byte));
            let slice_by_char: String = chars[sp.start_char..sp.end_char].iter().collect();
            assert_eq!(&text[sp.start_byte..sp.end_byte], slice_by_char);
        }
    };

    // 1. 2:181 — WBW compound pos 3 (`بَعْدَ مَا` -> DK [3, 4]) and shifted pos 4..13 -> DK 5..14
    let v2_181 = VerseKey {
        surah: 2,
        ayah: 181,
    };
    let w2_181_3 =
        engine.analyze_word_positions(v2_181, &qul_to_dk_positions(v2_181, 3), "بَعْدَ مَا", &cfg);
    assert!(
        w2_181_3.is_empty(),
        "2:181 QUL pos 3 بَعْدَ مَا has 0 QPC Tajweed rules"
    );
    let w2_181_4 =
        engine.analyze_word_positions(v2_181, &qul_to_dk_positions(v2_181, 4), "سَمِعَهُۥ", &cfg);
    assert!(
        w2_181_4.iter().any(|s| s.rule == TajweedRule::MaddNormal),
        "2:181 QUL pos 4 سَمِعَهُۥ (DK 5) must emit MaddNormal, got {w2_181_4:?}"
    );
    let w2_181_5 =
        engine.analyze_word_positions(v2_181, &qul_to_dk_positions(v2_181, 5), "فَإِنَّمَآ", &cfg);
    assert!(w2_181_5.iter().any(|s| s.rule == TajweedRule::Ghunnah));
    assert!(
        w2_181_5
            .iter()
            .any(|s| s.rule == TajweedRule::MaddObligatoryMunfasil)
    );
    let w2_181_13 =
        engine.analyze_word_positions(v2_181, &qul_to_dk_positions(v2_181, 13), "عَلِيمٌۭ", &cfg);
    assert!(
        w2_181_13
            .iter()
            .any(|s| s.rule == TajweedRule::MaddPermissible),
        "2:181 QUL pos 13 عَلِيمٌۭ (DK 14) must emit MaddPermissible, got {w2_181_13:?}"
    );

    // 2. 8:6 — WBW compound pos 4 (`بَعْدَ مَا` -> DK [4, 5]) and shifted pos 5..11 -> DK 6..12
    let v8_6 = VerseKey { surah: 8, ayah: 6 };
    assert!(
        engine
            .analyze_word_positions(v8_6, &qul_to_dk_positions(v8_6, 4), "بَعْدَ مَا", &cfg)
            .is_empty()
    );
    let w8_6_6 = engine.analyze_word_positions(v8_6, &qul_to_dk_positions(v8_6, 6), "كَأَنَّمَا", &cfg);
    assert!(
        w8_6_6.iter().any(|s| s.rule == TajweedRule::Ghunnah),
        "8:6 QUL pos 6 كَأَنَّمَا (DK 7) must emit Ghunnah, got {w8_6_6:?}"
    );
    let w8_6_11 =
        engine.analyze_word_positions(v8_6, &qul_to_dk_positions(v8_6, 11), "يَنظُرُونَ", &cfg);
    assert!(
        w8_6_11.iter().any(|s| s.rule == TajweedRule::Ikhfa),
        "8:6 QUL pos 11 يَنظُرُونَ (DK 12) must emit Ikhfa, got {w8_6_11:?}"
    );
    assert!(
        w8_6_11
            .iter()
            .any(|s| s.rule == TajweedRule::MaddPermissible),
        "8:6 QUL pos 11 يَنظُرُونَ (DK 12) must emit MaddPermissible, got {w8_6_11:?}"
    );

    // 3. 13:37 — WBW compound pos 8 (`بَعْدَ مَا` -> DK [8, 9]) carries IkhfaShafawi on `ب`,
    //    and shifted pos 9..19 -> DK 10..20.
    let v13_37 = VerseKey {
        surah: 13,
        ayah: 37,
    };
    let w13_37_8_text = "بَعْدَ مَا";
    let w13_37_8 =
        engine.analyze_word_positions(v13_37, &qul_to_dk_positions(v13_37, 8), w13_37_8_text, &cfg);
    assert_valid_slices(w13_37_8_text, &w13_37_8);
    assert!(
        w13_37_8.iter().any(|s| {
            s.rule == TajweedRule::IkhfaShafawi && &w13_37_8_text[s.start_byte..s.end_byte] == "ب"
        }),
        "13:37 QUL pos 8 بَعْدَ مَا (DK [8,9]) must emit IkhfaShafawi on ب, got {w13_37_8:?}"
    );
    let w13_37_9 =
        engine.analyze_word_positions(v13_37, &qul_to_dk_positions(v13_37, 9), "جَآءَكَ", &cfg);
    assert!(
        w13_37_9
            .iter()
            .any(|s| s.rule == TajweedRule::MaddObligatoryMuttasil),
        "13:37 QUL pos 9 جَآءَكَ (DK 10) must emit MaddObligatoryMuttasil, got {w13_37_9:?}"
    );
    let w13_37_19 =
        engine.analyze_word_positions(v13_37, &qul_to_dk_positions(v13_37, 19), "وَاقٍۢ", &cfg);
    assert!(
        w13_37_19
            .iter()
            .any(|s| s.rule == TajweedRule::MaddPermissible),
        "13:37 QUL pos 19 وَاقٍۢ (DK 20) must emit MaddPermissible, got {w13_37_19:?}"
    );

    // 4. 37:130 `analyze_verse_text` — BOTH 4-token (`إِلْ يَاسِينَ`) and unsplit 3-token
    //    (`إِلْيَاسِينَ`) forms must align via QPC (`ِي` MaddPermissible, NOT algorithmic `ي`).
    let v37_130 = VerseKey {
        surah: 37,
        ayah: 130,
    };
    let verse_37_130_spaced = "سَلَٰمٌ عَلَىٰٓ إِلْ يَاسِينَ ۝١٣٠";
    let spans_spaced = engine.analyze_verse_text(v37_130, verse_37_130_spaced, &cfg);
    assert_valid_slices(verse_37_130_spaced, &spans_spaced);
    assert!(
        spans_spaced
            .iter()
            .any(|s| s.rule == TajweedRule::MaddNormal),
        "37:130 spaced must emit MaddNormal on سَلَٰمٌ"
    );
    assert!(
        spans_spaced
            .iter()
            .any(|s| s.rule == TajweedRule::MaddObligatoryMunfasil),
        "37:130 spaced must emit MaddObligatoryMunfasil on عَلَىٰٓ"
    );
    assert!(
        spans_spaced.iter().any(|s| {
            s.rule == TajweedRule::MaddPermissible
                && &verse_37_130_spaced[s.start_byte..s.end_byte] == "ِي"
        }),
        "37:130 spaced must QPC-align يَاسِينَ as ِي (not algorithmic fallback), got {spans_spaced:?}"
    );

    let verse_37_130_unsplit = "سَلَٰمٌ عَلَىٰٓ إِلْيَاسِينَ ۝١٣٠";
    let spans_unsplit = engine.analyze_verse_text(v37_130, verse_37_130_unsplit, &cfg);
    assert_valid_slices(verse_37_130_unsplit, &spans_unsplit);
    assert!(
        spans_unsplit
            .iter()
            .any(|s| s.rule == TajweedRule::MaddNormal),
        "37:130 unsplit must emit MaddNormal on سَلَٰمٌ"
    );
    assert!(
        spans_unsplit
            .iter()
            .any(|s| s.rule == TajweedRule::MaddObligatoryMunfasil),
        "37:130 unsplit must emit MaddObligatoryMunfasil on عَلَىٰٓ"
    );
    assert!(
        spans_unsplit.iter().any(|s| {
            s.rule == TajweedRule::MaddPermissible
                && &verse_37_130_unsplit[s.start_byte..s.end_byte] == "ِي"
        }),
        "37:130 unsplit must map token 3 via dk_to_qpc_tajweed_positions [3,4] to emit ِي, got {spans_unsplit:?}"
    );
}

// @ai-start
fn rules_by_char(text: &str, spans: &[TajweedSpan]) -> Vec<Option<TajweedRule>> {
    let mut rules = vec![None; text.chars().count()];
    for span in spans {
        rules[span.start_char..span.end_char].fill(Some(span.rule));
    }
    rules
}

#[test]
fn iqlab_meem_after_heavy_letter_keeps_its_color() {
    let cfg = TajweedConfig::default();

    // 2:19:18, 2:176:13 (short vowel + small meem)
    for (vowel, meem) in [('\u{064F}', '\u{06E2}'), ('\u{0650}', '\u{06ED}')] {
        let text = format!("\u{0642}{vowel}{meem}");
        let segments = parse_qpc_tajweed_markup(&format!("<rule class=iqlab>{text}</rule>"));
        assert_eq!(
            rules_by_char(&text, &align_word_tajweed(&text, &segments, &cfg)),
            [
                Some(TajweedRule::Tafkhim),
                Some(TajweedRule::Tafkhim),
                Some(TajweedRule::Iqlab)
            ],
        );
    }

    // The open-tanween mark of the word-by-word text keeps the letter's colour.
    let open = "\u{0642}\u{064C}\u{06ED}";
    let segments = parse_qpc_tajweed_markup("\u{0642}\u{064C}");
    assert_eq!(
        rules_by_char(open, &align_word_tajweed(open, &segments, &cfg)),
        [Some(TajweedRule::Tafkhim); 3],
    );
}

#[test]
fn iqlab_tanween_of_word_by_word_text_aligns_with_qpc_short_vowel() {
    let cfg = TajweedConfig::default();
    for (tanween, vowel, meem) in [
        ('\u{064B}', '\u{064E}', '\u{06E2}'),
        ('\u{064C}', '\u{064F}', '\u{06E2}'),
        ('\u{064D}', '\u{0650}', '\u{06ED}'),
    ] {
        let text = format!("\u{0645}{tanween}{meem}");
        let segments =
            parse_qpc_tajweed_markup(&format!("<rule class=iqlab>\u{0645}{vowel}{meem}</rule>"));
        assert_eq!(
            rules_by_char(&text, &align_word_tajweed(&text, &segments, &cfg)),
            [Some(TajweedRule::Iqlab); 3],
            "{text}"
        );
    }
}

#[test]
fn analyzer_separates_open_tanween_from_iqlab_meem() {
    let cfg = TajweedConfig::default();

    // 2:2:6-7: fathatan + U+06ED before lam is idgham without ghunnah.
    let open = "\u{0647}\u{064F}\u{062F}\u{064B}\u{06ED}\u{0649} \u{0644}\u{0651}\u{0650}\u{0644}\u{0652}\u{0645}\u{064F}\u{062A}\u{0651}\u{064E}\u{0642}\u{0650}\u{064A}\u{0646}\u{064E}";
    let rules = rules_by_char(open, &analyze_text_tajweed(open, &cfg));
    assert_eq!(rules[2..6], [Some(TajweedRule::IdghamWithoutGhunnah); 4]);
    assert!(!rules.contains(&Some(TajweedRule::Iqlab)));

    // Kasratan + U+06E2 with nothing after it carries no nun rule.
    let final_open = "\u{0644}\u{064D}\u{06E2}";
    assert!(analyze_text_tajweed(final_open, &cfg).is_empty());

    // The opposite pairings, and short vowel + meem, remain iqlab.
    for marks in [
        "\u{064D}\u{06ED}",
        "\u{064B}\u{06E2}",
        "\u{064C}\u{06E2}",
        "\u{064F}\u{06E2}",
    ] {
        let text = format!("\u{0629}{marks} \u{0628}\u{0650}");
        let rules = rules_by_char(&text, &analyze_text_tajweed(&text, &cfg));
        assert_eq!(rules[..3], [Some(TajweedRule::Iqlab); 3], "{text}");
    }
}

#[test]
fn page_basmala_line_has_no_tajweed_spans() {
    let line = MushafLine {
        page_number: 50,
        line_number: 1,
        line_type: MushafLineType::Basmallah,
        is_centered: true,
        surah_number: Some(3),
        first_word_id: None,
        last_word_id: None,
        words: Vec::new(),
    };
    let cfg = TajweedConfig::default();
    let qpc = TajweedEngine::from_qpc_json_str(
        r#"{"1:1:1": {"word_index": 1, "location": "1:1:1", "text": "<rule class=ham_wasl>ٱ</rule>للَّهِ"}}"#,
    )
    .expect("parse QPC JSON");
    assert!(qpc.analyze_line(&line, &cfg).is_empty());
    assert!(
        TajweedEngine::new_algorithmic()
            .analyze_line(&line, &cfg)
            .is_empty()
    );
}
// @ai-end
