//! UniFFI `#[uniffi::export] impl BayaanEngine` methods for Milestones 5, 6, and 7:
//! - **M5**: 3-way Surahs / 30 Juz sections / `buildSurahListItems`, cancellable Quran
//!   text & root outcomes, fuzzy Surah + Reciter + Universal Search, Arabic reciter
//!   display names, localized 12 System Playlists + reciter resolution, and typed Search History.
//! - **M6**: Rich 12-shelf Home Feed (Hero cards, Situational picks, Continue Reading,
//!   Recent Activity, Pinned items, iPad shelf layout, `HomeCardOptionsSheet`) and Adhkar v9
//!   (SHA-256 verification, 58 illustrations, 425-MP3 audit, Digital Khatt Quran passages,
//!   Arabic segment parser, Play-All queues & pure session reducer).
//! - **M7**: Strict flat Bookmarks, 5-color Highlights, Multi-Verse Notes, Atomic batch
//!   annotations, 7-category Collection counts, upload-isolated Loved recitations, Playlist
//!   dedup/color/validation, Downloads grouping/queues/deletion/storage bar, Uploads
//!   organize/cascade/orphan/ShareExtension handoff, and rewayah-aware Studio Share Card.

use std::collections::HashSet;
use std::path::Path;
use std::sync::{Arc, OnceLock};

use bayaan_content::{
    AdhkarEngine, CANONICAL_REWAYAT_REGISTRY, HomeFeedOptions, SYSTEM_PLAYLISTS, adhkar_card_label,
    adhkar_copy_text, adhkar_period_spec, adhkar_preview_text, adhkar_translation_copy_text,
    all_adhkar_illustration_sets, build_downloads_play_all_queue, build_downloads_shuffle_queue,
    build_home_feed as content_build_home_feed, build_reciter_downloads_play_all_queue,
    build_reciter_downloads_queue_from_track, clear_cache_directory_safe,
    compute_cache_storage_bytes, compute_downloads_storage_bytes, compute_ipad_shelf_layout,
    compute_storage_bar_segments, dhikr_count_key, downloads_for_reciter_sorted,
    execute_download_delete_plan, format_remaining_time, group_downloads_for_view,
    illustration_set_for_super_category, is_adhkar_session_expired, join_quran_span_text,
    last_read_surah_for_page as content_last_read_surah_for_page, mesh_palette_for_key,
    mesh_palette_for_surah, next_adhkar_window_boundary_ms, parse_adhkar_arabic_segments,
    pick_hero_theme, pick_random_recitations, plan_delete_all_downloads,
    plan_delete_download_track, plan_delete_reciter_downloads, play_all_button_state,
    qiraat_person_label as content_qiraat_person_label, qiraat_teachers as content_qiraat_teachers,
    reciter_display_name, reduce_adhkar_session, remap_merged_reciter_json,
    resolve_home_card_options, resolve_rewayat_input as content_resolve_rewayat_input,
    resolve_rewayat_teacher_student as content_resolve_rewayat_teacher_student,
    segment_adhkar_translation, shorten_category_title, sort_rewayat_for_profile,
    surah_of_the_day_for_time, system_playlist_by_id, widget_adhkar_period,
};
use bayaan_db::{
    DownloadedSurah, SEARCH_HISTORY_MAX_ITEMS, SurahSearchIndex, UserDb, is_quran_query,
    may_be_root_query, parse_share_extension_payload, pick_next_playlist_color,
    root_query_string as db_root_query_string, share_extension_post_import_action,
    swapped_quran_query, upload_requires_large_file_warning, validate_playlist_name,
};
use bayaan_hifz::share::plan_studio_share_card as core_plan_studio_share_card;
use bayaan_models::{AdhkarTimeWindow, BayaanError, MushafScript, RewayahId, SearchHit, VerseKey};
use bayaan_quran::{
    all_30_juz_sections, build_surah_list_items, juz_display_name, rewayah_meta, sort_surah_ids,
    sorted_surah_ids, surah_juz_sections,
};

