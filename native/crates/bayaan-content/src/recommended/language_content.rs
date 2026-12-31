//! The PR #589 per-language translation and tafseer recommendations: the registry,
//! the smart defaults and the pending download planner.

use crate::catalog_data::{
    AVAILABLE_TAFASEER, AVAILABLE_TRANSLATIONS, BUNDLED_TRANSLATIONS, StaticTafseerEdition,
    StaticTranslationEdition,
};
use bayaan_models::LanguageCode;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

/// The translation a new installation shows (`store/mushafSettingsStore.ts`): the bundled
/// The Clear Quran. A translation someone already had is kept.
pub const DEFAULT_TRANSLATION_ID: &str = "clear-quran";

/// Bundled English tafseer imported offline on first launch (`ibn-kathir-tafseer-compact.json`).
pub const BUNDLED_TAFSEER_ID: &str = "169";

/// Recommended Quran translation & tafseer pair for one UI language.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct RecommendedLanguageContent {
    pub language: LanguageCode,
    /// Recommended translation ID (`"clear-quran"` or an ID in `AVAILABLE_TRANSLATIONS`),
    /// or `None` for Arabic (`LanguageCode::Ar`) which needs no translation.
    pub translation_id: Option<&'static str>,
    /// Recommended native tafseer ID in `AVAILABLE_TAFASEER`, or `None` when none is hosted.
    pub tafseer_id: Option<&'static str>,
    /// `false` for Arabic (`ar`), `true` for all other 19 languages.
    pub needs_translation: bool,
}

