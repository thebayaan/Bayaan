//! Embedded authoritative `en` and `ar` core locale bundles from `origin/develop`.
//!
//! Embedding the 8 core namespaces (`collection`, `common`, `content`, `home`,
//! `player`, `reader`, `settings`, `sheets`) ensures:
//! 1. Zero-I/O cold start when `LocaleStore::bundled_en_ar` is used (including `open_fast`).
//! 2. Complete `en` / `ar` key & placeholder parity across all M1 core strings so
//!    platform localization shims (`BayaanLocalization.swift`) can be removed cleanly.

use std::collections::{BTreeMap, BTreeSet};

use bayaan_models::{BayaanResult, LanguageCode};

use crate::glossary::check_placeholder_parity;
use crate::store::parse_and_flatten_json;

/// The 8 authoritative core namespaces shipped in `origin/develop` (`en` and `ar`).
pub const CORE_NAMESPACES: [&str; 8] = [
    "collection",
    "common",
    "content",
    "home",
    "player",
    "reader",
    "settings",
    "sheets",
];

/// Namespace for texts that only the native apps show (`native:upgrade.failed`).
///
/// The 8 core files are byte-identical copies of the React Native app's, so a native-only text
/// must not be added to them.
pub const NATIVE_NAMESPACE: &str = "native";

/// Authoritative M8 total base key count across all 8 core namespaces (`en`/`ar`).
pub const EXPECTED_EN_AR_BASE_KEYS: usize = 1_741;

/// Authoritative M8 total English leaf key count across all 8 core namespaces.
pub const EXPECTED_EN_LEAF_KEYS: usize = 1_786;

/// Authoritative M8 total Arabic leaf key count across all 8 core namespaces.
pub const EXPECTED_AR_LEAF_KEYS: usize = 1_966;

/// Expected `(namespace, base_keys, en_leaf_keys, ar_leaf_keys)` counts pinned by
/// `settings_i18n_contract_reference.json`.
pub const EXPECTED_NAMESPACE_COUNTS: [(&str, usize, usize, usize); 8] = [
    ("common", 121, 127, 151),
    ("home", 201, 210, 246),
    ("collection", 103, 111, 143),
    ("settings", 295, 295, 295),
    ("sheets", 386, 398, 446),
    ("player", 114, 119, 139),
    ("content", 421, 421, 421),
    ("reader", 100, 105, 125),
];

/// Pinned SHA-256 digests for all 16 embedded `en`/`ar` locale JSON files from
/// `origin/develop@e7495f2e` (`m8_fixtures/MANIFEST.json`).
pub const BUNDLED_LOCALE_SHA256: [(LanguageCode, &str, &str); 16] = [
    (
        LanguageCode::En,
        "common",
        "2a8966d927948bc69235d2273add2d456defe53adcffba2d3528f412e7e2533e",
    ),
    (
        LanguageCode::En,
        "home",
        "cf23bbd99ae36d2e370643c9c63b7e1e856b6fc71e7acd7c85065c41a8aabeea",
    ),
    (
        LanguageCode::En,
        "collection",
        "ee5e221d7519d4314cd5862637252baacf5842fb9640c08ff925c90875e02df8",
    ),
    (
        LanguageCode::En,
        "settings",
        "284b0fbff5b5d91991ce69ed1cc8a251a33bae4ab4ef924b0796c66c6edff327",
    ),
    (
        LanguageCode::En,
        "sheets",
        "29e75717580d3003987f090c48047906a1b61c2335d5e60b4b40b089a65dd41b",
    ),
    (
        LanguageCode::En,
        "player",
        "2a837df42e4e0de080758a268a53466d4f711151c78da92267c1be21ffb18a56",
    ),
    (
        LanguageCode::En,
        "content",
        "869f45a5723c8c14920275bea4a4fd4cba769cd79a7bfdb5ae7442d6b264cf14",
    ),
    (
        LanguageCode::En,
        "reader",
        "d12f4072033b740ac89d70edbb63f81d88d3b53a0356ac813041e60986d8c61e",
    ),
    (
        LanguageCode::Ar,
        "common",
        "7c33f1a3bc921da9d3507c208ae8fe1723edc5eb62fa6c20ce6f8aa0b1ed465a",
    ),
    (
        LanguageCode::Ar,
        "home",
        "f3de0cabbb9d8ad5692c3965a36b1c6abc15b967e18ca0c49689e5e1745e458e",
    ),
    (
        LanguageCode::Ar,
        "collection",
        "d576901f924f8d3f32f8a01f5b72bbcedc930540fbe6e4530e51b044b5a46ed2",
    ),
    (
        LanguageCode::Ar,
        "settings",
        "464ef7ce9a54b19d9564fea66bb142f0c9028aadf9727790bef224d455082291",
    ),
    (
        LanguageCode::Ar,
        "sheets",
        "55a1ac2f215932afe32ac08695a12679021231a19af7c0e61578dbce9fd5d1ad",
    ),
    (
        LanguageCode::Ar,
        "player",
        "c3768d468a8ea353d88c52b3a9a94f4e26c1d300585d8487297efb6f72121c7d",
    ),
    (
        LanguageCode::Ar,
        "content",
        "aaeb477c6db26be53c649d3b02304bcb3fbd1cb3884a596bf138f9f8392efaf5",
    ),
    (
        LanguageCode::Ar,
        "reader",
        "6ad32b405db6d3be1ab58f4cf62d5a114c07d59796aa0c0429e44ae53079c23f",
    ),
];

