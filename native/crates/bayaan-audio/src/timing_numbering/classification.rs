//! Per-surah numbering decision and set-level classification.

use super::{
    CanonicalRewayah, RawAyahTimestamp, RewayahVerseMapService, SET_CLASS_THRESHOLD,
    hafs_verse_count,
};
use bayaan_models::TOTAL_SURAHS;
use serde::{Deserialize, Serialize};

// ── Per-Surah & Set-Level Classification (`timestampNumbering.ts`) ───────────

/// Resolved numbering mode for one `(timing set, surah)`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum TimingNumberingMode {
    /// Timing entries are Hafs verse numbers (identity).
    #[default]
    Hafs,
    /// Timing entries are the reciter's rewayah verse numbers (translate via verse map).
    Riwayah,
    /// Numbering could not be established; verse tracking & seeking are disabled.
    Disabled,
}

/// Set-level classification voted over discriminating surahs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TimingSetClass {
    Hafs,
    Riwayah,
    Unknown,
}

/// Structural stats of one surah's timing entries (ignoring a leading ayah-0 pre-roll).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct TimingEntryStats {
    pub count: u16,
    pub contiguous: bool,
}

/// Computes entry count & contiguity matching `getTimingEntryStats`.
pub fn get_timing_entry_stats(entries: &[RawAyahTimestamp]) -> TimingEntryStats {
    let mut count: u16 = 0;
    let mut contiguous = true;
    for e in entries {
        if e.ayah_number == 0 && count == 0 {
            continue; // pre-roll (basmala)
        }
        count = count.saturating_add(1);
        if e.ayah_number != count {
            contiguous = false;
        }
    }
    TimingEntryStats {
        count,
        contiguous: contiguous && count > 0,
    }
}

/// True when entries (after optional leading ayah-0 pre-roll) run through `1..=verse_count`
/// in order with each verse appearing at least once (consecutive duplicates allowed, no skips
/// or step-backs). Used for Shu'bah's Kufi-identity exception.
pub fn runs_through_every_verse(entries: &[RawAyahTimestamp], verse_count: u16) -> bool {
    let mut started = false;
    let mut last: u16 = 0;
    for e in entries {
        if !started && e.ayah_number == 0 {
            continue;
        }
        started = true;
        if e.ayah_number != last && e.ayah_number != last.saturating_add(1) {
            return false;
        }
        last = e.ayah_number;
    }
    last == verse_count && verse_count > 0
}

/// True when `rewayah` numbers all 114 surahs identically to Hafs (Hafs, Shu'bah).
pub fn numbers_every_surah_like_hafs(
    rewayah: CanonicalRewayah,
    verse_map: &RewayahVerseMapService,
) -> bool {
    for s in 1..=TOTAL_SURAHS {
        if verse_map.is_identity_surah(rewayah, s) != Some(true) {
            return false;
        }
    }
    true
}

/// Input to [`decide_surah_numbering`].
#[derive(Debug, Clone, Copy)]
pub struct SurahNumberingInput<'a> {
    pub reciter_rewayah: Option<CanonicalRewayah>,
    pub surah: u16,
    pub entries: &'a [RawAyahTimestamp],
    pub set_class: Option<TimingSetClass>,
}

/// Decision returned by [`decide_surah_numbering`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SurahNumberingDecision {
    pub mode: TimingNumberingMode,
    pub needs_set_class: bool,
    pub reason: String,
}

