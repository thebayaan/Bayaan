//! User database access, app settings and key-value preferences.

use bayaan_content::PROTECTED_CACHE_ENTRIES;
use bayaan_models::{BayaanError, LanguageCode};

use crate::engine::{
    APP_SETTINGS_PREF_KEY, LEGACY_APPEARANCE_MODE_PREF_KEY, MUSHAF_SESSION_PREF_KEY,
    SEARCH_HISTORY_MAX_ITEMS, apply_settings_patch, compute_storage_breakdown,
    default_reading_aids_for_lang, load_reading_aids_for_lang, save_reading_aids_patch_for_lang,
};
use crate::types::{
    FfiAppSettingsPatch, FfiAppSettingsSnapshot, FfiLocalTimeContext, FfiMushafSessionState,
    FfiReadingAidsPatch, FfiReadingAidsSettings, FfiStorageBreakdown, FfiStoragePaths,
    FfiUserDataDomain,
};
use crate::user_v2_types::FfiPreferenceEntry;

use super::{BayaanEngine, current_unix_ms, lock_state};

#[uniffi::export]
impl BayaanEngine {
    // ── WAL-Mode User Database (v1 + v2 + v3 Settings/Analytics/RecitationLog) ──

    /// Returns the persisted canonical app & Mushaf settings snapshot from `UserDb`.
    pub fn get_app_settings(&self) -> Result<FfiAppSettingsSnapshot, BayaanError> {
        let mut settings = match self.user_db.get_preference(APP_SETTINGS_PREF_KEY)? {
            Some(json) => serde_json::from_str::<FfiAppSettingsSnapshot>(&json).unwrap_or_default(),
            None => FfiAppSettingsSnapshot {
                language: self.current_language(),
                ..FfiAppSettingsSnapshot::default()
            },
        };
        settings.analytics_consent = self.user_db.analytics_get_consent()?;
        Ok(settings)
    }

    /// Applies a validated sparse patch to persisted app settings inside `UserDb`,
    /// synchronizes active language & analytics consent, and emits `UserDataChanged([Settings])`.
    ///
    /// Serializes the read-modify-write cycle under `app_settings_lock` so concurrent disjoint
    /// patches never clobber each other, and releases the lock BEFORE emitting observer events.
    pub fn update_app_settings(
        &self,
        patch: FfiAppSettingsPatch,
    ) -> Result<FfiAppSettingsSnapshot, BayaanError> {
        let next = {
            let _settings_guard = lock_state(&self.app_settings_lock, "app_settings")?;
            let current = self.get_app_settings()?;
            let lang_changed = patch.language;
            let consent_changed = patch.analytics_consent;
            let appearance_changed = patch.appearance_mode.is_some();
            let now_ms = current_unix_ms();
            let next = apply_settings_patch(current, patch, now_ms)?;
            let encoded =
                serde_json::to_string(&next).map_err(|e| BayaanError::SerializationError {
                    message: format!("failed to serialize app settings: {e}"),
                })?;
            self.user_db
                .set_preference(APP_SETTINGS_PREF_KEY, &encoded, now_ms)?;
            if appearance_changed {
                self.user_db.set_preference(
                    LEGACY_APPEARANCE_MODE_PREF_KEY,
                    &next.appearance_mode,
                    now_ms,
                )?;
            }
            if let Some(consent) = consent_changed {
                self.user_db.analytics_set_consent(consent)?;
            }
            if let Some(lang) = lang_changed {
                self.set_language(lang);
            }
            next
        };
        self.emit_user_data_changed(vec![FfiUserDataDomain::Settings]);
        Ok(next)
    }

    /// Returns the default per-language reading-aid toggles (`readingAidsByLanguage.{en,ar}`):
    /// English defaults `show_translation=true, wbw_show_translation=true`; Arabic defaults all
    /// four reading-aid flags to `false` (`M8-B3`).
    pub fn default_reading_aids_for_language(
        &self,
        language: LanguageCode,
    ) -> FfiReadingAidsSettings {
        default_reading_aids_for_lang(language)
    }

