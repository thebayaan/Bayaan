//! Widget and Live Activity snapshots, commands and tasbeeh sync.

use std::collections::{BTreeSet, HashSet};
use std::path::Path;

use bayaan_audio::UnifiedAudioState;
use bayaan_content::translations::{
    capitalize_language_code_fallback, sort_translation_language_codes_by_display_name,
    static_translation_language_codes,
};
use bayaan_content::widget_car_planner::{
    WIDGET_ALWAYS_CACHED_SURAHS, WIDGET_COMMAND_MAX_AGE_MS, WidgetThemeMode,
    append_pending_tasbeeh, expand_widget_reload_cascades, parse_pending_tasbeeh,
    parse_widget_artwork_requests, parse_widget_command, parse_widget_pending_events,
    plan_widget_command_drain, reconcile_pending_widget_tasbeeh_into_db, tasbeeh_display_count,
    validate_widget_snapshot_coverage, widget_reciter_artwork_filename,
    widget_surah_artwork_filename,
};
use bayaan_i18n::LocaleStore;
use bayaan_models::{
    AudioSourceKind, BayaanError, LanguageCode, MushafLineType, MushafScript, PlaybackState,
    RewayahId,
};

use crate::engine::{
    BayaanEngine, FEATURE_WIDGET_ADHKAR_PREF_KEY, FEATURE_WIDGET_BEDTIME_PREF_KEY,
    LEGACY_APPEARANCE_MODE_PREF_KEY, WIDGET_LAST_READ_OPENING_TEXT_META_KEY,
    WidgetSnapshotResolvedContext, adhkar_default_tasbeeh_targets, build_widget_bundle_snapshot,
    extract_catalog_adhkar, extract_planner_reciters, lock_state, read_lock,
    resolve_default_reciter_id,
};
use crate::types::{
    FfiLocalTimeContext, FfiTasbeehReconciliationReport, FfiUserDataDomain,
    FfiWidgetArtworkRequests, FfiWidgetCommand, FfiWidgetCommandDrainPlan, FfiWidgetCoverageReport,
    FfiWidgetKind, FfiWidgetPendingEvent, FfiWidgetReloadCascadePlan, FfiWidgetSnapshotOptions,
    FfiWidgetTasbeehEntry,
};

use super::settings_pages::parse_bool_pref;

#[uniffi::export]
impl BayaanEngine {
    /// Parses a widget command from either JSON or a `bayaan://widget/...` URI.
    pub fn parse_widget_command(&self, raw: String) -> Result<FfiWidgetCommand, BayaanError> {
        Ok(parse_widget_command(&raw)?.into())
    }

    /// Plans deterministic draining of queued App Group / SharedPreferences widget commands,
    /// filtering expired commands (`> max_age_ms`, default 60s) and deduplicating playback toggles.
    pub fn plan_widget_command_drain(
        &self,
        commands_json: String,
        now_ms: i64,
        max_age_ms: Option<i64>,
    ) -> FfiWidgetCommandDrainPlan {
        plan_widget_command_drain(
            &commands_json,
            now_ms,
            max_age_ms.unwrap_or(WIDGET_COMMAND_MAX_AGE_MS),
        )
        .into()
    }

    // ════════════════════════════════════════════════════════════════════════
    // M9: Widgets, ControlWidgets, Live Activities & Pending Tasbeeh (`IR-AND-003`)
    // ════════════════════════════════════════════════════════════════════════

