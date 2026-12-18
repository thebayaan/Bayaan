//! Exact CLDR integer cardinal plural category resolver for all 20 shipped languages.
//!
//! Verified against Unicode CLDR / ICU `Intl.PluralRules`:
//! - **1-form** (`other`): `id`, `ms`
//! - **2-form** (`one`, `other`): `en`, `ur`, `tr`, `de`, `sw`, `ha`, `uz`, `nl`, `ml`, `ta`
//!   (`n == 1 -> one`), and `bn`, `fa`, `hi` (`n == 0 || n == 1 -> one`)
//! - **3-form**: `fr` (`0..=1 -> one`, exact millions -> `many`, else `other`),
//!   `es` (`1 -> one`, non-zero exact millions -> `many`, else `other`),
//!   `bs` (Slavic `one` / `few` / `other`)
//! - **4-form**: `ru` (East Slavic `one` / `few` / `many` / `other`)
//! - **6-form**: `ar` (`zero` / `one` / `two` / `few` / `many` / `other`)

use bayaan_models::LanguageCode;
use serde::{Deserialize, Serialize};

/// CLDR cardinal plural category matching i18next `_<category>` key suffixes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum PluralCategory {
    Zero,
    One,
    Two,
    Few,
    Many,
    Other,
}

impl PluralCategory {
    /// Returns the lowercase CLDR / i18next suffix string (`"zero"`, `"one"`, etc.).
    pub const fn as_suffix(self) -> &'static str {
        match self {
            Self::Zero => "zero",
            Self::One => "one",
            Self::Two => "two",
            Self::Few => "few",
            Self::Many => "many",
            Self::Other => "other",
        }
    }
}

/// Resolves the exact CLDR integer cardinal [`PluralCategory`] for `lang` and `count`.
///
/// Negative numbers follow CLDR's rule (`n = |count|`), handled overflow-safely
/// via [`i64::unsigned_abs`].
pub const fn plural_category(lang: LanguageCode, count: i64) -> PluralCategory {
    let n = count.unsigned_abs();
    match lang {
        // 1-form languages (Malay / Indonesian)
        LanguageCode::Id | LanguageCode::Ms => PluralCategory::Other,

        // 2-form languages where only 1 is `one`
        LanguageCode::En
        | LanguageCode::Ur
        | LanguageCode::Tr
        | LanguageCode::De
        | LanguageCode::Sw
        | LanguageCode::Ha
        | LanguageCode::Uz
        | LanguageCode::Nl
        | LanguageCode::Ml
        | LanguageCode::Ta => {
            if n == 1 {
                PluralCategory::One
            } else {
                PluralCategory::Other
            }
        }

        // 2-form languages where 0 and 1 are `one` (CLDR: `i = 0 or n = 1`)
        LanguageCode::Bn | LanguageCode::Fa | LanguageCode::Hi => {
            if n <= 1 {
                PluralCategory::One
            } else {
                PluralCategory::Other
            }
        }

        // French: 0 and 1 -> `one`; non-zero exact multiples of 1,000,000 -> `many`
        LanguageCode::Fr => {
            if n <= 1 {
                PluralCategory::One
            } else if n.is_multiple_of(1_000_000) {
                PluralCategory::Many
            } else {
                PluralCategory::Other
            }
        }

        // Spanish: 1 -> `one`; non-zero exact multiples of 1,000,000 -> `many`
        LanguageCode::Es => {
            if n == 1 {
                PluralCategory::One
            } else if n != 0 && n.is_multiple_of(1_000_000) {
                PluralCategory::Many
            } else {
                PluralCategory::Other
            }
        }

        // Bosnian: Slavic `one` (…1 except …11), `few` (…2..4 except …12..14), else `other`
        LanguageCode::Bs => {
            let mod10 = n % 10;
            let mod100 = n % 100;
            if mod10 == 1 && mod100 != 11 {
                PluralCategory::One
            } else if mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14) {
                PluralCategory::Few
            } else {
                PluralCategory::Other
            }
        }

        // Russian: East Slavic `one` / `few` / `many` (for integers; `other` for decimals)
        LanguageCode::Ru => {
            let mod10 = n % 10;
            let mod100 = n % 100;
            if mod10 == 1 && mod100 != 11 {
                PluralCategory::One
            } else if mod10 >= 2 && mod10 <= 4 && !(mod100 >= 12 && mod100 <= 14) {
                PluralCategory::Few
            } else if mod10 == 0 || (mod10 >= 5 && mod10 <= 9) || (mod100 >= 11 && mod100 <= 14) {
                PluralCategory::Many
            } else {
                PluralCategory::Other
            }
        }

        // Arabic: all 6 CLDR cardinal forms
        LanguageCode::Ar => match n {
            0 => PluralCategory::Zero,
            1 => PluralCategory::One,
            2 => PluralCategory::Two,
            _ => match n % 100 {
                3..=10 => PluralCategory::Few,
                11..=99 => PluralCategory::Many,
                _ => PluralCategory::Other,
            },
        },
    }
}

const ONE_FORM: &[PluralCategory] = &[PluralCategory::Other];
const TWO_FORM: &[PluralCategory] = &[PluralCategory::One, PluralCategory::Other];
const THREE_FORM_MANY: &[PluralCategory] = &[
    PluralCategory::One,
    PluralCategory::Many,
    PluralCategory::Other,
];
const THREE_FORM_FEW: &[PluralCategory] = &[
    PluralCategory::One,
    PluralCategory::Few,
    PluralCategory::Other,
];
const FOUR_FORM_RU: &[PluralCategory] = &[
    PluralCategory::One,
    PluralCategory::Few,
    PluralCategory::Many,
    PluralCategory::Other,
];
const SIX_FORM_AR: &[PluralCategory] = &[
    PluralCategory::Zero,
    PluralCategory::One,
    PluralCategory::Two,
    PluralCategory::Few,
    PluralCategory::Many,
    PluralCategory::Other,
];

/// Returns all CLDR plural categories defined for `lang` (useful for locale QA checks).
pub const fn supported_plural_categories(lang: LanguageCode) -> &'static [PluralCategory] {
    match lang {
        LanguageCode::Id | LanguageCode::Ms => ONE_FORM,
        LanguageCode::Fr | LanguageCode::Es => THREE_FORM_MANY,
        LanguageCode::Bs => THREE_FORM_FEW,
        LanguageCode::Ru => FOUR_FORM_RU,
        LanguageCode::Ar => SIX_FORM_AR,
        LanguageCode::En
        | LanguageCode::Ur
        | LanguageCode::Tr
        | LanguageCode::Bn
        | LanguageCode::Fa
        | LanguageCode::De
        | LanguageCode::Hi
        | LanguageCode::Sw
        | LanguageCode::Ha
        | LanguageCode::Uz
        | LanguageCode::Nl
        | LanguageCode::Ml
        | LanguageCode::Ta => TWO_FORM,
    }
}
