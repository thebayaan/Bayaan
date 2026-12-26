//! Unit tests for this module.

use std::path::PathBuf;

use bayaan_models::RewayahId;

use super::*;
use crate::justify::{PageMetrics, layout_page_geometry};
use crate::reader::MushafReader;

fn assets_mushaf_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf")
}

#[test]
fn localized_numerals_support_all_numbering_systems() {
    assert_eq!(format_localized_number(255, NumberingSystem::Latn), "255");
    assert_eq!(format_localized_number(255, NumberingSystem::Arab), "٢٥٥");
    assert_eq!(
        format_localized_number(255, NumberingSystem::ArabExt),
        "۲۵۵"
    );
    assert_eq!(format_localized_number(255, NumberingSystem::Beng), "২৫৫");
    assert_eq!(format_localized_number(255, NumberingSystem::Deva), "२५५");
}

#[test]
fn qcf_and_v4_surah_glyph_mappings_cover_all_114_surahs() {
    assert_eq!(qcf_surah_name_char(0), None);
    assert_eq!(qcf_surah_name_char(115), None);
    assert_eq!(qcf_surah_name_char(1), Some('\u{FC45}'));
    assert_eq!(qcf_surah_name_char(22), Some('\u{FB51}'));
    assert_eq!(qcf_surah_name_char(114), Some('\u{FBEB}'));
    assert_eq!(v4_surah_name_ligature(1).as_deref(), Some("surah001"));
    assert_eq!(v4_surah_name_ligature(114).as_deref(), Some("surah114"));

    for surah_id in 1..=114 {
        let banner = surah_banner_for_surah(surah_id, 1, NumberingSystem::Arab, None)
            .expect("valid surah banner");
        assert_eq!(banner.surah_number, surah_id);
        assert_eq!(banner.divider_frame_char, '\u{E000}');
        assert_eq!(banner.bismillah_pre, surah_id != 1 && surah_id != 9);
        assert!(banner.ayah_count > 0);
    }
}

#[test]
fn sajdah_table_contains_all_15_canonical_madani_verses() {
    assert_eq!(SAJDAH_VERSES.len(), 15);
    assert!(is_sajdah_verse(VerseKey {
        surah: 7,
        ayah: 206
    }));
    assert!(is_sajdah_verse(VerseKey {
        surah: 22,
        ayah: 77
    }));
    assert!(is_sajdah_verse(VerseKey {
        surah: 96,
        ayah: 19
    }));
    assert!(!is_sajdah_verse(VerseKey { surah: 1, ayah: 1 }));
    assert_eq!(
        sajdah_for_verse(VerseKey {
            surah: 32,
            ayah: 15
        })
        .expect("As-Sajdah 32:15")
        .obligation,
        SajdahObligation::Obligatory
    );
    assert_eq!(sajdahs_on_madani_page(416).len(), 1);
    // @ai-start
    assert!(sajdahs_on_madani_page(597).is_empty());
    assert_eq!(sajdahs_on_madani_page(598).len(), 1);
    // @ai-end
}

#[test]
fn dual_page_spread_pairing_matches_rtl_physical_mushaf() {
    // Madani 604 pages -> 302 spreads
    assert_eq!(total_spreads_for_script(MushafScript::Madani1421), 302);
    let sp1 = get_spread_for_page(MushafScript::Madani1421, 1).expect("p.1 spread");
    assert_eq!(sp1.spread_index, 0);
    assert_eq!(sp1.right_page, 1);
    assert_eq!(sp1.left_page, Some(2));
    assert!(sp1.active_is_right);
    assert!(sp1.right_edge.is_right_page);
    assert!(!sp1.left_edge.expect("left edge").is_right_page);

    let sp2 = get_spread_for_page(MushafScript::Madani1421, 2).expect("p.2 spread");
    assert_eq!(sp2.spread_index, 0);
    assert_eq!(sp2.right_page, 1);
    assert_eq!(sp2.left_page, Some(2));
    assert!(!sp2.active_is_right);

    let sp604 = get_spread_for_page(MushafScript::Madani1421, 604).expect("p.604 spread");
    assert_eq!(sp604.spread_index, 301);
    assert_eq!(sp604.right_page, 603);
    assert_eq!(sp604.left_page, Some(604));
    assert!(!sp604.active_is_right);

    assert!(get_spread_for_page(MushafScript::Madani1421, 0).is_err());
    assert!(get_spread_for_page(MushafScript::Madani1421, 605).is_err());

    // IndoPak strictly 604 pages -> 302 spreads
    let indopak_spreads = all_spreads_for_script(MushafScript::IndoPak);
    assert_eq!(indopak_spreads.len(), 302);
    assert_eq!(indopak_spreads.last().expect("last").right_page, 603);
    assert_eq!(indopak_spreads.last().expect("last").left_page, Some(604));
}

