//! SQLite data access layer for Bayaan 4.0 (`bayaan-native`).
//!
//! Production-grade, panic-free (`#![deny(clippy::unwrap_used)]`), thread-safe (`Send + Sync`)
//! `rusqlite` adapters reading Bayaan's real bundled SQLite databases byte-for-byte:
//! - [`search::SearchDb`] (`quran-search-v1.db`): base-36 delta postings, Arabic normalizer v3,
//!   exact/prefix/phrase/all-words & root/lemma search
//! - [`irab::IrabDb`] (`irab-v2.db`): word-level i'rab, morphology & both plain UTF-8 and
//!   PR #522 `deflate-raw` compressed classical passages
//! - [`word_study::WordStudyDb`]: individually optional `gharib-v1.db`, `rasm-v1.db`,
//!   `matching-ayah.db`, `mutashabihat.db`, and `ayah-themes.db`
//! - [`wbw::WbwDb`]: bundled `wbw-en.db` + per-language overlay `wbw-cache-<lang>.db` &
//!   Quran.com v4 chapter caching
//! - [`timestamps::TimestampsDb`] (`timestamps.db`): cached O(log n) binary search for
//!   120 Hz Follow-Along verse highlighting
//! - [`user::UserDb`]: WAL-mode read/write SQLite user store with `PRAGMA user_version`
//!   migrations and non-destructive RN v2 migration reader

#![deny(clippy::unwrap_used)]

pub mod async_storage;
pub mod irab;
pub mod mmkv_v4;
pub mod recitation_log;
pub mod removed_reciters;
pub mod rn_annotations;
pub mod search;
mod search_norm;
mod sqlite;
pub mod timestamps;
pub mod user;
pub mod user_dates;
pub mod user_migrate;
pub mod user_v2;
pub mod wbw;
pub mod word_study;

use std::io::{Read, Write};

use bayaan_models::{BayaanError, BayaanResult};

