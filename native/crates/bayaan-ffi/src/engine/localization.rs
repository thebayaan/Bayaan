//! Translated strings, languages and number formats.

use crate::engine::{BayaanEngine, read_lock};
use crate::types::{FfiLanguageConfig, FfiTranslationParam};
use crate::types::{
    FfiLanguagePreferenceKind, FfiLocaleParityReport, FfiResolvedLanguagePreference,
};
use bayaan_i18n::{
    IOS_SHIPPED_LANGUAGES, LanguagePreference, all_language_configs, audit_en_ar_parity,
    default_show_english_reading_aids, default_show_transliteration, format_decimal,
    format_duration, format_number, is_rtl_language, language_change_requires_restart,
    latin_letter_spacing, localize_digits, resolve_language_preference, resolve_shipped_language,
};
use bayaan_models::{BayaanError, LanguageCode};

#[uniffi::export]
impl BayaanEngine {
    /// Switches the active UI language, immediately evicting the previous non-English bundle.
    pub fn set_language(&self, language: LanguageCode) {
        if let Ok(guard) = read_lock(&self.locales, "locales") {
            guard.set_active_language(language);
        }
    }

    /// Returns the active UI [`LanguageCode`].
    pub fn current_language(&self) -> LanguageCode {
        read_lock(&self.locales, "locales")
            .map(|g| g.active_language())
            .unwrap_or(LanguageCode::En)
    }

    /// Translates `"ns:key.path"` (or `"key.path"` under `"common"`) with English fallback.
    pub fn translate(&self, key: String) -> String {
        read_lock(&self.locales, "locales")
            .map(|g| g.t(&key))
            .unwrap_or(key)
    }

    /// Translates `"ns:key.path"` and interpolates `{{var}}` placeholders.
    pub fn translate_with(&self, key: String, params: Vec<FfiTranslationParam>) -> String {
        let pairs: Vec<(&str, &str)> = params
            .iter()
            .map(|p| (p.key.as_str(), p.value.as_str()))
            .collect();
        read_lock(&self.locales, "locales")
            .map(|g| g.t_with(&key, &pairs))
            .unwrap_or(key)
    }

    /// Translates a pluralized key using exact CLDR rules for the active language.
    pub fn translate_plural(
        &self,
        key: String,
        count: i64,
        params: Vec<FfiTranslationParam>,
    ) -> String {
        let pairs: Vec<(&str, &str)> = params
            .iter()
            .map(|p| (p.key.as_str(), p.value.as_str()))
            .collect();
        read_lock(&self.locales, "locales")
            .map(|g| g.t_plural(&key, count, &pairs))
            .unwrap_or(key)
    }

    /// Formats an integer with localized digits and grouping separators for the active language.
    pub fn format_number(&self, value: i64) -> String {
        let lang = self.current_language();
        format_number(lang, value)
    }

    /// Returns all 20 shipped UI languages in display order.
    pub fn supported_languages(&self) -> Vec<LanguageCode> {
        bayaan_i18n::supported_languages()
    }

    /// Returns complete static configuration metadata for all 20 shipped languages.
    pub fn language_configs(&self) -> Vec<FfiLanguageConfig> {
        all_language_configs().iter().map(Into::into).collect()
    }
}

#[uniffi::export]
impl BayaanEngine {
    // ════════════════════════════════════════════════════════════════════════
    // M8: Global Localization (i18n) Helpers & Parity Audit
    // ════════════════════════════════════════════════════════════════════════

    /// Returns `true` when the currently active UI language is right-to-left (e.g. Arabic, Urdu).
    pub fn is_current_language_rtl(&self) -> bool {
        read_lock(&self.locales, "locales")
            .map(|g| g.is_rtl())
            .unwrap_or(false)
    }

    /// Returns `true` when `language` is right-to-left (`ar`, `ur`, `fa`, `ps`).
    pub fn is_language_rtl(&self, language: LanguageCode) -> bool {
        is_rtl_language(language)
    }

    /// Returns the languages shipped on iOS (`[En, Ar]`).
    pub fn shipped_ios_languages(&self) -> Vec<LanguageCode> {
        IOS_SHIPPED_LANGUAGES.to_vec()
    }

    /// Translates `"ns:key.path"` with explicit control over Arabic-Indic digit post-processing
    /// (pass `localize_digits = false` for license versions like `CC BY 4.0`).
    pub fn translate_localized(&self, key: String, localize_digits: bool) -> String {
        read_lock(&self.locales, "locales")
            .map(|g| {
                if localize_digits {
                    g.t_localized(&key)
                } else {
                    g.t(&key)
                }
            })
            .unwrap_or(key)
    }

