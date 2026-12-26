//! Pure Rewayah verse-unit derivation and Hafs-anchor mapping helpers.
//!
//! Direct panic-free Rust port of `origin/develop` `services/mushaf/RewayahVerseUnits.ts`.
//! Every bundled Digital Khatt words database shares Hafs word slot IDs and Hafs 15-line
//! coordinates while storing the target rewayah's text and inline/standalone verse-end
//! markers (`۝N`). This module derives a rewayah's own verse units, handles the
//! unnumbered Fatiha Basmala (P10 for Madani/Basri counts: Warsh, Qalun, Duri, Susi),
//! formats storage anchor keys (`"S:A"` or `"S:A:W"`), and computes shared translation
//! ownership for split/merged Hafs verses.

use std::collections::{BTreeMap, HashMap, HashSet};

use bayaan_models::{BayaanError, BayaanResult, MushafScript, RewayahId, TOTAL_SURAHS};
use serde::{Deserialize, Serialize};

use crate::rewayah::{rewayah_meta, supports_script};

const END_OF_AYAH: char = '\u{06DD}';

/// One row of a words database read by [`VerseUnitsBuilder`] (empty `text` = blank slot).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct VerseUnitSlot {
    /// Stable `words.id` shared across all Digital Khatt words DBs.
    pub id: u32,
    /// Hafs surah number (`1..=114`).
    pub surah: u16,
    /// Hafs ayah number (`>= 1`).
    pub ayah: u16,
    /// Hafs 1-based word position within the Hafs ayah (`>= 1`).
    pub word: u16,
    /// This rewayah's slot text (`""` for a blank slot).
    pub text: String,
}

/// One verse of a rewayah in the rewayah's own numbering.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct VerseUnit {
    pub rewayah: RewayahId,
    pub surah: u16,
    /// The rewayah's own verse number (what its `۝N` marker displays).
    pub ayah: u16,
    /// `"{surah}:{ayah}"` in the rewayah's own numbering.
    pub key: String,
    /// 0-based reading-order index across all units in this dataset.
    pub index: usize,
    /// First word slot ID (inclusive).
    pub first_word_id: u32,
    /// Last word slot ID (inclusive, including the verse's own marker slot).
    pub last_word_id: u32,
    /// Hafs `"S:A"` verse keys whose slots contribute words to this unit, in reading order.
    pub hafs_keys: Vec<String>,
}

/// Storage identity of a [`VerseUnit`]: Hafs location of its first slot (`"S:A"` or `"S:A:W"`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HafsAnchor {
    /// Stored `verse_key`: `"S:A"` when whole/sole holder of Hafs verse, else `"S:A:W"`.
    pub key: String,
    /// Hafs `"S:A"` of the unit's first slot.
    pub hafs_key: String,
    pub surah: u16,
    pub ayah: u16,
    /// 1-based Hafs word position of the unit's first slot.
    pub word_position: u16,
}

/// Inclusive word slot ID range.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct WordIdRange {
    pub first: u32,
    pub last: u32,
}

/// Parsed `"S:A"` unit coordinate.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct UnitKey {
    pub surah: u16,
    pub ayah: u16,
}

/// Parsed stored anchor coordinate (`"S:A"` or `"S:A:W"`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct ParsedAnchorKey {
    pub surah: u16,
    pub ayah: u16,
    pub word: u16,
    pub has_word: bool,
}

/// How one Hafs verse's translation pairs with a rewayah [`VerseUnit`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UnitTranslationPart {
    pub hafs_key: String,
    /// True when this Hafs verse is split across more than one rewayah verse.
    pub shared: bool,
    /// Keys of every rewayah verse holding words of this Hafs verse, in reading order.
    pub shared_with: Vec<String>,
    /// True for the first rewayah verse holding words of this Hafs verse.
    pub owned_here: bool,
}

/// Reference to a stored annotation row (bookmark / note / highlight).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct StoredVerseRef<'a> {
    pub verse_key: &'a str,
    /// Rewayah the row was saved in (`None` legacy rows count as [`RewayahId::Hafs`]).
    pub rewayah_id: Option<RewayahId>,
}

/// Resolution result for [`RewayahVerseUnits::units_for_stored_verse`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StoredVerseUnits {
    pub units: Vec<VerseUnit>,
    pub exact: bool,
}

