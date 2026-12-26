//! Bookmarks, notes, highlights, playlists, favourites, history, khatmah, uploads and offline packs.

use std::collections::BTreeSet;

use bayaan_db::ListeningHistoryEntry;
use bayaan_models::{AudioSourceKind, BayaanError, Bookmark, VerseHighlight, VerseKey, VerseNote};

use crate::types::{FfiReadingProgress, FfiUserDataDomain};
use crate::user_v2_types::{
    FfiCustomReciter, FfiDownloadPackKind, FfiDownloadPackRecord, FfiDownloadStatus,
    FfiDownloadStorageSummary, FfiFavoriteDhikr, FfiFavoriteReciter, FfiFavoriteSurah,
    FfiHighlightColor, FfiKhatmahDailyLog, FfiKhatmahPlan, FfiKhatmahPlanSummary,
    FfiListeningHistoryEntry, FfiPlaylistTrack, FfiReadingStats, FfiUserPlaylist, FfiUserUpload,
};

use super::{BayaanEngine, current_unix_ms, lock_state};

/// Preference holding the loaded tracks whose Continue Listening card the user dismissed
/// (`dismissedKey` in RN's `recentlyPlayedStore.ts`): `"{reciter_id}:{surah}"`, or `"upload:{id}"`
/// for an upload. It is saved, because the player restores the same track on the next launch.
const DISMISSED_TRACKS_PREF_KEY: &str = "player.recently_played_dismissed_key";

#[uniffi::export]
impl BayaanEngine {
    // ── Flat Bookmarks, Notes, Highlights & Reading Progress ────────────────

