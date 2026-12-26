use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Unified result alias used across Bayaan core crates.
pub type BayaanResult<T> = Result<T, BayaanError>;

/// Structured, UniFFI-exportable error type shared by all Bayaan Rust crates.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Error, uniffi::Error)]
pub enum BayaanError {
    /// Surah number outside the valid 1..=114 range.
    #[error("invalid surah number {surah}: expected 1..=114")]
    InvalidSurah { surah: u16 },

    /// Ayah number outside 1..=max_ayah for the given surah.
    #[error("invalid ayah {ayah} for surah {surah}: expected 1..={max_ayah}")]
    InvalidAyah {
        surah: u16,
        ayah: u16,
        max_ayah: u16,
    },

    /// Malformed verse key string (expected `"<surah>:<ayah>"`).
    #[error("invalid verse key '{input}'")]
    InvalidVerseKey { input: String },

    /// Verse index outside 0..6236.
    #[error("invalid verse index {index}: expected 0..6236")]
    InvalidVerseIndex { index: u16 },

    /// Mushaf page number outside valid bounds for the active script.
    #[error("invalid mushaf page {page}: expected 1..={max_page}")]
    InvalidPage { page: u16, max_page: u16 },

    /// Unrecognized rewayah identifier or alias.
    #[error("unsupported rewayah '{input}'")]
    UnsupportedRewayah { input: String },

    /// Requested SQLite database has not been opened or initialized.
    #[error("database '{name}' is not open")]
    DatabaseNotOpen { name: String },

    /// SQLite query, integrity, or schema error.
    #[error("database error: {message}")]
    DatabaseError { message: String },

    /// Raw-deflate or archive decompression failure (e.g., `irab-v2.db` passages).
    #[error("decompression error: {message}")]
    DecompressionError { message: String },

    /// JSON or binary payload decoding error.
    #[error("serialization error: {message}")]
    SerializationError { message: String },

    /// Requested entity does not exist.
    #[error("{entity} not found: '{key}'")]
    NotFound { entity: String, key: String },

    /// Caller passed an invalid parameter value.
    #[error("invalid argument: {message}")]
    InvalidArgument { message: String },

    /// Audio arbiter or playback state error.
    #[error("audio error: {message}")]
    AudioError { message: String },

    /// Filesystem or asset I/O error.
    #[error("I/O error: {message}")]
    IoError { message: String },

    /// Operation was cancelled via cancellation token.
    #[error("operation cancelled")]
    Cancelled,
}