/// Parses a single verse-end marker token (`"۝١٢"` -> `Some(12)`).
///
/// Accepts strictly `U+06DD` followed by either Arabic-Indic (`U+0660..=U+0669`) OR
/// Extended Arabic-Indic (`U+06F0..=U+06F9`) digits (no mixed scripts).
pub fn parse_verse_marker(token: &str) -> Option<u16> {
    let rest = token.strip_prefix(END_OF_AYAH)?;
    if rest.is_empty() {
        return None;
    }

    let mut is_arab_indic = true;
    let mut is_ext_arab_indic = true;
    for ch in rest.chars() {
        let code = ch as u32;
        if !(0x0660..=0x0669).contains(&code) {
            is_arab_indic = false;
        }
        if !(0x06F0..=0x06F9).contains(&code) {
            is_ext_arab_indic = false;
        }
    }
    if !is_arab_indic && !is_ext_arab_indic {
        return None;
    }

    let base = if is_ext_arab_indic { 0x06F0 } else { 0x0660 };
    let mut value: u32 = 0;
    for ch in rest.chars() {
        let digit = (ch as u32).saturating_sub(base);
        value = value.checked_mul(10)?.checked_add(digit)?;
    }
    u16::try_from(value).ok()
}

/// Returns `"S:A"` label for a unit in its rewayah's numbering.
pub fn rewayah_verse_label(surah: u16, ayah: u16) -> String {
    format!("{surah}:{ayah}")
}

/// Formats a reference for consecutive units (`"2:255"`, `"2:255-257"`, or `"2:286 - 3:2"`).
pub fn format_unit_range_label(
    first_surah: u16,
    first_ayah: u16,
    last_surah: u16,
    last_ayah: u16,
) -> String {
    if first_surah == last_surah {
        if first_ayah == last_ayah {
            format!("{first_surah}:{first_ayah}")
        } else {
            format!("{first_surah}:{first_ayah}-{last_ayah}")
        }
    } else {
        format!("{first_surah}:{first_ayah} - {last_surah}:{last_ayah}")
    }
}

/// Parses an `"S:A"` unit key (1..=114 surah, >= 1 ayah; up to 3 ASCII digits each).
pub fn parse_unit_key(key: &str) -> Option<UnitKey> {
    let mut parts = key.split(':');
    let s_str = parts.next()?;
    let a_str = parts.next()?;
    if parts.next().is_some() {
        return None;
    }
    let surah = parse_1_to_3_ascii_digits(s_str)?;
    let ayah = parse_1_to_3_ascii_digits(a_str)?;
    if surah == 0 || surah > TOTAL_SURAHS || ayah == 0 {
        return None;
    }
    Some(UnitKey { surah, ayah })
}

/// Parses a stored Hafs anchor key: `"S:A"` (`has_word = false`, `word = 1`) or
/// `"S:A:W"` (`has_word = true`, `word = W >= 1`).
pub fn parse_anchor_key(key: &str) -> Option<ParsedAnchorKey> {
    let mut parts = key.split(':');
    let s_str = parts.next()?;
    let a_str = parts.next()?;
    let w_opt = parts.next();
    if parts.next().is_some() {
        return None;
    }
    let surah = parse_1_to_3_ascii_digits(s_str)?;
    let ayah = parse_1_to_3_ascii_digits(a_str)?;
    let (word, has_word) = match w_opt {
        Some(w_str) => (parse_1_to_3_ascii_digits(w_str)?, true),
        None => (1, false),
    };
    if surah == 0 || surah > TOTAL_SURAHS || ayah == 0 || word == 0 {
        return None;
    }
    Some(ParsedAnchorKey {
        surah,
        ayah,
        word,
        has_word,
    })
}

/// Formats a stored anchor key (`"S:A"` when `word_position == 1 && whole_verse`, else `"S:A:W"`).
pub fn format_anchor_key(hafs_key: &str, word_position: u16, whole_verse: bool) -> String {
    if word_position == 1 && whole_verse {
        hafs_key.to_owned()
    } else {
        format!("{hafs_key}:{word_position}")
    }
}

/// Returns the deduplicated union of `hafs_keys` across `units` in reading order.
pub fn hafs_keys_of_units(units: &[VerseUnit]) -> Vec<String> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    for unit in units {
        for key in &unit.hafs_keys {
            if seen.insert(key.as_str()) {
                out.push(key.clone());
            }
        }
    }
    out
}

