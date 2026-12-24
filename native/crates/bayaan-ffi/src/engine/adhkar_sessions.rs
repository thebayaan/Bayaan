//! Adhkar text, audio, play-all queues and playback sessions.

use bayaan_content::widget_car_planner::{
    reduce_widget_adhkar_session, resolve_widget_adhkar_session,
};
use bayaan_content::{
    AdhkarEngine, adhkar_card_label, adhkar_copy_text, adhkar_period_spec, adhkar_preview_text,
    adhkar_translation_copy_text, all_adhkar_illustration_sets, dhikr_count_key,
    illustration_set_for_super_category, is_adhkar_session_expired, join_quran_span_text,
    next_adhkar_window_boundary_ms, parse_adhkar_arabic_segments, play_all_button_state,
    reduce_adhkar_session, segment_adhkar_translation, shorten_category_title,
    widget_adhkar_period,
};
use bayaan_models::{AdhkarTimeWindow, BayaanError, RewayahId, VerseKey};

use crate::content_types::{FfiAdhkarSuperCategory, FfiDhikrEntry, FfiSuperCategorySection};
use crate::engine::{BayaanEngine, read_lock, read_verse_words_with_script_fallback, write_lock};
use crate::types::{
    FfiAdhkarArabicSegment, FfiAdhkarAudioAudit, FfiAdhkarIllustrationSet, FfiAdhkarPeriodSpec,
    FfiAdhkarPlayAllQueue, FfiAdhkarPlaybackSession, FfiAdhkarQuranPassages, FfiAdhkarQuranSpan,
    FfiAdhkarSessionEvent, FfiAdhkarTextRange, FfiAdhkarTranslationSegment, FfiLocalTimeContext,
    FfiPlayAllButtonState, FfiResolvedAdhkarAudio, FfiResolvedAdhkarQuranPassages,
    FfiWidgetAdhkarPeriodKind, FfiWidgetAdhkarSessionAction, FfiWidgetAdhkarSessionState,
    FfiWidgetAdhkarSessionStep,
};

use super::surah_lists::clamp_u32;

#[uniffi::export]
impl BayaanEngine {
    /// Verifies `adhkar.json` against the pinned v9 SHA-256 fingerprint and loads it.
    pub fn load_adhkar_json_verified_v9(&self, json: String) -> Result<u32, BayaanError> {
        let engine = AdhkarEngine::from_json_str_verified_v9(&json)?;
        let count = clamp_u32(engine.all_adhkar().len());
        *write_lock(&self.adhkar, "adhkar")? = Some(engine);
        Ok(count)
    }

