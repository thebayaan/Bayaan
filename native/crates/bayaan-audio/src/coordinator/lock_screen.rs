//! Lock-screen metadata, remote transport capabilities, artwork URLs and car mode.

use super::{AudioCoordinator, AudioEffect};
use bayaan_models::{AudioSourceKind, LockScreenMetadata, RepeatMode};
use serde::{Deserialize, Serialize};

/// Filters an artwork URL to only native-loadable schemes (`http://`, `https://`, `file://`),
/// matching `origin/develop` `LockScreenService.ts::LOADABLE_ARTWORK`.
///
/// Bare drawable names, `data:` URLs, and empty strings return `None` so native lock-screen
/// activation never fails on invalid artwork.
pub fn sanitize_loadable_artwork_url(url: Option<&str>) -> Option<String> {
    let raw = url?.trim();
    if raw.len() < 7 {
        return None;
    }
    let lower = raw.to_ascii_lowercase();
    if lower.starts_with("https://") || lower.starts_with("http://") || lower.starts_with("file://")
    {
        Some(raw.to_owned())
    } else {
        None
    }
}

/// Remote transport capabilities exposed to Android Media3 and iOS `MPRemoteCommandCenter`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct RemoteCapabilities {
    pub can_play: bool,
    pub can_pause: bool,
    pub can_next: bool,
    pub can_previous: bool,
    pub can_seek: bool,
    pub can_stop: bool,
}

impl AudioCoordinator {
    /// Returns whether CarPlay / car mode is currently active.
    pub const fn is_car_mode(&self) -> bool {
        self.car_mode
    }

