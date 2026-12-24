//! Play-All queue building, session restore and the pure playback session
//! reducer.

use bayaan_db::UserDb;
use bayaan_models::{BayaanResult, LocalTimeContext};

use super::*;

impl AdhkarEngine {
    /// Builds a Play-All audio queue for `super_id`, applying super-category audio overrides
    /// (e.g. `evening-adhkar` resolves all 13 `adhkar_evening_*.mp3` overrides + 6 variant rows).
    pub fn build_play_all_queue_for_super_category(
        &self,
        super_id: &str,
    ) -> Option<AdhkarPlayAllQueue> {
        let resolved = self.adhkar_for_super_category(super_id)?;
        let mut items = Vec::with_capacity(resolved.total_items as usize);
        for group in &resolved.category_groups {
            for dhikr in &group.adhkar {
                let index = items.len();
                items.push(dhikr_to_play_all_item(index, dhikr));
            }
        }
        let playable_count = items.iter().filter(|i| i.playable).count();
        let first_playable_index = items.iter().position(|i| i.playable);
        Some(AdhkarPlayAllQueue {
            list_id: resolved.super_category.id,
            list_title: resolved.super_category.title,
            list_arabic_title: Some(resolved.super_category.arabic_title),
            items,
            playable_count,
            first_playable_index,
        })
    }

    /// Builds a Play-All audio queue for the active Morning/Evening clock window at `time`.
    pub fn build_play_all_queue_for_time_window(
        &self,
        time: &LocalTimeContext,
    ) -> Option<AdhkarPlayAllQueue> {
        self.build_play_all_queue_for_super_category(
            Self::active_time_window(time).super_category_id(),
        )
    }

    /// Builds a Play-All audio queue for the Saved adhkar list from ordered `saved_dhikr_ids`.
    pub fn build_play_all_queue_for_saved(&self, saved_dhikr_ids: &[String]) -> AdhkarPlayAllQueue {
        let mut items = Vec::with_capacity(saved_dhikr_ids.len());
        for dhikr_id in saved_dhikr_ids {
            if let Some(entry) = self.dhikr(dhikr_id) {
                let index = items.len();
                items.push(dhikr_to_play_all_item(index, entry));
            }
        }
        let playable_count = items.iter().filter(|i| i.playable).count();
        let first_playable_index = items.iter().position(|i| i.playable);
        AdhkarPlayAllQueue {
            list_id: "saved".to_owned(),
            list_title: "Saved".to_owned(),
            list_arabic_title: None,
            items,
            playable_count,
            first_playable_index,
        }
    }

    /// Builds a Play-All audio queue for Saved adhkar directly from [`UserDb`] (newest first).
    pub fn build_play_all_queue_for_saved_db(
        &self,
        user_db: &UserDb,
    ) -> BayaanResult<AdhkarPlayAllQueue> {
        let ids: Vec<String> = user_db
            .list_favorite_adhkar()?
            .into_iter()
            .map(|fav| fav.dhikr_id)
            .collect();
        Ok(self.build_play_all_queue_for_saved(&ids))
    }

    /// Re-hydrates a persisted Adhkar playback session against the live catalog/saved list,
    /// discarding expired or empty sessions and those whose current dhikr is no longer in the list
    /// (`sessionPersistence.ts` `restoreNow`), preserving `position_sec`/`duration_sec`, and
    /// strictly coercing `status` to `Paused` (`home_adhkar_contract_reference.json:1082`).
    pub fn restore_session(
        &self,
        session: AdhkarSessionState,
        saved_ids: &[String],
        tz_offset_seconds: i32,
        now_ms: i64,
    ) -> Option<AdhkarSessionState> {
        if is_adhkar_session_expired(
            &session.list_id,
            session.last_active_at_ms,
            tz_offset_seconds,
            now_ms,
        ) {
            return None;
        }
        let fresh_queue = if session.list_id == "saved" {
            self.build_play_all_queue_for_saved(saved_ids)
        } else {
            self.build_play_all_queue_for_super_category(&session.list_id)?
        };
        if fresh_queue.items.is_empty() || fresh_queue.playable_count == 0 {
            return None;
        }
        let dhikr_id = &session.items.get(session.index)?.dhikr_id;
        let index = fresh_queue
            .items
            .iter()
            .position(|i| i.dhikr_id == *dhikr_id)?;
        let restored = AdhkarSessionState {
            list_id: fresh_queue.list_id,
            list_title: fresh_queue.list_title,
            items: fresh_queue.items,
            index,
            mode: session.mode,
            loop_single: session.loop_single,
            status: AdhkarPlaybackStatus::Paused,
            error: false,
            track_token: session.track_token.max(1),
            position_sec: session.position_sec.max(0.0),
            duration_sec: session.duration_sec,
            last_active_at_ms: session.last_active_at_ms,
        };
        reduce_adhkar_session(
            None,
            AdhkarSessionEvent::Restored {
                session: Some(restored),
            },
            now_ms,
        )
    }
}

