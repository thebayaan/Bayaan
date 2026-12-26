//! Surah catalog, Juz/Hizb/Rub boundaries and page bounds.

#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

use std::path::PathBuf;

use bayaan_models::{
    BayaanError, MushafScript, RevelationPlace, SURAH_VERSE_COUNTS, TOTAL_SURAHS, TOTAL_VERSES,
    VerseKey,
};
use bayaan_quran::{
    HIZB_ANCHORS, INDOPAK_TOTAL_PAGES, JUZ_ANCHORS, JUZ_START_PAGES, MADANI_TOTAL_PAGES,
    RUB_ANCHORS, SURAH_CATALOG, SURAH_ENTRIES, TOTAL_HIZB, TOTAL_JUZ, TOTAL_RUB, all_surahs,
    hizb_anchor, hizb_for_verse, juz_anchor, juz_for_madani_page, juz_for_verse,
    juz_start_for_surah, page_bounds, page_for_verse, quran_dimensions, rub_anchor, rub_for_verse,
    surah, surah_entry, surahs_in_juz,
};

#[test]
fn surah_catalog_has_all_114_surahs_and_6236_verses() {
    assert_eq!(quran_dimensions(), (114, 6236));
    assert_eq!(SURAH_ENTRIES.len(), usize::from(TOTAL_SURAHS));
    assert_eq!(SURAH_CATALOG.len(), usize::from(TOTAL_SURAHS));
    assert_eq!(all_surahs().len(), usize::from(TOTAL_SURAHS));

    let total_verses: u16 = all_surahs().iter().map(|s| s.verses_count).sum();
    assert_eq!(total_verses, TOTAL_VERSES);

    let mut seen_orders = [false; 115];
    for (idx, meta) in all_surahs().iter().enumerate() {
        let num = (idx as u16) + 1;
        assert_eq!(meta.id, num);
        assert_eq!(meta.verses_count, SURAH_VERSE_COUNTS[idx]);
        assert!(!meta.name.is_empty());
        assert!(!meta.name_arabic.is_empty());
        assert!(!meta.translated_name_english.is_empty());
        assert!((1..=MADANI_TOTAL_PAGES).contains(&meta.start_page));
        assert!((meta.start_page..=MADANI_TOTAL_PAGES).contains(&meta.end_page));
        assert!((1..=TOTAL_SURAHS).contains(&meta.revelation_order));
        assert!(
            !seen_orders[usize::from(meta.revelation_order)],
            "duplicate revelation_order {}",
            meta.revelation_order
        );
        seen_orders[usize::from(meta.revelation_order)] = true;

        // O(1) lookup consistency
        assert_eq!(surah(num), Ok(meta));
        let entry = match surah_entry(num) {
            Ok(e) => e,
            Err(err) => panic!("surah_entry({num}) failed: {err}"),
        };
        assert_eq!(entry.to_surah_meta(), *meta);
        assert_eq!(
            juz_start_for_surah(num),
            juz_for_verse(VerseKey {
                surah: num,
                ayah: 1
            })
        );
    }

    // Bismillah pre-banner invariant: only Al-Fatihah (1) and At-Tawbah (9) are false.
    for meta in all_surahs() {
        let expected_bismillah = meta.id != 1 && meta.id != 9;
        assert_eq!(meta.bismillah_pre, expected_bismillah, "surah {}", meta.id);
    }

    // Out-of-bounds checks
    assert_eq!(surah(0), Err(BayaanError::InvalidSurah { surah: 0 }));
    assert_eq!(surah(115), Err(BayaanError::InvalidSurah { surah: 115 }));
    assert_eq!(surah_entry(0), Err(BayaanError::InvalidSurah { surah: 0 }));
    assert_eq!(
        juz_start_for_surah(115),
        Err(BayaanError::InvalidSurah { surah: 115 })
    );
}

