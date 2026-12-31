//! Deterministic audio queue, repeat controller, playback speed, and sleep timer.
//!
//! All operations are pure and deterministic (including seeded Fisher-Yates shuffle)
//! with zero platform I/O or global randomness.

use bayaan_models::{AudioTrack, BayaanError, BayaanResult, RepeatMode, VerseKey};
use serde::{Deserialize, Serialize};

/// Minimum allowed recitation playback speed multiplier (`0.25x`): verse playback in the Mushaf
/// offers it, and today's players take it (`store/mushafPlayerStore.ts`, `ExpoAudioService.ts`).
pub const MIN_PLAYBACK_SPEED: f32 = 0.25;
/// Maximum allowed recitation playback speed multiplier (`2.0x`).
pub const MAX_PLAYBACK_SPEED: f32 = 2.0;
/// Default normal playback speed multiplier (`1.0x`).
pub const DEFAULT_PLAYBACK_SPEED: f32 = 1.0;

/// Exact playback speed presets from `origin/develop` `constants/playback.ts` & `ListeningMenus.tsx`.
pub const PLAYBACK_SPEED_PRESETS: [f32; 7] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

/// Exact CarPlay playback speed cycle rates from `origin/develop` `CarNowPlaying.swift`.
pub const CARPLAY_PLAYBACK_SPEED_PRESETS: [f32; 4] = [0.75, 1.0, 1.25, 1.5];

/// Exact sleep timer preset lengths in minutes from `origin/develop` `constants/playback.ts`.
pub const SLEEP_TIMER_PRESET_MINUTES: [u32; 5] = [5, 15, 30, 45, 60];

/// Matching tolerance in minutes for highlighting the active preset in `SleepTimerMenu`.
pub const SLEEP_TIMER_OPTION_TOLERANCE_MINUTES: u32 = 2;

/// Selects which sleep timer preset chip/menu item should show a checkmark (`constants/playback.ts:9-16`).
pub fn selected_sleep_timer_option(
    remaining_minutes: Option<f64>,
    chosen_minutes: u32,
) -> Option<u32> {
    let compare = match remaining_minutes {
        Some(r) if r.is_finite() && r > 0.0 => r,
        _ => f64::from(chosen_minutes),
    };
    if compare <= 0.0 {
        return None;
    }
    SLEEP_TIMER_PRESET_MINUTES.iter().copied().find(|&m| {
        (compare - f64::from(m)).abs() <= f64::from(SLEEP_TIMER_OPTION_TOLERANCE_MINUTES)
    })
}

/// Cycles main-player repeat mode in exact `origin/develop` UI order: `Off -> All -> One -> Off`.
pub const fn next_repeat_mode(current: RepeatMode) -> RepeatMode {
    match current {
        RepeatMode::Off => RepeatMode::All,
        RepeatMode::All => RepeatMode::One,
        RepeatMode::One | RepeatMode::AyahRange => RepeatMode::Off,
    }
}

/// Outcome of removing one or more items from [`AudioQueue`] (`services/player/store/queueRemoval.ts`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum QueueRemovalOutcome {
    /// No indices were removed (e.g. out-of-range).
    NoChange,
    /// Queue became completely empty.
    Emptied,
    /// Active track survived (cursor shifted cleanly if earlier items were removed).
    CurrentUnchanged,
    /// Active track was removed; cursor moved to the next surviving track (or last surviving before it).
    NewCurrent {
        index: usize,
        track: Box<AudioTrack>,
    },
}

/// Clamps a playback speed to `0.25..=2.0`, falling back to `1.0` for non-finite values.
pub fn clamp_playback_speed(rate: f32) -> f32 {
    if !rate.is_finite() {
        return DEFAULT_PLAYBACK_SPEED;
    }
    rate.clamp(MIN_PLAYBACK_SPEED, MAX_PLAYBACK_SPEED)
}

/// Rich repeat policy driving track, queue, and Hifz verse A-B looping.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
pub enum RepeatPolicy {
    #[default]
    Off,
    SingleTrack,
    All,
    VerseRange {
        start: VerseKey,
        end: VerseKey,
        remaining_repeats: u32,
    },
}

