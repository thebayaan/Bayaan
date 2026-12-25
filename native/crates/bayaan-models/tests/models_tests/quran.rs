// @ai-generated
//! Verses, rewayat, scripts and languages.

use super::*;

#[test]
fn surah_verse_counts_match_6236_total() {
    assert_eq!(SURAH_VERSE_COUNTS.len(), usize::from(TOTAL_SURAHS));
    let sum: u16 = SURAH_VERSE_COUNTS.iter().copied().sum();
    assert_eq!(sum, TOTAL_VERSES);
    assert_eq!(SURAH_VERSE_COUNTS[0], 7);
    assert_eq!(SURAH_VERSE_COUNTS[1], 286);
    assert_eq!(SURAH_VERSE_COUNTS[113], 6);
}

#[test]
fn verse_key_validation_and_parsing() {
    let fatiha = VerseKey::new(1, 1).unwrap();
    assert_eq!(fatiha.as_key_string(), "1:1");
    assert_eq!(fatiha.to_string(), "1:1");
    assert_eq!("1:1".parse::<VerseKey>().unwrap(), fatiha);

    let kursi = VerseKey::parse(" 2:255 ").unwrap();
    assert_eq!(
        kursi,
        VerseKey {
            surah: 2,
            ayah: 255
        }
    );
    assert!(kursi.validate().is_ok());

    let last = VerseKey::new(114, 6).unwrap();
    assert_eq!(last.to_verse_index().unwrap(), 6235);

    assert_eq!(
        VerseKey::new(0, 1),
        Err(BayaanError::InvalidSurah { surah: 0 })
    );
    assert_eq!(
        VerseKey::new(115, 1),
        Err(BayaanError::InvalidSurah { surah: 115 })
    );
    assert_eq!(
        VerseKey::new(1, 0),
        Err(BayaanError::InvalidAyah {
            surah: 1,
            ayah: 0,
            max_ayah: 7
        })
    );
    assert_eq!(
        VerseKey::new(1, 8),
        Err(BayaanError::InvalidAyah {
            surah: 1,
            ayah: 8,
            max_ayah: 7
        })
    );
    assert_eq!(
        VerseKey::new(2, 287),
        Err(BayaanError::InvalidAyah {
            surah: 2,
            ayah: 287,
            max_ayah: 286
        })
    );

    for bad in ["", "2", "2:", ":255", "-1:1", "2:255:1", "two:one"] {
        assert!(
            matches!(
                VerseKey::parse(bad),
                Err(BayaanError::InvalidVerseKey { .. })
            ),
            "expected InvalidVerseKey for '{bad}'"
        );
    }
}

#[test]
fn verse_index_roundtrips_every_verse_in_quran() {
    for idx in 0..TOTAL_VERSES {
        let key = VerseKey::from_verse_index(idx).unwrap();
        assert!(key.validate().is_ok());
        assert_eq!(key.to_verse_index().unwrap(), idx);
    }
    assert_eq!(
        VerseKey::from_verse_index(TOTAL_VERSES),
        Err(BayaanError::InvalidVerseIndex {
            index: TOTAL_VERSES
        })
    );
}

#[test]
fn rewayah_id_bijections_and_aliases() {
    assert_eq!(RewayahId::ALL.len(), 8);
    let mut seen_indices = HashSet::new();
    let mut seen_dbs = HashSet::new();

    for r in RewayahId::ALL {
        let idx = r.readings_member_index();
        assert!(seen_indices.insert(idx), "duplicate member index {idx}");
        assert_eq!(RewayahId::from_readings_member_index(idx), Some(r));
        assert!(seen_dbs.insert(r.words_db_filename()));
        assert_eq!(RewayahId::parse(r.canonical_slug()).unwrap(), r);
        if r == RewayahId::Hafs {
            assert!(r.overlay_prefix().is_none());
        } else {
            assert!(r.overlay_prefix().is_some());
        }
    }
    assert_eq!(RewayahId::from_readings_member_index(8), None);

    assert_eq!(RewayahId::parse("qalon").unwrap(), RewayahId::Qalun);
    assert_eq!(RewayahId::parse("doori").unwrap(), RewayahId::Duri);
    assert_eq!(RewayahId::parse("soosi").unwrap(), RewayahId::Susi);
    assert_eq!(RewayahId::parse("shouba").unwrap(), RewayahId::Shubah);
    assert_eq!(RewayahId::parse("qumbul").unwrap(), RewayahId::Qunbul);
    assert_eq!(RewayahId::parse("al-bazzi").unwrap(), RewayahId::Bazzi);
    assert!(matches!(
        RewayahId::parse("nonexistent"),
        Err(BayaanError::UnsupportedRewayah { .. })
    ));
}