    /// Reconciles queued App Group / SharedPreferences Tasbeeh deltas into `UserDb` and returns
    /// the full structured reconciliation report (`applied_increments`, `resets_applied`, `stale_entries_dropped`).
    pub fn drain_pending_widget_tasbeeh_detailed(
        &self,
        pending_json: String,
        time: FfiLocalTimeContext,
    ) -> Result<FfiTasbeehReconciliationReport, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_adhkar();
        let default_targets = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            adhkar_default_tasbeeh_targets(guard.as_ref())
        };
        let report = reconcile_pending_widget_tasbeeh_into_db(
            &self.user_db,
            &pending_json,
            &model,
            time.now_unix_ms,
            &default_targets,
        )?;
        if report.applied_increments > 0 || report.resets_applied > 0 {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        }
        Ok(report.into())
    }

    /// Validates that the live widget snapshot covers all 14 iOS widgets, all 12 Android Glance
    /// AppWidgets, all 5 configurable widgets, both ControlWidgets, and both Live Activities (`IR-AND-003`).
    pub fn widget_validate_snapshot_coverage(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<FfiWidgetCoverageReport, BayaanError> {
        let model = time.to_model()?;
        let bundle = self.build_complete_widget_bundle_sequential(
            &time,
            &model,
            &FfiWidgetSnapshotOptions::default(),
        )?;
        Ok(validate_widget_snapshot_coverage(&bundle).into())
    }

    /// Expands widget timeline reload cascades (e.g. `ContinueListening` -> `ListeningAccessory`,
    /// `BayaanNow`, and `PlaybackControl`).
    pub fn widget_expand_reload_cascades(
        &self,
        kinds: Vec<FfiWidgetKind>,
    ) -> FfiWidgetReloadCascadePlan {
        let domain_kinds: Vec<_> = kinds.into_iter().map(Into::into).collect();
        let (widgets, controls) = expand_widget_reload_cascades(&domain_kinds);
        FfiWidgetReloadCascadePlan {
            widgets: widgets.into_iter().map(Into::into).collect(),
            control_widgets: controls
                .into_iter()
                .map(|c| c.wire_kind().to_owned())
                .collect(),
        }
    }

    /// Computes optimistic display count rendered by `TasbeehWidget` before App Group drain.
    pub fn widget_tasbeeh_display_count(
        &self,
        snapshot_entry: Option<FfiWidgetTasbeehEntry>,
        pending_json: String,
        dhikr_id: String,
        today_ymd: String,
    ) -> Result<u32, BayaanError> {
        let pending = parse_pending_tasbeeh(&pending_json)?;
        let domain_entry = snapshot_entry.map(Into::into);
        Ok(tasbeeh_display_count(
            domain_entry.as_ref(),
            &pending,
            &dhikr_id,
            &today_ymd,
        ))
    }

    /// Appends one Tasbeeh tap or reset to `existing_json`, returning updated canonical JSON.
    pub fn widget_append_pending_tasbeeh(
        &self,
        existing_json: String,
        dhikr_id: String,
        today_ymd: String,
        reset: bool,
    ) -> Result<String, BayaanError> {
        let existing = parse_pending_tasbeeh(&existing_json)?;
        let updated = append_pending_tasbeeh(&existing, &dhikr_id, &today_ymd, reset);
        serde_json::to_string(&updated).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to serialize pending tasbeeh JSON: {e}"),
        })
    }

    /// Parses the shared App Group `widgets.artworkRequests` JSON payload (`{"surahIds":[...],"reciterIds":[...]}`)
    /// written by `WidgetStores.swift` into validated, deduplicated surah & reciter IDs (`M9-M2`).
    pub fn widget_parse_artwork_requests(&self, raw_json: String) -> FfiWidgetArtworkRequests {
        parse_widget_artwork_requests(&raw_json).into()
    }

    /// Returns the 5 default surah IDs always prefetched for widget artwork cards (`[1, 18, 36, 56, 67]`) (`M9-M2`).
    pub fn widget_default_artwork_surah_ids(&self) -> Vec<u16> {
        WIDGET_ALWAYS_CACHED_SURAHS.to_vec()
    }

    /// Returns the deterministic widget local cache filename for a surah card (`"surah-{id}.jpg"`).
    pub fn widget_surah_artwork_filename(&self, surah_id: u16) -> String {
        widget_surah_artwork_filename(surah_id)
    }

    /// Returns the deterministic widget local cache filename for a reciter photo (`"reciter-{sanitized}.jpg"`).
    pub fn widget_reciter_artwork_filename(&self, reciter_id: String) -> String {
        widget_reciter_artwork_filename(&reciter_id)
    }

    /// Parses the shared App Group `widgets.pendingEvents` JSON array written by `WidgetStores.swift`
    /// (`M9-M2`).
    pub fn widget_parse_pending_events(&self, raw_json: String) -> Vec<FfiWidgetPendingEvent> {
        parse_widget_pending_events(&raw_json)
            .into_iter()
            .map(Into::into)
            .collect()
    }
}

impl BayaanEngine {
    /// Drops the rows of `records` in `scope` whose file is gone, after a delete that could not
    /// remove every file.
    pub(super) fn remove_rows_of_deleted_files(
        &self,
        records: &[bayaan_db::DownloadedSurah],
        documents_dir: &str,
        scope: impl Fn(&bayaan_db::DownloadedSurah) -> bool,
    ) -> Result<(), BayaanError> {
        for rec in bayaan_content::records_with_files_gone(records, Path::new(documents_dir)) {
            if scope(&rec) {
                let _ = self.user_db.remove_downloaded_surah(
                    &rec.reciter_id,
                    &rec.rewayat_id,
                    rec.surah_number,
                )?;
            }
        }
        Ok(())
    }

