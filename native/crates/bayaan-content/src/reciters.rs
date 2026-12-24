//! Real Reciters, Rewayat, and Audio URL Catalog Engine for Bayaan 4.0.
//!
//! Parses both Bayaan's bundled `reciters-fallback.json` (224 reciters) and live
//! paginated `/v1/reciters` API responses, normalizes all 21 Qira'at rewayat via
//! `rewayat-slugs.json` + canonical Qira'at metadata, filters by rewayah / style /
//! surah / favorites / collections / timestamps, and builds authoritative streaming,
//! verse-by-verse, word-by-word, timestamps CDN, and artwork URLs.

use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};

use bayaan_db::search::{
    ReciterSearchDoc, ReciterSearchIndex, ReciterSearchRewayah, UnifiedCatalogHit,
    UnifiedCatalogSearch,
};
use bayaan_models::{
    BayaanError, BayaanResult, LocalTimeContext, RecitationStyle, Reciter, ReciterRewayah,
    RewayahId, VerseKey,
};
use bayaan_quran::normalize::catalog_to_search_key;
use serde::{Deserialize, Deserializer, Serialize};

use crate::catalog_data::{RECITER_EN_KEY_TO_AR, RECITER_NAMES_AR};

/// Duplicate reciter merge entry (`utils/reciterMerges.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ReciterMerge {
    pub from_id: &'static str,
    pub from_slug: &'static str,
    pub from_name: &'static str,
    pub to_id: &'static str,
    pub to_slug: &'static str,
    pub to_name: &'static str,
}

/// Authoritative reciter merge rules from `origin/develop` `utils/reciterMerges.ts`.
pub const RECITER_MERGES: [ReciterMerge; 1] = [ReciterMerge {
    from_id: "37761060-bd83-4b46-8fec-e71627eb0531",
    from_slug: "yaser-salamah",
    from_name: "Yaser Salamah",
    to_id: "b5312425-cc6b-4e53-b862-5b389c5dea94",
    to_slug: "yasser-salamah",
    to_name: "Yasser Salamah",
}];

/// Returns the canonical reciter ID after applying [`RECITER_MERGES`].
pub fn canonical_reciter_id(id: &str) -> &str {
    RECITER_MERGES
        .iter()
        .find(|m| m.from_id == id)
        .map_or(id, |m| m.to_id)
}

/// Returns the canonical reciter slug after applying [`RECITER_MERGES`].
pub fn canonical_reciter_slug(slug: &str) -> &str {
    RECITER_MERGES
        .iter()
        .find(|m| m.from_slug == slug)
        .map_or(slug, |m| m.to_slug)
}

/// Folds merged duplicate reciter rows into their target reciter (moving non-duplicate rewayat).
pub fn fold_merged_reciters(mut reciters: Vec<CatalogReciter>) -> Vec<CatalogReciter> {
    let present_ids: HashSet<String> = reciters.iter().map(|r| r.id.clone()).collect();
    let active: Vec<&ReciterMerge> = RECITER_MERGES
        .iter()
        .filter(|m| present_ids.contains(m.from_id) && present_ids.contains(m.to_id))
        .collect();
    if active.is_empty() {
        return reciters;
    }

    let mut moved: HashMap<&str, Vec<CatalogRewayahStream>> = HashMap::new();
    let from_ids: HashSet<&str> = active.iter().map(|m| m.from_id).collect();
    for merge in &active {
        if let Some(from) = reciters.iter().find(|r| r.id == merge.from_id) {
            let entry = moved.entry(merge.to_id).or_default();
            for rw in &from.rewayat {
                let mut moved_rw = rw.clone();
                moved_rw.reciter_id = merge.to_id.to_owned();
                entry.push(moved_rw);
            }
        }
    }

    reciters.retain(|r| !from_ids.contains(r.id.as_str()));
    for reciter in &mut reciters {
        if let Some(extra) = moved.remove(reciter.id.as_str()) {
            let own: HashSet<String> = reciter.rewayat.iter().map(|rw| rw.id.clone()).collect();
            for rw in extra {
                if !own.contains(&rw.id) {
                    reciter.rewayat.push(rw);
                }
            }
        }
    }
    reciters
}

/// Mishary Alafasi: the default reciter until the user picks one (`store/reciterStore.ts`).
pub const BUILT_IN_DEFAULT_RECITER_ID: &str =
    crate::widget_car_planner::CAR_BUILT_IN_DEFAULT_RECITER_ID;

/// Authoritative 22 featured reciter names used for search tie-breaking and
/// playlist reciter resolution (`data/featuredReciters.ts` `FEATURED_RECITER_NAMES`).
pub const SEARCH_FEATURED_RECITER_NAMES: [&str; 22] = [
    "Albaraa Basfar",
    "Mishary Alafasi",
    "Abdulbasit Abdulsamad",
    "Mahmoud Khalil Al-Hussary",
    "Mohammed Siddiq Al-Minshawi",
    "Abdulrahman Alsudaes",
    "Saud Al-Shuraim",
    "Mohammed Ayyub",
    "Mohammed Jibreel",
    "Maher Al Meaqly",
    "Hazem Hassan",
    "Ahmad Deban",
    "Mohammed Hamed",
    "Ahmad Talib bin Humaid",
    "Idrees Abkr",
    "Abdullah Al-Johany",
    "Ahmad Al-Ajmy",
    "Saad Al-Ghamdi",
    "Mahmoud Ali Albanna",
    "Yasser Al-Dosari",
    "Ayyub Asif",
    "Haitham Aldukhain",
];

/// Resolves the authoritative Arabic display name for a reciter UUID from
/// [`RECITER_NAMES_AR`], transparently applying [`canonical_reciter_id`].
pub fn reciter_arabic_name_by_id(reciter_id: &str) -> Option<&'static str> {
    if let Some((_, ar)) = RECITER_NAMES_AR.iter().find(|&&(id, _)| id == reciter_id) {
        return Some(ar);
    }
    let canonical = canonical_reciter_id(reciter_id);
    if canonical != reciter_id {
        return RECITER_NAMES_AR
            .iter()
            .find(|&&(id, _)| id == canonical)
            .map(|&(_, ar)| ar);
    }
    None
}

/// Resolves the Arabic display name for a reciter matching `i18n/format.ts:122-139`:
/// first by ID (including merged canonical ID), then by normalized alphanumeric
/// English name key in [`RECITER_EN_KEY_TO_AR`].
pub fn reciter_arabic_name_for(reciter_id: &str, english_name: &str) -> Option<&'static str> {
    if let Some(ar) = reciter_arabic_name_by_id(reciter_id) {
        return Some(ar);
    }
    let key = normalize_alnum(english_name);
    if key.is_empty() {
        return None;
    }
    RECITER_EN_KEY_TO_AR
        .iter()
        .find(|&&(en_key, _)| en_key == key)
        .map(|&(_, ar)| ar)
}

/// Returns the user-facing display name for `reciter` in Arabic or English
/// (`i18n/format.ts` `getReciterDisplayName`).
pub fn reciter_display_name(reciter: &CatalogReciter, arabic: bool) -> &str {
    if arabic {
        if let Some(ar) = reciter
            .name_arabic
            .as_deref()
            .filter(|s| !s.trim().is_empty())
        {
            return ar;
        }
        if let Some(ar) = reciter_arabic_name_for(&reciter.id, &reciter.name) {
            return ar;
        }
    }
    &reciter.name
}

fn remap_merged_string(text: &str, merges: &[ReciterMerge]) -> Option<String> {
    for merge in merges {
        if text == merge.from_id {
            return Some(merge.to_id.to_owned());
        }
        if text == merge.from_slug {
            return Some(merge.to_slug.to_owned());
        }
        if text == merge.from_name {
            return Some(merge.to_name.to_owned());
        }
        if let Some(rest) = text.strip_prefix(merge.from_id)
            && (rest.starts_with('-') || rest.starts_with(':'))
        {
            return Some(format!("{}{rest}", merge.to_id));
        }
    }
    None
}

/// Deeply rewrites merged reciter references inside a JSON [`serde_json::Value`]
/// using custom `merges`, matching `utils/reciterMerges.ts` `remapMergedReciterRefs`.
///
/// Rewrites whole-string `from_id` / `from_slug` / `from_name` and `<from_id>-` /
/// `<from_id>:` prefixes in strings and object keys, preserves on-disk audio filenames
/// such as `001_<from_id>_<rw>.mp3`, deduplicates modified string arrays preserving
/// first-seen order, and preserves existing `to_id` keys on object key collisions.
/// Returns `(remapped_value, did_change)`.
pub fn remap_merged_reciter_value_with(
    value: serde_json::Value,
    merges: &[ReciterMerge],
) -> (serde_json::Value, bool) {
    match value {
        serde_json::Value::String(s) => match remap_merged_string(&s, merges) {
            Some(next) => (serde_json::Value::String(next), true),
            None => (serde_json::Value::String(s), false),
        },
        serde_json::Value::Array(items) => {
            let mut changed = false;
            let mut next = Vec::with_capacity(items.len());
            for item in items {
                let (mapped, item_changed) = remap_merged_reciter_value_with(item, merges);
                if item_changed {
                    changed = true;
                }
                next.push(mapped);
            }
            if !changed {
                return (serde_json::Value::Array(next), false);
            }
            if next.iter().all(serde_json::Value::is_string) {
                let mut seen: HashSet<String> = HashSet::with_capacity(next.len());
                let mut deduped = Vec::with_capacity(next.len());
                for item in next {
                    if let serde_json::Value::String(s) = item
                        && seen.insert(s.clone())
                    {
                        deduped.push(serde_json::Value::String(s));
                    }
                }
                return (serde_json::Value::Array(deduped), true);
            }
            (serde_json::Value::Array(next), true)
        }
        serde_json::Value::Object(map) => {
            let orig_keys: HashSet<String> = map.keys().cloned().collect();
            let mut changed = false;
            let mut next = serde_json::Map::with_capacity(map.len());
            for (key, child) in map {
                let (next_key, key_changed) = match remap_merged_string(&key, merges) {
                    Some(mapped) => (mapped, true),
                    None => (key, false),
                };
                let (next_child, child_changed) = remap_merged_reciter_value_with(child, merges);
                if key_changed || child_changed {
                    changed = true;
                }
                // A key that merges into one already present keeps the kept reciter's entry.
                if key_changed && orig_keys.contains(&next_key) {
                    continue;
                }
                next.insert(next_key, next_child);
            }
            (serde_json::Value::Object(next), changed)
        }
        other => (other, false),
    }
}

/// Deeply rewrites merged reciter references inside a JSON [`serde_json::Value`]
/// using [`RECITER_MERGES`]. Returns `(remapped_value, did_change)`.
pub fn remap_merged_reciter_value(value: serde_json::Value) -> (serde_json::Value, bool) {
    remap_merged_reciter_value_with(value, &RECITER_MERGES)
}

/// JSON string wrapper around [`remap_merged_reciter_value_with`] matching
/// `utils/reciterMerges.ts` `remapMergedReciterJson`. Returns `text` untouched
/// when no merge markers occur, JSON parsing fails, or nothing changes.
pub fn remap_merged_reciter_json_with(text: &str, merges: &[ReciterMerge]) -> String {
    let mentions = merges.iter().any(|m| {
        text.contains(m.from_id)
            || text.contains(&format!("\"{}\"", m.from_slug))
            || text.contains(&format!("\"{}\"", m.from_name))
    });
    if !mentions {
        return text.to_owned();
    }
    let Ok(parsed) = serde_json::from_str::<serde_json::Value>(text) else {
        return text.to_owned();
    };
    let (next, changed) = remap_merged_reciter_value_with(parsed, merges);
    if !changed {
        return text.to_owned();
    }
    serde_json::to_string(&next).unwrap_or_else(|_| text.to_owned())
}

/// JSON string wrapper around [`remap_merged_reciter_value`] using [`RECITER_MERGES`].
pub fn remap_merged_reciter_json(text: &str) -> String {
    remap_merged_reciter_json_with(text, &RECITER_MERGES)
}

/// Sorts reciters A–Z in a single flat run by the displayed name (Arabic or English),
/// ignoring case, accents, diacritics, and punctuation, tie-broken by reciter ID
/// (`utils/sortReciters.ts` `sortRecitersByName`).
pub fn sort_reciters_by_name<'a>(
    reciters: &[&'a CatalogReciter],
    arabic: bool,
) -> Vec<&'a CatalogReciter> {
    let mut keyed: Vec<(String, &'a CatalogReciter)> = reciters
        .iter()
        .map(|&r| (catalog_to_search_key(reciter_display_name(r, arabic)), r))
        .collect();
    keyed.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.id.cmp(&b.1.id)));
    keyed.into_iter().map(|(_, r)| r).collect()
}

/// Sorts a reciter's rewayat for profile tabs (`ReciterProfile.tsx:115-142`):
/// 1. Hafs + Murattal
/// 2. Hafs (any other style)
/// 3. Any rewayah with Murattal style
/// 4. Original array order preserved (stable sort).
pub fn sort_rewayat_for_profile(rewayat: &[CatalogRewayahStream]) -> Vec<&CatalogRewayahStream> {
    let mut out: Vec<&CatalogRewayahStream> = rewayat.iter().collect();
    out.sort_by_key(|rw| {
        let is_hafs = rw.slug == "hafs";
        let is_murattal = rw.style == RecitationStyle::Murattal;
        match (is_hafs, is_murattal) {
            (true, true) => 0u8,
            (true, false) => 1u8,
            (false, true) => 2u8,
            (false, false) => 3u8,
        }
    });
    out
}

