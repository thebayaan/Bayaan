#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

use std::collections::BTreeMap;
use std::path::PathBuf;

use bayaan_i18n::{
    LANGUAGE_REGISTRY, LocaleStore, NAMESPACES, PluralCategory, ScriptCode, Severity,
    all_language_configs, all_sacred_terms, check_locale_map, check_placeholder_parity,
    check_translation, extract_placeholders, format_decimal, format_duration, format_number,
    has_errors, interpolate, language_config, layout_direction, localize_digits, parse_language,
    plural_category, sacred_term, split_namespace_key, supported_languages,
    supported_plural_categories,
};
use bayaan_models::{LanguageCode, NumberingSystem, TextDirection};

#[test]
fn registry_covers_all_20_languages_and_aligns_with_bayaan_models() {
    assert_eq!(supported_languages().len(), 20);
    assert_eq!(LANGUAGE_REGISTRY.len(), 20);
    assert_eq!(all_language_configs().len(), 20);

    for (idx, &code) in LanguageCode::ALL.iter().enumerate() {
        let cfg = language_config(code);
        assert_eq!(LANGUAGE_REGISTRY[idx].code, code);
        assert_eq!(cfg.code, code);
        assert_eq!(cfg.bcp47, code.as_bcp47());
        assert_eq!(cfg.direction, code.text_direction());
        assert_eq!(cfg.direction, layout_direction(code));
        assert_eq!(cfg.allows_letter_spacing, code.allows_letter_spacing());
        assert_eq!(cfg.numbering_system, code.numbering_system());
        assert_eq!(cfg.script_name_is_arabic, code.uses_arabic_script());
        assert!(!cfg.endonym.is_empty());
        assert!(!cfg.english_name.is_empty());
        assert!(!cfg.script.as_iso15924().is_empty());
        assert_eq!(parse_language(cfg.bcp47), Some(code));
    }

    // RTL languages: exactly ar, ur, fa
    let rtl: Vec<LanguageCode> = all_language_configs()
        .iter()
        .filter(|c| c.direction == TextDirection::Rtl)
        .map(|c| c.code)
        .collect();
    assert_eq!(
        rtl,
        vec![LanguageCode::Ar, LanguageCode::Ur, LanguageCode::Fa]
    );

    // Arabic-script proper names: exactly ar, ur, fa
    let arabic_script_names: Vec<LanguageCode> = all_language_configs()
        .iter()
        .filter(|c| c.script_name_is_arabic)
        .map(|c| c.code)
        .collect();
    assert_eq!(
        arabic_script_names,
        vec![LanguageCode::Ar, LanguageCode::Ur, LanguageCode::Fa]
    );

    // Understands Arabic editorial prose: ar only
    let understands_ar: Vec<LanguageCode> = all_language_configs()
        .iter()
        .filter(|c| c.understands_arabic)
        .map(|c| c.code)
        .collect();
    assert_eq!(understands_ar, vec![LanguageCode::Ar]);

    // South Asian lakh/crore grouping (secondary_group_size == 2): bn, hi, ml, ta
    let south_asian: Vec<LanguageCode> = all_language_configs()
        .iter()
        .filter(|c| c.secondary_group_size == 2)
        .map(|c| c.code)
        .collect();
    assert_eq!(
        south_asian,
        vec![
            LanguageCode::Bn,
            LanguageCode::Hi,
            LanguageCode::Ml,
            LanguageCode::Ta
        ]
    );

    // Scripts disallowing letter spacing: Arab, Beng, Deva, Mlym, Taml
    let no_ls: Vec<LanguageCode> = all_language_configs()
        .iter()
        .filter(|c| !c.allows_letter_spacing)
        .map(|c| c.code)
        .collect();
    assert_eq!(
        no_ls,
        vec![
            LanguageCode::Ar,
            LanguageCode::Ur,
            LanguageCode::Bn,
            LanguageCode::Fa,
            LanguageCode::Hi,
            LanguageCode::Ml,
            LanguageCode::Ta
        ]
    );

    // Specific script & separator checks
    assert_eq!(
        language_config(LanguageCode::Fr).group_separator,
        "\u{00A0}"
    );
    assert_eq!(language_config(LanguageCode::Ru).script, ScriptCode::Cyrl);
    assert_eq!(language_config(LanguageCode::Hi).script, ScriptCode::Deva);
    assert_eq!(
        language_config(LanguageCode::Hi).numbering_system,
        NumberingSystem::Deva
    );
    assert_eq!(
        language_config(LanguageCode::Fa).numbering_system,
        NumberingSystem::ArabExt
    );
    assert_eq!(
        language_config(LanguageCode::Bn).numbering_system,
        NumberingSystem::Beng
    );
    assert_eq!(parse_language("ar-SA"), Some(LanguageCode::Ar));
    assert_eq!(parse_language("in-ID"), Some(LanguageCode::Id));
    assert_eq!(parse_language("xx"), None);
}

