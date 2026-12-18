//! UniFFI DTOs for `bayaan-db` v2 `UserDb` and full RN v2 -> Bayaan 4.0 migration.

use bayaan_db::{
    CategoryVerification, CustomReciter, DownloadPackKind, DownloadPackRecord, DownloadStatus,
    DownloadStorageSummary, FavoriteDhikr, FavoriteReciter, FavoriteSurah, HighlightColor,
    KhatmahDailyLog, KhatmahPlan, KhatmahPlanSummary, ListeningHistoryEntry, MediaContinuityReport,
    MigrationJournalEntry, MigrationVerificationReport, PlaylistTrack, ReadingStats,
    RnV2FullMigrationReport, UploadRecordingType, UserPlaylist, UserUpload, UserUploadCategory,
    UserUploadType,
};
use bayaan_models::RewayahId;

fn clamp_u32(v: usize) -> u32 {
    v.min(u32::MAX as usize) as u32
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHighlightColor {
    Yellow,
    Green,
    Blue,
    Orange,
    Purple,
}

impl From<HighlightColor> for FfiHighlightColor {
    fn from(c: HighlightColor) -> Self {
        match c {
            HighlightColor::Yellow => Self::Yellow,
            HighlightColor::Green => Self::Green,
            HighlightColor::Blue => Self::Blue,
            HighlightColor::Orange => Self::Orange,
            HighlightColor::Purple => Self::Purple,
        }
    }
}

impl From<FfiHighlightColor> for HighlightColor {
    fn from(c: FfiHighlightColor) -> Self {
        match c {
            FfiHighlightColor::Yellow => Self::Yellow,
            FfiHighlightColor::Green => Self::Green,
            FfiHighlightColor::Blue => Self::Blue,
            FfiHighlightColor::Orange => Self::Orange,
            FfiHighlightColor::Purple => Self::Purple,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiUserPlaylist {
    pub id: String,
    pub name: String,
    pub description: Option<String>,
    pub color: String,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
    pub item_count: u32,
}

impl From<UserPlaylist> for FfiUserPlaylist {
    fn from(p: UserPlaylist) -> Self {
        Self {
            id: p.id,
            name: p.name,
            description: p.description,
            color: p.color,
            created_at_ms: p.created_at_ms,
            updated_at_ms: p.updated_at_ms,
            item_count: p.item_count,
        }
    }
}

impl From<FfiUserPlaylist> for UserPlaylist {
    fn from(p: FfiUserPlaylist) -> Self {
        Self {
            id: p.id,
            name: p.name,
            description: p.description,
            color: p.color,
            created_at_ms: p.created_at_ms,
            updated_at_ms: p.updated_at_ms,
            item_count: p.item_count,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPlaylistTrack {
    pub id: String,
    pub playlist_id: String,
    pub surah_number: u16,
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub user_recitation_id: Option<String>,
    pub order_index: u32,
    pub added_at_ms: i64,
}

impl From<PlaylistTrack> for FfiPlaylistTrack {
    fn from(t: PlaylistTrack) -> Self {
        Self {
            id: t.id,
            playlist_id: t.playlist_id,
            surah_number: t.surah_number,
            reciter_id: t.reciter_id,
            rewayat_id: t.rewayat_id,
            user_recitation_id: t.user_recitation_id,
            order_index: t.order_index,
            added_at_ms: t.added_at_ms,
        }
    }
}

impl From<FfiPlaylistTrack> for PlaylistTrack {
    fn from(t: FfiPlaylistTrack) -> Self {
        Self {
            id: t.id,
            playlist_id: t.playlist_id,
            surah_number: t.surah_number,
            reciter_id: t.reciter_id,
            rewayat_id: t.rewayat_id,
            user_recitation_id: t.user_recitation_id,
            order_index: t.order_index,
            added_at_ms: t.added_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiFavoriteReciter {
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub created_at_ms: i64,
}

impl From<FavoriteReciter> for FfiFavoriteReciter {
    fn from(f: FavoriteReciter) -> Self {
        Self {
            reciter_id: f.reciter_id,
            rewayat_id: f.rewayat_id,
            created_at_ms: f.created_at_ms,
        }
    }
}

impl From<FfiFavoriteReciter> for FavoriteReciter {
    fn from(f: FfiFavoriteReciter) -> Self {
        Self {
            reciter_id: f.reciter_id,
            rewayat_id: f.rewayat_id,
            created_at_ms: f.created_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiFavoriteSurah {
    pub id: String,
    pub surah_number: u16,
    pub reciter_id: Option<String>,
    pub rewayat_id: Option<String>,
    pub user_recitation_id: Option<String>,
    pub created_at_ms: i64,
}

impl From<FavoriteSurah> for FfiFavoriteSurah {
    fn from(f: FavoriteSurah) -> Self {
        Self {
            id: f.id,
            surah_number: f.surah_number,
            reciter_id: f.reciter_id,
            rewayat_id: f.rewayat_id,
            user_recitation_id: f.user_recitation_id,
            created_at_ms: f.created_at_ms,
        }
    }
}

impl From<FfiFavoriteSurah> for FavoriteSurah {
    fn from(f: FfiFavoriteSurah) -> Self {
        Self {
            id: f.id,
            surah_number: f.surah_number,
            reciter_id: f.reciter_id,
            rewayat_id: f.rewayat_id,
            user_recitation_id: f.user_recitation_id,
            created_at_ms: f.created_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiFavoriteDhikr {
    pub dhikr_id: String,
    pub created_at_ms: i64,
}

impl From<FavoriteDhikr> for FfiFavoriteDhikr {
    fn from(f: FavoriteDhikr) -> Self {
        Self {
            dhikr_id: f.dhikr_id,
            created_at_ms: f.created_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiListeningHistoryEntry {
    pub id: String,
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub surah_number: Option<u16>,
    pub position_ms: u64,
    pub duration_ms: u64,
    pub is_user_upload: bool,
    pub user_recitation_id: Option<String>,
    pub title_override: Option<String>,
    pub artist_override: Option<String>,
    pub play_count: u32,
    pub updated_at_ms: i64,
}

impl From<ListeningHistoryEntry> for FfiListeningHistoryEntry {
    fn from(e: ListeningHistoryEntry) -> Self {
        Self {
            id: e.id,
            reciter_id: e.reciter_id,
            rewayat_id: e.rewayat_id,
            surah_number: e.surah_number,
            position_ms: e.position_ms,
            duration_ms: e.duration_ms,
            is_user_upload: e.is_user_upload,
            user_recitation_id: e.user_recitation_id,
            title_override: e.title_override,
            artist_override: e.artist_override,
            play_count: e.play_count,
            updated_at_ms: e.updated_at_ms,
        }
    }
}

impl From<FfiListeningHistoryEntry> for ListeningHistoryEntry {
    fn from(e: FfiListeningHistoryEntry) -> Self {
        Self {
            id: e.id,
            reciter_id: e.reciter_id,
            rewayat_id: e.rewayat_id,
            surah_number: e.surah_number,
            position_ms: e.position_ms,
            duration_ms: e.duration_ms,
            is_user_upload: e.is_user_upload,
            user_recitation_id: e.user_recitation_id,
            title_override: e.title_override,
            artist_override: e.artist_override,
            play_count: e.play_count,
            updated_at_ms: e.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiKhatmahPlan {
    pub id: String,
    pub title: String,
    pub start_page: u16,
    pub end_page: u16,
    pub current_page: u16,
    pub target_days: u32,
    pub start_date_ymd: String,
    pub completed_at_ms: Option<i64>,
    pub is_active: bool,
    pub rewayah: RewayahId,
    pub reminder_time: Option<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl From<KhatmahPlan> for FfiKhatmahPlan {
    fn from(p: KhatmahPlan) -> Self {
        Self {
            id: p.id,
            title: p.title,
            start_page: p.start_page,
            end_page: p.end_page,
            current_page: p.current_page,
            target_days: p.target_days,
            start_date_ymd: p.start_date_ymd,
            completed_at_ms: p.completed_at_ms,
            is_active: p.is_active,
            rewayah: p.rewayah,
            reminder_time: p.reminder_time,
            created_at_ms: p.created_at_ms,
            updated_at_ms: p.updated_at_ms,
        }
    }
}

impl From<FfiKhatmahPlan> for KhatmahPlan {
    fn from(p: FfiKhatmahPlan) -> Self {
        Self {
            id: p.id,
            title: p.title,
            start_page: p.start_page,
            end_page: p.end_page,
            current_page: p.current_page,
            target_days: p.target_days,
            start_date_ymd: p.start_date_ymd,
            completed_at_ms: p.completed_at_ms,
            is_active: p.is_active,
            rewayah: p.rewayah,
            reminder_time: p.reminder_time,
            created_at_ms: p.created_at_ms,
            updated_at_ms: p.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiKhatmahDailyLog {
    pub id: String,
    pub plan_id: String,
    pub date_ymd: String,
    pub from_page: u16,
    pub to_page: u16,
    pub pages_read: u16,
    pub duration_ms: u64,
    pub logged_at_ms: i64,
}

impl From<KhatmahDailyLog> for FfiKhatmahDailyLog {
    fn from(l: KhatmahDailyLog) -> Self {
        Self {
            id: l.id,
            plan_id: l.plan_id,
            date_ymd: l.date_ymd,
            from_page: l.from_page,
            to_page: l.to_page,
            pages_read: l.pages_read,
            duration_ms: l.duration_ms,
            logged_at_ms: l.logged_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiKhatmahPlanSummary {
    pub plan: FfiKhatmahPlan,
    pub total_pages: u16,
    pub pages_completed: u16,
    pub pages_remaining: u16,
    pub percent_complete: f64,
    pub days_elapsed: u32,
    pub days_remaining: u32,
    pub original_daily_target: u16,
    pub adjusted_daily_target: u16,
    pub pages_read_today: u16,
    pub is_on_track: bool,
    pub is_completed: bool,
    pub current_streak_days: u32,
    pub longest_streak_days: u32,
}

impl From<KhatmahPlanSummary> for FfiKhatmahPlanSummary {
    fn from(s: KhatmahPlanSummary) -> Self {
        Self {
            plan: s.plan.into(),
            total_pages: s.total_pages,
            pages_completed: s.pages_completed,
            pages_remaining: s.pages_remaining,
            percent_complete: s.percent_complete,
            days_elapsed: s.days_elapsed,
            days_remaining: s.days_remaining,
            original_daily_target: s.original_daily_target,
            adjusted_daily_target: s.adjusted_daily_target,
            pages_read_today: s.pages_read_today,
            is_on_track: s.is_on_track,
            is_completed: s.is_completed,
            current_streak_days: s.current_streak_days,
            longest_streak_days: s.longest_streak_days,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiReadingStats {
    pub total_pages_read: u64,
    pub total_reading_duration_ms: u64,
    pub total_khatmahs_completed: u32,
    pub active_plans_count: u32,
    pub current_streak_days: u32,
    pub longest_streak_days: u32,
    pub pages_read_today: u32,
    pub active_days_count: u32,
}

impl From<ReadingStats> for FfiReadingStats {
    fn from(s: ReadingStats) -> Self {
        Self {
            total_pages_read: s.total_pages_read,
            total_reading_duration_ms: s.total_reading_duration_ms,
            total_khatmahs_completed: s.total_khatmahs_completed,
            active_plans_count: s.active_plans_count,
            current_streak_days: s.current_streak_days,
            longest_streak_days: s.longest_streak_days,
            pages_read_today: s.pages_read_today,
            active_days_count: s.active_days_count,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiUserUploadType {
    Surah,
    Other,
}

impl From<UserUploadType> for FfiUserUploadType {
    fn from(t: UserUploadType) -> Self {
        match t {
            UserUploadType::Surah => Self::Surah,
            UserUploadType::Other => Self::Other,
        }
    }
}

impl From<FfiUserUploadType> for UserUploadType {
    fn from(t: FfiUserUploadType) -> Self {
        match t {
            FfiUserUploadType::Surah => Self::Surah,
            FfiUserUploadType::Other => Self::Other,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiUserUploadCategory {
    Dua,
    Lecture,
    Tafsir,
    Other,
}

impl From<UserUploadCategory> for FfiUserUploadCategory {
    fn from(c: UserUploadCategory) -> Self {
        match c {
            UserUploadCategory::Dua => Self::Dua,
            UserUploadCategory::Lecture => Self::Lecture,
            UserUploadCategory::Tafsir => Self::Tafsir,
            UserUploadCategory::Other => Self::Other,
        }
    }
}

impl From<FfiUserUploadCategory> for UserUploadCategory {
    fn from(c: FfiUserUploadCategory) -> Self {
        match c {
            FfiUserUploadCategory::Dua => Self::Dua,
            FfiUserUploadCategory::Lecture => Self::Lecture,
            FfiUserUploadCategory::Tafsir => Self::Tafsir,
            FfiUserUploadCategory::Other => Self::Other,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiUploadRecordingType {
    Studio,
    Salah,
}

impl From<UploadRecordingType> for FfiUploadRecordingType {
    fn from(t: UploadRecordingType) -> Self {
        match t {
            UploadRecordingType::Studio => Self::Studio,
            UploadRecordingType::Salah => Self::Salah,
        }
    }
}

impl From<FfiUploadRecordingType> for UploadRecordingType {
    fn from(t: FfiUploadRecordingType) -> Self {
        match t {
            FfiUploadRecordingType::Studio => Self::Studio,
            FfiUploadRecordingType::Salah => Self::Salah,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCustomReciter {
    pub id: String,
    pub name: String,
    pub image_uri: Option<String>,
    pub created_at_ms: i64,
}

impl From<CustomReciter> for FfiCustomReciter {
    fn from(r: CustomReciter) -> Self {
        Self {
            id: r.id,
            name: r.name,
            image_uri: r.image_uri,
            created_at_ms: r.created_at_ms,
        }
    }
}

impl From<FfiCustomReciter> for CustomReciter {
    fn from(r: FfiCustomReciter) -> Self {
        Self {
            id: r.id,
            name: r.name,
            image_uri: r.image_uri,
            created_at_ms: r.created_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiUserUpload {
    pub id: String,
    pub local_path: String,
    pub original_filename: String,
    pub title: Option<String>,
    pub reciter_id: Option<String>,
    pub custom_reciter_id: Option<String>,
    pub surah_number: Option<u16>,
    pub start_verse: Option<u16>,
    pub end_verse: Option<u16>,
    pub duration_ms: Option<u64>,
    pub upload_type: Option<FfiUserUploadType>,
    pub category: Option<FfiUserUploadCategory>,
    pub rewayah: Option<String>,
    pub style: Option<String>,
    pub recording_type: Option<FfiUploadRecordingType>,
    pub is_personal: bool,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl From<UserUpload> for FfiUserUpload {
    fn from(u: UserUpload) -> Self {
        Self {
            id: u.id,
            local_path: u.local_path,
            original_filename: u.original_filename,
            title: u.title,
            reciter_id: u.reciter_id,
            custom_reciter_id: u.custom_reciter_id,
            surah_number: u.surah_number,
            start_verse: u.start_verse,
            end_verse: u.end_verse,
            duration_ms: u.duration_ms,
            upload_type: u.upload_type.map(Into::into),
            category: u.category.map(Into::into),
            rewayah: u.rewayah,
            style: u.style,
            recording_type: u.recording_type.map(Into::into),
            is_personal: u.is_personal,
            created_at_ms: u.created_at_ms,
            updated_at_ms: u.updated_at_ms,
        }
    }
}

impl From<FfiUserUpload> for UserUpload {
    fn from(u: FfiUserUpload) -> Self {
        Self {
            id: u.id,
            local_path: u.local_path,
            original_filename: u.original_filename,
            title: u.title,
            reciter_id: u.reciter_id,
            custom_reciter_id: u.custom_reciter_id,
            surah_number: u.surah_number,
            start_verse: u.start_verse,
            end_verse: u.end_verse,
            duration_ms: u.duration_ms,
            upload_type: u.upload_type.map(Into::into),
            category: u.category.map(Into::into),
            rewayah: u.rewayah,
            style: u.style,
            recording_type: u.recording_type.map(Into::into),
            is_personal: u.is_personal,
            created_at_ms: u.created_at_ms,
            updated_at_ms: u.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiDownloadPackKind {
    AudioSurah,
    Translation,
    Tafseer,
    Wbw,
    MushafDb,
    Font,
    Adhkar,
}

impl From<DownloadPackKind> for FfiDownloadPackKind {
    fn from(k: DownloadPackKind) -> Self {
        match k {
            DownloadPackKind::AudioSurah => Self::AudioSurah,
            DownloadPackKind::Translation => Self::Translation,
            DownloadPackKind::Tafseer => Self::Tafseer,
            DownloadPackKind::Wbw => Self::Wbw,
            DownloadPackKind::MushafDb => Self::MushafDb,
            DownloadPackKind::Font => Self::Font,
            DownloadPackKind::Adhkar => Self::Adhkar,
        }
    }
}

impl From<FfiDownloadPackKind> for DownloadPackKind {
    fn from(k: FfiDownloadPackKind) -> Self {
        match k {
            FfiDownloadPackKind::AudioSurah => Self::AudioSurah,
            FfiDownloadPackKind::Translation => Self::Translation,
            FfiDownloadPackKind::Tafseer => Self::Tafseer,
            FfiDownloadPackKind::Wbw => Self::Wbw,
            FfiDownloadPackKind::MushafDb => Self::MushafDb,
            FfiDownloadPackKind::Font => Self::Font,
            FfiDownloadPackKind::Adhkar => Self::Adhkar,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiDownloadStatus {
    Queued,
    Downloading,
    Paused,
    Completed,
    Failed,
    Cancelled,
}

impl From<DownloadStatus> for FfiDownloadStatus {
    fn from(s: DownloadStatus) -> Self {
        match s {
            DownloadStatus::Queued => Self::Queued,
            DownloadStatus::Downloading => Self::Downloading,
            DownloadStatus::Paused => Self::Paused,
            DownloadStatus::Completed => Self::Completed,
            DownloadStatus::Failed => Self::Failed,
            DownloadStatus::Cancelled => Self::Cancelled,
        }
    }
}

impl From<FfiDownloadStatus> for DownloadStatus {
    fn from(s: FfiDownloadStatus) -> Self {
        match s {
            FfiDownloadStatus::Queued => Self::Queued,
            FfiDownloadStatus::Downloading => Self::Downloading,
            FfiDownloadStatus::Paused => Self::Paused,
            FfiDownloadStatus::Completed => Self::Completed,
            FfiDownloadStatus::Failed => Self::Failed,
            FfiDownloadStatus::Cancelled => Self::Cancelled,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadPackRecord {
    pub pack_id: String,
    pub kind: FfiDownloadPackKind,
    pub status: FfiDownloadStatus,
    pub bytes_downloaded: u64,
    pub total_bytes: u64,
    pub local_path: Option<String>,
    pub sha256: Option<String>,
    pub metadata_json: String,
    pub error_message: Option<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl From<DownloadPackRecord> for FfiDownloadPackRecord {
    fn from(r: DownloadPackRecord) -> Self {
        Self {
            pack_id: r.pack_id,
            kind: r.kind.into(),
            status: r.status.into(),
            bytes_downloaded: r.bytes_downloaded,
            total_bytes: r.total_bytes,
            local_path: r.local_path,
            sha256: r.sha256,
            metadata_json: r.metadata_json,
            error_message: r.error_message,
            created_at_ms: r.created_at_ms,
            updated_at_ms: r.updated_at_ms,
        }
    }
}

impl From<FfiDownloadPackRecord> for DownloadPackRecord {
    fn from(r: FfiDownloadPackRecord) -> Self {
        Self {
            pack_id: r.pack_id,
            kind: r.kind.into(),
            status: r.status.into(),
            bytes_downloaded: r.bytes_downloaded,
            total_bytes: r.total_bytes,
            local_path: r.local_path,
            sha256: r.sha256,
            metadata_json: r.metadata_json,
            error_message: r.error_message,
            created_at_ms: r.created_at_ms,
            updated_at_ms: r.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadStorageSummary {
    pub total_bytes: u64,
    pub total_packs: u32,
    pub audio_surah_bytes: u64,
    pub translation_bytes: u64,
    pub tafseer_bytes: u64,
    pub wbw_bytes: u64,
    pub mushaf_db_bytes: u64,
    pub font_bytes: u64,
    pub adhkar_bytes: u64,
}

impl From<DownloadStorageSummary> for FfiDownloadStorageSummary {
    fn from(s: DownloadStorageSummary) -> Self {
        Self {
            total_bytes: s.total_bytes,
            total_packs: s.total_packs,
            audio_surah_bytes: s.audio_surah_bytes,
            translation_bytes: s.translation_bytes,
            tafseer_bytes: s.tafseer_bytes,
            wbw_bytes: s.wbw_bytes,
            mushaf_db_bytes: s.mushaf_db_bytes,
            font_bytes: s.font_bytes,
            adhkar_bytes: s.adhkar_bytes,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPreferenceEntry {
    pub key: String,
    pub value: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, uniffi::Record)]
pub struct FfiRnV2FullMigrationReport {
    pub bookmarks_imported: u32,
    pub notes_imported: u32,
    pub highlights_imported: u32,
    pub playlists_imported: u32,
    pub playlist_items_imported: u32,
    pub reading_progress_imported: u32,
    pub listening_history_imported: u32,
    pub favorite_reciters_imported: u32,
    pub favorite_surahs_imported: u32,
    pub favorite_adhkar_imported: u32,
    pub tasbih_counts_imported: u32,
    pub khatmah_plans_imported: u32,
    pub custom_reciters_imported: u32,
    pub user_uploads_imported: u32,
    pub downloads_imported: u32,
    pub preferences_imported: u32,
    pub skipped_invalid: u32,
    #[uniffi(default = 0)]
    pub recitation_takes_imported: u32,
    #[uniffi(default = 0)]
    pub recitation_take_ayat_imported: u32,
    #[uniffi(default = 0)]
    pub recitation_word_results_imported: u32,
    #[uniffi(default = 0)]
    pub recitation_dismissed_flags_imported: u32,
    #[uniffi(default = 0)]
    pub timestamps_cached_surahs_imported: u32,
    #[uniffi(default = 0)]
    pub timestamps_ayahs_imported: u32,
    #[uniffi(default = 0)]
    pub tafaseer_editions_imported: u32,
    #[uniffi(default = 0)]
    pub tafaseer_verses_imported: u32,
    #[uniffi(default = 0)]
    pub translation_editions_imported: u32,
    #[uniffi(default = 0)]
    pub translation_verses_imported: u32,
    #[uniffi(default = 0)]
    pub search_history_imported: u32,
    #[uniffi(default = 0)]
    pub share_handoffs_imported: u32,
    #[uniffi(default = 0)]
    pub widget_pending_tasbeeh_drained: u32,
    #[uniffi(default = 0)]
    pub widget_pending_events_drained: u32,
    #[uniffi(default = 0)]
    pub reciter_merges_applied: u32,
    #[uniffi(default = 0)]
    pub download_sizes_recomputed: u32,
}

impl From<RnV2FullMigrationReport> for FfiRnV2FullMigrationReport {
    fn from(r: RnV2FullMigrationReport) -> Self {
        Self {
            bookmarks_imported: clamp_u32(r.bookmarks_imported),
            notes_imported: clamp_u32(r.notes_imported),
            highlights_imported: clamp_u32(r.highlights_imported),
            playlists_imported: clamp_u32(r.playlists_imported),
            playlist_items_imported: clamp_u32(r.playlist_items_imported),
            reading_progress_imported: clamp_u32(r.reading_progress_imported),
            listening_history_imported: clamp_u32(r.listening_history_imported),
            favorite_reciters_imported: clamp_u32(r.favorite_reciters_imported),
            favorite_surahs_imported: clamp_u32(r.favorite_surahs_imported),
            favorite_adhkar_imported: clamp_u32(r.favorite_adhkar_imported),
            tasbih_counts_imported: clamp_u32(r.tasbih_counts_imported),
            khatmah_plans_imported: clamp_u32(r.khatmah_plans_imported),
            custom_reciters_imported: clamp_u32(r.custom_reciters_imported),
            user_uploads_imported: clamp_u32(r.user_uploads_imported),
            downloads_imported: clamp_u32(r.downloads_imported),
            preferences_imported: clamp_u32(r.preferences_imported),
            skipped_invalid: clamp_u32(r.skipped_invalid),
            recitation_takes_imported: clamp_u32(r.recitation_takes_imported),
            recitation_take_ayat_imported: clamp_u32(r.recitation_take_ayat_imported),
            recitation_word_results_imported: clamp_u32(r.recitation_word_results_imported),
            recitation_dismissed_flags_imported: clamp_u32(r.recitation_dismissed_flags_imported),
            timestamps_cached_surahs_imported: clamp_u32(r.timestamps_cached_surahs_imported),
            timestamps_ayahs_imported: clamp_u32(r.timestamps_ayahs_imported),
            tafaseer_editions_imported: clamp_u32(r.tafaseer_editions_imported),
            tafaseer_verses_imported: clamp_u32(r.tafaseer_verses_imported),
            translation_editions_imported: clamp_u32(r.translation_editions_imported),
            translation_verses_imported: clamp_u32(r.translation_verses_imported),
            search_history_imported: clamp_u32(r.search_history_imported),
            share_handoffs_imported: clamp_u32(r.share_handoffs_imported),
            widget_pending_tasbeeh_drained: clamp_u32(r.widget_pending_tasbeeh_drained),
            widget_pending_events_drained: clamp_u32(r.widget_pending_events_drained),
            reciter_merges_applied: clamp_u32(r.reciter_merges_applied),
            download_sizes_recomputed: clamp_u32(r.download_sizes_recomputed),
        }
    }
}

/// Per-category row count verification entry inside [`FfiMigrationVerificationReport`].
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCategoryVerification {
    pub category: String,
    pub source_count: u32,
    pub migrated_count: u32,
    pub passed: bool,
    pub note: Option<String>,
}

impl From<CategoryVerification> for FfiCategoryVerification {
    fn from(c: CategoryVerification) -> Self {
        Self {
            category: c.category,
            source_count: clamp_u32(c.source_count),
            migrated_count: clamp_u32(c.migrated_count),
            passed: c.passed,
            note: c.note,
        }
    }
}

/// Read-only audit of on-disk user media artifacts preserved untouched across RN v2 -> Bayaan 4.0 upgrade.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiMediaContinuityReport {
    pub downloaded_mp3_files_found: u32,
    pub downloaded_mp3_total_bytes: u64,
    pub stale_part_files_detected: u32,
    pub qcf_v4_fonts_preserved: u32,
    pub legacy_qcf_v2_fonts_detected: u32,
    pub user_recitation_files_found: u32,
    pub tilawa_onnx_models_found: u32,
    pub missing_tracked_upload_files: Vec<String>,
}

impl From<MediaContinuityReport> for FfiMediaContinuityReport {
    fn from(r: MediaContinuityReport) -> Self {
        Self {
            downloaded_mp3_files_found: clamp_u32(r.downloaded_mp3_files_found),
            downloaded_mp3_total_bytes: r.downloaded_mp3_total_bytes,
            stale_part_files_detected: clamp_u32(r.stale_part_files_detected),
            qcf_v4_fonts_preserved: clamp_u32(r.qcf_v4_fonts_preserved),
            legacy_qcf_v2_fonts_detected: clamp_u32(r.legacy_qcf_v2_fonts_detected),
            user_recitation_files_found: clamp_u32(r.user_recitation_files_found),
            tilawa_onnx_models_found: clamp_u32(r.tilawa_onnx_models_found),
            missing_tracked_upload_files: r.missing_tracked_upload_files,
        }
    }
}

/// Complete verification report returned by `verify_ios_rn_v2_migration` and
/// `verify_android_rn_v2_migration` (`IR-AND-001`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiMigrationVerificationReport {
    pub passed: bool,
    pub migration_completed: bool,
    pub journal_stages_completed: u32,
    pub journal_stages_total: u32,
    pub categories: Vec<FfiCategoryVerification>,
    pub media_continuity: FfiMediaContinuityReport,
    pub verification_checksum: String,
    pub mismatches: Vec<String>,
}

impl From<MigrationVerificationReport> for FfiMigrationVerificationReport {
    fn from(r: MigrationVerificationReport) -> Self {
        Self {
            passed: r.passed,
            migration_completed: r.migration_completed,
            journal_stages_completed: clamp_u32(r.journal_stages_completed),
            journal_stages_total: clamp_u32(r.journal_stages_total),
            categories: r.categories.into_iter().map(Into::into).collect(),
            media_continuity: r.media_continuity.into(),
            verification_checksum: r.verification_checksum,
            mismatches: r.mismatches,
        }
    }
}

/// Persistent row inside `UserDb`'s `migration_journal` table.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiMigrationJournalEntry {
    pub stage: String,
    pub status: String,
    pub schema_version: u32,
    pub checksum: String,
    pub rows_imported: u32,
    pub updated_at_ms: i64,
}

impl From<MigrationJournalEntry> for FfiMigrationJournalEntry {
    fn from(e: MigrationJournalEntry) -> Self {
        Self {
            stage: e.stage,
            status: e.status,
            schema_version: e.schema_version,
            checksum: e.checksum,
            rows_imported: clamp_u32(e.rows_imported),
            updated_at_ms: e.updated_at,
        }
    }
}

/// Key classification returned by `classify_widget_prefs_keys` so Android/iOS callers clear
/// only drained transient widget keys after verification while leaving `config.<appWidgetId>` untouched.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetPrefsKeyClassification {
    pub drainable_keys: Vec<String>,
    pub preserved_config_keys: Vec<String>,
}