const EN_COLLECTION: &str = include_str!("../locales/en/collection.json");
const EN_COMMON: &str = include_str!("../locales/en/common.json");
const EN_CONTENT: &str = include_str!("../locales/en/content.json");
const EN_HOME: &str = include_str!("../locales/en/home.json");
const EN_NATIVE: &str = include_str!("../locales/en/native.json");
const EN_PLAYER: &str = include_str!("../locales/en/player.json");
const EN_READER: &str = include_str!("../locales/en/reader.json");
const EN_SETTINGS: &str = include_str!("../locales/en/settings.json");
const EN_SHEETS: &str = include_str!("../locales/en/sheets.json");

const AR_COLLECTION: &str = include_str!("../locales/ar/collection.json");
const AR_COMMON: &str = include_str!("../locales/ar/common.json");
const AR_CONTENT: &str = include_str!("../locales/ar/content.json");
const AR_HOME: &str = include_str!("../locales/ar/home.json");
const AR_NATIVE: &str = include_str!("../locales/ar/native.json");
const AR_PLAYER: &str = include_str!("../locales/ar/player.json");
const AR_READER: &str = include_str!("../locales/ar/reader.json");
const AR_SETTINGS: &str = include_str!("../locales/ar/settings.json");
const AR_SHEETS: &str = include_str!("../locales/ar/sheets.json");

/// Returns the embedded JSON text for `(lang, namespace)` when bundled (`en` / `ar`).
pub fn bundled_locale_json(lang: LanguageCode, namespace: &str) -> Option<&'static str> {
    match (lang, namespace) {
        (LanguageCode::En, "collection") => Some(EN_COLLECTION),
        (LanguageCode::En, "common") => Some(EN_COMMON),
        (LanguageCode::En, "content") => Some(EN_CONTENT),
        (LanguageCode::En, "home") => Some(EN_HOME),
        (LanguageCode::En, NATIVE_NAMESPACE) => Some(EN_NATIVE),
        (LanguageCode::En, "player") => Some(EN_PLAYER),
        (LanguageCode::En, "reader") => Some(EN_READER),
        (LanguageCode::En, "settings") => Some(EN_SETTINGS),
        (LanguageCode::En, "sheets") => Some(EN_SHEETS),
        (LanguageCode::Ar, "collection") => Some(AR_COLLECTION),
        (LanguageCode::Ar, "common") => Some(AR_COMMON),
        (LanguageCode::Ar, "content") => Some(AR_CONTENT),
        (LanguageCode::Ar, "home") => Some(AR_HOME),
        (LanguageCode::Ar, NATIVE_NAMESPACE) => Some(AR_NATIVE),
        (LanguageCode::Ar, "player") => Some(AR_PLAYER),
        (LanguageCode::Ar, "reader") => Some(AR_READER),
        (LanguageCode::Ar, "settings") => Some(AR_SETTINGS),
        (LanguageCode::Ar, "sheets") => Some(AR_SHEETS),
        _ => None,
    }
}

/// Returns the pinned `origin/develop` SHA-256 hex digest for `(lang, namespace)`, when bundled.
pub fn bundled_locale_sha256(lang: LanguageCode, namespace: &str) -> Option<&'static str> {
    BUNDLED_LOCALE_SHA256
        .iter()
        .find(|&&(l, ns, _)| l == lang && ns == namespace)
        .map(|&(_, _, sha)| sha)
}

