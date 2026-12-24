#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

use std::path::PathBuf;

use bayaan_models::{
    BayaanError, MushafScript, RevelationPlace, RewayahId, SURAH_VERSE_COUNTS, TOTAL_SURAHS,
    TOTAL_VERSES, VerseKey,
};
use bayaan_quran::{
    HIZB_ANCHORS, INDOPAK_TOTAL_PAGES, JUZ_ANCHORS, JUZ_START_PAGES, MADANI_TOTAL_PAGES,
    NavigationCommand, REWAYAH_CATALOG, RUB_ANCHORS, SURAH_CATALOG, SURAH_ENTRIES, TOTAL_HIZB,
    TOTAL_JUZ, TOTAL_RUB, all_rewayat, all_surahs, clamp_page, default_script_for_rewayah,
    dk_to_qpc_tajweed_positions, dk_to_qul_position, fold_digits, hizb_anchor, hizb_for_verse,
    juz_anchor, juz_for_madani_page, juz_for_verse, juz_start_for_surah, next_page,
    normalize_arabic, normalize_quran_query, normalize_search_text, page_bounds,
    page_count_for_script, page_for_verse, parse_navigation_command,
    parse_navigation_command_for_script, parse_rewayah, parse_verse_key, prev_page,
    qul_to_dk_positions, quran_dimensions, resolve_surah_by_name, rewayah_meta, rub_anchor,
    rub_for_verse, strip_arabic_diacritics, supports_script, surah, surah_entry, surahs_in_juz,
    to_search_key,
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
        assert!((1..=30).contains(&bounds.juz));
        if let Some(prev_last) = prev_madani_last {
            assert!(
                prev_last <= bounds.first_verse,
                "Madani page {page} regressed before previous page"
            );
        }
        prev_madani_last = Some(bounds.last_verse);
    }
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
fn multi_script_normalization_arabic_urdu_bengali_devanagari_turkish() {
    // Arabic tashkeel, tatweel, dagger alif, alef, taa marbuta, yaa
    assert_eq!(
        strip_arabic_diacritics("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"),
        "بسم ٱلله ٱلرحمن ٱلرحيم"
    );
    assert_eq!(
        normalize_arabic("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"),
        "بسم الله الرحمن الرحيم"
    );
    assert_eq!(normalize_arabic("أ إ آ ٱ ة ى ی"), "ا ا ا ا ه ي ي");

    // Urdu / Persian / Pashto keyboard letter folding
    assert_eq!(
        normalize_arabic("ک پ ٹ چ ڈ ڑ ژ گ ں ہ ھ ے"),
        "ك ب ت ج د ر ز ك ن ه ه ي"
    );
    assert_eq!(normalize_arabic("سورۃ البقرہ"), "سوره البقره");
    assert_eq!(normalize_arabic("صفحہ ۵۰"), "صفحه 50");

    // Multi-script digit folding: Eastern Arabic, Extended Arabic/Urdu, Bengali, Devanagari
    assert_eq!(fold_digits("٠١٢٣٤٥٦٧٨٩"), "0123456789");
    assert_eq!(fold_digits("۰۱۲۳۴۵۶۷۸۹"), "0123456789");
    assert_eq!(fold_digits("০১২৩৪৫৬৭৮৯"), "0123456789");
    assert_eq!(fold_digits("०१२३४५६७८९"), "0123456789");

    // Turkish dotless ı / dotted İ + Latin diacritic folding
    assert_eq!(
        normalize_search_text("IŞIK İSTANBUL CÜZ"),
        "isik istanbul cuz"
    );
    assert_eq!(normalize_search_text("Al-Mā'idah Café"), "al-ma'idah cafe");
    assert_eq!(to_search_key("Al-Ma'idah!"), "al maidah");
    assert_eq!(to_search_key("جزء عمّ"), "جز عم");
    assert_eq!(to_search_key("المؤمنون الملائكة"), "المومنون الملايكه");

    // Bengali vowel matras preserved inside search keys
    assert_eq!(normalize_search_text("পারা ৩০"), "পারা 30");
    assert_eq!(to_search_key("সূরা ৩৬"), "সূরা 36");

    // Quran text query normalization (pasted verse numbers & decorations stripped)
    assert_eq!(
        normalize_quran_query("۞ بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ ۝١"),
        "بسم الله الرحمن الرحيم"
    );
    assert_eq!(
        normalize_quran_query("ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَٰلَمِينَ ﴿٢﴾"),
        "الحمد لله رب العلمين"
    );
}

