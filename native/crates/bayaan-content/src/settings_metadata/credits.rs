//! The static Credits screen: 6 sections and 26 items.

use super::BAYAAN_SUPPORT_URL;
use serde::{Deserialize, Serialize};

// ── Credits: 6 Sections / 26 Items (`app/(tabs)/(d.settings)/credits.tsx`) ──

pub const CREDITS_SECTION_COUNT: usize = 6;
pub const CREDITS_ITEM_COUNT: usize = 26;

/// Title representation for a Credit row: either a fixed brand/organization literal or an i18n key.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum CreditTitle {
    Literal(&'static str),
    I18nKey(&'static str),
}

/// Static specification for one Credits acknowledgment item (`credits.tsx:34-198`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CreditItemSpec {
    pub title: CreditTitle,
    pub description_i18n_key: &'static str,
    pub link: Option<&'static str>,
    /// True when Arabic digit post-processing MUST be disabled (`postProcess: []`) so license
    /// versions (`CC BY 4.0`, `CC BY-SA 4.0`, Tanzil URI) retain Latin digits.
    pub preserve_latin_digits: bool,
    /// True when the description template interpolates `{{appName}}`.
    pub interpolates_app_name: bool,
    /// True when the description template interpolates `{{supportUrl}}`.
    pub interpolates_support_url: bool,
}

/// Static specification for one Credits section.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CreditSectionSpec {
    pub id: &'static str,
    pub section_i18n_key: &'static str,
    pub items: &'static [CreditItemSpec],
}

