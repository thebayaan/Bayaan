//! Global localization engine for Bayaan 4.0 (20 shipped languages).
//!
//! Zero-panic localization crate providing:
//! - [`registry`]: Complete metadata for all 20 shipped [`LanguageCode`]s
//!   (direction, ISO 15924 script, endonym, `allows_letter_spacing`, numbering
//!   system, grouping/decimal separators, South Asian lakh/crore grouping)
//! - [`plurals`]: Exact CLDR integer cardinal plural category resolver across
//!   1-, 2-, 3-, 4-, and 6-form languages
//! - [`format`]: Localized number, digit, decimal, and duration formatters
//! - [`store`]: Lazy on-demand `LocaleStore` loading ONLY `en` + the active
//!   language with `ns:key.path` lookup, CLDR plural resolution, `{{var}}`
//!   interpolation, and English fallback
//! - [`glossary`]: Islamic terminology & sacred-term QA checker

#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

pub mod bundled;
pub mod format;
pub mod glossary;
pub mod plurals;
pub mod registry;
pub mod store;

use bayaan_models::{LanguageCode, TextDirection};

pub use bundled::{
    BUNDLED_LOCALE_SHA256, CORE_NAMESPACES, EXPECTED_AR_LEAF_KEYS, EXPECTED_EN_AR_BASE_KEYS,
    EXPECTED_EN_LEAF_KEYS, EXPECTED_NAMESPACE_COUNTS, LocaleParityReport, NATIVE_NAMESPACE,
    audit_en_ar_parity, audit_namespace, bundled_locale_json, bundled_locale_sha256,
};
pub use format::{format_decimal, format_duration, format_number, localize_digits};
pub use glossary::{
    FORBIDDEN_RULES, GlossaryViolation, SACRED_TERMS, SacredTerm, Severity, TermPolicy,
    all_sacred_terms, check_locale_map, check_placeholder_parity, check_translation,
    extract_placeholders, has_errors, sacred_term,
};
pub use plurals::{PluralCategory, plural_category, supported_plural_categories};
pub use registry::{
    IOS_SHIPPED_LANGUAGES, LANGUAGE_REGISTRY, LanguageConfig, LanguagePreference, ScriptCode,
    UiFontStrategy, all_language_configs, default_show_english_reading_aids,
    default_show_transliteration, is_rtl_language, language_change_requires_restart,
    language_config, latin_letter_spacing, parse_language, resolve_device_language,
    resolve_language_preference, resolve_shipped_language,
};
pub use store::{
    DEFAULT_NAMESPACE, LocaleStore, NAMESPACES, SOURCE_LANGUAGE, interpolate,
    parse_and_flatten_json, split_namespace_key,
};

/// Returns all 20 supported UI language codes in display order.
pub fn supported_languages() -> Vec<LanguageCode> {
    LanguageCode::ALL.to_vec()
}

/// Returns the layout direction for a UI language.
pub const fn layout_direction(language: LanguageCode) -> TextDirection {
    language.text_direction()
}