#[test]
fn multi_language_navigation_command_parser() {
    // Verse coordinates in ASCII and localized numerals
    assert_eq!(
        parse_navigation_command("2:255"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("٢:٢٥٥"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("۲:۲۵۵"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("২:২৫৫"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("२:२५५"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(parse_navigation_command("2:287"), None);
    assert_eq!(parse_navigation_command("115:1"), None);

    // Juz commands across languages
    for input in [
        "juz 30",
        "para 30",
        "پارہ ۳۰",
        "cüz 30",
        "cuz 30",
        "পারা ৩০",
        "জুজ ৩০",
        "جزء ٣٠",
        "الجزء 30",
        "juzuk 30",
        "джуз 30",
        "पारा ३०",
        "जुज़ ३०",
        "juz amma",
        "cüz amme",
        "جزء عم",
        "পারা আম্মা",
    ] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Juz(30)),
            "failed for input {input:?}"
        );
    }
    assert_eq!(
        parse_navigation_command("juz tabarak"),
        Some(NavigationCommand::Juz(29))
    );
    assert_eq!(parse_navigation_command("juz 31"), None);
    assert_eq!(parse_navigation_command("juz 0"), None);

    // Page commands across languages
    for (input, expected) in [
        ("page 50", 50),
        ("pg 50", 50),
        ("صفحة 50", 50),
        ("صفحہ ۵۰", 50),
        ("برگ ۵۰", 50),
        ("ص ٥٠", 50),
        ("halaman 10", 10),
        ("muka surat 10", 10),
        ("sayfa 42", 42),
        ("পৃষ্ঠা ৫০", 50),
        ("страница 12", 12),
        ("पृष्ठ १०", 10),
        ("seite 604", 604),
        ("página 1", 1),
    ] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Page(expected)),
            "failed for input {input:?}"
        );
    }

    // Script-aware page limit (strictly 604 across all Mushaf scripts)
    assert_eq!(
        parse_navigation_command_for_script("page 605", MushafScript::Madani1421),
        None
    );
    assert_eq!(
        parse_navigation_command_for_script("page 605", MushafScript::IndoPak),
        None
    );
    assert_eq!(
        parse_navigation_command_for_script("page 604", MushafScript::IndoPak),
        Some(NavigationCommand::Page(604))
    );
    assert_eq!(parse_navigation_command("page 605"), None);
    assert_eq!(parse_navigation_command("page 0"), None);

    // Surah commands across languages (by number and by name)
    assert_eq!(
        parse_navigation_command("سورة البقرة"),
        Some(NavigationCommand::Surah(2))
    );
    assert_eq!(
        parse_navigation_command("سورۃ البقرہ"),
        Some(NavigationCommand::Surah(2))
    );
    assert_eq!(
        parse_navigation_command("sourate 18"),
        Some(NavigationCommand::Surah(18))
    );
    assert_eq!(
        parse_navigation_command("sure 36"),
        Some(NavigationCommand::Surah(36))
    );
    assert_eq!(
        parse_navigation_command("সূরা ৩৬"),
        Some(NavigationCommand::Surah(36))
    );
    assert_eq!(
        parse_navigation_command("сура 112"),
        Some(NavigationCommand::Surah(112))
    );
    assert_eq!(
        parse_navigation_command("सूरह 1"),
        Some(NavigationCommand::Surah(1))
    );
    assert_eq!(
        parse_navigation_command("surah e yaseen"),
        Some(NavigationCommand::Surah(36))
    );
    assert_eq!(
        parse_navigation_command("sourate al-kahf"),
        Some(NavigationCommand::Surah(18))
    );
    assert_eq!(
        parse_navigation_command("bakara suresi"),
        Some(NavigationCommand::Surah(2))
    );
    assert_eq!(
        parse_navigation_command("yasin surah"),
        Some(NavigationCommand::Surah(36))
    );
    assert_eq!(
        parse_navigation_command("سورة البقرة ٢٥٥"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("سورة البقرة آية 255"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("آية الكرسي"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(parse_navigation_command("surah 115"), None);

    // Ayah & Hizb commands
    assert_eq!(
        parse_navigation_command("ayah 255"),
        Some(NavigationCommand::AyahInCurrentSurah(255))
    );
    assert_eq!(
        parse_navigation_command("آية ٧"),
        Some(NavigationCommand::AyahInCurrentSurah(7))
    );
    assert_eq!(
        parse_navigation_command("verset 18"),
        Some(NavigationCommand::AyahInCurrentSurah(18))
    );
    assert_eq!(
        parse_navigation_command("আয়াত ৫"),
        Some(NavigationCommand::AyahInCurrentSurah(5))
    );
    assert_eq!(
        parse_navigation_command("আ\u{09AF}\u{09BC}াত ৫"),
        Some(NavigationCommand::AyahInCurrentSurah(5))
    );
    assert_eq!(
        parse_navigation_command("hizb 60"),
        Some(NavigationCommand::Hizb(60))
    );
    assert_eq!(
        parse_navigation_command("حزب ١"),
        Some(NavigationCommand::Hizb(1))
    );
    assert_eq!(parse_navigation_command("hizb 61"), None);

    // Bare surah name lookup + non-command rejection
    assert_eq!(resolve_surah_by_name("Al-Fatihah"), Some(1));
    assert_eq!(resolve_surah_by_name("الفاتحة"), Some(1));
    assert_eq!(resolve_surah_by_name("yaseen"), Some(36));
    assert_eq!(parse_navigation_command(""), None);
    assert_eq!(parse_navigation_command("mercy and guidance"), None);
    assert_eq!(
        parse_verse_key("2:255"),
        Ok(VerseKey {
            surah: 2,
            ayah: 255
        })
    );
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

#[test]
fn rewayah_verse_units_handle_unnumbered_basmala_splits_merges_and_anchors() {
    use bayaan_quran::{
        ParsedAnchorKey, RewayahVerseUnits, StoredVerseRef, UnitKey, VerseUnitSlot,
        format_anchor_key, format_unit_range_label, is_script_compatible_with_rewayah,
        parse_anchor_key, parse_unit_key, parse_verse_marker, rewayah_counts_fatihah_basmala,
        shared_translation_note,
    };

    assert_eq!(parse_verse_marker("\u{06DD}\u{0661}\u{0662}"), Some(12));
    assert_eq!(parse_verse_marker("\u{06DD}\u{06F7}"), Some(7));
    assert_eq!(parse_verse_marker("\u{06DD}\u{0661}\u{06F2}"), None); // mixed scripts
    assert_eq!(parse_verse_marker("abc"), None);

    assert_eq!(parse_unit_key("1:7"), Some(UnitKey { surah: 1, ayah: 7 }));
    assert_eq!(parse_unit_key("115:1"), None);
    assert_eq!(
        parse_anchor_key("1:7"),
        Some(ParsedAnchorKey {
            surah: 1,
            ayah: 7,
            word: 1,
            has_word: false
        })
    );
    assert_eq!(
        parse_anchor_key("1:7:5"),
        Some(ParsedAnchorKey {
            surah: 1,
            ayah: 7,
            word: 5,
            has_word: true
        })
    );
    assert_eq!(format_anchor_key("1:7", 1, true), "1:7");
    assert_eq!(format_anchor_key("1:7", 1, false), "1:7:1");
    assert_eq!(format_anchor_key("1:7", 5, false), "1:7:5");
    assert_eq!(format_unit_range_label(2, 255, 2, 255), "2:255");
    assert_eq!(format_unit_range_label(2, 255, 2, 257), "2:255-257");
    assert_eq!(format_unit_range_label(2, 286, 3, 2), "2:286 - 3:2");
    assert!(rewayah_counts_fatihah_basmala(RewayahId::Hafs));
    assert!(!rewayah_counts_fatihah_basmala(RewayahId::Warsh));
    assert!(is_script_compatible_with_rewayah(
        RewayahId::Warsh,
        MushafScript::Madani1421
    ));
    assert!(!is_script_compatible_with_rewayah(
        RewayahId::Warsh,
        MushafScript::IndoPak
    ));

    // Simulate Warsh Al-Fatihah (P10 unnumbered Basmala + split Hafs 1:7 -> Warsh 1:6 & 1:7)
    // plus Surah 2 merged Hafs 2:1 + 2:2 -> Warsh 2:1.
    let warsh_slots = vec![
        // Hafs 1:1 unnumbered Basmala (marker slot blank)
        VerseUnitSlot {
            id: 1,
            surah: 1,
            ayah: 1,
            word: 1,
            text: "بِسْمِ".into(),
        },
        VerseUnitSlot {
            id: 2,
            surah: 1,
            ayah: 1,
            word: 2,
            text: "ٱللَّهِ".into(),
        },
        VerseUnitSlot {
            id: 3,
            surah: 1,
            ayah: 1,
            word: 3,
            text: String::new(),
        },
        // Hafs 1:2 -> Warsh 1:1
        VerseUnitSlot {
            id: 4,
            surah: 1,
            ayah: 2,
            word: 1,
            text: "ٱلْحَمْدُ".into(),
        },
        VerseUnitSlot {
            id: 5,
            surah: 1,
            ayah: 2,
            word: 2,
            text: "\u{06DD}\u{0661}".into(),
        },
        // Hafs 1:3 -> Warsh 1:2 (split Hafs 1:3 into Warsh 1:2 & 1:3 via inline marker)
        VerseUnitSlot {
            id: 6,
            surah: 1,
            ayah: 3,
            word: 1,
            text: "صِرَٰطَ".into(),
        },
        VerseUnitSlot {
            id: 7,
            surah: 1,
            ayah: 3,
            word: 2,
            text: "عَلَيْهِمْ \u{06DD}\u{0662}".into(),
        },
        VerseUnitSlot {
            id: 8,
            surah: 1,
            ayah: 3,
            word: 3,
            text: "غَيْرِ".into(),
        },
        VerseUnitSlot {
            id: 9,
            surah: 1,
            ayah: 3,
            word: 4,
            text: "\u{06DD}\u{0663}".into(),
        },
        // Surah 2: Hafs 2:1 + 2:2 merged into Warsh 2:1
        VerseUnitSlot {
            id: 10,
            surah: 2,
            ayah: 1,
            word: 1,
            text: "الٓمٓ".into(),
        },
        VerseUnitSlot {
            id: 11,
            surah: 2,
            ayah: 1,
            word: 2,
            text: String::new(),
        },
        VerseUnitSlot {
            id: 12,
            surah: 2,
            ayah: 2,
            word: 1,
            text: "ذَٰلِكَ".into(),
        },
        VerseUnitSlot {
            id: 13,
            surah: 2,
            ayah: 2,
            word: 2,
            text: "\u{06DD}\u{0661}".into(),
        },
    ];

    let units = match RewayahVerseUnits::build(RewayahId::Warsh, &warsh_slots, "warsh-test") {
        Ok(u) => u,
        Err(err) => panic!("build failed: {err}"),
    };

    assert_eq!(units.surahs(), vec![1, 2]);
    assert_eq!(units.verse_count(1), 3);
    assert_eq!(units.verse_count(2), 1);

    // P10 unnumbered Basmala (word IDs 1..=3) belongs to no unit.
    assert!(units.is_unnumbered_word_id(1));
    assert!(units.is_unnumbered_word_id(3));
    assert!(!units.is_unnumbered_word_id(4));
    assert!(units.unit_for_word_id(2).is_none());
    assert_eq!(
        units.unit_at_or_after_word_id(2).map(|u| u.key.as_str()),
        Some("1:1")
    );

    // Split Hafs 1:3 -> Warsh 1:2 ("1:3:1") and Warsh 1:3 ("1:3:3").
    let w12 = match units.unit_by_key("1:2") {
        Some(u) => u,
        None => panic!("missing 1:2"),
    };
    let w13 = match units.unit_by_key("1:3") {
        Some(u) => u,
        None => panic!("missing 1:3"),
    };
    let a12 = match units.hafs_anchor(w12) {
        Ok(a) => a,
        Err(err) => panic!("{err}"),
    };
    let a13 = match units.hafs_anchor(w13) {
        Ok(a) => a,
        Err(err) => panic!("{err}"),
    };
    assert_eq!(a12.key, "1:3:1");
    assert_eq!(a13.key, "1:3:3");

    // Stored bare "1:3" marks both Warsh 1:2 and 1:3; "1:3:3" marks only Warsh 1:3.
    assert_eq!(
        units
            .units_for_stored_key("1:3")
            .iter()
            .map(|u| u.key.as_str())
            .collect::<Vec<_>>(),
        vec!["1:2", "1:3"]
    );
    assert_eq!(
        units
            .units_for_stored_key("1:3:3")
            .iter()
            .map(|u| u.key.as_str())
            .collect::<Vec<_>>(),
        vec!["1:3"]
    );

    // Translation ownership on split Hafs 1:3.
    let parts_12 = match units.translation_parts(w12) {
        Ok(p) => p,
        Err(err) => panic!("{err}"),
    };
    let parts_13 = match units.translation_parts(w13) {
        Ok(p) => p,
        Err(err) => panic!("{err}"),
    };
    assert_eq!(parts_12.len(), 1);
    assert!(parts_12[0].shared);
    assert!(parts_12[0].owned_here);
    assert_eq!(parts_12[0].shared_with, vec!["1:2", "1:3"]);
    assert!(!parts_13[0].owned_here);
    assert_eq!(
        shared_translation_note(&parts_12[0], RewayahId::Warsh),
        "Translation of all of Hafs 1:3, which Warsh divides between verses 1:2 and 1:3."
    );

    // Merged Hafs 2:1 + 2:2 -> Warsh 2:1 ("2:1")
    let w21 = match units.unit_by_key("2:1") {
        Some(u) => u,
        None => panic!("missing 2:1"),
    };
    assert_eq!(w21.hafs_keys, vec!["2:1", "2:2"]);
    let a21 = match units.hafs_anchor(w21) {
        Ok(a) => a,
        Err(err) => panic!("{err}"),
    };
    assert_eq!(a21.key, "2:1");
    assert_eq!(
        units.map_hafs_keys_to_unit_keys(&["1:3", "2:2"]),
        vec!["1:2", "1:3", "2:1"]
    );

    // Stored Hafs row resolves cleanly onto Warsh display units.
    let resolved = units.units_for_stored_verse(
        StoredVerseRef {
            verse_key: "1:3",
            rewayah_id: Some(RewayahId::Hafs),
        },
        None,
    );
    assert!(resolved.exact);
    assert_eq!(
        resolved
            .units
            .iter()
            .map(|u| u.key.as_str())
            .collect::<Vec<_>>(),
        vec!["1:2", "1:3"]
    );
}

// @ai-start
#[test]
fn navigation_accepts_any_article_spelling() {
    for (input, id) in [
        ("surah al-rahman", 55),
        ("alrahman", 55),
        ("alwaqia", 56),
        ("adduha", 93),
        ("surah assajda", 32),
        ("alnisa", 4),
        ("al-nisa", 4),
        ("surah al-nur", 24),
        ("surah al-waqia", 56),
        ("surah ad-duha", 93),
        ("surah as-sajda", 32),
        ("surah at-tawba", 9),
        ("surah dhariyat", 51),
        ("al-ala", 87),
        ("al imran", 3),
    ] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Surah(id)),
            "{input}"
        );
    }
    assert_eq!(
        parse_navigation_command("al-rahman 13"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 55,
            ayah: 13
        }))
    );
    for input in ["al", "anas", "arabic", "alnashr"] {
        assert_eq!(parse_navigation_command(input), None, "{input}");
    }
    assert_eq!(parse_navigation_command("surah al-unknown"), None);
}