/// Pure per-surah numbering decision matching `utils/timestampNumbering.ts::decideSurahNumbering`.
pub fn decide_surah_numbering(
    input: SurahNumberingInput<'_>,
    verse_map: &RewayahVerseMapService,
) -> SurahNumberingDecision {
    let decide =
        |mode: TimingNumberingMode, reason: String, needs_set_class: bool| SurahNumberingDecision {
            mode,
            needs_set_class,
            reason,
        };

    if input.reciter_rewayah == Some(CanonicalRewayah::Hafs) {
        return decide(
            TimingNumberingMode::Hafs,
            "Hafs recitation".to_owned(),
            false,
        );
    }

    let hafs_count = hafs_verse_count(input.surah);
    if hafs_count == 0 {
        return decide(
            TimingNumberingMode::Disabled,
            "invalid surah".to_owned(),
            false,
        );
    }

    let stats = get_timing_entry_stats(input.entries);
    if !stats.contiguous {
        if let Some(rw) = input.reciter_rewayah
            && verse_map.has_verse_map(rw)
            && numbers_every_surah_like_hafs(rw, verse_map)
            && runs_through_every_verse(input.entries, hafs_count)
        {
            return decide(
                TimingNumberingMode::Hafs,
                "every verse in order, a verse recited more than once in a row; the rewayah numbers every surah like Hafs".to_owned(),
                false,
            );
        }
        return decide(
            TimingNumberingMode::Disabled,
            "entries are not numbered 1..n".to_owned(),
            false,
        );
    }

    if let Some(rw) = input.reciter_rewayah
        && verse_map.has_verse_map(rw)
        && let Some(riwayah_count) = verse_map.verse_count(rw, input.surah)
    {
        if stats.count == hafs_count && stats.count != riwayah_count {
            if input.set_class == Some(TimingSetClass::Riwayah) {
                return decide(
                    TimingNumberingMode::Disabled,
                    "entry count matches the Hafs count but the set is rewayah-numbered".to_owned(),
                    false,
                );
            }
            return decide(
                TimingNumberingMode::Hafs,
                "entry count matches the Hafs count".to_owned(),
                false,
            );
        }

        if stats.count == riwayah_count && stats.count != hafs_count {
            if input.set_class == Some(TimingSetClass::Hafs) {
                return decide(
                    TimingNumberingMode::Disabled,
                    "entry count matches the rewayah count but the set is Hafs-numbered".to_owned(),
                    false,
                );
            }
            return decide(
                TimingNumberingMode::Riwayah,
                "entry count matches the rewayah count".to_owned(),
                false,
            );
        }

        if stats.count == hafs_count && stats.count == riwayah_count {
            if verse_map.is_identity_surah(rw, input.surah) == Some(true) {
                return decide(
                    TimingNumberingMode::Hafs,
                    "surah is numbered identically in both counts".to_owned(),
                    false,
                );
            }
            return match input.set_class {
                Some(TimingSetClass::Hafs) => decide(
                    TimingNumberingMode::Hafs,
                    "equal counts; set is Hafs-numbered".to_owned(),
                    false,
                ),
                Some(TimingSetClass::Riwayah) => decide(
                    TimingNumberingMode::Riwayah,
                    "equal counts; set is rewayah-numbered".to_owned(),
                    false,
                ),
                Some(TimingSetClass::Unknown) => decide(
                    TimingNumberingMode::Disabled,
                    "equal counts with different boundaries; set numbering unknown".to_owned(),
                    false,
                ),
                None => decide(
                    TimingNumberingMode::Disabled,
                    "equal counts with different boundaries; set numbering not resolved".to_owned(),
                    true,
                ),
            };
        }

        return decide(
            TimingNumberingMode::Disabled,
            format!(
                "entry count {} matches neither Hafs ({hafs_count}) nor the rewayah ({riwayah_count})",
                stats.count
            ),
            false,
        );
    }

    if let Some(rw) = input.reciter_rewayah
        && verse_map.expects_verse_map(rw)
    {
        return decide(
            TimingNumberingMode::Disabled,
            "verse map unavailable".to_owned(),
            false,
        );
    }

    if stats.count == hafs_count {
        return decide(
            TimingNumberingMode::Hafs,
            "unknown rewayah; entry count matches Hafs".to_owned(),
            false,
        );
    }

    decide(
        TimingNumberingMode::Disabled,
        "unknown rewayah numbering and the entry count differs from Hafs".to_owned(),
        false,
    )
}

/// Tally of per-surah observations collected during a set-level vote.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct TimingSetVotes {
    pub hafs: usize,
    pub riwayah: usize,
    pub neither: usize,
}

/// Classifies a timing set from discriminating surah votes (`classifyTimingSet`).
///
/// Returns `None` when `total < min_observations`; otherwise `Some(Hafs)` or `Some(Riwayah)`
/// when at least `SET_CLASS_THRESHOLD` (`95%`) agree, else `Some(Unknown)`.
pub fn classify_timing_set(
    votes: TimingSetVotes,
    min_observations: usize,
) -> Option<TimingSetClass> {
    let total = votes.hafs + votes.riwayah + votes.neither;
    if total < min_observations {
        return None;
    }
    let total_f = total as f64;
    if (votes.hafs as f64) / total_f >= SET_CLASS_THRESHOLD {
        Some(TimingSetClass::Hafs)
    } else if (votes.riwayah as f64) / total_f >= SET_CLASS_THRESHOLD {
        Some(TimingSetClass::Riwayah)
    } else {
        Some(TimingSetClass::Unknown)
    }
}