const QURAN_DATA_CREDITS: [CreditItemSpec; 8] = [
    CreditItemSpec {
        title: CreditTitle::Literal("Quranic Universal Library"),
        description_i18n_key: "settings:credits.items.qul",
        link: Some("https://qul.tarteel.ai"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Quran Foundation API"),
        description_i18n_key: "settings:credits.items.quranFoundation",
        link: Some("https://api-docs.quran.foundation"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.kfgqpcTitle"),
        description_i18n_key: "settings:credits.items.kfgqpc",
        link: Some("https://qurancomplex.gov.sa"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("The Quranic Treebank"),
        description_i18n_key: "settings:credits.items.quranicTreebank",
        link: Some("https://github.com/NoorBayan/Quranic"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Quranic Arabic Corpus"),
        description_i18n_key: "settings:credits.items.quranicCorpus",
        link: Some("https://corpus.quran.com"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("MASAQ"),
        description_i18n_key: "settings:credits.items.masaq",
        link: Some("https://data.mendeley.com/datasets/9yvrzxktmr/5"),
        preserve_latin_digits: true,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Quranpedia"),
        description_i18n_key: "settings:credits.items.quranpedia",
        link: Some("https://quranpedia.net"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Tanzil Quran Text"),
        description_i18n_key: "settings:credits.items.tanzilText",
        link: Some("https://tanzil.net"),
        preserve_latin_digits: true,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
];

const AUDIO_SOURCE_CREDITS: [CreditItemSpec; 4] = [
    CreditItemSpec {
        title: CreditTitle::Literal("MP3Quran"),
        description_i18n_key: "settings:credits.items.mp3quran",
        link: Some("https://mp3quran.net"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.alafasyTitle"),
        description_i18n_key: "settings:credits.items.alafasy",
        link: Some("http://www.alafasy.tv"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.duraihimTitle"),
        description_i18n_key: "settings:credits.items.duraihim",
        link: Some("https://islamhouse.com"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.removalTitle"),
        description_i18n_key: "settings:credits.items.removal",
        link: Some(BAYAAN_SUPPORT_URL),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: true,
    },
];

const ADHKAR_SOURCE_CREDITS: [CreditItemSpec; 4] = [
    CreditItemSpec {
        title: CreditTitle::Literal("hisnmuslim.com"),
        description_i18n_key: "settings:credits.items.hisnmuslim",
        link: Some("https://www.hisnmuslim.com"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Tanzil"),
        description_i18n_key: "settings:credits.items.tanzil",
        link: Some("https://tanzil.net/trans/"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Wikipedia contributors"),
        description_i18n_key: "settings:credits.items.wikipediaNames",
        link: Some("https://creativecommons.org/licenses/by-sa/4.0/"),
        preserve_latin_digits: true,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("fitrahive/dua-dhikr"),
        description_i18n_key: "settings:credits.items.fitrahive",
        link: Some("https://github.com/fitrahive/dua-dhikr"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
];

const DESIGN_RESOURCE_CREDITS: [CreditItemSpec; 4] = [
    CreditItemSpec {
        title: CreditTitle::Literal("SVGRepo"),
        description_i18n_key: "settings:credits.items.svgrepo",
        link: Some("https://www.svgrepo.com"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.manropeTitle"),
        description_i18n_key: "settings:credits.items.manrope",
        link: Some("https://fonts.google.com/specimen/Manrope"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.uthmaniTitle"),
        description_i18n_key: "settings:credits.items.uthmani",
        link: Some("https://qurancomplex.gov.sa"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.quranComTitle"),
        description_i18n_key: "settings:credits.items.quranCom",
        link: Some("https://api-docs.quran.foundation"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
];

const OPEN_SOURCE_CREDITS: [CreditItemSpec; 3] = [
    CreditItemSpec {
        title: CreditTitle::Literal("React Native"),
        description_i18n_key: "settings:credits.items.reactNative",
        link: Some("https://reactnative.dev"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Expo"),
        description_i18n_key: "settings:credits.items.expo",
        link: Some("https://expo.dev"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("React Native Reanimated"),
        description_i18n_key: "settings:credits.items.reanimated",
        link: Some("https://docs.swmansion.com/react-native-reanimated/"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
];

const SPECIAL_THANKS_CREDITS: [CreditItemSpec; 3] = [
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.contributorsTitle"),
        description_i18n_key: "settings:credits.items.contributors",
        link: None,
        preserve_latin_digits: false,
        interpolates_app_name: true,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.betaTestersTitle"),
        description_i18n_key: "settings:credits.items.betaTesters",
        link: None,
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.communityTitle"),
        description_i18n_key: "settings:credits.items.community",
        link: None,
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
];

/// All 6 Credits sections (26 total items) in exact `app/(tabs)/(d.settings)/credits.tsx` order.
pub const CREDITS_SECTIONS: [CreditSectionSpec; CREDITS_SECTION_COUNT] = [
    CreditSectionSpec {
        id: "quranData",
        section_i18n_key: "settings:credits.sections.quranData",
        items: &QURAN_DATA_CREDITS,
    },
    CreditSectionSpec {
        id: "audioSources",
        section_i18n_key: "settings:credits.sections.audioSources",
        items: &AUDIO_SOURCE_CREDITS,
    },
    CreditSectionSpec {
        id: "adhkarSources",
        section_i18n_key: "settings:credits.sections.adhkarSources",
        items: &ADHKAR_SOURCE_CREDITS,
    },
    CreditSectionSpec {
        id: "designResources",
        section_i18n_key: "settings:credits.sections.designResources",
        items: &DESIGN_RESOURCE_CREDITS,
    },
    CreditSectionSpec {
        id: "openSource",
        section_i18n_key: "settings:credits.sections.openSource",
        items: &OPEN_SOURCE_CREDITS,
    },
    CreditSectionSpec {
        id: "specialThanks",
        section_i18n_key: "settings:credits.sections.specialThanks",
        items: &SPECIAL_THANKS_CREDITS,
    },
];

/// Returns all 6 canonical Credits sections.
pub const fn credits_sections() -> &'static [CreditSectionSpec; CREDITS_SECTION_COUNT] {
    &CREDITS_SECTIONS
}

/// Returns the total item count across all 6 Credits sections (`26`).
pub fn total_credits_items() -> usize {
    CREDITS_SECTIONS.iter().map(|s| s.items.len()).sum()
}
