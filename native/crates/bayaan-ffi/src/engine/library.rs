//! Bookmarks, notes, highlights, playlists, favourites, history, khatmah, uploads and offline packs.

use bayaan_models::{BayaanError, Bookmark, VerseHighlight, VerseKey, VerseNote};

use crate::types::{FfiReadingProgress, FfiUserDataDomain};
use crate::user_v2_types::{
    FfiCustomReciter, FfiDownloadPackKind, FfiDownloadPackRecord, FfiDownloadStatus,
    FfiDownloadStorageSummary, FfiFavoriteDhikr, FfiFavoriteReciter, FfiFavoriteSurah,
    FfiHighlightColor, FfiKhatmahDailyLog, FfiKhatmahPlan, FfiKhatmahPlanSummary,
    FfiListeningHistoryEntry, FfiPlaylistTrack, FfiReadingStats, FfiUserPlaylist, FfiUserUpload,
};

use super::BayaanEngine;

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

    pub fn record_listening_history(
        &self,
        entry: FfiListeningHistoryEntry,
        increment_plays: bool,
    ) -> Result<(), BayaanError> {
        self.user_db
            .record_listening_history(&entry.into(), increment_plays)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::RecentlyPlayed]);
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
        self.user_db.update_listening_position(
            &reciter_id,
            rewayat_id.as_deref(),
            surah_number,
            position_ms,
            duration_ms,
            updated_at_ms,
        )
    }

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

    pub fn remove_listening_history_entry(&self, id: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_listening_history_entry(&id)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecentlyPlayed]);
        }
        Ok(removed)
    }

    pub fn clear_listening_history(&self) -> Result<u32, BayaanError> {
        let count = self.user_db.clear_listening_history()?;
        if count > 0 {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecentlyPlayed]);
        }
        Ok(count.min(u32::MAX as usize) as u32)
    }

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