    /// Translates `"ns:key.path"` with parameter interpolation and explicit digit-localization flag.
    pub fn translate_with_localized(
        &self,
        key: String,
        params: Vec<FfiTranslationParam>,
        localize_digits: bool,
    ) -> String {
        let pairs: Vec<(&str, &str)> = params
            .iter()
            .map(|p| (p.key.as_str(), p.value.as_str()))
            .collect();
        read_lock(&self.locales, "locales")
            .map(|g| {
                if localize_digits {
                    g.t_with_localized(&key, &pairs)
                } else {
                    g.t_with(&key, &pairs)
                }
            })
            .unwrap_or(key)
    }

    /// Resolves a persisted language preference (`"system"` or BCP-47 tag) + device locale tags
    /// into an active [`LanguageCode`] and reading-aid defaults.
    pub fn resolve_language_preference(
        &self,
        stored_preference: Option<String>,
        device_locale_tags: Vec<String>,
        shipped_only: bool,
    ) -> FfiResolvedLanguagePreference {
        let tags: Vec<&str> = device_locale_tags.iter().map(String::as_str).collect();
        let all_supported = bayaan_i18n::supported_languages();
        let available: &[LanguageCode] = if shipped_only {
            &IOS_SHIPPED_LANGUAGES
        } else {
            &all_supported
        };
        let pref = match stored_preference.as_deref() {
            Some(raw) if shipped_only => {
                LanguagePreference::parse_for_available(raw, &IOS_SHIPPED_LANGUAGES)
            }
            Some(raw) => LanguagePreference::parse(raw),
            None => LanguagePreference::System,
        };
        let resolved = if shipped_only {
            resolve_shipped_language(pref, &tags)
        } else {
            resolve_language_preference(pref, &tags, available)
        };
        let (preference_kind, explicit_language) = match pref {
            LanguagePreference::System => (FfiLanguagePreferenceKind::System, None),
            LanguagePreference::Explicit(code) => (FfiLanguagePreferenceKind::Explicit, Some(code)),
        };
        FfiResolvedLanguagePreference {
            preference_kind,
            explicit_language,
            resolved_language: resolved,
            is_rtl: is_rtl_language(resolved),
            default_show_english_reading_aids: default_show_english_reading_aids(resolved),
            default_show_transliteration: default_show_transliteration(resolved),
        }
    }

    /// Returns `true` when selecting `next_preference` requires a process restart to apply
    /// (`i18n/language.ts::languageChangeRequiresRestart`).
    pub fn language_change_requires_restart(
        &self,
        current_language: LanguageCode,
        session_is_rtl: bool,
        next_preference: String,
        device_locale_tags: Vec<String>,
        shipped_only: bool,
    ) -> bool {
        let tags: Vec<&str> = device_locale_tags.iter().map(String::as_str).collect();
        let all_supported = bayaan_i18n::supported_languages();
        let available: &[LanguageCode] = if shipped_only {
            &IOS_SHIPPED_LANGUAGES
        } else {
            &all_supported
        };
        let pref = LanguagePreference::parse_for_available(&next_preference, available);
        language_change_requires_restart(current_language, session_is_rtl, pref, &tags, available)
    }

    /// Returns `value` for Latin-script languages that permit tracking, or `0.0` for Arabic/Indic.
    pub fn latin_letter_spacing(&self, language: LanguageCode, value: f32) -> f32 {
        latin_letter_spacing(language, value)
    }

    /// Converts ASCII digits in `text` into the localized digit script for `language`.
    pub fn localize_digits(&self, language: LanguageCode, text: String) -> String {
        localize_digits(language, &text)
    }

    /// Formats a floating-point value with `decimals` places using `language`'s separators & digits.
    pub fn format_decimal(&self, language: LanguageCode, value: f64, decimals: u32) -> String {
        format_decimal(language, value, decimals as usize)
    }

    /// Formats a playback duration in seconds using `language`'s localized digits.
    pub fn format_duration_localized(&self, language: LanguageCode, seconds: u64) -> String {
        format_duration(language, seconds)
    }

    /// Audits exact EN/AR key and placeholder parity across all 8 bundled namespaces.
    pub fn audit_bundled_en_ar_parity(&self) -> Result<Vec<FfiLocaleParityReport>, BayaanError> {
        Ok(audit_en_ar_parity()?.into_iter().map(Into::into).collect())
    }
}
