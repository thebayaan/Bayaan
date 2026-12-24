//! `TimingNumbering`: entry and verse-key lookups for one surah.

use super::{
    CanonicalRewayah, RawAyahTimestamp, RewayahVerseMapService, TimingNumberingMode,
    binary_search_ayah, format_playback_verse_label, is_in_basmala_intro,
    parse_unbounded_verse_key,
};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

// ── Rewayah Verse Units & Per-Surah TimingNumbering ──────────────────────────

/// Inclusive range of timing-entry ayah numbers (`start..=end`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct EntryAyahRange {
    pub start: u16,
    pub end: u16,
}

/// Plain-data audio target for a verse unit in a shown rewayah (`AudioUnitTarget`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AudioUnitTarget {
    pub rewayah: CanonicalRewayah,
    pub surah: u16,
    pub ayah: u16,
    pub key: String,
    pub hafs_first_ayah: u16,
    pub hafs_last_ayah: u16,
}

impl AudioUnitTarget {
    pub fn new(
        rewayah: CanonicalRewayah,
        surah: u16,
        ayah: u16,
        hafs_first_ayah: u16,
        hafs_last_ayah: u16,
    ) -> Self {
        Self {
            rewayah,
            surah,
            ayah,
            key: format!("{surah}:{ayah}"),
            hafs_first_ayah,
            hafs_last_ayah,
        }
    }
}

/// Consecutive verse units `first..=last` of one rewayah, selected as a range.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AudioUnitRange {
    pub first: AudioUnitTarget,
    pub last: AudioUnitTarget,
}

/// Maps Hafs verse keys into `rewayah`'s own verse-unit keys, deduplicated in order.
pub fn hafs_keys_to_unit_keys(
    hafs_keys: &[String],
    rewayah: CanonicalRewayah,
    verse_map: &RewayahVerseMapService,
) -> Vec<String> {
    if rewayah == CanonicalRewayah::Hafs {
        return hafs_keys.to_vec();
    }
    if !verse_map.has_verse_map(rewayah) {
        return Vec::new();
    }
    let mut out = Vec::new();
    for hafs_key in hafs_keys {
        for key in verse_map.to_riwayah_keys(rewayah, hafs_key) {
            if !out.contains(&key) {
                out.push(key);
            }
        }
    }
    out
}

/// Result of resolving an audio playback position through a [`TimingNumbering`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrackedAyahMatch {
    pub surah: u16,
    pub entry_ayah: u16,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
    pub duration_ms: u64,
    pub reciter_verse_key: String,
    pub primary_hafs_ayah: u16,
    pub primary_hafs_key: String,
    pub hafs_keys: Vec<String>,
    pub unit_keys: Vec<String>,
    pub display_label: Option<String>,
}

#[derive(Debug, Clone)]
struct OrderedEntryCoverage {
    entry: RawAyahTimestamp,
    first_hafs_ayah: Option<u16>,
    last_hafs_ayah: Option<u16>,
}

/// Resolved per-surah translator between upstream timing entries and Hafs/Rewayah verse keys.
#[derive(Debug, Clone)]
pub struct TimingNumbering {
    surah: u16,
    mode: TimingNumberingMode,
    reciter_rewayah: Option<CanonicalRewayah>,
    reason: String,
    entries_sorted: Vec<RawAyahTimestamp>,
    by_ayah: HashMap<u16, RawAyahTimestamp>,
    ordered_coverage: Vec<OrderedEntryCoverage>,
    verse_map: RewayahVerseMapService,
}