impl RepeatPolicy {
    /// Converts into the UniFFI-exported [`RepeatMode`] enum.
    pub const fn as_repeat_mode(self) -> RepeatMode {
        match self {
            Self::Off => RepeatMode::Off,
            Self::SingleTrack => RepeatMode::One,
            Self::All => RepeatMode::All,
            Self::VerseRange { .. } => RepeatMode::AyahRange,
        }
    }
}

/// Action returned by [`RepeatController::on_track_finished`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RepeatDecision {
    /// Replay the current track from `0ms`.
    RepeatCurrent,
    /// Move to the specified 0-based queue index.
    AdvanceTo(usize),
    /// Jump back to the start verse of a Hifz `VerseRange`.
    RestartVerseRange { start: VerseKey },
    /// Repeat range finished its final pass; stop or leave range.
    RangeComplete,
    /// Reached end of queue with no repeat active.
    Stop,
}

/// Stateful controller managing queue and Hifz A-B verse-range repeat semantics.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct RepeatController {
    policy: RepeatPolicy,
}

impl RepeatController {
    /// Creates a new repeat controller with the given initial policy.
    pub fn new(policy: RepeatPolicy) -> BayaanResult<Self> {
        validate_repeat_policy(policy)?;
        Ok(Self { policy })
    }

    /// Returns the active [`RepeatPolicy`].
    pub const fn policy(&self) -> RepeatPolicy {
        self.policy
    }

    /// Returns the UniFFI [`RepeatMode`] projection of the active policy.
    pub const fn as_repeat_mode(&self) -> RepeatMode {
        self.policy.as_repeat_mode()
    }

    /// Sets a validated [`RepeatPolicy`].
    pub fn set_policy(&mut self, policy: RepeatPolicy) -> BayaanResult<()> {
        validate_repeat_policy(policy)?;
        self.policy = policy;
        Ok(())
    }

    /// Configures a Hifz A-B verse range (`start <= end`) with `remaining_repeats`
    /// additional passes after the active pass.
    pub fn set_verse_range(
        &mut self,
        start: VerseKey,
        end: VerseKey,
        remaining_repeats: u32,
    ) -> BayaanResult<()> {
        self.set_policy(RepeatPolicy::VerseRange {
            start,
            end,
            remaining_repeats,
        })
    }

    /// Updates policy from a coarse [`RepeatMode`] command.
    ///
    /// Preserves an existing `VerseRange` when `RepeatMode::AyahRange` is already active.
    pub fn set_from_mode(&mut self, mode: RepeatMode) {
        match mode {
            RepeatMode::Off => self.policy = RepeatPolicy::Off,
            RepeatMode::One => self.policy = RepeatPolicy::SingleTrack,
            RepeatMode::All => self.policy = RepeatPolicy::All,
            RepeatMode::AyahRange => {
                if !matches!(self.policy, RepeatPolicy::VerseRange { .. }) {
                    // Fallback when AyahRange mode is toggled without an explicit range yet.
                    self.policy = RepeatPolicy::SingleTrack;
                }
            }
        }
    }

    /// Computes the next playback decision when the track at `current_index` ends.
    pub fn on_track_finished(
        &mut self,
        current_index: usize,
        queue_len: usize,
        current_verse: Option<VerseKey>,
    ) -> RepeatDecision {
        if queue_len == 0 {
            return RepeatDecision::Stop;
        }
        match self.policy {
            RepeatPolicy::Off => {
                if current_index + 1 < queue_len {
                    RepeatDecision::AdvanceTo(current_index + 1)
                } else {
                    RepeatDecision::Stop
                }
            }
            RepeatPolicy::SingleTrack => RepeatDecision::RepeatCurrent,
            RepeatPolicy::All => RepeatDecision::AdvanceTo((current_index + 1) % queue_len),
            RepeatPolicy::VerseRange {
                start,
                end,
                remaining_repeats,
            } => match current_verse {
                Some(verse) if verse >= end => {
                    if remaining_repeats == u32::MAX {
                        RepeatDecision::RestartVerseRange { start }
                    } else if remaining_repeats > 0 {
                        self.policy = RepeatPolicy::VerseRange {
                            start,
                            end,
                            remaining_repeats: remaining_repeats - 1,
                        };
                        RepeatDecision::RestartVerseRange { start }
                    } else {
                        self.policy = RepeatPolicy::Off;
                        RepeatDecision::RangeComplete
                    }
                }
                _ => {
                    if current_index + 1 < queue_len {
                        RepeatDecision::AdvanceTo(current_index + 1)
                    } else {
                        RepeatDecision::Stop
                    }
                }
            },
        }
    }
}

