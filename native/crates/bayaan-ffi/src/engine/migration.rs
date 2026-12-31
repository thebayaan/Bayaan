//! Import of React Native v2 user data and the checks that follow it.

use std::sync::Arc;
use std::sync::atomic::Ordering;

use bayaan_content::{
    AVAILABLE_TAFASEER, TafseerEditionMeta, TafseerVerseInput, TranslationEditionMeta,
    TranslationVerseInput, direction_for_language, footnotes_of_verse, is_qf_translation_id,
    normalize_qf_translation_markup, translation_language_code,
};
use bayaan_db::user_migrate::{MAIN_PLAYER_SESSION_PREF_KEY, is_disk_full};
use bayaan_db::{
    MigratedTafseerEdition, MigratedTranslationEdition, RawAyahTiming, RnV2MigrationBundle,
};
use bayaan_models::{BayaanError, TextDirection, VerseKey};

use crate::engine::{
    APP_SETTINGS_PREF_KEY, adhkar_default_tasbeeh_targets,
    hydrate_canonical_settings_from_migrated_prefs,
};
use crate::types::{
    FfiAndroidMigrationPaths, FfiCancellationToken, FfiEngineEvent, FfiIosMigrationPaths,
    FfiV2MigrationReport,
};
use crate::user_v2_types::{
    FfiMigrationJournalEntry, FfiMigrationVerificationReport, FfiRnV2FullMigrationReport,
    FfiWidgetPrefsKeyClassification,
};

use super::{
    BayaanEngine, LIVE_CONTENT_SYNC_SIG_META_KEY, check_cancelled, current_unix_ms,
    hydrate_timing_numbering_service, lock_state, read_lock,
};

/// `user_meta` key saying whether the last import got to fill in the live settings.
const LIVE_HYDRATION_META_KEY: &str = "migration_v2_live_hydration";
const LIVE_HYDRATION_PENDING: &str = "pending";

/// `user_meta` key prefixes marking migrated editions the user has deleted since the upgrade.
/// Until the import is verified their staged copies stay in `UserDb`, so without a mark they
/// would look lost.
const DELETED_TAFSEER_META_PREFIX: &str = "migration_v2_deleted_tafseer:";
const DELETED_TRANSLATION_META_PREFIX: &str = "migration_v2_deleted_translation:";

#[uniffi::export]
impl BayaanEngine {
    /// Non-destructively migrates user data from a legacy React Native v2 SQLite DB.
    pub fn migrate_from_rn_v2(
        &self,
        legacy_db_path: String,
    ) -> Result<FfiV2MigrationReport, BayaanError> {
        Ok(self.user_db.migrate_from_rn_v2(legacy_db_path)?.into())
    }

    /// Non-destructively migrates AsyncStorage / Zustand stores from Android `RKStorage`.
    pub fn migrate_from_android_rk_storage(
        &self,
        rk_storage_path: String,
        migrated_at_ms: i64,
    ) -> Result<FfiRnV2FullMigrationReport, BayaanError> {
        Ok(self
            .user_db
            .migrate_from_android_rk_storage(rk_storage_path, migrated_at_ms)?
            .into())
    }

    /// Runs full non-destructive RN v2 -> Bayaan 4.0 migration from a serialized [`RnV2MigrationBundle`] JSON.
    pub fn migrate_rn_v2_json(
        &self,
        bundle_json: String,
    ) -> Result<FfiRnV2FullMigrationReport, BayaanError> {
        let bundle: RnV2MigrationBundle =
            serde_json::from_str(&bundle_json).map_err(|e| BayaanError::SerializationError {
                message: format!("invalid RN v2 migration bundle JSON: {e}"),
            })?;
        Ok(self.user_db.migrate_rn_v2_bundle(&bundle)?.into())
    }