#[test]
fn every_catalogue_surah_name_resolves_to_itself() {
    for entry in bayaan_quran::all_surahs() {
        assert_eq!(resolve_surah_by_name(&entry.name), Some(entry.id));
        assert_eq!(resolve_surah_by_name(&entry.name_arabic), Some(entry.id));
    }
}

#[test]
fn navigation_accepts_alternate_surah_names() {
    for (input, id) in [
        ("سورة الحمد", 1),
        ("سورة بني إسرائيل", 17),
        ("سورة المؤمن", 40),
        ("سورة المؤمنون", 23),
        ("surah qital", 47),
        ("سورة القتال", 47),
        ("surah az-zariyat", 51),
        ("سورة تبارك", 67),
        ("surah al-mudassir", 74),
        ("surah ad-dahr", 76),
        ("سورة الدهر", 76),
        ("سورة عم", 78),
        ("سورة الانشراح", 94),
        ("سورة انشراح", 94),
        ("surah iqra", 96),
        ("سورة اقرأ", 96),
        ("surah at-takasur", 102),
        ("surah kausar", 108),
        ("surah al-kausar", 108),
        ("surah tabbat", 111),
        ("سورة اللهب", 111),
        ("سورة التوحيد", 112),
    ] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Surah(id)),
            "{input}"
        );
    }
    // Without the surah word these stay juz shortcuts.
    for (input, juz) in [("تبارك", 29), ("tabarak", 29), ("عم", 30), ("amma", 30)] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Juz(juz)),
            "{input}"
        );
    }
}