pub use irab::{
    IrabBook, IrabBookPassages, IrabDb, IrabVerseBooksGroup, PASSAGES_ENCODING_DEFLATE_RAW,
};
pub use rn_annotations::{
    ALL_CANONICAL_REWAYAH_SLUGS, REWAYAH_PERSISTED_ID_MIGRATIONS, RN_ANNOTATIONS_TABLES,
    RN_BOOKMARK_TINT_RGBA, RN_HIGHLIGHT_COLORS, RnAnnotationChanges, RnAnnotationsDb,
    RnBookmarkInsert, RnBookmarkRecord, RnDownloadedEditionMeta, RnDownloadedTafseerText,
    RnHighlightRecord, RnHighlightUpsert, RnNoteRecord, RnSurahAnnotations,
    canonicalize_persisted_rewayah_id, clear_rn_readonly_pool, get_rn_downloaded_tafseer,
    get_rn_downloaded_translation, list_rn_downloaded_editions, list_rn_downloaded_ids,
    load_rn_local_surah_timestamps, normalize_rn_highlight_color, rn_readonly_pool_open_count,
};
pub use search::{
    CATALOG_FEATURED_RECITER_NAMES, CATALOG_MAX_QUERY_LENGTH, CATALOG_RECITER_FILLER_WORDS,
    CATALOG_SURAH_LINK_WORDS, CATALOG_SURAH_WORDS, CATALOG_TIER_COMPACT, CATALOG_TIER_EXACT,
    CATALOG_TIER_FUZZY, CATALOG_TIER_PREFIX, CATALOG_TIER_SKELETON, CATALOG_TIER_SUBSTRING,
    CATALOG_TIER_WORD_PREFIX, CatalogFieldSpec, CatalogSearchHit, CatalogSearchIndex,
    CatalogSearchOptions, ParsedQuranQuery, QURAN_OPENINGS, QURAN_QUERY_MAX_LENGTH,
    QURAN_QUERY_MAX_TOKENS, QURAN_TIER_FULL, QURAN_TIER_WITHOUT_ARTICLE,
    QURAN_TIER_WITHOUT_PROCLITICS, QuranLemma, QuranPosting, QuranProclitic, QuranQueryToken,
    QuranRoot, QuranSearchOutcome, QuranTextMatchKind, QuranTextSearchResult, QuranWordForm,
    QuranWordMorph, QuranWordSpellings, ReciterSearchDoc, ReciterSearchIndex, ReciterSearchRewayah,
    RootSearchHits, SearchDb, SearchMeta, SurahSearchIndex, UnifiedCatalogHit,
    UnifiedCatalogSearch, decode_postings, encode_postings, fold_arabic_letters,
    fold_hamza_carriers, fold_quran_query_word, is_folded_form, is_quran_query, is_verse_marker,
    matched_positions, may_be_root_query, pack_posting, parse_quran_query_with,
    proclitic_of_irab_label, quran_word_forms, quran_word_spellings, rank_names,
    rewayah_display_label, root_candidates, root_query_string, seated_hamzas, strip_article,
    strip_proclitics, surah_aliases, surah_name_spellings, swapped_quran_query, unpack_posting,
    verse_index_of, verse_key_at,
};
pub use timestamps::{
    AyahTiming, CachedSurahTimings, LocalTimestampCacheDb, RawAyahTiming, TIMESTAMP_DATA_VERSION,
    TIMESTAMPS_CACHE_DB_FILENAME, TimestampMeta, TimestampsDb, find_raw_timing_at_position,
    find_timing_at_position,
};
pub use user::{
    DownloadedSurah, FavoriteReciter, ReadingProgress, USER_DB_READ_POOL_CAPACITY,
    USER_DB_SCHEMA_VERSION, UserDb, UserPlaylist, UserPlaylistItem, V2MigrationReport,
};
pub use user_migrate::{
    AndroidMigrationPaths, CategoryVerification, DiscoveredSqliteDbs, IosMigrationPaths,
    LegacySqliteDbClass, MediaContinuityReport, MigratedAyahTimestampRow, MigratedCachedSurahRow,
    MigratedTafseerEdition, MigratedTafseerVerseRow, MigratedTranslationEdition,
    MigratedTranslationVerseRow, MigrationJournalEntry, MigrationProgressUpdate, MigrationStage,
    MigrationVerificationReport, RnV2FullMigrationReport, RnV2MigrationBundle,
    WidgetPrefsDrainSummary,
};
pub use user_v2::{
    ANALYTICS_CONSENT_KEY, ANALYTICS_KHATMAH_CURRENT_KEY, AnnotatedHighlight,
    AnnotationBatchBookmark, AnnotationBatchChanges, AnnotationBatchHighlight,
    BOOKMARK_HIGHLIGHT_COLOR_RGBA, CATALOG_LAST_SEEN_VERSION_KEY, CollectionCounts, CustomReciter,
    DownloadPackKind, DownloadPackRecord, DownloadStatus, DownloadStorageSummary, FavoriteDhikr,
    FavoriteSurah, FieldPatch, FlatBookmark, HighlightColor, KhatmahDailyLog, KhatmahPlan,
    KhatmahPlanSummary, ListeningHistoryEntry, MultiVerseNote, PLAYLIST_MAX_NAME_LENGTH,
    PLAYLIST_PREDEFINED_COLORS, PlaylistTrack, RECENT_READS_MAX, RECENT_SEARCH_ITEMS_MAX,
    ReadingStats, RecentRead, RecentSearchItem, RecentSearchItemKind, ReciterRemapReport,
    SEARCH_HISTORY_MAX_ITEMS, SHARE_EXTENSION_APP_GROUP, SHARE_EXTENSION_DEFAULTS_KEY,
    SHARE_EXTENSION_MAX_FILES, SHARE_EXTENSION_URL_SCHEME, SearchHistoryEntry,
    ShareExtensionHandoff, ShareExtensionHandoffRecord, ShareExtensionMediaFile,
    ShareExtensionPostImportAction, SurahAnnotationsBundle, SurahPlayDays, TasbihOp,
    TasbihProgress, TasbihStats, UPLOAD_ALLOWED_MIME_TYPES, UPLOAD_LARGE_FILE_WARNING_BYTES,
    UPLOAD_ORPHAN_CHECK_DELAY_MS, UPLOAD_ORPHAN_CHECK_INTERVAL_MS, UPLOAD_ORPHAN_CHECK_META_KEY,
    UPLOAD_OTHER_TITLE_MAX_LEN, UPLOAD_STYLE_OPTIONS, UPLOADS_SUBDIR, UnitAnnotationMarks,
    UploadDeletionCascadeReport, UploadOrphanReport, UploadRecordingType, UserUpload,
    UserUploadCategory, UserUploadOrganizeUpdate, UserUploadType, WHATS_NEW_LAST_SEEN_VERSION_KEY,
    parse_share_extension_handoff_url, parse_share_extension_payload, pick_next_playlist_color,
    share_extension_post_import_action, upload_requires_large_file_warning, validate_hafs_anchor,
    validate_playlist_name,
};
pub use wbw::{
    WBW_AUDIO_CDN_BASE, WbwCachedTranslation, WbwDb, parse_quran_com_chapter_json, word_audio_url,
};
pub use word_study::{
    AyahTheme, SharedPhraseGroup, WordStudyConnections, WordStudyDb, WordStudyPaths,
};

/// Returns the bundled SQLite engine version compiled into `bayaan-db`.
pub fn sqlite_version() -> &'static str {
    rusqlite::version()
}

/// Decompresses a raw-deflate (RFC 1951, no zlib/gzip wrapper) UTF-8 payload,
/// matching PR #522 `irab-v2.db` (`meta.passages_encoding = 'deflate-raw'`).
pub fn inflate_raw_utf8(bytes: &[u8]) -> BayaanResult<String> {
    let mut decoder = flate2::read::DeflateDecoder::new(bytes);
    let mut out = String::new();
    decoder
        .read_to_string(&mut out)
        .map_err(|e| BayaanError::DecompressionError {
            message: e.to_string(),
        })?;
    Ok(out)
}

/// Compresses UTF-8 text into a raw-deflate (RFC 1951) byte vector.
pub fn deflate_raw_utf8(text: &str) -> BayaanResult<Vec<u8>> {
    let mut encoder =
        flate2::write::DeflateEncoder::new(Vec::new(), flate2::Compression::default());
    encoder
        .write_all(text.as_bytes())
        .map_err(|e| BayaanError::DecompressionError {
            message: format!("raw-deflate write failed: {e}"),
        })?;
    encoder
        .finish()
        .map_err(|e| BayaanError::DecompressionError {
            message: format!("raw-deflate finish failed: {e}"),
        })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bundled_sqlite_and_raw_deflate_round_trip() {
        assert!(!sqlite_version().is_empty());

        let sample = "بِسمِ اللهِ الرَّحْمَنِ الرَّحِيمِ";
        let compressed = deflate_raw_utf8(sample).expect("deflate should succeed");
        let inflated = inflate_raw_utf8(&compressed).expect("inflate should succeed");
        assert_eq!(inflated, sample);
    }
}