fn validate_repeat_policy(policy: RepeatPolicy) -> BayaanResult<()> {
    if let RepeatPolicy::VerseRange { start, end, .. } = policy {
        start.validate()?;
        end.validate()?;
        if start > end {
            return Err(BayaanError::InvalidArgument {
                message: format!("verse repeat start {start} must be <= end {end}"),
            });
        }
    }
    Ok(())
}

/// Sleep timer policy for Quran & Adhkar playback.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum SleepTimer {
    /// Pause automatically once the currently playing surah/track completes.
    EndOfSurah,
    /// Pause automatically after `minutes` minutes have elapsed.
    Minutes(u32),
}

/// Immutable snapshot of an active sleep timer for native UI countdown badges.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct SleepTimerState {
    pub timer: SleepTimer,
    /// Remaining milliseconds for [`SleepTimer::Minutes`], or `None` for [`SleepTimer::EndOfSurah`].
    pub remaining_ms: Option<u64>,
}

/// Deterministic countdown controller for [`SleepTimer`].
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct SleepTimerController {
    state: Option<SleepTimerState>,
}

impl SleepTimerController {
    /// Creates an inactive sleep timer controller.
    pub const fn new() -> Self {
        Self { state: None }
    }

    /// Returns the active sleep timer snapshot, if any.
    pub const fn state(&self) -> Option<SleepTimerState> {
        self.state
    }

    /// Activates a sleep timer (`Minutes(0)` is rejected as invalid).
    pub fn set(&mut self, timer: SleepTimer) -> BayaanResult<()> {
        let remaining_ms = match timer {
            SleepTimer::EndOfSurah => None,
            SleepTimer::Minutes(0) => {
                return Err(BayaanError::InvalidArgument {
                    message: "sleep timer minutes must be >= 1".to_owned(),
                });
            }
            SleepTimer::Minutes(mins) => Some(u64::from(mins).saturating_mul(60_000)),
        };
        self.state = Some(SleepTimerState {
            timer,
            remaining_ms,
        });
        Ok(())
    }

    /// Cancels any active sleep timer.
    pub fn cancel(&mut self) {
        self.state = None;
    }

    /// Advances a `Minutes` countdown by `elapsed_ms`.
    ///
    /// Returns `true` and clears the timer when the countdown reaches zero.
    pub fn tick(&mut self, elapsed_ms: u64) -> bool {
        let Some(ref mut current) = self.state else {
            return false;
        };
        let Some(ref mut remaining) = current.remaining_ms else {
            return false;
        };
        *remaining = remaining.saturating_sub(elapsed_ms);
        if *remaining == 0 {
            self.state = None;
            true
        } else {
            false
        }
    }

    /// Notifies the timer that the current surah has completed.
    ///
    /// Returns `true` and clears the timer when [`SleepTimer::EndOfSurah`] was active.
    pub fn on_surah_ended(&mut self) -> bool {
        if matches!(
            self.state,
            Some(SleepTimerState {
                timer: SleepTimer::EndOfSurah,
                ..
            })
        ) {
            self.state = None;
            true
        } else {
            false
        }
    }
}

/// Ordered audio queue supporting enqueue, play-next, remove, reorder, and seeded shuffle.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct AudioQueue {
    tracks: Vec<AudioTrack>,
    current_index: usize,
    shuffled: bool,
    original_order: Option<Vec<AudioTrack>>,
}