    /// Builds [`bayaan_content::widget_car_planner::CompleteWidgetBundleSnapshot`] by acquiring
    /// `mushaf`, `reciters`, `adhkar`, and `audio` locks strictly sequentially (never nested) to
    /// guarantee deadlock freedom.
    pub(crate) fn build_complete_widget_bundle_sequential(
        &self,
        time: &FfiLocalTimeContext,
        model: &bayaan_models::LocalTimeContext,
        options: &FfiWidgetSnapshotOptions,
    ) -> Result<bayaan_content::widget_car_planner::CompleteWidgetBundleSnapshot, BayaanError> {
        let _ = self.ensure_reciters();
        let _ = self.ensure_adhkar();
        let _ = self.ensure_mushaf();

        let app_settings = self.get_app_settings().ok();

        // Resolve persisted theme mode (`app:settings:v1.appearance_mode`, falling back to
        // legacy `ui.themeAppearanceMode` preference written by older Swift clients) (`M9-M2`).
        let effective_appearance = app_settings
            .as_ref()
            .map(|s| s.appearance_mode.as_str())
            .filter(|m| !m.eq_ignore_ascii_case("system"))
            .map(str::to_owned)
            .or_else(|| {
                self.user_db
                    .get_preference(LEGACY_APPEARANCE_MODE_PREF_KEY)
                    .ok()
                    .flatten()
            })
            .unwrap_or_else(|| "system".to_owned());
        let theme = widget_theme_from_appearance_mode(&effective_appearance);

        // Resolve last-read page, surah, and opening Arabic text (`M9-M2`). Both readers save the
        // session on every page turn. iOS leaves `reading_progress` at the page the RN migration
        // wrote, so it only stands in until there is a session. Without a saved verse the planner
        // names the surah from the page.
        let mushaf_session = self.get_mushaf_session_state().ok().flatten();
        let last_read = match &mushaf_session {
            Some(session) => Some((session.page, session.last_verse_key)),
            None => self
                .user_db
                .get_reading_progress("default")?
                .map(|p| (p.last_page, p.last_verse_key)),
        };
        let last_read_page = last_read.map(|(page, _)| page);
        let last_read_surah_id = last_read.and_then(|(_, verse)| verse).map(|vk| vk.surah);

        let mut last_read_opening_text = options
            .last_read_opening_text_override
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned)
            .unwrap_or_default();

        if last_read_opening_text.is_empty()
            && let Some(page) = last_read_page
        {
            let script = app_settings
                .as_ref()
                .map(|s| s.mushaf_script)
                .or_else(|| mushaf_session.as_ref().map(|s| s.script))
                .unwrap_or(MushafScript::Madani1421);
            let rewayah = app_settings
                .as_ref()
                .map(|s| s.rewayah)
                .or_else(|| mushaf_session.as_ref().map(|s| s.rewayah))
                .unwrap_or(RewayahId::Hafs);

            // Acquire `mushaf` read lock sequentially and drop BEFORE acquiring any other lock.
            let mushaf_extract = {
                let mushaf_guard = read_lock(&self.mushaf, "mushaf")?;
                mushaf_guard.as_ref().and_then(|engine| {
                    engine
                        .get_page(script, rewayah, page)
                        .or_else(|_| {
                            engine.get_page(MushafScript::Madani1421, RewayahId::Hafs, page)
                        })
                        .ok()
                        .map(|layout| extract_page_opening_text(&layout))
                })
            };

            if let Some(opening) = mushaf_extract
                && !opening.is_empty()
            {
                let _ = self
                    .user_db
                    .set_user_meta(WIDGET_LAST_READ_OPENING_TEXT_META_KEY, &opening);
                last_read_opening_text = opening;
            }
            if last_read_opening_text.is_empty()
                && let Ok(Some(cached)) = self
                    .user_db
                    .get_user_meta(WIDGET_LAST_READ_OPENING_TEXT_META_KEY)
            {
                last_read_opening_text = cached;
            }
        }

        // Resolve configurable widget feature flags (`M9-m3`).
        let adhkar_feature_enabled = options.adhkar_feature_enabled.unwrap_or_else(|| {
            parse_bool_pref(
                self.user_db
                    .get_preference(FEATURE_WIDGET_ADHKAR_PREF_KEY)
                    .ok()
                    .flatten(),
                true,
            )
        });
        let bedtime_feature_enabled = options.bedtime_feature_enabled.unwrap_or_else(|| {
            parse_bool_pref(
                self.user_db
                    .get_preference(FEATURE_WIDGET_BEDTIME_PREF_KEY)
                    .ok()
                    .flatten(),
                true,
            )
        });

