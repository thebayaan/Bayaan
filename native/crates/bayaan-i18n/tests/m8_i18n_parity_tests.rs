#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

use std::collections::BTreeMap;

use bayaan_i18n::{
    BUNDLED_LOCALE_SHA256, CORE_NAMESPACES, EXPECTED_AR_LEAF_KEYS, EXPECTED_EN_AR_BASE_KEYS,
    EXPECTED_EN_LEAF_KEYS, EXPECTED_NAMESPACE_COUNTS, IOS_SHIPPED_LANGUAGES, LanguagePreference,
    LocaleStore, NATIVE_NAMESPACE, PluralCategory, audit_en_ar_parity, audit_namespace,
    bundled_locale_json, bundled_locale_sha256, default_show_english_reading_aids,
    default_show_transliteration, interpolate, is_rtl_language, language_change_requires_restart,
    latin_letter_spacing, plural_category, resolve_device_language, resolve_language_preference,
    resolve_shipped_language, split_namespace_key,
};
use bayaan_models::LanguageCode;

/// Pure-Rust FIPS 180-4 SHA-256 helper (zero external crates, zero `unsafe`) used to verify
/// all 16 embedded `en`/`ar` JSON files against pinned `m8_fixtures/MANIFEST.json` digests.
fn sha256_hex(data: &[u8]) -> String {
    const K: [u32; 64] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
        0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
        0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
        0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
        0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
        0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
        0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
        0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
        0xc67178f2,
    ];

    let mut h: [u32; 8] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
        0x5be0cd19,
    ];

    let bit_len = (data.len() as u64).wrapping_mul(8);
    let mut padded = Vec::with_capacity(data.len() + 72);
    padded.extend_from_slice(data);
    padded.push(0x80);
    while (padded.len() % 64) != 56 {
        padded.push(0);
    }
    padded.extend_from_slice(&bit_len.to_be_bytes());

    for chunk in padded.as_chunks::<64>().0 {
        let mut w = [0u32; 64];
        for (i, word) in chunk.as_chunks::<4>().0.iter().enumerate() {
            w[i] = u32::from_be_bytes(*word);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }

        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh] = h;
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ ((!e) & g);
            let temp1 = hh
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(K[i])
                .wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let temp2 = s0.wrapping_add(maj);

            hh = g;
            g = f;
            f = e;
            e = d.wrapping_add(temp1);
            d = c;
            c = b;
            b = a;
            a = temp1.wrapping_add(temp2);
        }

        h[0] = h[0].wrapping_add(a);
        h[1] = h[1].wrapping_add(b);
        h[2] = h[2].wrapping_add(c);
        h[3] = h[3].wrapping_add(d);
        h[4] = h[4].wrapping_add(e);
        h[5] = h[5].wrapping_add(f);
        h[6] = h[6].wrapping_add(g);
        h[7] = h[7].wrapping_add(hh);
    }

    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(64);
    for word in h {
        for byte in word.to_be_bytes() {
            out.push(HEX[(byte >> 4) as usize] as char);
            out.push(HEX[(byte & 0x0f) as usize] as char);
        }
    }
    out
}

#[test]
fn all_16_bundled_locale_files_match_pinned_sha256_and_develop_ref_verbatim() {
    assert_eq!(BUNDLED_LOCALE_SHA256.len(), 16);
    assert_eq!(CORE_NAMESPACES.len(), 8);

    let develop_ref_locales = std::env::var("BAYAAN_DEVELOP_REF_DIR")
        .ok()
        .filter(|v| !v.is_empty() && v != "__MISSING__")
        .map(std::path::PathBuf::from)
        .or_else(|| {
            std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                .parent()
                .and_then(|p| p.parent())
                .and_then(|p| p.parent())
                .map(|p| {
                    if p.join("i18n/locales").is_dir() {
                        p.to_path_buf()
                    } else {
                        p.join("Bayaan")
                    }
                })
        })
        .unwrap_or_default()
        .join("i18n/locales");

    for &(lang, ns, expected_sha) in &BUNDLED_LOCALE_SHA256 {
        let Some(embedded_json) = bundled_locale_json(lang, ns) else {
            panic!("missing bundled locale JSON for {lang:?}/{ns}");
        };
        assert_eq!(
            bundled_locale_sha256(lang, ns),
            Some(expected_sha),
            "bundled_locale_sha256 lookup mismatch for {lang:?}/{ns}"
        );
        let actual_sha = sha256_hex(embedded_json.as_bytes());
        assert_eq!(
            actual_sha, expected_sha,
            "SHA-256 mismatch for embedded {:?}/{ns}.json",
            lang
        );

        // When develop-ref worktree is present on disk, verify byte-for-byte identity too.
        let ref_file = develop_ref_locales
            .join(lang.as_bcp47())
            .join(format!("{ns}.json"));
        if ref_file.is_file() {
            let ref_bytes = match std::fs::read(&ref_file) {
                Ok(b) => b,
                Err(err) => panic!("failed reading {}: {err}", ref_file.display()),
            };
            assert_eq!(
                embedded_json.as_bytes(),
                ref_bytes.as_slice(),
                "embedded {:?}/{ns}.json diverged from develop-ref",
                lang
            );
        }
    }
}

