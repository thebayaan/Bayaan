//! Translation language codes: text direction, display names, picker ordering and the
//! per-edition delete rules of the settings screen.

use std::collections::HashSet;

use bayaan_models::TextDirection;

use super::DELETE_ACTIVE_TRANSLATION_FALLBACK_ID;
use crate::catalog_data::AVAILABLE_TRANSLATIONS;
use crate::recommended::is_bundled_translation;

/// Derives text direction for an ISO-639 translation language code
/// (matches `RTL_LANGUAGES` in `AlQuranCloudTranslationProvider.ts`).
pub fn direction_for_language(language: &str) -> TextDirection {
    match language.trim().to_ascii_lowercase().as_str() {
        "ar" | "arabic" | "fa" | "persian" | "ur" | "urdu" | "he" | "hebrew" | "ps" | "pashto"
        | "sd" | "sindhi" | "ku" | "kurdish" | "ug" | "uyghur" | "dv" | "divehi" => {
            TextDirection::Rtl
        }
        _ => TextDirection::Ltr,
    }
}

/// Returns `true` when `edition_id` can be deleted by the user (bundled editions `saheeh` and
/// `clear-quran` are non-deletable in Settings -> Translations & Tafaseer).
pub fn is_translation_deletable(edition_id: &str) -> bool {
    !is_bundled_translation(edition_id)
}

/// Resolves the next active translation ID after deleting `deleted_id`
/// (`components/screens/translations/TranslationsTab.tsx`: falls back to The Clear Quran).
pub fn resolve_translation_fallback_after_delete(active_id: &str, deleted_id: &str) -> String {
    if active_id == deleted_id {
        DELETE_ACTIVE_TRANSLATION_FALLBACK_ID.to_owned()
    } else {
        active_id.to_owned()
    }
}

/// Fallback display name when a language code is not present in `home:languages.*`
/// (`components/screens/TranslationsContent.tsx:174`: uppercase first character).
pub fn capitalize_language_code_fallback(code: &str) -> String {
    let trimmed = code.trim().to_ascii_lowercase();
    let mut chars = trimmed.chars();
    match chars.next() {
        Some(first) => {
            let mut out = first.to_uppercase().to_string();
            out.push_str(chars.as_str());
            out
        }
        None => String::new(),
    }
}

/// Returns the canonical English display name (`en/home.json::languages.*`) for a translation
/// language code, falling back to [`capitalize_language_code_fallback`] for unmapped codes.
pub fn english_translation_language_display_name(code: &str) -> String {
    let normalized = code.trim().to_ascii_lowercase();
    let known = match normalized.as_str() {
        "en" => Some("English"),
        "ar" => Some("Arabic"),
        "fr" => Some("French"),
        "de" => Some("German"),
        "es" => Some("Spanish"),
        "pt" => Some("Portuguese"),
        "ru" => Some("Russian"),
        "tr" => Some("Turkish"),
        "ur" => Some("Urdu"),
        "id" => Some("Indonesian"),
        "ms" => Some("Malay"),
        "bn" => Some("Bengali"),
        "hi" => Some("Hindi"),
        "fa" => Some("Persian"),
        "zh" => Some("Chinese"),
        "ja" => Some("Japanese"),
        "ko" => Some("Korean"),
        "it" => Some("Italian"),
        "nl" => Some("Dutch"),
        "pl" => Some("Polish"),
        "sv" => Some("Swedish"),
        "th" => Some("Thai"),
        "vi" => Some("Vietnamese"),
        "ha" => Some("Hausa"),
        "so" => Some("Somali"),
        "sw" => Some("Swahili"),
        "am" => Some("Amharic"),
        "az" => Some("Azerbaijani"),
        "bs" => Some("Bosnian"),
        "cs" => Some("Czech"),
        "dv" => Some("Dhivehi"),
        "ku" => Some("Kurdish"),
        "ml" => Some("Malayalam"),
        "no" => Some("Norwegian"),
        "ro" => Some("Romanian"),
        "sq" => Some("Albanian"),
        "ta" => Some("Tamil"),
        "tt" => Some("Tatar"),
        "ug" => Some("Uyghur"),
        "uz" => Some("Uzbek"),
        _ => None,
    };
    match known {
        Some(label) => label.to_owned(),
        None => capitalize_language_code_fallback(&normalized),
    }
}