#[test]
fn surah_catalog_matches_assets_linked_surah_data_json() {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let json_path = manifest_dir.join("../../assets-linked/catalogs/surahData.json");
    if !json_path.exists() {
        return;
    }

    let raw = match std::fs::read_to_string(&json_path) {
        Ok(content) => content,
        Err(err) => panic!("failed reading {}: {err}", json_path.display()),
    };
    let parsed: Vec<serde_json::Value> = match serde_json::from_str(&raw) {
        Ok(v) => v,
        Err(err) => panic!("failed parsing surahData.json: {err}"),
    };

    assert_eq!(parsed.len(), 114);
    for row in parsed {
        let id = match row.get("id").and_then(serde_json::Value::as_u64) {
            Some(v) => v as u16,
            None => panic!("missing id in surahData.json"),
        };
        let meta = match surah(id) {
            Ok(m) => m,
            Err(err) => panic!("surah({id}) failed: {err}"),
        };
        assert_eq!(
            row.get("name").and_then(serde_json::Value::as_str),
            Some(meta.name.as_str())
        );
        assert_eq!(
            row.get("name_arabic").and_then(serde_json::Value::as_str),
            Some(meta.name_arabic.as_str())
        );
        assert_eq!(
            row.get("translated_name_english")
                .and_then(serde_json::Value::as_str),
            Some(meta.translated_name_english.as_str())
        );
        let expected_place = match meta.revelation_place {
            RevelationPlace::Makkah => "Makkah",
            RevelationPlace::Madinah => "Madinah",
        };
        assert_eq!(
            row.get("revelation_place")
                .and_then(serde_json::Value::as_str),
            Some(expected_place)
        );
        assert_eq!(
            row.get("revelation_order")
                .and_then(serde_json::Value::as_u64),
            Some(u64::from(meta.revelation_order))
        );
        assert_eq!(
            row.get("bismillah_pre")
                .and_then(serde_json::Value::as_bool),
            Some(meta.bismillah_pre)
        );
        assert_eq!(
            row.get("verses_count").and_then(serde_json::Value::as_u64),
            Some(u64::from(meta.verses_count))
        );
        assert_eq!(
            row.get("pages").and_then(serde_json::Value::as_str),
            Some(format!("{}-{}", meta.start_page, meta.end_page).as_str())
        );
    }
}

