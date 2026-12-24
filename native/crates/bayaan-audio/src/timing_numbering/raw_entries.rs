//! Raw ayah timing entries: parsing, ayah search and the Basmala intro.

use bayaan_models::{BayaanError, BayaanResult, TOTAL_SURAHS};
use serde::{Deserialize, Serialize};

// ── Raw Timing Entries, Basmala Intro & O(log n) Verse/Word Lookup ───────────

/// Raw ayah timing entry preserving upstream numbering (`ayah_number == 0` pre-roll
/// and rewayah-specific ayah counts exceeding Hafs, e.g. Al-Bazzi `112:5`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct RawAyahTimestamp {
    #[serde(alias = "surahNumber", default)]
    pub surah_number: u16,
    #[serde(alias = "ayahNumber", alias = "ayah", alias = "verse_number")]
    pub ayah_number: u16,
    #[serde(
        alias = "timestampFrom",
        alias = "timestamp_from",
        alias = "start_ms",
        alias = "from"
    )]
    pub timestamp_from_ms: u64,
    #[serde(
        alias = "timestampTo",
        alias = "timestamp_to",
        alias = "end_ms",
        alias = "to"
    )]
    pub timestamp_to_ms: u64,
    #[serde(alias = "durationMs", default)]
    pub duration_ms: u64,
}

/// Parses CDN/fixture timestamp JSON (bare array, `{"ayahs":[...]}`, `{"verses":[...]}`,
/// or `{"timestamps":[...]}`) while preserving `ayahNumber == 0` pre-roll entries and
/// rewayah verse numbers > Hafs count (e.g. Al-Bazzi `112:5`).
pub fn parse_raw_timestamps_json(json: &str) -> BayaanResult<Vec<RawAyahTimestamp>> {
    let val: serde_json::Value =
        serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
            message: format!("invalid timestamps json: {e}"),
        })?;

    let items: &[serde_json::Value] = if let Some(arr) = val.as_array() {
        arr.as_slice()
    } else if let Some(arr) = val.get("ayahs").and_then(|v| v.as_array()) {
        arr.as_slice()
    } else if let Some(arr) = val.get("verses").and_then(|v| v.as_array()) {
        arr.as_slice()
    } else if let Some(arr) = val.get("timestamps").and_then(|v| v.as_array()) {
        arr.as_slice()
    } else {
        return Err(BayaanError::SerializationError {
            message:
                "timestamps JSON must be an array or object containing ayahs/verses/timestamps"
                    .to_owned(),
        });
    };

    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let surah_number = item
            .get("surahNumber")
            .or_else(|| item.get("surah_number"))
            .or_else(|| item.get("surah"))
            .and_then(|v| v.as_u64())
            .and_then(|n| u16::try_from(n).ok())
            .or_else(|| {
                item.get("verse_key")
                    .or_else(|| item.get("verseKey"))
                    .and_then(|v| v.as_str())
                    .and_then(|vk| vk.split(':').next())
                    .and_then(|s| s.parse::<u16>().ok())
            })
            .unwrap_or(0);

        let ayah_opt = item
            .get("ayahNumber")
            .or_else(|| item.get("ayah_number"))
            .or_else(|| item.get("ayah"))
            .or_else(|| item.get("verse_number"))
            .and_then(|v| v.as_u64())
            .and_then(|n| u16::try_from(n).ok())
            .or_else(|| {
                item.get("verse_key")
                    .or_else(|| item.get("verseKey"))
                    .and_then(|v| v.as_str())
                    .and_then(|vk| vk.rsplit(':').next())
                    .and_then(|a| a.parse::<u16>().ok())
            });

        let Some(ayah_number) = ayah_opt else {
            continue;
        };

        let timestamp_from_ms = item
            .get("timestampFrom")
            .or_else(|| item.get("timestamp_from"))
            .or_else(|| item.get("start_ms"))
            .or_else(|| item.get("from"))
            .and_then(|v| v.as_u64())
            .unwrap_or(0);
        let timestamp_to_ms = item
            .get("timestampTo")
            .or_else(|| item.get("timestamp_to"))
            .or_else(|| item.get("end_ms"))
            .or_else(|| item.get("to"))
            .and_then(|v| v.as_u64())
            .unwrap_or(timestamp_from_ms)
            .max(timestamp_from_ms);
        let duration_ms = item
            .get("durationMs")
            .or_else(|| item.get("duration_ms"))
            .and_then(|v| v.as_u64())
            .unwrap_or_else(|| timestamp_to_ms.saturating_sub(timestamp_from_ms));

        out.push(RawAyahTimestamp {
            surah_number,
            ayah_number,
            timestamp_from_ms,
            timestamp_to_ms,
            duration_ms,
        });
    }

    Ok(out)
}

/// O(log n) binary search for the ayah entry containing `position_ms` (`binarySearchAyah`).
///
/// Expects `entries` sorted ascending by `timestamp_from_ms`. Returns `None` when empty
/// or when `position_ms < entries[0].timestamp_from_ms`.
pub fn binary_search_ayah(
    entries: &[RawAyahTimestamp],
    position_ms: u64,
) -> Option<&RawAyahTimestamp> {
    let first = entries.first()?;
    if position_ms < first.timestamp_from_ms {
        return None;
    }
    let idx = entries.partition_point(|e| e.timestamp_from_ms <= position_ms);
    entries.get(idx.saturating_sub(1))
}

/// True when `surah` opens with a displayed Basmala separate from verse 1:
/// surahs `2..=114` excluding At-Tawbah (`9`) and Al-Fatihah (`1`).
pub const fn surah_has_basmala_intro(surah: u16) -> bool {
    surah >= 2 && surah <= TOTAL_SURAHS && surah != 9
}

/// True while `position_ms` is in the intro before verse 1 (`isInBasmalaIntro`).
///
/// Skips leading `ayah_number == 0` pre-roll entries so sets with a pre-roll still
/// highlight the Basmala intro until verse 1's `timestamp_from_ms`.
pub fn is_in_basmala_intro(entries: &[RawAyahTimestamp], position_ms: u64, surah: u16) -> bool {
    if entries.is_empty() || !surah_has_basmala_intro(surah) {
        return false;
    }
    let Some(first_real) = entries.iter().find(|e| e.ayah_number != 0) else {
        return false;
    };
    position_ms < first_real.timestamp_from_ms
}