/// Formats the English explanatory note for a shared Hafs translation part.
pub fn shared_translation_note(part: &UnitTranslationPart, rewayah: RewayahId) -> String {
    let short_label = rewayah_meta(rewayah).short_name_en;
    let keys = &part.shared_with;
    let list = if keys.len() <= 2 {
        keys.join(" and ")
    } else {
        let head = &keys[..keys.len() - 1];
        let tail = &keys[keys.len() - 1];
        format!("{} and {tail}", head.join(", "))
    };
    format!(
        "Translation of all of Hafs {}, which {short_label} divides between verses {list}.",
        part.hafs_key
    )
}

/// Returns whether `rewayah` counts al-Fatihah's Basmala (`1:1`) as verse 1
/// (`true` for Hafs/Shubah/Bazzi/Qunbul; `false` for Warsh/Qalun/Duri/Susi).
pub const fn rewayah_counts_fatihah_basmala(rewayah: RewayahId) -> bool {
    rewayah_meta(rewayah).counts_fatihah_basmala
}

/// Returns whether `script` can natively render `rewayah`.
pub fn is_script_compatible_with_rewayah(rewayah: RewayahId, script: MushafScript) -> bool {
    supports_script(rewayah, script)
}

fn parse_1_to_3_ascii_digits(s: &str) -> Option<u16> {
    if s.is_empty() || s.len() > 3 || !s.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    s.parse::<u16>().ok()
}

/// Derived verse-unit index for a single rewayah's words dataset.
#[derive(Debug, Clone)]
pub struct RewayahVerseUnits {
    rewayah: RewayahId,
    data_key: String,
    units: Vec<VerseUnit>,
    anchors: Vec<HafsAnchor>,
    texts: HashMap<u32, String>,
    by_surah: BTreeMap<u16, Vec<usize>>,
    by_hafs_key: HashMap<String, Vec<usize>>,
    hafs_ranges: HashMap<String, WordIdRange>,
    unnumbered: Vec<WordIdRange>,
}

