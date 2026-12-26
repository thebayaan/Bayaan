//! Numbering inputs, repeat and range settings, timing-vote completion and the snapshot.

use super::{
    MushafPlaybackController, MushafPlaybackSnapshot, MushafPlayerEffect, MushafVerseEndpoint,
    VERSE_TIMING_UNAVAILABLE_ERROR,
};
use crate::timing_numbering::{
    AudioUnitRange, RawAyahTimestamp, TimingNumbering, TimingNumberingMode, TimingSetClass,
};

impl MushafPlaybackController {
    /// Attaches an externally resolved [`TimingNumbering`] (e.g. after a set-level vote).
    pub fn set_resolved_numbering(&mut self, numbering: TimingNumbering) {
        if numbering.surah() == self.current_surah {
            self.numbering_mode = numbering.mode();
            self.numbering = Some(numbering);
        }
    }

    /// Caches the set-level [`TimingSetClass`] for `rewayat_id` so initial start and all
    /// subsequent cross-surah transitions resolve ambiguous surahs immediately.
    pub fn set_timing_set_class(
        &mut self,
        rewayat_id: impl Into<String>,
        set_class: Option<TimingSetClass>,
    ) {
        self.timing_set_class = set_class.map(|cls| (rewayat_id.into(), cls));
    }

    /// Caches the catalog surah allow-list for `rewayat_id` so set-level timing votes skip
    /// discriminating surahs that a partial reciter does not record (`MAJOR-4`).
    pub fn set_available_surahs(
        &mut self,
        rewayat_id: impl Into<String>,
        surahs: Option<Vec<u16>>,
    ) {
        self.available_surahs = surahs.and_then(|mut list| {
            if list.is_empty() {
                None
            } else {
                list.sort_unstable();
                list.dedup();
                Some((rewayat_id.into(), list))
            }
        });
    }

    pub(super) fn has_catalog_surah(&self, surah: u16) -> bool {
        match self.available_surahs.as_ref() {
            Some((id, list)) if id == &self.rewayat_id && !list.is_empty() => {
                list.binary_search(&surah).is_ok()
            }
            _ => true,
        }
    }

    /// Returns the currently loaded raw timings for the active surah.
    pub fn raw_timings_snapshot(&self) -> Vec<RawAyahTimestamp> {
        self.timestamps
            .iter()
            .map(|t| RawAyahTimestamp {
                surah_number: self.current_surah,
                ayah_number: t.ayah,
                timestamp_from_ms: t.start_ms,
                timestamp_to_ms: t.end_ms,
                duration_ms: t.end_ms.saturating_sub(t.start_ms),
            })
            .collect()
    }

    /// Updates verse and range repeat counts mid-session, cleanly resetting loop counters.
    pub fn set_repeat_counts(
        &mut self,
        verse_repeat: u32,
        range_repeat: u32,
    ) -> Vec<MushafPlayerEffect> {
        self.verse_repeat_count = verse_repeat;
        self.range_repeat_count = range_repeat;
        self.verse_play_count = 1;
        self.range_play_count = 1;
        if self.active
            && self.numbering_mode == TimingNumberingMode::Disabled
            && (verse_repeat != 1 || range_repeat != 1)
        {
            let mut fx = self.stop();
            fx.push(MushafPlayerEffect::EmitError {
                message: VERSE_TIMING_UNAVAILABLE_ERROR.to_owned(),
            });
            return fx;
        }
        Vec::new()
    }

    /// Updates or clears the active A-B verse range, cleanly resetting loop counters.
    pub fn set_range(
        &mut self,
        range_start: Option<MushafVerseEndpoint>,
        range_end: Option<MushafVerseEndpoint>,
    ) {
        self.range_start = range_start;
        self.range_end = range_end;
        self.range_units = None;
        self.verse_play_count = 1;
        self.range_play_count = 1;
    }

    /// As [`Self::set_range`], for verses that can be a part of a Hafs verse.
    pub fn set_unit_range(&mut self, units: AudioUnitRange) {
        let (start, end) = hafs_ends(&units);
        self.set_range(Some(start), Some(end));
        self.range_units = Some(units);
    }

    /// Completes a pending set-level timing vote for `rewayat_id` and activates any surah
    /// whose timings were waiting on the vote.
    pub fn complete_timing_vote(
        &mut self,
        rewayat_id: &str,
        set_class: TimingSetClass,
    ) -> Vec<MushafPlayerEffect> {
        self.timing_set_class = Some((rewayat_id.to_owned(), set_class));
        if !self.active || self.rewayat_id != rewayat_id {
            return Vec::new();
        }
        if let Some((surah, target_ayah, timings)) = self.pending_vote_timings.take()
            && surah == self.current_surah
        {
            return self.activate_surah_with_timings(surah, target_ayah, timings);
        }
        Vec::new()
    }

    /// Returns an immutable snapshot of the Mushaf controller state.
    pub fn snapshot(&self) -> MushafPlaybackSnapshot {
        MushafPlaybackSnapshot {
            active: self.active,
            paused: self.paused,
            rewayat_id: self.rewayat_id.clone(),
            reciter_id: self.reciter_id.clone(),
            reciter_name: self.reciter_name.clone(),
            current_surah: self.current_surah,
            current_ayah: self.current_ayah,
            rate: self.rate,
            in_basmala_intro: self.in_basmala_intro,
            has_timestamps: !self.timestamps.is_empty(),
            numbering_mode: self.numbering_mode,
            current_verse_keys: self.current_verse_keys(),
            current_verse_label: self.current_verse_label(),
            range_start: self.range_start,
            range_end: self.range_end,
            verse_repeat_count: self.verse_repeat_count,
            range_repeat_count: self.range_repeat_count,
            verse_play_count: self.verse_play_count,
            range_play_count: self.range_play_count,
            duration_ms: self.duration_ms,
            position_ms: self.position_ms,
            ignored_start_verse_key: self.ignored_start_verse_key.clone(),
        }
    }
}

/// The first and the last Hafs verse with words in `units`.
pub(super) fn hafs_ends(units: &AudioUnitRange) -> (MushafVerseEndpoint, MushafVerseEndpoint) {
    (
        MushafVerseEndpoint {
            surah: units.first.surah,
            ayah: units.first.hafs_first_ayah,
        },
        MushafVerseEndpoint {
            surah: units.last.surah,
            ayah: units.last.hafs_last_ayah,
        },
    )
}
