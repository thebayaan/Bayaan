//! Shared domain models, value objects, and errors for Bayaan v3.
//!
//! Every public type in this crate is designed to be:
//! - Pure Rust with zero I/O or platform dependencies
//! - Serializable via `serde` for JSON catalogs, caching, and migration
//! - Exportable across the UniFFI boundary to Kotlin/Android and Swift/iOS

#![deny(clippy::unwrap_used)]

uniffi::setup_scaffolding!("bayaan_models");

pub mod audio;
pub mod content;
pub mod downloads;
pub mod error;
pub mod i18n;
pub mod quran;
pub mod recitation;
pub mod study;
pub mod themes;
pub mod time;

pub use audio::{
    AudioSourceKind, AudioTrack, LockScreenMetadata, PlaybackState, PlaybackStatus, PlayerCommand,
    RecitationStyle, Reciter, ReciterRewayah, RepeatMode,
};
pub use content::{
    AdhkarCategory, AdhkarDailyEntry, AdhkarDailySummary, AdhkarTimeWindow, Bookmark, DhikrItem,
    VerseHighlight, VerseNote,
};
pub use downloads::{
    DownloadCommitAction, DownloadKind, DownloadPlan, DownloadRetryDecision, DownloadSpec,
    DownloadState, DownloadStatus, OrphanSweepPlan,
};
pub use error::{BayaanError, BayaanResult};
pub use i18n::{LanguageCode, NumberingSystem, TextDirection};
pub use quran::{
    MushafLine, MushafLineType, MushafRenderer, MushafScript, MushafWord, PageLayout,
    RevelationPlace, RewayahId, SURAH_VERSE_COUNTS, SurahMeta, TOTAL_SURAHS, TOTAL_VERSES,
    VerseKey, WordPosition,
};
pub use recitation::{
    RecitationAnalyticsSummary, RecitationAyahHistoryRow, RecitationMistakeKind, RecitationPurpose,
    RecitationShownFlag, RecitationTakeAyah, RecitationTakeFlag, RecitationTakePeek,
    RecitationTakeRecord, RecitationTakeStall, RecitationTakeSummary, RecitationWordResult,
    RecitationWordResultKind,
};
pub use study::{
    GharibEntry, IrabEntry, IrabEntryKind, IrabPassage, IrabWord, MorphFact, RasmBasis, RasmKind,
    RasmNote, SearchHit, SearchMatchSpan, SearchQuery, SearchQueryKind, SimilarVerseGroup,
    SimilarVerseMatch, TafseerEdition, TranslationEdition, WbwWord, WordRange, WordStudySource,
};
pub use themes::{
    AllahNameHighlightColor, BOOKMARK_HIGHLIGHT_ARGB, BOOKMARK_HIGHLIGHT_HEX,
    DARK_CHIP_BORDER_RGB_SUM_THRESHOLD, DARK_READING_THEME_COUNT, DARK_READING_THEMES,
    DEFAULT_DARK_THEME_ID, DEFAULT_LIGHT_THEME_ID, LIGHT_READING_THEME_COUNT, LIGHT_READING_THEMES,
    READING_THEME_CHIP_PREVIEW_LETTER, READING_THEME_PREVIEW_SURAH,
    READING_THEME_PREVIEW_VERSE_COUNT, REWAYAH_DIFF_HIGHLIGHT_ARGB, REWAYAH_DIFF_HIGHLIGHT_HEX,
    ReadingThemeDef, ReadingThemeMode, StaticReadingTheme, TOTAL_READING_THEMES,
    VERSE_HIGHLIGHT_COLORS, VerseHighlightPaletteEntry, all_reading_themes,
    all_verse_highlight_colors, dark_reading_themes, light_reading_themes,
    needs_dark_chip_subtle_border, paired_reading_theme_id, reading_theme_by_id,
    reading_theme_english_label, resolve_reading_theme, static_reading_theme_by_id,
    switch_reading_theme_mode,
};
pub use time::LocalTimeContext;