    /// Non-destructively migrates iOS React Native v2.x storage into `UserDb` across 10 atomic
    /// `BEGIN IMMEDIATE` journaled stages:
    /// - All 8 user-migratable SQLite DBs (skipping bundled & retired DBs)
    /// - `RCTAsyncLocalStorage_V1` (`manifest.json` + MD5 overflow files & `<Documents>` fallbacks)
    /// - MMKVCore 2.4.0 Meta v4 stores (`app_group_dir` primary + `<Documents>/mmkv` fallback,
    ///   skipping `mushaf-layouts` & `mushaf-line-fits`)
    /// - App Group `UserDefaults` JSON (9 keys) + on-disk media continuity (`fileSize == 0` recompute)
    ///
    /// Checks `cancel` between every stage and emits [`FfiEngineEvent::MigrationProgress`] and
    /// [`FfiEngineEvent::UserDataChanged`] with zero locks held.
    #[uniffi::method(default(cancel = None))]
    pub fn migrate_ios_rn_v2(
        &self,
        request: FfiIosMigrationPaths,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiRnV2FullMigrationReport, BayaanError> {
        check_cancelled(&cancel)?;
        let imported = self.import_ios_rn_v2(&request, &cancel);
        // Every stage is committed by itself: a run that failed has left rows to be shown as well.
        self.emit_all_migration_user_data_changed();
        imported
    }

    /// Verifies that an iOS React Native v2.x upgrade migration is complete and lossless across
    /// all 8 SQLite DBs, live `TafseerEngine`/`TranslationEngine`/`LocalTimestampCacheDb` stores,
    /// AsyncStorage, MMKV v4, `RECITER_MERGES`, `rewayah_id` canonicalization, `migration_journal`,
    /// and read-only on-disk media continuity.
    pub fn verify_ios_rn_v2_migration(
        &self,
        request: FfiIosMigrationPaths,
    ) -> Result<FfiMigrationVerificationReport, BayaanError> {
        let paths: bayaan_db::IosMigrationPaths = (&request).into();
        let mut report = self.user_db.verify_ios_rn_v2_migration(&paths)?;
        self.verify_live_migrated_content(&mut report)?;
        Ok(report.into())
    }

    /// Lightweight read-only probe returning `true` if any migratable iOS React Native v2.x
    /// legacy storage source exists on disk (ignoring bundled/retired SQLite DBs & MMKV caches).
    pub fn has_ios_rn_v2_legacy_data(&self, request: FfiIosMigrationPaths) -> bool {
        let paths: bayaan_db::IosMigrationPaths = (&request).into();
        bayaan_db::user_migrate::has_ios_rn_v2_legacy_data(&paths)
    }

    /// Non-destructively migrates Android React Native v2.x storage into `UserDb` (`IR-AND-001`)
    /// across 10 atomic `BEGIN IMMEDIATE` journaled stages:
    /// - All 8 user-migratable SQLite DBs (skipping bundled & retired DBs)
    /// - `<databasesDir>/RKStorage` (`catalystLocalStorage`, all 31 keys including all 5 fixed Zustand keys)
    /// - `<filesDir>/mmkv` MMKVCore 2.4.0 Meta v4 stores (skipping `mushaf-layouts` & `mushaf-line-fits`)
    /// - `bayaan_widgets.xml` JSON (draining `pendingTasbeeh`, `adhkarSession`, `pendingEvents`
    ///   while preserving `config.<appWidgetId>` untouched), `i18n_util_prefs_json`, and `current_system_locales`
    ///
    /// Checks `cancel` between every stage and emits [`FfiEngineEvent::MigrationProgress`] and
    /// [`FfiEngineEvent::UserDataChanged`] with zero locks held.
    #[uniffi::method(default(cancel = None))]
    pub fn migrate_android_rn_v2(
        &self,
        request: FfiAndroidMigrationPaths,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiRnV2FullMigrationReport, BayaanError> {
        check_cancelled(&cancel)?;
        let imported = self.import_android_rn_v2(&request, &cancel);
        // Every stage is committed by itself: a run that failed has left rows to be shown as well.
        self.emit_all_migration_user_data_changed();
        imported
    }

    /// Verifies that an Android React Native v2.x upgrade migration (`IR-AND-001`) is complete and
    /// lossless across all 8 SQLite DBs, live `TafseerEngine`/`TranslationEngine`/`LocalTimestampCacheDb`
    /// stores, `RKStorage`, MMKV v4, `RECITER_MERGES`, `rewayah_id` canonicalization,
    /// `migration_journal`, and read-only on-disk media continuity.
    pub fn verify_android_rn_v2_migration(
        &self,
        request: FfiAndroidMigrationPaths,
    ) -> Result<FfiMigrationVerificationReport, BayaanError> {
        let paths: bayaan_db::AndroidMigrationPaths = (&request).into();
        let mut report = self.user_db.verify_android_rn_v2_migration(&paths)?;
        self.verify_live_migrated_content(&mut report)?;
        Ok(report.into())
    }

    /// Lightweight read-only probe returning `true` if any migratable Android React Native v2.x
    /// legacy storage source (`IR-AND-001`) exists on disk.
    pub fn has_android_rn_v2_legacy_data(&self, request: FfiAndroidMigrationPaths) -> bool {
        let paths: bayaan_db::AndroidMigrationPaths = (&request).into();
        bayaan_db::user_migrate::has_android_rn_v2_legacy_data(&paths)
    }

    /// Returns `true` if the full RN v2 -> Bayaan 4.0 migration (including live content DB sync
    /// for migrated offline tafaseer, translations, and timestamps, and hydration of the migrated
    /// settings) has completed on this engine.
    pub fn is_rn_v2_migration_completed(&self) -> Result<bool, BayaanError> {
        if !self.user_db.is_full_v2_migration_completed()? {
            return Ok(false);
        }
        let settings_filled_in = match self.user_db.get_migration_meta(LIVE_HYDRATION_META_KEY)? {
            Some(state) => state != LIVE_HYDRATION_PENDING,
            // Upgraded by a build without this marker. If that run was cut short before the
            // settings were filled in, there are none.
            None => self
                .user_db
                .get_preference(APP_SETTINGS_PREF_KEY)?
                .is_some(),
        };
        if !settings_filled_in {
            return Ok(false);
        }
        let has_offline_content = self.user_db.count_migrated_timestamp_cached_surahs()? > 0
            || self.user_db.count_migrated_tafaseer_verses()? > 0
            || self.user_db.count_migrated_translation_verses()? > 0;
        if has_offline_content {
            let expected_sig = self.compute_live_content_sync_signature()?;
            let actual_sig = self
                .user_db
                .get_migration_meta(LIVE_CONTENT_SYNC_SIG_META_KEY)?;
            if expected_sig.is_some() && actual_sig != expected_sig {
                return Ok(false);
            }
        }
        Ok(true)
    }

    /// Returns all committed rows from `UserDb`'s `migration_journal` table ordered by stage.
    pub fn list_migration_journal(&self) -> Result<Vec<FfiMigrationJournalEntry>, BayaanError> {
        Ok(self
            .user_db
            .list_migration_journal()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Classifies keys inside an Android `bayaan_widgets.xml` or iOS App Group `UserDefaults` JSON
    /// object into drainable transient keys vs preserved `config.<appWidgetId>` widget configs.
    pub fn classify_widget_prefs_keys(&self, raw_json: String) -> FfiWidgetPrefsKeyClassification {
        let (drainable_keys, preserved_config_keys) =
            bayaan_db::user_migrate::classify_widget_prefs_keys(&raw_json);
        FfiWidgetPrefsKeyClassification {
            drainable_keys,
            preserved_config_keys,
        }
    }
}

impl BayaanEngine {
    fn import_ios_rn_v2(
        &self,
        request: &FfiIosMigrationPaths,
        cancel: &Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiRnV2FullMigrationReport, BayaanError> {
        let now_ms = current_unix_ms();
        let paths: bayaan_db::IosMigrationPaths = request.into();
        let cancel_flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let was_complete = self.begin_migration_run()?;
        let mut report = self
            .user_db
            .migrate_ios_rn_v2(&paths, now_ms, cancel_flag, |update| {
                self.emit_event(FfiEngineEvent::MigrationProgress {
                    stage: update.stage_name,
                    completed_stages: update.completed_stages,
                    total_stages: update.total_stages,
                });
            })?;

        self.finalize_live_post_migration_hydration(
            &request.current_apple_languages,
            now_ms,
            cancel,
        )?;
        self.project_migrated_main_queue(now_ms)?;
        self.settle_resumed_migration(
            was_complete,
            request.app_group_defaults_json.as_deref(),
            &mut report,
        )?;

        Ok(report.into())
    }

    fn import_android_rn_v2(
        &self,
        request: &FfiAndroidMigrationPaths,
        cancel: &Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiRnV2FullMigrationReport, BayaanError> {
        let now_ms = current_unix_ms();
        let paths: bayaan_db::AndroidMigrationPaths = request.into();
        let cancel_flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let was_complete = self.begin_migration_run()?;
        let mut report =
            self.user_db
                .migrate_android_rn_v2(&paths, now_ms, cancel_flag, |update| {
                    self.emit_event(FfiEngineEvent::MigrationProgress {
                        stage: update.stage_name,
                        completed_stages: update.completed_stages,
                        total_stages: update.total_stages,
                    });
                })?;

        self.finalize_live_post_migration_hydration(
            &request.current_system_locales,
            now_ms,
            cancel,
        )?;
        self.settle_resumed_migration(
            was_complete,
            request.widgets_prefs_json.as_deref(),
            &mut report,
        )?;

        Ok(report.into())
    }

    /// Records that the user deleted `edition_id`, if it came from React Native, so that running
    /// the import again neither brings it back nor reports it as lost.
    pub(super) fn mark_migrated_tafseer_deleted(
        &self,
        edition_id: &str,
    ) -> Result<(), BayaanError> {
        let migrated = self.user_db.list_migrated_tafseer_editions()?;
        if migrated.iter().any(|ed| ed.identifier == edition_id) {
            self.user_db
                .set_migration_meta(&format!("{DELETED_TAFSEER_META_PREFIX}{edition_id}"), "1")?;
        }
        Ok(())
    }

    /// Translation counterpart of [`Self::mark_migrated_tafseer_deleted`].
    pub(super) fn mark_migrated_translation_deleted(
        &self,
        edition_id: &str,
    ) -> Result<(), BayaanError> {
        let migrated = self.user_db.list_migrated_translation_editions()?;
        if migrated.iter().any(|ed| ed.identifier == edition_id) {
            self.user_db.set_migration_meta(
                &format!("{DELETED_TRANSLATION_META_PREFIX}{edition_id}"),
                "1",
            )?;
        }
        Ok(())
    }

    /// Migrated tafseer editions, without those the user has deleted since.
    fn kept_migrated_tafseer_editions(&self) -> Result<Vec<MigratedTafseerEdition>, BayaanError> {
        let mut kept = Vec::new();
        for ed in self.user_db.list_migrated_tafseer_editions()? {
            let deleted_key = format!("{DELETED_TAFSEER_META_PREFIX}{}", ed.identifier);
            if self.user_db.get_migration_meta(&deleted_key)?.is_none() {
                kept.push(ed);
            }
        }
        Ok(kept)
    }

    /// Migrated translation editions, without those the user has deleted since.
    fn kept_migrated_translation_editions(
        &self,
    ) -> Result<Vec<MigratedTranslationEdition>, BayaanError> {
        let mut kept = Vec::new();
        for ed in self.user_db.list_migrated_translation_editions()? {
            let deleted_key = format!("{DELETED_TRANSLATION_META_PREFIX}{}", ed.identifier);
            if self.user_db.get_migration_meta(&deleted_key)?.is_none() {
                kept.push(ed);
            }
        }
        Ok(kept)
    }

    fn compute_live_content_sync_signature(&self) -> Result<Option<String>, BayaanError> {
        let ts_sig = self
            .user_db
            .migration_stage_checksum(bayaan_db::MigrationStage::TimestampsCache)?;
        let ed_sig = self
            .user_db
            .migration_stage_checksum(bayaan_db::MigrationStage::OfflineEditions)?;
        match (ts_sig, ed_sig) {
            (Some(t), Some(e)) => Ok(Some(format!("{t}:{e}"))),
            _ => Ok(None),
        }
    }

    /// Synchronizes migrated offline Tafaseer, Translations, and Surah Timestamps from
    /// `UserDb`'s staging tables into the live `TafseerEngine` (`tafaseer.db`), `TranslationEngine`
    /// (`translations.db`), and `LocalTimestampCacheDb` (`timestamps_v5.db`) with full FTS5
    /// indexing and strict acyclic lock discipline.
    ///
    /// Copies only what the live databases lack, so running it again restores lost content without
    /// touching the rest. Editions the user deleted stay deleted.
    ///
    /// Content the disk has no room for is left as not downloaded: it must not keep the user out
    /// of the app.
    fn sync_migrated_offline_content_to_live_engines(
        &self,
        now_ms: i64,
        cancel: &Option<Arc<FfiCancellationToken>>,
    ) -> Result<(), BayaanError> {
        check_cancelled(cancel)?;
        let expected_sig = self.compute_live_content_sync_signature()?;

        // 1. Live `LocalTimestampCacheDb` (`Application Support/Bayaan/timestamps_v5.db`)
        let cached_surahs = self.user_db.list_migrated_cached_surahs()?;
        if !cached_surahs.is_empty() {
            let mut payloads = Vec::with_capacity(cached_surahs.len());
            for meta in cached_surahs {
                let rows = self
                    .user_db
                    .list_migrated_ayah_timestamps_for_surah(&meta.rewayat_id, meta.surah_number)?;
                if !rows.is_empty() {
                    payloads.push((meta, rows));
                }
            }
            if !payloads.is_empty() {
                if let Err(e) = self.ensure_timestamps_cache_open() {
                    if !is_disk_full(&e) {
                        return Err(e);
                    }
                    self.user_db.skip_migrated_timestamps(&e.to_string())?;
                }
                let guard = read_lock(&self.timestamps_cache, "timestamps_cache")?;
                if let Some(cache_db) = guard.as_ref() {
                    let mut wrote_any = false;
                    for (meta, rows) in &payloads {
                        if cache_db.is_surah_cached(&meta.rewayat_id, meta.surah_number)? {
                            continue;
                        }
                        let raw_timings: Vec<RawAyahTiming> = rows
                            .iter()
                            .map(|r| RawAyahTiming {
                                surah: r.surah_number,
                                ayah: r.ayah_number,
                                timestamp_from_ms: r.timestamp_from_ms,
                                timestamp_to_ms: r.timestamp_to_ms,
                                duration_ms: r.duration_ms,
                            })
                            .collect();
                        match cache_db.write_surah_timings(
                            &meta.rewayat_id,
                            meta.surah_number,
                            &raw_timings,
                            &meta.source,
                            meta.fetched_at_ms,
                            meta.data_version,
                        ) {
                            Err(e) if is_disk_full(&e) => {
                                self.user_db.skip_migrated_timestamps(&e.to_string())?;
                                break;
                            }
                            written => written?,
                        }
                        wrote_any = true;
                    }
                    if wrote_any {
                        self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
                    }
                }
            }
        }
        check_cancelled(cancel)?;

        // 2. Live `TafseerEngine` (`Application Support/Bayaan/tafaseer.db` + FTS5)
        let taf_editions = self.kept_migrated_tafseer_editions()?;
        if !taf_editions.is_empty() {
            for ed in taf_editions {
                check_cancelled(cancel)?;
                let raw_verses = self
                    .user_db
                    .list_migrated_tafaseer_verses_for_edition(&ed.identifier)?;
                let mut verse_inputs = Vec::with_capacity(raw_verses.len());
                for row in raw_verses {
                    let Ok(vk) = VerseKey::new(row.surah_number, row.ayah_number) else {
                        continue;
                    };
                    verse_inputs.push(TafseerVerseInput {
                        verse_key: vk,
                        text_html: row.text,
                        group_verse_key: row.group_verse_key,
                        from_ayah: row.from_ayah,
                        to_ayah: row.to_ayah,
                    });
                }
                if verse_inputs.is_empty() {
                    continue;
                }
                let static_match = AVAILABLE_TAFASEER
                    .iter()
                    .find(|s| s.identifier == ed.identifier);
                let direction = match ed.direction.trim().to_ascii_lowercase().as_str() {
                    "ltr" => TextDirection::Ltr,
                    "rtl" => TextDirection::Rtl,
                    _ => direction_for_language(&ed.language),
                };
                let meta = TafseerEditionMeta {
                    identifier: ed.identifier.clone(),
                    name: if ed.name.trim().is_empty() {
                        static_match
                            .map(|s| s.name.to_owned())
                            .unwrap_or_else(|| ed.identifier.clone())
                    } else {
                        ed.name
                    },
                    english_name: if ed.english_name.trim().is_empty() {
                        static_match
                            .map(|s| s.english_name.to_owned())
                            .unwrap_or_else(|| ed.identifier.clone())
                    } else {
                        ed.english_name
                    },
                    author_name: static_match.map(|s| s.author_name.to_owned()),
                    language: if ed.language.trim().is_empty() {
                        static_match
                            .map(|s| s.language.to_owned())
                            .unwrap_or_else(|| "Arabic".to_owned())
                    } else {
                        ed.language
                    },
                    direction,
                };
                let dl_ms = if ed.downloaded_at_ms > 0 {
                    ed.downloaded_at_ms
                } else {
                    now_ms
                };
                let saved = self.ensure_tafseer().and_then(|()| {
                    let _writing = lock_state(&self.editions_write, "editions_write")?;
                    let guard = read_lock(&self.tafseer, "tafseer")?;
                    if let Some(engine) = guard.as_ref() {
                        let existing_count = engine.edition_verse_count(&ed.identifier)?;
                        // Also replaces an unfinished download of the same edition.
                        if !engine.is_installed(&ed.identifier)?
                            || existing_count.is_none_or(|n| (n as usize) < verse_inputs.len())
                        {
                            engine.save_tafseer_verses(&meta, &verse_inputs, dl_ms)?;
                        }
                    }
                    Ok(())
                });
                match saved {
                    Err(e) if is_disk_full(&e) => self.user_db.skip_migrated_edition(
                        "tafaseer.db",
                        &ed.identifier,
                        &e.to_string(),
                    )?,
                    other => other?,
                }
            }
        }
        check_cancelled(cancel)?;

        // 3. Live `TranslationEngine` (`Application Support/Bayaan/translations.db` + FTS5)
        let tr_editions = self.kept_migrated_translation_editions()?;
        if !tr_editions.is_empty() {
            for ed in tr_editions {
                check_cancelled(cancel)?;
                let raw_verses = self
                    .user_db
                    .list_migrated_translation_verses_for_edition(&ed.identifier)?;
                let bodies = self
                    .user_db
                    .list_migrated_translation_footnotes(&ed.identifier)?;
                // Only Quran Foundation text carries markup of its own kind.
                let qf = is_qf_translation_id(&ed.identifier);
                let mut verse_inputs = Vec::with_capacity(raw_verses.len());
                for row in raw_verses {
                    let Ok(vk) = VerseKey::new(row.surah_number, row.ayah_number) else {
                        continue;
                    };
                    let text = if qf {
                        normalize_qf_translation_markup(&row.text)
                    } else {
                        row.text
                    };
                    verse_inputs.push(TranslationVerseInput {
                        verse_key: vk,
                        footnotes: footnotes_of_verse(&text, &bodies),
                        text,
                    });
                }
                if verse_inputs.is_empty() {
                    continue;
                }
                let direction = match ed.direction.trim().to_ascii_lowercase().as_str() {
                    "rtl" => TextDirection::Rtl,
                    "ltr" => TextDirection::Ltr,
                    _ => direction_for_language(&ed.language),
                };
                let meta = TranslationEditionMeta {
                    identifier: ed.identifier.clone(),
                    name: if ed.name.trim().is_empty() {
                        ed.identifier.clone()
                    } else {
                        ed.name
                    },
                    english_name: if ed.english_name.trim().is_empty() {
                        ed.identifier.clone()
                    } else {
                        ed.english_name
                    },
                    language: if ed.language.trim().is_empty() {
                        "en".to_owned()
                    } else {
                        translation_language_code(&ed.language)
                    },
                    direction,
                };
                let dl_ms = if ed.downloaded_at_ms > 0 {
                    ed.downloaded_at_ms
                } else {
                    now_ms
                };
                let saved = self.ensure_translations().and_then(|()| {
                    let _writing = lock_state(&self.editions_write, "editions_write")?;
                    let guard = read_lock(&self.translations, "translations")?;
                    if let Some(engine) = guard.as_ref() {
                        let existing_count = engine.edition_verse_count(&ed.identifier)?;
                        if existing_count.is_none_or(|n| (n as usize) < verse_inputs.len()) {
                            engine.save_translation_verses(&meta, &verse_inputs, dl_ms)?;
                        }
                    }
                    Ok(())
                });
                match saved {
                    Err(e) if is_disk_full(&e) => self.user_db.skip_migrated_edition(
                        "translations.db",
                        &ed.identifier,
                        &e.to_string(),
                    )?,
                    other => other?,
                }
            }
        }

        if let Some(sig) = expected_sig {
            self.user_db
                .set_migration_meta(LIVE_CONTENT_SYNC_SIG_META_KEY, &sig)?;
        }
        Ok(())
    }

    /// Runs all post-migration live engine hydration steps shared identically by iOS and
    /// Android (`IR-AND-001`):
    /// 1. Live `TafseerEngine` / `TranslationEngine` / `LocalTimestampCacheDb` sync (BLOCKER-2)
    /// 2. Canonical `app:settings:v1` / `mushaf:session:v1` / `BayaanUI` pref hydration
    /// 3. Live `TimingNumberingService` reload from `timing-set-rewayah`
    /// 4. Mushaf reciter, repeat counts and paused queue of the RN players
    /// 5. Catalog `tasbih_daily_counts` target reconciliation when `AdhkarEngine` is available
    fn finalize_live_post_migration_hydration(
        &self,
        current_locales: &[String],
        now_ms: i64,
        cancel: &Option<Arc<FfiCancellationToken>>,
    ) -> Result<(), BayaanError> {
        self.sync_migrated_offline_content_to_live_engines(now_ms, cancel)?;

        // A later import runs while the app is in use and may save settings of its own.
        let migrated_language = {
            let _settings_guard = lock_state(&self.app_settings_lock, "app_settings")?;
            hydrate_canonical_settings_from_migrated_prefs(&self.user_db, current_locales, now_ms)?
        };
        if let Some(lang) = migrated_language {
            self.set_language(lang);
        }

        self.project_migrated_player_choices(now_ms)?;

        // Reload in-memory `TimingNumberingService` from the newly migrated `timing-set-rewayah` map.
        let refreshed_timing = hydrate_timing_numbering_service(&self.user_db);
        {
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            *svc = refreshed_timing;
        }

        // Reconcile migrated `adhkar.db` `dhikr_counts` against catalog repeat targets if available.
        let _ = self.ensure_adhkar();
        let targets = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            if guard.is_some() {
                Some(adhkar_default_tasbeeh_targets(guard.as_ref()))
            } else {
                None
            }
        };
        if let Some(target_map) = targets {
            let _ = self
                .user_db
                .reconcile_tasbih_targets_from_catalog(&target_map);
        }

        Ok(())
    }

    /// Carries the player choices saved by the RN app over to the preferences the native players
    /// read, unless the user has already made one here: the Mushaf reciter and repeat counts
    /// (`mushaf-player-store`).
    fn project_migrated_player_choices(&self, now_ms: i64) -> Result<(), BayaanError> {
        let set_if_absent = |key: &str, value: &str| -> Result<(), BayaanError> {
            if self.user_db.get_preference(key)?.is_none() {
                self.user_db.set_preference(key, value, now_ms)?;
            }
            Ok(())
        };
        let mushaf_player = self
            .user_db
            .get_preference("mushaf-player-store")?
            .and_then(|raw| serde_json::from_str::<serde_json::Value>(&raw).ok());
        let mushaf_state = mushaf_player.as_ref().and_then(|v| v.get("state"));
        for (saved_key, pref_key) in [
            ("savedVerseRepeatCount", "ui.mushafSavedVerseRepeatCount"),
            ("savedRangeRepeatCount", "ui.mushafSavedRangeRepeatCount"),
        ] {
            if let Some(count) = mushaf_state
                .and_then(|s| s.get(saved_key))
                .and_then(serde_json::Value::as_u64)
            {
                set_if_absent(pref_key, &count.to_string())?;
            }
        }

        // Without the catalogue there is nothing to resolve; that must not fail the import.
        let _ = self.ensure_reciters();
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref();
        if let Some((reciter, _)) = mushaf_state
            .and_then(|s| s.get("rewayatId"))
            .and_then(serde_json::Value::as_str)
            .and_then(|rewayat_id| catalog?.find_rewayat(rewayat_id))
        {
            set_if_absent("ui.mushafPlayerReciterId", &reciter.id)?;
        }
        Ok(())
    }

    /// Carries the paused main queue of the RN app (`player-store`) over to the session the iOS
    /// player restores, unless there is one already. Android keeps its queue under the same key in
    /// another shape and reads `player-store` itself, so this is for iOS only.
    fn project_migrated_main_queue(&self, now_ms: i64) -> Result<(), BayaanError> {
        // Without the catalogue there is nothing to resolve; that must not fail the import.
        let _ = self.ensure_reciters();
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref();
        if self
            .user_db
            .get_preference(MAIN_PLAYER_SESSION_PREF_KEY)?
            .is_none()
            && let Some(session) = self.user_db.build_rn_main_player_session(
                |reciter_id, rewayat_id, surah| {
                    catalog?.surah_audio_url(reciter_id, surah, rewayat_id).ok()
                },
                now_ms,
            )?
        {
            self.user_db
                .set_preference(MAIN_PLAYER_SESSION_PREF_KEY, &session, now_ms)?;
        }
        Ok(())
    }

    /// Notes that a run has started, until [`Self::settle_resumed_migration`] ends it: rows alone
    /// do not finish an import when the app is killed before the live settings are filled in.
    ///
    /// Returns whether an earlier run had already finished.
    fn begin_migration_run(&self) -> Result<bool, BayaanError> {
        let was_complete = self.is_rn_v2_migration_completed()?;
        if !was_complete {
            self.user_db
                .set_migration_meta(LIVE_HYDRATION_META_KEY, LIVE_HYDRATION_PENDING)?;
        }
        Ok(was_complete)
    }

    /// Settles what an earlier run of the import left open.
    ///
    /// - A run that was interrupted may have added the widget's queued taps to the counts without
    ///   the app getting to clear the queue. They are reported as drained, so that it does now.
    /// - Once a run has finished, the live databases hold the offline content and the user may
    ///   have deleted some of it since. The staging copies must not make that look like a loss.
    fn settle_resumed_migration(
        &self,
        was_complete: bool,
        widget_json: Option<&str>,
        report: &mut bayaan_db::RnV2FullMigrationReport,
    ) -> Result<(), BayaanError> {
        if was_complete {
            return self.user_db.clear_migrated_offline_staging();
        }
        if report.widget_pending_tasbeeh_drained == 0
            && let Some(json) = widget_json
        {
            report.widget_pending_tasbeeh_drained =
                self.user_db.count_applied_pending_tasbeeh(json)?;
        }
        self.user_db
            .set_migration_meta(LIVE_HYDRATION_META_KEY, "done")
    }

    /// Verifies that every migrated offline tafseer edition, translation edition, and cached surah
    /// timestamp is actually readable from the live `TafseerEngine`, `TranslationEngine`, and
    /// `LocalTimestampCacheDb` (preventing false-positive `passed == true` if live engines lack data).
    ///
    /// Once the import is verified, the staging copies this compares with are removed: they are a
    /// second copy of the text, and what is missing from the live databases later was deleted by
    /// the user.
    fn verify_live_migrated_content(
        &self,
        report: &mut bayaan_db::MigrationVerificationReport,
    ) -> Result<(), BayaanError> {
        if !report.migration_completed {
            return Ok(());
        }

        // 1. Live `LocalTimestampCacheDb` check
        let cached_surahs = self.user_db.list_migrated_cached_surahs()?;
        if !cached_surahs.is_empty() {
            let mut expected_surahs = Vec::with_capacity(cached_surahs.len());
            for meta in cached_surahs {
                let rows = self
                    .user_db
                    .list_migrated_ayah_timestamps_for_surah(&meta.rewayat_id, meta.surah_number)?;
                if !rows.is_empty() {
                    expected_surahs.push((meta.rewayat_id, meta.surah_number, rows.len()));
                }
            }
            if !expected_surahs.is_empty() {
                let guard = read_lock(&self.timestamps_cache, "timestamps_cache")?;
                match guard.as_ref() {
                    None => {
                        report.passed = false;
                        report.mismatches.push(format!(
                            "live timestamps_v5.db is not open ({} migrated cached surahs missing)",
                            expected_surahs.len()
                        ));
                    }
                    Some(cache_db) => {
                        for (rewayat_id, surah_num, expected_len) in expected_surahs {
                            match cache_db.get_surah_timings(&rewayat_id, surah_num)? {
                                Some(cached) if cached.timings.len() >= expected_len => {}
                                Some(cached) => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live timestamps_v5.db ({rewayat_id}, surah {surah_num}): expected >= {expected_len} ayahs, got {}",
                                        cached.timings.len()
                                    ));
                                }
                                None => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live timestamps_v5.db missing migrated cached surah ({rewayat_id}, surah {surah_num})"
                                    ));
                                }
                            }
                        }
                    }
                }
            }
        }