        let cached_surah_artwork_ids: BTreeSet<u16> = options
            .cached_surah_artwork_ids
            .iter()
            .copied()
            .filter(|&id| (1..=114).contains(&id))
            .collect();
        let cached_reciter_artwork_ids: BTreeSet<String> = options
            .cached_reciter_artwork_ids
            .iter()
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty())
            .collect();

        let fav_reciter_ids: HashSet<String> = self
            .user_db
            .list_favorite_reciters()?
            .into_iter()
            .map(|f| f.reciter_id)
            .collect();

        let (planner_reciters, default_reciter_id) = {
            let reciters_guard = read_lock(&self.reciters, "reciters")?;
            let picked_id = app_settings
                .as_ref()
                .and_then(|s| s.default_reciter_id.as_deref());
            (
                extract_planner_reciters(reciters_guard.as_ref(), &fav_reciter_ids),
                resolve_default_reciter_id(reciters_guard.as_ref(), picked_id),
            )
        };
        let catalog_adhkar = {
            let adhkar_guard = read_lock(&self.adhkar, "adhkar")?;
            extract_catalog_adhkar(adhkar_guard.as_ref())
        };
        let (audio_snapshot, main_queue, main_playback) = {
            let audio_guard = lock_state(&self.audio, "audio")?;
            (
                audio_guard.snapshot(),
                audio_guard.coordinator().main_queue().tracks().to_vec(),
                main_playback_state(&audio_guard),
            )
        };

        let resolved = WidgetSnapshotResolvedContext {
            theme,
            last_read_page,
            last_read_surah_id,
            last_read_opening_text,
            cached_surah_artwork_ids,
            cached_reciter_artwork_ids,
            configured_play_surah_control_id: options.configured_play_surah_control_id,
            adhkar_feature_enabled,
            bedtime_feature_enabled,
        };

        build_widget_bundle_snapshot(
            time,
            model,
            &self.user_db,
            planner_reciters,
            catalog_adhkar,
            &audio_snapshot,
            &main_queue,
            &main_playback,
            default_reciter_id,
            resolved,
        )
    }

    pub(super) fn sort_translation_codes_for_language(
        &self,
        codes: Option<Vec<String>>,
        language: LanguageCode,
    ) -> Vec<String> {
        let active_lang = self.current_language();
        let resolve_with_store = |store: &LocaleStore, code: &str| -> String {
            let key = format!("home:languages.{code}");
            let translated = store.t(&key);
            if translated != key && !translated.trim().is_empty() {
                translated
            } else {
                capitalize_language_code_fallback(code)
            }
        };

        let owned_refs: Vec<String>;
        let static_codes: Vec<&'static str>;
        let slice: Vec<&str> = match codes {
            Some(list) => {
                owned_refs = list;
                owned_refs.iter().map(String::as_str).collect()
            }
            None => {
                static_codes = static_translation_language_codes();
                static_codes.to_vec()
            }
        };

        if language == active_lang
            && let Ok(guard) = read_lock(&self.locales, "locales")
        {
            return sort_translation_language_codes_by_display_name(&slice, |code| {
                resolve_with_store(&guard, code)
            });
        }
        let store = LocaleStore::bundled_en_ar(language);
        sort_translation_language_codes_by_display_name(&slice, |code| {
            resolve_with_store(&store, code)
        })
    }
}

/// Returns the `\u{06DD}` + digits a word slot ends with. A slot can hold a word and its marker.
pub(super) fn trailing_ayah_marker(word: &str) -> Option<&str> {
    let word = word.trim_end();
    let marker = &word[word.rfind('\u{06DD}')?..];
    marker
        .chars()
        .skip(1)
        .all(|ch| ('\u{0660}'..='\u{0669}').contains(&ch))
        .then_some(marker)
}

fn widget_theme_from_appearance_mode(mode: &str) -> WidgetThemeMode {
    match mode.trim().to_ascii_lowercase().as_str() {
        "light" => WidgetThemeMode::Light,
        "dark" => WidgetThemeMode::Dark,
        _ => WidgetThemeMode::System,
    }
}

/// The first six tokens of the page's first verse, its end marker included (RN
/// `openingTextForPage`). No word is left out: where a rewayah ends a verse inside a Hafs verse, one
/// slot holds both the word and the marker.
fn extract_page_opening_text(layout: &bayaan_models::PageLayout) -> String {
    let mut words = layout
        .lines
        .iter()
        .filter(|line| line.line_type == MushafLineType::Ayah)
        .flat_map(|line| &line.words)
        .peekable();
    let Some(first_verse) = words.peek().map(|w| w.verse_key) else {
        return String::new();
    };
    words
        .take_while(|w| w.verse_key == first_verse)
        .flat_map(|w| w.text.split_whitespace())
        .take(6)
        .collect::<Vec<_>>()
        .join(" ")
}

/// The Main player's own state, whichever channel is active.
///
/// [`UnifiedAudioState::playback_state`] describes the active channel. The others pause Main when
/// they start, so handing a copy of the coordinator back to Main reads its paused state.
fn main_playback_state(audio: &UnifiedAudioState) -> PlaybackState {
    let coordinator = audio.coordinator();
    if coordinator.active_source() == Some(AudioSourceKind::Main) {
        return coordinator.playback_state();
    }
    let mut paused_main = coordinator.clone();
    let _ = paused_main.restore_main_paused_lock_screen();
    paused_main.playback_state()
}
