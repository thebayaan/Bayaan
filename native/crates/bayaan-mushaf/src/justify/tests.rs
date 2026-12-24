//! Unit tests for the `justify` module.

use std::collections::HashMap;

use bayaan_models::{
    MushafLine, MushafLineType, MushafScript, MushafWord, PageLayout, RewayahId, VerseKey,
};

use super::*;

fn make_word(
    id: u32,
    verse_key: VerseKey,
    pos: u16,
    text: &str,
    is_ayah_end: bool,
    page_number: u16,
    line_number: u8,
) -> MushafWord {
    MushafWord {
        id,
        location: format!("{}:{}:{pos}", verse_key.surah, verse_key.ayah),
        verse_key,
        position: pos,
        text: text.to_owned(),
        is_ayah_end,
        page_number,
        line_number,
    }
}

fn make_fatiha_page() -> PageLayout {
    PageLayout {
        page_number: 1,
        script: MushafScript::Madani1421,
        rewayah: RewayahId::Hafs,
        juz_number: Some(1),
        hizb_number: Some(1),
        lines: vec![
            MushafLine {
                page_number: 1,
                line_number: 1,
                line_type: MushafLineType::SurahName,
                is_centered: true,
                surah_number: Some(1),
                first_word_id: None,
                last_word_id: None,
                words: Vec::new(),
            },
            MushafLine {
                page_number: 1,
                line_number: 2,
                line_type: MushafLineType::Ayah,
                is_centered: true,
                surah_number: None,
                first_word_id: Some(1),
                last_word_id: Some(5),
                words: vec![
                    make_word(1, VerseKey { surah: 1, ayah: 1 }, 1, "بِسْمِ", false, 1, 2),
                    make_word(2, VerseKey { surah: 1, ayah: 1 }, 2, "ٱللَّهِ", false, 1, 2),
                    make_word(3, VerseKey { surah: 1, ayah: 1 }, 3, "ٱلرَّحْمَٰنِ", false, 1, 2),
                    make_word(4, VerseKey { surah: 1, ayah: 1 }, 4, "ٱلرَّحِيمِ", false, 1, 2),
                    make_word(5, VerseKey { surah: 1, ayah: 1 }, 5, "۝١", true, 1, 2),
                ],
            },
            MushafLine {
                page_number: 1,
                line_number: 3,
                line_type: MushafLineType::Ayah,
                is_centered: true,
                surah_number: None,
                first_word_id: Some(6),
                last_word_id: Some(10),
                words: vec![
                    make_word(6, VerseKey { surah: 1, ayah: 2 }, 1, "ٱلْحَمْدُ", false, 1, 3),
                    make_word(7, VerseKey { surah: 1, ayah: 2 }, 2, "لِلَّهِ", false, 1, 3),
                    make_word(8, VerseKey { surah: 1, ayah: 2 }, 3, "رَبِّ", false, 1, 3),
                    make_word(9, VerseKey { surah: 1, ayah: 2 }, 4, "ٱلْعَٰلَمِينَ", false, 1, 3),
                    make_word(10, VerseKey { surah: 1, ayah: 2 }, 5, "۝٢", true, 1, 3),
                ],
            },
        ],
    }
}

fn make_full_15_line_page() -> PageLayout {
    let mut lines = Vec::new();
    let mut word_id = 100u32;
    for ln in 1..=15u8 {
        let mut words = Vec::new();
        // Spread verse 2:10 across lines 1 & 2 to test multi-line verse geometry
        for pos in 1..=7u16 {
            let ayah = if ln <= 2 { 10 } else { u16::from(ln) + 10 };
            let is_end = pos == 7 && ln != 1;
            words.push(make_word(
                word_id,
                VerseKey { surah: 2, ayah },
                pos,
                if is_end {
                    "۝"
                } else {
                    "يُؤْمِنُونَ"
                },
                is_end,
                3,
                ln,
            ));
            word_id += 1;
        }
        lines.push(MushafLine {
            page_number: 3,
            line_number: ln,
            line_type: MushafLineType::Ayah,
            is_centered: false,
            surah_number: None,
            first_word_id: words.first().map(|w| w.id),
            last_word_id: words.last().map(|w| w.id),
            words,
        });
    }
    PageLayout {
        page_number: 3,
        script: MushafScript::Madani1421,
        rewayah: RewayahId::Hafs,
        juz_number: Some(1),
        hizb_number: Some(1),
        lines,
    }
}