impl AudioQueue {
    /// Creates an empty queue.
    pub const fn new() -> Self {
        Self {
            tracks: Vec::new(),
            current_index: 0,
            shuffled: false,
            original_order: None,
        }
    }

    /// Creates a queue populated with `tracks`, clamping `start_index` safely inside bounds.
    pub fn from_tracks(tracks: Vec<AudioTrack>, start_index: usize) -> Self {
        let current_index = if tracks.is_empty() {
            0
        } else {
            start_index.min(tracks.len() - 1)
        };
        Self {
            tracks,
            current_index,
            shuffled: false,
            original_order: None,
        }
    }

    /// Total number of tracks in the queue.
    pub fn len(&self) -> usize {
        self.tracks.len()
    }

    /// Whether the queue has no tracks.
    pub fn is_empty(&self) -> bool {
        self.tracks.is_empty()
    }

    /// Current 0-based track index (`0` when empty).
    pub const fn current_index(&self) -> usize {
        self.current_index
    }

    /// Whether the queue is currently in shuffled order.
    pub const fn is_shuffled(&self) -> bool {
        self.shuffled
    }

    /// Slice of queued tracks in playback order.
    pub fn tracks(&self) -> &[AudioTrack] {
        &self.tracks
    }

    /// Currently selected track, if the queue is non-empty.
    pub fn current_track(&self) -> Option<&AudioTrack> {
        self.tracks.get(self.current_index)
    }

    /// Appends a track to the end of the queue.
    pub fn enqueue(&mut self, track: AudioTrack) {
        if let Some(orig) = &mut self.original_order {
            orig.push(track.clone());
        }
        self.tracks.push(track);
    }

    /// Appends multiple tracks to the end of the queue in order.
    pub fn enqueue_many(&mut self, tracks: Vec<AudioTrack>) {
        for track in tracks {
            self.enqueue(track);
        }
    }

    /// Inserts `track` immediately after the currently active track (or at index `0` if empty).
    pub fn play_next(&mut self, track: AudioTrack) {
        if self.tracks.is_empty() {
            self.tracks.push(track.clone());
            self.current_index = 0;
            if let Some(orig) = &mut self.original_order {
                orig.push(track);
            }
            return;
        }
        let insert_idx = (self.current_index + 1).min(self.tracks.len());
        self.tracks.insert(insert_idx, track.clone());
        if let Some(orig) = &mut self.original_order {
            orig.push(track);
        }
    }

    /// Removes the track at `index`, preserving the active track cursor whenever possible.
    pub fn remove(&mut self, index: usize) -> Option<AudioTrack> {
        if index >= self.tracks.len() {
            return None;
        }
        let removed = self.tracks.remove(index);
        if let Some(orig) = &mut self.original_order
            && let Some(pos) = orig.iter().position(|t| t.id == removed.id)
        {
            orig.remove(pos);
        }

        if self.tracks.is_empty() {
            self.current_index = 0;
        } else if index < self.current_index {
            self.current_index -= 1;
        } else if self.current_index >= self.tracks.len() {
            self.current_index = self.tracks.len() - 1;
        }
        Some(removed)
    }

    /// Removes the track at `index` and reports whether the active track changed (`queueRemoval.ts`).
    pub fn remove_with_outcome(
        &mut self,
        index: usize,
    ) -> Option<(AudioTrack, QueueRemovalOutcome)> {
        if index >= self.tracks.len() {
            return None;
        }
        let removed_current = index == self.current_index;
        let removed = self.remove(index)?;
        let outcome = if self.tracks.is_empty() {
            QueueRemovalOutcome::Emptied
        } else if removed_current {
            match self.current_track().cloned() {
                Some(track) => QueueRemovalOutcome::NewCurrent {
                    index: self.current_index,
                    track: Box::new(track),
                },
                None => QueueRemovalOutcome::Emptied,
            }
        } else {
            QueueRemovalOutcome::CurrentUnchanged
        };
        Some((removed, outcome))
    }