#[test]
fn cldr_plural_categories_exact_for_all_20_languages() {
    use PluralCategory::*;

    // 1-form: id, ms
    for lang in [LanguageCode::Id, LanguageCode::Ms] {
        assert_eq!(supported_plural_categories(lang), &[Other]);
        for n in [-1, 0, 1, 2, 5, 11, 100, 1_000_000] {
            assert_eq!(plural_category(lang, n), Other);
        }
    }

    // 2-form (n == 1 -> One): en, ur, tr, de, sw, ha, uz, nl, ml, ta
    for lang in [
        LanguageCode::En,
        LanguageCode::Ur,
        LanguageCode::Tr,
        LanguageCode::De,
        LanguageCode::Sw,
        LanguageCode::Ha,
        LanguageCode::Uz,
        LanguageCode::Nl,
        LanguageCode::Ml,
        LanguageCode::Ta,
    ] {
        assert_eq!(supported_plural_categories(lang), &[One, Other]);
        assert_eq!(plural_category(lang, 0), Other);
        assert_eq!(plural_category(lang, 1), One);
        assert_eq!(plural_category(lang, -1), One);
        assert_eq!(plural_category(lang, 2), Other);
        assert_eq!(plural_category(lang, 1_000_000), Other);
    }

    // 2-form (0 and 1 -> One): bn, fa, hi
    for lang in [LanguageCode::Bn, LanguageCode::Fa, LanguageCode::Hi] {
        assert_eq!(supported_plural_categories(lang), &[One, Other]);
        assert_eq!(plural_category(lang, 0), One);
        assert_eq!(plural_category(lang, 1), One);
        assert_eq!(plural_category(lang, 2), Other);
        assert_eq!(plural_category(lang, 10), Other);
    }

    // 3-form French: 0,1 -> One; exact millions -> Many; else Other
    assert_eq!(
        supported_plural_categories(LanguageCode::Fr),
        &[One, Many, Other]
    );
    assert_eq!(plural_category(LanguageCode::Fr, 0), One);
    assert_eq!(plural_category(LanguageCode::Fr, 1), One);
    assert_eq!(plural_category(LanguageCode::Fr, 2), Other);
    assert_eq!(plural_category(LanguageCode::Fr, 999_999), Other);
    assert_eq!(plural_category(LanguageCode::Fr, 1_000_000), Many);
    assert_eq!(plural_category(LanguageCode::Fr, 1_000_001), Other);
    assert_eq!(plural_category(LanguageCode::Fr, 2_000_000), Many);

    // 3-form Spanish: 1 -> One; non-zero exact millions -> Many; 0 -> Other
    assert_eq!(
        supported_plural_categories(LanguageCode::Es),
        &[One, Many, Other]
    );
    assert_eq!(plural_category(LanguageCode::Es, 0), Other);
    assert_eq!(plural_category(LanguageCode::Es, 1), One);
    assert_eq!(plural_category(LanguageCode::Es, 2), Other);
    assert_eq!(plural_category(LanguageCode::Es, 1_000_000), Many);
    assert_eq!(plural_category(LanguageCode::Es, 1_500_000), Other);

    // 3-form Bosnian: Slavic one / few / other
    assert_eq!(
        supported_plural_categories(LanguageCode::Bs),
        &[One, Few, Other]
    );
    assert_eq!(plural_category(LanguageCode::Bs, 0), Other);
    assert_eq!(plural_category(LanguageCode::Bs, 1), One);
    assert_eq!(plural_category(LanguageCode::Bs, 2), Few);
    assert_eq!(plural_category(LanguageCode::Bs, 4), Few);
    assert_eq!(plural_category(LanguageCode::Bs, 5), Other);
    assert_eq!(plural_category(LanguageCode::Bs, 11), Other);
    assert_eq!(plural_category(LanguageCode::Bs, 12), Other);
    assert_eq!(plural_category(LanguageCode::Bs, 14), Other);
    assert_eq!(plural_category(LanguageCode::Bs, 21), One);
    assert_eq!(plural_category(LanguageCode::Bs, 22), Few);
    assert_eq!(plural_category(LanguageCode::Bs, 101), One);
    assert_eq!(plural_category(LanguageCode::Bs, 111), Other);

    // 4-form Russian: one / few / many / other
    assert_eq!(
        supported_plural_categories(LanguageCode::Ru),
        &[One, Few, Many, Other]
    );
    assert_eq!(plural_category(LanguageCode::Ru, 0), Many);
    assert_eq!(plural_category(LanguageCode::Ru, 1), One);
    assert_eq!(plural_category(LanguageCode::Ru, 2), Few);
    assert_eq!(plural_category(LanguageCode::Ru, 4), Few);
    assert_eq!(plural_category(LanguageCode::Ru, 5), Many);
    assert_eq!(plural_category(LanguageCode::Ru, 11), Many);
    assert_eq!(plural_category(LanguageCode::Ru, 12), Many);
    assert_eq!(plural_category(LanguageCode::Ru, 14), Many);
    assert_eq!(plural_category(LanguageCode::Ru, 21), One);
    assert_eq!(plural_category(LanguageCode::Ru, 22), Few);
    assert_eq!(plural_category(LanguageCode::Ru, 25), Many);
    assert_eq!(plural_category(LanguageCode::Ru, 100), Many);
    assert_eq!(plural_category(LanguageCode::Ru, 101), One);

    // 6-form Arabic: zero / one / two / few / many / other
    assert_eq!(
        supported_plural_categories(LanguageCode::Ar),
        &[Zero, One, Two, Few, Many, Other]
    );
    assert_eq!(plural_category(LanguageCode::Ar, 0), Zero);
    assert_eq!(plural_category(LanguageCode::Ar, 1), One);
    assert_eq!(plural_category(LanguageCode::Ar, 2), Two);
    assert_eq!(plural_category(LanguageCode::Ar, 3), Few);
    assert_eq!(plural_category(LanguageCode::Ar, 10), Few);
    assert_eq!(plural_category(LanguageCode::Ar, 11), Many);
    assert_eq!(plural_category(LanguageCode::Ar, 99), Many);
    assert_eq!(plural_category(LanguageCode::Ar, 100), Other);
    assert_eq!(plural_category(LanguageCode::Ar, 101), Other);
    assert_eq!(plural_category(LanguageCode::Ar, 102), Other);
    assert_eq!(plural_category(LanguageCode::Ar, 103), Few);
    assert_eq!(plural_category(LanguageCode::Ar, 110), Few);
    assert_eq!(plural_category(LanguageCode::Ar, 111), Many);
    assert_eq!(plural_category(LanguageCode::Ar, 1000), Other);

    // Overflow safety at i64::MIN (|i64::MIN| ends in 08 -> Arabic `Few`)
    assert_eq!(plural_category(LanguageCode::En, i64::MIN), Other);
    assert_eq!(plural_category(LanguageCode::Ar, i64::MIN), Few);
}