#[test]
fn mushaf_script_pages_and_line_types() {
    assert_eq!(MushafScript::Madani1405.total_pages(), 604);
    assert_eq!(MushafScript::Madani1421.total_pages(), 604);
    assert_eq!(MushafScript::Madani1441.total_pages(), 604);
    assert_eq!(MushafScript::QcfV1.total_pages(), 604);
    assert_eq!(MushafScript::QcfV2.total_pages(), 604);
    assert_eq!(MushafScript::IndoPak.total_pages(), 604);
    assert_eq!(MushafScript::Madani1421.lines_per_page(), 15);

    assert!(MushafScript::Madani1421.validate_page(604).is_ok());
    assert_eq!(
        MushafScript::Madani1421.validate_page(605),
        Err(BayaanError::InvalidPage {
            page: 605,
            max_page: 604
        })
    );
    assert!(MushafScript::IndoPak.validate_page(604).is_ok());
    assert_eq!(
        MushafScript::IndoPak.validate_page(605),
        Err(BayaanError::InvalidPage {
            page: 605,
            max_page: 604
        })
    );
    assert_eq!(
        MushafScript::IndoPak.validate_page(0),
        Err(BayaanError::InvalidPage {
            page: 0,
            max_page: 604
        })
    );

    assert_eq!(
        MushafLineType::from_db_str("ayah").unwrap(),
        MushafLineType::Ayah
    );
    assert_eq!(
        MushafLineType::from_db_str("basmallah").unwrap(),
        MushafLineType::Basmallah
    );
    assert_eq!(
        MushafLineType::from_db_str("surah_name").unwrap(),
        MushafLineType::SurahName
    );
    assert!(MushafLineType::from_db_str("footer").is_err());
}

#[test]
fn language_code_properties_and_bcp47_roundtrip() {
    assert_eq!(LanguageCode::ALL.len(), 20);
    for lang in LanguageCode::ALL {
        assert_eq!(LanguageCode::from_bcp47(lang.as_bcp47()), Some(lang));
    }
    assert_eq!(LanguageCode::from_bcp47("ar-SA"), Some(LanguageCode::Ar));
    assert_eq!(LanguageCode::from_bcp47("en_US"), Some(LanguageCode::En));
    assert_eq!(LanguageCode::from_bcp47("in-ID"), Some(LanguageCode::Id));
    assert_eq!(LanguageCode::from_bcp47("zz"), None);

    assert_eq!(LanguageCode::Ar.text_direction(), TextDirection::Rtl);
    assert_eq!(LanguageCode::Ur.text_direction(), TextDirection::Rtl);
    assert_eq!(LanguageCode::Fa.text_direction(), TextDirection::Rtl);
    assert_eq!(LanguageCode::En.text_direction(), TextDirection::Ltr);
    assert_eq!(LanguageCode::Tr.text_direction(), TextDirection::Ltr);

    assert!(!LanguageCode::Ar.allows_letter_spacing());
    assert!(!LanguageCode::Bn.allows_letter_spacing());
    assert!(LanguageCode::En.allows_letter_spacing());
    assert!(LanguageCode::Ar.uses_arabic_script());
    assert!(!LanguageCode::Id.uses_arabic_script());

    assert_eq!(LanguageCode::Ar.numbering_system(), NumberingSystem::Arab);
    assert_eq!(NumberingSystem::Arab.digit_zero(), '\u{0660}');
    assert_eq!(NumberingSystem::ArabExt.digit_zero(), '\u{06F0}');
    assert_eq!(NumberingSystem::Deva.digit_zero(), '\u{0966}');
    assert_eq!(NumberingSystem::Beng.digit_zero(), '\u{09E6}');
    assert_eq!(NumberingSystem::Latn.digit_zero(), '0');
}
