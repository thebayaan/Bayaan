//! Complete 20-language localization registry for Bayaan 4.0.
//!
//! Mirrors `feat/global-localization-engine`'s `SUPPORTED_LANGUAGES` and aligns
//! every property (`direction`, `allows_letter_spacing`, `numbering_system`,
//! `script_name_is_arabic`) with [`bayaan_models::LanguageCode`].

use bayaan_models::{LanguageCode, NumberingSystem, TextDirection};
use serde::{Deserialize, Serialize};

/// ISO 15924 script identifier for Bayaan's 20 shipped languages.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ScriptCode {
    /// Latin script (`en`, `id`, `tr`, `fr`, `ms`, `es`, `de`, `sw`, `ha`, `uz`, `bs`, `nl`).
    Latn,
    /// Arabic script (`ar`, `ur`, `fa`).
    Arab,
    /// Bengali script (`bn`).
    Beng,
    /// Devanagari script (`hi`).
    Deva,
    /// Malayalam script (`ml`).
    Mlym,
    /// Tamil script (`ta`).
    Taml,
    /// Cyrillic script (`ru`).
    Cyrl,
}

impl ScriptCode {
    /// Returns the canonical 4-letter ISO 15924 script code.
    pub const fn as_iso15924(self) -> &'static str {
        match self {
            Self::Latn => "Latn",
            Self::Arab => "Arab",
            Self::Beng => "Beng",
            Self::Deva => "Deva",
            Self::Mlym => "Mlym",
            Self::Taml => "Taml",
            Self::Cyrl => "Cyrl",
        }
    }
}

/// UI typeface strategy for native platform chrome (`BayaanLocalization` parity).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum UiFontStrategy {
    /// Bundled Manrope Latin/Cyrillic UI typeface.
    Manrope,
    /// Bundled IBM Plex Sans Arabic typeface (`ar`, `ur`, `fa`).
    PlexSansArabic,
    /// Platform system font fallback for Indic/regional scripts.
    System,
}

impl UiFontStrategy {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Manrope => "manrope",
            Self::PlexSansArabic => "plexSansArabic",
            Self::System => "system",
        }
    }
}

/// Currently shipped iOS UI languages on `origin/develop` (`en`, `ar`).
pub const IOS_SHIPPED_LANGUAGES: [LanguageCode; 2] = [LanguageCode::En, LanguageCode::Ar];

/// Static localization metadata for one of Bayaan's 20 shipped UI languages.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct LanguageConfig {
    pub code: LanguageCode,
    /// BCP-47 primary language subtag (e.g. `"en"`, `"ar"`, `"id"`).
    pub bcp47: &'static str,
    /// Language name written in its own script for the language picker.
    pub endonym: &'static str,
    /// English display name (also matches translation/tafsir catalog language tags).
    pub english_name: &'static str,
    /// Layout direction (`Ltr` or `Rtl`).
    pub direction: TextDirection,
    /// ISO 15924 writing script.
    pub script: ScriptCode,
    /// Recommended native UI typeface strategy.
    pub ui_font: UiFontStrategy,
    /// False for cursive/Indic scripts where letter-spacing breaks joining,
    /// detaches vowel matras, or splits conjunct ligatures.
    pub allows_letter_spacing: bool,
    /// Default CLDR numbering system for UI digits.
    pub numbering_system: NumberingSystem,
    /// Thousands/lakh grouping separator used for UI number formatting.
    ///
    /// Note: French uses standard NBSP (`\u{00A0}`) rather than narrow NBSP
    /// (`\u{202F}`) because Bayaan's bundled Latin UI typeface (Manrope) lacks
    /// the `U+202F` glyph.
    pub group_separator: &'static str,
    /// Decimal separator paired with `numbering_system`.
    pub decimal_separator: &'static str,
    /// Secondary digit-grouping width above the rightmost 3 digits:
    /// `2` for South Asian lakh/crore grouping (`bn`, `hi`, `ml`, `ta`),
    /// `3` for standard Western/Arabic grouping.
    pub secondary_group_size: u8,
    /// True when proper Quranic names (surahs, reciters) display in Arabic script
    /// (`ar`, `ur`, `fa`).
    pub script_name_is_arabic: bool,
    /// True when the reader understands Arabic editorial prose (`ar` only):
    /// defaults English translation off and surfaces Arabic tafsir first.
    pub understands_arabic: bool,
    /// Recommended default translation edition identifier for this language (`None` for Arabic).
    pub recommended_translation_id: Option<&'static str>,
    /// Recommended default Quran.com v4 tafseer ID for this language, when available.
    pub recommended_tafseer_id: Option<u32>,
}

impl LanguageConfig {
    /// True when this language uses right-to-left layout (`ar`, `ur`, `fa`).
    pub const fn is_rtl(&self) -> bool {
        matches!(self.direction, TextDirection::Rtl)
    }