/// Picks the first rewayah stream on `reciter` containing every surah in `surah_ids`
/// (an empty `surah_list` counts as complete), falling back to the reciter's first stream
/// (`SystemPlaylistDetail.tsx` `findBestRewayat`).
pub fn best_rewayah_for_surahs<'a>(
    reciter: &'a CatalogReciter,
    surah_ids: &[u16],
) -> Option<&'a CatalogRewayahStream> {
    reciter
        .rewayat
        .iter()
        .find(|rw| stream_covers_all_surahs(rw, surah_ids))
        .or_else(|| reciter.rewayat.first())
}

fn stream_covers_all_surahs(stream: &CatalogRewayahStream, surah_ids: &[u16]) -> bool {
    stream.surah_list.is_empty() || surah_ids.iter().all(|&s| stream.has_surah(s))
}

fn reciter_to_search_doc(reciter: &CatalogReciter) -> ReciterSearchDoc {
    ReciterSearchDoc {
        id: reciter.id.clone(),
        name: reciter.name.clone(),
        name_arabic: reciter.name_arabic.clone(),
        rewayat: reciter
            .rewayat
            .iter()
            .map(|rw| ReciterSearchRewayah {
                raw_name: rw.raw_name.clone(),
                style: rw.raw_style.clone(),
            })
            .collect(),
    }
}

fn check_cancel(cancel: Option<&AtomicBool>) -> BayaanResult<()> {
    if cancel.is_some_and(|flag| flag.load(Ordering::Relaxed)) {
        return Err(BayaanError::Cancelled);
    }
    Ok(())
}

/// Time-aware situational surah prompt emitted for Home, CarPlay, and Widgets.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct SituationalSurahPrompt {
    pub surah: u16,
    /// Stable reason identifier (`"friday_kahf"` or `"bedtime_mulk"`).
    pub reason_key: &'static str,
}

/// Deterministic situational surah rule using [`LocalTimeContext`]:
/// - Friday Al-Kahf (`18`) during Thu 18:00..Fri 18:59
/// - Bedtime Al-Mulk (`67`) during 21:00..03:59
pub const fn situational_surah_for_time(time: &LocalTimeContext) -> Option<SituationalSurahPrompt> {
    if time.is_friday_kahf_window() {
        Some(SituationalSurahPrompt {
            surah: 18,
            reason_key: "friday_kahf",
        })
    } else if time.is_bedtime_mulk_window() {
        Some(SituationalSurahPrompt {
            surah: 67,
            reason_key: "bedtime_mulk",
        })
    } else {
        None
    }
}

/// Deterministic 1..=114 Surah of the Day rotated by `time.local_epoch_day()`.
pub const fn surah_of_the_day(time: &LocalTimeContext) -> u16 {
    let day = time.local_epoch_day();
    (day.rem_euclid(114) as u16) + 1
}

/// Default Bayaan Reciters API base URL (`services/dataService.ts`).
pub const BAYAAN_API_BASE_URL: &str = "https://api.thebayaan.com";
/// Default Bayaan Timestamps CDN base URL (`services/timestamps/TimestampFetchService.ts`).
pub const BAYAAN_TIMESTAMPS_CDN_BASE: &str = "https://cdn.thebayaan.com/timestamps";
/// Current timestamps CDN cache-buster version (`TIMESTAMP_DATA_VERSION = 2`).
pub const TIMESTAMP_DATA_VERSION: u32 = 2;
/// Default Bayaan Car / Android Auto Surah Artwork CDN base URL.
pub const BAYAAN_CAR_SURAH_ARTWORK_BASE: &str = "https://cdn.thebayaan.com/assets/car/surah";
/// Default QuranCDN Word-by-Word audio base URL.
pub const QURANCDN_WBW_AUDIO_BASE: &str = "https://audio.qurancdn.com/wbw";

// ── Domain Types ────────────────────────────────────────────────────────────

/// Canonical metadata for one of the 21 Qira'at rewayat (mirrors `Bayaan/data/rewayat.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CanonicalRewayahInfo {
    pub slug: &'static str,
    /// Kebab-case registry ID from `data/rewayat.ts` (e.g. `"hafs-an-assem"`).
    pub rewayat_id: &'static str,
    /// Canonical `RewayahId` slug from `services/rewayah/RewayahIdentity.ts` (20 canonical slugs;
    /// `None` for the combined `"rowis-rawh-an-yakoob"` field recording).
    pub canonical_rewayah_id: Option<&'static str>,
    pub canonical_api_name: &'static str,
    pub display_name: &'static str,
    pub display_name_ar: &'static str,
    pub description: &'static str,
    pub teacher: &'static str,
    pub student: &'static str,
    pub aliases: &'static [&'static str],
    pub mushaf_rewayah: Option<RewayahId>,
}

/// Canonical order of the 10 Qira'at teachers (`develop-ref/data/rewayat.ts:354-365`).
pub const QIRAAT_TEACHERS: [&str; 10] = [
    "Nafi'",
    "Ibn Kathir",
    "Abu Amr",
    "Ibn Amir",
    "Asim",
    "Hamzah",
    "al-Kisa'i",
    "Abu Ja'far",
    "Ya'qub",
    "Khalaf al-Bazzar",
];

/// Canonical order of the 20 `RewayahId` slugs (`develop-ref/services/rewayah/RewayahIdentity.ts:44-65`).
pub const ALL_CANONICAL_REWAYAH_SLUGS: [&str; 20] = [
    "hafs",
    "shubah",
    "al-bazzi",
    "qunbul",
    "warsh",
    "qalun",
    "al-duri-abi-amr",
    "al-susi",
    "hisham",
    "ibn-dhakwan",
    "khalaf-an-hamzah",
    "khallad",
    "al-duri-al-kisai",
    "abu-al-harith",
    "ibn-jammaz",
    "ibn-wardan",
    "rawh",
    "ruwais",
    "idris",
    "ishaq",
];

/// Complete registry of all 21 Qira'at rewayat ordered by Qira'at teacher (`data/rewayat.ts:37-348`).
pub const CANONICAL_REWAYAT_REGISTRY: [CanonicalRewayahInfo; 21] = [
    CanonicalRewayahInfo {
        slug: "warsh",
        rewayat_id: "warsh-an-nafi",
        canonical_rewayah_id: Some("warsh"),
        canonical_api_name: "Warsh A'n Nafi'",
        display_name: "Warsh",
        display_name_ar: "ورش",
        description: "Narration of Warsh from Imam Nafi'",
        teacher: "Nafi'",
        student: "Warsh",
        aliases: &[
            "Warsh A'n Nafi' Men Tariq Alazraq",
            "Warsh A'n Nafi' Men Tariq Abi Baker Alasbahani",
        ],
        mushaf_rewayah: Some(RewayahId::Warsh),
    },
    CanonicalRewayahInfo {
        slug: "qalon",
        rewayat_id: "qalon-an-nafi",
        canonical_rewayah_id: Some("qalun"),
        canonical_api_name: "Qalon A'n Nafi'",
        display_name: "Qalun",
        display_name_ar: "قالون",
        description: "Narration of Qalun from Imam Nafi'",
        teacher: "Nafi'",
        student: "Qalun",
        aliases: &["Qalon A'n Nafi' Men Tariq Abi Nasheet"],
        mushaf_rewayah: Some(RewayahId::Qalun),
    },
    CanonicalRewayahInfo {
        slug: "al-bazzi",
        rewayat_id: "albizi-an-ibn-katheer",
        canonical_rewayah_id: Some("al-bazzi"),
        canonical_api_name: "Albizi A'n Ibn Katheer",
        display_name: "Al-Bazzi",
        display_name_ar: "البزي",
        description: "Narration of Al-Bazzi from Ibn Kathir",
        teacher: "Ibn Kathir",
        student: "Al-Bazzi",
        aliases: &["Albizi and Qunbol A'n Ibn Katheer"],
        mushaf_rewayah: Some(RewayahId::Bazzi),
    },
    CanonicalRewayahInfo {
        slug: "qunbul",
        rewayat_id: "qunbol-an-ibn-katheer",
        canonical_rewayah_id: Some("qunbul"),
        canonical_api_name: "Qunbol A'n Ibn Katheer",
        display_name: "Qunbul",
        display_name_ar: "قنبل",
        description: "Narration of Qunbul from Ibn Kathir",
        teacher: "Ibn Kathir",
        student: "Qunbul",
        aliases: &[],
        mushaf_rewayah: Some(RewayahId::Qunbul),
    },
    CanonicalRewayahInfo {
        slug: "al-duri-amr",
        rewayat_id: "aldori-an-abi-amr",
        canonical_rewayah_id: Some("al-duri-abi-amr"),
        canonical_api_name: "Aldori A'n Abi Amr",
        display_name: "Al-Duri (Abu Amr)",
        display_name_ar: "الدوري (أبو عمرو)",
        description: "Narration of Al-Duri from Abu Amr",
        teacher: "Abu Amr",
        student: "Al-Duri",
        aliases: &[],
        mushaf_rewayah: Some(RewayahId::Duri),
    },
    CanonicalRewayahInfo {
        slug: "al-susi",
        rewayat_id: "assosi-an-abi-amr",
        canonical_rewayah_id: Some("al-susi"),
        canonical_api_name: "Assosi A'n Abi Amr",
        display_name: "Al-Susi",
        display_name_ar: "السوسي",
        description: "Narration of Al-Susi from Abu Amr",
        teacher: "Abu Amr",
        student: "Al-Susi",
        aliases: &[],
        mushaf_rewayah: Some(RewayahId::Susi),
    },
    CanonicalRewayahInfo {
        slug: "ibn-dhakwan",
        rewayat_id: "ibn-thakwan-an-ibn-amer",
        canonical_rewayah_id: Some("ibn-dhakwan"),
        canonical_api_name: "Ibn Thakwan A'n Ibn Amer",
        display_name: "Ibn Dhakwan",
        display_name_ar: "ابن ذكوان",
        description: "Narration of Ibn Dhakwan from Ibn Amir",
        teacher: "Ibn Amir",
        student: "Ibn Dhakwan",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "hisham",
        rewayat_id: "hesham-an-ibn-amer",
        canonical_rewayah_id: Some("hisham"),
        canonical_api_name: "Hesham A'n Ibn Amer",
        display_name: "Hisham",
        display_name_ar: "هشام",
        description: "Narration of Hisham from Ibn Amir",
        teacher: "Ibn Amir",
        student: "Hisham",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "hafs",
        rewayat_id: "hafs-an-assem",
        canonical_rewayah_id: Some("hafs"),
        canonical_api_name: "Hafs A'n Assem",
        display_name: "Hafs",
        display_name_ar: "حفص",
        description: "Narration of Hafs from Imam Asim",
        teacher: "Asim",
        student: "Hafs",
        aliases: &[],
        mushaf_rewayah: Some(RewayahId::Hafs),
    },
    CanonicalRewayahInfo {
        slug: "shubah",
        rewayat_id: "shubah-an-assem",
        canonical_rewayah_id: Some("shubah"),
        canonical_api_name: "Shu'bah A'n Assem",
        display_name: "Shu'bah",
        display_name_ar: "شعبة",
        description: "Narration of Shu'bah from Imam Asim",
        teacher: "Asim",
        student: "Shu'bah",
        aliases: &[],
        mushaf_rewayah: Some(RewayahId::Shubah),
    },
    CanonicalRewayahInfo {
        slug: "khalaf",
        rewayat_id: "khalaf-an-hamzah",
        canonical_rewayah_id: Some("khalaf-an-hamzah"),
        canonical_api_name: "Khalaf A'n Hamzah",
        display_name: "Khalaf (Hamzah)",
        display_name_ar: "خلف (حمزة)",
        description: "Narration of Khalaf from Hamzah",
        teacher: "Hamzah",
        student: "Khalaf",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "khallad",
        rewayat_id: "khallad-an-hamzah",
        canonical_rewayah_id: Some("khallad"),
        canonical_api_name: "Khallad A'n Hamzah",
        display_name: "Khallad",
        display_name_ar: "خلاد",
        description: "Narration of Khallad from Hamzah",
        teacher: "Hamzah",
        student: "Khallad",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "al-duri-kisai",
        rewayat_id: "aldorai-an-alkisaai",
        canonical_rewayah_id: Some("al-duri-al-kisai"),
        canonical_api_name: "AlDorai A'n Al-Kisa'ai",
        display_name: "Al-Duri (al-Kisa'i)",
        display_name_ar: "الدوري (الكسائي)",
        description: "Narration of Al-Duri from al-Kisa'i",
        teacher: "al-Kisa'i",
        student: "Al-Duri",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "abu-al-harith",
        rewayat_id: "abu-al-harith-an-alkisai",
        canonical_rewayah_id: Some("abu-al-harith"),
        canonical_api_name: "Abu Al-Harith A'n Al-Kisa'i",
        display_name: "Abu al-Harith",
        display_name_ar: "أبو الحارث",
        description: "Narration of Abu al-Harith from al-Kisa'i",
        teacher: "al-Kisa'i",
        student: "Abu al-Harith",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "ibn-jammaz",
        rewayat_id: "ibn-jammaz-an-abi-jafar",
        canonical_rewayah_id: Some("ibn-jammaz"),
        canonical_api_name: "Ibn Jammaz A'n Abi Ja'far",
        display_name: "Ibn Jammaz",
        display_name_ar: "ابن جماز",
        description: "Narration of Ibn Jammaz from Abu Ja'far",
        teacher: "Abu Ja'far",
        student: "Ibn Jammaz",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "ibn-wardan",
        rewayat_id: "ibn-wardan-an-abi-jafar",
        canonical_rewayah_id: Some("ibn-wardan"),
        canonical_api_name: "Ibn Wardan A'n Abi Ja'far",
        display_name: "Ibn Wardan",
        display_name_ar: "ابن وردان",
        description: "Narration of Ibn Wardan from Abu Ja'far",
        teacher: "Abu Ja'far",
        student: "Ibn Wardan",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "ruwais-rawh",
        rewayat_id: "rowis-rawh-an-yakoob",
        canonical_rewayah_id: None,
        canonical_api_name: "Rowis and Rawh A'n Yakoob Al Hadrami",
        display_name: "Ruwais & Rawh",
        display_name_ar: "رويس وروح",
        description: "Narration of Ruwais and Rawh from Ya'qub al-Hadrami",
        teacher: "Ya'qub",
        student: "Ruwais and Rawh",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "rawh",
        rewayat_id: "rawh-an-yaqub",
        canonical_rewayah_id: Some("rawh"),
        canonical_api_name: "Rawh A'n Ya'qub",
        display_name: "Rawh",
        display_name_ar: "روح",
        description: "Narration of Rawh from Ya'qub al-Hadrami",
        teacher: "Ya'qub",
        student: "Rawh",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "ruwais",
        rewayat_id: "ruwais-an-yaqub",
        canonical_rewayah_id: Some("ruwais"),
        canonical_api_name: "Ruwais A'n Ya'qub",
        display_name: "Ruwais",
        display_name_ar: "رويس",
        description: "Narration of Ruwais from Ya'qub al-Hadrami",
        teacher: "Ya'qub",
        student: "Ruwais",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "idris",
        rewayat_id: "idris-an-khalaf",
        canonical_rewayah_id: Some("idris"),
        canonical_api_name: "Idris A'n Khalaf Al-Bazzar",
        display_name: "Idris",
        display_name_ar: "إدريس",
        description: "Narration of Idris from Khalaf al-Bazzar",
        teacher: "Khalaf al-Bazzar",
        student: "Idris",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "ishaq",
        rewayat_id: "ishaq-an-khalaf",
        canonical_rewayah_id: Some("ishaq"),
        canonical_api_name: "Ishaq A'n Khalaf Al-Bazzar",
        display_name: "Ishaq",
        display_name_ar: "إسحاق",
        description: "Narration of Ishaq from Khalaf al-Bazzar",
        teacher: "Khalaf al-Bazzar",
        student: "Ishaq",
        aliases: &[],
        mushaf_rewayah: None,
    },
];

