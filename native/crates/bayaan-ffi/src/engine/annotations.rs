//! Bookmarks, notes, highlights, collection counts and playlist checks.

use bayaan_db::{pick_next_playlist_color, validate_playlist_name};
use bayaan_models::{BayaanError, RewayahId};

use crate::engine::BayaanEngine;
use crate::types::{
    FfiAnnotatedHighlight, FfiAnnotationBatchChanges, FfiCollectionCounts, FfiFlatBookmark,
    FfiMultiVerseNote, FfiReciterRemapReport, FfiSurahAnnotationsBundle, FfiUnitAnnotationMarks,
    FfiUserDataDomain,
};
use crate::user_v2_types::FfiPlaylistTrack;

use super::surah_lists::clamp_u32;

#[uniffi::export]
impl BayaanEngine {
    // ════════════════════════════════════════════════════════════════════════
    // M7: Flat Bookmarks, 5-Color Highlights, Multi-Verse Notes, Collection,
    //     Loved Isolation, Playlists, Downloads UI/Storage & Uploads/ShareExt
    // ════════════════════════════════════════════════════════════════════════

    /// Idempotently inserts a flat bookmark anchored by Hafs `"S:A"` or `"S:A:W"` (zero folders).
    pub fn add_flat_bookmark(&self, bookmark: FfiFlatBookmark) -> Result<bool, BayaanError> {
        let inserted = self.user_db.add_flat_bookmark(&bookmark.into())?;
        if inserted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Bookmarks]);
        }
        Ok(inserted)
    }

    /// Removes a flat bookmark by its Hafs storage anchor (`"S:A"` or `"S:A:W"`).
    pub fn remove_flat_bookmark(&self, anchor: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_flat_bookmark(&anchor)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Bookmarks]);
        }
        Ok(removed)
    }

    /// Returns `true` if `anchor` (`"S:A"` or `"S:A:W"`) is bookmarked.
    pub fn is_flat_bookmarked(&self, anchor: String) -> Result<bool, BayaanError> {
        self.user_db.is_flat_bookmarked(&anchor)
    }

    /// Lists all flat bookmarks ordered newest-first (`ORDER BY created_at_ms DESC`).
    pub fn list_flat_bookmarks(&self) -> Result<Vec<FfiFlatBookmark>, BayaanError> {
        Ok(self
            .user_db
            .list_flat_bookmarks()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Lists all flat bookmarks inside `surah` (`1..=114`).
    pub fn flat_bookmarks_for_surah(
        &self,
        surah: u16,
    ) -> Result<Vec<FfiFlatBookmark>, BayaanError> {
        Ok(self
            .user_db
            .flat_bookmarks_for_surah(surah)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Upserts a 5-color annotated highlight by Hafs anchor (`"S:A"` or `"S:A:W"`).
    pub fn upsert_annotated_highlight(
        &self,
        highlight: FfiAnnotatedHighlight,
    ) -> Result<FfiAnnotatedHighlight, BayaanError> {
        let saved = self.user_db.upsert_annotated_highlight(&highlight.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Highlights]);
        Ok(saved.into())
    }

    /// Removes a highlight by Hafs anchor (`"S:A"` or `"S:A:W"`).
    pub fn remove_highlight_by_anchor(&self, anchor: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_highlight_by_anchor(&anchor)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Highlights]);
        }
        Ok(removed)
    }

    /// Lists all 5-color annotated highlights.
    pub fn list_annotated_highlights(&self) -> Result<Vec<FfiAnnotatedHighlight>, BayaanError> {
        Ok(self
            .user_db
            .list_annotated_highlights()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Lists all 5-color annotated highlights inside `surah` (`1..=114`).
    pub fn annotated_highlights_for_surah(
        &self,
        surah: u16,
    ) -> Result<Vec<FfiAnnotatedHighlight>, BayaanError> {
        Ok(self
            .user_db
            .annotated_highlights_for_surah(surah)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Applies bookmark removals/additions and highlight removals/upserts atomically in one transaction.
    pub fn apply_annotation_changes(
        &self,
        changes: FfiAnnotationBatchChanges,
        now_ms: i64,
    ) -> Result<(), BayaanError> {
        let has_bm = !changes.remove_bookmarks.is_empty() || !changes.add_bookmarks.is_empty();
        let has_hl = !changes.remove_highlights.is_empty() || !changes.upsert_highlights.is_empty();
        self.user_db
            .apply_annotation_changes(&changes.into(), now_ms)?;
        let mut domains = Vec::new();
        if has_bm {
            domains.push(FfiUserDataDomain::Bookmarks);
        }
        if has_hl {
            domains.push(FfiUserDataDomain::Highlights);
        }
        self.emit_user_data_changed(domains);
        Ok(())
    }

    /// Adds a single-verse or multi-verse note (multiple notes per verse permitted).
    pub fn add_multi_verse_note(&self, note: FfiMultiVerseNote) -> Result<(), BayaanError> {
        self.user_db.add_multi_verse_note(&note.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Notes]);
        Ok(())
    }

    /// Updates a note's text content and `updated_at_ms`.
    pub fn update_note_content(
        &self,
        id: String,
        content: String,
        updated_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        let updated = self
            .user_db
            .update_note_content(&id, &content, updated_at_ms)?;
        if updated {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Notes]);
        }
        Ok(updated)
    }

    /// Fetches one multi-verse note by `id`.
    pub fn get_multi_verse_note(
        &self,
        id: String,
    ) -> Result<Option<FfiMultiVerseNote>, BayaanError> {
        Ok(self.user_db.get_multi_verse_note(&id)?.map(Into::into))
    }

    /// Lists all multi-verse notes ordered by `updated_at_ms DESC`.
    pub fn list_multi_verse_notes(&self) -> Result<Vec<FfiMultiVerseNote>, BayaanError> {
        Ok(self
            .user_db
            .list_multi_verse_notes()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Lists all notes covering Hafs `anchor` (matching primary `verse_key` OR CSV `verse_keys`).
    pub fn multi_verse_notes_for_verse(
        &self,
        anchor: String,
    ) -> Result<Vec<FfiMultiVerseNote>, BayaanError> {
        Ok(self
            .user_db
            .multi_verse_notes_for_verse(&anchor)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Counts all notes covering Hafs `anchor` (including multi-verse notes).
    pub fn multi_verse_notes_count_for_verse(&self, anchor: String) -> Result<u32, BayaanError> {
        self.user_db.multi_verse_notes_count_for_verse(&anchor)
    }

    /// Lists all multi-verse notes inside `surah` (`1..=114`).
    pub fn multi_verse_notes_for_surah(
        &self,
        surah: u16,
    ) -> Result<Vec<FfiMultiVerseNote>, BayaanError> {
        Ok(self
            .user_db
            .multi_verse_notes_for_surah(surah)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns all flat bookmarks, multi-verse notes, and 5-color highlights for `surah`.
    pub fn annotations_for_surah(
        &self,
        surah: u16,
    ) -> Result<FfiSurahAnnotationsBundle, BayaanError> {
        Ok(self.user_db.annotations_for_surah(surah)?.into())
    }

    /// Marks of each verse of `surah` in `rewayah`'s own numbering, for the page tint and the
    /// verse sheet. Only marked verses are returned, in reading order.
    pub fn unit_annotations_for_surah(
        &self,
        rewayah: RewayahId,
        surah: u16,
    ) -> Result<Vec<FfiUnitAnnotationMarks>, BayaanError> {
        let units = self.get_or_build_rewayah_units(rewayah, surah)?;
        Ok(self
            .user_db
            .unit_annotations_for_surah(&units, surah)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns exact badge counts for all 7 Collection categories (zero Highlights category).
    pub fn collection_counts(&self) -> Result<FfiCollectionCounts, BayaanError> {
        Ok(self.user_db.collection_counts()?.into())
    }

    /// Atomically replaces the user's favorite reciters set (`FavoriteRecitersSheet` Done button).
    pub fn set_favorite_reciters_batch(
        &self,
        reciter_ids: Vec<String>,
        now_ms: i64,
    ) -> Result<(), BayaanError> {
        let refs: Vec<&str> = reciter_ids.iter().map(String::as_str).collect();
        let _ = self.user_db.set_favorite_reciters_batch(&refs, now_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::FavoriteReciters]);
        Ok(())
    }

    /// Atomically remaps a merged reciter ID across favorites, playlists, uploads, and downloads.
    pub fn remap_reciter_id(
        &self,
        old_id: String,
        new_id: String,
    ) -> Result<FfiReciterRemapReport, BayaanError> {
        let report = self.user_db.remap_reciter_id(&old_id, &new_id)?;
        if report.favorite_reciters_updated > 0
            || report.favorite_surahs_updated > 0
            || report.playlist_items_updated > 0
            || report.user_uploads_updated > 0
            || report.downloaded_surahs_updated > 0
            || report.listening_history_updated > 0
        {
            self.emit_user_data_changed(vec![
                FfiUserDataDomain::FavoriteReciters,
                FfiUserDataDomain::LovedTracks,
                FfiUserDataDomain::Playlists,
                FfiUserDataDomain::Uploads,
                FfiUserDataDomain::Downloads,
                FfiUserDataDomain::RecentlyPlayed,
            ]);
        }
        Ok(report.into())
    }

    /// Checks whether a recitation is Loved with strict upload isolation (`isSameLovedRecitation`).
    pub fn is_loved_recitation(
        &self,
        surah_number: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
        user_recitation_id: Option<String>,
    ) -> Result<bool, BayaanError> {
        self.user_db.is_loved_recitation(
            surah_number,
            reciter_id.as_deref(),
            rewayat_id.as_deref(),
            user_recitation_id.as_deref(),
        )
    }

    /// Toggles a Loved recitation with strict upload isolation (`lovedStore.ts`).
    pub fn toggle_loved_recitation(
        &self,
        surah_number: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
        user_recitation_id: Option<String>,
        now_ms: i64,
    ) -> Result<bool, BayaanError> {
        let now_loved = self.user_db.toggle_loved_recitation(
            surah_number,
            reciter_id.as_deref(),
            rewayat_id.as_deref(),
            user_recitation_id.as_deref(),
            now_ms,
        )?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::LovedTracks]);
        Ok(now_loved)
    }

    /// Removes all Loved surahs (`lovedScreen.unloveAll`).
    pub fn clear_favorite_surahs(&self) -> Result<u32, BayaanError> {
        let count = self.user_db.clear_favorite_surahs()?;
        if count > 0 {
            self.emit_user_data_changed(vec![FfiUserDataDomain::LovedTracks]);
        }
        Ok(clamp_u32(count))
    }

    /// Picks the next unused playlist accent hex color from the 12 canonical palette colors.
    pub fn pick_next_playlist_color(&self, existing_colors: Vec<String>) -> String {
        let refs: Vec<&str> = existing_colors.iter().map(String::as_str).collect();
        pick_next_playlist_color(&refs).to_owned()
    }

    /// Validates and trims a playlist name (non-empty, `<= 50` chars).
    pub fn validate_playlist_name(&self, name: String) -> Result<String, BayaanError> {
        validate_playlist_name(&name)
    }

    /// Atomically adds a track to a playlist with duplicate prevention on
    /// `(surah_number, reciter_id, rewayat_id, user_recitation_id)`. Returns `true` if inserted.
    pub fn add_playlist_track_dedup(
        &self,
        track: FfiPlaylistTrack,
        now_ms: i64,
    ) -> Result<bool, BayaanError> {
        let inserted = self
            .user_db
            .add_playlist_track_dedup(&track.into(), now_ms)?;
        if inserted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        }
        Ok(inserted)
    }
}
