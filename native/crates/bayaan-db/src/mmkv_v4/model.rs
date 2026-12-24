//! The store ids and Meta v4 header, the decoded store snapshot and the decoders of its values.

use std::collections::BTreeMap;
use std::path::PathBuf;

use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::*;

/// Byte size of `mmkv::MMKVMetaInfo` (version 4) prior to OS page-size mmap padding.
pub const MMKV_META_INFO_SIZE: usize = 112;

/// MMKV meta version constants matching `MMKVCore/Core/MMKVMetaInfo.hpp`.
pub const MMKV_META_VERSION_DEFAULT: u32 = 0;
pub const MMKV_META_VERSION_SEQUENCE: u32 = 1;
pub const MMKV_META_VERSION_RANDOM_IV: u32 = 2;
pub const MMKV_META_VERSION_ACTUAL_SIZE: u32 = 3;
pub const MMKV_META_VERSION_FLAG: u32 = 4;

/// `MMKVMetaInfo.m_flags` bit 0: per-key expiration trailer enabled (0 for all Bayaan stores).
pub const MMKV_FLAG_ENABLE_KEY_EXPIRE: u64 = 1 << 0;

/// All 8 Bayaan React Native v2 MMKV store identifiers.
pub const MMKV_STORE_I18N: &str = "i18n";
pub const MMKV_STORE_TABLET_SIDEBAR: &str = "tablet-sidebar";
pub const MMKV_STORE_ANALYTICS: &str = "analytics";
pub const MMKV_STORE_ANALYTICS_AGGREGATION: &str = "analytics-aggregation";
pub const MMKV_STORE_MUSHAF_SESSION: &str = "mushaf-session";
pub const MMKV_STORE_TIMING_SET_REWAYAH: &str = "timing-set-rewayah";
pub const MMKV_STORE_MUSHAF_LAYOUTS: &str = "mushaf-layouts";
pub const MMKV_STORE_MUSHAF_LINE_FITS: &str = "mushaf-line-fits";

/// The 6 Bayaan MMKV stores containing migratable user preferences/state/analytics.
pub const MMKV_MIGRATABLE_STORE_IDS: [&str; 6] = [
    MMKV_STORE_I18N,
    MMKV_STORE_TABLET_SIDEBAR,
    MMKV_STORE_ANALYTICS,
    MMKV_STORE_ANALYTICS_AGGREGATION,
    MMKV_STORE_MUSHAF_SESSION,
    MMKV_STORE_TIMING_SET_REWAYAH,
];

/// The 2 Bayaan MMKV stores that are disposable rebuildable layout caches and MUST be skipped.
pub const MMKV_SKIPPED_CACHE_STORE_IDS: [&str; 2] =
    [MMKV_STORE_MUSHAF_LAYOUTS, MMKV_STORE_MUSHAF_LINE_FITS];

/// Complete inventory of all 8 Bayaan MMKV store IDs (6 migratable + 2 skipped caches).
pub const MMKV_ALL_STORE_IDS: [&str; 8] = [
    MMKV_STORE_I18N,
    MMKV_STORE_TABLET_SIDEBAR,
    MMKV_STORE_ANALYTICS,
    MMKV_STORE_ANALYTICS_AGGREGATION,
    MMKV_STORE_MUSHAF_SESSION,
    MMKV_STORE_TIMING_SET_REWAYAH,
    MMKV_STORE_MUSHAF_LAYOUTS,
    MMKV_STORE_MUSHAF_LINE_FITS,
];

/// Returns `true` if `store_id` is one of the disposable Mushaf layout/line-fit cache stores
/// (`mushaf-layouts` or `mushaf-line-fits`) that migration explicitly skips.
pub fn is_skipped_mmkv_cache_store(store_id: &str) -> bool {
    MMKV_SKIPPED_CACHE_STORE_IDS.contains(&store_id)
}

/// Decoded header from an MMKV `<store_id>.crc` companion file (`mmkv::MMKVMetaInfo`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvMetaInfo {
    /// IEEE CRC32 over `data[4 .. 4 + actual_size]`.
    pub crc_digest: u32,
    /// `MMKVVersion` (`0..=4`; MMKVCore 2.4.0 writes `4`).
    pub version: u32,
    /// Full write-back sequence counter.
    pub sequence: u32,
    /// 16-byte AES IV (all zeroes for unencrypted stores).
    pub iv: [u8; 16],
    /// Authoritative payload byte length when `version >= 3` (at `.crc[28..32]`).
    pub actual_size: u32,
    /// `m_lastConfirmedMetaInfo.lastActualSize` (at `.crc[32..36]`).
    pub last_confirmed_actual_size: u32,
    /// `m_lastConfirmedMetaInfo.lastCRCDigest` (at `.crc[36..40]`).
    pub last_confirmed_crc_digest: u32,
    /// `m_flags` bitmask (at `.crc[104..112]`).
    pub flags: u64,
}