#[test]
fn centered_opening_page_lays_out_rtl_symmetrically() {
    let page = make_fatiha_page();
    let metrics = PageMetrics::for_viewport(390.0, 844.0);
    let geom = layout_page_geometry(&page, 390.0, 844.0, &metrics).expect("layout page 1");

    assert_eq!(geom.lines.len(), 3);
    assert_eq!(geom.lines[0].alignment, LineAlignment::CenteredRtl);
    assert_eq!(geom.lines[1].alignment, LineAlignment::CenteredRtl);

    // Opening frame is vertically centered inside content_rect.
    assert!(geom.lines[0].rect.y > geom.content_rect.y);
    assert!(geom.lines[2].rect.bottom() < geom.content_rect.bottom());

    // Centered line content is horizontally centered inside the viewport.
    let l1 = &geom.lines[1];
    let center_diff = (l1.content_rect.center_x() - geom.content_rect.center_x()).abs();
    assert!(
        center_diff < 0.01,
        "expected centered line, diff={center_diff}"
    );

    // RTL ordering: word 0 is rightmost, word 4 is leftmost, strictly non-overlapping.
    for pair in l1.words.windows(2) {
        assert!(
            pair[0].rect.x > pair[1].rect.right(),
            "expected RTL descending x without overlap"
        );
    }
}

#[test]
fn full_15_line_page_justifies_edge_to_edge_and_computes_multiline_verse_rects() {
    let page = make_full_15_line_page();
    let metrics = PageMetrics::for_viewport(420.0, 900.0);
    let geom = layout_page_geometry(&page, 420.0, 900.0, &metrics).expect("layout 15-line page");

    assert_eq!(geom.lines.len(), 15);
    for line in &geom.lines {
        assert_eq!(line.alignment, LineAlignment::JustifiedRtl);
        let first = line.words.first().expect("rightmost word");
        let last = line.words.last().expect("leftmost word");
        assert!(
            (first.rect.right() - geom.content_rect.right()).abs() < 0.5,
            "rightmost word should align flush right"
        );
        assert!(
            (last.rect.x - geom.content_rect.x).abs() < 0.5,
            "leftmost word should align flush left"
        );
        // Normalized coordinates stay strictly within [0.0, 1.0].
        for w in &line.words {
            assert!(w.normalized.x >= 0.0 && w.normalized.right() <= 1.0001);
            assert!(w.normalized.y >= 0.0 && w.normalized.bottom() <= 1.0001);
        }
    }

    // Verse 2:10 spans lines 1 and 2 -> 2 line highlight rects, unioned bounding box.
    let v_2_10 = geom
        .verse_geometry(VerseKey { surah: 2, ayah: 10 })
        .expect("verse 2:10 geometry");
    assert_eq!(v_2_10.line_rects.len(), 2);
    assert_eq!(v_2_10.line_rects[0].line_number, 1);
    assert_eq!(v_2_10.line_rects[1].line_number, 2);
    assert!(v_2_10.bounding_rect.bottom() > v_2_10.line_rects[0].rect.bottom());
}

#[test]
fn hit_test_matches_every_word_and_rejects_gaps_and_out_of_bounds() {
    let page = make_full_15_line_page();
    let metrics = PageMetrics::for_viewport(420.0, 900.0);
    let geom = layout_page_geometry(&page, 420.0, 900.0, &metrics).expect("layout page");

    // Every single word's center must hit itself via O(log n) binary search.
    for line in &geom.lines {
        for word in &line.words {
            let hit = hit_test(&geom, word.rect.center_x(), word.rect.center_y())
                .expect("center of word must hit");
            assert_eq!(hit.word_id, word.word_id);
            assert_eq!(hit.verse_key, word.verse_key);
            assert_eq!(hit.position, word.position);
            assert_eq!(hit.line_number, word.line_number);
        }
        // Midpoint of inter-word gap must miss exact hit_test, but succeed on hit_test_nearest.
        if line.words.len() >= 2 {
            let gap_x = (line.words[1].rect.right() + line.words[0].rect.x) * 0.5;
            let y = line.words[0].rect.center_y();
            if line.words[0].rect.x - line.words[1].rect.right() > 1.0 {
                assert!(hit_test(&geom, gap_x, y).is_none());
                let nearest = hit_test_nearest(&geom, gap_x, y, 30.0)
                    .expect("nearest should resolve gap tap");
                assert!(
                    nearest.word_id == line.words[0].word_id
                        || nearest.word_id == line.words[1].word_id
                );
            }
        }
    }

    // Out-of-bounds and non-finite coordinates return None cleanly (never panic).
    assert!(hit_test(&geom, -10.0, 50.0).is_none());
    assert!(hit_test(&geom, 9999.0, 50.0).is_none());
    assert!(hit_test(&geom, f32::NAN, 50.0).is_none());
    assert!(hit_test(&geom, 50.0, f32::INFINITY).is_none());
}