// ── Play-All Session Reducer (`services/adhkar/playback/sessionReducer.ts`) ─

/// Computes the Play-All button presentation state for `list_id` (`sessionReducer.ts:111-118`).
pub fn play_all_button_state(
    session: Option<&AdhkarSessionState>,
    list_id: &str,
) -> PlayAllButtonState {
    let Some(s) = session else {
        return PlayAllButtonState::Idle;
    };
    if s.mode != AdhkarPlaybackMode::All || s.list_id != list_id {
        return PlayAllButtonState::Idle;
    }
    if s.status == AdhkarPlaybackStatus::Paused {
        PlayAllButtonState::Paused
    } else {
        PlayAllButtonState::Playing
    }
}

/// Pure Adhkar playback state reducer matching `services/adhkar/playback/sessionReducer.ts`.
pub fn reduce_adhkar_session(
    state: Option<AdhkarSessionState>,
    event: AdhkarSessionEvent,
    now_ms: i64,
) -> Option<AdhkarSessionState> {
    let prev_token = state.as_ref().map_or(0, |s| s.track_token);
    match event {
        AdhkarSessionEvent::PressCard {
            queue,
            index,
            loop_single,
        } => {
            let Some(target) = queue.items.get(index) else {
                return state;
            };
            if !target.playable {
                return state;
            }
            if let Some(s) = state {
                if s.list_id == queue.list_id
                    && s.current_item()
                        .is_some_and(|c| c.dhikr_id == target.dhikr_id)
                {
                    return toggle_session(s, now_ms);
                }
                if s.mode == AdhkarPlaybackMode::All && s.list_id == queue.list_id {
                    let updated = AdhkarSessionState {
                        items: queue.items,
                        ..s
                    };
                    return Some(move_session_to(updated, index, false, now_ms));
                }
            }
            Some(start_session(
                queue,
                index,
                AdhkarPlaybackMode::Single,
                prev_token,
                now_ms,
                loop_single,
            ))
        }
        AdhkarSessionEvent::PressPlayAll { queue } => {
            if state
                .as_ref()
                .is_some_and(|s| s.mode == AdhkarPlaybackMode::All && s.list_id == queue.list_id)
            {
                return state.and_then(|s| toggle_session(s, now_ms));
            }
            let Some(first) = queue.next_playable_index(0) else {
                return state;
            };
            Some(start_session(
                queue,
                first,
                AdhkarPlaybackMode::All,
                prev_token,
                now_ms,
                false,
            ))
        }
        AdhkarSessionEvent::SwipedTo { list_id, dhikr_id } => {
            let s = state?;
            if s.mode != AdhkarPlaybackMode::All || s.list_id != list_id {
                return Some(s);
            }
            let Some(index) = s.items.iter().position(|i| i.dhikr_id == dhikr_id) else {
                return Some(s);
            };
            if index == s.index {
                return Some(s);
            }
            let keep_paused = s.status == AdhkarPlaybackStatus::Paused;
            Some(move_session_to(s, index, keep_paused, now_ms))
        }
        AdhkarSessionEvent::TrackSkipped { list_id, dhikr_id } => {
            let s = state?;
            if s.mode != AdhkarPlaybackMode::All || s.list_id != list_id {
                return Some(s);
            }
            let Some(index) = s.items.iter().position(|i| i.dhikr_id == dhikr_id) else {
                return Some(s);
            };
            if index == s.index {
                return Some(s);
            }
            Some(move_session_to(s, index, false, now_ms))
        }
        AdhkarSessionEvent::TrackEnded { token } => {
            let s = state?;
            if token != s.track_token {
                return Some(s);
            }
            if s.mode == AdhkarPlaybackMode::Single {
                return None;
            }
            let next = next_playable_in_slice(&s.items, s.index.saturating_add(1))?;
            Some(move_session_to(s, next, false, now_ms))
        }
        AdhkarSessionEvent::Toggle => state.and_then(|s| toggle_session(s, now_ms)),
        AdhkarSessionEvent::Stop => None,
        AdhkarSessionEvent::ToggleLoop => state.map(|mut s| {
            if s.mode == AdhkarPlaybackMode::Single {
                s.loop_single = !s.loop_single;
                s.last_active_at_ms = now_ms;
            }
            s
        }),
        AdhkarSessionEvent::PlayStarted { token } => state.map(|mut s| {
            if token == s.track_token && s.status == AdhkarPlaybackStatus::Loading {
                s.status = AdhkarPlaybackStatus::Playing;
                s.error = false;
            }
            s
        }),
        AdhkarSessionEvent::PlayFailed { token } => state.map(|mut s| {
            if token == s.track_token {
                s.status = AdhkarPlaybackStatus::Paused;
                s.error = true;
            }
            s
        }),
        AdhkarSessionEvent::PlayerPaused => state.map(|mut s| {
            if s.status == AdhkarPlaybackStatus::Playing {
                s.status = AdhkarPlaybackStatus::Paused;
                s.last_active_at_ms = now_ms;
            }
            s
        }),
        AdhkarSessionEvent::PlayerResumed => state.and_then(|mut s| {
            if s.status != AdhkarPlaybackStatus::Paused {
                return Some(s);
            }
            if is_silent_all_row(&s) {
                return resume_on_silent_row(s, now_ms);
            }
            s.status = AdhkarPlaybackStatus::Playing;
            s.error = false;
            s.last_active_at_ms = now_ms;
            Some(s)
        }),
        AdhkarSessionEvent::OtherAudioStarted => state.map(|mut s| {
            if s.status != AdhkarPlaybackStatus::Paused {
                s.status = AdhkarPlaybackStatus::Paused;
                s.last_active_at_ms = now_ms;
            }
            s
        }),
        AdhkarSessionEvent::PositionSaved {
            position_sec,
            duration_sec,
        } => state.map(|mut s| {
            s.position_sec = position_sec;
            if let Some(dur) = duration_sec {
                s.duration_sec = Some(dur);
            }
            s
        }),
        AdhkarSessionEvent::Restored { session } => session.map(|mut s| {
            // Cold-start restored sessions MUST start Paused so UI never displays fake live playback
            // while AVPlayer/MediaPlayer is idle (`home_adhkar_contract_reference.json:1082`).
            s.status = AdhkarPlaybackStatus::Paused;
            s.error = false;
            s
        }),
    }
}

