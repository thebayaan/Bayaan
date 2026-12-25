//! Tests for the Studio planner, share URLs and share text.

use super::*;

#[test]
fn studio_two_themes_exact_tokens() {
    let light = studio_card_colors(false);
    assert_eq!(light.background, 0xFFF4_F3EC);
    assert_eq!(light.background_hex, "#f4f3ec");
    assert_eq!(light.text, 0xFF06_151C);
    assert_eq!(light.secondary, 0xFF05_2C39);
    assert_eq!(light.divider, 0xFF05_2C39);

    let dark = studio_card_colors(true);
    assert_eq!(dark.background, 0xFF05_0B10);
    assert_eq!(dark.background_hex, "#050b10");
    assert_eq!(dark.text, 0xFFE8_E8E8);
    assert_eq!(dark.secondary, 0xFFB0_B0B0);
    assert_eq!(dark.divider, 0xFFB0_B0B0);
}

#[test]
fn qcf_surah_codepoints_bounds_and_extremes() {
    assert_eq!(studio_qcf_surah_char(0), None);
    assert_eq!(studio_qcf_surah_char(1), char::from_u32(0xFC45));
    assert_eq!(studio_qcf_surah_char(22), char::from_u32(0xFB51));
    assert_eq!(studio_qcf_surah_char(114), char::from_u32(0xFBEB));
    assert_eq!(studio_qcf_surah_char(115), None);
}

#[test]
fn add_verse_marker_deduplicates_u06dd() {
    assert_eq!(studio_add_verse_marker("الرحيم ١"), "الرحيم \u{06DD}١");
    assert_eq!(
        studio_add_verse_marker("الرحيم \u{06DD}١"),
        "الرحيم \u{06DD}١"
    );
    assert_eq!(
        studio_add_verse_marker("الرحيم \u{06DD} ٢٥٥"),
        "الرحيم \u{06DD} ٢٥٥"
    );
    assert_eq!(studio_add_verse_marker("الرحيم"), "الرحيم");
}

#[test]
fn verse_runs_widen_only_ayah_adjacent_spaces() {
    let joined = "بِسْمِ ٱللَّهِ \u{06DD}١ ٱلْحَمْدُ";
    let runs = studio_build_verse_runs(joined, 48.0);
    let expected_spacing = 100.0 * (48.0 / 1000.0);
    let ayah_spaces: Vec<&StudioVerseTextRun> = runs.iter().filter(|r| r.is_ayah_space).collect();
    assert_eq!(ayah_spaces.len(), 2);
    for sp in ayah_spaces {
        assert_eq!(sp.text, " ");
        assert!((sp.letter_spacing - expected_spacing).abs() < 1e-5);
    }
    let reconstructed: String = runs.iter().map(|r| r.text.as_str()).collect();
    assert_eq!(reconstructed, joined);
}

#[test]
fn dynamic_height_multi_surah_basmallah_and_non_hafs_disclosure() {
    let req = StudioShareCardRequest {
        verses: vec![
            StudioVerseEntry {
                surah_number: 1,
                verse_key: "1:1".into(),
                text: "بِسْمِ ٱللَّهِ ١".into(),
                basmallah_text: Some("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ".into()),
            },
            StudioVerseEntry {
                surah_number: 2,
                verse_key: "2:1".into(),
                text: "الم ١".into(),
                basmallah_text: Some("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ".into()),
            },
            StudioVerseEntry {
                surah_number: 9,
                verse_key: "9:1".into(),
                text: "بَرَآءَةٌ ١".into(),
                basmallah_text: Some("بِسْمِ ٱللَّهِ".into()),
            },
        ],
        canvas_width: 1080.0,
        is_dark_mode: true,
        show_watermark: true,
        show_basmallah: true,
        rewayah_slug: "warsh".into(),
        rewayah_short_label: Some("Warsh".into()),
        watermark_text: "made with Bayaan".into(),
        metrics: StudioHostMetrics {
            divider_glyph_width_at_100: 1000.0,
            divider_height: 100.0,
            name_height: 40.0,
            section_basmallah_heights: vec![50.0, 50.0, 50.0],
            section_verse_heights: vec![80.0, 80.0, 80.0],
            section_verse_measures: vec![],
            rewayah_label_height: 30.0,
            watermark_text_width: 180.0,
            watermark_text_height: 28.0,
        },
    };
    let plan = plan_studio_share_card(&req);
    assert_eq!(plan.width, 1080.0);
    assert_eq!(plan.padding, 60.0);
    assert_eq!(plan.content_width, 960.0);
    assert_eq!(plan.sections.len(), 3);
    // Surahs 1 and 9 MUST exclude basmallah; Surah 2 includes it.
    assert!(plan.sections[0].basmallah.is_none());
    assert!(plan.sections[1].basmallah.is_some());
    assert!(plan.sections[2].basmallah.is_none());
    // Divider font scaled to content_width: (960 / 1000) * 100 = 96.0
    assert!((plan.sections[0].divider_font_size - 96.0).abs() < 1e-4);
    assert!((plan.sections[0].name_font_size - 38.4).abs() < 1e-4);
    // QCF name vertically centered inside divider
    assert!((plan.sections[0].name_rect.y - (plan.sections[0].divider_rect.y + 30.0)).abs() < 1e-4);
    // Non-Hafs disclosure label shown directly above watermark
    let rw = plan.rewayah_label.as_ref().expect("rewayah label");
    assert_eq!(rw.text, "Warsh");
    let wm = plan.watermark.as_ref().expect("watermark");
    let expected_path_y_offset = (STUDIO_WATERMARK_ICON_SIZE - wm.icon.height) / 2.0;
    assert!((wm.icon.y - (rw.rect.bottom() + expected_path_y_offset)).abs() < 1e-4);
    // Exact total height:
    // padding(60) + top(50)
    // + s0: div(100) + hgap(40) + v(80) + vgap(30) = 250
    // + sgap(30) + s1: div(100) + hgap(40) + basm(50) + bgap(12) + v(80) + vgap(30) = 342
    // + sgap(30) + s2: div(100) + hgap(40) + v(80) + vgap(30) = 280
    // + rw(30) + wm(28) + bottom(40) + padding(60) = 1140
    assert!((plan.total_height - 1140.0).abs() < 1e-3);
}

