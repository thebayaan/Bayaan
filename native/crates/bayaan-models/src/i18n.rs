use serde::{Deserialize, Serialize};

/// Inline text and layout direction.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum TextDirection {
    Ltr,
    Rtl,
}

/// CLDR numbering system used for localized digits (mirrors `i18n/languages.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum NumberingSystem {
    Latn,
    Arab,
    ArabExt,
    Deva,
    Beng,
}

impl NumberingSystem {
    /// Unicode code point of digit `'0'` in this numbering system.
    pub const fn digit_zero(self) -> char {
        match self {
            Self::Latn => '0',
            Self::Arab => '\u{0660}',
            Self::ArabExt => '\u{06F0}',
            Self::Deva => '\u{0966}',
            Self::Beng => '\u{09E6}',
        }
    }
}

/// All 20 UI languages supported by Bayaan's Global Localization Engine
/// (`feat/global-localization-engine` `SUPPORTED_LANGUAGES`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum LanguageCode {
    En,
    Ar,
    Id,
    Ur,
    Tr,
    Fr,
    Bn,
    Ms,
    Fa,
    Es,
    De,
    Ru,
    Hi,
    Sw,
    Ha,
    Uz,
    Bs,
    Nl,
    Ml,
    Ta,
}

impl LanguageCode {
    /// Complete registry order matching Bayaan's `SUPPORTED_LANGUAGES`.
    pub const ALL: [Self; 20] = [
        Self::En,
        Self::Ar,
        Self::Id,
        Self::Ur,
        Self::Tr,
        Self::Fr,
        Self::Bn,
        Self::Ms,
        Self::Fa,
        Self::Es,
        Self::De,
        Self::Ru,
        Self::Hi,
        Self::Sw,
        Self::Ha,
        Self::Uz,
        Self::Bs,
        Self::Nl,
        Self::Ml,
        Self::Ta,
    ];

    /// BCP-47 primary language subtag.
    pub const fn as_bcp47(self) -> &'static str {
        match self {
            Self::En => "en",
            Self::Ar => "ar",
            Self::Id => "id",
            Self::Ur => "ur",
            Self::Tr => "tr",
            Self::Fr => "fr",
            Self::Bn => "bn",
            Self::Ms => "ms",
            Self::Fa => "fa",
            Self::Es => "es",
            Self::De => "de",
            Self::Ru => "ru",
            Self::Hi => "hi",
            Self::Sw => "sw",
            Self::Ha => "ha",
            Self::Uz => "uz",
            Self::Bs => "bs",
            Self::Nl => "nl",
            Self::Ml => "ml",
            Self::Ta => "ta",
        }
    }

    /// Parses a BCP-47 tag (ignoring region/script suffix, e.g. `"ar-SA"` -> `Ar`).
    pub fn from_bcp47(tag: &str) -> Option<Self> {
        let primary = tag
            .trim()
            .split(['-', '_'])
            .next()
            .unwrap_or("")
            .to_ascii_lowercase();
        match primary.as_str() {
            "en" => Some(Self::En),
            "ar" => Some(Self::Ar),
            "id" | "in" => Some(Self::Id),
            "ur" => Some(Self::Ur),
            "tr" => Some(Self::Tr),
            "fr" => Some(Self::Fr),
            "bn" => Some(Self::Bn),
            "ms" => Some(Self::Ms),
            "fa" => Some(Self::Fa),
            "es" => Some(Self::Es),
            "de" => Some(Self::De),
            "ru" => Some(Self::Ru),
            "hi" => Some(Self::Hi),
            "sw" => Some(Self::Sw),
            "ha" => Some(Self::Ha),
            "uz" => Some(Self::Uz),
            "bs" => Some(Self::Bs),
            "nl" => Some(Self::Nl),
            "ml" => Some(Self::Ml),
            "ta" => Some(Self::Ta),
            _ => None,
        }
    }

    /// Layout direction for this language.
    pub const fn text_direction(self) -> TextDirection {
        match self {
            Self::Ar | Self::Ur | Self::Fa => TextDirection::Rtl,
            _ => TextDirection::Ltr,
        }
    }

    /// True for scripts where letter-spacing breaks cursive joining, vowel matras,
    /// or conjunct ligatures (`Arab`, `Beng`, `Deva`, `Taml`, `Mlym`).
    pub const fn allows_letter_spacing(self) -> bool {
        !matches!(
            self,
            Self::Ar | Self::Ur | Self::Fa | Self::Bn | Self::Hi | Self::Ml | Self::Ta
        )
    }

    /// True when the language is written in Arabic script.
    pub const fn uses_arabic_script(self) -> bool {
        matches!(self, Self::Ar | Self::Ur | Self::Fa)
    }

    /// Default CLDR numbering system for UI digits.
    pub const fn numbering_system(self) -> NumberingSystem {
        match self {
            Self::Ar => NumberingSystem::Arab,
            Self::Fa => NumberingSystem::ArabExt,
            Self::Bn => NumberingSystem::Beng,
            Self::Hi => NumberingSystem::Deva,
            _ => NumberingSystem::Latn,
        }
    }
}
