//! Portable domain DTOs for the Rust download coordinator (ADR-009 / FFI_SPEC §3.7).
//!
//! Rust produces declarative [`DownloadSpec`] / [`DownloadPlan`] directives and owns
//! state transitions, retry/backoff rules, `.part` atomic commit paths, and SHA-256
//! verification while thin native platform executors (`URLSession` / `OkHttp`) perform
//! strictly HTTP/TLS byte transfer.

use serde::{Deserialize, Serialize};

/// Category of downloadable Bayaan offline asset.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum DownloadKind {
    /// On-demand QCF V4 (1440/1441H) per-page Tajweed font (`Documents/qcf-fonts/p{page}-v4.ttf`).
    QcfFont,
    /// Tilawa `'v1'` or `'v0'` streaming ONNX listener model.
    TilawaModel,
    /// Tilawa `'v1'` `ref-v3.json` or `'v0'` `zipformer_quran.json` reference corpus.
    TilawaReference,
    /// `secondLook` `quran-asr-small.int8.onnx` judge model.
    TilawaSecondLookModel,
    /// Reciter surah MP3 (`Documents/{padded3}_{reciterId}[_{rewayatId}].mp3`).
    SurahAudio,
    /// Full Quran translation edition JSON from AlQuran.cloud.
    Translation,
    /// Single surah chapter Tafseer JSON from Quran.com v4.
    TafseerChapter,
    /// Word-by-word language overlay pack.
    WbwOverlay,
    /// Follow-along ayah timestamps JSON from R2 CDN.
    Timestamps,
    /// Optional Mushaf SQLite database pack.
    MushafDb,
    /// Bundled/downloadable Adhkar audio pack.
    AdhkarAudio,
}

impl DownloadKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::QcfFont => "qcf_font",
            Self::TilawaModel => "tilawa_model",
            Self::TilawaReference => "tilawa_reference",
            Self::TilawaSecondLookModel => "tilawa_second_look_model",
            Self::SurahAudio => "surah_audio",
            Self::Translation => "translation",
            Self::TafseerChapter => "tafseer_chapter",
            Self::WbwOverlay => "wbw_overlay",
            Self::Timestamps => "timestamps",
            Self::MushafDb => "mushaf_db",
            Self::AdhkarAudio => "adhkar_audio",
        }
    }
}

/// Lifecycle state of a coordinated download task.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum DownloadState {
    Pending,
    Downloading,
    Paused,
    Verifying,
    Completed,
    Failed,
    Cancelled,
}

impl DownloadState {
    /// True when the task has reached a terminal state (`Completed`, `Failed`, or `Cancelled`).
    pub const fn is_terminal(self) -> bool {
        matches!(self, Self::Completed | Self::Failed | Self::Cancelled)
    }
}

/// Concrete single-file download directive emitted by Rust for the platform HTTP executor.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct DownloadSpec {
    /// Deterministic unique task identifier.
    pub task_id: String,
    pub kind: DownloadKind,
    /// Fully-qualified remote HTTPS URL (including any R2 `?v=2` cache-buster).
    pub url: String,
    /// Temporary `.part` staging path written during transfer.
    pub part_path: String,
    /// Final destination path promoted atomically after verification.
    pub final_path: String,
    /// Container-UUID-safe path relative to `Documents/` (persisted in `UserDb`).
    pub relative_path: String,
    /// Pinned exact byte size when known (e.g. Tilawa ONNX models).
    pub expected_bytes: Option<u64>,
    /// Lowercase hex SHA-256 digest when pinned (verified in Rust before atomic rename).
    pub expected_sha256: Option<String>,
    /// Whether cellular transfer is allowed by default.
    pub allow_cellular: bool,
    /// JSON metadata describing domain keys (`page`, `reciter_id`, `rewayat_id`, `surah`, etc.).
    pub metadata_json: String,
}

/// Multi-file or single-file download plan plus optional legacy cleanup patterns.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct DownloadPlan {
    pub plan_id: String,
    pub kind: DownloadKind,
    pub specs: Vec<DownloadSpec>,
    pub total_expected_bytes: Option<u64>,
    /// Legacy filename regex patterns to sweep (e.g. `^QCF2\d{3}\.ttf(\.download)?$`).
    pub legacy_cleanup_patterns: Vec<String>,
}

/// Snapshot of a tracked download task's runtime state and progress.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct DownloadStatus {
    pub task_id: String,
    pub kind: DownloadKind,
    pub state: DownloadState,
    pub bytes_done: u64,
    pub bytes_total: Option<u64>,
    pub attempt: u32,
    pub retry_after_ms: Option<u64>,
    pub error_code: Option<String>,
    pub error_message: Option<String>,
    pub final_path: String,
    pub updated_at_ms: i64,
}

/// Action returned by the download coordinator after verifying a completed `.part` file.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum DownloadCommitAction {
    /// Verification passed; promote `part_path` -> `final_path` atomically.
    CommitAtomicRename {
        part_path: String,
        final_path: String,
        verified_bytes: u64,
        sha256_hex: String,
    },
    /// Destination already exists and matches pinned size/checksum.
    AlreadyComplete {
        final_path: String,
        verified_bytes: u64,
    },
    /// Verification failed; delete the staged file and surface error.
    DeleteCorruptAndFail { part_path: String, reason: String },
}

/// Retry/backoff verdict emitted by Rust when a platform transfer fails.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum DownloadRetryDecision {
    Retry { delay_ms: u64, next_attempt: u32 },
    GiveUp { reason: String },
}

/// Result of scanning for orphaned `.part`, `.download`, `QCF2*`, and `CFNetworkDownload_*.tmp` files.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct OrphanSweepPlan {
    /// Exact file paths safe to delete.
    pub paths_to_delete: Vec<String>,
    /// Cache entries that MUST NEVER be deleted by cache clearing (`IN_USE_CACHE_ENTRIES`).
    pub protected_cache_entries: Vec<String>,
}
