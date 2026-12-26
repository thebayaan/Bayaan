//! Languages, scripts and translation parameters.

use bayaan_i18n::{LanguageConfig, LocaleParityReport, ScriptCode, UiFontStrategy};
use bayaan_models::{LanguageCode, NumberingSystem, TextDirection};

use super::clamp_u32;

/// Key-value interpolation parameter for `{{var}}` placeholders in localized strings.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTranslationParam {
    pub key: String,
    pub value: String,
}

/// ISO 15924 script identifier for Bayaan's 20 shipped UI languages.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiScriptCode {
    Latn,
    Arab,
    Beng,
    Deva,
    Mlym,
    Taml,
    Cyrl,
}

impl From<ScriptCode> for FfiScriptCode {
    fn from(code: ScriptCode) -> Self {
        match code {
            ScriptCode::Latn => Self::Latn,
            ScriptCode::Arab => Self::Arab,
            ScriptCode::Beng => Self::Beng,
            ScriptCode::Deva => Self::Deva,
            ScriptCode::Mlym => Self::Mlym,
            ScriptCode::Taml => Self::Taml,
            ScriptCode::Cyrl => Self::Cyrl,
        }
    }
}

/// UI typeface strategy for native platform chrome (`bayaan-i18n`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiUiFontStrategy {
    Manrope,
    PlexSansArabic,
    System,
}

impl From<UiFontStrategy> for FfiUiFontStrategy {
    fn from(s: UiFontStrategy) -> Self {
        match s {
            UiFontStrategy::Manrope => Self::Manrope,
            UiFontStrategy::PlexSansArabic => Self::PlexSansArabic,
            UiFontStrategy::System => Self::System,
        }
    }
}

/// Static localization configuration for one of Bayaan's 20 shipped UI languages.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLanguageConfig {
    pub code: LanguageCode,
    pub bcp47: String,
    pub endonym: String,
    pub english_name: String,
    pub direction: TextDirection,
    pub script: FfiScriptCode,
    pub ui_font: FfiUiFontStrategy,
    pub allows_letter_spacing: bool,
    pub numbering_system: NumberingSystem,
    pub group_separator: String,
    pub decimal_separator: String,
    pub secondary_group_size: u8,
    pub script_name_is_arabic: bool,
    pub understands_arabic: bool,
    pub recommended_translation_id: Option<String>,
    pub recommended_tafseer_id: Option<String>,
}

impl From<&LanguageConfig> for FfiLanguageConfig {
    fn from(cfg: &LanguageConfig) -> Self {
        Self {
            code: cfg.code,
            bcp47: cfg.bcp47.to_owned(),
            endonym: cfg.endonym.to_owned(),
            english_name: cfg.english_name.to_owned(),
            direction: cfg.direction,
            script: cfg.script.into(),
            ui_font: cfg.ui_font.into(),
            allows_letter_spacing: cfg.allows_letter_spacing,
            numbering_system: cfg.numbering_system,
            group_separator: cfg.group_separator.to_owned(),
            decimal_separator: cfg.decimal_separator.to_owned(),
            secondary_group_size: cfg.secondary_group_size,
            script_name_is_arabic: cfg.script_name_is_arabic,
            understands_arabic: cfg.understands_arabic,
            recommended_translation_id: cfg.recommended_translation_id.map(str::to_owned),
            recommended_tafseer_id: cfg.recommended_tafseer_id.map(|id| id.to_string()),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiLanguagePreferenceKind {
    System,
    Explicit,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedLanguagePreference {
    pub preference_kind: FfiLanguagePreferenceKind,
    pub explicit_language: Option<LanguageCode>,
    pub resolved_language: LanguageCode,
    pub is_rtl: bool,
    pub default_show_english_reading_aids: bool,
    pub default_show_transliteration: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLocaleParityReport {
    pub namespace: String,
    pub base_key_count: u32,
    pub en_key_count: u32,
    pub ar_key_count: u32,
    pub missing_in_ar: Vec<String>,
    pub unexpected_in_ar: Vec<String>,
    pub incomplete_ar_plurals: Vec<String>,
    pub placeholder_mismatches: Vec<String>,
    pub is_clean: bool,
}

impl From<LocaleParityReport> for FfiLocaleParityReport {
    fn from(r: LocaleParityReport) -> Self {
        let is_clean = r.is_clean();
        Self {
            namespace: r.namespace,
            base_key_count: clamp_u32(r.base_key_count),
            en_key_count: clamp_u32(r.en_key_count),
            ar_key_count: clamp_u32(r.ar_key_count),
            missing_in_ar: r.missing_in_ar,
            unexpected_in_ar: r.unexpected_in_ar,
            incomplete_ar_plurals: r.incomplete_ar_plurals,
            placeholder_mismatches: r.placeholder_mismatches,
            is_clean,
        }
    }
}
