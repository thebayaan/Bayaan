//! Repeat Studio sessions on the unified state.

use super::{UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition};
use crate::repeat_studio::{RepeatStudioAction, RepeatStudioConfig, RepeatStudioSnapshot};
use crate::timing_numbering::TimingNumbering;
use bayaan_models::{AudioSourceKind, BayaanResult, VerseKey};
use std::sync::Arc;

impl UnifiedAudioState {
    /// Returns an immutable snapshot of the Rust-owned Main/Queue Verse Repeat Studio.
    pub fn repeat_studio_snapshot(&self) -> RepeatStudioSnapshot {
        self.repeat_studio.snapshot()
    }

    /// Starts or reconfigures the Rust-owned Main/Queue Verse A-B Repeat Studio (`MAJOR-3`).
    ///
    /// - Sets coordinator repeat policy on `config.source` to `RepeatMode::AyahRange` with exact
    ///   infinite (`0 -> u32::MAX`) / finite (`N -> N - 1`) mapping.
    /// - When `seek_to_start` is `true` and timings resolved a start entry, emits `AudioEffect::SeekToMs`
    ///   and arms the 2,000 ms seek-settle window.
    pub fn start_repeat_studio(
        &mut self,
        config: RepeatStudioConfig,
        numbering: Option<Arc<TimingNumbering>>,
        seek_to_start: bool,
        now_ms: Option<u64>,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let target_source = if matches!(
            config.source,
            AudioSourceKind::Main | AudioSourceKind::Mushaf
        ) {
            config.source
        } else {
            AudioSourceKind::Main
        };
        let initial_seek_ms = self
            .repeat_studio
            .start(config, numbering, seek_to_start, now_ms);
        let snap = self.repeat_studio.snapshot();
        let mapped_remaining = if snap.range_repeat_count == 0 {
            u32::MAX
        } else {
            snap.range_repeat_count.saturating_sub(1)
        };
        let mut effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .set_verse_repeat_range(
                target_source,
                VerseKey {
                    surah: snap.surah,
                    ayah: snap.from_ayah,
                },
                VerseKey {
                    surah: snap.surah,
                    ayah: snap.to_ayah,
                },
                mapped_remaining,
            )?
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        if let Some(pos_ms) = initial_seek_ms {
            effects.extend(
                self.coordinator
                    .seek_source(target_source, pos_ms)
                    .into_iter()
                    .map(UnifiedAudioEffect::Coordinator),
            );
        }
        Ok(self.build_transition(effects))
    }

    /// Attaches or refreshes resolved [`TimingNumbering`] on an active Repeat Studio session.
    ///
    /// Leaves any pending deferred initial seek (`from_ayah > 1`, `MAJOR-4`) intact so the next
    /// `sync_position_ms_at` tick emits `SeekToMs`, or call [`Self::set_repeat_studio_timings_with_seek`]
    /// to emit the deferred initial seek immediately on timestamp arrival.
    pub fn set_repeat_studio_timings(
        &mut self,
        numbering: Arc<TimingNumbering>,
    ) -> RepeatStudioSnapshot {
        self.repeat_studio.attach_numbering(numbering);
        self.repeat_studio.snapshot()
    }

    /// Attaches or refreshes resolved [`TimingNumbering`] on an active Repeat Studio session and
    /// immediately emits `AudioEffect::SeekToMs` if a deferred initial seek (`from_ayah > 1` on an
    /// uncached surah, `MAJOR-4`) was pending.
    pub fn set_repeat_studio_timings_with_seek(
        &mut self,
        numbering: Arc<TimingNumbering>,
        now_ms: Option<u64>,
    ) -> UnifiedAudioTransition {
        let source = self.repeat_studio.source();
        match self
            .repeat_studio
            .attach_numbering_with_seek(numbering, now_ms)
        {
            RepeatStudioAction::SeekToMs { position_ms, .. } => {
                let effects: Vec<UnifiedAudioEffect> = self
                    .coordinator
                    .seek_source(source, position_ms)
                    .into_iter()
                    .map(UnifiedAudioEffect::Coordinator)
                    .collect();
                self.build_transition(effects)
            }
            RepeatStudioAction::None | RepeatStudioAction::CompleteAndPause => {
                self.build_snapshot(Vec::new(), Vec::new())
            }
        }
    }

    /// Stops the Rust-owned Main/Queue Verse A-B Repeat Studio and clears `RepeatMode::AyahRange`.
    pub fn stop_repeat_studio(&mut self) -> UnifiedAudioTransition {
        let source = self.repeat_studio.source();
        self.repeat_studio.stop();
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .clear_repeat_mode_if_ayah_range(source)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Whether the Repeat Studio is on and repeats what is in front. Stop, the repeat mode, seeks
    /// and skips go to the source in front: behind adhkar the verse range of the Quran player stays.
    pub(super) fn repeats_the_source_in_front(&self) -> bool {
        self.repeat_studio.is_active()
            && self
                .coordinator
                .active_source()
                .is_none_or(|source| source == self.repeat_studio.source())
    }

    /// Stops the Repeat Studio and takes its verse range off the queue it repeated, on behalf of
    /// a command that ends it and publishes its own state.
    pub(super) fn end_repeat_studio(&mut self) {
        if !self.repeat_studio.is_active() {
            return;
        }
        let source = self.repeat_studio.source();
        self.repeat_studio.stop();
        // The lock screen does not show the repeat mode.
        let _ = self.coordinator.clear_repeat_mode_if_ayah_range(source);
    }
}