/// Localized metadata for one of the 10 canonical Qira'at teachers (`data/rewayat.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QiraatTeacherInfo {
    pub key: String,
    pub i18n_person_key: String,
    pub name_en: String,
    pub name_ar: String,
}

/// Resolved `(teacher, student)` Qira'at classification for a DB rewayah name (`BrowseReciters.tsx`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResolvedRewayatTeacherStudent {
    pub teacher: String,
    pub student: String,
    pub canonical_slug: Option<String>,
    pub canonical_rewayah_id: Option<String>,
    pub display_name: String,
}

/// Deduplicated rewayah filter chip derived from present catalog reciters (`FilterModal.tsx:69-100`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AvailableRewayatChip {
    pub key: String,
    pub label_en: String,
    pub label_ar: String,
    pub reciter_count: u32,
}

/// Sort mode for `BrowseReciters` / `FilterModal` (`FilterModal.tsx:42`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum ReciterBrowseSortMode {
    #[default]
    Featured,
    Alphabetical,
    Favorites,
}

/// Complete composable filter + sort query for `BrowseAllReciters` (`BrowseReciters.tsx:272-361`).
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct BrowseRecitersFilter {
    pub surah_id: Option<u16>,
    pub query: Option<String>,
    pub teacher: Option<String>,
    pub student: Option<String>,
    pub styles: Vec<String>,
    pub rewayat_chip_keys: Vec<String>,
    pub sort_by: ReciterBrowseSortMode,
}

const QIRAAT_PEOPLE_LABELS: [(&str, &str, &str); 30] = [
    ("Nafi'", "nafi", "نافع"),
    ("Ibn Kathir", "ibnKathir", "ابن كثير"),
    ("Abu Amr", "abuAmr", "أبو عمرو"),
    ("Ibn Amir", "ibnAmir", "ابن عامر"),
    ("Asim", "asim", "عاصم"),
    ("Hamzah", "hamzah", "حمزة"),
    ("al-Kisa'i", "kisai", "الكسائي"),
    ("Abu Ja'far", "abuJafar", "أبو جعفر"),
    ("Ya'qub", "yaqub", "يعقوب"),
    ("Khalaf al-Bazzar", "khalafAlBazzar", "خلف البزار"),
    ("Warsh", "warsh", "ورش"),
    ("Qalun", "qalun", "قالون"),
    ("Al-Bazzi", "bazzi", "البزي"),
    ("Qunbul", "qunbul", "قنبل"),
    ("Al-Duri", "duri", "الدوري"),
    ("Al-Susi", "susi", "السوسي"),
    ("Ibn Dhakwan", "ibnDhakwan", "ابن ذكوان"),
    ("Hisham", "hisham", "هشام"),
    ("Hafs", "hafs", "حفص"),
    ("Shu'bah", "shubah", "شعبة"),
    ("Khalaf", "khalaf", "خلف"),
    ("Khallad", "khallad", "خلاد"),
    ("Abu al-Harith", "abuAlHarith", "أبو الحارث"),
    ("Ibn Jammaz", "ibnJammaz", "ابن جماز"),
    ("Ibn Wardan", "ibnWardan", "ابن وردان"),
    ("Ruwais and Rawh", "ruwaisAndRawh", "رويس وروح"),
    ("Rawh", "rawh", "روح"),
    ("Ruwais", "ruwais", "رويس"),
    ("Idris", "idris", "إدريس"),
    ("Ishaq", "ishaq", "إسحاق"),
];

/// Returns all 10 Qira'at teachers in exact canonical order (`QIRAAT_TEACHERS`).
pub fn qiraat_teachers() -> Vec<QiraatTeacherInfo> {
    QIRAAT_TEACHERS
        .iter()
        .map(|&teacher| {
            let (i18n_key, name_ar) = QIRAAT_PEOPLE_LABELS
                .iter()
                .find(|&&(en, _, _)| en == teacher)
                .map_or(("", teacher), |&(_, k, ar)| (k, ar));
            QiraatTeacherInfo {
                key: teacher.to_owned(),
                i18n_person_key: i18n_key.to_owned(),
                name_en: teacher.to_owned(),
                name_ar: name_ar.to_owned(),
            }
        })
        .collect()
}

/// Returns the localized display label for a registry `teacher` or `student` name
/// (`data/rewayat.ts::getRewayatPersonLabel`). Unknown names are returned unchanged.
pub fn qiraat_person_label(name: &str, arabic: bool) -> String {
    if !arabic {
        return name.to_owned();
    }
    QIRAAT_PEOPLE_LABELS
        .iter()
        .find(|&&(en, _, _)| en == name)
        .map_or_else(|| name.to_owned(), |&(_, _, ar)| ar.to_owned())
}

/// Exact DB rewayah name & alias lookup matching `data/rewayat.ts::resolveRewayatName`.
pub fn resolve_rewayat_entry(db_name: &str) -> Option<&'static CanonicalRewayahInfo> {
    let trimmed = db_name.trim();
    if trimmed.is_empty() {
        return None;
    }
    CANONICAL_REWAYAT_REGISTRY.iter().find(|entry| {
        entry.canonical_api_name == trimmed
            || entry.aliases.contains(&trimmed)
            || entry.canonical_api_name.eq_ignore_ascii_case(trimmed)
            || entry
                .aliases
                .iter()
                .any(|alias| alias.eq_ignore_ascii_case(trimmed))
    })
}

/// Resolves a navigation parameter (DB name, alias, slug, `rewayat_id`, `RewayahIdentity` slug,
/// display name, or student name) to its canonical registry entry (used by Home "Explore by Rewayah").
pub fn resolve_rewayat_input(raw_or_slug: &str) -> Option<&'static CanonicalRewayahInfo> {
    let trimmed = raw_or_slug.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Some(exact) = resolve_rewayat_entry(trimmed) {
        return Some(exact);
    }
    let lower = trimmed.to_ascii_lowercase();
    let legacy_mapped = match lower.as_str() {
        "shouba" => "shubah",
        "bazzi" => "al-bazzi",
        "qumbul" => "qunbul",
        "qaloon" => "qalun",
        "doori" => "al-duri-abi-amr",
        "soosi" => "al-susi",
        "ruways" => "ruwais",
        "ruways-rawh" | "rowis-rawh-an-yakoob" => "ruwais-rawh",
        other => other,
    };
    CANONICAL_REWAYAT_REGISTRY.iter().find(|entry| {
        entry.slug.eq_ignore_ascii_case(legacy_mapped)
            || entry.rewayat_id.eq_ignore_ascii_case(legacy_mapped)
            || entry
                .canonical_rewayah_id
                .is_some_and(|cid| cid.eq_ignore_ascii_case(legacy_mapped))
            || entry.display_name.eq_ignore_ascii_case(trimmed)
            || entry.student.eq_ignore_ascii_case(trimmed)
    })
}

/// Resolves a DB rewayah name to one of the 20 canonical `RewayahId` slugs
/// (`services/rewayah/RewayahIdentity.ts::resolveRewayahFromName`).
/// Returns `None` for combined field recordings (`"Rowis and Rawh A'n Yakoob Al Hadrami"`) or unknowns.
pub fn resolve_rewayah_id_from_name(db_name: &str) -> Option<&'static str> {
    resolve_rewayat_entry(db_name).and_then(|entry| entry.canonical_rewayah_id)
}

/// Resolves `(teacher, student)` for a DB rewayah name matching `BrowseReciters.tsx:78-98`
/// (registry first, falling back to splitting on `"A'n"`).
pub fn resolve_rewayat_teacher_student(db_name: &str) -> Option<ResolvedRewayatTeacherStudent> {
    let trimmed = db_name.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Some(entry) = resolve_rewayat_entry(trimmed) {
        return Some(ResolvedRewayatTeacherStudent {
            teacher: entry.teacher.to_owned(),
            student: entry.student.to_owned(),
            canonical_slug: Some(entry.slug.to_owned()),
            canonical_rewayah_id: entry.canonical_rewayah_id.map(str::to_owned),
            display_name: entry.display_name.to_owned(),
        });
    }
    let (student_part, teacher_part) = trimmed.split_once("A'n")?;
    let student = student_part.trim();
    let teacher = teacher_part.trim();
    if student.is_empty() || teacher.is_empty() {
        return None;
    }
    Some(ResolvedRewayatTeacherStudent {
        teacher: teacher.to_owned(),
        student: student.to_owned(),
        canonical_slug: None,
        canonical_rewayah_id: None,
        display_name: trimmed.to_owned(),
    })
}

/// Curated editorial reciter collections (mirrors `Bayaan/data/reciterCollections.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ReciterCollectionKind {
    Featured,
    Trending,
    BayaanOriginals,
    Tajweed,
    Memorization,
    BeginnerFriendly,
    DiverseRewayat,
}

/// One moshaf / rewayah recitation stream offered by a reciter.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CatalogRewayahStream {
    pub id: String,
    pub reciter_id: String,
    /// Raw API rewayah name (e.g. `"Hafs A'n Assem"`).
    pub raw_name: String,
    /// Canonical URL/filter slug (e.g. `"hafs"`, `"warsh"`, `"qalon"`, `"al-duri-amr"`).
    pub slug: String,
    /// Clean user-facing label (e.g. `"Hafs"`, `"Warsh"`, `"Qalun"`).
    pub display_name: String,
    /// Mapped Mushaf [`RewayahId`] when one of Bayaan's 8 Mushaf rewayat applies.
    pub mushaf_rewayah: Option<RewayahId>,
    pub raw_style: String,
    pub style: RecitationStyle,
    /// Normalized audio server base URL (trailing slash trimmed).
    pub server_url: String,
    pub surah_total: u16,
    /// Sorted unique valid 1..=114 surah numbers available on this stream.
    pub surah_list: Vec<u16>,
    pub source_type: Option<String>,
    pub mp3quran_read_id: Option<u32>,
    pub qdc_reciter_id: Option<u32>,
    pub has_timestamps: bool,
    pub timestamps_surah_list: Vec<u16>,
}

impl CatalogRewayahStream {
    /// Returns `true` if `surah` (1..=114) is available on this stream.
    pub fn has_surah(&self, surah: u16) -> bool {
        if !(1..=114).contains(&surah) {
            return false;
        }
        self.surah_list.is_empty() || self.surah_list.binary_search(&surah).is_ok()
    }

    /// Returns `true` if all 114 surahs are available on this stream.
    pub fn is_complete_quran(&self) -> bool {
        self.surah_total >= 114 || self.surah_list.len() >= 114
    }

