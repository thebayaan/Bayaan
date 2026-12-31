//! Rewayat registry, reciter browsing and system playlists.

use std::collections::HashSet;
use std::sync::Arc;

use bayaan_content::{
    CANONICAL_REWAYAT_REGISTRY, ReciterCatalog, SYSTEM_PLAYLISTS,
    qiraat_person_label as content_qiraat_person_label, qiraat_teachers as content_qiraat_teachers,
    reciter_display_name, remap_merged_reciter_json,
    resolve_rewayat_input as content_resolve_rewayat_input,
    resolve_rewayat_teacher_student as content_resolve_rewayat_teacher_student,
    sort_rewayat_for_profile, system_playlist_by_id,
};
use bayaan_models::BayaanError;

use crate::assets::load_bundled_fallback_reciters_from_paths;
use crate::content_types::{FfiCatalogReciter, FfiCatalogRewayahStream};
use crate::engine::{BayaanEngine, check_cancelled, read_lock};
use crate::types::{
    FfiAvailableRewayatChip, FfiBrowseRecitersFilter, FfiCancellationToken,
    FfiCanonicalRewayahEntry, FfiQiraatTeacherInfo, FfiResolvedPlaylistReciter,
    FfiResolvedRewayatTeacherStudent, FfiSystemPlaylistLocalizedMeta,
};

impl BayaanEngine {
    pub(super) fn bundled_reciters(&self) -> Result<Option<&ReciterCatalog>, BayaanError> {
        if self.bundled_reciters.get().is_none() {
            let paths = read_lock(&self.asset_paths, "asset_paths")?.clone();
            let bundled = paths
                .as_ref()
                .and_then(load_bundled_fallback_reciters_from_paths);
            if let Some(bundled) = bundled {
                let _ = self.bundled_reciters.set(bundled);
            }
        }
        Ok(self.bundled_reciters.get())
    }
}

