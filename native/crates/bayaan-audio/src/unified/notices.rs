//! User-facing audio notices: rewayah fallback, untracked verses and playback failure.

use super::{UnifiedAudioState, UnifiedAudioTransition};
use crate::timing_numbering::{CanonicalRewayah, TimingNumberingMode, resolve_track_rewayah};
use bayaan_models::RewayahId;
use serde::{Deserialize, Serialize};

/// Toast visual preset matching `origin/develop` `utils/toastUtils.ts`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AudioNoticePreset {
    Done,
    Error,
    None,
}

/// Structured user-facing audio toast / notice kind emitted for Swift/Kotlin UI.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AudioNoticeKind {
    /// Track switched to a bundled rewayah (`"Now reading"` / `"Warsh"`).
    PlayingRewayahSwitch,
    /// Track declared a rewayah without bundled text data (`"Showing in Hafs"`).
    PlayingRewayahFallbackToHafs,
    /// Saved non-Hafs Mushaf rewayah failed to load at startup (`"Couldn't load {{rewayah}}"`).
    SavedRewayahFallback,
    /// Mushaf surah plays without verse highlighting/tracking (`"Verse tracking unavailable"`).
    MushafUntrackedSurah,
    /// Playback failure toast (`"Couldn't play this recitation"`).
    PlaybackFailure,
}

/// User-facing toast / notice emitted on discrete audio transitions (`usePlayingRewayahObserver`,
/// `rewayahFallbackNotice`, `PlaybackFailureNotice`, `MushafPlayerBar`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AudioNotice {
    pub kind: AudioNoticeKind,
    pub preset: AudioNoticePreset,
    pub title: String,
    pub message: Option<String>,
    pub rewayah: Option<RewayahId>,
    pub surah: Option<u16>,
    pub dedupe_key: String,
}

impl UnifiedAudioState {
    /// Registers a catalog `rewayat_id -> raw_name` mapping so Main tracks carrying numeric
    /// `rewayah_id`s (e.g. `"101"` for Hafs) resolve without triggering false fallback toasts.
    pub fn register_rewayat_name(
        &mut self,
        rewayat_id: impl Into<String>,
        raw_name: impl Into<String>,
    ) {
        let id = rewayat_id.into();
        let name = raw_name.into();
        if !id.trim().is_empty() && !name.trim().is_empty() {
            self.rewayat_names.insert(id, name);
        }
    }

    /// Emits a startup saved-rewayah fallback notice (`rewayahFallbackNotice.ts`) for Swift UI.
    pub fn report_saved_rewayah_fallback(
        &mut self,
        from_rewayah: RewayahId,
    ) -> UnifiedAudioTransition {
        let label = CanonicalRewayah::from_rewayah_id(from_rewayah).short_label_en();
        let notice = AudioNotice {
            kind: AudioNoticeKind::SavedRewayahFallback,
            preset: AudioNoticePreset::Error,
            title: format!("Couldn't load {label}"),
            message: Some("Showing Hafs instead.".to_owned()),
            rewayah: Some(from_rewayah),
            surah: None,
            dedupe_key: format!("saved-fallback|{}", from_rewayah.canonical_slug()),
        };
        self.build_transition_with_notices(Vec::new(), vec![notice])
    }

    // ── Mushaf Ayah-by-Ayah / Follow-Along Channel ───────────────────────────

    pub(super) fn observe_main_track_rewayah(&mut self, notices: &mut Vec<AudioNotice>) {
        let Some(track) = self.coordinator.main_queue().current_track() else {
            self.last_announced_rewayah_key = None;
            return;
        };
        let rewayat_name = track
            .rewayah_id
            .as_deref()
            .and_then(|id| self.rewayat_names.get(id).map(String::as_str));
        let resolved = resolve_track_rewayah(
            rewayat_name,
            track.rewayah_id.as_deref(),
            track.rewayah_id.is_some() && track.reciter_id.is_some(),
        );
        let key = resolved.dedupe_key();
        match &self.last_announced_rewayah_key {
            None => {
                // Suppress first observation (cold-start session restore noise guard).
                self.last_announced_rewayah_key = Some(key);
            }
            Some(prev) if prev == &key => {}
            Some(_) => {
                self.last_announced_rewayah_key = Some(key.clone());
                if resolved.is_fallback {
                    notices.push(AudioNotice {
                        kind: AudioNoticeKind::PlayingRewayahFallbackToHafs,
                        preset: AudioNoticePreset::Done,
                        title: "Showing in Hafs".to_owned(),
                        message: None,
                        rewayah: Some(RewayahId::Hafs),
                        surah: track.surah,
                        dedupe_key: key,
                    });
                } else {
                    notices.push(AudioNotice {
                        kind: AudioNoticeKind::PlayingRewayahSwitch,
                        preset: AudioNoticePreset::Done,
                        title: "Now reading".to_owned(),
                        message: Some(resolved.short_label),
                        rewayah: Some(resolved.rewayah),
                        surah: track.surah,
                        dedupe_key: key,
                    });
                }
            }
        }
    }

    pub(super) fn maybe_push_untracked_mushaf_notice(&self, notices: &mut Vec<AudioNotice>) {
        let snap = self.mushaf_player.snapshot();
        if snap.active
            && snap.has_timestamps
            && snap.numbering_mode == TimingNumberingMode::Disabled
        {
            let surah_name = bayaan_quran::surah(snap.current_surah)
                .map(|s| s.name.as_str())
                .unwrap_or("This surah");
            let message = if snap.ignored_start_verse_key.is_some() {
                format!(
                    "{surah_name} plays from the beginning without verse tracking for this reciter."
                )
            } else {
                format!("{surah_name} plays without verse highlighting for this reciter.")
            };
            notices.push(AudioNotice {
                kind: AudioNoticeKind::MushafUntrackedSurah,
                preset: AudioNoticePreset::None,
                title: "Verse tracking unavailable".to_owned(),
                message: Some(message),
                rewayah: None,
                surah: Some(snap.current_surah),
                dedupe_key: format!("untracked|{}|{}", snap.rewayat_id, snap.current_surah),
            });
        }
    }

    /// The notice for a surah entered with its timings already at hand. Timings that arrive
    /// later raise it themselves.
    pub(super) fn untracked_notices_on_entry(&self, prev_surah: u16) -> Vec<AudioNotice> {
        let mut notices = Vec::new();
        if self.mushaf_owns_channel() && self.mushaf_player.current_surah() != prev_surah {
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        }
        notices
    }
}

pub(super) fn playback_failure_notice(detail: &str) -> AudioNotice {
    AudioNotice {
        kind: AudioNoticeKind::PlaybackFailure,
        preset: AudioNoticePreset::Error,
        title: "Couldn't play this recitation".to_owned(),
        message: Some("Check your internet connection and try again.".to_owned()),
        rewayah: None,
        surah: None,
        dedupe_key: format!("playback-failure|{detail}"),
    }
}