fn dhikr_to_play_all_item(index: usize, dhikr: &DhikrEntry) -> AdhkarPlayAllItem {
    let playable = dhikr
        .audio_file
        .as_deref()
        .is_some_and(has_bundled_adhkar_audio);
    AdhkarPlayAllItem {
        index,
        dhikr_id: dhikr.id.clone(),
        category_id: dhikr.category_id.clone(),
        audio_file: dhikr.audio_file.clone(),
        remote_url: dhikr.audio_url.clone(),
        playable,
        repeat_count: dhikr.repeat_count,
        preview: adhkar_preview_text(&dhikr.arabic),
    }
}

fn next_playable_in_slice(items: &[AdhkarPlayAllItem], from: usize) -> Option<usize> {
    items
        .iter()
        .enumerate()
        .skip(from)
        .find_map(|(i, item)| item.playable.then_some(i))
}

fn start_session(
    queue: AdhkarPlayAllQueue,
    index: usize,
    mode: AdhkarPlaybackMode,
    previous_token: u64,
    now_ms: i64,
    loop_single: bool,
) -> AdhkarSessionState {
    AdhkarSessionState {
        list_id: queue.list_id,
        list_title: queue.list_title,
        items: queue.items,
        index,
        mode,
        loop_single,
        status: AdhkarPlaybackStatus::Loading,
        error: false,
        track_token: previous_token.saturating_add(1),
        position_sec: 0.0,
        duration_sec: None,
        last_active_at_ms: now_ms,
    }
}

fn move_session_to(
    mut session: AdhkarSessionState,
    index: usize,
    keep_paused: bool,
    now_ms: i64,
) -> AdhkarSessionState {
    let playable = session.items.get(index).is_some_and(|i| i.playable);
    session.index = index;
    session.status = if !playable || keep_paused {
        AdhkarPlaybackStatus::Paused
    } else {
        AdhkarPlaybackStatus::Loading
    };
    session.error = false;
    session.track_token = session.track_token.saturating_add(1);
    session.position_sec = 0.0;
    session.duration_sec = None;
    session.last_active_at_ms = now_ms;
    session
}

fn is_silent_all_row(session: &AdhkarSessionState) -> bool {
    session.mode == AdhkarPlaybackMode::All
        && !session.items.get(session.index).is_some_and(|i| i.playable)
}

fn resume_on_silent_row(session: AdhkarSessionState, now_ms: i64) -> Option<AdhkarSessionState> {
    let next = next_playable_in_slice(&session.items, session.index)?;
    Some(move_session_to(session, next, false, now_ms))
}

fn toggle_session(mut session: AdhkarSessionState, now_ms: i64) -> Option<AdhkarSessionState> {
    if session.status == AdhkarPlaybackStatus::Paused {
        if is_silent_all_row(&session) {
            return resume_on_silent_row(session, now_ms);
        }
        session.status = AdhkarPlaybackStatus::Loading;
        session.error = false;
        session.last_active_at_ms = now_ms;
        Some(session)
    } else {
        session.status = AdhkarPlaybackStatus::Paused;
        session.last_active_at_ms = now_ms;
        Some(session)
    }
}