    /// Adds or updates a verse bookmark (strictly flat; zero bookmark folders).
    pub fn add_bookmark(&self, bookmark: Bookmark) -> Result<(), BayaanError> {
        self.user_db.add_bookmark(&bookmark)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Bookmarks]);
        Ok(())
    }

    /// Removes the bookmark for `verse_key`.
    pub fn remove_bookmark(&self, verse_key: VerseKey) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_bookmark(verse_key)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Bookmarks]);
        }
        Ok(removed)
    }

    /// Lists all saved bookmarks ordered newest-first.
    pub fn list_bookmarks(&self) -> Result<Vec<Bookmark>, BayaanError> {
        self.user_db.list_bookmarks()
    }

    /// Inserts or updates a verse reflection note.
    pub fn upsert_note(&self, note: VerseNote) -> Result<(), BayaanError> {
        self.user_db.upsert_note(&note)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Notes]);
        Ok(())
    }

    /// Retrieves a single note by its `id`.
    pub fn get_note(&self, id: String) -> Result<Option<VerseNote>, BayaanError> {
        self.user_db.get_note(&id)
    }

    /// Returns all notes attached to `verse_key`.
    pub fn notes_for_verse(&self, verse_key: VerseKey) -> Result<Vec<VerseNote>, BayaanError> {
        self.user_db.notes_for_verse(verse_key)
    }

    /// Returns all notes in `surah` (`1..=114`).
    pub fn notes_for_surah(&self, surah: u16) -> Result<Vec<VerseNote>, BayaanError> {
        self.user_db.notes_for_surah(surah)
    }

    /// Returns the number of notes attached to `verse_key`.
    pub fn notes_count_for_verse(&self, verse_key: VerseKey) -> Result<u32, BayaanError> {
        self.user_db.notes_count_for_verse(verse_key)
    }

    /// Lists all reflection notes newest-first.
    pub fn list_notes(&self) -> Result<Vec<VerseNote>, BayaanError> {
        self.user_db.list_notes()
    }

    /// Searches reflection notes by body or tags (case-insensitive substring match).
    pub fn search_notes(&self, query: String) -> Result<Vec<VerseNote>, BayaanError> {
        self.user_db.search_notes(&query)
    }

    /// Deletes a note by `id`.
    pub fn delete_note(&self, id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_note(&id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Notes]);
        }
        Ok(deleted)
    }

    /// Inserts or updates a verse/word highlight with optional `page_number`.
    pub fn upsert_highlight(
        &self,
        highlight: VerseHighlight,
        page_number: Option<u16>,
    ) -> Result<(), BayaanError> {
        self.user_db.upsert_highlight(&highlight, page_number)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Highlights]);
        Ok(())
    }

    /// Sets or updates a verse highlight using one of Bayaan's 5 canonical highlight colors.
    pub fn set_verse_highlight_color(
        &self,
        id: String,
        verse_key: VerseKey,
        color: FfiHighlightColor,
        page_number: Option<u16>,
        now_ms: i64,
    ) -> Result<VerseHighlight, BayaanError> {
        let hl = self.user_db.set_verse_highlight_color(
            &id,
            verse_key,
            color.into(),
            page_number,
            now_ms,
        )?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Highlights]);
        Ok(hl)
    }

    /// Lists all highlights matching one of the 5 canonical colors.
    pub fn highlights_by_color(
        &self,
        color: FfiHighlightColor,
    ) -> Result<Vec<VerseHighlight>, BayaanError> {
        self.user_db.highlights_by_color(color.into())
    }

    /// Lists all highlights belonging to `verse_key`.
    pub fn highlights_for_verse(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<VerseHighlight>, BayaanError> {
        self.user_db.highlights_for_verse(verse_key)
    }

    /// Lists all highlights belonging to `surah` (`1..=114`).
    pub fn highlights_for_surah(&self, surah: u16) -> Result<Vec<VerseHighlight>, BayaanError> {
        self.user_db.highlights_for_surah(surah)
    }

    /// Lists all highlights on `page_number`.
    pub fn highlights_for_page(
        &self,
        page_number: u16,
    ) -> Result<Vec<VerseHighlight>, BayaanError> {
        self.user_db.highlights_for_page(page_number)
    }

    /// Deletes a highlight by `id`.
    pub fn delete_highlight(&self, id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_highlight(&id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Highlights]);
        }
        Ok(deleted)
    }

    /// Deletes all highlights attached to `verse_key`.
    pub fn delete_highlights_for_verse(&self, verse_key: VerseKey) -> Result<u32, BayaanError> {
        let count = self.user_db.delete_highlights_for_verse(verse_key)?;
        if count > 0 {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Highlights]);
        }
        Ok(count.min(u32::MAX as usize) as u32)
    }

    /// Persists reading position and Khatm completion state.
    pub fn save_reading_progress(&self, progress: FfiReadingProgress) -> Result<(), BayaanError> {
        self.user_db.save_reading_progress(&progress.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Settings]);
        Ok(())
    }

    /// Loads reading progress for profile `id` (e.g. `"default"`).
    pub fn get_reading_progress(
        &self,
        id: String,
    ) -> Result<Option<FfiReadingProgress>, BayaanError> {
        Ok(self.user_db.get_reading_progress(&id)?.map(Into::into))
    }

    // ── Playlists CRUD + Tracks ─────────────────────────────────────────────

    /// Creates a user audio playlist.
    pub fn create_playlist(&self, playlist: FfiUserPlaylist) -> Result<(), BayaanError> {
        self.user_db.create_playlist(&playlist.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        Ok(())
    }

    /// Updates a playlist's name, description, and accent color.
    pub fn update_playlist(
        &self,
        playlist_id: String,
        name: String,
        description: Option<String>,
        color: String,
        updated_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        let updated = self.user_db.update_playlist(
            &playlist_id,
            &name,
            description.as_deref(),
            &color,
            updated_at_ms,
        )?;
        if updated {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        }
        Ok(updated)
    }

    /// Deletes a playlist and all of its tracks.
    pub fn delete_playlist(&self, playlist_id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_playlist(&playlist_id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        }
        Ok(deleted)
    }

    /// Retrieves a single playlist by ID.
    pub fn get_playlist(
        &self,
        playlist_id: String,
    ) -> Result<Option<FfiUserPlaylist>, BayaanError> {
        Ok(self.user_db.get_playlist(&playlist_id)?.map(Into::into))
    }

    /// Lists all user playlists with track counts.
    pub fn list_playlists(&self) -> Result<Vec<FfiUserPlaylist>, BayaanError> {
        Ok(self
            .user_db
            .list_playlists()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Adds a track (reciter surah or user upload) to a playlist.
    pub fn add_playlist_track(&self, track: FfiPlaylistTrack) -> Result<(), BayaanError> {
        self.user_db.add_playlist_track(&track.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        Ok(())
    }

    /// Removes a track item from a playlist by `item_id`.
    pub fn remove_playlist_item(&self, item_id: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_playlist_item(&item_id)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        }
        Ok(removed)
    }

    /// Lists all tracks in `playlist_id` ordered by `order_index ASC`.
    pub fn list_playlist_tracks(
        &self,
        playlist_id: String,
    ) -> Result<Vec<FfiPlaylistTrack>, BayaanError> {
        Ok(self
            .user_db
            .list_playlist_tracks(&playlist_id)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Reorders playlist items according to `ordered_item_ids`.
    pub fn reorder_playlist_items(
        &self,
        playlist_id: String,
        ordered_item_ids: Vec<String>,
        updated_at_ms: i64,
    ) -> Result<(), BayaanError> {
        let refs: Vec<&str> = ordered_item_ids.iter().map(String::as_str).collect();
        self.user_db
            .reorder_playlist_items(&playlist_id, &refs, updated_at_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        Ok(())
    }

    // ── Favorites (Reciters, Surahs, Adhkar) ────────────────────────────────

    pub fn add_favorite_reciter(&self, fav: FfiFavoriteReciter) -> Result<(), BayaanError> {
        self.user_db.add_favorite_reciter(&fav.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::FavoriteReciters]);
        Ok(())
    }

    pub fn remove_favorite_reciter(&self, reciter_id: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_favorite_reciter(&reciter_id)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::FavoriteReciters]);
        }
        Ok(removed)
    }

    pub fn toggle_favorite_reciter(
        &self,
        reciter_id: String,
        rewayat_id: Option<String>,
        now_ms: i64,
    ) -> Result<bool, BayaanError> {
        let now_fav =
            self.user_db
                .toggle_favorite_reciter(&reciter_id, rewayat_id.as_deref(), now_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::FavoriteReciters]);
        Ok(now_fav)
    }

    pub fn is_favorite_reciter(&self, reciter_id: String) -> Result<bool, BayaanError> {
        self.user_db.is_favorite_reciter(&reciter_id)
    }

    pub fn list_favorite_reciters(&self) -> Result<Vec<FfiFavoriteReciter>, BayaanError> {
        Ok(self
            .user_db
            .list_favorite_reciters()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn add_favorite_surah(&self, fav: FfiFavoriteSurah) -> Result<(), BayaanError> {
        self.user_db.add_favorite_surah(&fav.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::LovedTracks]);
        Ok(())
    }

    pub fn remove_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
    ) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_favorite_surah(
            surah_number,
            reciter_id.as_deref(),
            rewayat_id.as_deref(),
        )?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::LovedTracks]);
        }
        Ok(removed)
    }

    pub fn toggle_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
        user_recitation_id: Option<String>,
        now_ms: i64,
    ) -> Result<bool, BayaanError> {
        let now_fav = self.user_db.toggle_favorite_surah(
            surah_number,
            reciter_id.as_deref(),
            rewayat_id.as_deref(),
            user_recitation_id.as_deref(),
            now_ms,
        )?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::LovedTracks]);
        Ok(now_fav)
    }

    pub fn is_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
    ) -> Result<bool, BayaanError> {
        self.user_db
            .is_favorite_surah(surah_number, reciter_id.as_deref(), rewayat_id.as_deref())
    }

    pub fn list_favorite_surahs(&self) -> Result<Vec<FfiFavoriteSurah>, BayaanError> {
        Ok(self
            .user_db
            .list_favorite_surahs()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn add_favorite_dhikr(
        &self,
        dhikr_id: String,
        created_at_ms: i64,
    ) -> Result<(), BayaanError> {
        self.user_db.add_favorite_dhikr(&dhikr_id, created_at_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(())
    }

    pub fn remove_favorite_dhikr(&self, dhikr_id: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_favorite_dhikr(&dhikr_id)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        }
        Ok(removed)
    }

    pub fn toggle_favorite_dhikr(
        &self,
        dhikr_id: String,
        now_ms: i64,
    ) -> Result<bool, BayaanError> {
        let now_fav = self.user_db.toggle_favorite_dhikr(&dhikr_id, now_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(now_fav)
    }

    pub fn is_favorite_dhikr(&self, dhikr_id: String) -> Result<bool, BayaanError> {
        self.user_db.is_favorite_dhikr(&dhikr_id)
    }

    pub fn list_favorite_adhkar(&self) -> Result<Vec<FfiFavoriteDhikr>, BayaanError> {
        Ok(self
            .user_db
            .list_favorite_adhkar()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    // ── Listening History ───────────────────────────────────────────────────

    // @ai-start
    pub fn record_listening_history(
        &self,
        entry: FfiListeningHistoryEntry,
        increment_plays: bool,
    ) -> Result<(), BayaanError> {
        if self.save_listening_history(&entry.into(), increment_plays)? {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecentlyPlayed]);
        }
        Ok(())
    }

    pub fn update_listening_position(
        &self,
        reciter_id: String,
        rewayat_id: Option<String>,
        surah_number: u16,
        position_ms: u64,
        duration_ms: u64,
        updated_at_ms: i64,
    ) -> Result<(), BayaanError> {
        let entry = ListeningHistoryEntry {
            id: format!(
                "{reciter_id}:{}:{surah_number}",
                rewayat_id.as_deref().unwrap_or("")
            ),
            reciter_id,
            rewayat_id,
            surah_number: Some(surah_number),
            position_ms,
            duration_ms,
            is_user_upload: false,
            user_recitation_id: None,
            title_override: None,
            artist_override: None,
            play_count: 1,
            updated_at_ms,
        };
        self.save_listening_history(&entry, false)?;
        Ok(())
    }
    // @ai-end

    pub fn last_listened(&self) -> Result<Option<FfiListeningHistoryEntry>, BayaanError> {
        Ok(self.user_db.last_listened()?.map(Into::into))
    }

    pub fn list_listening_history(
        &self,
        limit: u32,
    ) -> Result<Vec<FfiListeningHistoryEntry>, BayaanError> {
        Ok(self
            .user_db
            .list_listening_history(limit)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    // @ai-start
    pub fn remove_listening_history_entry(&self, id: String) -> Result<bool, BayaanError> {
        let loaded = self.loaded_track_keys()?;
        let removed = {
            let _history_guard = lock_state(&self.app_settings_lock, "app_settings")?;
            let key = self
                .listening_history_row(&id)?
                .as_ref()
                .and_then(track_key);
            if let Some(key) = key.filter(|key| loaded.contains(key)) {
                let mut dismissed = self.dismissed_tracks()?;
                dismissed.insert(key);
                self.set_dismissed_tracks(&dismissed)?;
            }
            self.user_db.remove_listening_history_entry(&id)?
        };
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecentlyPlayed]);
        }
        Ok(removed)
    }

    pub fn clear_listening_history(&self) -> Result<u32, BayaanError> {
        let loaded = self.loaded_track_keys()?;
        let count = {
            let _history_guard = lock_state(&self.app_settings_lock, "app_settings")?;
            self.set_dismissed_tracks(&loaded)?;
            self.user_db.clear_listening_history()?
        };
        if count > 0 {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecentlyPlayed]);
        }
        Ok(count.min(u32::MAX as usize) as u32)
    }
    // @ai-end

    // ── Khatmah Plans & Reading Stats (Existing Android/DB API Retained) ────

    pub fn upsert_khatmah_plan(&self, plan: FfiKhatmahPlan) -> Result<(), BayaanError> {
        self.user_db.upsert_khatmah_plan(&plan.into())
    }

    pub fn get_khatmah_plan(&self, id: String) -> Result<Option<FfiKhatmahPlan>, BayaanError> {
        Ok(self.user_db.get_khatmah_plan(&id)?.map(Into::into))
    }

    pub fn list_khatmah_plans(
        &self,
        active_only: bool,
    ) -> Result<Vec<FfiKhatmahPlan>, BayaanError> {
        Ok(self
            .user_db
            .list_khatmah_plans(active_only)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn delete_khatmah_plan(&self, plan_id: String) -> Result<bool, BayaanError> {
        self.user_db.delete_khatmah_plan(&plan_id)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn log_khatmah_reading(
        &self,
        log_id: String,
        plan_id: String,
        date_ymd: String,
        from_page: u16,
        to_page: u16,
        duration_ms: u64,
        logged_at_ms: i64,
    ) -> Result<FfiKhatmahPlanSummary, BayaanError> {
        self.user_db
            .log_khatmah_reading(
                &log_id,
                &plan_id,
                &date_ymd,
                from_page,
                to_page,
                duration_ms,
                logged_at_ms,
            )
            .map(Into::into)
    }

    pub fn list_khatmah_logs(
        &self,
        plan_id: String,
    ) -> Result<Vec<FfiKhatmahDailyLog>, BayaanError> {
        Ok(self
            .user_db
            .list_khatmah_logs(&plan_id)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn khatmah_plan_summary(
        &self,
        plan_id: String,
        today_ymd: String,
    ) -> Result<Option<FfiKhatmahPlanSummary>, BayaanError> {
        Ok(self
            .user_db
            .khatmah_plan_summary(&plan_id, &today_ymd)?
            .map(Into::into))
    }

    pub fn reading_stats(&self, today_ymd: String) -> Result<FfiReadingStats, BayaanError> {
        self.user_db.reading_stats(&today_ymd).map(Into::into)
    }

    // ── User Audio Uploads & Custom Reciters ────────────────────────────────

    pub fn upsert_custom_reciter(&self, reciter: FfiCustomReciter) -> Result<(), BayaanError> {
        self.user_db.upsert_custom_reciter(&reciter.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Uploads]);
        Ok(())
    }

    pub fn list_custom_reciters(&self) -> Result<Vec<FfiCustomReciter>, BayaanError> {
        Ok(self
            .user_db
            .list_custom_reciters()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn delete_custom_reciter(&self, id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_custom_reciter(&id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Uploads]);
        }
        Ok(deleted)
    }

    pub fn upsert_user_upload(&self, upload: FfiUserUpload) -> Result<(), BayaanError> {
        self.user_db.upsert_user_upload(&upload.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Uploads]);
        Ok(())
    }

    pub fn get_user_upload(&self, id: String) -> Result<Option<FfiUserUpload>, BayaanError> {
        Ok(self.user_db.get_user_upload(&id)?.map(Into::into))
    }

    pub fn list_user_uploads(&self) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_user_uploads()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn list_user_uploads_by_surah(
        &self,
        surah_number: u16,
    ) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_user_uploads_by_surah(surah_number)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn list_user_uploads_by_reciter(
        &self,
        reciter_id: String,
    ) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_user_uploads_by_reciter(&reciter_id)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn delete_user_upload(&self, id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_user_upload(&id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Uploads]);
        }
        Ok(deleted)
    }

    // ── Offline Download Pack Registry (`UserDb`) ───────────────────────────

    pub fn upsert_download_pack(&self, record: FfiDownloadPackRecord) -> Result<(), BayaanError> {
        self.user_db.upsert_download_pack(&record.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        Ok(())
    }

    pub fn update_download_progress(
        &self,
        pack_id: String,
        status: FfiDownloadStatus,
        bytes_downloaded: u64,
        total_bytes: u64,
        error_message: Option<String>,
        updated_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        self.user_db.update_download_progress(
            &pack_id,
            status.into(),
            bytes_downloaded,
            total_bytes,
            error_message.as_deref(),
            updated_at_ms,
        )
    }

    pub fn mark_download_completed(
        &self,
        pack_id: String,
        local_path: String,
        total_bytes: u64,
        sha256: Option<String>,
        updated_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        let ok = self.user_db.mark_download_completed(
            &pack_id,
            &local_path,
            total_bytes,
            sha256.as_deref(),
            updated_at_ms,
        )?;
        if ok {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        }
        Ok(ok)
    }

    pub fn get_download_pack(
        &self,
        pack_id: String,
    ) -> Result<Option<FfiDownloadPackRecord>, BayaanError> {
        Ok(self.user_db.get_download_pack(&pack_id)?.map(Into::into))
    }

    pub fn list_download_packs(
        &self,
        kind: Option<FfiDownloadPackKind>,
        status: Option<FfiDownloadStatus>,
    ) -> Result<Vec<FfiDownloadPackRecord>, BayaanError> {
        Ok(self
            .user_db
            .list_download_packs(kind.map(Into::into), status.map(Into::into))?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn delete_download_pack(&self, pack_id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_download_pack(&pack_id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        }
        Ok(deleted)
    }

    pub fn download_storage_summary(&self) -> Result<FfiDownloadStorageSummary, BayaanError> {
        self.user_db.download_storage_summary().map(Into::into)
    }
}

// @ai-start
/// The track a history row belongs to, as [`DISMISSED_TRACKS_PREF_KEY`] names it.
fn track_key(entry: &ListeningHistoryEntry) -> Option<String> {
    match (&entry.user_recitation_id, entry.surah_number) {
        (Some(upload_id), _) if entry.is_user_upload => Some(format!("upload:{upload_id}")),
        (_, Some(surah)) => Some(format!("{}:{surah}", entry.reciter_id)),
        _ => None,
    }
}

impl BayaanEngine {
    /// Saves a history row, unless that would bring back a card the user dismissed. Returns
    /// whether it saved.
    ///
    /// A loaded track goes on reporting its position, on each tick and whenever the app is left,
    /// even while it is paused. After the user clears the list or removes that track's card, its
    /// reports only update a row that is still there. A report from another track, or a new play,
    /// ends this.
    fn save_listening_history(
        &self,
        entry: &ListeningHistoryEntry,
        increment_plays: bool,
    ) -> Result<bool, BayaanError> {
        // Held until the row is written, so that a report cannot slip in behind a clear.
        let _history_guard = lock_state(&self.app_settings_lock, "app_settings")?;
        let dismissed = self.dismissed_tracks()?;
        let is_dismissed =
            !increment_plays && track_key(entry).is_some_and(|key| dismissed.contains(&key));
        if is_dismissed && self.listening_history_row(&entry.id)?.is_none() {
            return Ok(false);
        }
        self.user_db
            .settle_listening_history_from_the_future(current_unix_ms())?;
        self.user_db
            .record_listening_history(entry, increment_plays)?;
        if !is_dismissed && !dismissed.is_empty() {
            self.user_db.delete_preference(DISMISSED_TRACKS_PREF_KEY)?;
        }
        Ok(true)
    }

    fn listening_history_row(
        &self,
        id: &str,
    ) -> Result<Option<ListeningHistoryEntry>, BayaanError> {
        let rows = self.user_db.list_listening_history(u32::MAX)?;
        Ok(rows.into_iter().find(|row| row.id == id))
    }

    fn dismissed_tracks(&self) -> Result<BTreeSet<String>, BayaanError> {
        let Some(json) = self.user_db.get_preference(DISMISSED_TRACKS_PREF_KEY)? else {
            return Ok(BTreeSet::new());
        };
        // The RN import stores the one key that RN keeps as a plain JSON string.
        Ok(serde_json::from_str(&json)
            .or_else(|_| serde_json::from_str::<String>(&json).map(|key| BTreeSet::from([key])))
            .unwrap_or_default())
    }

    fn set_dismissed_tracks(&self, keys: &BTreeSet<String>) -> Result<(), BayaanError> {
        if keys.is_empty() {
            self.user_db.delete_preference(DISMISSED_TRACKS_PREF_KEY)?;
            return Ok(());
        }
        let json = serde_json::to_string(keys).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to serialize dismissed tracks: {e}"),
        })?;
        self.user_db
            .set_preference(DISMISSED_TRACKS_PREF_KEY, &json, current_unix_ms())
    }

    /// The keys the loaded tracks report under: the main queue's track, and the mushaf's, which
    /// Android reports too. An upload has two, because Android reports it as a recitation of the
    /// reciter and surah it is tagged with.
    fn loaded_track_keys(&self) -> Result<BTreeSet<String>, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        let main_track = audio
            .queue_for(AudioSourceKind::Main)
            .and_then(|(queue, _)| queue.current_track().cloned());
        let mut keys = BTreeSet::new();
        for track in main_track
            .into_iter()
            .chain(audio.playback_state().current_track)
        {
            if let Some(upload_id) = track
                .id
                .strip_prefix("upload-")
                .or_else(|| track.id.strip_prefix("upload:"))
            {
                keys.insert(format!("upload:{upload_id}"));
            }
            if let (Some(reciter_id), Some(surah)) = (track.reciter_id, track.surah) {
                keys.insert(format!("{reciter_id}:{surah}"));
            }
        }
        let mushaf = audio.mushaf_player();
        if mushaf.is_active()
            && let Some(reciter_id) = mushaf.reciter_id()
        {
            keys.insert(format!("{reciter_id}:{}", mushaf.current_surah()));
        }
        Ok(keys)
    }
}
// @ai-end