impl TimingNumbering {
    /// Builds a [`TimingNumbering`] matching `utils/timestampNumbering.ts::createTimingNumbering`.
    pub fn create(
        surah: u16,
        mode: TimingNumberingMode,
        reciter_rewayah: Option<CanonicalRewayah>,
        reason: impl Into<String>,
        entries: &[RawAyahTimestamp],
        verse_map: &RewayahVerseMapService,
    ) -> Self {
        let mut by_ayah = HashMap::with_capacity(entries.len());
        for &e in entries {
            by_ayah.entry(e.ayah_number).or_insert(e);
        }

        let mut entries_sorted = entries.to_vec();
        entries_sorted.sort_by_key(|e| (e.timestamp_from_ms, e.ayah_number));

        let (effective_mode, effective_reason) = if mode == TimingNumberingMode::Disabled
            || (mode == TimingNumberingMode::Riwayah && reciter_rewayah.is_none())
        {
            let r = if mode == TimingNumberingMode::Disabled {
                reason.into()
            } else {
                "rewayah unknown".to_owned()
            };
            (TimingNumberingMode::Disabled, r)
        } else {
            (mode, reason.into())
        };

        let mut ordered_coverage = Vec::new();
        if effective_mode == TimingNumberingMode::Riwayah
            && let Some(rw) = reciter_rewayah
        {
            for &e in entries {
                if e.ayah_number < 1 {
                    continue;
                }
                let ayahs: Vec<u16> = verse_map
                    .to_hafs_keys(rw, &format!("{surah}:{}", e.ayah_number))
                    .iter()
                    .filter_map(|k| parse_unbounded_verse_key(k).map(|(_, a)| a))
                    .collect();
                ordered_coverage.push(OrderedEntryCoverage {
                    entry: e,
                    first_hafs_ayah: ayahs.first().copied(),
                    last_hafs_ayah: ayahs.last().copied(),
                });
            }
        }

        Self {
            surah,
            mode: effective_mode,
            reciter_rewayah,
            reason: effective_reason,
            entries_sorted,
            by_ayah,
            ordered_coverage,
            verse_map: verse_map.clone(),
        }
    }

    pub const fn surah(&self) -> u16 {
        self.surah
    }

    pub const fn mode(&self) -> TimingNumberingMode {
        self.mode
    }

    pub const fn reciter_rewayah(&self) -> Option<CanonicalRewayah> {
        self.reciter_rewayah
    }

    pub fn reason(&self) -> &str {
        &self.reason
    }

    pub fn entries(&self) -> &[RawAyahTimestamp] {
        &self.entries_sorted
    }

    /// Maximum real timing-entry ayah number present in this surah (`0` if empty).
    pub fn max_entry_ayah(&self) -> u16 {
        self.entries_sorted
            .iter()
            .map(|e| e.ayah_number)
            .max()
            .unwrap_or(0)
    }

    /// Looks up the timing entry for an upstream `entry_ayah` directly.
    pub fn entry_by_ayah(&self, entry_ayah: u16) -> Option<RawAyahTimestamp> {
        self.by_ayah.get(&entry_ayah).copied()
    }

    /// O(log n) lookup of the raw timing entry at `position_ms`.
    pub fn entry_at_position_ms(&self, position_ms: u64) -> Option<RawAyahTimestamp> {
        binary_search_ayah(&self.entries_sorted, position_ms).copied()
    }

    /// Last of the consecutive entries with the ayah number of the one at `position_ms`: a verse
    /// recited twice in a row has two entries with its number, and it ends with the second.
    pub(crate) fn verse_end_entry_at_position_ms(
        &self,
        position_ms: u64,
    ) -> Option<RawAyahTimestamp> {
        let ayah = self.entry_at_position_ms(position_ms)?.ayah_number;
        let idx = self
            .entries_sorted
            .partition_point(|e| e.timestamp_from_ms <= position_ms);
        self.entries_sorted[idx.saturating_sub(1)..]
            .iter()
            .take_while(|e| e.ayah_number == ayah)
            .last()
            .copied()
    }

    /// True while `position_ms` is in the surah's Basmala intro before verse 1.
    pub fn is_in_basmala_intro(&self, position_ms: u64) -> bool {
        is_in_basmala_intro(&self.entries_sorted, position_ms, self.surah)
    }

    /// Hafs verse keys recited by `entry_ayah`, in order. Empty when disabled/unknown.
    pub fn hafs_keys_for_entry(&self, entry_ayah: u16) -> Vec<String> {
        match self.mode {
            TimingNumberingMode::Disabled => Vec::new(),
            TimingNumberingMode::Hafs => vec![format!("{}:{entry_ayah}", self.surah)],
            TimingNumberingMode::Riwayah => match self.reciter_rewayah {
                Some(rw) => self
                    .verse_map
                    .to_hafs_keys(rw, &format!("{}:{entry_ayah}", self.surah)),
                None => Vec::new(),
            },
        }
    }

