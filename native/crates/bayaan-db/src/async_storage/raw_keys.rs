//! Parsers of the raw and legacy (non-Zustand) AsyncStorage keys.

use std::collections::BTreeMap;

use serde_json::Value;

use super::*;

pub(super) fn parse_raw_key(key: &str, val: &str, out: &mut ParsedAsyncStorage) {
    match key {
        KEY_MUSHAF_SEARCH_HISTORY => match serde_json::from_str::<Vec<Value>>(val) {
            Ok(items) => out.mushaf_search_history = Some(items),
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid JSON array: {e}"));
            }
        },
        KEY_RECENT_SEARCHES => match serde_json::from_str::<Value>(val) {
            Ok(Value::Array(arr)) => {
                // `SearchView.tsx` clears legacy `string[]` entries and retains object entries.
                let valid_items: Vec<Value> =
                    arr.into_iter().filter(|item| item.is_object()).collect();
                out.recent_searches = Some(valid_items);
            }
            Ok(_) => {
                out.malformed_keys.insert(
                    key.to_owned(),
                    "recentSearches must be a JSON array".to_owned(),
                );
            }
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid JSON: {e}"));
            }
        },
        KEY_ADHKAR_SESSION_V1 => match serde_json::from_str::<Value>(val) {
            Ok(parsed) => {
                if let Some(session) = parse_adhkar_session(&parsed) {
                    out.adhkar_session_v1 = Some(session);
                } else {
                    out.malformed_keys.insert(
                        key.to_owned(),
                        "adhkar-session-v1 missing required fields".to_owned(),
                    );
                }
            }
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid JSON: {e}"));
            }
        },
        KEY_LAST_SEEN_CATALOG_VERSION => match val.trim().parse::<i64>() {
            Ok(v) => out.last_seen_catalog_version = Some(v),
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid integer: {e}"));
            }
        },
        KEY_RECITER_MERGES_APPLIED => {
            out.reciter_merges_applied = Some(val.to_owned());
        }
        KEY_UPLOADS_LAST_ORPHAN_CHECK => match val.trim().parse::<i64>() {
            Ok(ts) => out.uploads_last_orphan_check_ms = Some(normalize_timestamp_ms(ts)),
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid epoch timestamp: {e}"));
            }
        },
        KEY_HAS_RATED => {
            let trimmed = val.trim();
            if trimmed.eq_ignore_ascii_case("true") {
                out.has_rated = Some(true);
            } else if trimmed.eq_ignore_ascii_case("false") {
                out.has_rated = Some(false);
            } else {
                out.malformed_keys.insert(
                    key.to_owned(),
                    format!("unexpected boolean string '{trimmed}'"),
                );
            }
        }
        KEY_LAST_SEEN_VERSION => {
            let trimmed = val.trim();
            if !trimmed.is_empty() {
                out.last_seen_version = Some(trimmed.to_owned());
            }
        }
        KEY_LEGACY_FAVORITE_RECITERS => match serde_json::from_str::<Value>(val) {
            Ok(Value::Array(arr)) => {
                let ids = arr
                    .iter()
                    .filter_map(|item| {
                        item.as_str()
                            .or_else(|| item.get("id").and_then(Value::as_str))
                            .filter(|s| !s.trim().is_empty())
                            .map(str::to_owned)
                    })
                    .collect();
                out.legacy_favorite_reciters = Some(ids);
            }
            Ok(_) => {
                out.malformed_keys.insert(
                    key.to_owned(),
                    "favoriteReciters must be a JSON array".to_owned(),
                );
            }
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid JSON: {e}"));
            }
        },
        KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS => {
            match serde_json::from_str::<BTreeMap<String, i64>>(val) {
                Ok(map) => {
                    let normalized = map
                        .into_iter()
                        .map(|(k, ts)| (k, normalize_timestamp_ms(ts)))
                        .collect();
                    out.legacy_favorite_reciters_timestamps = Some(normalized);
                }
                Err(e) => {
                    out.malformed_keys
                        .insert(key.to_owned(), format!("invalid timestamp map: {e}"));
                }
            }
        }
        KEY_LEGACY_LAST_TRACK => match serde_json::from_str::<Value>(val) {
            Ok(track) if track.is_object() => out.legacy_last_track = Some(track),
            Ok(_) => {
                out.malformed_keys.insert(
                    key.to_owned(),
                    "@bayaan/last_track must be a JSON object".to_owned(),
                );
            }
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid JSON: {e}"));
            }
        },
        KEY_LEGACY_LAST_POSITION => match val.trim().parse::<f64>() {
            Ok(pos) if pos.is_finite() && pos >= 0.0 => {
                out.legacy_last_position_sec = Some(pos);
            }
            _ => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid position float '{val}'"));
            }
        },
        _ => {}
    }
}

fn parse_adhkar_session(v: &Value) -> Option<LegacyAdhkarSession> {
    let list_id = v.get("listId")?.as_str()?.to_owned();
    let list_title = v.get("listTitle")?.as_str()?.to_owned();
    let mode = v.get("mode")?.as_str()?;
    if mode != "single" && mode != "all" {
        return None;
    }
    let loop_enabled = v.get("loop")?.as_bool()?;
    let dhikr_id = v.get("dhikrId")?.as_str()?.to_owned();
    let position_sec = v.get("positionSec")?.as_f64().filter(|x| x.is_finite())?;
    let duration_sec = match v.get("durationSec") {
        None | Some(Value::Null) => None,
        Some(val) => Some(val.as_f64().filter(|x| x.is_finite())?),
    };
    let last_active_at_ms = v
        .get("lastActiveAt")?
        .as_i64()
        .map(normalize_timestamp_ms)?;

    Some(LegacyAdhkarSession {
        list_id,
        list_title,
        mode: mode.to_owned(),
        loop_enabled,
        dhikr_id,
        position_sec,
        duration_sec,
        last_active_at_ms,
    })
}