    /// Builds the streaming MP3 URL for `surah` (1..=114), applying Bayaan's exact
    /// Cloudflare R2 `?v=2` cache-buster overrides from `utils/audioFileUrl.ts`.
    pub fn audio_url(&self, surah: u16) -> BayaanResult<String> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        if !self.has_surah(surah) {
            return Err(BayaanError::NotFound {
                entity: "reciter_surah".to_owned(),
                key: format!("{}:{}:{surah}", self.reciter_id, self.id),
            });
        }
        Ok(build_surah_audio_url(&self.server_url, &self.id, surah))
    }

    /// Converts into the UniFFI-shared [`bayaan_models::ReciterRewayah`] record.
    pub fn to_model(&self) -> ReciterRewayah {
        ReciterRewayah {
            id: self.id.clone(),
            reciter_id: self.reciter_id.clone(),
            name: self.raw_name.clone(),
            rewayah_id: self.mushaf_rewayah,
            style: self.style,
            server_url: self.server_url.clone(),
            surah_total: self.surah_total,
            surah_list: self.surah_list.clone(),
        }
    }
}

/// Full reciter catalog record.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CatalogReciter {
    pub id: String,
    pub name: String,
    pub name_arabic: Option<String>,
    pub slug: String,
    pub image_url: Option<String>,
    pub date: Option<String>,
    pub rewayat: Vec<CatalogRewayahStream>,
}

impl CatalogReciter {
    /// Returns the first Hafs stream of any style, else the first stream.
    pub fn default_rewayah(&self) -> Option<&CatalogRewayahStream> {
        self.hafs_first_rewayat().first().copied()
    }

    /// The streams with the first Hafs one moved to the front and the rest in catalog order
    /// (`store/reciterStore.ts` `withHafsFirst`). RN orders only its default reciter this way.
    pub fn hafs_first_rewayat(&self) -> Vec<&CatalogRewayahStream> {
        let mut streams: Vec<&CatalogRewayahStream> = self.rewayat.iter().collect();
        if let Some(hafs) = streams.iter().position(|r| r.slug == "hafs") {
            streams[..=hafs].rotate_right(1);
        }
        streams
    }

    /// The stream to play `surah` in when the caller has no rewayah, such as a loved surah saved
    /// without one: the first that has the surah, else the first
    /// (`utils/rewayatForSurah.ts` `defaultRewayatIdForSurah`).
    pub fn rewayah_for_surah(&self, surah: u16) -> Option<&CatalogRewayahStream> {
        self.rewayat
            .iter()
            .find(|r| r.has_surah(surah))
            .or_else(|| self.rewayat.first())
    }

    /// Returns true if any rewayah of this reciter offers all 114 surahs.
    pub fn has_complete_quran(&self) -> bool {
        self.rewayat
            .iter()
            .any(CatalogRewayahStream::is_complete_quran)
    }

    /// Returns true if any rewayah of this reciter supports Follow-Along timestamps.
    pub fn has_timestamps(&self) -> bool {
        self.rewayat.iter().any(|r| r.has_timestamps)
    }

    /// Returns the highest surah count across this reciter's streams.
    pub fn max_surah_count(&self) -> u16 {
        self.rewayat
            .iter()
            .map(|r| r.surah_total.max(r.surah_list.len() as u16))
            .max()
            .unwrap_or(0)
    }

    /// Converts into the UniFFI-shared [`bayaan_models::Reciter`] record.
    pub fn to_model(&self) -> Reciter {
        Reciter {
            id: self.id.clone(),
            name: self.name.clone(),
            name_arabic: self.name_arabic.clone(),
            image_url: self.image_url.clone(),
            rewayat: self
                .rewayat
                .iter()
                .map(CatalogRewayahStream::to_model)
                .collect(),
        }
    }
}

/// Resolved reciter portrait / artwork reference.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterArtwork {
    pub reciter_id: String,
    /// HTTPS-normalized remote image URL when present in catalog.
    pub remote_url: Option<String>,
    /// Canonical hyphenated local asset key (mirrors `reciterImages.ts`).
    pub local_asset_key: String,
    /// Optional CDN fallback URL constructed when `cdn_base` is supplied.
    pub cdn_fallback_url: Option<String>,
}

/// Summary count of reciters offering a given canonical rewayah.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RewayahCatalogSummary {
    pub slug: String,
    pub display_name: String,
    pub teacher: String,
    pub mushaf_rewayah: Option<RewayahId>,
    pub reciter_count: u32,
}

/// Sort order for reciter directory queries.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub enum ReciterSortOrder {
    #[default]
    Default,
    NameAsc,
    SurahCountDesc,
    FavoritesFirst,
}

/// Composable query & filter criteria for [`ReciterCatalog::search_and_filter`].
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterFilter {
    pub query: Option<String>,
    pub rewayah_slug: Option<String>,
    pub mushaf_rewayah: Option<RewayahId>,
    pub style: Option<RecitationStyle>,
    pub has_surah: Option<u16>,
    pub complete_quran_only: bool,
    pub has_timestamps_only: bool,
    pub favorites_only: bool,
    pub collection: Option<ReciterCollectionKind>,
    pub sort: ReciterSortOrder,
}

/// Verse-by-verse audio source pattern for [`verse_audio_url`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum VerseAudioSource {
    /// Standard EveryAyah folder (e.g. `"Alafasy_128kbps"` ->
    /// `https://everyayah.com/data/Alafasy_128kbps/001001.mp3`).
    EveryAyah { folder: String },
    /// QuranCDN / verses.quran.com path (e.g. `"Alafasy/mp3"` ->
    /// `https://verses.quran.com/Alafasy/mp3/001001.mp3`).
    QuranCdn { reciter_path: String },
    /// Custom base URL appending `/{surah:03}{ayah:03}.mp3`.
    BaseUrl { base_url: String },
    /// Custom template supporting `{surah}`, `{surah_padded}`, `{ayah}`,
    /// `{ayah_padded}`, and `{verse_key}` placeholders.
    Template { template: String },
}

// ── Reciter Catalog Engine ──────────────────────────────────────────────────

/// Thread-safe, indexed catalog of Quran reciters, rewayat streams, and audio URL builders.
#[derive(Debug, Clone)]
pub struct ReciterCatalog {
    reciters: Vec<CatalogReciter>,
    id_index: HashMap<String, usize>,
    slug_index: HashMap<String, usize>,
    rewayat_index: HashMap<String, (usize, usize)>,
    rewayah_slug_map: HashMap<String, String>,
    unified_search: UnifiedCatalogSearch,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<ReciterCatalog>();
};