#[uniffi::export]
impl BayaanEngine {
    /// Resolves localized reciter display name (`arabic = true` uses `reciterNamesAr.json`). A
    /// favorite, playlist or download may name a reciter whom the catalogue no longer lists; the
    /// list the app was shipped with still knows most of them.
    pub fn reciter_display_name(
        &self,
        reciter_id: String,
        arabic: bool,
    ) -> Result<Option<String>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        if let Some(reciter) = catalog.get(&reciter_id) {
            return Ok(Some(reciter_display_name(reciter, arabic).to_owned()));
        }
        drop(guard);
        Ok(self
            .bundled_reciters()?
            .and_then(|bundled| bundled.get(&reciter_id))
            .map(|r| reciter_display_name(r, arabic).to_owned()))
    }

    /// Lists all catalog reciters sorted alphabetically by EN or AR display name.
    pub fn list_reciters_sorted_by_name(
        &self,
        arabic: bool,
    ) -> Result<Vec<FfiCatalogReciter>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(catalog
            .sorted_by_name(arabic)
            .into_iter()
            .cloned()
            .map(Into::into)
            .collect())
    }

    /// Returns a reciter's rewayat ordered for Reciter Profile (Hafs first, then surah count).
    pub fn sort_reciter_rewayat_for_profile(
        &self,
        reciter_id: String,
    ) -> Result<Vec<FfiCatalogRewayahStream>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let reciter = catalog
            .get(&reciter_id)
            .ok_or_else(|| BayaanError::NotFound {
                entity: "reciter".to_owned(),
                key: reciter_id,
            })?;
        Ok(sort_rewayat_for_profile(&reciter.rewayat)
            .into_iter()
            .cloned()
            .map(Into::into)
            .collect())
    }

    /// Returns all 10 Qira'at teachers in exact canonical order (`data/rewayat.ts::QIRAAT_TEACHERS`).
    pub fn qiraat_teachers(&self) -> Vec<FfiQiraatTeacherInfo> {
        content_qiraat_teachers()
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Returns the complete 21-entry canonical Qira'at rewayat registry (`data/rewayat.ts`).
    pub fn canonical_rewayat_registry(&self) -> Vec<FfiCanonicalRewayahEntry> {
        CANONICAL_REWAYAT_REGISTRY.iter().map(Into::into).collect()
    }

    /// Resolves `(teacher, student)` for any DB rewayah name or alias (`BrowseReciters.tsx:78-98`).
    pub fn resolve_rewayat_teacher_student(
        &self,
        raw_name: String,
    ) -> Option<FfiResolvedRewayatTeacherStudent> {
        content_resolve_rewayat_teacher_student(&raw_name).map(Into::into)
    }

    /// Resolves a navigation filter parameter (DB name, alias, slug, display name, or student)
    /// to its canonical registry entry (used by Home "Explore by Rewayah").
    pub fn resolve_rewayat_input(&self, raw_or_slug: String) -> Option<FfiCanonicalRewayahEntry> {
        content_resolve_rewayat_input(&raw_or_slug).map(Into::into)
    }

    /// Returns the localized label for a Qira'at teacher or student (`getRewayatPersonLabel`).
    pub fn qiraat_person_label(&self, name: String, arabic: bool) -> String {
        content_qiraat_person_label(&name, arabic)
    }

    /// Dynamically derives sorted students present in the loaded catalog for `teacher`
    /// (`BrowseReciters.tsx:106-125`).
    pub fn qiraat_students_for_teacher(&self, teacher: String) -> Result<Vec<String>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(catalog.students_for_teacher(&teacher))
    }

    /// Derives deduplicated rewayah filter chips present in the loaded catalog
    /// (`FilterModal.tsx:69-100`).
    pub fn available_rewayat_chips(&self) -> Result<Vec<FfiAvailableRewayatChip>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(catalog
            .available_rewayat_chips()
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Executes composable Browse All Reciters filtering & sorting (`Featured` / `Alphabetical` /
    /// `Favorites`) with exact canonical Qira'at matching and cooperative search cancellation.
    #[uniffi::method(default(cancel = None))]
    pub fn browse_reciters(
        &self,
        filter: FfiBrowseRecitersFilter,
        arabic: bool,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<FfiCatalogReciter>, BayaanError> {
        check_cancelled(&cancel)?;
        let fav_ids: HashSet<String> =
            if filter.sort_by == crate::types::FfiReciterBrowseSortMode::Favorites {
                self.user_db
                    .list_favorite_reciters()?
                    .into_iter()
                    .map(|f| f.reciter_id)
                    .collect()
            } else {
                HashSet::new()
            };
        self.ensure_reciters()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let core_filter: bayaan_content::BrowseRecitersFilter = filter.into();
        let results = catalog.browse_reciters(&core_filter, &fav_ids, arabic, flag)?;
        Ok(results.into_iter().cloned().map(Into::into).collect())
    }

    /// Lists all 12 curated System Playlists with EN + AR metadata and estimated duration.
    pub fn list_system_playlists_localized(&self) -> Vec<FfiSystemPlaylistLocalizedMeta> {
        SYSTEM_PLAYLISTS.iter().map(Into::into).collect()
    }

    /// Looks up one curated System Playlist by ID with EN + AR metadata and estimated duration.
    pub fn get_system_playlist(
        &self,
        playlist_id: String,
    ) -> Option<FfiSystemPlaylistLocalizedMeta> {
        system_playlist_by_id(&playlist_id).map(Into::into)
    }

    /// Resolves the best `(reciter, rewayah)` capable of playing every surah in `playlist_id`.
    pub fn resolve_reciter_for_system_playlist(
        &self,
        playlist_id: String,
    ) -> Result<Option<FfiResolvedPlaylistReciter>, BayaanError> {
        let Some(spec) = system_playlist_by_id(&playlist_id) else {
            return Ok(None);
        };
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(catalog
            .resolve_reciter_for_playlist(spec.surah_ids)
            .map(|(reciter, rewayah)| FfiResolvedPlaylistReciter {
                reciter: reciter.clone().into(),
                rewayah: rewayah.clone().into(),
            }))
    }

    /// Like [`Self::resolve_reciter_for_system_playlist`], with a featured reciter chosen by
    /// `seed`: RN offers another one each time a playlist is opened
    /// (`data/featuredReciters.ts` `getFeaturedReciters`). Keep one seed per opened screen, or
    /// the reciter changes while the user is looking at it.
    pub fn resolve_reciter_for_system_playlist_seeded(
        &self,
        playlist_id: String,
        seed: i64,
    ) -> Result<Option<FfiResolvedPlaylistReciter>, BayaanError> {
        let Some(spec) = system_playlist_by_id(&playlist_id) else {
            return Ok(None);
        };
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(catalog
            .resolve_reciter_for_playlist_seeded(spec.surah_ids, seed)
            .map(|(reciter, rewayah)| FfiResolvedPlaylistReciter {
                reciter: reciter.clone().into(),
                rewayah: rewayah.clone().into(),
            }))
    }

    /// Deep-rewrites any merged legacy reciter IDs/slugs inside an arbitrary JSON payload.
    pub fn remap_merged_reciter_json(&self, json: String) -> String {
        remap_merged_reciter_json(&json)
    }
}
