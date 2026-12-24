//! Timing entries covered by the repeated verse and range.

use super::RepeatStudioController;
use crate::timing_numbering::{
    CanonicalRewayah, RawAyahTimestamp, TimingNumbering, TimingNumberingMode,
};

impl RepeatStudioController {
    /// Inclusive `(start_entry, end_entry)` timing-entry span repeated by single-verse repeat
    /// (see [`TimingNumbering::verse_repeat_span`]).
    pub(super) fn verse_loop_unit(
        &self,
        numbering: &TimingNumbering,
        entry_ayah: u16,
    ) -> (u16, u16) {
        if let Some(ref units) = self.units {
            return numbering.unit_repeat_span(units, entry_ayah);
        }
        numbering.verse_repeat_span(
            CanonicalRewayah::from_rewayah_id(self.mushaf_rewayah),
            entry_ayah,
            Some(self.from_ayah),
            Some(self.to_ayah),
        )
    }

    /// Timing entry where the selected range starts.
    pub(super) fn first_range_entry(
        &self,
        numbering: &TimingNumbering,
    ) -> Option<RawAyahTimestamp> {
        self.units
            .as_ref()
            .and_then(|u| numbering.start_entry_for_unit(&u.first))
            .or_else(|| numbering.start_entry_for_hafs_ayah(self.from_ayah))
    }

    pub(super) fn resolved_range_start_entry(&self, numbering: &TimingNumbering) -> u16 {
        if numbering.mode() == TimingNumberingMode::Riwayah
            && let Some(entry) = self.first_range_entry(numbering)
        {
            return entry.ayah_number;
        }
        self.from_ayah
    }

    pub(super) fn resolved_range_end_entry(&self, numbering: &TimingNumbering) -> u16 {
        if numbering.mode() == TimingNumberingMode::Riwayah
            && let Some(end) = self
                .units
                .as_ref()
                .and_then(|u| numbering.end_entry_ayah_for_unit(&u.last))
                .or_else(|| numbering.end_entry_ayah_for_hafs_ayah(self.to_ayah))
        {
            return end;
        }
        self.to_ayah
    }
}