    /// Removes multiple indices atomically (`services/player/store/queueRemoval.ts`).
    pub fn remove_indices(&mut self, indices: &[usize]) -> QueueRemovalOutcome {
        let mut valid: Vec<usize> = indices
            .iter()
            .copied()
            .filter(|&i| i < self.tracks.len())
            .collect();
        valid.sort_unstable();
        valid.dedup();
        if valid.is_empty() {
            return QueueRemovalOutcome::NoChange;
        }
        let current_removed = valid.binary_search(&self.current_index).is_ok();
        let removed_before = valid.iter().filter(|&&i| i < self.current_index).count();

        for &idx in valid.iter().rev() {
            let removed = self.tracks.remove(idx);
            if let Some(orig) = &mut self.original_order
                && let Some(pos) = orig.iter().position(|t| t.id == removed.id)
            {
                orig.remove(pos);
            }
        }

        if self.tracks.is_empty() {
            self.current_index = 0;
            self.shuffled = false;
            self.original_order = None;
            return QueueRemovalOutcome::Emptied;
        }

        if current_removed {
            let surviving = self.current_index.saturating_sub(removed_before);
            self.current_index = surviving.min(self.tracks.len() - 1);
            match self.current_track().cloned() {
                Some(track) => QueueRemovalOutcome::NewCurrent {
                    index: self.current_index,
                    track: Box::new(track),
                },
                None => QueueRemovalOutcome::Emptied,
            }
        } else {
            self.current_index = self.current_index.saturating_sub(removed_before);
            QueueRemovalOutcome::CurrentUnchanged
        }
    }

    /// Removes all tracks strictly after `current_index` ("Clear Up Next"), preserving
    /// `0..=current_index` and returning how many tracks were removed.
    pub fn clear_up_next(&mut self) -> usize {
        if self.tracks.is_empty() {
            return 0;
        }
        let keep_len = (self.current_index + 1).min(self.tracks.len());
        if keep_len >= self.tracks.len() {
            return 0;
        }
        let removed: Vec<AudioTrack> = self.tracks.drain(keep_len..).collect();
        if let Some(orig) = &mut self.original_order {
            for item in &removed {
                if let Some(pos) = orig.iter().position(|t| t.id == item.id) {
                    orig.remove(pos);
                }
            }
        }
        removed.len()
    }

    /// One-shot Fisher-Yates shuffle of `tracks[current_index + 1..]` leaving
    /// `tracks[0..=current_index]` untouched (`playerStore.ts::shuffleUpNext`).
    pub fn shuffle_up_next(&mut self, seed: u64) {
        let up_next_start = self.current_index.saturating_add(1);
        if up_next_start + 1 >= self.tracks.len() {
            return;
        }
        let mut rng = SplitMix64::new(seed);
        let tail = &mut self.tracks[up_next_start..];
        for i in (1..tail.len()).rev() {
            let j = (rng.next_u64() as usize) % (i + 1);
            tail.swap(i, j);
        }
    }