    /// Upstream timing-entry ayah numbers whose recitation contains `hafs_ayah`, in order.
    pub fn entry_ayahs_for_hafs_ayah(&self, hafs_ayah: u16) -> Vec<u16> {
        match self.mode {
            TimingNumberingMode::Disabled => Vec::new(),
            TimingNumberingMode::Hafs => {
                if self.by_ayah.contains_key(&hafs_ayah) {
                    vec![hafs_ayah]
                } else {
                    Vec::new()
                }
            }
            TimingNumberingMode::Riwayah => match self.reciter_rewayah {
                Some(rw) => self
                    .verse_map
                    .to_riwayah_keys(rw, &format!("{}:{hafs_ayah}", self.surah))
                    .iter()
                    .filter_map(|k| parse_unbounded_verse_key(k).map(|(_, a)| a))
                    .filter(|a| self.by_ayah.contains_key(a))
                    .collect(),
                None => Vec::new(),
            },
        }
    }

    /// Timing entry where playback of `hafs_ayah` starts.
    ///
    /// For rewayah-numbered sets where no entry contains `hafs_ayah` (e.g. Fatiha basmala `1:1`
    /// in Madani/Basri counts), resolves to the nearest real reciter verse (`next ?? previous`).
    pub fn start_entry_for_hafs_ayah(&self, hafs_ayah: u16) -> Option<RawAyahTimestamp> {
        match self.mode {
            TimingNumberingMode::Disabled => None,
            TimingNumberingMode::Hafs => self.by_ayah.get(&hafs_ayah).copied(),
            TimingNumberingMode::Riwayah => {
                let containing = self.entry_ayahs_for_hafs_ayah(hafs_ayah);
                if let Some(&first) = containing.first() {
                    return self.by_ayah.get(&first).copied();
                }
                self.next_entry_after_hafs(hafs_ayah)
                    .or_else(|| self.previous_entry_before_hafs(hafs_ayah))
            }
        }
    }

    /// Last timing-entry ayah of a range ending at `hafs_ayah`.
    ///
    /// Falls back to `previous ?? next` when no entry contains `hafs_ayah` (so a range ending
    /// at Fatiha basmala `1:1` still plays the reciter's verse 1 rather than ending before it starts).
    pub fn end_entry_ayah_for_hafs_ayah(&self, hafs_ayah: u16) -> Option<u16> {
        match self.mode {
            TimingNumberingMode::Disabled => None,
            TimingNumberingMode::Hafs => Some(hafs_ayah),
            TimingNumberingMode::Riwayah => {
                let containing = self.entry_ayahs_for_hafs_ayah(hafs_ayah);
                if let Some(&last) = containing.last() {
                    return Some(last);
                }
                self.previous_entry_before_hafs(hafs_ayah)
                    .or_else(|| self.next_entry_after_hafs(hafs_ayah))
                    .map(|e| e.ayah_number)
            }
        }
    }

    /// Inclusive entry-ayah range that plays all of `hafs_ayah` (spanning split entries when
    /// the rewayah splits a Hafs verse, e.g. Warsh `2:255` -> `253..=254`, Bazzi `112:3` -> `3..=4`).
    pub fn entry_range_for_hafs_ayah(&self, hafs_ayah: u16) -> Option<EntryAyahRange> {
        match self.mode {
            TimingNumberingMode::Disabled => None,
            TimingNumberingMode::Hafs => {
                self.by_ayah
                    .contains_key(&hafs_ayah)
                    .then_some(EntryAyahRange {
                        start: hafs_ayah,
                        end: hafs_ayah,
                    })
            }
            TimingNumberingMode::Riwayah => {
                let containing = self.entry_ayahs_for_hafs_ayah(hafs_ayah);
                if let (Some(&first), Some(&last)) = (containing.first(), containing.last()) {
                    return Some(EntryAyahRange {
                        start: first,
                        end: last,
                    });
                }
                let nearest = self
                    .next_entry_after_hafs(hafs_ayah)
                    .or_else(|| self.previous_entry_before_hafs(hafs_ayah))?;
                Some(EntryAyahRange {
                    start: nearest.ayah_number,
                    end: nearest.ayah_number,
                })
            }
        }
    }