#[test]
fn exact_1741_base_1786_en_leaf_and_1966_ar_leaf_key_parity_per_namespace() {
    let reports = match audit_en_ar_parity() {
        Ok(r) => r,
        Err(err) => panic!("audit_en_ar_parity failed: {err}"),
    };
    assert_eq!(reports.len(), 8);

    let by_ns: BTreeMap<&str, &bayaan_i18n::LocaleParityReport> =
        reports.iter().map(|r| (r.namespace.as_str(), r)).collect();

    let mut total_base = 0usize;
    let mut total_en = 0usize;
    let mut total_ar = 0usize;

    for &(ns, exp_base, exp_en, exp_ar) in &EXPECTED_NAMESPACE_COUNTS {
        let Some(rep) = by_ns.get(ns) else {
            panic!("missing parity report for namespace '{ns}'");
        };
        assert!(
            rep.is_clean(),
            "parity issues in '{ns}': missing={:?}, unexpected={:?}, incomplete_plurals={:?}, placeholders={:?}",
            rep.missing_in_ar,
            rep.unexpected_in_ar,
            rep.incomplete_ar_plurals,
            rep.placeholder_mismatches
        );
        assert_eq!(
            rep.base_key_count, exp_base,
            "base key count drift in '{ns}'"
        );
        assert_eq!(rep.en_key_count, exp_en, "en leaf count drift in '{ns}'");
        assert_eq!(rep.ar_key_count, exp_ar, "ar leaf count drift in '{ns}'");
        total_base += rep.base_key_count;
        total_en += rep.en_key_count;
        total_ar += rep.ar_key_count;
    }

    assert_eq!(total_base, EXPECTED_EN_AR_BASE_KEYS);
    assert_eq!(total_en, EXPECTED_EN_LEAF_KEYS);
    assert_eq!(total_ar, EXPECTED_AR_LEAF_KEYS);
    assert_eq!(total_base, 1_741);
    assert_eq!(total_en, 1_786);
    assert_eq!(total_ar, 1_966);
}