#[test]
fn localized_number_digit_decimal_and_duration_formatting() {
    // Standard 3-digit grouping & localized digits
    assert_eq!(format_number(LanguageCode::En, 0), "0");
    assert_eq!(format_number(LanguageCode::Ar, 0), "٠");
    assert_eq!(format_number(LanguageCode::En, 999), "999");
    assert_eq!(format_number(LanguageCode::En, 1_000), "1,000");
    assert_eq!(format_number(LanguageCode::En, 1_234_567), "1,234,567");
    assert_eq!(format_number(LanguageCode::En, -6236), "-6,236");
    assert_eq!(
        format_number(LanguageCode::En, i64::MIN),
        "-9,223,372,036,854,775,808"
    );
    assert_eq!(format_number(LanguageCode::Id, 6236), "6.236");
    assert_eq!(format_number(LanguageCode::Tr, 1_234_567), "1.234.567");
    assert_eq!(
        format_number(LanguageCode::Fr, 1_234_567),
        "1\u{00A0}234\u{00A0}567"
    );
    assert_eq!(format_number(LanguageCode::Ar, 6236), "٦٬٢٣٦");
    assert_eq!(format_number(LanguageCode::Fa, 1_234_567), "۱٬۲۳۴٬۵۶۷");

    // South Asian lakh/crore grouping (2-digit secondary grouping)
    assert_eq!(format_number(LanguageCode::Bn, 100_000), "১,০০,০০০");
    assert_eq!(format_number(LanguageCode::Bn, 1_234_567), "১২,৩৪,৫৬৭");
    assert_eq!(format_number(LanguageCode::Hi, 10_000_000), "१,००,००,०००");
    assert_eq!(format_number(LanguageCode::Hi, 1_234_567), "१२,३४,५६७");
    assert_eq!(format_number(LanguageCode::Ml, 1_234_567), "12,34,567");
    assert_eq!(format_number(LanguageCode::Ta, 1_234_567), "12,34,567");
    assert_eq!(format_number(LanguageCode::Bn, 6236), "৬,২৩৬");
    assert_eq!(format_number(LanguageCode::Bn, 100), "১০০");

    // Digit localization in arbitrary strings (e.g. verse keys)
    assert_eq!(localize_digits(LanguageCode::En, "2:255"), "2:255");
    assert_eq!(localize_digits(LanguageCode::Ar, "2:255"), "٢:٢٥٥");
    assert_eq!(localize_digits(LanguageCode::Fa, "2:255"), "۲:۲۵۵");
    assert_eq!(localize_digits(LanguageCode::Bn, "2:255"), "২:২৫৫");
    assert_eq!(localize_digits(LanguageCode::Hi, "2:255"), "२:२५५");

    // Decimal formatting
    assert_eq!(format_decimal(LanguageCode::En, 1234.5, 2), "1,234.50");
    assert_eq!(
        format_decimal(LanguageCode::Fr, 1234.5, 2),
        "1\u{00A0}234,50"
    );
    assert_eq!(format_decimal(LanguageCode::Ar, 1234.5, 1), "١٬٢٣٤٫٥");
    assert_eq!(format_decimal(LanguageCode::En, f64::NAN, 2), "NaN");

    // Duration formatting
    assert_eq!(format_duration(LanguageCode::En, 0), "0:00");
    assert_eq!(format_duration(LanguageCode::En, 65), "1:05");
    assert_eq!(format_duration(LanguageCode::En, 3661), "1:01:01");
    assert_eq!(format_duration(LanguageCode::Ar, 65), "١:٠٥");
    assert_eq!(format_duration(LanguageCode::Ar, 3661), "١:٠١:٠١");
    assert_eq!(format_duration(LanguageCode::Fa, 125), "۲:۰۵");
    assert_eq!(format_duration(LanguageCode::Bn, 125), "২:০৫");
    assert_eq!(format_duration(LanguageCode::Hi, 125), "२:०५");
}