impl RewayahVerseUnits {
    /// Builds a [`RewayahVerseUnits`] index from an ordered stream of complete-surah slots.
    pub fn build<'a>(
        rewayah: RewayahId,
        slots: impl IntoIterator<Item = &'a VerseUnitSlot>,
        data_key: impl Into<String>,
    ) -> BayaanResult<Self> {
        let mut builder = VerseUnitsBuilder::new(rewayah, data_key);
        for slot in slots {
            builder.push(slot)?;
        }
        builder.finish()
    }

    pub const fn rewayah(&self) -> RewayahId {
        self.rewayah
    }

    pub fn data_key(&self) -> &str {
        &self.data_key
    }

    pub fn units(&self) -> &[VerseUnit] {
        &self.units
    }

    /// Ascending list of surah numbers present in this index.
    pub fn surahs(&self) -> Vec<u16> {
        self.by_surah.keys().copied().collect()
    }

    /// Verse count of `surah` in this rewayah's numbering (`0` if absent).
    pub fn verse_count(&self, surah: u16) -> usize {
        self.by_surah.get(&surah).map_or(0, Vec::len)
    }

    /// Units belonging to `surah`, verse 1 first.
    pub fn units_of_surah(&self, surah: u16) -> Vec<&VerseUnit> {
        self.by_surah
            .get(&surah)
            .map(|idxs| idxs.iter().filter_map(|&idx| self.units.get(idx)).collect())
            .unwrap_or_default()
    }

    /// Looks up a unit by `(surah, ayah)` in the rewayah's numbering.
    pub fn unit_by_ref(&self, surah: u16, ayah: u16) -> Option<&VerseUnit> {
        if ayah == 0 {
            return None;
        }
        let idxs = self.by_surah.get(&surah)?;
        let &unit_idx = idxs.get(usize::from(ayah - 1))?;
        self.units.get(unit_idx)
    }

    /// Looks up a unit by `"S:A"` in the rewayah's numbering.
    pub fn unit_by_key(&self, key: &str) -> Option<&VerseUnit> {
        let parsed = parse_unit_key(key)?;
        self.unit_by_ref(parsed.surah, parsed.ayah)
    }

    /// Returns the unit containing `word_id`, or `None` for unknown IDs and P10 unnumbered Basmala slots.
    pub fn unit_for_word_id(&self, word_id: u32) -> Option<&VerseUnit> {
        let idx = self.last_unit_starting_at_or_before(word_id)?;
        let unit = self.units.get(idx)?;
        if word_id <= unit.last_word_id {
            Some(unit)
        } else {
            None
        }
    }

    /// Returns the unit containing `word_id`, else the first unit starting after it.
    pub fn unit_at_or_after_word_id(&self, word_id: u32) -> Option<&VerseUnit> {
        let idx = self.first_unit_ending_at_or_after(word_id);
        self.units.get(idx)
    }

    /// Returns every unit intersecting `[first_id, last_id]`, in reading order.
    pub fn units_for_word_range(&self, first_id: u32, last_id: u32) -> Vec<&VerseUnit> {
        if last_id < first_id {
            return Vec::new();
        }
        let from = self.first_unit_ending_at_or_after(first_id);
        let Some(to) = self.last_unit_starting_at_or_before(last_id) else {
            return Vec::new();
        };
        if from <= to && to < self.units.len() {
            self.units[from..=to].iter().collect()
        } else {
            Vec::new()
        }
    }

    /// Units holding words of Hafs verse `hafs_key`, in reading order.
    pub fn units_for_hafs_key(&self, hafs_key: &str) -> Vec<&VerseUnit> {
        self.by_hafs_key
            .get(hafs_key)
            .map(|idxs| idxs.iter().filter_map(|&idx| self.units.get(idx)).collect())
            .unwrap_or_default()
    }

    /// Deduplicated union of [`Self::units_for_hafs_key`] across `hafs_keys`, in reading order.
    pub fn units_for_hafs_keys(&self, hafs_keys: &[&str]) -> Vec<&VerseUnit> {
        let mut indices = BTreeMap::new();
        for &key in hafs_keys {
            for unit in self.units_for_hafs_key(key) {
                indices.insert(unit.index, unit);
            }
        }
        indices.into_values().collect()
    }

    /// Maps Hafs verse keys to this rewayah's deduplicated unit keys in reading order.
    pub fn map_hafs_keys_to_unit_keys(&self, hafs_keys: &[&str]) -> Vec<String> {
        self.units_for_hafs_keys(hafs_keys)
            .into_iter()
            .map(|u| u.key.clone())
            .collect()
    }

    /// Returns consecutive units from `first` through `last` inclusive in reading order.
    pub fn units_in_range(
        &self,
        first: &VerseUnit,
        last: &VerseUnit,
    ) -> BayaanResult<Vec<&VerseUnit>> {
        let from = self.index_of(first)?;
        let to = self.index_of(last)?;
        if from <= to && to < self.units.len() {
            Ok(self.units[from..=to].iter().collect())
        } else {
            Ok(Vec::new())
        }
    }

    /// Returns the next unit in reading order, if any.
    pub fn next(&self, unit: &VerseUnit) -> BayaanResult<Option<&VerseUnit>> {
        let idx = self.index_of(unit)?;
        Ok(self.units.get(idx + 1))
    }

    /// Returns the previous unit in reading order, if any.
    pub fn previous(&self, unit: &VerseUnit) -> BayaanResult<Option<&VerseUnit>> {
        let idx = self.index_of(unit)?;
        if idx == 0 {
            Ok(None)
        } else {
            Ok(self.units.get(idx - 1))
        }
    }

    /// Builds the unit's rendered text by joining non-blank slot texts in word-ID order with `" "`.
    pub fn unit_text(&self, unit: &VerseUnit) -> BayaanResult<String> {
        let _ = self.index_of(unit)?;
        let mut parts: Vec<&str> = Vec::new();
        for id in unit.first_word_id..=unit.last_word_id {
            if let Some(text) = self.texts.get(&id)
                && !text.is_empty()
            {
                parts.push(text.as_str());
            }
        }
        Ok(parts.join(" "))
    }

    /// Returns the canonical storage [`HafsAnchor`] for `unit`.
    pub fn hafs_anchor(&self, unit: &VerseUnit) -> BayaanResult<&HafsAnchor> {
        let idx = self.index_of(unit)?;
        self.anchors.get(idx).ok_or_else(|| BayaanError::NotFound {
            entity: "HafsAnchor".to_owned(),
            key: idx.to_string(),
        })
    }

    /// Resolves a stored anchor key (`"S:A"` or `"S:A:W"`) to the single unit holding that slot.
    pub fn unit_for_anchor(&self, key: &str) -> Option<&VerseUnit> {
        let word_id = self.word_id_for_anchor(key)?;
        self.unit_for_word_id(word_id)
    }

    /// Inverse of [`Self::hafs_anchor`]:
    /// - `"S:A"` returns every unit holding words of Hafs verse `S:A`.
    /// - `"S:A:W"` returns the single unit holding that slot.
    pub fn units_for_stored_key(&self, key: &str) -> Vec<&VerseUnit> {
        let Some(loc) = parse_anchor_key(key) else {
            return Vec::new();
        };
        if !loc.has_word {
            return self.units_for_hafs_key(&format!("{}:{}", loc.surah, loc.ayah));
        }
        self.unit_for_anchor(key).into_iter().collect()
    }

    /// Resolves a stored anchor key (`"S:A"` or `"S:A:W"`) to its Hafs word slot ID.
    pub fn word_id_for_anchor(&self, key: &str) -> Option<u32> {
        let loc = parse_anchor_key(key)?;
        let range = self
            .hafs_ranges
            .get(&format!("{}:{}", loc.surah, loc.ayah))?;
        let offset = u32::from(loc.word.checked_sub(1)?);
        let id = range.first.checked_add(offset)?;
        if id <= range.last { Some(id) } else { None }
    }

    /// Returns the word slot ID range for Hafs verse `hafs_key`.
    pub fn hafs_verse_word_range(&self, hafs_key: &str) -> Option<WordIdRange> {
        self.hafs_ranges.get(hafs_key).copied()
    }

    /// Returns this rewayah's slot text for `word_id` (`""` for blank or unknown slots).
    pub fn slot_text(&self, word_id: u32) -> &str {
        self.texts.get(&word_id).map_or("", String::as_str)
    }

    /// Returns unnumbered word slot ranges (e.g. P10 Fatiha Basmala for Madani/Basri counts).
    pub fn unnumbered_word_ranges(&self) -> &[WordIdRange] {
        &self.unnumbered
    }

    /// True if `word_id` belongs to an unnumbered range (e.g. unnumbered Fatiha Basmala).
    pub fn is_unnumbered_word_id(&self, word_id: u32) -> bool {
        self.unnumbered
            .iter()
            .any(|r| word_id >= r.first && word_id <= r.last)
    }

    /// Computes how Hafs translations map to `unit` (marking shared vs owned translations).
    pub fn translation_parts(&self, unit: &VerseUnit) -> BayaanResult<Vec<UnitTranslationPart>> {
        let index = self.index_of(unit)?;
        Ok(unit
            .hafs_keys
            .iter()
            .map(|hafs_key| {
                let covering = self.units_for_hafs_key(hafs_key);
                let shared = covering.len() > 1;
                let owned_here = covering.first().is_none_or(|first| first.index == index);
                UnitTranslationPart {
                    hafs_key: hafs_key.clone(),
                    shared,
                    shared_with: covering.iter().map(|u| u.key.clone()).collect(),
                    owned_here,
                }
            })
            .collect())
    }

    /// Resolves a stored annotation row (possibly saved under a different rewayah) onto `self`.
    pub fn units_for_stored_verse(
        &self,
        row: StoredVerseRef<'_>,
        saved: Option<&RewayahVerseUnits>,
    ) -> StoredVerseUnits {
        let saved_rewayah = row.rewayah_id.unwrap_or(RewayahId::Hafs);
        if saved_rewayah == self.rewayah {
            return StoredVerseUnits {
                units: self
                    .units_for_stored_key(row.verse_key)
                    .into_iter()
                    .cloned()
                    .collect(),
                exact: true,
            };
        }
        let Some(loc) = parse_anchor_key(row.verse_key) else {
            return StoredVerseUnits {
                units: Vec::new(),
                exact: true,
            };
        };
        let hafs_key = format!("{}:{}", loc.surah, loc.ayah);
        if saved_rewayah == RewayahId::Hafs {
            return StoredVerseUnits {
                units: self
                    .units_for_hafs_key(&hafs_key)
                    .into_iter()
                    .cloned()
                    .collect(),
                exact: true,
            };
        }
        if let Some(saved_units) = saved
            && saved_units.rewayah == saved_rewayah
        {
            let mut picked = BTreeMap::new();
            for unit in saved_units.units_for_stored_key(row.verse_key) {
                for id in unit.first_word_id..=unit.last_word_id {
                    let text = saved_units.slot_text(id);
                    if text.is_empty() || parse_verse_marker(text).is_some() {
                        continue;
                    }
                    if let Some(shown) = self.unit_for_word_id(id) {
                        picked.insert(shown.index, shown.clone());
                    }
                }
            }
            return StoredVerseUnits {
                units: picked.into_values().collect(),
                exact: true,
            };
        }

        let Some(anchor_id) = self.word_id_for_anchor(row.verse_key) else {
            return StoredVerseUnits {
                units: Vec::new(),
                exact: false,
            };
        };
        let Some(range) = self.hafs_verse_word_range(&hafs_key) else {
            return StoredVerseUnits {
                units: Vec::new(),
                exact: false,
            };
        };
        let covering_indices: HashSet<usize> = self
            .units_for_hafs_key(&hafs_key)
            .into_iter()
            .map(|u| u.index)
            .collect();
        let approx = self
            .units_for_word_range(anchor_id, range.last)
            .into_iter()
            .filter(|u| covering_indices.contains(&u.index))
            .cloned()
            .collect();
        StoredVerseUnits {
            units: approx,
            exact: false,
        }
    }

    fn index_of(&self, unit: &VerseUnit) -> BayaanResult<usize> {
        if let Some(own) = self.units.get(unit.index)
            && unit.rewayah == self.rewayah
            && own.key == unit.key
            && own.first_word_id == unit.first_word_id
            && own.last_word_id == unit.last_word_id
        {
            return Ok(unit.index);
        }
        Err(BayaanError::InvalidArgument {
            message: format!(
                "{} {} is not a unit of this {} dataset",
                unit.rewayah.canonical_slug(),
                unit.key,
                self.rewayah.canonical_slug()
            ),
        })
    }

    fn last_unit_starting_at_or_before(&self, id: u32) -> Option<usize> {
        let pos = self.units.partition_point(|u| u.first_word_id <= id);
        if pos == 0 { None } else { Some(pos - 1) }
    }

    fn first_unit_ending_at_or_after(&self, id: u32) -> usize {
        self.units.partition_point(|u| u.last_word_id < id)
    }
}