#[test]
fn app_wide_share_urls_and_text_citations() {
    assert_eq!(
        reciter_share_url("mishary-rashid-alafasy"),
        "https://app.thebayaan.com/reciter/mishary-rashid-alafasy"
    );
    assert_eq!(
        recitation_share_url("mishary", 18, Some("hafs"), Some(95)),
        "https://app.thebayaan.com/reciter/mishary/18?rewayah=hafs&t=95"
    );
    assert_eq!(
        recitation_share_url("mishary", 18, None, Some(0)),
        "https://app.thebayaan.com/reciter/mishary/18"
    );
    assert_eq!(
        surah_share_url(18, None),
        "https://app.thebayaan.com/quran/18"
    );
    assert_eq!(
        surah_share_url(18, Some(10)),
        "https://app.thebayaan.com/quran/18?v=10"
    );
    assert_eq!(
        verse_share_url(2, 255, false, Some("hafs")),
        "https://app.thebayaan.com/quran/2/255"
    );
    assert_eq!(
        verse_share_url(2, 255, true, Some("warsh")),
        "https://app.thebayaan.com/quran/2/255?theme=light&rewayah=warsh"
    );
    assert_eq!(
        anchor_share_url("1:7:5", false, Some("warsh")).as_deref(),
        Some("https://app.thebayaan.com/quran/1/7?rewayah=warsh&word=5")
    );
    assert_eq!(
        anchor_share_url("1:7:5", false, Some("hafs")).as_deref(),
        Some("https://app.thebayaan.com/quran/1/7")
    );
    assert_eq!(
        anchor_share_url("1:7:1", true, Some("warsh")).as_deref(),
        Some("https://app.thebayaan.com/quran/1/7?theme=light&rewayah=warsh")
    );
    assert_eq!(anchor_share_url("invalid", false, None), None);
    assert_eq!(
        mushaf_share_url(42, true),
        "https://app.thebayaan.com/mushaf/42?theme=light"
    );
    assert_eq!(
        mushaf_share_url(42, false),
        "https://app.thebayaan.com/mushaf/42"
    );
    assert_eq!(
        adhkar_share_url("morning-adhkar"),
        "https://app.thebayaan.com/adhkar/morning-adhkar"
    );
    assert_eq!(
        dhikr_share_url("morning-adhkar", "75"),
        "https://app.thebayaan.com/adhkar/morning-adhkar/75"
    );

    assert_eq!(
        infer_share_content_type("https://app.thebayaan.com/quran/2/255?rewayah=warsh"),
        ShareUrlContentType::Verse
    );
    assert_eq!(
        extract_surah_id_from_url("https://app.thebayaan.com/reciter/mishary/18?t=90"),
        Some(18)
    );
    assert_eq!(
        format_quran_text_citation("2:255", Some("hafs"), None),
        "Quran 2:255"
    );
    assert_eq!(
        format_quran_text_citation("2:255", Some("warsh"), Some("Warsh")),
        "Quran 2:255 \u{00B7} Warsh"
    );
    assert_eq!(
        format_share_as_text_message(
            &["ٱللَّهُ لَآ إِلَـٰهَ إِلَّا هُوَ".into()],
            Some("Allah — there is no deity except Him."),
            "2:255",
            Some("hafs"),
            None,
        ),
        "ٱللَّهُ لَآ إِلَـٰهَ إِلَّا هُوَ\n\nAllah — there is no deity except Him.\n\n-- Quran 2:255"
    );
    // @ai-start
    // One numbered verse per line; a verse without its own end reads on into the next.
    assert_eq!(
        format_share_as_text_message(
            &[
                "أ \u{06DD}١".into(),
                "ب".into(),
                String::new(),
                "ج \u{06DD}٢".into()
            ],
            None,
            "4:1-3",
            Some("warsh"),
            Some("Warsh"),
        ),
        "أ \u{06DD}١\nب ج \u{06DD}٢\n\n-- Quran 4:1-3 \u{00B7} Warsh"
    );
    // @ai-end
}