#[test]
fn crowded_line_compresses_cleanly_without_overflow_or_overlap() {
    let mut words = Vec::new();
    for i in 1..=20u16 {
        words.push(make_word(
            u32::from(i),
            VerseKey {
                surah: 2,
                ayah: 282,
            },
            i,
            "فَسَيَكْفِيكَهُمُ",
            i == 20,
            48,
            1,
        ));
    }
    let page = PageLayout {
        page_number: 48,
        script: MushafScript::Madani1421,
        rewayah: RewayahId::Hafs,
        juz_number: Some(3),
        hizb_number: Some(5),
        lines: vec![MushafLine {
            page_number: 48,
            line_number: 1,
            line_type: MushafLineType::Ayah,
            is_centered: false,
            surah_number: None,
            first_word_id: Some(1),
            last_word_id: Some(20),
            words,
        }],
    };

    let metrics = PageMetrics::for_viewport(320.0, 568.0);
    let geom = layout_page_geometry(&page, 320.0, 568.0, &metrics).expect("crowded layout");
    let line = &geom.lines[0];
    assert_eq!(line.words.len(), 20);
    for w in &line.words {
        assert!(w.rect.width > 0.0);
        assert!(w.rect.x >= geom.content_rect.x - 0.5);
        assert!(w.rect.right() <= geom.content_rect.right() + 0.5);
    }
    for pair in line.words.windows(2) {
        assert!(pair[0].rect.x >= pair[1].rect.right() - 0.01);
    }
}

#[test]
fn invalid_viewports_return_error() {
    let page = make_fatiha_page();
    let metrics = PageMetrics::default();
    assert!(layout_page_geometry(&page, 0.0, 800.0, &metrics).is_err());
    assert!(layout_page_geometry(&page, 400.0, -1.0, &metrics).is_err());
    assert!(layout_page_geometry(&page, f32::NAN, 800.0, &metrics).is_err());
}

#[test]
fn custom_shaper_widths_single_word_line_and_multiple_verses_per_line() {
    let page = PageLayout {
        page_number: 604,
        script: MushafScript::Madani1421,
        rewayah: RewayahId::Hafs,
        juz_number: Some(30),
        hizb_number: Some(60),
        lines: vec![
            MushafLine {
                page_number: 604,
                line_number: 1,
                line_type: MushafLineType::SurahName,
                is_centered: true,
                surah_number: Some(112),
                first_word_id: None,
                last_word_id: None,
                words: Vec::new(),
            },
            MushafLine {
                page_number: 604,
                line_number: 2,
                line_type: MushafLineType::Basmallah,
                is_centered: true,
                surah_number: Some(112),
                first_word_id: None,
                last_word_id: None,
                words: Vec::new(),
            },
            MushafLine {
                page_number: 604,
                line_number: 3,
                line_type: MushafLineType::Ayah,
                is_centered: false,
                surah_number: None,
                first_word_id: Some(1),
                last_word_id: Some(4),
                words: vec![
                    make_word(
                        1,
                        VerseKey {
                            surah: 112,
                            ayah: 1,
                        },
                        1,
                        "قُلْ",
                        false,
                        604,
                        3,
                    ),
                    make_word(
                        2,
                        VerseKey {
                            surah: 112,
                            ayah: 1,
                        },
                        2,
                        "۝١",
                        true,
                        604,
                        3,
                    ),
                    make_word(
                        3,
                        VerseKey {
                            surah: 112,
                            ayah: 2,
                        },
                        1,
                        "ٱللَّهُ",
                        false,
                        604,
                        3,
                    ),
                    make_word(
                        4,
                        VerseKey {
                            surah: 112,
                            ayah: 2,
                        },
                        2,
                        "۝٢",
                        true,
                        604,
                        3,
                    ),
                ],
            },
            MushafLine {
                page_number: 604,
                line_number: 4,
                line_type: MushafLineType::Ayah,
                is_centered: false,
                surah_number: None,
                first_word_id: Some(5),
                last_word_id: Some(5),
                words: vec![make_word(
                    5,
                    VerseKey {
                        surah: 112,
                        ayah: 3,
                    },
                    1,
                    "لَمْ",
                    false,
                    604,
                    4,
                )],
            },
        ],
    };

    let mut custom = HashMap::new();
    custom.insert(1, 55.0);
    custom.insert(3, 80.0);
    let metrics = PageMetrics::default();
    let geom = layout_page_geometry_with_widths(&page, 400.0, 800.0, &metrics, Some(&custom))
        .expect("custom layout");

    assert!((geom.word_box(1).expect("word 1").rect.width - 55.0).abs() < 0.01);
    assert!((geom.word_box(3).expect("word 3").rect.width - 80.0).abs() < 0.01);
    assert_eq!(geom.lines[3].alignment, LineAlignment::RightAlignedRtl);
    assert!((geom.lines[3].words[0].rect.right() - geom.content_rect.right()).abs() < 0.01);

    // Two distinct verses sharing line 3 must have disjoint highlight rects.
    let v1 = geom
        .verse_geometry(VerseKey {
            surah: 112,
            ayah: 1,
        })
        .expect("112:1");
    let v2 = geom
        .verse_geometry(VerseKey {
            surah: 112,
            ayah: 2,
        })
        .expect("112:2");
    assert!(v1.bounding_rect.x > v2.bounding_rect.right());

    // Tapping on SurahName or Basmallah lines yields None cleanly.
    assert!(
        hit_test(
            &geom,
            geom.lines[0].rect.center_x(),
            geom.lines[0].rect.center_y()
        )
        .is_none()
    );
    assert!(
        hit_test(
            &geom,
            geom.lines[1].rect.center_x(),
            geom.lines[1].rect.center_y()
        )
        .is_none()
    );
}