    /// Loads persisted per-language reading-aid toggles for `language`, falling back to
    /// [`Self::default_reading_aids_for_language`] for any unsaved flag (`M8-B3`).
    pub fn get_reading_aids_for_language(
        &self,
        language: LanguageCode,
    ) -> Result<FfiReadingAidsSettings, BayaanError> {
        load_reading_aids_for_lang(&self.user_db, language)
    }

    /// Applies a sparse patch to `language`'s isolated reading-aid toggles in `UserDb`
    /// without mutating any other UI language's saved preferences (`M8-B3`).
    pub fn update_reading_aids_for_language(
        &self,
        language: LanguageCode,
        patch: FfiReadingAidsPatch,
    ) -> Result<FfiReadingAidsSettings, BayaanError> {
        let updated = {
            let _settings_guard = lock_state(&self.app_settings_lock, "app_settings")?;
            save_reading_aids_patch_for_lang(&self.user_db, language, patch, current_unix_ms())?
        };
        self.emit_user_data_changed(vec![FfiUserDataDomain::Settings]);
        Ok(updated)
    }

    /// Reads the persisted Mushaf reader session restore snapshot.
    pub fn get_mushaf_session_state(&self) -> Result<Option<FfiMushafSessionState>, BayaanError> {
        let Some(json) = self.user_db.get_preference(MUSHAF_SESSION_PREF_KEY)? else {
            return Ok(None);
        };
        let state = serde_json::from_str::<FfiMushafSessionState>(&json).map_err(|e| {
            BayaanError::SerializationError {
                message: format!("invalid mushaf session JSON: {e}"),
            }
        })?;
        Ok(Some(state))
    }