impl ReciterCatalog {
    /// Loads reciters from a JSON file (`reciters-fallback.json` or live API response JSON).
    pub fn from_json_file(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to read reciters JSON '{}': {e}",
                path.as_ref().display()
            ),
        })?;
        Self::from_json_str(&content, None)
    }

    /// Loads reciters JSON alongside an optional `rewayat-slugs.json` mapping file.
    pub fn from_json_files(
        reciters_path: impl AsRef<Path>,
        rewayat_slugs_path: Option<&Path>,
    ) -> BayaanResult<Self> {
        let reciters_json =
            std::fs::read_to_string(reciters_path.as_ref()).map_err(|e| BayaanError::IoError {
                message: format!(
                    "failed to read reciters JSON '{}': {e}",
                    reciters_path.as_ref().display()
                ),
            })?;
        let slugs_json = match rewayat_slugs_path {
            Some(p) => Some(
                std::fs::read_to_string(p).map_err(|e| BayaanError::IoError {
                    message: format!("failed to read rewayat slugs JSON '{}': {e}", p.display()),
                })?,
            ),
            None => None,
        };
        Self::from_json_str(&reciters_json, slugs_json.as_deref())
    }

    /// Parses reciters JSON (either bare JSON array `[...]` or live API envelope
    /// `{"data": [...], "meta": {...}}`) plus optional `rewayat-slugs.json`.
    pub fn from_json_str(
        reciters_json: &str,
        rewayat_slugs_json: Option<&str>,
    ) -> BayaanResult<Self> {
        let mut slug_map = default_rewayah_slug_map();
        if let Some(slugs_str) = rewayat_slugs_json {
            let parsed: RawRewayatSlugs =
                serde_json::from_str(slugs_str).map_err(|e| BayaanError::SerializationError {
                    message: format!("failed to parse rewayat-slugs JSON: {e}"),
                })?;
            for (k, v) in parsed.rewayat {
                slug_map.insert(k.to_lowercase(), v);
            }
        }

        let raw_list = parse_raw_reciter_list(reciters_json)?;
        Ok(Self::build(raw_list, slug_map))
    }

    /// Merges a fresh API response page (`{"data": [...]}` or `[...]`) into this catalog,
    /// updating existing reciters by ID and appending newly added reciters.
    pub fn merge_api_json(&mut self, api_json: &str) -> BayaanResult<usize> {
        let incoming = parse_raw_reciter_list(api_json)?;
        let count = incoming.len();
        let mut by_id: HashMap<String, CatalogReciter> =
            self.reciters.drain(..).map(|r| (r.id.clone(), r)).collect();

        for raw in incoming {
            let reciter = convert_raw_reciter(raw, &self.rewayah_slug_map);
            by_id.insert(reciter.id.clone(), reciter);
        }

        let mut merged: Vec<CatalogReciter> = by_id.into_values().collect();
        merged.sort_by_cached_key(|a| (a.name.to_lowercase(), a.id.clone()));

        let rebuilt = Self::from_converted(merged, self.rewayah_slug_map.clone());
        *self = rebuilt;
        Ok(count)
    }

    /// Replaces the whole catalog with the pages of one complete API download, in API order, so
    /// reciters the backend removed disappear (`services/dataService.ts` `populateReciters`).
    ///
    /// Leaves the catalog unchanged when a page is malformed (`Err`) or there are no reciters
    /// (`Ok(0)`). Timestamp marks are not carried over: call [`Self::mark_timestamp_rewayat_ids`]
    /// again. Returns the number of reciters now listed.
    pub fn replace_from_api_pages<S: AsRef<str>>(&mut self, pages: &[S]) -> BayaanResult<usize> {
        let mut seen: HashSet<String> = HashSet::new();
        let mut rows = Vec::new();
        for page in pages {
            for raw in parse_raw_reciter_list(page.as_ref())? {
                // A row can repeat when the list shifts between two page requests.
                if seen.insert(raw.id.clone()) {
                    rows.push(raw);
                }
            }
        }
        if rows.is_empty() {
            return Ok(0);
        }
        *self = Self::build(rows, self.rewayah_slug_map.clone());
        Ok(self.len())
    }

    /// Marks timestamp-supported rewayat IDs (e.g. from `TimestampsDb::list_reciters`).
    pub fn mark_timestamp_rewayat_ids(&mut self, supported_rewayat_ids: &HashSet<String>) {
        for reciter in &mut self.reciters {
            for rw in &mut reciter.rewayat {
                if supported_rewayat_ids.contains(&rw.id) {
                    rw.has_timestamps = true;
                }
            }
        }
    }

    fn build(raw_list: Vec<RawReciter>, slug_map: HashMap<String, String>) -> Self {
        let converted: Vec<CatalogReciter> = raw_list
            .into_iter()
            .map(|r| convert_raw_reciter(r, &slug_map))
            .collect();
        Self::from_converted(converted, slug_map)
    }

    fn from_converted(
        reciters: Vec<CatalogReciter>,
        rewayah_slug_map: HashMap<String, String>,
    ) -> Self {
        let reciters = fold_merged_reciters(reciters);
        let mut id_index = HashMap::with_capacity(reciters.len());
        let mut slug_index = HashMap::with_capacity(reciters.len());
        let mut rewayat_index = HashMap::new();

        for (r_idx, reciter) in reciters.iter().enumerate() {
            id_index.insert(reciter.id.clone(), r_idx);
            slug_index.insert(reciter.slug.clone(), r_idx);
            for (rw_idx, rw) in reciter.rewayat.iter().enumerate() {
                rewayat_index.insert(rw.id.clone(), (r_idx, rw_idx));
            }
        }

        let search_docs: Vec<ReciterSearchDoc> =
            reciters.iter().map(reciter_to_search_doc).collect();
        let unified_search = UnifiedCatalogSearch::new(&search_docs);

        Self {
            reciters,
            id_index,
            slug_index,
            rewayat_index,
            rewayah_slug_map,
            unified_search,
        }
    }

    // ── Queries ─────────────────────────────────────────────────────────────

    /// Returns all reciters in catalog order.
    pub fn all(&self) -> &[CatalogReciter] {
        &self.reciters
    }

    /// Exports all reciters as [`ReciterSearchDoc`] values for fuzzy catalog indexing.
    pub fn to_search_docs(&self) -> Vec<ReciterSearchDoc> {
        self.reciters.iter().map(reciter_to_search_doc).collect()
    }

    /// Borrows the prebuilt [`ReciterSearchIndex`] zero-copy (avoids cloning all 224 reciters).
    pub fn reciter_search_index(&self) -> &ReciterSearchIndex {
        self.unified_search.reciters()
    }

    /// Returns a cloned [`ReciterSearchIndex`] built over this catalog.
    pub fn build_reciter_search_index(&self) -> ReciterSearchIndex {
        self.unified_search.reciters().clone()
    }

    /// Returns a cloned [`UnifiedCatalogSearch`] (all 114 surahs + this reciter catalog).
    pub fn build_unified_catalog_search(&self) -> UnifiedCatalogSearch {
        self.unified_search.clone()
    }

    /// Ranks reciters against `query` using the exact `origin/develop` `rankReciters`
    /// fuzzy engine (with automatic `allow_one_missing_word` fallback and cancellation).
    pub fn rank_reciters(
        &self,
        query: &str,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<&CatalogReciter>> {
        check_cancel(cancel)?;
        if query.trim().is_empty() {
            return Ok(self.reciters.iter().collect());
        }
        let hits = self.unified_search.reciters().rank(query, None, cancel)?;
        Ok(hits
            .into_iter()
            .filter_map(|h| self.id_index.get(&h.item).map(|&idx| &self.reciters[idx]))
            .collect())
    }

    /// Ranks a subset `within` of reciters against `query` (`rankReciters(query, within)`).
    pub fn rank_reciters_within<'a>(
        &self,
        query: &str,
        within: &[&'a CatalogReciter],
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<&'a CatalogReciter>> {
        check_cancel(cancel)?;
        if query.trim().is_empty() {
            return Ok(within.to_vec());
        }
        let by_id: HashMap<&str, &'a CatalogReciter> =
            within.iter().map(|&r| (r.id.as_str(), r)).collect();
        let docs: Vec<ReciterSearchDoc> = within.iter().map(|r| reciter_to_search_doc(r)).collect();
        let subset_index = ReciterSearchIndex::new(&docs);
        let hits = subset_index.rank(query, None, cancel)?;
        Ok(hits
            .into_iter()
            .filter_map(|h| by_id.get(h.item.as_str()).copied())
            .collect())
    }

    /// Runs Home / Universal catalog search across all 114 surahs and all reciters
    /// (`createCatalogSearch().search(query)`).
    pub fn search_universal_catalog(
        &self,
        query: &str,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<UnifiedCatalogHit>> {
        self.unified_search.search(query, cancel)
    }

    /// Returns all reciters sorted A–Z by their displayed name (Arabic or English).
    pub fn sorted_by_name(&self, arabic: bool) -> Vec<&CatalogReciter> {
        let refs: Vec<&CatalogReciter> = self.reciters.iter().collect();
        sort_reciters_by_name(&refs, arabic)
    }

    /// Resolves the best `(CatalogReciter, CatalogRewayahStream)` for a surah-only
    /// curated system playlist (`SystemPlaylistDetail.tsx:96-156`):
    /// 1. Scans [`SEARCH_FEATURED_RECITER_NAMES`] in order for a reciter having a
    ///    rewayah that covers every surah in `surah_ids`.
    /// 2. Falls back to [`ReciterCollectionKind::Featured`] and then the full catalog.
    pub fn resolve_reciter_for_playlist(
        &self,
        surah_ids: &[u16],
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        self.first_reciter_covering(&SEARCH_FEATURED_RECITER_NAMES, surah_ids)
    }

    /// Like [`Self::resolve_reciter_for_playlist`], but scans the featured names in an order
    /// shuffled by `seed`: RN offers another featured reciter each time a playlist is opened
    /// (`data/featuredReciters.ts` `getFeaturedReciters`). Keep one seed per opened screen.
    pub fn resolve_reciter_for_playlist_seeded(
        &self,
        surah_ids: &[u16],
        seed: i64,
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        let names = crate::recommended::seeded_shuffle(&SEARCH_FEATURED_RECITER_NAMES, seed);
        self.first_reciter_covering(&names, surah_ids)
    }

    fn first_reciter_covering(
        &self,
        featured_names: &[&str],
        surah_ids: &[u16],
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        let featured = featured_names.iter().filter_map(|name| {
            let norm = normalize_alnum(name);
            self.reciters
                .iter()
                .find(|r| normalize_alnum(&r.name) == norm)
        });
        featured
            .chain(self.collection(ReciterCollectionKind::Featured, None))
            .chain(&self.reciters)
            .find_map(|rec| {
                rec.rewayat
                    .iter()
                    .find(|rw| stream_covers_all_surahs(rw, surah_ids))
                    .map(|rw| (rec, rw))
            })
    }

    /// The default reciter: `picked_id` (the user's choice) when it is in the catalog, else
    /// [`BUILT_IN_DEFAULT_RECITER_ID`], else the first reciter with a Hafs rewayah, else the
    /// first (`store/reciterStore.ts` `resolveDefaultReciter`). `None` while the catalog is empty.
    pub fn resolve_default_reciter(&self, picked_id: Option<&str>) -> Option<&CatalogReciter> {
        picked_id
            .and_then(|id| self.get(id))
            .or_else(|| self.get(BUILT_IN_DEFAULT_RECITER_ID))
            .or_else(|| {
                self.reciters
                    .iter()
                    .find(|r| r.rewayat.iter().any(|rw| rw.slug == "hafs"))
            })
            .or_else(|| self.reciters.first())
    }

    /// What "Use default reciter" plays for `surah`: the default reciter in
    /// `preferred_rewayat_id` (the rewayah the user last chose for this reciter) when that has the
    /// surah, else in the first stream that has it, Hafs first (`hooks/useReciterSelection.ts`).
    /// `None` when the default reciter has not recorded the surah: ask for another reciter.
    pub fn default_playback(
        &self,
        picked_id: Option<&str>,
        preferred_rewayat_id: Option<&str>,
        surah: u16,
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        let reciter = self.resolve_default_reciter(picked_id)?;
        let mut streams = reciter.hafs_first_rewayat();
        streams.retain(|rw| rw.has_surah(surah));
        let stream = streams
            .iter()
            .find(|rw| Some(rw.id.as_str()) == preferred_rewayat_id)
            .or_else(|| streams.first())?;
        Some((reciter, *stream))
    }

    /// What a widget command without a rewayah plays: the fullest stream that has `surah`, the
    /// first on a tie. `has_ayah` prefers a Hafs stream, because a widget sends a Hafs ayah number
    /// (`services/widgets/handleWidgetCommand.ts` `rewayatForSurah`). A blank `reciter_id` means
    /// the default reciter, whose ties go to Hafs. `None` when the reciter is unknown or has not
    /// recorded the surah.
    pub fn widget_playback(
        &self,
        reciter_id: Option<&str>,
        picked_default_id: Option<&str>,
        surah: u16,
        has_ayah: bool,
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        let (reciter, mut streams) = match reciter_id.filter(|id| !id.is_empty()) {
            Some(id) => {
                let reciter = self.get(id)?;
                (reciter, reciter.rewayat.iter().collect())
            }
            None => {
                let reciter = self.resolve_default_reciter(picked_default_id)?;
                (reciter, reciter.hafs_first_rewayat())
            }
        };
        streams.retain(|rw| rw.has_surah(surah));
        if has_ayah && streams.iter().any(|rw| rw.slug == "hafs") {
            streams.retain(|rw| rw.slug == "hafs");
        }
        // Reversed because `max_by_key` keeps the last of equals and RN keeps the first.
        let stream = streams.into_iter().rev().max_by_key(|rw| rw.surah_total)?;
        Some((reciter, stream))
    }

    /// The Reciter Spotlight widget's pool in rotation order: Featured, then Bayaan Originals,
    /// then Trending, each reciter once (`services/widgets/syncContentWidgets.ts`).
    pub fn spotlight_reciters(&self) -> Vec<&CatalogReciter> {
        let mut seen: HashSet<&str> = HashSet::new();
        [
            ReciterCollectionKind::Featured,
            ReciterCollectionKind::BayaanOriginals,
            ReciterCollectionKind::Trending,
        ]
        .into_iter()
        .flat_map(|kind| self.collection(kind, None))
        .filter(|r| seen.insert(r.id.as_str()))
        .collect()
    }

    /// Returns the total number of reciters in the catalog.
    pub fn len(&self) -> usize {
        self.reciters.len()
    }

    /// Returns `true` if the catalog has zero reciters.
    pub fn is_empty(&self) -> bool {
        self.reciters.is_empty()
    }

    /// Looks up a reciter by ID (transparently resolving merged IDs via [`canonical_reciter_id`]).
    pub fn get(&self, reciter_id: &str) -> Option<&CatalogReciter> {
        let canonical = canonical_reciter_id(reciter_id);
        self.id_index
            .get(canonical)
            .or_else(|| self.id_index.get(reciter_id))
            .map(|&i| &self.reciters[i])
    }

    /// Looks up a reciter by URL slug (e.g. `"abdulbasit-abdulsamad"`), resolving merged slugs.
    pub fn get_by_slug(&self, slug: &str) -> Option<&CatalogReciter> {
        let normalized = format_reciter_asset_slug(slug);
        let canonical = canonical_reciter_slug(&normalized);
        self.slug_index
            .get(canonical)
            .or_else(|| self.slug_index.get(&normalized))
            .map(|&i| &self.reciters[i])
    }

    /// Returns a deterministic daily spotlight reciter for `time` (rotated across Featured reciters).
    pub fn spotlight_reciter_for_time(&self, time: &LocalTimeContext) -> Option<&CatalogReciter> {
        let pool = self.collection(ReciterCollectionKind::Featured, None);
        if !pool.is_empty() {
            let idx = time.local_epoch_day().rem_euclid(pool.len() as i64) as usize;
            return pool.get(idx).copied();
        }
        if self.reciters.is_empty() {
            return None;
        }
        let idx = time
            .local_epoch_day()
            .rem_euclid(self.reciters.len() as i64) as usize;
        self.reciters.get(idx)
    }

    /// Returns up to `limit` reciters tailored to `time` (prioritizing Featured reciters who
    /// have the situational surah — Al-Kahf on Friday or Al-Mulk at bedtime — when in-window).
    pub fn situational_reciters_for_time(
        &self,
        time: &LocalTimeContext,
        limit: usize,
    ) -> Vec<&CatalogReciter> {
        if limit == 0 {
            return Vec::new();
        }
        let featured = self.collection(ReciterCollectionKind::Featured, None);
        let Some(prompt) = situational_surah_for_time(time) else {
            return featured.into_iter().take(limit).collect();
        };

        let mut out = Vec::with_capacity(limit);
        let mut seen = HashSet::new();
        for rec in featured {
            if rec.rewayat.iter().any(|rw| rw.has_surah(prompt.surah))
                && seen.insert(rec.id.as_str())
            {
                out.push(rec);
                if out.len() >= limit {
                    return out;
                }
            }
        }
        for rec in &self.reciters {
            if rec.rewayat.iter().any(|rw| rw.has_surah(prompt.surah))
                && seen.insert(rec.id.as_str())
            {
                out.push(rec);
                if out.len() >= limit {
                    break;
                }
            }
        }
        out
    }

    /// Looks up a `(CatalogReciter, CatalogRewayahStream)` pair by `rewayat_id`.
    pub fn find_rewayat(
        &self,
        rewayat_id: &str,
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        let &(r_idx, rw_idx) = self.rewayat_index.get(rewayat_id)?;
        let reciter = &self.reciters[r_idx];
        let rw = &reciter.rewayat[rw_idx];
        Some((reciter, rw))
    }

    /// Returns reciters belonging to one of Bayaan's 7 curated collections.
    pub fn collection(
        &self,
        kind: ReciterCollectionKind,
        limit: Option<usize>,
    ) -> Vec<&CatalogReciter> {
        let names = collection_names(kind);
        let mut out = Vec::new();
        for name in names {
            let norm = normalize_alnum(name);
            if let Some(rec) = self
                .reciters
                .iter()
                .find(|r| normalize_alnum(&r.name) == norm)
            {
                out.push(rec);
                if let Some(max) = limit
                    && out.len() >= max
                {
                    break;
                }
            }
        }
        out
    }

    /// Searches and filters reciters using composable [`ReciterFilter`] criteria.
    pub fn search_and_filter(
        &self,
        filter: &ReciterFilter,
        favorite_ids: &HashSet<String>,
    ) -> Vec<&CatalogReciter> {
        let collection_set: Option<HashSet<&str>> = filter.collection.map(|kind| {
            self.collection(kind, None)
                .into_iter()
                .map(|r| r.id.as_str())
                .collect()
        });

        let query_norm = filter
            .query
            .as_deref()
            .map(str::trim)
            .filter(|q| !q.is_empty())
            .map(str::to_lowercase);
        let query_alnum = query_norm.as_deref().map(normalize_alnum);

        let rewayah_slug_filter = filter
            .rewayah_slug
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(|s| normalize_rewayah_slug(s, &self.rewayah_slug_map));

        let mut matched: Vec<&CatalogReciter> = self
            .reciters
            .iter()
            .filter(|reciter| {
                if filter.favorites_only && !favorite_ids.contains(&reciter.id) {
                    return false;
                }
                if let Some(ref coll) = collection_set
                    && !coll.contains(reciter.id.as_str())
                {
                    return false;
                }
                if filter.complete_quran_only && !reciter.has_complete_quran() {
                    return false;
                }
                if filter.has_timestamps_only && !reciter.has_timestamps() {
                    return false;
                }

                // Stream-level predicates: require at least one stream satisfying all
                // active stream filters simultaneously.
                let has_stream_constraints = rewayah_slug_filter.is_some()
                    || filter.mushaf_rewayah.is_some()
                    || filter.style.is_some()
                    || filter.has_surah.is_some();
                if has_stream_constraints {
                    let stream_ok = reciter.rewayat.iter().any(|rw| {
                        if let Some(ref slug) = rewayah_slug_filter
                            && rw.slug != *slug
                            && !rw.slug.starts_with(slug.as_str())
                        {
                            return false;
                        }
                        if let Some(mr) = filter.mushaf_rewayah
                            && rw.mushaf_rewayah != Some(mr)
                        {
                            return false;
                        }
                        if let Some(st) = filter.style
                            && rw.style != st
                        {
                            return false;
                        }
                        if let Some(surah) = filter.has_surah
                            && !rw.has_surah(surah)
                        {
                            return false;
                        }
                        true
                    });
                    if !stream_ok {
                        return false;
                    }
                }

                if let Some(ref q) = query_norm {
                    let alnum = query_alnum.as_deref().unwrap_or("");
                    let name_match = reciter.name.to_lowercase().contains(q)
                        || reciter.slug.contains(q)
                        || (!alnum.is_empty() && normalize_alnum(&reciter.name).contains(alnum))
                        || reciter
                            .name_arabic
                            .as_deref()
                            .is_some_and(|ar| ar.contains(q));
                    let stream_match = reciter.rewayat.iter().any(|rw| {
                        rw.raw_name.to_lowercase().contains(q)
                            || rw.display_name.to_lowercase().contains(q)
                            || rw.slug.contains(q)
                            || rw.raw_style.to_lowercase().contains(q)
                    });
                    if !name_match && !stream_match {
                        return false;
                    }
                }

                true
            })
            .collect();

        match filter.sort {
            ReciterSortOrder::Default => {}
            ReciterSortOrder::NameAsc => {
                matched.sort_by_key(|a| a.name.to_lowercase());
            }
            ReciterSortOrder::SurahCountDesc => {
                matched.sort_by(|a, b| {
                    b.max_surah_count()
                        .cmp(&a.max_surah_count())
                        .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
                });
            }
            ReciterSortOrder::FavoritesFirst => {
                matched.sort_by(|a, b| {
                    let fa = favorite_ids.contains(&a.id);
                    let fb = favorite_ids.contains(&b.id);
                    fb.cmp(&fa)
                        .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
                });
            }
        }

        matched
    }

    /// Returns counts of reciters per canonical rewayah, in [`CANONICAL_REWAYAT_REGISTRY`] order.
    pub fn available_rewayat_summary(&self) -> Vec<RewayahCatalogSummary> {
        let mut counts: HashMap<&str, HashSet<&str>> = HashMap::new();
        for reciter in &self.reciters {
            for rw in &reciter.rewayat {
                counts
                    .entry(rw.slug.as_str())
                    .or_default()
                    .insert(reciter.id.as_str());
            }
        }

        let mut summaries = Vec::new();
        for info in CANONICAL_REWAYAT_REGISTRY {
            let mut reciter_ids: HashSet<&str> = HashSet::new();
            for (slug, set) in &counts {
                if *slug == info.slug
                    || (info.slug == "warsh" && slug.starts_with("warsh-"))
                    || (info.slug == "qalon" && slug.starts_with("qalon-"))
                    || (info.slug == "al-bazzi" && *slug == "al-bazzi-qunbul")
                {
                    reciter_ids.extend(set.iter().copied());
                }
            }
            if !reciter_ids.is_empty() {
                summaries.push(RewayahCatalogSummary {
                    slug: info.slug.to_owned(),
                    display_name: info.display_name.to_owned(),
                    teacher: info.teacher.to_owned(),
                    mushaf_rewayah: info.mushaf_rewayah,
                    reciter_count: reciter_ids.len() as u32,
                });
            }
        }
        summaries
    }

    /// Dynamically derives sorted students present in this catalog for `teacher`
    /// (`develop-ref/components/browse/BrowseReciters.tsx:106-125`).
    pub fn students_for_teacher(&self, teacher: &str) -> Vec<String> {
        let mut students: HashSet<String> = HashSet::new();
        for reciter in &self.reciters {
            for rw in &reciter.rewayat {
                if let Some(resolved) = resolve_rewayat_teacher_student(&rw.raw_name)
                    && resolved.teacher == teacher
                    && !resolved.student.is_empty()
                {
                    students.insert(resolved.student);
                }
            }
        }
        let mut list: Vec<String> = students.into_iter().collect();
        list.sort();
        list
    }

    /// Derives deduplicated rewayah filter chips present in this catalog, ordered by
    /// `ALL_CANONICAL_REWAYAH_SLUGS` with any unresolvable combined entries appended
    /// (`develop-ref/components/browse/FilterModal.tsx:69-100`).
    pub fn available_rewayat_chips(&self) -> Vec<AvailableRewayatChip> {
        let mut counts: HashMap<String, HashSet<&str>> = HashMap::new();
        let mut unresolved_order: Vec<String> = Vec::new();
        let mut unresolved_seen: HashSet<String> = HashSet::new();

        for reciter in &self.reciters {
            for rw in &reciter.rewayat {
                let raw = rw.raw_name.trim();
                if raw.is_empty() {
                    continue;
                }
                if let Some(canonical_id) = resolve_rewayah_id_from_name(raw) {
                    counts
                        .entry(canonical_id.to_owned())
                        .or_default()
                        .insert(reciter.id.as_str());
                } else {
                    if unresolved_seen.insert(raw.to_owned()) {
                        unresolved_order.push(raw.to_owned());
                    }
                    counts
                        .entry(raw.to_owned())
                        .or_default()
                        .insert(reciter.id.as_str());
                }
            }
        }

        let mut chips = Vec::new();
        for &cid in &ALL_CANONICAL_REWAYAH_SLUGS {
            if let Some(reciter_set) = counts.get(cid)
                && !reciter_set.is_empty()
            {
                let (label_en, label_ar) = CANONICAL_REWAYAT_REGISTRY
                    .iter()
                    .find(|e| e.canonical_rewayah_id == Some(cid))
                    .map_or((cid, cid), |e| (e.display_name, e.display_name_ar));
                chips.push(AvailableRewayatChip {
                    key: cid.to_owned(),
                    label_en: label_en.to_owned(),
                    label_ar: label_ar.to_owned(),
                    reciter_count: reciter_set.len() as u32,
                });
            }
        }
        for raw in unresolved_order {
            if let Some(reciter_set) = counts.get(&raw)
                && !reciter_set.is_empty()
            {
                let (label_en, label_ar) = resolve_rewayat_entry(&raw)
                    .map_or((raw.as_str(), raw.as_str()), |e| {
                        (e.display_name, e.display_name_ar)
                    });
                chips.push(AvailableRewayatChip {
                    key: raw.clone(),
                    label_en: label_en.to_owned(),
                    label_ar: label_ar.to_owned(),
                    reciter_count: reciter_set.len() as u32,
                });
            }
        }
        chips
    }

    /// Composable Browse All Reciters filter & sort engine matching `BrowseReciters.tsx:272-361`
    /// and `FilterModal.tsx:39-43` (`Featured`, `Alphabetical`, `Favorites`), using exact
    /// canonical Qira'at teacher/student resolution and cooperative search cancellation.
    pub fn browse_reciters(
        &self,
        filter: &BrowseRecitersFilter,
        favorite_ids: &HashSet<String>,
        arabic: bool,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<&CatalogReciter>> {
        check_cancel(cancel)?;

        let trimmed_query = filter.query.as_deref().map(str::trim).unwrap_or("");
        let search_rank: Option<HashMap<String, usize>> = if !trimmed_query.is_empty() {
            let hits = self
                .unified_search
                .reciters()
                .rank(trimmed_query, None, cancel)?;
            Some(
                hits.into_iter()
                    .enumerate()
                    .map(|(idx, hit)| (hit.item, idx))
                    .collect(),
            )
        } else {
            None
        };

        let mut matched: Vec<&CatalogReciter> = self
            .reciters
            .iter()
            .filter(|reciter| {
                if let Some(surah_id) = filter.surah_id
                    && !reciter.rewayat.iter().any(|rw| rw.has_surah(surah_id))
                {
                    return false;
                }

                if let Some(ref ranks) = search_rank
                    && !ranks.contains_key(&reciter.id)
                {
                    return false;
                }

                if let Some(ref teacher) = filter.teacher {
                    let teacher_ok = reciter.rewayat.iter().any(|rw| {
                        let Some(resolved) = resolve_rewayat_teacher_student(&rw.raw_name) else {
                            return false;
                        };
                        if resolved.teacher != *teacher {
                            return false;
                        }
                        if let Some(ref student) = filter.student {
                            return resolved.student == *student;
                        }
                        true
                    });
                    if !teacher_ok {
                        return false;
                    }
                }

                if !filter.styles.is_empty() {
                    let style_ok = reciter.rewayat.iter().any(|rw| {
                        if rw.style == RecitationStyle::Unknown {
                            return false;
                        }
                        filter.styles.iter().any(|wanted| {
                            let target = RecitationStyle::from_raw(wanted);
                            target != RecitationStyle::Unknown && rw.style == target
                        })
                    });
                    if !style_ok {
                        return false;
                    }
                }

                if !filter.rewayat_chip_keys.is_empty() {
                    let rewayat_ok = reciter.rewayat.iter().any(|rw| {
                        let raw = rw.raw_name.trim();
                        if raw.is_empty() {
                            return false;
                        }
                        let key = resolve_rewayah_id_from_name(raw).unwrap_or(raw);
                        filter.rewayat_chip_keys.iter().any(|k| {
                            k == key
                                || k.eq_ignore_ascii_case(raw)
                                || resolve_rewayat_input(k).is_some_and(|e| {
                                    e.canonical_rewayah_id == Some(key)
                                        || e.canonical_api_name.eq_ignore_ascii_case(raw)
                                })
                        })
                    });
                    if !rewayat_ok {
                        return false;
                    }
                }

                true
            })
            .collect();

        if let Some(ranks) = search_rank {
            matched.sort_by_key(|r| ranks.get(&r.id).copied().unwrap_or(usize::MAX));
            return Ok(matched);
        }

        match filter.sort_by {
            ReciterBrowseSortMode::Alphabetical => Ok(sort_reciters_by_name(&matched, arabic)),
            ReciterBrowseSortMode::Featured => {
                let featured_ids: HashMap<&str, usize> = self
                    .collection(ReciterCollectionKind::Featured, None)
                    .into_iter()
                    .enumerate()
                    .map(|(idx, r)| (r.id.as_str(), idx))
                    .collect();
                let mut sorted = sort_reciters_by_name(&matched, arabic);
                sorted.sort_by(|a, b| {
                    let fa = featured_ids.get(a.id.as_str()).copied();
                    let fb = featured_ids.get(b.id.as_str()).copied();
                    match (fa, fb) {
                        (Some(ia), Some(ib)) => ia.cmp(&ib),
                        (Some(_), None) => std::cmp::Ordering::Less,
                        (None, Some(_)) => std::cmp::Ordering::Greater,
                        (None, None) => std::cmp::Ordering::Equal,
                    }
                });
                Ok(sorted)
            }
            ReciterBrowseSortMode::Favorites => {
                let mut sorted = sort_reciters_by_name(&matched, arabic);
                sorted.sort_by(|a, b| {
                    let fa = favorite_ids.contains(&a.id);
                    let fb = favorite_ids.contains(&b.id);
                    fb.cmp(&fa)
                });
                Ok(sorted)
            }
        }
    }

    /// Returns sorted available surah numbers for `(reciter_id, rewayat_id)`.
    pub fn available_surahs(
        &self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
    ) -> BayaanResult<Vec<u16>> {
        let stream =
            self.resolve_stream_or(reciter_id, rewayat_id, CatalogReciter::default_rewayah)?;
        if stream.surah_list.is_empty() {
            Ok((1..=114).collect())
        } else {
            Ok(stream.surah_list.clone())
        }
    }

    /// Returns `true` if `surah` is available for `(reciter_id, rewayat_id)`, or in any of the
    /// reciter's rewayat when `rewayat_id` is `None` or blank.
    pub fn has_surah(&self, reciter_id: &str, rewayat_id: Option<&str>, surah: u16) -> bool {
        self.resolve_stream_for_surah(reciter_id, rewayat_id, surah)
            .is_ok_and(|stream| stream.has_surah(surah))
    }

    // ── Audio & Artwork URL Builders ────────────────────────────────────────

    /// Builds the authoritative MP3 streaming URL for `(reciter_id, surah, rewayat_id)`,
    /// checking surah availability and appending Bayaan's exact R2 `?v=` cache-buster.
    /// Without a rewayah (`None` or blank) it uses [`CatalogReciter::rewayah_for_surah`].
    pub fn surah_audio_url(
        &self,
        reciter_id: &str,
        surah: u16,
        rewayat_id: Option<&str>,
    ) -> BayaanResult<String> {
        self.resolve_stream_for_surah(reciter_id, rewayat_id, surah)?
            .audio_url(surah)
    }

    /// Builds the authoritative MP3 streaming URL directly from a `rewayat_id` (Mushaf player).
    pub fn surah_audio_url_for_rewayat(
        &self,
        rewayat_id: &str,
        surah: u16,
    ) -> BayaanResult<String> {
        let (_, stream) = self
            .find_rewayat(rewayat_id)
            .ok_or_else(|| BayaanError::NotFound {
                entity: "rewayat".to_owned(),
                key: rewayat_id.to_owned(),
            })?;
        stream.audio_url(surah)
    }

    /// Resolves HTTPS-normalized artwork URL & local asset key for `reciter_id`.
    pub fn reciter_artwork(
        &self,
        reciter_id: &str,
        cdn_base: Option<&str>,
    ) -> Option<ReciterArtwork> {
        let reciter = self.get(reciter_id)?;
        let remote_url = reciter.image_url.as_deref().and_then(normalize_https_url);
        let local_asset_key = format_reciter_asset_slug(&reciter.name);
        let cdn_fallback_url =
            cdn_base.map(|base| format!("{}/{}.jpg", base.trim_end_matches('/'), local_asset_key));
        Some(ReciterArtwork {
            reciter_id: reciter.id.clone(),
            remote_url,
            local_asset_key,
            cdn_fallback_url,
        })
    }

    fn resolve_stream_for_surah(
        &self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
        surah: u16,
    ) -> BayaanResult<&CatalogRewayahStream> {
        self.resolve_stream_or(reciter_id, rewayat_id, |r| r.rewayah_for_surah(surah))
    }

    /// Finds the stream, or takes `fallback` when `rewayat_id` is `None` or blank.
    fn resolve_stream_or<'a>(
        &'a self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
        fallback: impl FnOnce(&'a CatalogReciter) -> Option<&'a CatalogRewayahStream>,
    ) -> BayaanResult<&'a CatalogRewayahStream> {
        let reciter = self.get(reciter_id).ok_or_else(|| BayaanError::NotFound {
            entity: "reciter".to_owned(),
            key: reciter_id.to_owned(),
        })?;
        let rewayat_id = rewayat_id.filter(|id| !id.trim().is_empty());
        match rewayat_id {
            Some(rid) => reciter.rewayat.iter().find(|r| r.id == rid),
            None => fallback(reciter),
        }
        .ok_or_else(|| BayaanError::NotFound {
            entity: "rewayat".to_owned(),
            key: rewayat_id.unwrap_or(reciter_id).to_owned(),
        })
    }
}

// ── Standalone Production Audio & CDN URL Builders ──────────────────────────

/// Builds a surah streaming MP3 URL with trailing-slash normalization and Bayaan's exact
/// `AUDIO_FILE_VERSIONS` cache-buster query string (`utils/audioFileUrl.ts`).
pub fn build_surah_audio_url(server_url: &str, rewayat_id: &str, surah: u16) -> String {
    let base = server_url.trim_end_matches('/');
    let url = format!("{base}/{surah:03}.mp3");
    match audio_file_cache_version(rewayat_id, surah) {
        Some(ver) => format!("{url}?v={ver}"),
        None => url,
    }
}

/// Builds a verse-by-verse MP3 audio URL from a [`VerseAudioSource`] and validated [`VerseKey`].
pub fn verse_audio_url(source: &VerseAudioSource, verse: VerseKey) -> BayaanResult<String> {
    verse.validate()?;
    let surah_p = format!("{:03}", verse.surah);
    let ayah_p = format!("{:03}", verse.ayah);
    let url = match source {
        VerseAudioSource::EveryAyah { folder } => {
            let f = folder.trim_matches('/');
            format!("https://everyayah.com/data/{f}/{surah_p}{ayah_p}.mp3")
        }
        VerseAudioSource::QuranCdn { reciter_path } => {
            let p = reciter_path.trim_matches('/');
            format!("https://verses.quran.com/{p}/{surah_p}{ayah_p}.mp3")
        }
        VerseAudioSource::BaseUrl { base_url } => {
            let b = base_url.trim_end_matches('/');
            format!("{b}/{surah_p}{ayah_p}.mp3")
        }
        VerseAudioSource::Template { template } => template
            .replace("{surah_padded}", &surah_p)
            .replace("{ayah_padded}", &ayah_p)
            .replace("{surah}", &verse.surah.to_string())
            .replace("{ayah}", &verse.ayah.to_string())
            .replace("{verse_key}", &verse.as_key_string()),
    };
    Ok(url)
}

/// Builds the exact QuranCDN Word-by-Word audio URL from 1-based word-only `position`:
/// `https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3` (matches production Bayaan —
/// intentionally uses word-only position rather than `wbw-en.db`'s stop-mark-shifted `audio_url`).
pub fn wbw_word_audio_url(verse: VerseKey, word_position: u16) -> BayaanResult<String> {
    verse.validate()?;
    if word_position == 0 {
        return Err(BayaanError::InvalidArgument {
            message: "word_position must be >= 1".to_owned(),
        });
    }
    Ok(format!(
        "{QURANCDN_WBW_AUDIO_BASE}/{:03}_{:03}_{:03}.mp3",
        verse.surah, verse.ayah, word_position
    ))
}

/// Builds the Ayah Follow-Along Timestamps CDN URL:
/// `https://cdn.thebayaan.com/timestamps/{rewayat_id}/{surah:03}.json?v=2`.
pub fn timestamps_cdn_url(
    rewayat_id: &str,
    surah: u16,
    base_override: Option<&str>,
) -> BayaanResult<String> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    let base = base_override
        .unwrap_or(BAYAAN_TIMESTAMPS_CDN_BASE)
        .trim_end_matches('/');
    Ok(format!(
        "{base}/{rewayat_id}/{surah:03}.json?v={TIMESTAMP_DATA_VERSION}"
    ))
}

