//! Reciters taken out of the app for good, matching `utils/removedReciters.ts`.
//!
//! The catalog drops them (`bayaan-content` reciters parsing) and the RN v2 migrator
//! drops every saved reference to them, so migrated favourites, loved tracks, history,
//! the queue and download records do not bring them back. A reciter is matched by its
//! slug, its name and its recitation ids. Its reciter id is not listed statically: the
//! RN app keeps the ids it found under [`REMOVED_IDS_KEY`], and the migrator also finds
//! them in the saved data itself.

use std::collections::{BTreeMap, HashSet};

use serde_json::{Map, Value};

/// One removed reciter (`utils/removedReciters.ts` `REMOVED_RECITERS`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RemovedReciter {
    pub slug: &'static str,
    pub name: &'static str,
    pub rewayat_ids: &'static [&'static str],
}

/// Authoritative removed reciters table (`utils/removedReciters.ts`).
pub const REMOVED_RECITERS: [RemovedReciter; 1] = [RemovedReciter {
    slug: "fatih-seferagic",
    name: "Fatih Seferagic",
    rewayat_ids: &["30253aae-29d1-405e-9c5d-8c67d9d2d3b6"],
}];

/// AsyncStorage key where the RN app keeps the reciter ids it found for removed reciters.
pub const REMOVED_IDS_KEY: &str = "bayaan_removed_reciter_ids";

const RECITER_ID_KEYS: [&str; 3] = ["reciterId", "reciter_id", "recitation_id"];
const REWAYAT_ID_KEYS: [&str; 3] = ["rewayatId", "rewayat_id", "rewayah_id"];

fn is_removed_slug(slug: &str) -> bool {
    REMOVED_RECITERS.iter().any(|r| r.slug == slug)
}

fn is_removed_name(name: &str) -> bool {
    REMOVED_RECITERS.iter().any(|r| r.name == name)
}

/// True for a recitation id of a removed reciter.
pub fn is_removed_rewayah_id(id: &str) -> bool {
    REMOVED_RECITERS.iter().any(|r| r.rewayat_ids.contains(&id))
}

/// True for a catalog reciter with a removed slug, or whose recitations are all removed.
pub fn is_removed_catalog_reciter<'a>(
    slug: &str,
    rewayat_ids: impl IntoIterator<Item = &'a str>,
) -> bool {
    if is_removed_slug(slug) {
        return true;
    }
    let mut any = false;
    for id in rewayat_ids {
        if !is_removed_rewayah_id(id) {
            return false;
        }
        any = true;
    }
    any
}

/// Adds to `into` the reciter id of every removed reciter that `value` shows: a reciter
/// with a removed slug, a recitation with a removed id, or a saved track with a removed
/// recitation id (`collectRemovedReciterIds`).
pub fn collect_removed_reciter_ids(value: &Value, into: &mut HashSet<String>) {
    match value {
        Value::Array(items) => items
            .iter()
            .for_each(|v| collect_removed_reciter_ids(v, into)),
        Value::Object(map) => {
            let id = map.get("id").and_then(Value::as_str);
            if let (Some(id), Some(slug)) = (id, map.get("slug").and_then(Value::as_str))
                && is_removed_slug(slug)
            {
                into.insert(id.to_owned());
            }
            let rewayah = REWAYAT_ID_KEYS
                .iter()
                .find_map(|k| map.get(*k).and_then(Value::as_str));
            let removed_track =
                rewayah.is_some_and(is_removed_rewayah_id) || id.is_some_and(is_removed_rewayah_id);
            if removed_track {
                for key in RECITER_ID_KEYS {
                    if let Some(rid) = map.get(key).and_then(Value::as_str)
                        && !rid.is_empty()
                    {
                        into.insert(rid.to_owned());
                    }
                }
            }
            map.values()
                .for_each(|v| collect_removed_reciter_ids(v, into));
        }
        _ => {}
    }
}

fn is_removed_ref(text: &str, ids: &HashSet<String>) -> bool {
    if ids.contains(text) || is_removed_rewayah_id(text) {
        return true;
    }
    if is_removed_slug(text) || is_removed_name(text) {
        return true;
    }
    for id in ids {
        if let Some(rest) = text.strip_prefix(id.as_str())
            && (rest.starts_with('-') || rest.starts_with(':'))
        {
            return true;
        }
    }
    REMOVED_RECITERS
        .iter()
        .flat_map(|r| r.rewayat_ids)
        .any(|rid| {
            text.strip_suffix(rid)
                .is_some_and(|head| head.ends_with(':') || head.ends_with('-'))
        })
}