impl MmkvMetaInfo {
    /// Returns `true` if the meta header indicates AES encryption (`m_vector != 0`).
    pub fn is_encrypted(&self) -> bool {
        self.iv.iter().any(|&b| b != 0)
    }

    /// Returns `true` if `EnableKeyExpire` (bit 0) is set in `m_flags`.
    pub fn enable_key_expire(&self) -> bool {
        (self.flags & MMKV_FLAG_ENABLE_KEY_EXPIRE) != 0
    }
}

/// Indicates where an [`MmkvStoreData`] snapshot was loaded from.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum MmkvSourceOrigin {
    /// Neither primary nor fallback files existed on disk.
    Missing,
    /// Store ID is a disposable cache (`mushaf-layouts` / `mushaf-line-fits`) and was skipped.
    SkippedCache,
    /// Loaded from `primary_dir` (iOS App Group root or Android `<filesDir>/mmkv`).
    Primary,
    /// Loaded from `fallback_dir` (iOS pre-AppGroup `<Documents>/mmkv`).
    Fallback,
    /// Loaded directly from an explicit file path.
    DirectPath,
    /// Parsed directly from an in-memory byte slice.
    InMemory,
}

/// Non-fatal integrity and recovery telemetry from decoding an MMKV store.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvParseDiagnostics {
    /// Payload size declared by `.crc[28..32]` (v3+) or `data[0..4]` (legacy).
    pub declared_actual_size: usize,
    /// Actual number of payload bytes consumed before EOF or tail stop.
    pub parsed_payload_bytes: usize,
    /// Total valid log records decoded (including overwrites and tombstones).
    pub records_decoded: usize,
    /// Number of `outer_val_len == 0` tombstone deletions applied.
    pub tombstones_applied: usize,
    /// `Some(true)` if CRC32 matched `.crc[0..4]`, `Some(false)` on mismatch/truncation, `None` if no `.crc`.
    pub crc_valid: Option<bool>,
    /// When `crc_valid == Some(false)` and `last_confirmed_actual_size > 0`, indicates whether the
    /// last-confirmed checkpoint prefix matched `last_confirmed_crc_digest`.
    pub last_confirmed_crc_valid: Option<bool>,
    /// `true` if the data file ended earlier than `4 + declared_actual_size`, or ended mid-record,
    /// or contained corrupt trailing bytes that were safely discarded.
    pub truncated_tail: bool,
    /// Payload-relative byte offset where tail recovery stopped (if `truncated_tail` is `true`).
    pub corrupt_tail_offset: Option<usize>,
}

/// Decoded MMKV store snapshot preserving raw value bytes per live key.
///
/// MMKV stores are untyped on disk; use [`MmkvStoreData::get_string`], [`MmkvStoreData::get_f64`],
/// [`MmkvStoreData::get_bool`], [`MmkvStoreData::get_bytes`], or [`MmkvStoreData::get_json`]
/// according to the schema of each key.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvStoreData {
    pub store_id: String,
    pub exists: bool,
    pub skipped_cache: bool,
    pub origin: MmkvSourceOrigin,
    pub source_path: Option<PathBuf>,
    pub meta: Option<MmkvMetaInfo>,
    pub entries: BTreeMap<String, Vec<u8>>,
    pub diagnostics: MmkvParseDiagnostics,
}

impl MmkvStoreData {
    /// Constructs an empty snapshot representing a missing (not yet created) MMKV store.
    pub fn missing(store_id: impl Into<String>) -> Self {
        Self {
            store_id: store_id.into(),
            exists: false,
            skipped_cache: false,
            origin: MmkvSourceOrigin::Missing,
            source_path: None,
            meta: None,
            entries: BTreeMap::new(),
            diagnostics: MmkvParseDiagnostics::default(),
        }
    }

    /// Constructs an empty snapshot representing a deliberately skipped disposable cache store.
    pub fn skipped_cache(store_id: impl Into<String>) -> Self {
        Self {
            store_id: store_id.into(),
            exists: false,
            skipped_cache: true,
            origin: MmkvSourceOrigin::SkippedCache,
            source_path: None,
            meta: None,
            entries: BTreeMap::new(),
            diagnostics: MmkvParseDiagnostics::default(),
        }
    }

    /// Number of live (non-tombstoned) keys in the store.
    pub fn len(&self) -> usize {
        self.entries.len()
    }

    /// Returns `true` when there are zero live keys.
    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    /// Returns `true` if `key` is currently live in the store.
    pub fn contains_key(&self, key: &str) -> bool {
        self.entries.contains_key(key)
    }

    /// Iterates over all live keys in sorted order.
    pub fn keys(&self) -> impl Iterator<Item = &str> {
        self.entries.keys().map(String::as_str)
    }

    /// Returns the raw encoded value bytes (`val_bytes`) for `key`.
    pub fn get_raw(&self, key: &str) -> Option<&[u8]> {
        self.entries.get(key).map(Vec::as_slice)
    }