    /// Reorders the track at `from` to index `to`, keeping `current_index` pinned to the same track.
    pub fn reorder(&mut self, from: usize, to: usize) -> BayaanResult<()> {
        if from >= self.tracks.len() || to >= self.tracks.len() {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "reorder indices ({from}, {to}) out of bounds for queue length {}",
                    self.tracks.len()
                ),
            });
        }
        if from == to {
            return Ok(());
        }
        let item = self.tracks.remove(from);
        self.tracks.insert(to, item);

        if from == self.current_index {
            self.current_index = to;
        } else if from < self.current_index && to >= self.current_index {
            self.current_index -= 1;
        } else if from > self.current_index && to <= self.current_index {
            self.current_index += 1;
        }
        Ok(())
    }

    /// Shuffles upcoming tracks deterministically using a seeded SplitMix64 Fisher-Yates pass.
    ///
    /// The currently active track is pinned to index `0` so playback never jumps unexpectedly;
    /// the original order is preserved so [`Self::unshuffle`] restores it losslessly.
    pub fn shuffle(&mut self, seed: u64) {
        if self.tracks.len() <= 1 {
            self.shuffled = !self.tracks.is_empty();
            return;
        }

        if self.original_order.is_none() {
            self.original_order = Some(self.tracks.clone());
        }

        // Pin current track at index 0, shuffle tail [1..].
        if self.current_index != 0 && self.current_index < self.tracks.len() {
            self.tracks.swap(0, self.current_index);
        }
        self.current_index = 0;

        let mut rng = SplitMix64::new(seed);
        let tail = &mut self.tracks[1..];
        for i in (1..tail.len()).rev() {
            let j = (rng.next_u64() as usize) % (i + 1);
            tail.swap(i, j);
        }
        self.shuffled = true;
    }

    /// Restores the pre-shuffle track order while keeping the currently active track selected.
    pub fn unshuffle(&mut self) {
        let Some(orig) = self.original_order.take() else {
            self.shuffled = false;
            return;
        };
        let current_id = self.current_track().map(|t| t.id.clone());
        self.tracks = orig;
        self.current_index = current_id
            .and_then(|id| self.tracks.iter().position(|t| t.id == id))
            .unwrap_or(0);
        self.shuffled = false;
    }

    /// Returns true if a skip-next command has a valid target track.
    pub fn can_next(&self, policy: RepeatPolicy) -> bool {
        if self.tracks.is_empty() {
            return false;
        }
        match policy {
            // A lone track wraps to itself (`playerStore.ts::skipToNext`).
            RepeatPolicy::All => true,
            RepeatPolicy::Off | RepeatPolicy::SingleTrack | RepeatPolicy::VerseRange { .. } => {
                self.current_index + 1 < self.tracks.len()
            }
        }
    }

    /// Returns true if a skip-previous command has a previous track in the queue.
    pub fn can_previous(&self, policy: RepeatPolicy) -> bool {
        if self.tracks.is_empty() {
            return false;
        }
        match policy {
            RepeatPolicy::All => self.tracks.len() > 1,
            RepeatPolicy::Off | RepeatPolicy::SingleTrack | RepeatPolicy::VerseRange { .. } => {
                self.current_index > 0
            }
        }
    }

    /// Moves cursor to the next track (wrapping around if `RepeatPolicy::All`).
    pub fn skip_next(&mut self, policy: RepeatPolicy) -> Option<&AudioTrack> {
        if self.tracks.is_empty() {
            return None;
        }
        if self.current_index + 1 < self.tracks.len() {
            self.current_index += 1;
            self.tracks.get(self.current_index)
        } else if matches!(policy, RepeatPolicy::All) {
            self.current_index = 0;
            self.tracks.first()
        } else {
            None
        }
    }

    /// Moves cursor to the previous track (wrapping to end if `RepeatPolicy::All`).
    pub fn skip_previous(&mut self, policy: RepeatPolicy) -> Option<&AudioTrack> {
        if self.tracks.is_empty() {
            return None;
        }
        if self.current_index > 0 {
            self.current_index -= 1;
            self.tracks.get(self.current_index)
        } else if matches!(policy, RepeatPolicy::All) && self.tracks.len() > 1 {
            self.current_index = self.tracks.len() - 1;
            self.tracks.get(self.current_index)
        } else {
            None
        }
    }

    /// Moves cursor directly to `index`.
    pub fn jump_to(&mut self, index: usize) -> BayaanResult<&AudioTrack> {
        if index >= self.tracks.len() {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "queue index {index} out of bounds for length {}",
                    self.tracks.len()
                ),
            });
        }
        self.current_index = index;
        self.tracks.get(index).ok_or_else(|| BayaanError::NotFound {
            entity: "queue track".to_owned(),
            key: index.to_string(),
        })
    }

    /// Finds the first track in the queue tagged with `verse` (`surah` + `ayah`).
    pub fn find_verse_index(&self, verse: VerseKey) -> Option<usize> {
        self.tracks
            .iter()
            .position(|t| t.surah == Some(verse.surah) && t.ayah == Some(verse.ayah))
    }

    /// Returns the `VerseKey` of the currently active track when both `surah` and `ayah` are present.
    pub fn current_verse_key(&self) -> Option<VerseKey> {
        let track = self.current_track()?;
        let (surah, ayah) = (track.surah?, track.ayah?);
        VerseKey::new(surah, ayah).ok()
    }

    /// Clears all tracks and resets state.
    pub fn clear(&mut self) {
        self.tracks.clear();
        self.current_index = 0;
        self.shuffled = false;
        self.original_order = None;
    }
}