        // 2. Live `TafseerEngine` check
        let taf_editions = self.kept_migrated_tafseer_editions()?;
        if !taf_editions.is_empty() {
            let mut expected_taf = Vec::with_capacity(taf_editions.len());
            for ed in taf_editions {
                let valid_count = self
                    .user_db
                    .list_migrated_tafaseer_verses_for_edition(&ed.identifier)?
                    .into_iter()
                    .filter(|r| VerseKey::new(r.surah_number, r.ayah_number).is_ok())
                    .count();
                if valid_count > 0 {
                    expected_taf.push((ed.identifier, valid_count));
                }
            }
            if !expected_taf.is_empty() {
                self.ensure_tafseer()?;
                let guard = read_lock(&self.tafseer, "tafseer")?;
                match guard.as_ref() {
                    None => {
                        report.passed = false;
                        report.mismatches.push(format!(
                            "live tafaseer.db is not open ({} migrated tafseer editions missing)",
                            expected_taf.len()
                        ));
                    }
                    Some(engine) => {
                        for (edition_id, expected_count) in expected_taf {
                            match engine.edition_verse_count(&edition_id)? {
                                Some(live_count) if (live_count as usize) >= expected_count => {}
                                Some(live_count) => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live tafaseer.db edition '{edition_id}': expected >= {expected_count} verses, got {live_count}"
                                    ));
                                }
                                None => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live tafaseer.db missing migrated edition '{edition_id}'"
                                    ));
                                }
                            }
                        }
                    }
                }
            }
        }

        // 3. Live `TranslationEngine` check
        let tr_editions = self.kept_migrated_translation_editions()?;
        if !tr_editions.is_empty() {
            let mut expected_tr = Vec::with_capacity(tr_editions.len());
            for ed in tr_editions {
                let valid_count = self
                    .user_db
                    .list_migrated_translation_verses_for_edition(&ed.identifier)?
                    .into_iter()
                    .filter(|r| VerseKey::new(r.surah_number, r.ayah_number).is_ok())
                    .count();
                if valid_count > 0 {
                    expected_tr.push((ed.identifier, valid_count));
                }
            }
            if !expected_tr.is_empty() {
                self.ensure_translations()?;
                let guard = read_lock(&self.translations, "translations")?;
                match guard.as_ref() {
                    None => {
                        report.passed = false;
                        report.mismatches.push(format!(
                            "live translations.db is not open ({} migrated translation editions missing)",
                            expected_tr.len()
                        ));
                    }
                    Some(engine) => {
                        for (edition_id, expected_count) in expected_tr {
                            match engine.edition_verse_count(&edition_id)? {
                                Some(live_count) if (live_count as usize) >= expected_count => {}
                                Some(live_count) => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live translations.db edition '{edition_id}': expected >= {expected_count} verses, got {live_count}"
                                    ));
                                }
                                None => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live translations.db missing migrated edition '{edition_id}'"
                                    ));
                                }
                            }
                        }
                    }
                }
            }
        }

        if report.passed {
            self.user_db.clear_migrated_offline_staging()?;
        }
        Ok(())
    }
}