use crate::content_types::{
    FfiAdhkarSuperCategory, FfiCatalogReciter, FfiCatalogRewayahStream, FfiDhikrEntry,
    FfiSuperCategorySection,
};
use crate::engine::{
    BayaanEngine, check_cancelled, read_lock, read_verse_words_with_script_fallback, write_lock,
};
use crate::hifz_ffi::{FfiStudioShareCardPlan, FfiStudioShareCardRequest};
use crate::m5_m6_m7_types::{
    FfiAdhkarArabicSegment, FfiAdhkarAudioAudit, FfiAdhkarIllustrationSet, FfiAdhkarPeriodSpec,
    FfiAdhkarPlayAllQueue, FfiAdhkarPlaybackSession, FfiAdhkarQuranPassages, FfiAdhkarQuranSpan,
    FfiAdhkarSessionEvent, FfiAdhkarTextRange, FfiAdhkarTranslationSegment, FfiAnnotatedHighlight,
    FfiAnnotationBatchChanges, FfiAvailableRewayatChip, FfiBrowseRecitersFilter, FfiBuiltSurahList,
    FfiCanonicalRewayahEntry, FfiCatalogSearchHitReciter, FfiCatalogSearchHitSurah,
    FfiCollectionCounts, FfiDownloadDeleteReport, FfiDownloadQueueItem, FfiDownloadedSurah,
    FfiDownloadsListRow, FfiFlatBookmark, FfiHeroColorTheme, FfiHomeCardOptionsInput,
    FfiHomeCardOptionsPlan, FfiHomeFeedOptions, FfiHomeRichFeed, FfiIpadShelfLayout,
    FfiJuzHeaderSection, FfiMultiVerseNote, FfiPlayAllButtonState, FfiQiraatTeacherInfo,
    FfiQuranSearchOutcome, FfiRandomRecitationPick, FfiRecentSearchItem, FfiRecentSearchItemKind,
    FfiReciterRemapReport, FfiResolvedAdhkarAudio, FfiResolvedAdhkarQuranPassages,
    FfiResolvedPlaylistReciter, FfiResolvedRewayatTeacherStudent, FfiSearchHistoryEntry,
    FfiShareExtensionHandoff, FfiShareExtensionHandoffRecord, FfiShareExtensionPostImportAction,
    FfiStorageBarSegments, FfiStorageUsageBreakdownInput, FfiSurahAnnotationsBundle,
    FfiSurahMeshPalette, FfiSystemPlaylistLocalizedMeta, FfiUnifiedCatalogHit,
    FfiUniversalSearchResult, FfiUploadDeletionCascadeReport, FfiUploadOrphanReport,
    FfiUserUploadOrganizeUpdate,
};
use crate::types::{
    FfiCancellationToken, FfiLocalTimeContext, FfiSurahSortMode, FfiUserDataDomain,
};
use crate::user_v2_types::{FfiPlaylistTrack, FfiUserUpload, FfiUserUploadType};

fn default_surah_search_index() -> &'static SurahSearchIndex {
    static INDEX: OnceLock<SurahSearchIndex> = OnceLock::new();
    INDEX.get_or_init(SurahSearchIndex::default_catalog)
}

fn clamp_u32(v: usize) -> u32 {
    v.min(u32::MAX as usize) as u32
}

#[uniffi::export]
impl BayaanEngine {
    // ════════════════════════════════════════════════════════════════════════
    // M5: Surahs, 30 Juz Sections, Universal Search, Reciters & System Playlists
    // ════════════════════════════════════════════════════════════════════════

    /// Returns all 30 Juz sections (`1..=30`) with exact Madani start pages & EN/AR labels.
    pub fn all_juz_sections(&self) -> Vec<FfiJuzHeaderSection> {
        all_30_juz_sections().into_iter().map(Into::into).collect()
    }