    /// Persists the Mushaf reader session restore snapshot after validating page bounds.
    pub fn save_mushaf_session_state(
        &self,
        state: FfiMushafSessionState,
    ) -> Result<(), BayaanError> {
        state.script.validate_page(state.page)?;
        if let Some(vk) = state.last_verse_key {
            vk.validate()?;
        }
        let encoded =
            serde_json::to_string(&state).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to serialize mushaf session: {e}"),
            })?;
        self.user_db
            .set_preference(MUSHAF_SESSION_PREF_KEY, &encoded, state.updated_at_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Settings]);
        Ok(())
    }

    /// Returns `true` when the What's New modal should be shown for `current_version`.
    pub fn whats_new_should_show(&self, current_version: String) -> Result<bool, BayaanError> {
        self.user_db.whats_new_should_show(&current_version)
    }

    /// Marks `version` as seen for the What's New modal.
    pub fn whats_new_mark_seen(&self, version: String) -> Result<(), BayaanError> {
        self.user_db.whats_new_mark_seen(&version)
    }

    /// Returns the opt-out analytics consent flag (`true` by default).
    pub fn analytics_get_consent(&self) -> Result<bool, BayaanError> {
        self.user_db.analytics_get_consent()
    }

    /// Updates the analytics consent preference inside `UserDb`.
    pub fn analytics_set_consent(&self, enabled: bool) -> Result<(), BayaanError> {
        self.user_db.analytics_set_consent(enabled)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Analytics]);
        Ok(())
    }

    /// Increments local daily reading page count for `date_ymd` (no-op returning `0` if opted out).
    pub fn analytics_record_daily_reading(
        &self,
        date_ymd: String,
        pages: u32,
    ) -> Result<u32, BayaanError> {
        if !self.user_db.analytics_get_consent()? {
            return Ok(0);
        }
        let key = format!("analytics:daily:reading:{date_ymd}");
        let prev = self
            .user_db
            .get_preference(&key)?
            .and_then(|s| s.parse::<u32>().ok())
            .unwrap_or(0);
        let next = prev.saturating_add(pages);
        self.user_db
            .set_preference(&key, &next.to_string(), current_unix_ms())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Analytics]);
        Ok(next)
    }

    /// Increments local daily listening duration (ms) for `date_ymd` (no-op returning `0` if opted out).
    pub fn analytics_record_daily_listening(
        &self,
        date_ymd: String,
        duration_ms: u64,
    ) -> Result<u64, BayaanError> {
        if !self.user_db.analytics_get_consent()? {
            return Ok(0);
        }
        let key = format!("analytics:daily:listening:{date_ymd}");
        let prev = self
            .user_db
            .get_preference(&key)?
            .and_then(|s| s.parse::<u64>().ok())
            .unwrap_or(0);
        let next = prev.saturating_add(duration_ms);
        self.user_db
            .set_preference(&key, &next.to_string(), current_unix_ms())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Analytics]);
        Ok(next)
    }

    /// Adds the time a player spent playing `surah` to the total of the local day in `time`, which
    /// the car Home's "On repeat" section counts. It stays on the device, so it does not depend on
    /// the analytics consent. Emits no event.
    pub fn analytics_record_surah_listening(
        &self,
        surah: u16,
        listened_ms: u64,
        time: FfiLocalTimeContext,
    ) -> Result<(), BayaanError> {
        let date_ymd = time.to_model()?.date_ymd();
        self.user_db
            .record_surah_listening(&date_ymd, surah, listened_ms)
    }

    /// Computes categorized on-disk storage usage across `Documents/`, `SQLite/`, and `Caches/`.
    pub fn storage_usage_breakdown(
        &self,
        paths: FfiStoragePaths,
    ) -> Result<FfiStorageBreakdown, BayaanError> {
        Ok(compute_storage_breakdown(&paths))
    }

    /// Returns the protected `Library/Caches` entry names that "Clear cache" MUST NEVER delete.
    pub fn storage_protected_cache_exclusions(&self) -> Vec<String> {
        PROTECTED_CACHE_ENTRIES
            .iter()
            .map(|s| (*s).to_owned())
            .collect()
    }

    /// Lists recent search queries for `scope` (e.g. `"quran"`, `"adhkar"`, `"reciters"`), newest first.
    pub fn search_history_list(&self, scope: String) -> Result<Vec<String>, BayaanError> {
        let rows = self
            .user_db
            .list_search_history(&scope, SEARCH_HISTORY_MAX_ITEMS)?;
        Ok(rows.into_iter().map(|e| e.query).collect())
    }

    /// Pushes a search query to the front of `scope`'s deduplicated history (max 25 entries).
    pub fn search_history_push(
        &self,
        scope: String,
        query: String,
    ) -> Result<Vec<String>, BayaanError> {
        if scope.trim().is_empty() {
            return Ok(Vec::new());
        }
        let now_ms = self.next_monotonic_ms();
        let rows = self.user_db.push_search_history(
            &scope,
            &query,
            None,
            SEARCH_HISTORY_MAX_ITEMS,
            now_ms,
        )?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        Ok(rows.into_iter().map(|e| e.query).collect())
    }

    /// Clears all saved search history entries for `scope`.
    pub fn search_history_clear(&self, scope: String) -> Result<(), BayaanError> {
        let _ = self.user_db.clear_search_history(&scope)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        Ok(())
    }

    // ── Generic Key-Value User Preferences ──────────────────────────────────

    pub fn set_preference(
        &self,
        key: String,
        value: String,
        updated_at_ms: i64,
    ) -> Result<(), BayaanError> {
        self.user_db.set_preference(&key, &value, updated_at_ms)
    }

    pub fn get_preference(&self, key: String) -> Result<Option<String>, BayaanError> {
        self.user_db.get_preference(&key)
    }

    pub fn list_preferences(&self) -> Result<Vec<FfiPreferenceEntry>, BayaanError> {
        Ok(self
            .user_db
            .list_preferences()?
            .into_iter()
            .map(|(key, value)| FfiPreferenceEntry { key, value })
            .collect())
    }

    pub fn delete_preference(&self, key: String) -> Result<bool, BayaanError> {
        self.user_db.delete_preference(&key)
    }
}