    /// Inclusive `(start_entry, end_entry)` span verse repeat plays as one unit around `entry_ayah`.
    ///
    /// Entries that are the `displayed` mushaf's own verses repeat one by one. Otherwise a Hafs
    /// verse the reciter splits repeats whole (Warsh `2:255`), and an entry holding parts of
    /// several Hafs verses belongs to the first of them only: each entry must be in exactly one
    /// unit, or a repeat falls back into a unit whose passes are already played.
    ///
    /// `range_from` / `range_to` are the Hafs bounds of the selected range that lie in this surah.
    /// One selected Hafs verse repeats all entries holding its words (`mushafPlayerStore.ts`
    /// `verseLoopUnit`), and inside a longer range a unit never reaches beyond it.
    pub(crate) fn verse_repeat_span(
        &self,
        displayed: CanonicalRewayah,
        entry_ayah: u16,
        range_from: Option<u16>,
        range_to: Option<u16>,
    ) -> (u16, u16) {
        let single = (entry_ayah, entry_ayah);
        if self.mode != TimingNumberingMode::Riwayah || self.numbers_verses_of(displayed) {
            return single;
        }
        if let Some(from) = range_from
            && range_from == range_to
            && let Some(span) = self.entry_range_for_hafs_ayah(from)
            && (span.start..=span.end).contains(&entry_ayah)
        {
            return (span.start, span.end);
        }
        let first_hafs_ayah = |entry: u16| {
            self.hafs_keys_for_entry(entry)
                .first()
                .and_then(|key| parse_unbounded_verse_key(key))
                .map(|(_, ayah)| ayah)
        };
        let Some(hafs_ayah) = first_hafs_ayah(entry_ayah) else {
            return single;
        };
        let mut unit = self.entry_ayahs_for_hafs_ayah(hafs_ayah);
        unit.retain(|&entry| first_hafs_ayah(entry) == Some(hafs_ayah));
        let (Some(&start), Some(&end)) = (unit.first(), unit.last()) else {
            return single;
        };
        let range_start = range_from
            .and_then(|a| self.start_entry_for_hafs_ayah(a))
            .map_or(0, |e| e.ayah_number);
        let range_end = range_to
            .and_then(|a| self.end_entry_ayah_for_hafs_ayah(a))
            .unwrap_or(u16::MAX);
        if (range_start..=range_end).contains(&entry_ayah) {
            (start.max(range_start), end.min(range_end))
        } else {
            (start, end)
        }
    }

    // ── Rewayah Verse Unit Methods (Contract 4.2) ────────────────────────────

    /// [`Self::verse_repeat_span`] for a range given as verse units (`mushafPlayerStore.ts`
    /// `verseLoopUnit`): one selected unit repeats all of itself, and in a longer range each
    /// entry repeats alone.
    pub(crate) fn unit_repeat_span(&self, range: &AudioUnitRange, entry_ayah: u16) -> (u16, u16) {
        if (range.first.surah, range.first.ayah) == (range.last.surah, range.last.ayah)
            && let Some(span) = self.entry_range_for_unit(&range.first)
            && (span.start..=span.end).contains(&entry_ayah)
        {
            return (span.start, span.end);
        }
        (entry_ayah, entry_ayah)
    }

    /// True iff timing entries are exact 1:1 verses of `rewayah` (`mode == Riwayah` and same rewayah).
    pub fn numbers_verses_of(&self, rewayah: CanonicalRewayah) -> bool {
        self.mode == TimingNumberingMode::Riwayah && self.reciter_rewayah == Some(rewayah)
    }

    /// Entry where playback of `unit` starts.
    pub fn start_entry_for_unit(&self, unit: &AudioUnitTarget) -> Option<RawAyahTimestamp> {
        if self.mode == TimingNumberingMode::Disabled || unit.surah != self.surah {
            return None;
        }
        if self.numbers_verses_of(unit.rewayah)
            && let Some(&own) = self.by_ayah.get(&unit.ayah)
        {
            return Some(own);
        }
        self.start_entry_for_hafs_ayah(unit.hafs_first_ayah)
    }

    /// Last entry ayah of a range ending at `unit`.
    pub fn end_entry_ayah_for_unit(&self, unit: &AudioUnitTarget) -> Option<u16> {
        if self.mode == TimingNumberingMode::Disabled || unit.surah != self.surah {
            return None;
        }
        if self.numbers_verses_of(unit.rewayah)
            && let Some(own) = self.by_ayah.get(&unit.ayah)
        {
            return Some(own.ayah_number);
        }
        self.end_entry_ayah_for_hafs_ayah(unit.hafs_last_ayah)
    }