/// Builds the Android Auto / Car Surah Artwork CDN URL:
/// `https://cdn.thebayaan.com/assets/car/surah/{surah}.png`.
pub fn car_surah_artwork_url(surah: u16, base_override: Option<&str>) -> BayaanResult<String> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    let base = base_override
        .unwrap_or(BAYAAN_CAR_SURAH_ARTWORK_BASE)
        .trim_end_matches('/');
    Ok(format!("{base}/{surah}.png"))
}

/// Computes Bayaan's exact offline downloaded surah filename (`services/downloadService.ts`):
/// `${padded3}_${sanitizedReciterId}_${sanitizedRewayatId}.mp3`.
pub fn offline_surah_filename(
    reciter_id: &str,
    surah: u16,
    rewayat_id: Option<&str>,
) -> BayaanResult<String> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    let clean_rec = sanitize_fs_token(reciter_id);
    match rewayat_id.filter(|s| !s.trim().is_empty()) {
        Some(rw) => Ok(format!(
            "{surah:03}_{clean_rec}_{}.mp3",
            sanitize_fs_token(rw)
        )),
        None => Ok(format!("{surah:03}_{clean_rec}.mp3")),
    }
}

/// Formats a reciter name into Bayaan's canonical local image key (`artworkUtils.ts`).
pub fn format_reciter_asset_slug(name: &str) -> String {
    let mut out = String::with_capacity(name.len());
    let mut last_dash = true;
    for ch in name.trim().chars() {
        if ch.is_whitespace() || ch == '-' {
            if !last_dash {
                out.push('-');
                last_dash = true;
            }
        } else {
            for lc in ch.to_lowercase() {
                out.push(lc);
            }
            last_dash = false;
        }
    }
    while out.ends_with('-') {
        out.pop();
    }
    out
}