/// Complete PR #589 recommendation registry covering all 20 shipped UI languages.
pub const RECOMMENDED_CONTENT_BY_LANGUAGE: [RecommendedLanguageContent; 20] = [
    RecommendedLanguageContent {
        language: LanguageCode::En,
        translation_id: Some(DEFAULT_TRANSLATION_ID),
        tafseer_id: Some("169"),
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ar,
        translation_id: None,
        tafseer_id: Some("16"),
        needs_translation: false,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Id,
        translation_id: Some("id.indonesian"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ur,
        translation_id: Some("ur.jalandhry"),
        tafseer_id: Some("160"),
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Tr,
        translation_id: Some("tr.diyanet"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Fr,
        translation_id: Some("fr.hamidullah"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Bn,
        translation_id: Some("bn.bengali"),
        tafseer_id: Some("164"),
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ms,
        translation_id: Some("ms.basmeih"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Fa,
        translation_id: Some("fa.fooladvand"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Es,
        translation_id: Some("es.garcia"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::De,
        translation_id: Some("de.bubenheim"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ru,
        translation_id: Some("ru.kuliev"),
        tafseer_id: Some("170"),
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Hi,
        translation_id: Some("hi.hindi"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Sw,
        translation_id: Some("sw.barwani"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ha,
        translation_id: Some("ha.gumi"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Uz,
        translation_id: Some("uz.sodik"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Bs,
        translation_id: Some("bs.korkut"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Nl,
        translation_id: Some("nl.siregar"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ml,
        translation_id: Some("ml.abdulhameed"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ta,
        translation_id: Some("ta.tamil"),
        tafseer_id: None,
        needs_translation: true,
    },
];

/// Recommended offline downloads still pending for a given UI language.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PendingRecommendedDownloads {
    pub language: LanguageCode,
    pub translation: Option<StaticTranslationEdition>,
    pub tafseer: Option<StaticTafseerEdition>,
    pub has_pending_downloads: bool,
}

/// Returns the curated [`RecommendedLanguageContent`] for `lang` in O(1) time.
pub const fn recommended_content_for_language(lang: LanguageCode) -> RecommendedLanguageContent {
    match lang {
        LanguageCode::En => RECOMMENDED_CONTENT_BY_LANGUAGE[0],
        LanguageCode::Ar => RECOMMENDED_CONTENT_BY_LANGUAGE[1],
        LanguageCode::Id => RECOMMENDED_CONTENT_BY_LANGUAGE[2],
        LanguageCode::Ur => RECOMMENDED_CONTENT_BY_LANGUAGE[3],
        LanguageCode::Tr => RECOMMENDED_CONTENT_BY_LANGUAGE[4],
        LanguageCode::Fr => RECOMMENDED_CONTENT_BY_LANGUAGE[5],
        LanguageCode::Bn => RECOMMENDED_CONTENT_BY_LANGUAGE[6],
        LanguageCode::Ms => RECOMMENDED_CONTENT_BY_LANGUAGE[7],
        LanguageCode::Fa => RECOMMENDED_CONTENT_BY_LANGUAGE[8],
        LanguageCode::Es => RECOMMENDED_CONTENT_BY_LANGUAGE[9],
        LanguageCode::De => RECOMMENDED_CONTENT_BY_LANGUAGE[10],
        LanguageCode::Ru => RECOMMENDED_CONTENT_BY_LANGUAGE[11],
        LanguageCode::Hi => RECOMMENDED_CONTENT_BY_LANGUAGE[12],
        LanguageCode::Sw => RECOMMENDED_CONTENT_BY_LANGUAGE[13],
        LanguageCode::Ha => RECOMMENDED_CONTENT_BY_LANGUAGE[14],
        LanguageCode::Uz => RECOMMENDED_CONTENT_BY_LANGUAGE[15],
        LanguageCode::Bs => RECOMMENDED_CONTENT_BY_LANGUAGE[16],
        LanguageCode::Nl => RECOMMENDED_CONTENT_BY_LANGUAGE[17],
        LanguageCode::Ml => RECOMMENDED_CONTENT_BY_LANGUAGE[18],
        LanguageCode::Ta => RECOMMENDED_CONTENT_BY_LANGUAGE[19],
    }
}

/// Returns `true` if `edition_id` is one of the bundled English translations (`saheeh` / `clear-quran`).
pub fn is_bundled_translation(edition_id: &str) -> bool {
    BUNDLED_TRANSLATIONS
        .iter()
        .any(|e| e.identifier == edition_id)
}

/// Returns `true` if `edition_id` is the top recommended translation for `lang`.
pub fn is_recommended_translation(edition_id: &str, lang: LanguageCode) -> bool {
    recommended_content_for_language(lang).translation_id == Some(edition_id)
}

/// Returns `true` if `edition_id` is the top recommended tafseer for `lang`.
pub fn is_recommended_tafseer(edition_id: &str, lang: LanguageCode) -> bool {
    recommended_content_for_language(lang).tafseer_id == Some(edition_id)
}

/// Computes smart default active translation IDs for `lang` given currently installed editions.
///
/// - For Arabic (`LanguageCode::Ar`), returns an **empty** `Vec` (no translation shown by default).
/// - For all other languages, activates the recommended edition if installed (or bundled),
///   otherwise falls back to [`DEFAULT_TRANSLATION_ID`] when installed.
pub fn default_active_translations(
    lang: LanguageCode,
    installed_ids: &HashSet<String>,
) -> Vec<String> {
    let rec = recommended_content_for_language(lang);
    if !rec.needs_translation {
        return Vec::new();
    }
    if let Some(tid) = rec.translation_id
        && (installed_ids.contains(tid) || is_bundled_translation(tid))
    {
        return vec![tid.to_owned()];
    }
    if installed_ids.contains(DEFAULT_TRANSLATION_ID) {
        return vec![DEFAULT_TRANSLATION_ID.to_owned()];
    }
    Vec::new()
}

/// Computes smart default active tafseer ID for `lang` given currently installed tafaseer.
pub fn default_active_tafseer(
    lang: LanguageCode,
    installed_ids: &HashSet<String>,
) -> Option<String> {
    let rec = recommended_content_for_language(lang);
    if let Some(id) = rec.tafseer_id
        && installed_ids.contains(id)
    {
        return Some(id.to_owned());
    }
    if installed_ids.contains(BUNDLED_TAFSEER_ID) {
        return Some(BUNDLED_TAFSEER_ID.to_owned());
    }
    installed_ids.iter().next().cloned()
}

/// Returns recommended remote translation and/or tafseer editions not yet installed offline
/// for `lang` (used by onboarding and Settings language switch prompts).
pub fn pending_recommended_downloads(
    lang: LanguageCode,
    installed_translations: &HashSet<String>,
    installed_tafaseer: &HashSet<String>,
) -> PendingRecommendedDownloads {
    let rec = recommended_content_for_language(lang);

    let translation = rec
        .translation_id
        .filter(|id| !is_bundled_translation(id) && !installed_translations.contains(*id))
        .and_then(|id| {
            AVAILABLE_TRANSLATIONS
                .iter()
                .find(|e| e.identifier == id)
                .copied()
        });

    let tafseer = rec
        .tafseer_id
        .filter(|id| *id != BUNDLED_TAFSEER_ID && !installed_tafaseer.contains(*id))
        .and_then(|id| {
            AVAILABLE_TAFASEER
                .iter()
                .find(|e| e.identifier == id)
                .copied()
        });

    PendingRecommendedDownloads {
        language: lang,
        has_pending_downloads: translation.is_some() || tafseer.is_some(),
        translation,
        tafseer,
    }
}