#[test]
fn lookup_interpolation_arabic_6_form_plurals_fallback_and_rtl_predicates() {
    // 1. Both {{var}} and {var} interpolation work and preserve unknown placeholders.
    assert_eq!(
        interpolate(
            "Surah {{name}} ({{num}})",
            &[("name", "Al-Kahf"), ("num", "18")]
        ),
        "Surah Al-Kahf (18)"
    );
    assert_eq!(
        interpolate(
            "Surah {name} ({num})",
            &[("name", "Al-Kahf"), ("num", "18")]
        ),
        "Surah Al-Kahf (18)"
    );
    assert_eq!(
        interpolate("Keep {{unknown}} and {missing} safe", &[("other", "x")]),
        "Keep {{unknown}} and {missing} safe"
    );

    // 2. Namespace:key and default dotted key lookup
    assert_eq!(
        split_namespace_key("settings:storage.otherApps"),
        ("settings", "storage.otherApps")
    );
    assert_eq!(
        split_namespace_key("language.title"),
        ("common", "language.title")
    );

    let store = LocaleStore::bundled_en_ar(LanguageCode::Ar);
    assert!(store.is_rtl());
    assert_eq!(store.t("common:tabs.settings"), "الإعدادات");
    assert_eq!(store.t("tabs.settings"), "الإعدادات");
    assert_eq!(store.t("settings:layout.mushafSettings"), "إعدادات المصحف");
    assert_eq!(store.t("settings:layout.readingTheme"), "سمة القراءة");
    assert_eq!(store.t("settings:layout.storage"), "التخزين");
    assert_eq!(store.t("settings:layout.credits"), "شكر وتقدير");
    assert_eq!(store.t("settings:layout.whatsNew"), "ما الجديد");

    // Digit localization post-process helper vs raw preservation (e.g., CC BY 4.0)
    assert_eq!(
        store.t_with_localized("common:labels.surahNumber", &[("number", "114")]),
        "سورة ١١٤"
    );
    let masaq_raw = store.t("settings:credits.items.masaq");
    assert!(
        masaq_raw.contains("4.0"),
        "raw lookup must keep Latin digits in license text: {masaq_raw}"
    );

    // 3. Arabic 6-form CLDR plurals against real bundled `ar/common.json`
    assert_eq!(plural_category(LanguageCode::Ar, 0), PluralCategory::Zero);
    assert_eq!(plural_category(LanguageCode::Ar, 1), PluralCategory::One);
    assert_eq!(plural_category(LanguageCode::Ar, 2), PluralCategory::Two);
    assert_eq!(plural_category(LanguageCode::Ar, 3), PluralCategory::Few);
    assert_eq!(plural_category(LanguageCode::Ar, 10), PluralCategory::Few);
    assert_eq!(plural_category(LanguageCode::Ar, 11), PluralCategory::Many);
    assert_eq!(plural_category(LanguageCode::Ar, 99), PluralCategory::Many);
    assert_eq!(
        plural_category(LanguageCode::Ar, 100),
        PluralCategory::Other
    );

    assert_eq!(store.t_plural("common:counts.surahs", 0, &[]), "لا توجد سور");
    assert_eq!(store.t_plural("common:counts.surahs", 1, &[]), "سورة واحدة");
    assert_eq!(store.t_plural("common:counts.surahs", 2, &[]), "سورتان");
    assert_eq!(store.t_plural("common:counts.surahs", 5, &[]), "٥ سور");
    assert_eq!(store.t_plural("common:counts.surahs", 15, &[]), "١٥ سورة");
    assert_eq!(store.t_plural("common:counts.surahs", 100, &[]), "١٠٠ سورة");

    // 4. Empty string in active locale falls back cleanly to English (`returnEmptyString: false`)
    let mem = LocaleStore::in_memory(LanguageCode::Ar);
    assert!(
        mem.load_namespace_json(LanguageCode::En, "common", r#"{"k":"English fallback"}"#)
            .is_ok()
    );
    assert!(
        mem.load_namespace_json(LanguageCode::Ar, "common", r#"{"k":""}"#)
            .is_ok()
    );
    assert_eq!(mem.t("common:k"), "English fallback");

    // Missing language falls back cleanly to English
    store.set_active_language(LanguageCode::En);
    assert!(!store.is_rtl());
    assert_eq!(store.t("settings:layout.storage"), "Storage");
    store.set_active_language(LanguageCode::Fr);
    assert!(!store.is_rtl());
    assert_eq!(store.t("settings:layout.storage"), "Storage");
}

#[test]
fn language_preference_resolution_rtl_and_reading_aid_defaults() {
    assert_eq!(
        LanguagePreference::parse("system"),
        LanguagePreference::System
    );
    assert_eq!(
        LanguagePreference::parse("SYSTEM"),
        LanguagePreference::System
    );
    assert_eq!(LanguagePreference::parse(""), LanguagePreference::System);
    assert_eq!(
        LanguagePreference::parse("ar"),
        LanguagePreference::Explicit(LanguageCode::Ar)
    );
    assert_eq!(
        LanguagePreference::parse("ar-SA"),
        LanguagePreference::Explicit(LanguageCode::Ar)
    );
    assert_eq!(
        LanguagePreference::parse("en-US"),
        LanguagePreference::Explicit(LanguageCode::En)
    );
    assert_eq!(
        LanguagePreference::parse_for_available("fr", &IOS_SHIPPED_LANGUAGES),
        LanguagePreference::System
    );
    assert_eq!(LanguagePreference::System.as_storage_str(), "system");
    assert_eq!(
        LanguagePreference::Explicit(LanguageCode::Ar).as_storage_str(),
        "ar"
    );

    // Device locale matching + English fallback
    assert_eq!(
        resolve_device_language(&["fr-FR", "ar-EG", "en-US"], &IOS_SHIPPED_LANGUAGES),
        LanguageCode::Ar
    );
    assert_eq!(
        resolve_device_language(&["fr-FR", "de-DE"], &IOS_SHIPPED_LANGUAGES),
        LanguageCode::En
    );
    assert_eq!(
        resolve_shipped_language(LanguagePreference::System, &["ar-SA"]),
        LanguageCode::Ar
    );
    assert_eq!(
        resolve_shipped_language(LanguagePreference::Explicit(LanguageCode::En), &["ar-SA"]),
        LanguageCode::En
    );
    assert_eq!(
        resolve_language_preference(
            LanguagePreference::Explicit(LanguageCode::Fr),
            &["ar-SA"],
            &IOS_SHIPPED_LANGUAGES,
        ),
        LanguageCode::Ar
    );

    // RTL predicate & reading aid defaults (`i18n/language.ts:64-85`)
    assert!(!is_rtl_language(LanguageCode::En));
    assert!(is_rtl_language(LanguageCode::Ar));
    assert!(is_rtl_language(LanguageCode::Ur));
    assert!(is_rtl_language(LanguageCode::Fa));

    assert!(default_show_english_reading_aids(LanguageCode::En));
    assert!(!default_show_english_reading_aids(LanguageCode::Ar));
    assert!(default_show_transliteration(LanguageCode::En));
    assert!(!default_show_transliteration(LanguageCode::Ar));
    assert!(!default_show_transliteration(LanguageCode::Ur));

    assert_eq!(latin_letter_spacing(LanguageCode::En, 1.2), 1.2);
    assert_eq!(latin_letter_spacing(LanguageCode::Ar, 1.2), 0.0);

    // Restart check
    assert!(language_change_requires_restart(
        LanguageCode::En,
        false,
        LanguagePreference::Explicit(LanguageCode::Ar),
        &["en-US"],
        &IOS_SHIPPED_LANGUAGES,
    ));
    assert!(!language_change_requires_restart(
        LanguageCode::En,
        false,
        LanguagePreference::System,
        &["en-US"],
        &IOS_SHIPPED_LANGUAGES,
    ));
    // Direction mismatch triggers restart even if resolved language matches current_language
    assert!(language_change_requires_restart(
        LanguageCode::Ar,
        false,
        LanguagePreference::Explicit(LanguageCode::Ar),
        &["ar-SA"],
        &IOS_SHIPPED_LANGUAGES,
    ));
}

#[test]
fn all_m8_settings_credits_onboarding_storage_and_theme_keys_resolve_in_en_and_ar() {
    let required_keys = [
        // Settings screens & sections
        "common:tabs.settings",
        "common:language.title",
        "common:language.description",
        "common:language.system",
        "common:language.iosNote",
        "common:language.restartNote",
        "settings:layout.mushafSettings",
        "settings:layout.readingTheme",
        "settings:layout.translations",
        "settings:layout.defaultReciter",
        "settings:layout.reciterChoice",
        "settings:layout.storage",
        "settings:layout.whatsNew",
        "settings:layout.about",
        "settings:layout.credits",
        "settings:index.appearance",
        "settings:index.analytics.section",
        "settings:index.analytics.title",
        "settings:index.analytics.description",
        "settings:readingTheme.disclosure",
        // Storage 5 categories + units
        "settings:storage.otherApps",
        "settings:storage.downloads",
        "common:terms.uploads",
        "settings:storage.cache",
        "settings:storage.free",
        "content:units.bytes",
        "content:units.kb",
        "content:units.mb",
        "content:units.gb",
        // Credits 6 sections
        "settings:credits.sections.quranData",
        "settings:credits.sections.audioSources",
        "settings:credits.sections.adhkarSources",
        "settings:credits.sections.designResources",
        "settings:credits.sections.openSource",
        "settings:credits.sections.specialThanks",
        // WhatsNewOnboarding 21 pages titles & descriptions
        "content:onboarding.welcome.title",
        "content:onboarding.welcome.subtitle",
        "content:onboarding.welcome.description",
        "content:onboarding.mushaf.title",
        "content:onboarding.highlighting.title",
        "content:onboarding.memorize.title",
        "content:onboarding.uploads.title",
        "content:onboarding.ambient.title",
        "content:onboarding.verseInteractions.title",
        "content:onboarding.adhkar.title",
        "content:onboarding.wbw.title",
        "content:onboarding.translations.title",
        "content:onboarding.themes.title",
        "content:onboarding.indopak.title",
        "content:onboarding.widgets.title",
        "content:onboarding.carplay.title",
        "content:onboarding.arabic.title",
        "content:onboarding.adhkarPlayback.title",
        "content:onboarding.mushaf1440.title",
        "content:onboarding.search.title",
        "content:onboarding.ipad.title",
        "content:onboarding.downloads.title",
        "content:onboarding.playlists.title",
        // Changelog sections
        "settings:changelog.features",
        "settings:changelog.improvements",
        "settings:changelog.fixes",
    ];

    for lang in [LanguageCode::En, LanguageCode::Ar] {
        let store = LocaleStore::bundled_en_ar(lang);
        for key in required_keys {
            let val = store.t(key);
            assert!(
                !val.is_empty() && val != key,
                "key '{key}' failed to resolve in {lang:?}"
            );
        }
    }
}

// @ai-start
#[test]
fn native_only_texts_exist_in_both_languages() -> Result<(), bayaan_models::BayaanError> {
    let report = audit_namespace(NATIVE_NAMESPACE)?;
    assert!(report.en_key_count > 0);
    assert!(report.is_clean(), "{report:?}");
    for lang in [LanguageCode::En, LanguageCode::Ar] {
        let text = LocaleStore::bundled_en_ar(lang).t("native:upgrade.failed");
        assert!(!text.is_empty() && !text.contains("upgrade.failed"));
    }
    Ok(())
}
// @ai-end
