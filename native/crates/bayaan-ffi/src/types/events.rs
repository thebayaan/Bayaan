//! Events the engine sends to the apps.

use bayaan_models::{DownloadKind, DownloadState};

use super::{FfiAssetLoadReport, FfiUnifiedAudioTransition};

/// Domains of `UserDb` state that changed in a committed transaction (`FFI_SPEC.md` §1.4).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiUserDataDomain {
    Settings,
    Bookmarks,
    Highlights,
    Notes,
    Playlists,
    LovedTracks,
    FavoriteReciters,
    RecentlyPlayed,
    Adhkar,
    Downloads,
    Uploads,
    RecitationLog,
    SearchHistory,
    Analytics,
}

/// Typed push events delivered from Rust to Swift/Kotlin via [`BayaanEngineObserver`].
///
/// Rust ALWAYS drops every engine lock BEFORE invoking `on_engine_event`.
#[derive(Debug, Clone, uniffi::Enum)]
#[allow(clippy::large_enum_variant)]
pub enum FfiEngineEvent {
    AssetsHydrated {
        report: FfiAssetLoadReport,
    },
    AudioTransition {
        transition: FfiUnifiedAudioTransition,
    },
    DownloadProgress {
        task_id: String,
        kind: DownloadKind,
        bytes_done: u64,
        bytes_total: Option<u64>,
        state: DownloadState,
    },
    UserDataChanged {
        domains: Vec<FfiUserDataDomain>,
    },
    MigrationProgress {
        stage: String,
        completed_stages: u32,
        total_stages: u32,
    },
    MemoryPressureHandled {
        freed_bytes_estimate: u64,
    },
    CatalogUpdated {
        catalog_version: String,
    },
}

/// Typed observer callback interface implemented by Swift/Kotlin coordinators (`FFI_SPEC.md` §1.4).
#[uniffi::export(callback_interface)]
pub trait BayaanEngineObserver: Send + Sync {
    fn on_engine_event(&self, event: FfiEngineEvent);
}