#[test]
fn real_mushaf_pages_extract_surah_banners_basmala_medallions_rub_and_sajdah() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }
    let reader = MushafReader::open_assets_dir(&dir).expect("open reader");
    let metrics = PageMetrics::for_viewport(390.0, 844.0);

    // Page 1: Al-Fatihah banner, 7 medallions, Juz 1 start marker
    let p1 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
        .expect("load p.1");
    let g1 = layout_page_geometry(&p1, 390.0, 844.0, &metrics).expect("geom p.1");
    let dec1 = extract_page_decorations(&p1, Some(&g1), NumberingSystem::Arab);
    assert_eq!(dec1.surah_banners.len(), 1);
    assert_eq!(dec1.surah_banners[0].surah_number, 1);
    assert_eq!(
        dec1.surah_banners[0].revelation_place,
        RevelationPlace::Makkah
    );
    assert_eq!(dec1.surah_banners[0].ayah_count, 7);
    assert_eq!(dec1.surah_banners[0].ayah_count_localized, "٧");
    assert!(dec1.surah_banners[0].rect.is_some());
    assert_eq!(dec1.ayah_medallions.len(), 7);
    assert_eq!(dec1.ayah_medallions[0].localized_numeral, "١");
    assert!(
        dec1.division_markers
            .iter()
            .any(|m| m.kind == DivisionMarkerKind::Juz && m.juz_number == 1)
    );
    assert!(dec1.edge_chrome.is_right_page);

    // Page 5 (Al-Baqarah 2:26): Rub' al-Hizb quarter 2 with inline ۞ ornament
    let p5 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 5)
        .expect("load p.5");
    let dec5 = extract_page_decorations(&p5, None, NumberingSystem::Arab);
    assert!(dec5.division_markers.iter().any(|m| {
        m.verse_key == VerseKey { surah: 2, ayah: 26 }
            && m.quarter_in_hizb == RubQuarter::Quarter
            && m.has_inline_ornament
    }));

    // Page 187 (At-Tawbah): Surah 9 banner with bismillah_pre == false and 0 Basmala markers
    let p187 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 187)
        .expect("load p.187");
    let dec187 = extract_page_decorations(&p187, None, NumberingSystem::Latn);
    assert!(
        dec187
            .surah_banners
            .iter()
            .any(|b| b.surah_number == 9 && !b.bismillah_pre)
    );
    assert!(dec187.basmala_markers.is_empty());

    // Page 416 (As-Sajdah 32:15): Sajdah marker with inline ۩ symbol
    let p416 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 416)
        .expect("load p.416");
    let dec416 = extract_page_decorations(&p416, None, NumberingSystem::Arab);
    assert_eq!(dec416.sajdah_markers.len(), 1);
    assert_eq!(
        dec416.sajdah_markers[0].info.verse_key,
        VerseKey {
            surah: 32,
            ayah: 15
        }
    );
    assert!(dec416.sajdah_markers[0].has_inline_symbol);

    // Page 604: 3 Surah banners (112, 113, 114), 3 Basmala lines with `use_basm_opentype_feature == true`, 15 medallions
    let p604 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 604)
        .expect("load p.604");
    let dec604 = extract_page_decorations(&p604, None, NumberingSystem::Arab);
    assert_eq!(dec604.surah_banners.len(), 3);
    assert_eq!(dec604.basmala_markers.len(), 3);
    assert!(
        dec604
            .basmala_markers
            .iter()
            .all(|b| b.use_basm_opentype_feature)
    );
    assert_eq!(dec604.ayah_medallions.len(), 15);
    assert!(!dec604.edge_chrome.is_right_page);

    // @ai-start
    // The page is named after the last surah and divisions that start on it. An-Nisa's title
    // closes page 76, but its first ayah is on page 77.
    for (page, juz, surah, name_ar) in [
        (62, 4, 3, "آل عمران"),
        (76, 4, 3, "آل عمران"),
        (106, 6, 5, "المائدة"),
        (121, 7, 5, "المائدة"),
        (440, 22, 36, "يس"),
        (604, 30, 114, "الناس"),
    ] {
        let layout = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, page)
            .expect("load page");
        let dec = extract_page_decorations(&layout, None, NumberingSystem::Latn);
        assert_eq!(dec.juz_label_en, Some(format!("Juz {juz}")), "page {page}");
        assert_eq!(dec.primary_surah_number, Some(surah), "page {page}");
        assert_eq!(dec.primary_surah_name_ar.as_deref(), Some(name_ar));
    }
    for sajdah in SAJDAH_VERSES {
        let layout = reader
            .load_page(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                sajdah.madani_page,
            )
            .expect("load page");
        let dec = extract_page_decorations(&layout, None, NumberingSystem::Latn);
        assert!(dec.sajdah_markers.iter().any(|m| m.info == sajdah));
    }
    // @ai-end
}