#[derive(Debug, Clone)]
struct PendingStart {
    hafs_key: String,
    surah: u16,
    ayah: u16,
    word_position: u16,
}

#[derive(Debug, Clone)]
struct PendingBasmalaSlot {
    id: u32,
    ayah: u16,
    word: u16,
    text: String,
}

/// Incremental, fail-closed builder for [`RewayahVerseUnits`].
#[derive(Debug)]
pub struct VerseUnitsBuilder {
    rewayah: RewayahId,
    data_key: String,
    units: Vec<VerseUnit>,
    starts: Vec<PendingStart>,
    texts: HashMap<u32, String>,
    hafs_ranges: HashMap<String, WordIdRange>,
    unnumbered: Vec<WordIdRange>,

    surah: u16,
    verse_key: String,
    prev_id: u32,
    prev_ayah: u16,
    prev_word: u16,

    start_id: Option<u32>,
    start_ayah: u16,
    start_word: u16,
    hafs_keys: Vec<String>,
    has_words: bool,
    count: u16,

    basmala: Vec<PendingBasmalaSlot>,
    basmala_is_verse: bool,
}

impl VerseUnitsBuilder {
    pub fn new(rewayah: RewayahId, data_key: impl Into<String>) -> Self {
        Self {
            rewayah,
            data_key: data_key.into(),
            units: Vec::new(),
            starts: Vec::new(),
            texts: HashMap::new(),
            hafs_ranges: HashMap::new(),
            unnumbered: Vec::new(),
            surah: 0,
            verse_key: String::new(),
            prev_id: 0,
            prev_ayah: 0,
            prev_word: 0,
            start_id: None,
            start_ayah: 0,
            start_word: 0,
            hafs_keys: Vec::new(),
            has_words: false,
            count: 0,
            basmala: Vec::new(),
            basmala_is_verse: false,
        }
    }