#[test]
fn in_memory_locale_store_plurals_interpolation_fallback_and_memory_bound() {
    let store = LocaleStore::in_memory(LanguageCode::Ar);

    let en_common = r#"{
        "actions": { "save": "Save", "onlyEnglish": "English Only" },
        "labels": { "surahNumber": "Surah {{number}}", "range": "{{from}} to {{to}}" },
        "counts": {
            "ayahs_one": "{{count}} ayah",
            "ayahs_other": "{{count}} ayahs"
        }
    }"#;
    let ar_common = r#"{
        "actions": { "save": "حفظ" },
        "labels": { "surahNumber": "سورة {{number}}" },
        "counts": {
            "ayahs_zero": "لا توجد آيات",
            "ayahs_one": "آية واحدة",
            "ayahs_two": "آيتان",
            "ayahs_few": "{{count}} آيات",
            "ayahs_many": "{{count}} آية",
            "ayahs_other": "{{count}} آية"
        }
    }"#;

    assert!(
        store
            .load_namespace_json(LanguageCode::En, "common", en_common)
            .is_ok()
    );
    assert!(
        store
            .load_namespace_json(LanguageCode::Ar, "common", ar_common)
            .is_ok()
    );

    // Attempting to load a third language while Ar is active is rejected.
    assert!(
        store
            .load_namespace_json(LanguageCode::Fr, "common", "{}")
            .is_err()
    );
    assert_eq!(
        store.loaded_languages(),
        vec![LanguageCode::En, LanguageCode::Ar]
    );

    // Direct lookup, default namespace, interpolation, and English fallback
    assert_eq!(store.t("common:actions.save"), "حفظ");
    assert_eq!(store.t("actions.save"), "حفظ");
    assert_eq!(store.t("common:actions.onlyEnglish"), "English Only");
    assert_eq!(store.t("common:missing.key"), "common:missing.key");
    assert_eq!(
        store.t_with("common:labels.surahNumber", &[("number", "٢")]),
        "سورة ٢"
    );
    assert_eq!(
        store.t_with("common:labels.range", &[("from", "1"), ("to", "7")]),
        "1 to 7"
    );

    // All 6 Arabic plural forms with auto-localized `{{count}}`
    assert_eq!(store.t_plural("common:counts.ayahs", 0, &[]), "لا توجد آيات");
    assert_eq!(store.t_plural("common:counts.ayahs", 1, &[]), "آية واحدة");
    assert_eq!(store.t_plural("common:counts.ayahs", 2, &[]), "آيتان");
    assert_eq!(store.t_plural("common:counts.ayahs", 5, &[]), "٥ آيات");
    assert_eq!(store.t_plural("common:counts.ayahs", 15, &[]), "١٥ آية");
    assert_eq!(store.t_plural("common:counts.ayahs", 100, &[]), "١٠٠ آية");

    // Switching language evicts Arabic immediately so at most en + active stay loaded
    store.set_active_language(LanguageCode::Fr);
    assert_eq!(store.loaded_languages(), vec![LanguageCode::En]);
    assert_eq!(store.t("common:actions.save"), "Save");
    assert_eq!(store.t_plural("common:counts.ayahs", 1, &[]), "1 ayah");
    assert_eq!(store.t_plural("common:counts.ayahs", 7, &[]), "7 ayahs");

    // Helper checks
    assert_eq!(
        split_namespace_key("reader:search.title"),
        ("reader", "search.title")
    );
    assert_eq!(
        split_namespace_key("actions.save"),
        ("common", "actions.save")
    );
    assert_eq!(
        interpolate("Hello {{ name, uppercase }}!", &[("name", "Omar")]),
        "Hello Omar!"
    );
    assert_eq!(
        interpolate("Keep {{missing}}", &[("a", "b")]),
        "Keep {{missing}}"
    );
}

