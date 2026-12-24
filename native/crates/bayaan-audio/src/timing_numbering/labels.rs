//! Verse labels and verse-key list ids.

use super::{
    CanonicalRewayah, RewayahVerseMapService, TimingNumberingMode, VERSE_KEY_LIST_SEPARATOR,
    hafs_keys_to_unit_keys, parse_unbounded_verse_key,
};

// ── Labels & Selector Key IDs (`timestampNumbering.ts:701-834`) ──────────────

/// Value-comparable id of a verse-key list (`""` for empty, `"2:5"` for single, `"2:1|2:2"` for multiple).
pub fn verse_key_list_id(keys: &[String]) -> String {
    keys.join(&VERSE_KEY_LIST_SEPARATOR.to_string())
}

/// Inverse of [`verse_key_list_id`].
pub fn parse_verse_key_list_id(id: &str) -> Vec<String> {
    if id.is_empty() {
        Vec::new()
    } else {
        id.split(VERSE_KEY_LIST_SEPARATOR)
            .map(str::to_owned)
            .collect()
    }
}

/// Formats a slice of verse keys as a compact range (`["2:1","2:2"] -> "2:1-2"`,
/// `["2:286","3:1"] -> "2:286-3:1"`, `["2:5"] -> "2:5"`).
pub fn format_verse_key_range(keys: &[String]) -> Option<String> {
    let first = keys.first()?;
    let last = keys.last()?;
    if first == last {
        return Some(first.clone());
    }
    if let (Some((sa, _)), Some((sb, ab))) = (
        parse_unbounded_verse_key(first),
        parse_unbounded_verse_key(last),
    ) && sa == sb
    {
        return Some(format!("{first}-{ab}"));
    }
    Some(format!("{first}-{last}"))
}

/// Formats the verse label shown in the player bar & lock screen in the numbering of
/// `mushaf_rewayah` (`formatPlaybackVerseLabel` 1:1 parity).
///
/// Returns `None` when `hafs_keys` is empty OR when what is recited has no verse number in
/// `mushaf_rewayah` (e.g. Hafs `1:1` Fatiha basmala in a Warsh/Qalun/Duri/Susi mushaf).
pub fn format_playback_verse_label(
    hafs_keys: &[String],
    reciter_verse_key: Option<&str>,
    mode: Option<TimingNumberingMode>,
    reciter_rewayah: Option<CanonicalRewayah>,
    mushaf_rewayah: CanonicalRewayah,
    verse_map: &RewayahVerseMapService,
) -> Option<String> {
    if hafs_keys.is_empty() {
        return None;
    }
    if mode == Some(TimingNumberingMode::Riwayah)
        && let Some(rvk) = reciter_verse_key
        && reciter_rewayah == Some(mushaf_rewayah)
    {
        return Some(rvk.to_owned());
    }
    if mushaf_rewayah == CanonicalRewayah::Hafs || !verse_map.has_verse_map(mushaf_rewayah) {
        return format_verse_key_range(hafs_keys);
    }
    let mapped = hafs_keys_to_unit_keys(hafs_keys, mushaf_rewayah, verse_map);
    format_verse_key_range(&mapped)
}