/// Deterministic 64-bit SplitMix64 PRNG (zero external dependencies).
struct SplitMix64 {
    state: u64,
}

impl SplitMix64 {
    const fn new(seed: u64) -> Self {
        Self { state: seed }
    }

    fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use bayaan_models::AudioSourceKind;

    fn track(id: &str, surah: Option<u16>, ayah: Option<u16>) -> AudioTrack {
        AudioTrack {
            id: id.to_owned(),
            source: AudioSourceKind::Main,
            title: format!("Track {id}"),
            subtitle: "Al-Quran".to_owned(),
            artist: "Al-Husary".to_owned(),
            url: format!("https://cdn.example/{id}.mp3"),
            local_path: None,
            artwork_url: None,
            duration_ms: Some(30_000),
            surah,
            ayah,
            reciter_id: Some("husary".to_owned()),
            rewayah_id: Some("hafs".to_owned()),
        }
    }

    #[test]
    fn playback_speed_clamps_to_half_through_double() {
        assert_eq!(clamp_playback_speed(0.1), 0.25);
        assert_eq!(clamp_playback_speed(0.25), 0.25);
        assert_eq!(clamp_playback_speed(0.5), 0.5);
        assert_eq!(clamp_playback_speed(1.25), 1.25);
        assert_eq!(clamp_playback_speed(2.0), 2.0);
        assert_eq!(clamp_playback_speed(4.0), 2.0);
        assert_eq!(clamp_playback_speed(f32::NAN), 1.0);
        assert_eq!(clamp_playback_speed(f32::INFINITY), 1.0);
    }

    #[test]
    fn queue_enqueue_play_next_remove_and_reorder_preserve_active_track() {
        let mut q = AudioQueue::from_tracks(
            vec![
                track("s1", Some(1), None),
                track("s2", Some(2), None),
                track("s3", Some(3), None),
            ],
            1,
        );
        assert_eq!(q.current_track().expect("cur").id, "s2");

        q.enqueue(track("s4", Some(4), None));
        assert_eq!(q.len(), 4);
        assert_eq!(q.tracks()[3].id, "s4");

        // play_next inserts right after current ("s2" at index 1 -> index 2).
        q.play_next(track("s_next", Some(36), None));
        let ids: Vec<&str> = q.tracks().iter().map(|t| t.id.as_str()).collect();
        assert_eq!(ids, vec!["s1", "s2", "s_next", "s3", "s4"]);
        assert_eq!(q.current_index(), 1);

        // Removing an earlier item shifts current_index down to stay on "s2".
        let removed = q.remove(0).expect("remove s1");
        assert_eq!(removed.id, "s1");
        assert_eq!(q.current_index(), 0);
        assert_eq!(q.current_track().expect("still s2").id, "s2");

        // Reordering current track from 0 -> 2 updates current_index to 2.
        q.reorder(0, 2).expect("reorder current");
        assert_eq!(q.current_index(), 2);
        assert_eq!(q.current_track().expect("still s2").id, "s2");

        // Reordering an item from after current (3) to before current (0) increments current_index.
        q.reorder(3, 0).expect("reorder across current");
        assert_eq!(q.current_index(), 3);
        assert_eq!(q.current_track().expect("still s2").id, "s2");

        assert!(q.reorder(0, 99).is_err());
    }