#[test]
fn glossary_bans_ayah_in_id_ms_and_enforces_sacred_terminology() {
    assert!(!all_sacred_terms().is_empty());
    assert!(sacred_term("ayah").is_some());
    assert!(sacred_term("allah").is_some());
    assert!(sacred_term("hizb").is_some());

    // CRITICAL TRAP: "Ayah" / "Ayahs" forbidden in Indonesian & Malay
    for lang in [LanguageCode::Id, LanguageCode::Ms] {
        let bad = check_translation(lang, "counts.ayahs", "5 ayahs", "5 Ayah");
        assert!(has_errors(&bad));
        assert_eq!(bad[0].term_id, "ayah");
        assert_eq!(bad[0].severity, Severity::Error);

        // Correct "Ayat" passes with zero violations
        let good = check_translation(lang, "counts.ayahs", "5 ayahs", "5 Ayat");
        assert!(good.is_empty());

        // Whole-word matching avoids false positive on substring "Hidayah"
        let no_false_pos = check_translation(lang, "theme.guidance", "Guidance", "Hidayah");
        assert!(no_false_pos.is_empty());
    }

    // Surah mistranslation checks
    assert!(has_errors(&check_translation(
        LanguageCode::Id,
        "terms.surah",
        "Surah",
        "Bab"
    )));
    assert!(has_errors(&check_translation(
        LanguageCode::Fr,
        "terms.surah",
        "Surah",
        "Chapitre"
    )));
    assert!(has_errors(&check_translation(
        LanguageCode::Tr,
        "terms.surah",
        "Surah",
        "Bölüm"
    )));

    // Hizb mistranslation checks (political party)
    assert!(has_errors(&check_translation(
        LanguageCode::Id,
        "terms.hizb",
        "Hizb 1",
        "Partai 1"
    )));
    assert!(has_errors(&check_translation(
        LanguageCode::Bn,
        "terms.hizb",
        "Hizb",
        "দল"
    )));
    assert!(has_errors(&check_translation(
        LanguageCode::Ur,
        "terms.hizb",
        "Hizb",
        "پارٹی"
    )));
    assert!(has_errors(&check_translation(
        LanguageCode::De,
        "terms.hizb",
        "Hizb",
        "Party"
    )));

    // Tajweed / Tafsir / Mushaf / Malay Adhkar / Bengali Qira'at / Bayaan brand
    assert!(has_errors(&check_translation(
        LanguageCode::Tr,
        "study.tajweed",
        "Tajweed rules",
        "Tajweed kuralları"
    )));
    assert!(has_errors(&check_translation(
        LanguageCode::Tr,
        "study.tafsir",
        "Tafseer",
        "Tafsir"
    )));
    assert!(has_errors(&check_translation(
        LanguageCode::Id,
        "terms.mushaf",
        "Open Mushaf",
        "Buka Buku"
    )));

    let ms_dhikr = check_translation(
        LanguageCode::Ms,
        "terms.adhkar",
        "Morning Adhkar",
        "Dzikir Pagi",
    );
    assert_eq!(ms_dhikr.len(), 1);
    assert_eq!(ms_dhikr[0].severity, Severity::Warning);

    let bn_qiraat = check_translation(LanguageCode::Bn, "terms.qiraat", "Qira'at", "কিরাত");
    assert_eq!(bn_qiraat.len(), 1);
    assert_eq!(bn_qiraat[0].severity, Severity::Warning);

    let fr_brand = check_translation(
        LanguageCode::Fr,
        "app.about",
        "About Bayaan",
        "À propos de l'explication",
    );
    assert_eq!(fr_brand.len(), 1);
    assert_eq!(fr_brand[0].severity, Severity::Warning);

    // Locale map batch check & placeholder parity
    let mut en_map = BTreeMap::new();
    en_map.insert("terms.ayah".to_owned(), "Ayah".to_owned());
    en_map.insert("terms.surah".to_owned(), "Surah".to_owned());
    let mut id_map = BTreeMap::new();
    id_map.insert("terms.ayah".to_owned(), "Ayah".to_owned());
    id_map.insert("terms.surah".to_owned(), "Surah".to_owned());
    let map_violations = check_locale_map(LanguageCode::Id, &en_map, &id_map);
    assert_eq!(map_violations.len(), 1);
    assert_eq!(map_violations[0].key, "terms.ayah");

    assert_eq!(
        extract_placeholders("Surah {{name}} ({{count, number}})"),
        vec!["count".to_owned(), "name".to_owned()]
    );
    assert!(check_placeholder_parity(
        "{{count}} surahs",
        "سورة واحدة",
        true
    ));
    assert!(!check_placeholder_parity("Surah {{number}}", "سورة", false));
}