    /// Decodes a double-length-prefixed UTF-8 string value (`[inner_varint][utf8]`).
    pub fn get_string(&self, key: &str) -> Option<String> {
        let raw = self.get_raw(key)?;
        decode_mmkv_string(raw)
    }

    /// Decodes a double-length-prefixed byte buffer (`[inner_varint][bytes]`).
    pub fn get_bytes(&self, key: &str) -> Option<&[u8]> {
        let raw = self.get_raw(key)?;
        decode_mmkv_bytes(raw)
    }

    /// Decodes an 8-byte IEEE-754 little-endian `f64` number value.
    pub fn get_f64(&self, key: &str) -> Option<f64> {
        let raw = self.get_raw(key)?;
        decode_mmkv_f64(raw)
    }

    /// Decodes a 1-byte boolean value (`[0x00]` => `false`, `[0x01]` => `true`).
    pub fn get_bool(&self, key: &str) -> Option<bool> {
        let raw = self.get_raw(key)?;
        decode_mmkv_bool(raw)
    }

    /// Decodes a double-length-prefixed UTF-8 string and parses it as JSON.
    pub fn get_json(&self, key: &str) -> BayaanResult<Option<Value>> {
        let Some(raw) = self.get_raw(key) else {
            return Ok(None);
        };
        let Some(text) = decode_mmkv_string(raw) else {
            return Err(BayaanError::SerializationError {
                message: format!(
                    "MMKV store '{}' key '{}' is not a valid double-length UTF-8 string",
                    self.store_id, key
                ),
            });
        };
        let value =
            serde_json::from_str::<Value>(&text).map_err(|e| BayaanError::SerializationError {
                message: format!(
                    "MMKV store '{}' key '{}' contains invalid JSON: {e}",
                    self.store_id, key
                ),
            })?;
        Ok(Some(value))
    }
}

/// Parses an MMKV `.crc` companion byte slice (`mmkv::MMKVMetaInfo`).
///
/// Tolerates truncated `.crc` files gracefully: returns `None` when fewer than 8 bytes
/// are available (not enough for `m_crcDigest` + `m_version`), and zero-defaults any
/// trailing fields beyond the available slice length.
pub fn parse_mmkv_meta_info(crc_bytes: &[u8]) -> Option<MmkvMetaInfo> {
    if crc_bytes.len() < 8 {
        return None;
    }
    let crc_digest = read_u32_le(crc_bytes, 0)?;
    let version = read_u32_le(crc_bytes, 4)?;
    let sequence = read_u32_le(crc_bytes, 8).unwrap_or(0);
    let mut iv = [0u8; 16];
    if let Some(iv_slice) = crc_bytes.get(12..28) {
        iv.copy_from_slice(iv_slice);
    }
    let actual_size = read_u32_le(crc_bytes, 28).unwrap_or(0);
    let last_confirmed_actual_size = read_u32_le(crc_bytes, 32).unwrap_or(0);
    let last_confirmed_crc_digest = read_u32_le(crc_bytes, 36).unwrap_or(0);
    let flags = read_u64_le(crc_bytes, 104).unwrap_or(0);

    Some(MmkvMetaInfo {
        crc_digest,
        version,
        sequence,
        iv,
        actual_size,
        last_confirmed_actual_size,
        last_confirmed_crc_digest,
        flags,
    })
}

/// Decodes a double-length-prefixed MMKV string (`varint32(str_len) || utf8_bytes`).
pub fn decode_mmkv_string(val_bytes: &[u8]) -> Option<String> {
    let inner = decode_mmkv_bytes(val_bytes)?;
    std::str::from_utf8(inner).ok().map(str::to_owned)
}

/// Decodes a double-length-prefixed MMKV byte buffer (`varint32(len) || raw_bytes`).
pub fn decode_mmkv_bytes(val_bytes: &[u8]) -> Option<&[u8]> {
    let mut cursor = 0usize;
    let inner_len = read_varint32(val_bytes, &mut cursor)? as usize;
    let end = cursor.checked_add(inner_len)?;
    if end != val_bytes.len() {
        return None;
    }
    val_bytes.get(cursor..end)
}

/// Decodes an MMKV `double` value (exact 8-byte IEEE-754 little-endian `f64`).
pub fn decode_mmkv_f64(val_bytes: &[u8]) -> Option<f64> {
    let arr: [u8; 8] = val_bytes.try_into().ok()?;
    Some(f64::from_le_bytes(arr))
}

/// Decodes an MMKV `bool` value (exact 1-byte `[0x00]` => `false`, `[0x01]` => `true`).
pub fn decode_mmkv_bool(val_bytes: &[u8]) -> Option<bool> {
    if val_bytes.len() != 1 {
        return None;
    }
    match val_bytes.first().copied() {
        Some(0) => Some(false),
        Some(1) => Some(true),
        _ => None,
    }
}