    /// Returns contiguous Juz header sections for `mode` (28 for `Asc`/`Desc`, empty for `Revelation`).
    pub fn surah_juz_sections(&self, mode: FfiSurahSortMode) -> Vec<FfiJuzHeaderSection> {
        surah_juz_sections(mode.into())
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Builds flattened Surah list/grid rows and sticky Juz header indices (`buildSurahListItems`),
    /// always sorting `surah_ids_override` (when provided) according to `mode` (`Asc`/`Desc`/`Revelation`).
    pub fn build_surah_list_items(
        &self,
        mode: FfiSurahSortMode,
        surah_ids_override: Option<Vec<u16>>,
        is_list_view: bool,
        num_columns: u32,
        juz_headers: bool,
    ) -> FfiBuiltSurahList {
        let qmode: bayaan_quran::SurahSortMode = mode.into();
        let ids = match surah_ids_override {
            Some(override_ids) => sort_surah_ids(&override_ids, qmode),
            None => sorted_surah_ids(qmode),
        };
        let show_juz = juz_headers && qmode.shows_juz_headers();
        build_surah_list_items(&ids, is_list_view, (num_columns as usize).max(1), show_juz).into()
    }

    /// Builds flattened Surah list/grid rows preserving the exact caller-supplied relevance order
    /// of `surah_ids` (for active search results in `ReciterProfile` / `BrowseAllSurahs`).
    pub fn build_surah_list_items_preserving_order(
        &self,
        surah_ids: Vec<u16>,
        is_list_view: bool,
        num_columns: u32,
        juz_headers: bool,
    ) -> FfiBuiltSurahList {
        build_surah_list_items(
            &surah_ids,
            is_list_view,
            (num_columns as usize).max(1),
            juz_headers,
        )
        .into()
    }

    /// Sorts an arbitrary subset of surah IDs (`1..=114`) according to `mode` (`Asc`/`Desc`/`Revelation`).
    pub fn sort_surah_ids(&self, surah_ids: Vec<u16>, mode: FfiSurahSortMode) -> Vec<u16> {
        sort_surah_ids(&surah_ids, mode.into())
    }

    /// Returns the exact Surah of the Day (`1..=114`) matching `utils/quranPages.ts:17-23`.
    pub fn surah_of_the_day(&self, time: FfiLocalTimeContext) -> Result<u16, BayaanError> {
        let model = time.to_model()?;
        Ok(surah_of_the_day_for_time(&model))
    }

    /// Resolves the last-read surah for a Mushaf page (`utils/quranPages.ts:46-60`), fixing
    /// mid-page surah starts (e.g., page 440 -> Ya-Sin 36 rather than Fatir 35).
    #[uniffi::method(default(saved_surah_id = None))]
    pub fn last_read_surah_for_page(&self, page: u16, saved_surah_id: Option<u16>) -> u16 {
        content_last_read_surah_for_page(page, saved_surah_id)
    }

    /// Formats an explicit root search query (`root:ر ح م` / `جذر:ر ح م`) without triple-spacing
    /// already space-separated roots (`utils/search/quranText.ts::rootQuery`).
    #[uniffi::method(default(keyword = None))]
    pub fn root_query_string(&self, root: String, keyword: Option<String>) -> String {
        let normalized = root.split_whitespace().collect::<Vec<_>>().join(" ");
        db_root_query_string(&normalized, keyword.as_deref())
    }

    /// Returns the canonical display name for `juz` (`1..=30`), using `"Juz 'Amma"` / `"جزء عمّ"` for 30.
    pub fn juz_display_name(&self, juz: u8, arabic: bool) -> String {
        juz_display_name(juz, arabic)
    }

    /// Executes full `origin/develop` Quran search (`Text` Phrase/AllWords OR `Root` hits)
    /// with cooperative cancellation.
    #[uniffi::method(default(cancel = None))]
    pub fn search_quran_outcome(
        &self,
        query: String,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiQuranSearchOutcome, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_search()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        let flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let outcome = db.search_quran_outcome(&query, flag)?;
        check_cancelled(&cancel)?;
        Ok(outcome.into())
    }

    /// Executes cancellable Arabic prefix search against `quran-search-v1.db`.
    #[uniffi::method(default(cancel = None))]
    pub fn search_quran_prefix(
        &self,
        prefix: String,
        limit: u32,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<SearchHit>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_search()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        match cancel.as_deref() {
            Some(tok) => db.search_prefix_cancellable(&prefix, limit, tok.atomic_flag()),
            None => db.search_prefix(&prefix, limit),
        }
    }

    /// Executes fuzzy Surah search (EN/AR/transliteration/aliases/typos/keyboard-swap) with cancellation.
    #[uniffi::method(default(limit = None, cancel = None))]
    pub fn search_surahs(
        &self,
        query: String,
        limit: Option<u32>,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<FfiCatalogSearchHitSurah>, BayaanError> {
        check_cancelled(&cancel)?;
        let flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let hits = default_surah_search_index().search(&query, limit.map(|l| l as usize), flag)?;
        Ok(hits
            .into_iter()
            .map(|h| FfiCatalogSearchHitSurah {
                surah_id: h.item,
                score: h.score,
            })
            .collect())
    }

    /// Ranks reciters with exact `origin/develop` `rankReciters` fuzzy engine (`allow_one_missing_word`
    /// fallback + featured tie-break + cancellation).
    #[uniffi::method(default(limit = None, cancel = None))]
    pub fn rank_reciters(
        &self,
        query: String,
        limit: Option<u32>,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<FfiCatalogSearchHitReciter>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_reciters()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let hits = catalog
            .reciter_search_index()
            .rank(&query, limit.map(|l| l as usize), flag)?;
        Ok(hits
            .into_iter()
            .map(|h| FfiCatalogSearchHitReciter {
                reciter_id: h.item,
                score: h.score,
            })
            .collect())
    }

    /// Executes unified Surahs + Reciters fuzzy catalog search (`createCatalogSearch`) with cancellation.
    #[uniffi::method(default(cancel = None))]
    pub fn search_universal_catalog(
        &self,
        query: String,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<FfiUnifiedCatalogHit>, BayaanError> {
        check_cancelled(&cancel)?;
        let _ = self.ensure_reciters();
        check_cancelled(&cancel)?;
        let flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let guard = read_lock(&self.reciters, "reciters")?;
        if let Some(catalog) = guard.as_ref() {
            let hits = catalog.search_universal_catalog(&query, flag)?;
            Ok(hits.into_iter().map(Into::into).collect())
        } else {
            let surahs = default_surah_search_index().search(&query, None, flag)?;
            Ok(surahs
                .into_iter()
                .map(|h| FfiUnifiedCatalogHit::Surah {
                    surah_id: h.item,
                    score: h.score,
                })
                .collect())
        }
    }

    /// Executes complete Universal Search (Surahs + Reciters + keyboard-swapped/direct Quran
    /// text/root outcome) in one cooperatively cancellable Rust pass.
    #[uniffi::method(default(cancel = None))]
    pub fn search_universal(
        &self,
        query: String,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiUniversalSearchResult, BayaanError> {
        check_cancelled(&cancel)?;
        let catalog_hits = self.search_universal_catalog(query.clone(), cancel.clone())?;
        check_cancelled(&cancel)?;

        let direct_quran = is_quran_query(&query);
        let swapped = swapped_quran_query(&query, catalog_hits.len());
        let effective_quran_query = if direct_quran {
            Some(query.as_str())
        } else {
            swapped.as_deref()
        };

        let (quran_outcome, quran_search_failed) = match effective_quran_query {
            None => (FfiQuranSearchOutcome::None, false),
            Some(q) => match self.search_quran_outcome(q.to_owned(), cancel) {
                Ok(outcome) => (outcome, false),
                Err(BayaanError::Cancelled) => return Err(BayaanError::Cancelled),
                // The catalog hits still stand (`useQuranSearch.ts` status `'error'`).
                Err(_) => (FfiQuranSearchOutcome::None, true),
            },
        };

        // Per `SearchView.tsx:311-314` (`showsOwnRows`), root outcomes hide catalog hits.
        let catalog_hits = if matches!(quran_outcome, FfiQuranSearchOutcome::Root { .. }) {
            Vec::new()
        } else {
            catalog_hits
        };

        Ok(FfiUniversalSearchResult {
            catalog_hits,
            quran_outcome,
            swapped_quran_query: swapped,
            is_quran_query: direct_quran,
            quran_search_failed,
        })
    }

    /// Returns `true` when `query` is eligible for Quran text/root search.
    pub fn is_quran_query(&self, query: String) -> bool {
        is_quran_query(&query)
    }

    /// Returns `true` when `query` may be interpreted as an Arabic root query.
    pub fn may_be_root_query(&self, query: String) -> bool {
        may_be_root_query(&query)
    }

    /// Returns the Arabic keyboard-layout swapped query when `catalog_hit_count == 0` and
    /// `query` was typed on an English QWERTY keyboard instead of Arabic.
    pub fn swapped_quran_query(&self, query: String, catalog_hit_count: u32) -> Option<String> {
        swapped_quran_query(&query, catalog_hit_count as usize)
    }

    /// Resolves localized reciter display name (`arabic = true` uses `reciterNamesAr.json`).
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
        Ok(catalog
            .get(&reciter_id)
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

    // ── M5 Canonical Qira'at Registry & Composable Browse All Reciters ───────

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
            if filter.sort_by == crate::m5_m6_m7_types::FfiReciterBrowseSortMode::Favorites {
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

    /// Deep-rewrites any merged legacy reciter IDs/slugs inside an arbitrary JSON payload.
    pub fn remap_merged_reciter_json(&self, json: String) -> String {
        remap_merged_reciter_json(&json)
    }

    /// Lists structured search history rows for `scope` newest-first.
    pub fn search_history_entries(
        &self,
        scope: String,
    ) -> Result<Vec<FfiSearchHistoryEntry>, BayaanError> {
        Ok(self
            .user_db
            .list_search_history(&scope, SEARCH_HISTORY_MAX_ITEMS)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Removes one query from `scope`'s search history (case-insensitive).
    pub fn search_history_remove(&self, scope: String, query: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_search_history_entry(&scope, &query)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        }
        Ok(removed)
    }

    /// Lists typed recent search items (Surah / Reciter / Verse, capped at 10) newest-first.
    pub fn recent_search_items_list(&self) -> Result<Vec<FfiRecentSearchItem>, BayaanError> {
        Ok(self
            .user_db
            .list_recent_search_items()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Pushes a typed recent search item to the front of the deduplicated recents list (max 10).
    pub fn recent_search_items_push(
        &self,
        item: FfiRecentSearchItem,
    ) -> Result<Vec<FfiRecentSearchItem>, BayaanError> {
        let updated = self.user_db.push_recent_search_item(&item.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        Ok(updated.into_iter().map(Into::into).collect())
    }

    /// Removes one typed recent search item by `(kind, target_id)`.
    pub fn recent_search_items_remove(
        &self,
        kind: FfiRecentSearchItemKind,
        target_id: String,
    ) -> Result<bool, BayaanError> {
        let removed = self
            .user_db
            .remove_recent_search_item(kind.into(), &target_id)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        }
        Ok(removed)
    }

    /// Clears all typed recent search items.
    pub fn recent_search_items_clear(&self) -> Result<u32, BayaanError> {
        let count = self.user_db.clear_recent_search_items()?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        Ok(clamp_u32(count))
    }

    // ════════════════════════════════════════════════════════════════════════
    // M6: Rich 12-Shelf Home Feed, Hero Cards, Situational Picks & Adhkar v9
    // ════════════════════════════════════════════════════════════════════════

    /// Builds the full deterministic M6 Home feed covering all 12 `branding.js` shelves
    /// (NO Khatmah shelf), Hero cards, situational picks/ordering, Continue Reading,
    /// Recent Activity, and Pinned items.
    pub fn build_rich_home_feed(
        &self,
        time: FfiLocalTimeContext,
        options: FfiHomeFeedOptions,
    ) -> Result<FfiHomeRichFeed, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_adhkar();
        let _ = self.ensure_reciters();
        let opts: HomeFeedOptions = options.into();
        // Acyclic read-lock order: `adhkar` -> `reciters`.
        let adhkar_guard = read_lock(&self.adhkar, "adhkar")?;
        let reciters_guard = read_lock(&self.reciters, "reciters")?;
        let feed = content_build_home_feed(
            &model,
            Some(&self.user_db),
            reciters_guard.as_ref(),
            adhkar_guard.as_ref(),
            &opts,
        )?;
        Ok(feed.into())
    }

    /// Generates `count` deterministic weighted random recitation picks (`RandomRecitationHero`).
    pub fn pick_random_recitations(
        &self,
        count: u32,
        seed: i64,
    ) -> Result<Vec<FfiRandomRecitationPick>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(pick_random_recitations(catalog, count as usize, seed)
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Computes exact iPad horizontal shelf column/card/avatar metrics for `pane_width`.
    pub fn compute_ipad_shelf_layout(&self, pane_width: f64) -> FfiIpadShelfLayout {
        compute_ipad_shelf_layout(pane_width).into()
    }

    /// Resolves `HomeCardOptionsSheet` capability flags and ordered actions.
    pub fn resolve_home_card_options(
        &self,
        input: FfiHomeCardOptionsInput,
    ) -> FfiHomeCardOptionsPlan {
        resolve_home_card_options(&input.into()).into()
    }

    /// Deterministically picks one of the 6 shared Hero color themes from `session_seed`.
    pub fn pick_hero_theme(&self, session_seed: i64) -> FfiHeroColorTheme {
        pick_hero_theme(session_seed).into()
    }

    /// Returns the deterministic 4-blob Surah gradient mesh palette for `surah_id`.
    pub fn mesh_palette_for_surah(&self, surah_id: u16) -> FfiSurahMeshPalette {
        mesh_palette_for_surah(surah_id).into()
    }

    /// Returns the deterministic 4-blob gradient mesh palette for an arbitrary string `key`.
    pub fn mesh_palette_for_key(&self, key: String) -> FfiSurahMeshPalette {
        mesh_palette_for_key(&key).into()
    }

    /// Formats remaining listening time label for `RecentReciterCard`.
    pub fn format_remaining_time(
        &self,
        remaining_seconds: f64,
        effective_duration_seconds: f64,
    ) -> String {
        format_remaining_time(remaining_seconds, effective_duration_seconds)
    }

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
        {
            self.emit_user_data_changed(vec![
                FfiUserDataDomain::FavoriteReciters,
                FfiUserDataDomain::LovedTracks,
                FfiUserDataDomain::Playlists,
                FfiUserDataDomain::Uploads,
                FfiUserDataDomain::Downloads,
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

    // ── Downloads UI Grouping, Playback Queues, Deletion & Storage Bar ──────

    /// Lists all downloaded surah records from `UserDb`.
    pub fn list_downloaded_surahs(&self) -> Result<Vec<FfiDownloadedSurah>, BayaanError> {
        Ok(self
            .user_db
            .list_downloaded_surahs()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Records or updates a downloaded surah entry in `UserDb`.
    pub fn upsert_downloaded_surah(&self, download: FfiDownloadedSurah) -> Result<(), BayaanError> {
        self.user_db.record_downloaded_surah(&download.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        Ok(())
    }

    /// Removes one downloaded surah record from `UserDb` (metadata only).
    pub fn remove_downloaded_surah(
        &self,
        reciter_id: String,
        rewayat_id: String,
        surah_number: u16,
    ) -> Result<bool, BayaanError> {
        let removed =
            self.user_db
                .remove_downloaded_surah(&reciter_id, &rewayat_id, surah_number)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        }
        Ok(removed)
    }

    /// Groups downloaded surahs for the root Downloads screen, reciters in the order of their first
    /// download: 1 download for a reciter -> `SingleTrack`; `>= 2` -> `ReciterGroup` sorted by surah.
    pub fn group_downloads_for_view(&self) -> Result<Vec<FfiDownloadsListRow>, BayaanError> {
        let all = downloads_oldest_first(&self.user_db)?;
        Ok(group_downloads_for_view(&all)
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns a reciter's downloaded surahs sorted ascending by surah number.
    pub fn downloads_for_reciter_sorted(
        &self,
        reciter_id: String,
    ) -> Result<Vec<FfiDownloadedSurah>, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        Ok(downloads_for_reciter_sorted(&all, &reciter_id)
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Builds a Play-All queue across all downloaded surahs resolved under `documents_dir`, in the
    /// order they were downloaded.
    pub fn build_downloads_play_all_queue(
        &self,
        documents_dir: String,
    ) -> Result<Vec<FfiDownloadQueueItem>, BayaanError> {
        let all = downloads_oldest_first(&self.user_db)?;
        Ok(
            build_downloads_play_all_queue(&all, Path::new(&documents_dir))
                .into_iter()
                .map(Into::into)
                .collect(),
        )
    }

    /// Builds a Play-All queue for one reciter's downloaded surahs sorted ascending by surah.
    pub fn build_reciter_downloads_play_all_queue(
        &self,
        reciter_id: String,
        documents_dir: String,
    ) -> Result<Vec<FfiDownloadQueueItem>, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        Ok(
            build_reciter_downloads_play_all_queue(&all, &reciter_id, Path::new(&documents_dir))
                .into_iter()
                .map(Into::into)
                .collect(),
        )
    }

    /// Builds a rotated queue `[selected, ...after, ...before]` starting from a tapped download.
    pub fn build_reciter_downloads_queue_from_track(
        &self,
        reciter_id: String,
        surah_number: u16,
        rewayat_id: String,
        documents_dir: String,
    ) -> Result<Vec<FfiDownloadQueueItem>, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        Ok(build_reciter_downloads_queue_from_track(
            &all,
            &reciter_id,
            surah_number,
            &rewayat_id,
            Path::new(&documents_dir),
        )
        .into_iter()
        .map(Into::into)
        .collect())
    }

    /// Builds a deterministic Fisher-Yates shuffled download queue (optionally scoped to `reciter_id`).
    pub fn build_downloads_shuffle_queue(
        &self,
        reciter_id: Option<String>,
        documents_dir: String,
        seed: u64,
    ) -> Result<Vec<FfiDownloadQueueItem>, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        Ok(build_downloads_shuffle_queue(
            &all,
            reciter_id.as_deref(),
            Path::new(&documents_dir),
            seed,
        )
        .into_iter()
        .map(Into::into)
        .collect())
    }

    /// Deletes one downloaded surah's files on disk and removes its DB row.
    pub fn delete_downloaded_surah_and_files(
        &self,
        reciter_id: String,
        rewayat_id: String,
        surah_number: u16,
        documents_dir: String,
    ) -> Result<FfiDownloadDeleteReport, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        let plan = plan_delete_download_track(
            &all,
            &reciter_id,
            surah_number,
            &rewayat_id,
            Path::new(&documents_dir),
        );
        let report = execute_download_delete_plan(&plan);
        if report.errors.is_empty() {
            let _ = self
                .user_db
                .remove_downloaded_surah(&reciter_id, &rewayat_id, surah_number)?;
        } else {
            self.remove_rows_of_deleted_files(&all, &documents_dir, |d| {
                d.reciter_id == reciter_id
                    && d.rewayat_id == rewayat_id
                    && d.surah_number == surah_number
            })?;
        }
        self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        Ok(report.into())
    }

    /// Deletes all downloaded surah files and DB rows for `reciter_id`.
    pub fn delete_reciter_downloads_and_files(
        &self,
        reciter_id: String,
        documents_dir: String,
    ) -> Result<FfiDownloadDeleteReport, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        let plan = plan_delete_reciter_downloads(&all, &reciter_id, Path::new(&documents_dir));
        let report = execute_download_delete_plan(&plan);
        if report.errors.is_empty() {
            let _ = self
                .user_db
                .remove_downloaded_surahs_for_reciter(&reciter_id)?;
        } else {
            self.remove_rows_of_deleted_files(&all, &documents_dir, |d| {
                d.reciter_id == reciter_id
            })?;
        }
        self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        Ok(report.into())
    }

    /// Deletes ALL downloaded surah files on disk and clears the `downloaded_surahs` table.
    pub fn delete_all_downloads_and_files(
        &self,
        documents_dir: String,
    ) -> Result<FfiDownloadDeleteReport, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        let plan = plan_delete_all_downloads(&all, Path::new(&documents_dir));
        let report = execute_download_delete_plan(&plan);
        if report.errors.is_empty() {
            let _ = self.user_db.clear_all_downloaded_surahs()?;
        } else {
            self.remove_rows_of_deleted_files(&all, &documents_dir, |_| true)?;
        }
        self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        Ok(report.into())
    }

    /// Computes total downloaded surah audio bytes (statting disk when `file_size_bytes == 0`).
    pub fn compute_downloads_storage_bytes(
        &self,
        documents_dir: String,
    ) -> Result<u64, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        Ok(compute_downloads_storage_bytes(
            &all,
            Path::new(&documents_dir),
        ))
    }

    /// Computes cache storage bytes while excluding the 4 `PROTECTED_CACHE_ENTRIES`.
    pub fn compute_cache_storage_bytes(&self, caches_dir: String) -> u64 {
        compute_cache_storage_bytes(Path::new(&caches_dir))
    }

    /// Clears non-protected entries inside `caches_dir` and returns reclaimed bytes.
    pub fn clear_cache_directory_safe(&self, caches_dir: String) -> Result<u64, BayaanError> {
        clear_cache_directory_safe(Path::new(&caches_dir))
    }

    /// Computes the 5-segment stacked storage bar percentages with the exact 2% min-sliver rule.
    pub fn compute_storage_bar_segments(
        &self,
        breakdown: FfiStorageUsageBreakdownInput,
    ) -> FfiStorageBarSegments {
        compute_storage_bar_segments(&breakdown.into()).into()
    }

    // ── Uploaded Audio Organize, Deletion Cascade, Orphans & ShareExtension ──

    /// Lists user uploads attributed to `custom_reciter_id`.
    pub fn list_user_uploads_by_custom_reciter(
        &self,
        custom_reciter_id: String,
    ) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_user_uploads_by_custom_reciter(&custom_reciter_id)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Lists user uploads filtered by `upload_type` (`Surah` or `Other`).
    pub fn list_user_uploads_by_type(
        &self,
        upload_type: FfiUserUploadType,
    ) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_user_uploads_by_type(upload_type.into())?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Lists all `'other'` user uploads (duas, lectures, tafsir, other).
    pub fn list_other_user_uploads(&self) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_other_user_uploads()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Applies a partial metadata organize update (`OrganizeRecitationSheet.tsx`).
    pub fn organize_user_upload(
        &self,
        upload_id: String,
        update: FfiUserUploadOrganizeUpdate,
        now_ms: i64,
    ) -> Result<Option<FfiUserUpload>, BayaanError> {
        let updated = self
            .user_db
            .organize_user_upload(&upload_id, &update.into(), now_ms)?;
        if updated.is_some() {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Uploads]);
        }
        Ok(updated.map(Into::into))
    }

    /// Deletes uploaded recitations and cascades removal across Loved, Playlists, and Listening History.
    pub fn delete_user_uploads_cascade(
        &self,
        upload_ids: Vec<String>,
    ) -> Result<FfiUploadDeletionCascadeReport, BayaanError> {
        let refs: Vec<&str> = upload_ids.iter().map(String::as_str).collect();
        let report = self.user_db.delete_user_uploads_cascade(&refs)?;
        if report.uploads_deleted > 0 {
            self.emit_user_data_changed(vec![
                FfiUserDataDomain::Uploads,
                FfiUserDataDomain::LovedTracks,
                FfiUserDataDomain::Playlists,
                FfiUserDataDomain::RecentlyPlayed,
            ]);
        }
        Ok(report.into())
    }

    /// Deletes ALL uploaded recitations with full cascade (`confirmRemoveAllUploads`).
    pub fn delete_all_user_uploads_cascade(
        &self,
    ) -> Result<FfiUploadDeletionCascadeReport, BayaanError> {
        let report = self.user_db.delete_all_user_uploads_cascade()?;
        if report.uploads_deleted > 0 {
            self.emit_user_data_changed(vec![
                FfiUserDataDomain::Uploads,
                FfiUserDataDomain::LovedTracks,
                FfiUserDataDomain::Playlists,
                FfiUserDataDomain::RecentlyPlayed,
            ]);
        }
        Ok(report.into())
    }

    /// Returns `true` when `>= 7 days` have elapsed since the last upload orphan check.
    pub fn should_run_upload_orphan_check(&self, now_ms: i64) -> Result<bool, BayaanError> {
        self.user_db.should_run_upload_orphan_check(now_ms)
    }

    /// Records `now_ms` as the timestamp of the latest upload orphan check.
    pub fn mark_upload_orphan_check_ran(&self, now_ms: i64) -> Result<(), BayaanError> {
        self.user_db.mark_upload_orphan_check_ran(now_ms)
    }

    /// Scans `Documents/user-recitations/` against `user_uploads` to report orphan & missing files.
    pub fn detect_orphan_upload_files(
        &self,
        documents_dir: String,
    ) -> Result<FfiUploadOrphanReport, BayaanError> {
        let uploads_dir = Path::new(&documents_dir).join(bayaan_db::UPLOADS_SUBDIR);
        Ok(self
            .user_db
            .detect_orphan_upload_files(&uploads_dir)?
            .into())
    }

    /// Computes total disk bytes occupied by tracked user uploads under `Documents/user-recitations/`.
    pub fn compute_uploads_storage_bytes(&self, documents_dir: String) -> Result<u64, BayaanError> {
        self.user_db
            .compute_uploads_storage_bytes(Path::new(&documents_dir))
    }

    /// Returns `true` when an imported audio file exceeds the 100 MiB warning threshold.
    pub fn upload_requires_large_file_warning(&self, file_size_bytes: u64) -> bool {
        upload_requires_large_file_warning(file_size_bytes)
    }

    /// Parses an iOS ShareExtension handoff URL (`bayaan://dataUrl=bayaanShareKey?nonce=...`)
    /// and App Group UserDefaults JSON payload, filtering strictly to `audio/*` files (max 10).
    pub fn parse_share_extension_handoff(
        &self,
        handoff_url: Option<String>,
        payload_json: String,
    ) -> Result<FfiShareExtensionHandoff, BayaanError> {
        let handoff = parse_share_extension_payload(&payload_json, handoff_url.as_deref())?;
        Ok(handoff.into())
    }

    /// Records a ShareExtension handoff in `UserDb` (deduplicated by `nonce`). Returns `true` if new.
    pub fn record_share_extension_handoff(
        &self,
        id: String,
        handoff: FfiShareExtensionHandoff,
        received_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        self.user_db
            .record_share_extension_handoff(&id, &handoff.into(), received_at_ms)
    }

    /// Lists unprocessed iOS ShareExtension handoffs awaiting host import.
    pub fn list_pending_share_extension_handoffs(
        &self,
    ) -> Result<Vec<FfiShareExtensionHandoffRecord>, BayaanError> {
        Ok(self
            .user_db
            .list_pending_share_extension_handoffs()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Marks a ShareExtension handoff record as processed.
    pub fn mark_share_extension_handoff_processed(
        &self,
        id: String,
        processed_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        self.user_db
            .mark_share_extension_handoff_processed(&id, processed_at_ms)
    }

    /// Determines post-import UX routing (`OpenOrganizeSheet` for 1 file, `NavigateToUploadsList` for >1).
    pub fn share_extension_post_import_action(
        &self,
        imported_upload_ids: Vec<String>,
    ) -> FfiShareExtensionPostImportAction {
        share_extension_post_import_action(&imported_upload_ids).into()
    }

    // ── Rewayah-Aware Share Card Studio Planner Convenience Method ──────────

    /// Returns the exact Digital Khatt font filename (`DigitalKhattQuranicV1.otf`,
    /// `DigitalKhattIndoPak.otf`, or `DigitalKhattFont.otf`) matching `getDkFontFamily(renderer, rewayah)`.
    #[uniffi::method(default(script = None))]
    pub fn studio_font_filename_for_rewayah(
        &self,
        rewayah: RewayahId,
        script: Option<MushafScript>,
    ) -> String {
        match script {
            Some(MushafScript::Madani1405) => "DigitalKhattQuranicV1.otf".to_owned(),
            Some(MushafScript::IndoPak) if rewayah == RewayahId::Hafs => {
                "DigitalKhattIndoPak.otf".to_owned()
            }
            _ => "DigitalKhattFont.otf".to_owned(),
        }
    }

    /// Plans an authoritative `origin/develop` dynamic-height 1080px 2-theme Share Card Studio
    /// layout, automatically resolving each surah's rewayah-specific Basmallah opening text,
    /// missing rewayah-accurate ayah-end markers (`\u{06DD}` + digits), and non-Hafs rewayah
    /// short label from Rust's Mushaf/Quran metadata when omitted by the caller.
    pub fn plan_studio_share_card_for_rewayah(
        &self,
        rewayah: RewayahId,
        mut request: FfiStudioShareCardRequest,
    ) -> FfiStudioShareCardPlan {
        let meta = rewayah_meta(rewayah);
        if request.rewayah_slug.trim().is_empty() {
            request.rewayah_slug = meta.slug.to_owned();
        }
        if request.rewayah_short_label.is_none() && rewayah != RewayahId::Hafs {
            request.rewayah_short_label = Some(meta.short_name_en.to_owned());
        }
        // Restore the ayah-end marker for callers that passed stripped `get_verse_arabic_text`
        // strings instead of `get_verse_share_text`. Only the rewayah's own marker is used: where
        // it reads a Hafs verse on into the next one, the verse has no end and gets no number.
        let needs_marker = |text: &str| {
            let trimmed = text.trim();
            !trimmed.is_empty() && !ends_with_ayah_marker_or_digits(trimmed)
        };
        if request.verses.iter().any(|v| needs_marker(&v.text)) {
            let _ = self.ensure_mushaf();
            let mushaf_guard = read_lock(&self.mushaf, "mushaf").ok();
            let mushaf_ref = mushaf_guard.as_ref().and_then(|g| g.as_ref());
            for entry in request.verses.iter_mut().filter(|v| needs_marker(&v.text)) {
                let Ok(vk) = VerseKey::parse(&entry.verse_key) else {
                    continue;
                };
                let last_word = mushaf_ref
                    .and_then(|m| read_verse_words_with_script_fallback(m, rewayah, vk).ok())
                    .and_then(|words| {
                        words
                            .into_iter()
                            .rev()
                            .map(|w| w.text)
                            .find(|t| !t.trim().is_empty())
                    });
                let marker = match last_word {
                    Some(word) => trailing_ayah_marker(&word).map(str::to_owned),
                    // Hafs verse keys are their own numbers, so no words are needed.
                    None if rewayah == RewayahId::Hafs => {
                        Some(format!("\u{06DD}{}", to_arabic_indic_digits(vk.ayah)))
                    }
                    None => None,
                };
                if let Some(marker) = marker {
                    entry.text = format!("{} {marker}", entry.text.trim());
                }
            }
        }
        if request.show_basmallah {
            for entry in &mut request.verses {
                if entry.surah_number != 1
                    && entry.surah_number != 9
                    && entry
                        .basmallah_text
                        .as_deref()
                        .is_none_or(|t| t.trim().is_empty())
                    && let Ok(text) =
                        self.get_rewayah_basmala_text(rewayah, Some(entry.surah_number))
                    && !text.trim().is_empty()
                {
                    entry.basmallah_text = Some(text);
                }
            }
        }
        let core_req: bayaan_hifz::share::StudioShareCardRequest = request.into();
        core_plan_studio_share_card(&core_req).into()
    }
}

/// Downloads in the order they finished, as `downloadStore.ts` appends them.
fn downloads_oldest_first(user_db: &UserDb) -> Result<Vec<DownloadedSurah>, BayaanError> {
    let mut downloads = user_db.list_downloaded_surahs()?;
    downloads.sort_by_key(|d| (d.downloaded_at_ms, d.surah_number));
    Ok(downloads)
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

/// Returns the `\u{06DD}` + digits a word slot ends with. A slot can hold a word and its marker.
fn trailing_ayah_marker(word: &str) -> Option<&str> {
    let word = word.trim_end();
    let marker = &word[word.rfind('\u{06DD}')?..];
    marker
        .chars()
        .skip(1)
        .all(|ch| ('\u{0660}'..='\u{0669}').contains(&ch))
        .then_some(marker)
}

fn ends_with_ayah_marker_or_digits(text: &str) -> bool {
    text.trim_end()
        .chars()
        .next_back()
        .is_some_and(|ch| ('\u{0660}'..='\u{0669}').contains(&ch) || ch == '\u{06DD}')
}

fn to_arabic_indic_digits(num: u16) -> String {
    num.to_string()
        .chars()
        .map(|c| match c {
            '0'..='9' => char::from_u32(0x0660 + (c as u32 - '0' as u32)).unwrap_or(c),
            _ => c,
        })
        .collect()
}

impl BayaanEngine {
    /// Drops the rows of `records` in `scope` whose file is gone, after a delete that could not
    /// remove every file.
    fn remove_rows_of_deleted_files(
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
}