    fn fail(&self, message: impl Into<String>) -> BayaanError {
        BayaanError::InvalidArgument {
            message: format!(
                "[RewayahVerseUnits] {}: {}",
                self.rewayah.canonical_slug(),
                message.into()
            ),
        }
    }

    fn loc(surah: u16, ayah: u16, word: u16, id: u32) -> String {
        format!("{surah}:{ayah}:{word} (id {id})")
    }

    /// Feeds the next slot in ascending `id` order.
    pub fn push(&mut self, slot: &VerseUnitSlot) -> BayaanResult<()> {
        if slot.id == 0
            || slot.surah == 0
            || slot.surah > TOTAL_SURAHS
            || slot.ayah == 0
            || slot.word == 0
        {
            return Err(self.fail(format!(
                "{}: malformed slot",
                Self::loc(slot.surah, slot.ayah, slot.word, slot.id)
            )));
        }

        let new_surah = slot.surah != self.surah;
        if new_surah {
            if slot.surah < self.surah {
                return Err(self.fail(format!(
                    "{}: surah after surah {}",
                    Self::loc(slot.surah, slot.ayah, slot.word, slot.id),
                    self.surah
                )));
            }
            if slot.id <= self.prev_id {
                return Err(self.fail(format!(
                    "{}: word ids out of order",
                    Self::loc(slot.surah, slot.ayah, slot.word, slot.id)
                )));
            }
            if slot.ayah != 1 || slot.word != 1 {
                return Err(self.fail(format!(
                    "{}: surah {} does not start at its first word",
                    Self::loc(slot.surah, slot.ayah, slot.word, slot.id),
                    slot.surah
                )));
            }
            self.close_surah()?;
            self.surah = slot.surah;
            self.count = 0;
        } else {
            let valid_next = slot.id == self.prev_id.saturating_add(1)
                && if slot.ayah == self.prev_ayah {
                    slot.word == self.prev_word.saturating_add(1)
                } else {
                    slot.ayah == self.prev_ayah.saturating_add(1) && slot.word == 1
                };
            if !valid_next {
                return Err(self.fail(format!(
                    "{}: slot out of order after id {}",
                    Self::loc(slot.surah, slot.ayah, slot.word, slot.id),
                    self.prev_id
                )));
            }
        }

        if new_surah || slot.ayah != self.prev_ayah {
            self.verse_key = format!("{}:{}", self.surah, slot.ayah);
            self.hafs_ranges.insert(
                self.verse_key.clone(),
                WordIdRange {
                    first: slot.id,
                    last: slot.id,
                },
            );
        } else if let Some(range) = self.hafs_ranges.get_mut(&self.verse_key) {
            range.last = slot.id;
        }

        self.texts.insert(slot.id, slot.text.clone());
        self.prev_id = slot.id;
        self.prev_ayah = slot.ayah;
        self.prev_word = slot.word;

        if self.surah == 1 && slot.ayah == 1 && !self.basmala_is_verse {
            self.basmala.push(PendingBasmalaSlot {
                id: slot.id,
                ayah: slot.ayah,
                word: slot.word,
                text: slot.text.clone(),
            });
            if slot.text.contains(END_OF_AYAH) {
                self.basmala_is_verse = true;
                let pending = std::mem::take(&mut self.basmala);
                for b in pending {
                    self.walk(b.id, b.ayah, b.word, &b.text)?;
                }
            }
            return Ok(());
        }

        self.flush_basmala();
        self.walk(slot.id, slot.ayah, slot.word, &slot.text)
    }