/// Parity audit report for one namespace across `en` and `ar`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocaleParityReport {
    pub namespace: String,
    /// Distinct logical base keys (plural stems collapsed to a single base key).
    pub base_key_count: usize,
    pub en_key_count: usize,
    pub ar_key_count: usize,
    /// Keys present in `en` but missing in `ar`.
    pub missing_in_ar: Vec<String>,
    /// Non-CLDR-plural keys present in `ar` without a corresponding `en` key or plural stem.
    pub unexpected_in_ar: Vec<String>,
    /// Plural stems in `ar` missing one or more of the 6 Arabic CLDR forms.
    pub incomplete_ar_plurals: Vec<String>,
    /// Keys whose `{{var}}` placeholders diverge between `en` and `ar`.
    pub placeholder_mismatches: Vec<String>,
}

impl LocaleParityReport {
    /// True when the namespace has 100% `en`/`ar` key, Arabic 6-form plural, and placeholder parity.
    pub fn is_clean(&self) -> bool {
        self.missing_in_ar.is_empty()
            && self.unexpected_in_ar.is_empty()
            && self.incomplete_ar_plurals.is_empty()
            && self.placeholder_mismatches.is_empty()
    }
}

const PLURAL_SUFFIXES: [&str; 6] = ["_zero", "_one", "_two", "_few", "_many", "_other"];

fn plural_stem(key: &str) -> Option<&str> {
    for suffix in PLURAL_SUFFIXES {
        if let Some(stem) = key.strip_suffix(suffix) {
            return Some(stem);
        }
    }
    None
}

/// Audits all 8 embedded core namespaces for strict `en` / `ar` parity:
/// - Every `en` key exists in `ar`.
/// - Every `ar` key either exists in `en` or is a valid Arabic CLDR plural form
///   (`_zero`, `_two`, `_few`, `_many`) of a plural stem present in `en`.
/// - Every plural stem in `ar` provides all 6 Arabic CLDR plural forms.
/// - Every shared key preserves `{{placeholder}}` parity.
pub fn audit_en_ar_parity() -> BayaanResult<Vec<LocaleParityReport>> {
    CORE_NAMESPACES
        .iter()
        .map(|ns| audit_namespace(ns))
        .collect()
}

/// Audits one embedded namespace by the rules of [`audit_en_ar_parity`].
pub fn audit_namespace(ns: &str) -> BayaanResult<LocaleParityReport> {
    let en_raw = bundled_locale_json(LanguageCode::En, ns).unwrap_or("{}");
    let ar_raw = bundled_locale_json(LanguageCode::Ar, ns).unwrap_or("{}");
    let en_map: BTreeMap<String, String> = parse_and_flatten_json(en_raw)?.into_iter().collect();
    let ar_map: BTreeMap<String, String> = parse_and_flatten_json(ar_raw)?.into_iter().collect();

    let en_plural_stems: BTreeSet<&str> = en_map.keys().filter_map(|k| plural_stem(k)).collect();
    let base_keys: BTreeSet<&str> = en_map
        .keys()
        .map(|k| plural_stem(k).unwrap_or(k.as_str()))
        .collect();

    let mut missing_in_ar = Vec::new();
    let mut placeholder_mismatches = Vec::new();
    for (k, en_val) in &en_map {
        match ar_map.get(k) {
            None => missing_in_ar.push(k.clone()),
            Some(ar_val) => {
                let is_plural = plural_stem(k).is_some();
                if !check_placeholder_parity(en_val, ar_val, is_plural) {
                    placeholder_mismatches.push(k.clone());
                }
            }
        }
    }

    let mut unexpected_in_ar = Vec::new();
    for k in ar_map.keys() {
        if en_map.contains_key(k) {
            continue;
        }
        let is_valid_ar_plural = plural_stem(k).is_some_and(|stem| en_plural_stems.contains(stem));
        if !is_valid_ar_plural {
            unexpected_in_ar.push(k.clone());
        }
    }

    let mut incomplete_ar_plurals = Vec::new();
    for stem in &en_plural_stems {
        for suffix in PLURAL_SUFFIXES {
            let full = format!("{stem}{suffix}");
            if !ar_map.contains_key(&full) {
                incomplete_ar_plurals.push(full);
            }
        }
    }

    Ok(LocaleParityReport {
        namespace: ns.to_owned(),
        base_key_count: base_keys.len(),
        en_key_count: en_map.len(),
        ar_key_count: ar_map.len(),
        missing_in_ar,
        unexpected_in_ar,
        incomplete_ar_plurals,
        placeholder_mismatches,
    })
}