    /// Returns `true` if the loaded `adhkar.json` matches the pinned v9 SHA-256 fingerprint.
    pub fn adhkar_is_verified_v9(&self) -> Result<bool, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        Ok(guard.as_ref().is_some_and(AdhkarEngine::is_verified_v9))
    }

    /// Returns row-interleaved bento super-categories for `section` (`Main` or `Other`).
    pub fn adhkar_bento_interleaved(
        &self,
        section: FfiSuperCategorySection,
    ) -> Result<Vec<FfiAdhkarSuperCategory>, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        let sec = match section {
            FfiSuperCategorySection::Main => bayaan_content::SuperCategorySection::Main,
            FfiSuperCategorySection::Other => bayaan_content::SuperCategorySection::Other,
        };
        Ok(engine
            .bento_interleaved(sec)
            .into_iter()
            .cloned()
            .map(Into::into)
            .collect())
    }

    /// Returns dark & light bundled illustration keys/paths for `super_id`.
    pub fn adhkar_illustration_for_super_category(
        &self,
        super_id: String,
    ) -> Option<FfiAdhkarIllustrationSet> {
        illustration_set_for_super_category(&super_id).map(Into::into)
    }

    /// Lists all 29 super-category dark/light illustration sets (58 bundled illustrations total).
    pub fn adhkar_all_illustrations(&self) -> Vec<FfiAdhkarIllustrationSet> {
        all_adhkar_illustration_sets()
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Resolves detailed audio metadata for `dhikr_id` including override & bundled flags.
    pub fn resolve_adhkar_audio_detailed(
        &self,
        super_id: Option<String>,
        dhikr_id: String,
    ) -> Result<Option<FfiResolvedAdhkarAudio>, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        Ok(engine
            .resolve_audio_detailed(&dhikr_id, super_id.as_deref())
            .map(Into::into))
    }

    /// Audits all 425 bundled Adhkar MP3s (406 regular + 19 evening) against the loaded catalog.
    pub fn audit_adhkar_bundled_audio(&self) -> Result<FfiAdhkarAudioAudit, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        Ok(engine.audit_bundled_audio().into())
    }

    /// Resolves Digital Khatt Quran passage byte ranges & verse spans for `dhikr_id` (55 mapped rows).
    pub fn adhkar_quran_passages_for_dhikr(
        &self,
        dhikr_id: String,
    ) -> Result<Option<FfiAdhkarQuranPassages>, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        Ok(engine.quran_passages_for_dhikr(&dhikr_id).map(Into::into))
    }

    /// Resolves all Quran passages for `dhikr_id` AND materializes each span's exact Hafs Digital
    /// Khatt Mushaf Arabic words (including whole-ayah `U+06DD` end rosettes and partial word
    /// ranges, matching `utils/adhkarQuran.ts::joinSpanText`).
    pub fn adhkar_resolved_quran_passages(
        &self,
        dhikr_id: String,
    ) -> Result<Option<FfiResolvedAdhkarQuranPassages>, BayaanError> {
        self.ensure_adhkar()?;
        // Acyclic lock order: read passages from `adhkar` and DROP `adhkar` before touching `mushaf`.
        let passages = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "adhkar.json".to_owned(),
            })?;
            engine.quran_passages_for_dhikr(&dhikr_id)
        };
        let Some(passages) = passages else {
            return Ok(None);
        };

        let _ = self.ensure_mushaf();
        let resolved_texts = {
            let guard = read_lock(&self.mushaf, "mushaf")?;
            if let Some(mushaf) = guard.as_ref() {
                passages
                    .spans
                    .iter()
                    .map(|span| resolve_hafs_span_text(mushaf, span))
                    .collect()
            } else {
                vec![String::new(); passages.spans.len()]
            }
        };

        Ok(Some(FfiResolvedAdhkarQuranPassages {
            dhikr_id: passages.dhikr_id,
            ranges: passages.ranges.into_iter().map(Into::into).collect(),
            spans: passages.spans.into_iter().map(Into::into).collect(),
            resolved_texts,
        }))
    }

    /// Resolves a single [`FfiAdhkarQuranSpan`] into its Hafs Digital Khatt Arabic words
    /// (`utils/adhkarQuran.ts::joinSpanText`). Returns `""` if Mushaf DB is unavailable.
    pub fn adhkar_join_quran_span_text(
        &self,
        span: FfiAdhkarQuranSpan,
    ) -> Result<String, BayaanError> {
        let core_span: bayaan_content::AdhkarQuranSpan = span.into();
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        Ok(guard.as_ref().map_or_else(String::new, |mushaf| {
            resolve_hafs_span_text(mushaf, &core_span)
        }))
    }

    /// Looks up multiple dhikr items by ID in a single FFI round-trip (preserving requested order).
    pub fn get_adhkar_by_ids(&self, ids: Vec<String>) -> Result<Vec<FfiDhikrEntry>, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        let refs: Vec<&str> = ids.iter().map(String::as_str).collect();
        Ok(engine
            .adhkar_by_ids(&refs)
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Shortens verbose Hisnul Muslim category titles into crisp 1–3 word labels
    /// (`utils/adhkarUtils.ts::shortenCategoryTitle`).
    pub fn adhkar_shorten_category_title(&self, title: String) -> String {
        shorten_category_title(&title)
    }

    /// Computes the canonical Tasbih count key for `(dhikr_id, super_category_id)`
    /// (`services/adhkar/dhikrCountKey.ts`).
    pub fn adhkar_count_key(
        &self,
        dhikr_id: String,
        super_category_id: Option<String>,
    ) -> Result<String, BayaanError> {
        let _ = self.ensure_adhkar();
        let guard = read_lock(&self.adhkar, "adhkar")?;
        if let Some(engine) = guard.as_ref() {
            Ok(engine.count_key_for(&dhikr_id, super_category_id.as_deref()))
        } else {
            let scoped = super_category_id
                .as_deref()
                .filter(|sid| matches!(*sid, "morning-adhkar" | "evening-adhkar"));
            Ok(dhikr_count_key(&dhikr_id, scoped))
        }
    }

    /// Re-hydrates a persisted Adhkar playback session against live catalog/saved items,
    /// discarding expired/empty sessions and strictly coercing `status` to `Paused`.
    pub fn adhkar_restore_session(
        &self,
        session: FfiAdhkarPlaybackSession,
        tz_offset_seconds: i32,
        now_ms: i64,
    ) -> Result<Option<FfiAdhkarPlaybackSession>, BayaanError> {
        let saved_ids: Vec<String> = if session.list_id == "saved" {
            self.user_db
                .list_favorite_adhkar()?
                .into_iter()
                .map(|fav| fav.dhikr_id)
                .collect()
        } else {
            Vec::new()
        };
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        Ok(engine
            .restore_session(session.into(), &saved_ids, tz_offset_seconds, now_ms)
            .map(Into::into))
    }

    /// Parses Hisn al-Muslim English translation into ordered `Dhikr` / `Narration` / `Reference`
    /// segments (`utils/adhkarText.ts::segmentAdhkarTranslation`).
    pub fn adhkar_segment_translation(
        &self,
        translation: String,
    ) -> Vec<FfiAdhkarTranslationSegment> {
        segment_adhkar_translation(&translation)
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Returns cleaned English translation text for copy and share
    /// (`utils/adhkarText.ts::adhkarTranslationCopyText`).
    pub fn adhkar_translation_copy_text(&self, translation: String) -> String {
        adhkar_translation_copy_text(&translation)
    }

    /// Returns the combined screen reader label for an Adhkar list card
    /// (`utils/adhkarText.ts::adhkarCardLabel`).
    pub fn adhkar_card_label(&self, arabic: String, translation: Option<String>) -> String {
        adhkar_card_label(&arabic, translation.as_deref())
    }

    /// Parses Hisn al-Muslim Arabic markers into styled `Dhikr` / `Narration` / `Addition` segments.
    pub fn adhkar_parse_arabic_segments(
        &self,
        arabic: String,
        quran_ranges: Vec<FfiAdhkarTextRange>,
    ) -> Vec<FfiAdhkarArabicSegment> {
        let ranges: Vec<bayaan_content::AdhkarTextRange> =
            quran_ranges.into_iter().map(Into::into).collect();
        parse_adhkar_arabic_segments(&arabic, &ranges)
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Returns cleaned copyable Arabic dhikr text (`adhkar_copy_text`).
    pub fn adhkar_copy_text(&self, arabic: String) -> String {
        adhkar_copy_text(&arabic)
    }

    /// Returns concise Arabic preview text for Adhkar Play-All / cards (`adhkar_preview_text`).
    pub fn adhkar_preview_text(&self, arabic: String) -> String {
        adhkar_preview_text(&arabic)
    }

    /// Builds a Play-All audio queue for `super_id` with evening audio overrides already applied.
    pub fn adhkar_build_play_all_queue_for_super_category(
        &self,
        super_id: String,
    ) -> Result<FfiAdhkarPlayAllQueue, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        engine
            .build_play_all_queue_for_super_category(&super_id)
            .map(Into::into)
            .ok_or_else(|| BayaanError::NotFound {
                entity: "adhkar_super_category".to_owned(),
                key: super_id,
            })
    }

    /// Builds a Play-All audio queue for the active Morning/Evening clock window at `time`.
    pub fn adhkar_build_play_all_queue_for_time_window(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<FfiAdhkarPlayAllQueue, BayaanError> {
        let model = time.to_model()?;
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        engine
            .build_play_all_queue_for_time_window(&model)
            .map(Into::into)
            .ok_or_else(|| BayaanError::NotFound {
                entity: "adhkar_time_window".to_owned(),
                key: AdhkarEngine::active_time_window(&model)
                    .super_category_id()
                    .to_owned(),
            })
    }

    /// Builds a Play-All audio queue from the user's Saved Adhkar in `UserDb`.
    pub fn adhkar_build_play_all_queue_for_saved(
        &self,
    ) -> Result<FfiAdhkarPlayAllQueue, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        engine
            .build_play_all_queue_for_saved_db(&self.user_db)
            .map(Into::into)
    }

    /// Returns the widget Adhkar period (`Morning` / `Evening`) for `time`.
    pub fn adhkar_widget_period(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<AdhkarTimeWindow, BayaanError> {
        let model = time.to_model()?;
        Ok(widget_adhkar_period(&model))
    }

    /// Returns the featured period specification for `period` (`Morning` / `Evening`).
    pub fn adhkar_period_spec(&self, period: AdhkarTimeWindow) -> FfiAdhkarPeriodSpec {
        adhkar_period_spec(period).into()
    }

    /// Computes the next Morning/Evening Adhkar window transition boundary in Unix ms.
    pub fn adhkar_next_window_boundary_ms(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<i64, BayaanError> {
        let model = time.to_model()?;
        Ok(next_adhkar_window_boundary_ms(&model))
    }

    /// Returns `true` when an Adhkar playback session has expired (`04:00`/`15:00` local window
    /// boundary for morning/evening lists, or 24 hours for all other lists).
    pub fn adhkar_is_session_expired(
        &self,
        list_id: String,
        last_active_at_ms: i64,
        tz_offset_seconds: i32,
        now_ms: i64,
    ) -> bool {
        is_adhkar_session_expired(&list_id, last_active_at_ms, tz_offset_seconds, now_ms)
    }

    /// Computes Play-All button presentation state (`Idle` / `Playing` / `Paused`) for `list_id`.
    pub fn adhkar_play_all_button_state(
        &self,
        session: Option<FfiAdhkarPlaybackSession>,
        list_id: String,
    ) -> FfiPlayAllButtonState {
        let core_state = session.map(Into::into);
        play_all_button_state(core_state.as_ref(), &list_id).into()
    }

    /// Pure state transition reducer for Adhkar Play-All / card playback sessions.
    pub fn adhkar_reduce_session(
        &self,
        state: Option<FfiAdhkarPlaybackSession>,
        event: FfiAdhkarSessionEvent,
        now_ms: i64,
    ) -> Option<FfiAdhkarPlaybackSession> {
        reduce_adhkar_session(state.map(Into::into), event.into(), now_ms).map(Into::into)
    }

    /// Applies one interactive button action (`Next`, `Prev`, `Count`, `Restart`) to `AdhkarWidget`.
    pub fn widget_adhkar_session_reduce(
        &self,
        current: Option<FfiWidgetAdhkarSessionState>,
        action: FfiWidgetAdhkarSessionAction,
        period: FfiWidgetAdhkarPeriodKind,
        session_day: String,
        item_targets: Vec<u32>,
        now_ms: i64,
    ) -> FfiWidgetAdhkarSessionStep {
        let domain_period: bayaan_content::widget_car_planner::WidgetAdhkarPeriodKind =
            period.into();
        let domain_current = current.map(Into::into);
        let resolved = resolve_widget_adhkar_session(
            domain_current.as_ref(),
            domain_period,
            &session_day,
            &item_targets,
        );
        let (next_state, completion) = reduce_widget_adhkar_session(
            &resolved,
            action.into(),
            &item_targets,
            domain_period.super_id(),
            now_ms,
        );
        FfiWidgetAdhkarSessionStep {
            state: next_state.into(),
            completion: completion.map(Into::into),
        }
    }
}

fn resolve_hafs_span_text(
    mushaf: &bayaan_mushaf::MushafEngine,
    span: &bayaan_content::AdhkarQuranSpan,
) -> String {
    join_quran_span_text(span, |verse_key_str| {
        let Ok(vk) = VerseKey::parse(verse_key_str) else {
            return Vec::new();
        };
        read_verse_words_with_script_fallback(mushaf, RewayahId::Hafs, vk)
            .map(|words| {
                words
                    .into_iter()
                    .filter(|w| !w.text.trim().is_empty())
                    .map(|w| (w.position, w.text))
                    .collect()
            })
            .unwrap_or_default()
    })
}
