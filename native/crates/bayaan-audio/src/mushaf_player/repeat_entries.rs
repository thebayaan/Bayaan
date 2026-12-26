//! Timing entries covered by a repeated verse or range.

use super::{MushafPlaybackController, MushafVerseEndpoint, ayah_count_for_surah};
use crate::timing_numbering::{CanonicalRewayah, TimingNumberingMode};

impl MushafPlaybackController {
    pub(super) fn max_entry_ayah_for_current_surah(&self) -> u16 {
        if let Some(ref n) = self.numbering {
            let m = n.max_entry_ayah();
            if m > 0 {
                return m;
            }
        }
        ayah_count_for_surah(self.current_surah)
    }

    /// Inclusive `(start_entry, end_entry)` span repeated by single-verse repeat
    /// (see [`TimingNumbering::verse_repeat_span`]).
    pub(super) fn verse_loop_unit(&self, entry_ayah: u16) -> (u16, u16) {
        let Some(ref n) = self.numbering else {
            return (entry_ayah, entry_ayah);
        };
        if let Some(ref units) = self.range_units {
            return n.unit_repeat_span(units, entry_ayah);
        }
        let ayah_here = |endpoint: Option<MushafVerseEndpoint>| {
            endpoint
                .filter(|e| e.surah == self.current_surah)
                .map(|e| e.ayah)
        };
        n.verse_repeat_span(
            CanonicalRewayah::from_rewayah_id(self.mushaf_rewayah),
            entry_ayah,
            ayah_here(self.range_start),
            ayah_here(self.range_end),
        )
    }

    pub(super) fn verse_loop_start_entry(&self, entry_ayah: u16) -> u16 {
        self.verse_loop_unit(entry_ayah).0
    }

    pub(super) fn resolved_range_start_entry(&self, hafs_start_ayah: u16) -> u16 {
        if let Some(ref n) = self.numbering
            && n.mode() == TimingNumberingMode::Riwayah
            && let Some(e) = self
                .range_units
                .as_ref()
                .and_then(|r| n.start_entry_for_unit(&r.first))
                .or_else(|| n.start_entry_for_hafs_ayah(hafs_start_ayah))
        {
            return e.ayah_number;
        }
        hafs_start_ayah
    }

    pub(super) fn resolved_range_end_entry(&self, hafs_end_ayah: u16) -> u16 {
        if let Some(ref n) = self.numbering
            && n.mode() == TimingNumberingMode::Riwayah
            && let Some(end) = self
                .range_units
                .as_ref()
                .and_then(|r| n.end_entry_ayah_for_unit(&r.last))
                .or_else(|| n.end_entry_ayah_for_hafs_ayah(hafs_end_ayah))
        {
            return end;
        }
        hafs_end_ayah
    }
}