    /// Finalizes the builder, validating that the last surah closed cleanly and computing Hafs anchors.
    pub fn finish(mut self) -> BayaanResult<RewayahVerseUnits> {
        self.close_surah()?;
        if self.surah == 0 {
            return Err(self.fail("no word slots"));
        }

        let mut holders: HashMap<&str, usize> = HashMap::new();
        for unit in &self.units {
            for key in &unit.hafs_keys {
                *holders.entry(key.as_str()).or_insert(0) += 1;
            }
        }

        let mut anchors = Vec::with_capacity(self.starts.len());
        for (i, start) in self.starts.iter().enumerate() {
            let first_hafs_matches = self
                .units
                .get(i)
                .and_then(|u| u.hafs_keys.first())
                .is_some_and(|first| first == &start.hafs_key);
            let sole_holder = holders.get(start.hafs_key.as_str()).copied().unwrap_or(0) == 1;
            let key = format_anchor_key(
                &start.hafs_key,
                start.word_position,
                first_hafs_matches && sole_holder,
            );
            anchors.push(HafsAnchor {
                key,
                hafs_key: start.hafs_key.clone(),
                surah: start.surah,
                ayah: start.ayah,
                word_position: start.word_position,
            });
        }

        let mut by_surah: BTreeMap<u16, Vec<usize>> = BTreeMap::new();
        let mut by_hafs_key: HashMap<String, Vec<usize>> = HashMap::new();
        for unit in &self.units {
            by_surah.entry(unit.surah).or_default().push(unit.index);
            for key in &unit.hafs_keys {
                by_hafs_key.entry(key.clone()).or_default().push(unit.index);
            }
        }

        Ok(RewayahVerseUnits {
            rewayah: self.rewayah,
            data_key: self.data_key,
            units: self.units,
            anchors,
            texts: self.texts,
            by_surah,
            by_hafs_key,
            hafs_ranges: self.hafs_ranges,
            unnumbered: self.unnumbered,
        })
    }