#[test]
fn integration_loads_real_assets_linked_locales_lazily_if_present() {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let candidates = [
        manifest_dir.join("../../assets-linked/locales/i18n-locales"),
        manifest_dir.join("../../assets-linked/i18n/locales"),
    ];
    let Some(locales_dir) = candidates.into_iter().find(|p| p.is_dir()) else {
        return;
    };

    let store = match LocaleStore::from_directory(&locales_dir, LanguageCode::Ar) {
        Ok(s) => s,
        Err(err) => panic!("failed to open {}: {err}", locales_dir.display()),
    };

    // Truly lazy: nothing loaded on construction!
    assert!(store.loaded_languages().is_empty());

    // First lookup loads ONLY "common" in Arabic (and never touches other namespaces or languages).
    assert_eq!(store.t("common:actions.save"), "حفظ");
    assert_eq!(store.loaded_languages(), vec![LanguageCode::Ar]);
    assert_eq!(store.loaded_namespaces(LanguageCode::Ar), vec!["common"]);
    assert!(store.loaded_namespaces(LanguageCode::En).is_empty());

    // Arabic 6-form plural resolution against real `ar/common.json`
    assert_eq!(store.t_plural("common:counts.surahs", 0, &[]), "لا توجد سور");
    assert_eq!(store.t_plural("common:counts.surahs", 1, &[]), "سورة واحدة");
    assert_eq!(store.t_plural("common:counts.surahs", 2, &[]), "سورتان");
    assert_eq!(store.t_plural("common:counts.surahs", 5, &[]), "٥ سور");
    assert_eq!(store.t_plural("common:counts.surahs", 15, &[]), "١٥ سورة");
    assert_eq!(store.t_plural("common:counts.surahs", 100, &[]), "١٠٠ سورة");

    // Interpolation against real `ar/common.json`
    assert_eq!(
        store.t_with("common:labels.surahNumber", &[("number", "٢")]),
        "سورة ٢"
    );

    // Missing key triggers lazy fallback load of `en/common.json` only
    assert_eq!(store.t("common:nonexistent.key"), "common:nonexistent.key");
    assert_eq!(
        store.loaded_languages(),
        vec![LanguageCode::En, LanguageCode::Ar]
    );

    // Verify all present namespaces load cleanly in English & Arabic (8 on `develop`, 9 when
    // optional `hifz.json` is also present).
    let expected_en = NAMESPACES
        .iter()
        .filter(|ns| locales_dir.join("en").join(format!("{ns}.json")).is_file())
        .count();
    let expected_ar = NAMESPACES
        .iter()
        .filter(|ns| locales_dir.join("ar").join(format!("{ns}.json")).is_file())
        .count();
    assert!(
        expected_en >= 8,
        "expected at least 8 core English namespaces, found {expected_en}"
    );
    assert_eq!(expected_en, expected_ar);
    for ns in NAMESPACES {
        assert!(
            store.preload_namespace(ns).is_ok(),
            "failed preloading namespace {ns}"
        );
    }
    assert_eq!(store.loaded_namespaces(LanguageCode::En).len(), expected_en);
    assert_eq!(store.loaded_namespaces(LanguageCode::Ar).len(), expected_ar);

    // Run glossary QA check against real `en/common.json` & `ar/common.json`
    let en_raw = match std::fs::read_to_string(locales_dir.join("en/common.json")) {
        Ok(s) => s,
        Err(err) => panic!("failed to read en/common.json: {err}"),
    };
    let ar_raw = match std::fs::read_to_string(locales_dir.join("ar/common.json")) {
        Ok(s) => s,
        Err(err) => panic!("failed to read ar/common.json: {err}"),
    };
    let en_flat: BTreeMap<String, String> = match bayaan_i18n::parse_and_flatten_json(&en_raw) {
        Ok(m) => m.into_iter().collect(),
        Err(err) => panic!("failed to parse en/common.json: {err}"),
    };
    let ar_flat: BTreeMap<String, String> = match bayaan_i18n::parse_and_flatten_json(&ar_raw) {
        Ok(m) => m.into_iter().collect(),
        Err(err) => panic!("failed to parse ar/common.json: {err}"),
    };
    let violations = check_locale_map(LanguageCode::Ar, &en_flat, &ar_flat);
    assert!(
        !has_errors(&violations),
        "unexpected Arabic glossary errors: {violations:?}"
    );

    // Switching active language to French drops Arabic bundles from memory immediately
    store.set_active_language(LanguageCode::Fr);
    assert_eq!(store.loaded_languages(), vec![LanguageCode::En]);
    // Falls back cleanly to English when `fr/` is not yet present on disk
    assert_eq!(store.t("common:actions.save"), "Save");
    assert_eq!(store.t_plural("common:counts.surahs", 1, &[]), "1 surah");
    assert_eq!(
        store.t_plural("common:counts.surahs", 114, &[]),
        "114 surahs"
    );
}

