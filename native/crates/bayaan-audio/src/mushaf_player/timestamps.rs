//! Parsing of CDN ayah timestamp JSON.

use super::MushafAyahTiming;
use bayaan_models::{BayaanError, BayaanResult};

/// Parses Bayaan CDN timestamp JSON (supports `{"ayahs":[...]}`, `{"verses":[...]}`,
/// `{"timestamps":[...]}`, or a bare JSON array) into sorted [`MushafAyahTiming`]s.
pub fn parse_cdn_timestamps_json(json: &str) -> BayaanResult<Vec<MushafAyahTiming>> {
    let val: serde_json::Value =
        serde_json::from_str(json).map_err(|e| BayaanError::DatabaseError {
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
        &[]
    };

    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let Some(ayah) = item
            .get("ayah_number")
            .or_else(|| item.get("ayahNumber"))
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
            })
        else {
            continue;
        };
        let start_ms = item
            .get("timestamp_from")
            .or_else(|| item.get("timestampFrom"))
            .or_else(|| item.get("start_ms"))
            .or_else(|| item.get("from"))
            .and_then(|v| v.as_u64())
            .unwrap_or(0);
        let end_ms = item
            .get("timestamp_to")
            .or_else(|| item.get("timestampTo"))
            .or_else(|| item.get("end_ms"))
            .or_else(|| item.get("to"))
            .and_then(|v| v.as_u64())
            .unwrap_or(start_ms);
        out.push(MushafAyahTiming {
            ayah,
            start_ms,
            end_ms: end_ms.max(start_ms),
        });
    }

    out.sort_by_key(|t| (t.start_ms, t.ayah));
    Ok(out)
}