/// Builds a locale-friendly collation key for comparing localized language names across
/// Latin and Arabic scripts (`localeCompare` parity for `TranslationsContent.tsx:466-470`).
///
/// Normalizes case and Arabic Alef hamza/madda forms (`أ`, `إ`, `آ`, `ٱ` -> `ا`) while
/// ignoring Arabic tashkeel diacritics so Arabic language names sort alphabetically by letter.
pub fn normalize_language_sort_key(display_name: &str) -> String {
    let mut out = String::with_capacity(display_name.len());
    for ch in display_name.trim().chars() {
        match ch {
            '\u{0622}' | '\u{0623}' | '\u{0625}' | '\u{0671}' => out.push('\u{0627}'),
            '\u{064B}'..='\u{065F}' | '\u{0670}' => {}
            _ => {
                for lower in ch.to_lowercase() {
                    out.push(lower);
                }
            }
        }
    }
    out
}

/// Sorts arbitrary translation language codes for the Settings picker using a caller-supplied
/// localized display-name resolver (`home:languages.{code}` in active UI language): English
/// (`"en"`) is pinned first, remaining codes are deduplicated and ordered alphabetically by
/// their localized display name (`TranslationsContent.tsx:466-470`).
pub fn sort_translation_language_codes_by_display_name<F>(
    codes: &[&str],
    display_name: F,
) -> Vec<String>
where
    F: Fn(&str) -> String,
{
    let mut seen = HashSet::new();
    let mut keyed: Vec<(String, String, String)> = codes
        .iter()
        .map(|c| c.trim().to_ascii_lowercase())
        .filter(|c| !c.is_empty() && seen.insert(c.clone()))
        .map(|code| {
            let label = display_name(&code);
            let sort_key = normalize_language_sort_key(&label);
            (code, sort_key, label)
        })
        .collect();
    keyed.sort_by(|a, b| match (a.0 == "en", b.0 == "en") {
        (true, false) => std::cmp::Ordering::Less,
        (false, true) => std::cmp::Ordering::Greater,
        _ => {
            a.1.cmp(&b.1)
                .then_with(|| a.2.cmp(&b.2))
                .then_with(|| a.0.cmp(&b.0))
        }
    });
    keyed.into_iter().map(|(code, _, _)| code).collect()
}

/// Returns all 48 distinct language codes from [`AVAILABLE_TRANSLATIONS`] with English (`"en"`)
/// pinned first and remaining codes sorted alphabetically by their English display name
/// (`TranslationsContent.tsx:466-470`).
pub fn static_translation_language_codes() -> Vec<&'static str> {
    let mut seen = HashSet::new();
    let mut codes: Vec<&'static str> = AVAILABLE_TRANSLATIONS
        .iter()
        .filter_map(|ed| seen.insert(ed.language).then_some(ed.language))
        .collect();
    codes.sort_by(|a, b| match (*a == "en", *b == "en") {
        (true, false) => std::cmp::Ordering::Less,
        (false, true) => std::cmp::Ordering::Greater,
        _ => {
            let a_label = english_translation_language_display_name(a);
            let b_label = english_translation_language_display_name(b);
            normalize_language_sort_key(&a_label)
                .cmp(&normalize_language_sort_key(&b_label))
                .then_with(|| a_label.cmp(&b_label))
                .then_with(|| a.cmp(b))
        }
    });
    codes
}

/// Sorts arbitrary translation language codes for the Settings picker: English (`"en"`) pinned
/// first, remaining codes deduplicated and ordered alphabetically by English display name
/// (`TranslationsContent.tsx:466-470`). Use [`sort_translation_language_codes_by_display_name`]
/// when sorting for a non-English UI locale (e.g., Arabic via `bayaan-i18n`).
pub fn sort_translation_language_codes_for_picker(codes: &[&str]) -> Vec<String> {
    sort_translation_language_codes_by_display_name(
        codes,
        english_translation_language_display_name,
    )
}