/// Returns Bayaan's Cloudflare R2 `?v=` cache-buster version for re-encoded surahs
/// (`Bayaan-hifz/utils/audioFileUrl.ts`).
pub fn audio_file_cache_version(rewayat_id: &str, surah: u16) -> Option<u32> {
    match rewayat_id {
        // Whole rewayat re-encoded
        "65962996-0864-4ef9-9001-932fdc87c8f8" => Some(2),
        // Individual surah overrides
        "f877d4f8-0834-4401-a169-f1435a7dff09"
        | "5af3ea9b-bfb5-4018-9365-c6daf7827c65"
        | "e8c4e00b-b84b-4f1f-982f-09fc155b0d3c"
        | "319a2586-d93e-4494-9f27-6b3e9f6b654b"
        | "15424ace-0623-4ebb-b08b-ff502e974e52"
        | "0e7944ac-de91-4bc2-a6a1-4976140e7eb7"
        | "a762d292-6fd1-4120-a55a-4c18d289f6e4"
        | "d7f42caf-d6ee-4f21-a7c9-4b5c25ccd34a"
        | "697eddea-178e-4c4b-b3e9-04d381c92d59"
        | "b958d3cf-47b3-4e47-863c-87c81c355e73"
        | "6757f5cc-4c08-4268-8906-ed89757e8247"
        | "8c892091-6307-4489-828d-7f255d1d0028"
            if surah == 1 =>
        {
            Some(2)
        }
        "5b2ffba0-d38c-4e96-9b95-4b5edb58477a" | "824d6212-06c3-4e9f-9a74-fd977b69b3de"
            if matches!(surah, 1 | 26) =>
        {
            Some(2)
        }
        "bfafeb7e-1cde-491e-b816-6e530fbf34f8" if matches!(surah, 1 | 2) => Some(2),
        "81b8f244-577d-457e-b175-2a79afc0f03b" if matches!(surah, 1 | 16 | 45 | 50) => Some(2),
        "acf9420e-a268-4951-abfc-050df35e0f11" if matches!(surah, 1 | 10 | 11) => Some(2),
        "887424f7-9146-46db-b144-a8b40a6949cf" if matches!(surah, 1 | 3) => Some(2),
        "8335b8d3-2589-489e-a472-67f27c7fe128" if matches!(surah, 2 | 5 | 6 | 9) => Some(2),
        "5f7348eb-e244-49dd-bf76-d4c03ff9b4f4" | "0d974769-52bb-4eb2-b9e4-b29f42b2f9c2"
            if surah == 36 =>
        {
            Some(2)
        }
        "e432c4f8-eaab-4572-8971-95e4f40b3326" if matches!(surah, 9 | 11) => Some(2),
        "367a93cd-da44-4b2d-b462-9f070c5c5402" if surah == 17 => Some(2),
        "61e0357f-9ce6-4922-a3b2-e78c6d9b5771" if matches!(surah, 2 | 6) => Some(2),
        "5046099d-1642-4141-85ca-d96750956742" if matches!(surah, 27 | 73) => Some(2),
        "e260feb9-fe2d-46ea-99f3-8deeb87eba50" if matches!(surah, 2 | 56) => Some(2),
        "1df87e0d-bb9e-447d-be78-8e8c4dbfeb34"
            if matches!(surah, 2 | 3 | 4 | 5 | 7 | 8 | 9 | 11 | 13) =>
        {
            Some(2)
        }
        "3009ea23-319a-44c2-b1b6-d69c71aa7ff4" if surah == 41 => Some(2),
        "b9fd0aef-7cbd-4ed6-af1e-d74264a1f1ad" if matches!(surah, 48 | 50) => Some(2),
        "accf6db5-b752-4790-8010-60d459c4568d" if matches!(surah, 106..=108) => Some(2),
        "cdd6d877-da42-4d6a-b930-8827ae488be3"
            if matches!(surah, 12 | 18 | 19 | 31 | 36 | 55 | 56 | 67) =>
        {
            Some(2)
        }
        "5879a2a0-8a8c-40e9-b6d0-b57ac6130025" if surah == 114 => Some(2),
        "0260ba5c-c685-48b2-b65b-18566e1c4bf7" if surah == 6 => Some(2),
        "4b4c0de9-da86-4ba1-a674-c51e17db05ff" if matches!(surah, 28 | 30..=41 | 43 | 45 | 47..=50 | 52..=58 | 60 | 61 | 63..=85 | 87..=114) => {
            Some(2)
        }
        "f25a53df-2d91-4cf3-96a5-03179a5601bc" if matches!(surah, 11 | 12 | 14) => Some(2),
        "91b3ad0c-2a19-40a0-80eb-525e37b05c4e" if matches!(surah, 97 | 98) => Some(2),
        "087ec556-62b2-459b-ba78-772ccbd2a2b7" if surah == 75 => Some(2),
        "a56ed215-6e3d-4a36-b66a-8de197bd1759" if surah == 71 => Some(2),
        "457d026c-d446-4e8e-9022-cbdf39c479fd"
            if matches!(
                surah,
                5 | 7 | 9 | 13 | 19 | 23 | 25 | 27 | 32 | 36 | 40 | 47 | 48 | 49 | 59 | 79
            ) =>
        {
            Some(2)
        }
        "7817c401-043c-4341-934d-88ab778b6dcf" if surah == 49 => Some(2),
        "f94a83c3-5b0f-4ddf-9cf7-cfb92d052d6e" if surah == 89 => Some(2),
        "9d0dd776-d36a-47ec-9ee6-8c3bc6461948" if matches!(surah, 35 | 64 | 65) => Some(2),
        "30253aae-29d1-405e-9c5d-8c67d9d2d3b6"
        | "f815e248-134d-4668-814e-7e230bcdb70e"
        | "1ca454ad-989c-44a5-af2a-d0e30bf47515"
        | "bfaf1998-8b6a-43fa-a3e9-79072189e2ad"
        | "f0ddadf9-6185-4247-9754-45af67b70985"
            if surah == 2 =>
        {
            Some(2)
        }
        "b1fba2c8-3d11-4c42-b87d-78970a310264" if matches!(surah, 32 | 41) => Some(2),
        "3d53658a-3968-4459-8596-29cf88f86449" if surah == 11 => Some(2),
        "5cee1ad1-533f-49e0-8b91-b9527144bcf2" if surah == 23 => Some(2),
        "c5072c2e-8648-479c-a6f6-fce8843403b8" if surah == 3 => Some(2),
        "49ba827c-3779-43de-9ae0-9c12ee137ec6" if matches!(surah, 20 | 54) => Some(2),
        "d6269c23-f948-4bab-a4fd-f9fd9284f337" if surah == 31 => Some(2),
        "7d362eda-bb33-4520-a3e2-516b504eb397" if matches!(surah, 57 | 70) => Some(2),
        "212a0c74-e0fe-4cff-8a1f-3aae8de29d04" if surah == 53 => Some(2),
        "72fd02c5-e6a0-4a5e-8ea7-98ebc939a62d" if surah == 30 => Some(2),
        "b4f5c67b-b723-42c1-94d7-3098ec3f128c" if matches!(surah, 6 | 7) => Some(2),
        "a62802cc-5dff-4dcf-85aa-c8182e032f6a" if matches!(surah, 2 | 39) => Some(2),
        _ => None,
    }
}

