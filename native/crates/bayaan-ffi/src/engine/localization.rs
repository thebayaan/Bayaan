//! Translated strings, languages and number formats.

use bayaan_i18n::{all_language_configs, format_number};
use bayaan_models::LanguageCode;

use crate::types::{FfiLanguageConfig, FfiTranslationParam};

use super::{BayaanEngine, read_lock};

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
