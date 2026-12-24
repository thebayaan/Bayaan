//! Typed views of the migratable Bayaan MMKV stores.

use std::collections::BTreeMap;
use std::path::Path;

use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::*;

// ── Typed Domain Views for All 6 Migratable Bayaan MMKV Stores ──────────────

/// Typed view of MMKV store `"i18n"` (`i18n/language.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvI18nData {
    /// `'system' | 'en' | 'ar'`.
    pub language_preference: Option<String>,
}

/// Typed view of MMKV store `"tablet-sidebar"` (`store/tabletSidebarStore.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvTabletSidebarData {
    pub collapsed: Option<bool>,
}

/// Typed view of MMKV store `"analytics"` (`services/analytics/deviceId.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvAnalyticsData {
    /// UUID v4 device identifier.
    pub device_id: Option<String>,
}

/// Typed view of MMKV store `"analytics-aggregation"` (`services/analytics/LocalAggregationStore.ts`).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct MmkvAnalyticsAggregationData {
    /// Daily aggregate JSON payloads keyed by `YYYY-MM-DD` (stripped of `"analytics:daily:"`).
    pub daily_aggregates: BTreeMap<String, Value>,
    /// Raw JSON string stored under `"analytics:khatmah:current"`.
    pub khatmah_current_raw: Option<String>,
    /// Parsed JSON value for `"analytics:khatmah:current"`.
    pub khatmah_current: Option<Value>,
    /// Daily listening goal in minutes from `"analytics:goal"` (JSON number stored as string).
    pub daily_goal_minutes: Option<f64>,
    /// Keys in `"analytics-aggregation"` that failed JSON/type decoding and were skipped safely.
    pub skipped_invalid_keys: Vec<String>,
}

/// Typed view of MMKV store `"mushaf-session"` (`services/mushaf/MushafSessionStore.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvMushafSessionData {
    pub last_screen_was_mushaf: Option<bool>,
    /// Validated `1..=604` page number.
    pub last_read_page: Option<u16>,
    /// Validated `1..=114` surah ID (valid when `last_read_surah_page == last_read_page`).
    pub last_read_surah_id: Option<u16>,
    /// Validated `1..=604` page number paired with `last_read_surah_id`.
    pub last_read_surah_page: Option<u16>,
    /// Validated `1..=604` opening page for Continue Reading widget.
    pub last_opening_page: Option<u16>,
    /// Cached Continue Reading opening line text.
    pub last_opening_text: Option<String>,
}

/// Typed view of MMKV store `"timing-set-rewayah"` (`services/timestamps/TimingNumberingService.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvTimingSetRewayahData {
    /// Map of `<rewayatId>` -> remembered canonical `RewayahId` slug.
    pub entries: BTreeMap<String, String>,
}

/// Complete parsed snapshot across all 6 migratable Bayaan MMKV stores (with the 2 disposable
/// Mushaf cache stores explicitly recorded as skipped).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct MmkvMigrationSnapshot {
    pub stores: BTreeMap<String, MmkvStoreData>,
    pub i18n: MmkvI18nData,
    pub tablet_sidebar: MmkvTabletSidebarData,
    pub analytics: MmkvAnalyticsData,
    pub analytics_aggregation: MmkvAnalyticsAggregationData,
    pub mushaf_session: MmkvMushafSessionData,
    pub timing_set_rewayah: MmkvTimingSetRewayahData,
    pub skipped_cache_stores: Vec<String>,
}

/// Reads and parses all 6 migratable Bayaan MMKV stores from `primary_dir` + optional `fallback_dir`,
/// explicitly skipping `mushaf-layouts` and `mushaf-line-fits`.
pub fn read_all_migratable_mmkv_stores(
    primary_dir: &Path,
    fallback_dir: Option<&Path>,
) -> BayaanResult<MmkvMigrationSnapshot> {
    let mut snapshot = MmkvMigrationSnapshot {
        skipped_cache_stores: MMKV_SKIPPED_CACHE_STORE_IDS
            .iter()
            .map(|s| (*s).to_owned())
            .collect(),
        ..Default::default()
    };

    for store_id in MMKV_MIGRATABLE_STORE_IDS {
        // A store MMKV itself could not have decoded starts out empty in the RN app too.
        let store = match read_mmkv_store_dir(primary_dir, fallback_dir, store_id) {
            Err(BayaanError::SerializationError { .. }) => MmkvStoreData::missing(store_id),
            other => other?,
        };
        match store_id {
            MMKV_STORE_I18N => snapshot.i18n = extract_i18n(&store),
            MMKV_STORE_TABLET_SIDEBAR => snapshot.tablet_sidebar = extract_tablet_sidebar(&store),
            MMKV_STORE_ANALYTICS => snapshot.analytics = extract_analytics(&store),
            MMKV_STORE_ANALYTICS_AGGREGATION => {
                snapshot.analytics_aggregation = extract_analytics_aggregation(&store);
            }
            MMKV_STORE_MUSHAF_SESSION => snapshot.mushaf_session = extract_mushaf_session(&store),
            MMKV_STORE_TIMING_SET_REWAYAH => {
                snapshot.timing_set_rewayah = extract_timing_set_rewayah(&store);
            }
            _ => {}
        }
        snapshot.stores.insert(store_id.to_owned(), store);
    }

    Ok(snapshot)
}