    /// CLDR numbering-system identifier string (`"latn"`, `"arab"`, `"arabext"`, `"beng"`, `"deva"`).
    pub const fn digits_code(&self) -> &'static str {
        match self.numbering_system {
            NumberingSystem::Latn => "latn",
            NumberingSystem::Arab => "arab",
            NumberingSystem::ArabExt => "arabext",
            NumberingSystem::Beng => "beng",
            NumberingSystem::Deva => "deva",
        }
    }

    /// Recommended `(translation_id, tafseer_id)` defaults for first-time setup in this locale.
    pub const fn recommended_content(&self) -> (Option<&'static str>, Option<u32>) {
        (self.recommended_translation_id, self.recommended_tafseer_id)
    }
}

/// Complete static registry of all 20 shipped languages, matching
/// [`LanguageCode::ALL`] order.
pub const LANGUAGE_REGISTRY: [LanguageConfig; 20] = [
    LanguageConfig {
        code: LanguageCode::En,
        bcp47: "en",
        endonym: "English",
        english_name: "English",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: ",",
        decimal_separator: ".",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("clear-quran"),
        recommended_tafseer_id: Some(169),
    },
    LanguageConfig {
        code: LanguageCode::Ar,
        bcp47: "ar",
        endonym: "العربية",
        english_name: "Arabic",
        direction: TextDirection::Rtl,
        script: ScriptCode::Arab,
        ui_font: UiFontStrategy::PlexSansArabic,
        allows_letter_spacing: false,
        numbering_system: NumberingSystem::Arab,
        group_separator: "\u{066C}",
        decimal_separator: "\u{066B}",
        secondary_group_size: 3,
        script_name_is_arabic: true,
        understands_arabic: true,
        recommended_translation_id: None,
        recommended_tafseer_id: Some(16),
    },
    LanguageConfig {
        code: LanguageCode::Id,
        bcp47: "id",
        endonym: "Bahasa Indonesia",
        english_name: "Indonesian",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: ".",
        decimal_separator: ",",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("id.indonesian"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Ur,
        bcp47: "ur",
        endonym: "اردو",
        english_name: "Urdu",
        direction: TextDirection::Rtl,
        script: ScriptCode::Arab,
        ui_font: UiFontStrategy::PlexSansArabic,
        allows_letter_spacing: false,
        numbering_system: NumberingSystem::Latn,
        group_separator: ",",
        decimal_separator: ".",
        secondary_group_size: 3,
        script_name_is_arabic: true,
        understands_arabic: false,
        recommended_translation_id: Some("ur.jalandhry"),
        recommended_tafseer_id: Some(160),
    },
    LanguageConfig {
        code: LanguageCode::Tr,
        bcp47: "tr",
        endonym: "Türkçe",
        english_name: "Turkish",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: ".",
        decimal_separator: ",",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("tr.diyanet"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Fr,
        bcp47: "fr",
        endonym: "Français",
        english_name: "French",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: "\u{00A0}",
        decimal_separator: ",",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("fr.hamidullah"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Bn,
        bcp47: "bn",
        endonym: "বাংলা",
        english_name: "Bengali",
        direction: TextDirection::Ltr,
        script: ScriptCode::Beng,
        ui_font: UiFontStrategy::System,
        allows_letter_spacing: false,
        numbering_system: NumberingSystem::Beng,
        group_separator: ",",
        decimal_separator: ".",
        secondary_group_size: 2,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("bn.bengali"),
        recommended_tafseer_id: Some(164),
    },
    LanguageConfig {
        code: LanguageCode::Ms,
        bcp47: "ms",
        endonym: "Bahasa Melayu",
        english_name: "Malay",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: ",",
        decimal_separator: ".",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("ms.basmeih"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Fa,
        bcp47: "fa",
        endonym: "فارسی",
        english_name: "Persian",
        direction: TextDirection::Rtl,
        script: ScriptCode::Arab,
        ui_font: UiFontStrategy::PlexSansArabic,
        allows_letter_spacing: false,
        numbering_system: NumberingSystem::ArabExt,
        group_separator: "\u{066C}",
        decimal_separator: "\u{066B}",
        secondary_group_size: 3,
        script_name_is_arabic: true,
        understands_arabic: false,
        recommended_translation_id: Some("fa.fooladvand"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Es,
        bcp47: "es",
        endonym: "Español",
        english_name: "Spanish",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: ".",
        decimal_separator: ",",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("es.garcia"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::De,
        bcp47: "de",
        endonym: "Deutsch",
        english_name: "German",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: ".",
        decimal_separator: ",",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("de.bubenheim"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Ru,
        bcp47: "ru",
        endonym: "Русский",
        english_name: "Russian",
        direction: TextDirection::Ltr,
        script: ScriptCode::Cyrl,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: "\u{00A0}",
        decimal_separator: ",",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("ru.kuliev"),
        recommended_tafseer_id: Some(170),
    },
    LanguageConfig {
        code: LanguageCode::Hi,
        bcp47: "hi",
        endonym: "हिन्दी",
        english_name: "Hindi",
        direction: TextDirection::Ltr,
        script: ScriptCode::Deva,
        ui_font: UiFontStrategy::System,
        allows_letter_spacing: false,
        numbering_system: NumberingSystem::Deva,
        group_separator: ",",
        decimal_separator: ".",
        secondary_group_size: 2,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("hi.hindi"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Sw,
        bcp47: "sw",
        endonym: "Kiswahili",
        english_name: "Swahili",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: ",",
        decimal_separator: ".",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("sw.barwani"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Ha,
        bcp47: "ha",
        endonym: "Hausa",
        english_name: "Hausa",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::System,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: ",",
        decimal_separator: ".",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("ha.gumi"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Uz,
        bcp47: "uz",
        endonym: "O\u{2018}zbek",
        english_name: "Uzbek",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::System,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: "\u{00A0}",
        decimal_separator: ",",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("uz.sodik"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Bs,
        bcp47: "bs",
        endonym: "Bosanski",
        english_name: "Bosnian",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: ".",
        decimal_separator: ",",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("bs.korkut"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Nl,
        bcp47: "nl",
        endonym: "Nederlands",
        english_name: "Dutch",
        direction: TextDirection::Ltr,
        script: ScriptCode::Latn,
        ui_font: UiFontStrategy::Manrope,
        allows_letter_spacing: true,
        numbering_system: NumberingSystem::Latn,
        group_separator: ".",
        decimal_separator: ",",
        secondary_group_size: 3,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("nl.siregar"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Ml,
        bcp47: "ml",
        endonym: "മലയാളം",
        english_name: "Malayalam",
        direction: TextDirection::Ltr,
        script: ScriptCode::Mlym,
        ui_font: UiFontStrategy::System,
        allows_letter_spacing: false,
        numbering_system: NumberingSystem::Latn,
        group_separator: ",",
        decimal_separator: ".",
        secondary_group_size: 2,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("ml.abdulhameed"),
        recommended_tafseer_id: None,
    },
    LanguageConfig {
        code: LanguageCode::Ta,
        bcp47: "ta",
        endonym: "தமிழ்",
        english_name: "Tamil",
        direction: TextDirection::Ltr,
        script: ScriptCode::Taml,
        ui_font: UiFontStrategy::System,
        allows_letter_spacing: false,
        numbering_system: NumberingSystem::Latn,
        group_separator: ",",
        decimal_separator: ".",
        secondary_group_size: 2,
        script_name_is_arabic: false,
        understands_arabic: false,
        recommended_translation_id: Some("ta.tamil"),
        recommended_tafseer_id: None,
    },
];

/// Returns the static [`LanguageConfig`] for `lang` in O(1) time.
pub const fn language_config(lang: LanguageCode) -> &'static LanguageConfig {
    match lang {
        LanguageCode::En => &LANGUAGE_REGISTRY[0],
        LanguageCode::Ar => &LANGUAGE_REGISTRY[1],
        LanguageCode::Id => &LANGUAGE_REGISTRY[2],
        LanguageCode::Ur => &LANGUAGE_REGISTRY[3],
        LanguageCode::Tr => &LANGUAGE_REGISTRY[4],
        LanguageCode::Fr => &LANGUAGE_REGISTRY[5],
        LanguageCode::Bn => &LANGUAGE_REGISTRY[6],
        LanguageCode::Ms => &LANGUAGE_REGISTRY[7],
        LanguageCode::Fa => &LANGUAGE_REGISTRY[8],
        LanguageCode::Es => &LANGUAGE_REGISTRY[9],
        LanguageCode::De => &LANGUAGE_REGISTRY[10],
        LanguageCode::Ru => &LANGUAGE_REGISTRY[11],
        LanguageCode::Hi => &LANGUAGE_REGISTRY[12],
        LanguageCode::Sw => &LANGUAGE_REGISTRY[13],
        LanguageCode::Ha => &LANGUAGE_REGISTRY[14],
        LanguageCode::Uz => &LANGUAGE_REGISTRY[15],
        LanguageCode::Bs => &LANGUAGE_REGISTRY[16],
        LanguageCode::Nl => &LANGUAGE_REGISTRY[17],
        LanguageCode::Ml => &LANGUAGE_REGISTRY[18],
        LanguageCode::Ta => &LANGUAGE_REGISTRY[19],
    }
}

/// Returns all 20 [`LanguageConfig`] entries in canonical display order.
pub const fn all_language_configs() -> &'static [LanguageConfig; 20] {
    &LANGUAGE_REGISTRY
}

/// Parses a BCP-47 language tag (ignoring script/region subtags) into a supported [`LanguageCode`].
pub fn parse_language(tag: &str) -> Option<LanguageCode> {
    LanguageCode::from_bcp47(tag)
}

/// User UI language preference (`"system"` or an explicit [`LanguageCode`]),
/// matching `i18n/language.ts::LanguagePreference`.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum LanguagePreference {
    /// Follow the operating system / device locale list.
    #[default]
    System,
    /// Pin a specific UI language.
    Explicit(LanguageCode),
}

impl LanguagePreference {
    /// Parses a stored preference string (`"system"`, `"en"`, `"ar"`, or a BCP-47 tag).
    /// Unknown values fall back to [`Self::System`].
    pub fn parse(raw: &str) -> Self {
        let trimmed = raw.trim();
        if trimmed.is_empty() || trimmed.eq_ignore_ascii_case("system") {
            return Self::System;
        }
        match parse_language(trimmed) {
            Some(code) => Self::Explicit(code),
            None => Self::System,
        }
    }

    /// Parses a stored preference string restricting explicit codes to `available_languages`
    /// (matching `i18n/language.ts::getLanguagePreference`).
    pub fn parse_for_available(raw: &str, available_languages: &[LanguageCode]) -> Self {
        match Self::parse(raw) {
            Self::Explicit(code) if available_languages.contains(&code) => Self::Explicit(code),
            _ => Self::System,
        }
    }

    /// Canonical persisted string representation (`"system"` or BCP-47 code).
    pub const fn as_storage_str(self) -> &'static str {
        match self {
            Self::System => "system",
            Self::Explicit(code) => code.as_bcp47(),
        }
    }
}

/// Resolves the best matching language from `device_locales` (e.g. `["ar-EG", "en-US"]`)
/// against `available_languages`, falling back to [`LanguageCode::En`].
pub fn resolve_device_language(
    device_locales: &[&str],
    available_languages: &[LanguageCode],
) -> LanguageCode {
    for tag in device_locales {
        if let Some(code) = parse_language(tag)
            && available_languages.contains(&code)
        {
            return code;
        }
    }
    LanguageCode::En
}

/// Resolves a [`LanguagePreference`] (`system` / `en` / `ar` / ...) using `device_locales`
/// and `available_languages`, falling back to English (`en`) when unmatched.
pub fn resolve_language_preference(
    preference: LanguagePreference,
    device_locales: &[&str],
    available_languages: &[LanguageCode],
) -> LanguageCode {
    match preference {
        LanguagePreference::Explicit(code) if available_languages.contains(&code) => code,
        _ => resolve_device_language(device_locales, available_languages),
    }
}

/// Resolves a [`LanguagePreference`] against the currently shipped `origin/develop`
/// languages (`IOS_SHIPPED_LANGUAGES = [en, ar]`).
pub fn resolve_shipped_language(
    preference: LanguagePreference,
    device_locales: &[&str],
) -> LanguageCode {
    resolve_language_preference(preference, device_locales, &IOS_SHIPPED_LANGUAGES)
}

/// Returns `true` when `lang` uses right-to-left layout (`ar`, `ur`, `fa`).
pub const fn is_rtl_language(lang: LanguageCode) -> bool {
    matches!(lang.text_direction(), TextDirection::Rtl)
}

/// Returns whether English reading aids (translation / WBW translation) default ON for `lang`
/// (`false` for Arabic because readers understand Arabic prose; `true` otherwise).
pub const fn default_show_english_reading_aids(lang: LanguageCode) -> bool {
    !language_config(lang).understands_arabic
}

/// Returns whether Latin transliteration defaults ON for `lang` (`false` for Arabic-script languages).
pub const fn default_show_transliteration(lang: LanguageCode) -> bool {
    let cfg = language_config(lang);
    !cfg.understands_arabic && !matches!(cfg.script, ScriptCode::Arab)
}

/// Returns `value` for scripts that allow letter-spacing and `0.0` for cursive/Indic scripts
/// (matching `utils/rtl.ts::latinLetterSpacing`).
pub const fn latin_letter_spacing(lang: LanguageCode, value: f32) -> f32 {
    if language_config(lang).allows_letter_spacing {
        value
    } else {
        0.0
    }
}

/// Returns whether selecting `next_preference` requires a process restart to apply
/// (different resolved language OR layout direction differing from `session_is_rtl`,
/// matching `i18n/language.ts::languageChangeRequiresRestart`).
pub fn language_change_requires_restart(
    current_language: LanguageCode,
    session_is_rtl: bool,
    next_preference: LanguagePreference,
    device_locales: &[&str],
    available_languages: &[LanguageCode],
) -> bool {
    let next_language =
        resolve_language_preference(next_preference, device_locales, available_languages);
    next_language != current_language || is_rtl_language(next_language) != session_is_rtl
}
