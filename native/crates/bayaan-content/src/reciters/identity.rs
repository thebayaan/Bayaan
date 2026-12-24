//! Who a reciter is: the duplicate-reciter merge rules (including the JSON rewrite of stored
//! references) and the Arabic or English display name.

use super::*;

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

pub(super) fn normalize_alnum(input: &str) -> String {
    input
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .map(|c| c.to_ascii_lowercase())
        .collect()
}