/// Extracts typed `"i18n"` fields from a decoded [`MmkvStoreData`].
pub fn extract_i18n(store: &MmkvStoreData) -> MmkvI18nData {
    MmkvI18nData {
        language_preference: store.get_string("language_preference"),
    }
}

/// Extracts typed `"tablet-sidebar"` fields from a decoded [`MmkvStoreData`].
pub fn extract_tablet_sidebar(store: &MmkvStoreData) -> MmkvTabletSidebarData {
    MmkvTabletSidebarData {
        collapsed: store.get_bool("collapsed"),
    }
}

/// Extracts typed `"analytics"` fields from a decoded [`MmkvStoreData`].
pub fn extract_analytics(store: &MmkvStoreData) -> MmkvAnalyticsData {
    MmkvAnalyticsData {
        device_id: store.get_string("device_id"),
    }
}

/// Extracts typed `"analytics-aggregation"` fields from a decoded [`MmkvStoreData`].
pub fn extract_analytics_aggregation(store: &MmkvStoreData) -> MmkvAnalyticsAggregationData {
    let mut out = MmkvAnalyticsAggregationData::default();
    for key in store.keys() {
        if let Some(date) = key.strip_prefix("analytics:daily:") {
            match store.get_json(key) {
                Ok(Some(val)) if val.is_object() && !date.is_empty() => {
                    out.daily_aggregates.insert(date.to_owned(), val);
                }
                _ => out.skipped_invalid_keys.push(key.to_owned()),
            }
        } else if key == "analytics:khatmah:current" {
            match store.get_string(key) {
                Some(raw) => match serde_json::from_str::<Value>(&raw) {
                    Ok(val) if val.is_object() => {
                        out.khatmah_current_raw = Some(raw);
                        out.khatmah_current = Some(val);
                    }
                    _ => out.skipped_invalid_keys.push(key.to_owned()),
                },
                None => out.skipped_invalid_keys.push(key.to_owned()),
            }
        } else if key == "analytics:goal" {
            let parsed = store
                .get_string(key)
                .and_then(|s| serde_json::from_str::<f64>(s.trim()).ok())
                .or_else(|| store.get_f64(key))
                .filter(|v| v.is_finite() && *v >= 0.0);
            match parsed {
                Some(goal) => out.daily_goal_minutes = Some(goal),
                None => out.skipped_invalid_keys.push(key.to_owned()),
            }
        }
    }
    out
}

/// Extracts typed `"mushaf-session"` fields from a decoded [`MmkvStoreData`].
pub fn extract_mushaf_session(store: &MmkvStoreData) -> MmkvMushafSessionData {
    MmkvMushafSessionData {
        last_screen_was_mushaf: store.get_bool("lastScreenWasMushaf"),
        last_read_page: store
            .get_f64("lastReadPage")
            .and_then(|v| f64_to_u16_in_range(v, 1, 604)),
        last_read_surah_id: store
            .get_f64("lastReadSurahId")
            .and_then(|v| f64_to_u16_in_range(v, 1, 114)),
        last_read_surah_page: store
            .get_f64("lastReadSurahPage")
            .and_then(|v| f64_to_u16_in_range(v, 1, 604)),
        last_opening_page: store
            .get_f64("lastOpeningPage")
            .and_then(|v| f64_to_u16_in_range(v, 1, 604)),
        last_opening_text: store.get_string("lastOpeningText"),
    }
}

/// Extracts typed `"timing-set-rewayah"` fields from a decoded [`MmkvStoreData`].
pub fn extract_timing_set_rewayah(store: &MmkvStoreData) -> MmkvTimingSetRewayahData {
    let mut entries = BTreeMap::new();
    for key in store.keys() {
        if let Some(rewayah_slug) = store.get_string(key)
            && !rewayah_slug.trim().is_empty()
        {
            entries.insert(key.to_owned(), rewayah_slug);
        }
    }
    MmkvTimingSetRewayahData { entries }
}

fn f64_to_u16_in_range(val: f64, min: u16, max: u16) -> Option<u16> {
    if !val.is_finite() || val < f64::from(min) || val > f64::from(max) {
        return None;
    }
    let rounded = val.round();
    if (val - rounded).abs() > 1e-6 {
        return None;
    }
    let n = rounded as u16;
    if (min..=max).contains(&n) {
        Some(n)
    } else {
        None
    }
}