#[test]
fn bundled_en_ar_core_locales_have_complete_parity_and_replace_swift_localization() {
    use bayaan_i18n::{
        CORE_NAMESPACES, IOS_SHIPPED_LANGUAGES, UiFontStrategy, audit_en_ar_parity,
        bundled_locale_json, parse_and_flatten_json,
    };

    assert_eq!(IOS_SHIPPED_LANGUAGES, [LanguageCode::En, LanguageCode::Ar]);
    assert_eq!(
        language_config(LanguageCode::En).ui_font,
        UiFontStrategy::Manrope
    );
    assert_eq!(
        language_config(LanguageCode::Ar).ui_font,
        UiFontStrategy::PlexSansArabic
    );
    assert!(language_config(LanguageCode::Ar).is_rtl());
    assert!(!language_config(LanguageCode::En).is_rtl());
    assert_eq!(language_config(LanguageCode::Ar).digits_code(), "arab");
    assert_eq!(
        language_config(LanguageCode::En).recommended_content(),
        (Some("clear-quran"), Some(169))
    );
    assert_eq!(
        language_config(LanguageCode::Ar).recommended_content(),
        (None, Some(16))
    );

    // Every single one of the 8 core namespaces must have 100% en/ar parity.
    let reports = match audit_en_ar_parity() {
        Ok(r) => r,
        Err(err) => panic!("audit_en_ar_parity failed: {err}"),
    };
    assert_eq!(reports.len(), CORE_NAMESPACES.len());
    for report in &reports {
        assert!(
            report.is_clean(),
            "en/ar parity drift in namespace {}: missing_in_ar={:?}, unexpected_in_ar={:?}, incomplete_ar_plurals={:?}, placeholder_mismatches={:?}",
            report.namespace,
            report.missing_in_ar,
            report.unexpected_in_ar,
            report.incomplete_ar_plurals,
            report.placeholder_mismatches
        );
        assert!(report.en_key_count > 0);
        assert!(report.ar_key_count >= report.en_key_count);

        // Verify zero Arabic glossary errors across every core namespace.
        let en_raw = match bundled_locale_json(LanguageCode::En, &report.namespace) {
            Some(s) => s,
            None => panic!("missing en/{}", report.namespace),
        };
        let ar_raw = match bundled_locale_json(LanguageCode::Ar, &report.namespace) {
            Some(s) => s,
            None => panic!("missing ar/{}", report.namespace),
        };
        let en_flat: BTreeMap<String, String> = match parse_and_flatten_json(en_raw) {
            Ok(m) => m.into_iter().collect(),
            Err(err) => panic!("parse en/{} failed: {err}", report.namespace),
        };
        let ar_flat: BTreeMap<String, String> = match parse_and_flatten_json(ar_raw) {
            Ok(m) => m.into_iter().collect(),
            Err(err) => panic!("parse ar/{} failed: {err}", report.namespace),
        };
        let violations = check_locale_map(LanguageCode::Ar, &en_flat, &ar_flat);
        assert!(
            !has_errors(&violations),
            "Arabic glossary error in {}: {violations:?}",
            report.namespace
        );
    }

    // Zero-I/O bundled store stays lazy, respects the 2-language memory bound,
    // and resolves all 14 readingTheme names + origin/develop M1 strings in both en and ar.
    let store = LocaleStore::bundled_en_ar(LanguageCode::Ar);
    assert!(store.loaded_languages().is_empty());

    for theme_key in [
        "content:readingThemes.default",
        "content:readingThemes.parchment",
        "content:readingThemes.white",
        "content:readingThemes.sage",
        "content:readingThemes.rose",
        "content:readingThemes.cool",
        "content:readingThemes.sand",
        "content:readingThemes.darkDefault",
        "content:readingThemes.darkSepia",
        "content:readingThemes.oled",
        "content:readingThemes.darkSage",
        "content:readingThemes.charcoal",
        "content:readingThemes.indigo",
        "content:readingThemes.darkAmber",
    ] {
        let ar_val = store.t(theme_key);
        assert_ne!(
            ar_val, theme_key,
            "missing Arabic readingTheme key {theme_key}"
        );
    }

    // M1 develop-ref strings that were missing in older assets-linked snapshots:
    assert_ne!(
        store.t("home:browse.browseRecitersForSurah"),
        "home:browse.browseRecitersForSurah"
    );
    assert_ne!(
        store.t("settings:defaultReciter.changeHeader"),
        "settings:defaultReciter.changeHeader"
    );
    assert_eq!(store.loaded_languages(), vec![LanguageCode::Ar]);

    store.set_active_language(LanguageCode::En);
    assert_eq!(store.loaded_languages(), Vec::<LanguageCode>::new());
    assert_eq!(store.t("content:readingThemes.default"), "Cream");
    assert_eq!(store.t("content:readingThemes.darkDefault"), "Dark Navy");
    assert_eq!(store.t("content:readingThemes.oled"), "True Black");
    assert_eq!(
        store.t_with(
            "home:browse.browseRecitersForSurah",
            &[("surah", "Al-Kahf")]
        ),
        "Browse Reciters - Al-Kahf"
    );
}