fn refers_to_removed(value: &Value, ids: &HashSet<String>) -> bool {
    match value {
        Value::String(s) => is_removed_ref(s, ids),
        Value::Object(map) => {
            if map
                .get("slug")
                .and_then(Value::as_str)
                .is_some_and(is_removed_slug)
            {
                return true;
            }
            if map
                .get("id")
                .and_then(Value::as_str)
                .is_some_and(|id| ids.contains(id))
            {
                return true;
            }
            if RECITER_ID_KEYS.iter().any(|k| {
                map.get(*k)
                    .and_then(Value::as_str)
                    .is_some_and(|id| ids.contains(id))
            }) {
                return true;
            }
            if REWAYAT_ID_KEYS.iter().any(|k| {
                map.get(*k)
                    .and_then(Value::as_str)
                    .is_some_and(is_removed_rewayah_id)
            }) {
                return true;
            }
            map.get("reciter")
                .is_some_and(|r| r.is_object() && refers_to_removed(r, ids))
        }
        _ => false,
    }
}

/// Drops every reference to a removed reciter inside `value`: list items and object
/// entries that are, or point at, the reciter (its id, slug, name or recitation ids, and
/// ids built from them), wherever they are nested (`pruneRemovedReciterRefs`).
/// Returns `(pruned_value, did_change)`.
pub fn prune_removed_reciter_value(value: &Value, ids: &HashSet<String>) -> (Value, bool) {
    match value {
        Value::Array(items) => {
            let mut changed = false;
            let mut kept = Vec::with_capacity(items.len());
            for item in items {
                if refers_to_removed(item, ids) {
                    changed = true;
                    continue;
                }
                let (next, c) = prune_removed_reciter_value(item, ids);
                changed |= c;
                kept.push(next);
            }
            if changed {
                (Value::Array(kept), true)
            } else {
                (value.clone(), false)
            }
        }
        Value::Object(map) => {
            let mut changed = false;
            let mut next = Map::with_capacity(map.len());
            for (key, child) in map {
                if is_removed_ref(key, ids) || refers_to_removed(child, ids) {
                    changed = true;
                    continue;
                }
                let (next_child, c) = prune_removed_reciter_value(child, ids);
                changed |= c;
                next.insert(key.clone(), next_child);
            }
            if changed {
                (Value::Object(next), true)
            } else {
                (value.clone(), false)
            }
        }
        _ => (value.clone(), false),
    }
}

/// The reciter ids of removed reciters that a legacy AsyncStorage map shows: the ones the
/// RN app kept under [`REMOVED_IDS_KEY`], and any its saved values show.
pub fn removed_reciter_ids_in_kv(kv: &BTreeMap<String, String>) -> HashSet<String> {
    let mut ids = HashSet::new();
    for (key, raw) in kv {
        let Ok(value) = serde_json::from_str::<Value>(raw) else {
            continue;
        };
        if key == REMOVED_IDS_KEY {
            if let Some(list) = value.as_array() {
                ids.extend(list.iter().filter_map(Value::as_str).map(str::to_owned));
            }
            continue;
        }
        collect_removed_reciter_ids(&value, &mut ids);
    }
    ids
}

/// Drops removed reciters from every value of a legacy AsyncStorage map, and records the
/// reciter ids found under [`REMOVED_IDS_KEY`] so later stages can match them too.
/// Returns the ids.
pub fn prune_removed_reciters_in_kv(kv: &mut BTreeMap<String, String>) -> HashSet<String> {
    let ids = removed_reciter_ids_in_kv(kv);
    for (key, raw) in kv.iter_mut() {
        if key == REMOVED_IDS_KEY {
            continue;
        }
        let Ok(value) = serde_json::from_str::<Value>(raw) else {
            continue;
        };
        let (pruned, changed) = prune_removed_reciter_value(&value, &ids);
        if changed && let Ok(text) = serde_json::to_string(&pruned) {
            *raw = text;
        }
    }
    if !ids.is_empty() {
        let mut list: Vec<&String> = ids.iter().collect();
        list.sort();
        if let Ok(text) = serde_json::to_string(&list) {
            kv.insert(REMOVED_IDS_KEY.to_owned(), text);
        }
    }
    ids
}