    /// Entry ayah range playing all of `unit` (used by single-verse Repeat).
    pub fn entry_range_for_unit(&self, unit: &AudioUnitTarget) -> Option<EntryAyahRange> {
        if self.mode == TimingNumberingMode::Disabled || unit.surah != self.surah {
            return None;
        }
        if self.numbers_verses_of(unit.rewayah)
            && let Some(own) = self.by_ayah.get(&unit.ayah)
        {
            return Some(EntryAyahRange {
                start: own.ayah_number,
                end: own.ayah_number,
            });
        }
        let start = self.start_entry_for_hafs_ayah(unit.hafs_first_ayah)?;
        let end = self.end_entry_ayah_for_hafs_ayah(unit.hafs_last_ayah);
        Some(EntryAyahRange {
            start: start.ayah_number,
            end: end.map_or(start.ayah_number, |e| e.max(start.ayah_number)),
        })
    }

    /// Follow-along unit keys in `rewayah`'s own numbering while `entry_ayah` plays.
    pub fn unit_keys_for_entry(&self, entry_ayah: u16, rewayah: CanonicalRewayah) -> Vec<String> {
        if self.mode == TimingNumberingMode::Disabled {
            return Vec::new();
        }
        if rewayah == CanonicalRewayah::Hafs {
            return self.hafs_keys_for_entry(entry_ayah);
        }
        if self.numbers_verses_of(rewayah) {
            let count = self.verse_map.verse_count(rewayah, self.surah).unwrap_or(0);
            return if entry_ayah >= 1 && entry_ayah <= count {
                vec![format!("{}:{entry_ayah}", self.surah)]
            } else {
                Vec::new()
            };
        }
        hafs_keys_to_unit_keys(
            &self.hafs_keys_for_entry(entry_ayah),
            rewayah,
            &self.verse_map,
        )
    }

    /// Full O(log n) position resolution combining binary search, Hafs/unit mapping, and
    /// display label formatting for `mushaf_rewayah`.
    pub fn track_position_ms(
        &self,
        position_ms: u64,
        mushaf_rewayah: CanonicalRewayah,
    ) -> Option<TrackedAyahMatch> {
        if self.mode == TimingNumberingMode::Disabled {
            return None;
        }
        let entry = self.entry_at_position_ms(position_ms)?;
        // Leading `ayah_number == 0` entries represent Basmala pre-roll, never a numbered verse.
        if entry.ayah_number == 0 {
            return None;
        }
        let reciter_verse_key = format!("{}:{}", self.surah, entry.ayah_number);
        let hafs_keys = self.hafs_keys_for_entry(entry.ayah_number);
        let primary_hafs_key = hafs_keys
            .first()
            .cloned()
            .unwrap_or_else(|| reciter_verse_key.clone());
        let primary_hafs_ayah = parse_unbounded_verse_key(&primary_hafs_key)
            .map(|(_, a)| a)
            .unwrap_or(entry.ayah_number);
        let unit_keys = self.unit_keys_for_entry(entry.ayah_number, mushaf_rewayah);
        let display_label = format_playback_verse_label(
            &hafs_keys,
            Some(&reciter_verse_key),
            Some(self.mode),
            self.reciter_rewayah,
            mushaf_rewayah,
            &self.verse_map,
        );

        Some(TrackedAyahMatch {
            surah: self.surah,
            entry_ayah: entry.ayah_number,
            timestamp_from_ms: entry.timestamp_from_ms,
            timestamp_to_ms: entry.timestamp_to_ms,
            duration_ms: entry.duration_ms,
            reciter_verse_key,
            primary_hafs_ayah,
            primary_hafs_key,
            hafs_keys,
            unit_keys,
            display_label,
        })
    }

    fn next_entry_after_hafs(&self, hafs_ayah: u16) -> Option<RawAyahTimestamp> {
        self.ordered_coverage
            .iter()
            .find(|o| o.first_hafs_ayah.is_some_and(|first| first > hafs_ayah))
            .map(|o| o.entry)
    }

    fn previous_entry_before_hafs(&self, hafs_ayah: u16) -> Option<RawAyahTimestamp> {
        let mut prev = None;
        for o in &self.ordered_coverage {
            if o.last_hafs_ayah.is_some_and(|last| last < hafs_ayah) {
                prev = Some(o.entry);
            }
        }
        prev
    }
}