#[test]
fn juz_hizb_rub_boundaries_are_consistent_across_all_30_juz() {
    assert_eq!(JUZ_ANCHORS.len(), usize::from(TOTAL_JUZ));
    assert_eq!(HIZB_ANCHORS.len(), usize::from(TOTAL_HIZB));
    assert_eq!(RUB_ANCHORS.len(), usize::from(TOTAL_RUB));

    // Verify every single Rub' anchor is valid and strictly increasing.
    for i in 0..RUB_ANCHORS.len() {
        let rub = RUB_ANCHORS[i];
        assert_eq!(rub.index, (i as u8) + 1);
        assert!(rub.verse.validate().is_ok());
        assert!((1..=MADANI_TOTAL_PAGES).contains(&rub.madani_page));
        assert_eq!(rub_anchor(rub.index), Ok(rub));
        assert_eq!(rub_for_verse(rub.verse), Ok(rub.index));
        if i > 0 {
            assert!(RUB_ANCHORS[i - 1].verse < rub.verse);
            assert!(RUB_ANCHORS[i - 1].madani_page <= rub.madani_page);
        }
    }

    // Verify all 60 Hizb align with every 4th Rub'.
    for h in 1..=TOTAL_HIZB {
        let anchor = match hizb_anchor(h) {
            Ok(a) => a,
            Err(err) => panic!("hizb_anchor({h}) failed: {err}"),
        };
        assert_eq!(anchor.index, h);
        assert_eq!(anchor.verse, RUB_ANCHORS[usize::from(h - 1) * 4].verse);
        assert_eq!(hizb_for_verse(anchor.verse), Ok(h));
    }

    // Verify all 30 Juz align with every 8th Rub' and JUZ_START_PAGES.
    for j in 1..=TOTAL_JUZ {
        let anchor = match juz_anchor(j) {
            Ok(a) => a,
            Err(err) => panic!("juz_anchor({j}) failed: {err}"),
        };
        assert_eq!(anchor.index, j);
        assert_eq!(anchor.madani_page, JUZ_START_PAGES[usize::from(j - 1)]);
        assert_eq!(juz_for_verse(anchor.verse), Ok(j));
        assert_eq!(juz_for_madani_page(anchor.madani_page), Ok(j));

        let surahs = match surahs_in_juz(j) {
            Ok(list) => list,
            Err(err) => panic!("surahs_in_juz({j}) failed: {err}"),
        };
        assert!(
            !surahs.is_empty(),
            "Juz {j} must contain at least one surah"
        );
    }

    // Spot-check critical Juz transitions (including mid-surah transitions).
    assert_eq!(juz_for_verse(VerseKey { surah: 1, ayah: 1 }), Ok(1));
    assert_eq!(
        juz_for_verse(VerseKey {
            surah: 2,
            ayah: 141
        }),
        Ok(1)
    );
    assert_eq!(
        juz_for_verse(VerseKey {
            surah: 2,
            ayah: 142
        }),
        Ok(2)
    );
    assert_eq!(
        juz_for_verse(VerseKey {
            surah: 2,
            ayah: 252
        }),
        Ok(2)
    );
    assert_eq!(
        juz_for_verse(VerseKey {
            surah: 2,
            ayah: 253
        }),
        Ok(3)
    );
    assert_eq!(
        juz_for_verse(VerseKey {
            surah: 2,
            ayah: 255
        }),
        Ok(3)
    );
    assert_eq!(
        juz_for_verse(VerseKey {
            surah: 77,
            ayah: 50
        }),
        Ok(29)
    );
    assert_eq!(juz_for_verse(VerseKey { surah: 78, ayah: 1 }), Ok(30));
    assert_eq!(
        juz_for_verse(VerseKey {
            surah: 114,
            ayah: 6
        }),
        Ok(30)
    );

    // Juz 2 lies entirely inside Al-Baqarah; Juz 5 inside An-Nisa; Juz 30 has 37 surahs.
    let juz2 = match surahs_in_juz(2) {
        Ok(list) => list,
        Err(err) => panic!("surahs_in_juz(2) failed: {err}"),
    };
    assert_eq!(juz2.iter().map(|s| s.id).collect::<Vec<_>>(), vec![2]);

    let juz5 = match surahs_in_juz(5) {
        Ok(list) => list,
        Err(err) => panic!("surahs_in_juz(5) failed: {err}"),
    };
    assert_eq!(juz5.iter().map(|s| s.id).collect::<Vec<_>>(), vec![4]);

    let juz30 = match surahs_in_juz(30) {
        Ok(list) => list,
        Err(err) => panic!("surahs_in_juz(30) failed: {err}"),
    };
    assert_eq!(juz30.len(), 37);
    assert_eq!(juz30.first().map(|s| s.id), Some(78));
    assert_eq!(juz30.last().map(|s| s.id), Some(114));

    // Invalid bounds
    assert!(juz_anchor(0).is_err());
    assert!(juz_anchor(31).is_err());
    assert!(hizb_anchor(0).is_err());
    assert!(hizb_anchor(61).is_err());
    assert!(rub_anchor(0).is_err());
    assert!(rub_anchor(241).is_err());
    assert!(surahs_in_juz(0).is_err());
    assert!(surahs_in_juz(31).is_err());
    assert!(juz_for_madani_page(0).is_err());
    assert!(juz_for_madani_page(605).is_err());
    assert!(
        juz_for_verse(VerseKey {
            surah: 2,
            ayah: 287
        })
        .is_err()
    );
}