    /// Enables or disables CarPlay mode (hides 10s skip controls & suppresses duplicate iOS
    /// Adhkar remote track controls when CarPlay owns `MPRemoteCommandCenter`).
    pub fn set_car_mode(&mut self, enabled: bool) -> Vec<AudioEffect> {
        if self.car_mode == enabled {
            return Vec::new();
        }
        self.car_mode = enabled;
        let mut effects = Vec::new();
        if self.active_source.is_some() {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Updates the CarPlay Now Playing ayah label appended to the Main player's artist field
    /// (`"{artist} · {label}"`, matching `LockScreenService.ts:279-293`).
    pub fn set_car_ayah_label(&mut self, label: Option<String>) -> Vec<AudioEffect> {
        let normalized = label.and_then(|l| {
            let t = l.trim();
            if t.is_empty() {
                None
            } else {
                Some(t.to_owned())
            }
        });
        if self.car_ayah_label == normalized {
            return Vec::new();
        }
        self.car_ayah_label = normalized;
        let mut effects = Vec::new();
        if self.car_mode && self.active_source == Some(AudioSourceKind::Main) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Computes the authoritative [`LockScreenMetadata`] for the active primary channel.
    ///
    /// Returns `None` when no primary channel owns the lock screen (even if `Ambient` is playing).
    pub fn lock_screen_metadata(&self) -> Option<LockScreenMetadata> {
        let source = self.active_source?;
        match source {
            AudioSourceKind::Main => {
                let track = self.main.queue.current_track()?;
                let caps = self.remote_capabilities();
                let artist = match (self.car_mode, self.car_ayah_label.as_deref()) {
                    (true, Some(label)) => format!("{} · {label}", track.artist),
                    _ => track.artist.clone(),
                };
                Some(LockScreenMetadata {
                    source: AudioSourceKind::Main,
                    title: track.title.clone(),
                    artist,
                    album: track.subtitle.clone(),
                    artwork_url: sanitize_loadable_artwork_url(track.artwork_url.as_deref()),
                    duration_ms: self.main.duration_ms,
                    position_ms: self.main.position_ms,
                    is_playing: self.main.is_actively_running(),
                    playback_rate: self.main.playback_rate,
                    can_skip_next: caps.can_next,
                    can_skip_previous: caps.can_previous,
                })
            }
            AudioSourceKind::Mushaf => {
                let track = self.mushaf.queue.current_track()?;
                let caps = self.remote_capabilities();
                Some(LockScreenMetadata {
                    source: AudioSourceKind::Mushaf,
                    title: track.title.clone(),
                    artist: track.artist.clone(),
                    album: track.subtitle.clone(),
                    artwork_url: sanitize_loadable_artwork_url(track.artwork_url.as_deref()),
                    duration_ms: self.mushaf.duration_ms,
                    position_ms: self.mushaf.position_ms,
                    is_playing: self.mushaf.is_actively_running(),
                    playback_rate: self.mushaf.playback_rate,
                    can_skip_next: caps.can_next,
                    can_skip_previous: caps.can_previous,
                })
            }
            AudioSourceKind::Adhkar => {
                let session = self.adhkar.session.as_ref()?;
                let track = session.current_track()?;
                let caps = self.remote_capabilities();
                // Exact `audio_contract_reference.json:666-668` (`LockScreenService.ts:120-154`) parity:
                // title = "${listTitle} · ${position}", album = session.listTitle.
                // The app may send the finished, localized title: a single dhikr is the only item
                // in this queue, so its place in the list ('4 of 23') is not known here.
                let app_title_prefix = format!("{} · ", session.category_title);
                let title = if session.category_title.trim().is_empty()
                    || track.title.starts_with(&app_title_prefix)
                {
                    track.title.clone()
                } else {
                    format!(
                        "{} · {} of {}",
                        session.category_title,
                        session.current_index + 1,
                        session.total_items
                    )
                };
                let artist = if !track.artist.trim().is_empty() {
                    track.artist.clone()
                } else if matches!(
                    session.category_id.as_str(),
                    "morning-adhkar" | "evening-adhkar" | "quranic-duas"
                ) {
                    "Mishary Rashid Alafasy".to_owned()
                } else {
                    "Bayaan".to_owned()
                };
                let album = session.category_title.clone();
                Some(LockScreenMetadata {
                    source: AudioSourceKind::Adhkar,
                    title,
                    artist,
                    album,
                    artwork_url: sanitize_loadable_artwork_url(track.artwork_url.as_deref()),
                    duration_ms: self.adhkar.duration_ms,
                    position_ms: self.adhkar.position_ms,
                    is_playing: self.adhkar.is_actively_running(),
                    playback_rate: self.adhkar.playback_rate,
                    can_skip_next: caps.can_next,
                    can_skip_previous: caps.can_previous,
                })
            }
            AudioSourceKind::Ambient => None,
        }
    }

    /// Computes deterministic OS remote transport capabilities for the active lock-screen owner.
    pub fn remote_capabilities(&self) -> RemoteCapabilities {
        match self.active_source {
            Some(AudioSourceKind::Main) => {
                let has_track = self.main.queue.current_track().is_some();
                let policy = self.main.repeat.policy();
                RemoteCapabilities {
                    can_play: has_track && !self.main.is_actively_running(),
                    can_pause: has_track && self.main.is_actively_running(),
                    can_next: self.main.queue.can_next(policy),
                    // Previous restarts the track when nothing comes before it.
                    can_previous: has_track,
                    can_seek: has_track && self.main.duration_ms > 0,
                    can_stop: has_track,
                }
            }
            Some(AudioSourceKind::Mushaf) => {
                let has_track = self.mushaf.queue.current_track().is_some();
                let policy = self.mushaf.repeat.policy();
                RemoteCapabilities {
                    can_play: has_track && !self.mushaf.is_actively_running(),
                    can_pause: has_track && self.mushaf.is_actively_running(),
                    can_next: self.mushaf.queue.can_next(policy),
                    can_previous: self.mushaf.queue.can_previous(policy)
                        || self.mushaf.position_ms > 0,
                    can_seek: has_track && self.mushaf.duration_ms > 0,
                    can_stop: has_track,
                }
            }
            Some(AudioSourceKind::Adhkar) => match &self.adhkar.session {
                Some(session) if session.total_items > 0 => {
                    let wrap_all =
                        self.adhkar.repeat_mode == RepeatMode::All && session.total_items > 1;
                    RemoteCapabilities {
                        can_play: !self.adhkar.is_actively_running(),
                        can_pause: self.adhkar.is_actively_running(),
                        can_next: (session.current_index + 1 < session.total_items) || wrap_all,
                        can_previous: (session.current_index > 0) || wrap_all,
                        can_seek: self.adhkar.duration_ms > 0,
                        can_stop: true,
                    }
                }
                _ => RemoteCapabilities::default(),
            },
            Some(AudioSourceKind::Ambient) | None => RemoteCapabilities::default(),
        }
    }

    pub(super) fn push_lock_screen_update(&self, effects: &mut Vec<AudioEffect>) {
        if let Some(metadata) = self.lock_screen_metadata() {
            effects.push(AudioEffect::UpdateLockScreen {
                metadata,
                capabilities: self.remote_capabilities(),
            });
        }
    }
}