#[test]
fn navigation_accepts_a_surah_name_joined_by_a_colon() {
    for input in [
        "البقرة:255",
        "البقرة ٢:٢٥٥",
        "baqarah: 255",
        "baqarah : 255",
        "Al-Baqarah 2:255",
        "surah al-baqarah 2:255",
        "سورة البقرة:255",
    ] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Verse(VerseKey {
                surah: 2,
                ayah: 255
            })),
            "{input}"
        );
    }
    for input in ["Al-Baqarah 3:5", "البقرة:287", "unknown:5"] {
        assert_eq!(parse_navigation_command(input), None, "{input}");
    }
}

#[test]
fn duri_short_label_names_abu_amr() {
    let meta = rewayah_meta(RewayahId::Duri);
    assert_eq!(meta.short_name_en, "Al-Duri (Abu Amr)");
    assert_eq!(meta.short_name_arabic, "الدوري (أبو عمرو)");
    assert_eq!(parse_rewayah(meta.short_name_en), Ok(RewayahId::Duri));
}

#[test]
fn arabic_juz_label_uses_arabic_indic_digits() {
    use bayaan_quran::juz_display_name;
    assert_eq!(juz_display_name(1, true), "الجزء ١");
    assert_eq!(juz_display_name(29, true), "الجزء ٢٩");
    assert_eq!(juz_display_name(29, false), "Juz 29");
}
// @ai-end