// ── Private Parsing & Mapping Helpers ───────────────────────────────────────

#[derive(Debug, Deserialize)]
#[serde(untagged)]
enum RawReciterPayload {
    List(Vec<RawReciter>),
    Envelope { data: Vec<RawReciter> },
}

/// Reads an explicit JSON null as the default, which `#[serde(default)]` alone does not.
fn null_to_default<'de, D, T>(deserializer: D) -> Result<T, D::Error>
where
    D: Deserializer<'de>,
    T: Default + Deserialize<'de>,
{
    Ok(Option::<T>::deserialize(deserializer)?.unwrap_or_default())
}

fn null_to_empty_list<'de, D, T>(deserializer: D) -> Result<Option<Vec<T>>, D::Error>
where
    D: Deserializer<'de>,
    T: Deserialize<'de>,
{
    null_to_default(deserializer).map(Some)
}

#[derive(Debug, Deserialize)]
struct RawReciter {
    id: String,
    name: String,
    #[serde(default)]
    name_arabic: Option<String>,
    #[serde(default)]
    slug: Option<String>,
    #[serde(default)]
    date: Option<String>,
    #[serde(default)]
    image_url: Option<String>,
    #[serde(default, deserialize_with = "null_to_default")]
    rewayat: Vec<RawRewayat>,
}

#[derive(Debug, Deserialize)]
struct RawRewayat {
    id: String,
    #[serde(default)]
    reciter_id: Option<String>,
    name: String,
    #[serde(default, deserialize_with = "null_to_default")]
    style: String,
    server: String,
    #[serde(default, deserialize_with = "null_to_default")]
    surah_total: u16,
    /// `None` when the key is missing, which means all 114. An explicit null or empty list means
    /// no surah is available (`services/dataService.ts` turns null into `[]`).
    #[serde(default, deserialize_with = "null_to_empty_list")]
    surah_list: Option<Vec<Option<u16>>>,
    #[serde(default)]
    source_type: Option<String>,
    #[serde(default)]
    mp3quran_read_id: Option<u32>,
    #[serde(default)]
    qdc_reciter_id: Option<u32>,
    #[serde(default)]
    has_timestamps: Option<bool>,
    #[serde(default)]
    timestamps_surah_list: Option<Vec<u16>>,
}

#[derive(Debug, Deserialize)]
struct RawRewayatSlugs {
    #[serde(default)]
    rewayat: HashMap<String, String>,
}

fn parse_raw_reciter_list(json: &str) -> BayaanResult<Vec<RawReciter>> {
    let payload: RawReciterPayload =
        serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to parse reciters JSON: {e}"),
        })?;
    Ok(match payload {
        RawReciterPayload::List(v) => v,
        RawReciterPayload::Envelope { data } => data,
    })
}

fn convert_raw_reciter(raw: RawReciter, slug_map: &HashMap<String, String>) -> CatalogReciter {
    let reciter_id = raw.id;
    let slug = raw
        .slug
        .filter(|s| !s.trim().is_empty())
        .map(|s| format_reciter_asset_slug(&s))
        .unwrap_or_else(|| format_reciter_asset_slug(&raw.name));

    let rewayat: Vec<CatalogRewayahStream> = raw
        .rewayat
        .into_iter()
        .filter_map(|rw| {
            let lists_surahs = rw.surah_list.is_some();
            let mut surah_list: Vec<u16> = rw
                .surah_list
                .unwrap_or_default()
                .into_iter()
                .flatten()
                .filter(|&s| (1..=114).contains(&s))
                .collect();
            if lists_surahs && surah_list.is_empty() {
                // An empty `CatalogRewayahStream::surah_list` means all 114, so keeping this
                // stream would offer files that do not exist.
                return None;
            }
            surah_list.sort_unstable();
            surah_list.dedup();

            let rw_slug = normalize_rewayah_slug(&rw.name, slug_map);
            let canonical_info = find_canonical_info(&rw_slug);
            let display_name = canonical_info
                .map(|c| c.display_name.to_owned())
                .unwrap_or_else(|| rw.name.clone());
            let mushaf_rewayah = canonical_info
                .and_then(|c| c.mushaf_rewayah)
                .or_else(|| map_slug_to_mushaf_rewayah(&rw_slug));

            let surah_total = if rw.surah_total > 0 {
                rw.surah_total
            } else {
                surah_list.len() as u16
            };

            let timestamps_surah_list = rw.timestamps_surah_list.unwrap_or_default();
            let has_timestamps = rw
                .has_timestamps
                .unwrap_or(!timestamps_surah_list.is_empty());

            Some(CatalogRewayahStream {
                id: rw.id,
                reciter_id: rw.reciter_id.unwrap_or_else(|| reciter_id.clone()),
                raw_name: rw.name,
                slug: rw_slug,
                display_name,
                mushaf_rewayah,
                style: RecitationStyle::from_raw(&rw.style),
                raw_style: rw.style,
                server_url: rw.server.trim_end_matches('/').to_owned(),
                surah_total,
                surah_list,
                source_type: rw.source_type,
                mp3quran_read_id: rw.mp3quran_read_id,
                qdc_reciter_id: rw.qdc_reciter_id,
                has_timestamps,
                timestamps_surah_list,
            })
        })
        .collect();

    let name_arabic = raw
        .name_arabic
        .filter(|s| !s.trim().is_empty())
        .or_else(|| reciter_arabic_name_for(&reciter_id, &raw.name).map(str::to_owned));

    CatalogReciter {
        id: reciter_id,
        name: raw.name,
        name_arabic,
        slug,
        image_url: raw.image_url.and_then(|u| normalize_https_url(&u)),
        date: raw.date,
        rewayat,
    }
}

fn default_rewayah_slug_map() -> HashMap<String, String> {
    let entries = [
        ("hafs a'n assem", "hafs"),
        ("hafs a'n asim", "hafs"),
        ("hafs an asim", "hafs"),
        ("hafs", "hafs"),
        ("warsh a'n nafi'", "warsh"),
        (
            "warsh a'n nafi' men tariq abi baker alasbahani",
            "warsh-asbahani",
        ),
        ("warsh a'n nafi' men tariq alazraq", "warsh-azraq"),
        ("warsh", "warsh"),
        ("qalon a'n nafi'", "qalon"),
        ("qalun", "qalon"),
        ("qalon a'n nafi' men tariq abi nasheet", "qalon-nasheet"),
        ("albizi a'n ibn katheer", "al-bazzi"),
        ("al-bazzi", "al-bazzi"),
        ("bazzi", "al-bazzi"),
        ("albizi and qunbol a'n ibn katheer", "al-bazzi-qunbul"),
        ("qunbol a'n ibn katheer", "qunbul"),
        ("qunbul", "qunbul"),
        ("aldori a'n abi amr", "al-duri-amr"),
        ("al-duri", "al-duri-amr"),
        ("duri", "al-duri-amr"),
        ("assosi a'n abi amr", "al-susi"),
        ("al-susi", "al-susi"),
        ("susi", "al-susi"),
        ("hesham a'n ibn amer", "hisham"),
        ("hesham a'n abi a'mer", "hisham"),
        ("hisham", "hisham"),
        ("ibn thakwan a'n ibn amer", "ibn-dhakwan"),
        ("ibn dhakwan", "ibn-dhakwan"),
        ("shu'bah a'n assem", "shubah"),
        ("sho'bah a'n asim", "shubah"),
        ("shubah", "shubah"),
        ("khalaf a'n hamzah", "khalaf"),
        ("khallad a'n hamzah", "khallad"),
        ("abu al-harith a'n al-kisa'i", "abu-al-harith"),
        ("aldorai a'n al-kisa'ai", "al-duri-kisai"),
        ("ibn wardan a'n abi ja'far", "ibn-wardan"),
        ("ibn jammaz a'n abi ja'far", "ibn-jammaz"),
        ("ruwais a'n ya'qub", "ruwais"),
        ("rawh a'n ya'qub", "rawh"),
        ("rowis and rawh a'n yakoob al hadrami", "ruwais-rawh"),
        ("ishaq a'n khalaf al-bazzar", "ishaq"),
        ("idris a'n khalaf al-bazzar", "idris"),
    ];
    entries
        .into_iter()
        .map(|(k, v)| (k.to_owned(), v.to_owned()))
        .collect()
}

fn normalize_rewayah_slug(raw: &str, slug_map: &HashMap<String, String>) -> String {
    let lower = raw.trim().to_lowercase();
    if let Some(mapped) = slug_map.get(&lower) {
        return mapped.clone();
    }
    if lower.contains("hafs") {
        return "hafs".to_owned();
    }
    if lower.contains("warsh") {
        return "warsh".to_owned();
    }
    if lower.contains("qalon") || lower.contains("qalun") {
        return "qalon".to_owned();
    }
    if lower.contains("shu'bah") || lower.contains("sho'bah") || lower.contains("shubah") {
        return "shubah".to_owned();
    }
    format_reciter_asset_slug(raw)
}

fn find_canonical_info(slug: &str) -> Option<&'static CanonicalRewayahInfo> {
    let base = match slug {
        "warsh-asbahani" | "warsh-azraq" => "warsh",
        "qalon-nasheet" => "qalon",
        "al-bazzi-qunbul" => "al-bazzi",
        other => other,
    };
    CANONICAL_REWAYAT_REGISTRY
        .iter()
        .find(|info| info.slug == base)
}

fn map_slug_to_mushaf_rewayah(slug: &str) -> Option<RewayahId> {
    match slug {
        "hafs" => Some(RewayahId::Hafs),
        "warsh" | "warsh-asbahani" | "warsh-azraq" => Some(RewayahId::Warsh),
        "qalon" | "qalon-nasheet" | "qalun" => Some(RewayahId::Qalun),
        "shubah" => Some(RewayahId::Shubah),
        "al-bazzi" | "al-bazzi-qunbul" | "bazzi" => Some(RewayahId::Bazzi),
        "qunbul" => Some(RewayahId::Qunbul),
        "al-duri-amr" | "duri" => Some(RewayahId::Duri),
        "al-susi" | "susi" => Some(RewayahId::Susi),
        _ => None,
    }
}

fn normalize_https_url(url: &str) -> Option<String> {
    let trimmed = url.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed.starts_with("https://") {
        Some(trimmed.to_owned())
    } else if let Some(rest) = trimmed.strip_prefix("http://") {
        Some(format!("https://{rest}"))
    } else {
        Some(trimmed.to_owned())
    }
}

fn normalize_alnum(input: &str) -> String {
    input
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .map(|c| c.to_ascii_lowercase())
        .collect()
}

fn sanitize_fs_token(raw: &str) -> String {
    raw.chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
                c
            } else {
                '_'
            }
        })
        .collect()
}

fn collection_names(kind: ReciterCollectionKind) -> &'static [&'static str] {
    match kind {
        ReciterCollectionKind::Featured => &[
            "Abdullah Qarafi",
            "Bandar Balilah",
            "Abdulrasheed Soufi",
            "Ahmad Talib bin Humaid",
            "Ahmad Alhuthaifi",
            "Abdulrahman Al-Majed",
            "Albaraa Basfar",
            "Hasan Saleh",
        ],
        ReciterCollectionKind::Trending => &[
            "Ahmad Talib bin Humaid",
            "Haitham Aldukhain",
            "Yasser Al-Dosari",
            "Mohammed Al-Lohaidan",
            "Abdullah Al-Johany",
        ],
        ReciterCollectionKind::BayaanOriginals => &[
            "Albaraa Basfar",
            "Hazem Hassan",
            "Mohammed Hamed",
            "Malik Ahmad",
            "Hani Alhussaini",
            "Ayyub Asif",
            "Abdulrahman Mosad",
        ],
        ReciterCollectionKind::Tajweed => &[
            "Mahmoud Khalil Al-Hussary",
            "Mohammed Ayyub",
            "Mohammed Siddiq Al-Minshawi",
            "Abdulbasit Abdulsamad",
            "Mahmoud Ali Albanna",
            "Mustafa Ismail",
            "Abdulrasheed Soufi",
        ],
        ReciterCollectionKind::Memorization => &[
            "Mishary Alafasi",
            "Mahmoud Khalil Al-Hussary",
            "Mohammed Siddiq Al-Minshawi Muallim",
            "Khalifa Al-Tunaiji",
            "Mohammed Jibreel",
            "Salah Al-Budair",
            "Abdullah Al-Mattrod",
            "Idrees Abkr",
            "Yassin Al-Jazaery",
            "Abu Bakr Al-Shatri",
        ],
        ReciterCollectionKind::BeginnerFriendly => &[
            "Mishary Alafasi",
            "Maher Al Meaqli",
            "Shaik Abu Bakr Ak Shatri",
            "Abdulrahman Alsudaes",
            "Abdullah Basfer",
            "Saad Al-Ghamdi",
            "Saud Al-Shuraim",
            "Nasser Al-Qatami",
            "Yasser Al-Dosari",
            "Noreen Mohammad Siddiq",
            "Ahmad Al-Ajmy",
        ],
        ReciterCollectionKind::DiverseRewayat => &[
            "Mahmoud Khalil Al-Hussary",
            "Abdulbasit Abdulsamad",
            "Mohammed Siddiq Al-Minshawi",
            "Mohammed Jibreel",
            "Yasser Al-Dosari",
            "Ali Al-Huzaifi",
            "Abdullah Basfar",
            "Ahmed Al-Ajmy",
            "Khalid Al-Qahtani",
        ],
    }
}