/// True for a legacy playlist item of a removed reciter.
pub fn is_removed_playlist_item(
    reciter_id: &str,
    rewayat_id: Option<&str>,
    ids: &HashSet<String>,
) -> bool {
    ids.contains(reciter_id) || rewayat_id.is_some_and(is_removed_rewayah_id)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const RID: &str = "30253aae-29d1-405e-9c5d-8c67d9d2d3b6";

    #[test]
    fn catalog_match_by_slug_or_only_removed_rewayat() {
        assert!(is_removed_catalog_reciter("fatih-seferagic", ["x"]));
        assert!(is_removed_catalog_reciter("other", [RID]));
        assert!(!is_removed_catalog_reciter("other", [RID, "kept"]));
        assert!(!is_removed_catalog_reciter("other", std::iter::empty()));
    }

    #[test]
    fn collects_ids_and_prunes_saved_state() {
        let state = json!({
            "state": {
                "favoriteReciterIds": ["gone", "kept"],
                "favoriteReciters": {
                    "gone": {"id": "gone", "slug": "fatih-seferagic"},
                    "kept": {"id": "kept", "slug": "kept"}
                },
                "downloads": [
                    {"reciterId": "gone", "rewayatId": RID, "surahId": "2"},
                    {"reciterId": "kept", "rewayatId": "k", "surahId": "2"}
                ],
                "counts": {"gone:2": 3, "kept:2": 1},
                "currentTrack": {"reciter": {"id": "gone"}, "surah": 1}
            }
        });
        let mut ids = HashSet::new();
        collect_removed_reciter_ids(&state, &mut ids);
        assert_eq!(ids, HashSet::from(["gone".to_owned()]));

        let (pruned, changed) = prune_removed_reciter_value(&state, &ids);
        assert!(changed);
        assert_eq!(
            pruned,
            json!({
                "state": {
                    "favoriteReciterIds": ["kept"],
                    "favoriteReciters": {"kept": {"id": "kept", "slug": "kept"}},
                    "downloads": [{"reciterId": "kept", "rewayatId": "k", "surahId": "2"}],
                    "counts": {"kept:2": 1}
                }
            })
        );
    }

    #[test]
    fn prunes_a_legacy_kv_map_and_records_ids() -> Result<(), serde_json::Error> {
        let mut kv = BTreeMap::new();
        kv.insert(
            "loved-tracks-store".to_owned(),
            json!({"state": {"lovedTracks": [
                {"reciterId": "gone", "rewayatId": RID, "surahId": "1"},
                {"reciterId": "kept", "rewayatId": "k", "surahId": "1"}
            ]}})
            .to_string(),
        );
        kv.insert(
            "play-count-storage".to_owned(),
            json!({"state": {"counts": {"gone:1": 2, "kept:1": 1}}}).to_string(),
        );
        let ids = prune_removed_reciters_in_kv(&mut kv);
        assert_eq!(ids, HashSet::from(["gone".to_owned()]));
        let loved: Value = serde_json::from_str(&kv["loved-tracks-store"])?;
        assert_eq!(
            loved["state"]["lovedTracks"],
            json!([{"reciterId": "kept", "rewayatId": "k", "surahId": "1"}])
        );
        let counts: Value = serde_json::from_str(&kv["play-count-storage"])?;
        assert_eq!(counts["state"]["counts"], json!({"kept:1": 1}));
        assert_eq!(kv[REMOVED_IDS_KEY], r#"["gone"]"#);
        assert_eq!(removed_reciter_ids_in_kv(&kv), ids);
        assert!(is_removed_playlist_item("gone", None, &ids));
        assert!(is_removed_playlist_item("x", Some(RID), &ids));
        assert!(!is_removed_playlist_item("kept", Some("k"), &ids));
        Ok(())
    }

    #[test]
    fn leaves_unrelated_values_alone() {
        let value = json!({"a": ["kept"], "b": {"c": 1}});
        let (same, changed) = prune_removed_reciter_value(&value, &HashSet::new());
        assert!(!changed);
        assert_eq!(same, value);
    }
}