    #[test]
    fn queue_shuffle_is_deterministic_pins_current_and_unshuffles_cleanly() {
        let base: Vec<AudioTrack> = (1..=8)
            .map(|i| track(&format!("t{i}"), Some(i), None))
            .collect();

        let mut q1 = AudioQueue::from_tracks(base.clone(), 2); // current = t3
        let mut q2 = AudioQueue::from_tracks(base, 2);

        q1.shuffle(0xBEEF_CAFE);
        q2.shuffle(0xBEEF_CAFE);

        assert!(q1.is_shuffled());
        assert_eq!(q1.current_index(), 0);
        assert_eq!(q1.current_track().expect("pinned").id, "t3");
        assert_eq!(q1.tracks(), q2.tracks());

        // Different seed produces different permutation.
        let mut q3 = AudioQueue::from_tracks(q1.original_order.clone().expect("orig"), 2);
        q3.shuffle(42);
        assert_ne!(q1.tracks(), q3.tracks());

        // Unshuffle restores original order while keeping current track selected.
        q1.unshuffle();
        assert!(!q1.is_shuffled());
        assert_eq!(q1.current_index(), 2);
        assert_eq!(q1.current_track().expect("restored").id, "t3");
    }

    #[test]
    fn repeat_controller_handles_off_single_all_and_verse_range_countdown() {
        let mut rc = RepeatController::default();
        assert_eq!(
            rc.on_track_finished(0, 3, None),
            RepeatDecision::AdvanceTo(1)
        );
        assert_eq!(rc.on_track_finished(2, 3, None), RepeatDecision::Stop);

        rc.set_policy(RepeatPolicy::SingleTrack).expect("single");
        assert_eq!(
            rc.on_track_finished(1, 3, None),
            RepeatDecision::RepeatCurrent
        );

        rc.set_policy(RepeatPolicy::All).expect("all");
        assert_eq!(
            rc.on_track_finished(2, 3, None),
            RepeatDecision::AdvanceTo(0)
        );

        // Verse A-B repeat: 2:1..=2:3 with 2 repeats remaining.
        let start = VerseKey { surah: 2, ayah: 1 };
        let mid = VerseKey { surah: 2, ayah: 2 };
        let end = VerseKey { surah: 2, ayah: 3 };
        assert!(rc.set_verse_range(end, start, 2).is_err());

        rc.set_verse_range(start, end, 2).expect("valid range");
        assert_eq!(rc.as_repeat_mode(), RepeatMode::AyahRange);

        // Mid-range verse advances linearly.
        assert_eq!(
            rc.on_track_finished(1, 5, Some(mid)),
            RepeatDecision::AdvanceTo(2)
        );
        // Reaching end (pass 1 -> repeat 1): decrements remaining_repeats 2 -> 1.
        assert_eq!(
            rc.on_track_finished(2, 5, Some(end)),
            RepeatDecision::RestartVerseRange { start }
        );
        // Reaching end (pass 2 -> repeat 2): decrements remaining_repeats 1 -> 0.
        assert_eq!(
            rc.on_track_finished(2, 5, Some(end)),
            RepeatDecision::RestartVerseRange { start }
        );
        // Final pass finishes cleanly and resets policy to Off.
        assert_eq!(
            rc.on_track_finished(2, 5, Some(end)),
            RepeatDecision::RangeComplete
        );
        assert_eq!(rc.policy(), RepeatPolicy::Off);
    }

    #[test]
    fn sleep_timer_handles_minutes_countdown_and_end_of_surah() {
        let mut timer = SleepTimerController::new();
        assert!(timer.set(SleepTimer::Minutes(0)).is_err());

        timer.set(SleepTimer::Minutes(2)).expect("2 min");
        assert_eq!(timer.state().expect("active").remaining_ms, Some(120_000));
        assert!(!timer.tick(60_000));
        assert_eq!(
            timer.state().expect("1 min left").remaining_ms,
            Some(60_000)
        );
        assert!(!timer.on_surah_ended());
        assert!(timer.tick(60_000));
        assert!(timer.state().is_none());

        timer.set(SleepTimer::EndOfSurah).expect("end of surah");
        assert!(!timer.tick(10_000));
        assert!(timer.on_surah_ended());
        assert!(timer.state().is_none());
    }
}