#[test]
fn page_bounds_cover_all_604_madani_and_indopak_pages() {
    let mut prev_madani_last: Option<VerseKey> = None;
    for page in 1..=MADANI_TOTAL_PAGES {
        let bounds = match page_bounds(MushafScript::Madani1421, page) {
            Ok(b) => b,
            Err(err) => panic!("Madani page {page} failed: {err}"),
        };
        assert_eq!(bounds.page, page);
        assert_eq!(bounds.total_pages, 604);
        assert!(bounds.first_verse.validate().is_ok());
        assert!(bounds.last_verse.validate().is_ok());
        assert!(bounds.first_verse <= bounds.last_verse);
        assert_eq!(Ok(bounds.juz), juz_for_madani_page(page));
        if let Some(prev_last) = prev_madani_last {
            assert!(
                prev_last <= bounds.first_verse,
                "Madani page {page} regressed before previous page"
            );
        }
        prev_madani_last = Some(bounds.last_verse);
    }
    // @ai-start
    // On these pages a juz begins below the first line.
    for (page, juz) in [(62, 4), (121, 7), (201, 11), (502, 26)] {
        let shown = page_bounds(MushafScript::Madani1421, page).map(|bounds| bounds.juz);
        assert_eq!(shown, Ok(juz), "page {page}");
    }
    // @ai-end
    assert!(page_bounds(MushafScript::Madani1421, 0).is_err());
    assert!(page_bounds(MushafScript::Madani1421, 605).is_err());

    let p1 = match page_bounds(MushafScript::Madani1421, 1) {
        Ok(b) => b,
        Err(err) => panic!("{err}"),
    };
    assert_eq!(p1.first_verse, VerseKey { surah: 1, ayah: 1 });
    assert_eq!(p1.last_verse, VerseKey { surah: 1, ayah: 7 });

    let p604 = match page_bounds(MushafScript::Madani1421, 604) {
        Ok(b) => b,
        Err(err) => panic!("{err}"),
    };
    assert_eq!(
        p604.first_verse,
        VerseKey {
            surah: 112,
            ayah: 1
        }
    );
    assert_eq!(
        p604.last_verse,
        VerseKey {
            surah: 114,
            ayah: 6
        }
    );

    // IndoPak strictly 604-page bounds (shared with Madani 15-line layout)
    let mut prev_indopak_last: Option<VerseKey> = None;
    for page in 1..=INDOPAK_TOTAL_PAGES {
        let bounds = match page_bounds(MushafScript::IndoPak, page) {
            Ok(b) => b,
            Err(err) => panic!("IndoPak page {page} failed: {err}"),
        };
        assert_eq!(bounds.page, page);
        assert_eq!(bounds.total_pages, 604);
        assert!(bounds.first_verse.validate().is_ok());
        assert!(bounds.last_verse.validate().is_ok());
        assert!(bounds.first_verse <= bounds.last_verse);
        if let Some(prev_last) = prev_indopak_last {
            assert!(
                prev_last <= bounds.first_verse,
                "IndoPak page {page} regressed before previous page"
            );
        }
        prev_indopak_last = Some(bounds.last_verse);
    }
    assert!(page_bounds(MushafScript::IndoPak, 0).is_err());
    assert!(page_bounds(MushafScript::IndoPak, 605).is_err());

    // Reverse lookup: verse -> page
    assert_eq!(
        page_for_verse(MushafScript::Madani1421, VerseKey { surah: 1, ayah: 1 }),
        Ok(1)
    );
    assert_eq!(
        page_for_verse(
            MushafScript::Madani1421,
            VerseKey {
                surah: 2,
                ayah: 255
            }
        ),
        Ok(42)
    );
    assert_eq!(
        page_for_verse(
            MushafScript::IndoPak,
            VerseKey {
                surah: 2,
                ayah: 255
            }
        ),
        Ok(42)
    );
    assert_eq!(
        page_for_verse(
            MushafScript::Madani1421,
            VerseKey {
                surah: 114,
                ayah: 6
            }
        ),
        Ok(604)
    );
    assert_eq!(
        page_for_verse(
            MushafScript::IndoPak,
            VerseKey {
                surah: 114,
                ayah: 6
            }
        ),
        Ok(604)
    );
}