    fn walk(&mut self, id: u32, ayah: u16, word: u16, text: &str) -> BayaanResult<()> {
        if self.start_id.is_none() {
            self.start_id = Some(id);
            self.start_ayah = ayah;
            self.start_word = word;
        }
        if text.is_empty() {
            return Ok(());
        }
        if text.starts_with(' ') || text.ends_with(' ') || text.contains("  ") {
            return Err(self.fail(format!(
                "{}: malformed spacing in \"{text}\"",
                Self::loc(self.surah, ayah, word, id)
            )));
        }

        let last_space = text.rfind(' ');
        let marker_at = text.find(END_OF_AYAH);
        let mut marker: Option<u16> = None;
        if let Some(m_idx) = marker_at {
            let expected_start = last_space.map_or(0, |s| s + 1);
            if m_idx == expected_start {
                marker = parse_verse_marker(&text[m_idx..]);
            }
            if marker.is_none() {
                return Err(self.fail(format!(
                    "{}: verse marker is not the last token of \"{text}\"",
                    Self::loc(self.surah, ayah, word, id)
                )));
            }
        }

        if marker.is_none() || last_space.is_some() {
            self.has_words = true;
            if self.hafs_keys.last().map(String::as_str) != Some(self.verse_key.as_str()) {
                self.hafs_keys.push(self.verse_key.clone());
            }
        }

        let Some(marker_num) = marker else {
            return Ok(());
        };
        if !self.has_words {
            return Err(self.fail(format!(
                "{}: verse number {marker_num} before any word",
                Self::loc(self.surah, ayah, word, id)
            )));
        }
        let expected = self.count.saturating_add(1);
        if marker_num != expected {
            return Err(self.fail(format!(
                "{}: verse number {marker_num}, expected {expected}",
                Self::loc(self.surah, ayah, word, id)
            )));
        }

        self.count = expected;
        let first_word_id = self.start_id.unwrap_or(id);
        let unit_index = self.units.len();
        self.starts.push(PendingStart {
            hafs_key: format!("{}:{}", self.surah, self.start_ayah),
            surah: self.surah,
            ayah: self.start_ayah,
            word_position: self.start_word,
        });
        self.units.push(VerseUnit {
            rewayah: self.rewayah,
            surah: self.surah,
            ayah: marker_num,
            key: format!("{}:{marker_num}", self.surah),
            index: unit_index,
            first_word_id,
            last_word_id: id,
            hafs_keys: std::mem::take(&mut self.hafs_keys),
        });
        self.start_id = None;
        self.has_words = false;
        Ok(())
    }

    fn flush_basmala(&mut self) {
        if self.basmala.is_empty() {
            return;
        }
        if let (Some(first), Some(last)) = (self.basmala.first(), self.basmala.last()) {
            self.unnumbered.push(WordIdRange {
                first: first.id,
                last: last.id,
            });
        }
        self.basmala.clear();
    }

    fn close_surah(&mut self) -> BayaanResult<()> {
        self.flush_basmala();
        if self.surah == 0 {
            return Ok(());
        }
        if self.start_id.is_some() {
            return Err(self.fail(format!(
                "surah {} ends inside a verse (no verse number after {}:{}:{})",
                self.surah, self.surah, self.start_ayah, self.start_word
            )));
        }
        if self.count == 0 {
            return Err(self.fail(format!("surah {} has no verse", self.surah)));
        }
        Ok(())
    }
}
