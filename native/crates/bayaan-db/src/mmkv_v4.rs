//! Pure-Rust, zero-`unsafe`, fuzz-resilient MMKVCore 2.4.0 Meta v4 binary reader.
//!
//! Reads legacy React Native MMKV v4 (`react-native-mmkv` 4.3.2 / `MMKVCore` 2.4.0)
//! unencrypted binary stores on both iOS and Android without mutating source files:
//! - iOS primary: `<AppGroupContainer(group.com.bayaan.app)>/<id>` + `<id>.crc`
//!   (directly at the App Group root, NOT inside an `mmkv/` subdirectory)
//! - iOS pre-AppGroup fallback: `<Documents>/mmkv/<id>` + `<id>.crc`
//! - Android: `<filesDir>/mmkv/<id>` + `<id>.crc`
//!
//! ## Binary Layout (MMKVCore 2.4.0 Meta v4)
//! - `.crc` file (`mmkv::MMKVMetaInfo`, 112 bytes little-endian, mmap-padded to OS page size):
//!   - `[0..4]`: `m_crcDigest` (`u32` LE — IEEE CRC32 over `data[4 .. 4 + m_actualSize]`)
//!   - `[4..8]`: `m_version` (`u32` LE — `0..=4`, MMKVCore 2.4.0 writes `4`)
//!   - `[8..12]`: `m_sequence` (`u32` LE — full write-back counter)
//!   - `[12..28]`: `m_vector` (`[u8; 16]` — AES IV, all zero for unencrypted stores)
//!   - `[28..32]`: `m_actualSize` (`u32` LE — authoritative payload size when `m_version >= 3`)
//!   - `[32..36]`: `m_lastConfirmedMetaInfo.lastActualSize` (`u32` LE)
//!   - `[36..40]`: `m_lastConfirmedMetaInfo.lastCRCDigest` (`u32` LE)
//!   - `[40..104]`: `_reserved` (`[u32; 16]`)
//!   - `[104..112]`: `m_flags` (`u64` LE — bit 0 = `EnableKeyExpire`)
//! - Data file:
//!   - `[0..4]`: `Fixed32Size` (`u32` LE — left zeroed on Meta v3/v4 stores; used only when
//!     `m_version < 3` or `.crc` is absent)
//!   - `[4 .. 4 + actual_size]`: leading protobuf varint32 (skipped unconditionally, matching
//!     `MiniPBCoder::decodeOneMap`) followed by sequential append-only `(key_len, key, val_len, val)`
//!     records with last-write-wins semantics and `val_len == 0` delete tombstones.

#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used, clippy::expect_used)]

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};
use serde_json::Value;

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

/// Parses an MMKVCore 2.4.0 Meta v4 (or legacy v0..v3) data + optional `.crc` byte pair.
///
/// - Never panics on empty, truncated, or fuzzed inputs.
/// - Rejects AES-encrypted stores (`m_vector != [0; 16]`) with `BayaanError::SerializationError`.
/// - On CRC mismatch or truncated/corrupt tail, recovers every complete prior record cleanly
///   and records telemetry in `MmkvStoreData::diagnostics`.
pub fn parse_mmkv_bytes(
    store_id: &str,
    data_bytes: &[u8],
    crc_bytes: Option<&[u8]>,
) -> BayaanResult<MmkvStoreData> {
    if is_skipped_mmkv_cache_store(store_id) {
        return Ok(MmkvStoreData::skipped_cache(store_id));
    }

    let meta = crc_bytes.and_then(parse_mmkv_meta_info);
    if let Some(ref m) = meta
        && m.is_encrypted()
    {
        return Err(BayaanError::SerializationError {
            message: format!(
                "MMKV store '{store_id}' is encrypted (non-zero AES IV); all Bayaan v2 stores are expected to be unencrypted"
            ),
        });
    }

    let mut store = MmkvStoreData {
        store_id: store_id.to_owned(),
        exists: true,
        skipped_cache: false,
        origin: MmkvSourceOrigin::InMemory,
        source_path: None,
        meta: meta.clone(),
        entries: BTreeMap::new(),
        diagnostics: MmkvParseDiagnostics::default(),
    };

    if data_bytes.len() < 4 {
        if !data_bytes.is_empty() {
            store.diagnostics.truncated_tail = true;
            store.diagnostics.corrupt_tail_offset = Some(0);
            if meta.is_some() {
                store.diagnostics.crc_valid = Some(false);
            }
        }
        return Ok(store);
    }

    let header_size = read_u32_le(data_bytes, 0).unwrap_or(0) as usize;
    let crc_has_actual_size = crc_bytes.is_some_and(|b| b.len() >= 32);

    // Meta v3/v4 stores leave data[0..4] == 0 (or stale from pre-v3) and write the authoritative
    // payload length to .crc[28..32]. Legacy v0..v2 or missing-.crc stores use data[0..4].
    let declared_size = match &meta {
        Some(m) if m.version >= MMKV_META_VERSION_ACTUAL_SIZE && crc_has_actual_size => {
            m.actual_size as usize
        }
        Some(m) if header_size == 0 && crc_has_actual_size && m.actual_size > 0 => {
            m.actual_size as usize
        }
        _ => header_size,
    };

    store.diagnostics.declared_actual_size = declared_size;

    let available_payload = data_bytes.get(4..).unwrap_or(&[]);
    let payload_end = declared_size.min(available_payload.len());
    let payload = available_payload.get(..payload_end).unwrap_or(&[]);

    if declared_size > available_payload.len() {
        store.diagnostics.truncated_tail = true;
        store.diagnostics.corrupt_tail_offset = Some(available_payload.len());
    }

    if let Some(ref m) = meta {
        if declared_size > available_payload.len() {
            store.diagnostics.crc_valid = Some(false);
        } else {
            let computed = crc32fast::hash(payload);
            let matches = computed == m.crc_digest;
            store.diagnostics.crc_valid = Some(matches);
            if !matches && m.last_confirmed_actual_size > 0 {
                let confirmed_len = m.last_confirmed_actual_size as usize;
                let confirmed_ok = available_payload
                    .get(..confirmed_len)
                    .is_some_and(|slice| crc32fast::hash(slice) == m.last_confirmed_crc_digest);
                store.diagnostics.last_confirmed_crc_valid = Some(confirmed_ok);
            }
        }
    }

    if payload.is_empty() {
        return Ok(store);
    }

    // MMKVCore MiniPBCoder::decodeOneMap unconditionally skips the leading protobuf varint32
    // at file offset 4 (payload offset 0) before looping over key/value records.
    let mut cursor = 0usize;
    if read_varint64(payload, &mut cursor).is_none() {
        store.diagnostics.truncated_tail = true;
        store.diagnostics.corrupt_tail_offset = Some(0);
        return Ok(store);
    }

    while cursor < payload.len() {
        let record_start = cursor;

        let Some(key_len_u32) = read_varint32(payload, &mut cursor) else {
            mark_corrupt_tail(&mut store.diagnostics, record_start);
            break;
        };
        let key_len = key_len_u32 as usize;
        // MMKV keys are always non-empty; a zero key length indicates zero-padded/corrupt tail.
        if key_len == 0 {
            mark_corrupt_tail(&mut store.diagnostics, record_start);
            break;
        }

        let Some(key_end) = cursor.checked_add(key_len) else {
            mark_corrupt_tail(&mut store.diagnostics, record_start);
            break;
        };
        let Some(key_bytes) = payload.get(cursor..key_end) else {
            mark_corrupt_tail(&mut store.diagnostics, record_start);
            break;
        };
        let Ok(key_str) = std::str::from_utf8(key_bytes) else {
            mark_corrupt_tail(&mut store.diagnostics, record_start);
            break;
        };
        cursor = key_end;

        let Some(val_len_u32) = read_varint32(payload, &mut cursor) else {
            mark_corrupt_tail(&mut store.diagnostics, record_start);
            break;
        };
        let val_len = val_len_u32 as usize;

        let Some(val_end) = cursor.checked_add(val_len) else {
            mark_corrupt_tail(&mut store.diagnostics, record_start);
            break;
        };
        let Some(val_bytes) = payload.get(cursor..val_end) else {
            mark_corrupt_tail(&mut store.diagnostics, record_start);
            break;
        };
        cursor = val_end;

        store.diagnostics.records_decoded += 1;
        if val_len == 0 {
            // Tombstone record removes any earlier definition of this key.
            store.entries.remove(key_str);
            store.diagnostics.tombstones_applied += 1;
        } else {
            store.entries.insert(key_str.to_owned(), val_bytes.to_vec());
        }
    }

    store.diagnostics.parsed_payload_bytes = cursor;
    Ok(store)
}

/// Reads an MMKV store directly from explicit `<id>` and optional `<id>.crc` file paths
/// in read-only mode (never mutates or creates files).
pub fn read_mmkv_store_file(
    data_path: &Path,
    crc_path: Option<&Path>,
    store_id: &str,
) -> BayaanResult<MmkvStoreData> {
    validate_store_id(store_id)?;
    if is_skipped_mmkv_cache_store(store_id) {
        return Ok(MmkvStoreData::skipped_cache(store_id));
    }
    if !data_path.is_file() {
        return Ok(MmkvStoreData::missing(store_id));
    }

    let data_bytes = std::fs::read(data_path).map_err(|e| BayaanError::IoError {
        message: format!(
            "failed to read MMKV data file '{}': {e}",
            data_path.display()
        ),
    })?;

    let crc_bytes = match crc_path {
        Some(path) if path.is_file() => {
            Some(std::fs::read(path).map_err(|e| BayaanError::IoError {
                message: format!("failed to read MMKV crc file '{}': {e}", path.display()),
            })?)
        }
        _ => None,
    };

    let mut store = parse_mmkv_bytes(store_id, &data_bytes, crc_bytes.as_deref())?;
    store.origin = MmkvSourceOrigin::DirectPath;
    store.source_path = Some(data_path.to_path_buf());
    Ok(store)
}

/// Reads an MMKV store from `primary_dir` with an optional `fallback_dir`.
///
/// - **iOS**: pass `primary_dir = <AppGroupContainer>` (root directly, no `/mmkv/` subdir!)
///   and `fallback_dir = Some(<Documents>/mmkv)`.
/// - **Android**: pass `primary_dir = <filesDir>/mmkv` and `fallback_dir = None`.
/// - Explicitly skips rebuildable cache stores (`mushaf-layouts`, `mushaf-line-fits`)
///   without touching disk.
/// - Primary takes precedence whenever `primary_dir/<store_id>` exists as a file so
///   tombstoned deletions in the active App Group store are never resurrected from an
///   abandoned pre-AppGroup fallback file.
pub fn read_mmkv_store_dir(
    primary_dir: &Path,
    fallback_dir: Option<&Path>,
    store_id: &str,
) -> BayaanResult<MmkvStoreData> {
    validate_store_id(store_id)?;
    if is_skipped_mmkv_cache_store(store_id) {
        return Ok(MmkvStoreData::skipped_cache(store_id));
    }

    let primary_data = primary_dir.join(store_id);
    if primary_data.is_file() {
        let primary_crc = primary_dir.join(format!("{store_id}.crc"));
        let crc_opt = primary_crc.is_file().then_some(primary_crc.as_path());
        let mut store = read_mmkv_store_file(&primary_data, crc_opt, store_id)?;
        store.origin = MmkvSourceOrigin::Primary;
        return Ok(store);
    }

    if let Some(fb_dir) = fallback_dir {
        let fb_data = fb_dir.join(store_id);
        if fb_data.is_file() {
            let fb_crc = fb_dir.join(format!("{store_id}.crc"));
            let crc_opt = fb_crc.is_file().then_some(fb_crc.as_path());
            let mut store = read_mmkv_store_file(&fb_data, crc_opt, store_id)?;
            store.origin = MmkvSourceOrigin::Fallback;
            return Ok(store);
        }
    }

    Ok(MmkvStoreData::missing(store_id))
}

// ── Typed Domain Views for All 6 Migratable Bayaan MMKV Stores ──────────────

/// Typed view of MMKV store `"i18n"` (`i18n/language.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvI18nData {
    /// `'system' | 'en' | 'ar'`.
    pub language_preference: Option<String>,
}

/// Typed view of MMKV store `"tablet-sidebar"` (`store/tabletSidebarStore.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvTabletSidebarData {
    pub collapsed: Option<bool>,
}

/// Typed view of MMKV store `"analytics"` (`services/analytics/deviceId.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvAnalyticsData {
    /// UUID v4 device identifier.
    pub device_id: Option<String>,
}

/// Typed view of MMKV store `"analytics-aggregation"` (`services/analytics/LocalAggregationStore.ts`).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct MmkvAnalyticsAggregationData {
    /// Daily aggregate JSON payloads keyed by `YYYY-MM-DD` (stripped of `"analytics:daily:"`).
    pub daily_aggregates: BTreeMap<String, Value>,
    /// Raw JSON string stored under `"analytics:khatmah:current"`.
    pub khatmah_current_raw: Option<String>,
    /// Parsed JSON value for `"analytics:khatmah:current"`.
    pub khatmah_current: Option<Value>,
    /// Daily listening goal in minutes from `"analytics:goal"` (JSON number stored as string).
    pub daily_goal_minutes: Option<f64>,
    /// Keys in `"analytics-aggregation"` that failed JSON/type decoding and were skipped safely.
    pub skipped_invalid_keys: Vec<String>,
}

/// Typed view of MMKV store `"mushaf-session"` (`services/mushaf/MushafSessionStore.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvMushafSessionData {
    pub last_screen_was_mushaf: Option<bool>,
    /// Validated `1..=604` page number.
    pub last_read_page: Option<u16>,
    /// Validated `1..=114` surah ID (valid when `last_read_surah_page == last_read_page`).
    pub last_read_surah_id: Option<u16>,
    /// Validated `1..=604` page number paired with `last_read_surah_id`.
    pub last_read_surah_page: Option<u16>,
    /// Validated `1..=604` opening page for Continue Reading widget.
    pub last_opening_page: Option<u16>,
    /// Cached Continue Reading opening line text.
    pub last_opening_text: Option<String>,
}

/// Typed view of MMKV store `"timing-set-rewayah"` (`services/timestamps/TimingNumberingService.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MmkvTimingSetRewayahData {
    /// Map of `<rewayatId>` -> remembered canonical `RewayahId` slug.
    pub entries: BTreeMap<String, String>,
}

/// Complete parsed snapshot across all 6 migratable Bayaan MMKV stores (with the 2 disposable
/// Mushaf cache stores explicitly recorded as skipped).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct MmkvMigrationSnapshot {
    pub stores: BTreeMap<String, MmkvStoreData>,
    pub i18n: MmkvI18nData,
    pub tablet_sidebar: MmkvTabletSidebarData,
    pub analytics: MmkvAnalyticsData,
    pub analytics_aggregation: MmkvAnalyticsAggregationData,
    pub mushaf_session: MmkvMushafSessionData,
    pub timing_set_rewayah: MmkvTimingSetRewayahData,
    pub skipped_cache_stores: Vec<String>,
}

/// Reads and parses all 6 migratable Bayaan MMKV stores from `primary_dir` + optional `fallback_dir`,
/// explicitly skipping `mushaf-layouts` and `mushaf-line-fits`.
pub fn read_all_migratable_mmkv_stores(
    primary_dir: &Path,
    fallback_dir: Option<&Path>,
) -> BayaanResult<MmkvMigrationSnapshot> {
    let mut snapshot = MmkvMigrationSnapshot {
        skipped_cache_stores: MMKV_SKIPPED_CACHE_STORE_IDS
            .iter()
            .map(|s| (*s).to_owned())
            .collect(),
        ..Default::default()
    };

    for store_id in MMKV_MIGRATABLE_STORE_IDS {
        // A store MMKV itself could not have decoded starts out empty in the RN app too.
        let store = match read_mmkv_store_dir(primary_dir, fallback_dir, store_id) {
            Err(BayaanError::SerializationError { .. }) => MmkvStoreData::missing(store_id),
            other => other?,
        };
        match store_id {
            MMKV_STORE_I18N => snapshot.i18n = extract_i18n(&store),
            MMKV_STORE_TABLET_SIDEBAR => snapshot.tablet_sidebar = extract_tablet_sidebar(&store),
            MMKV_STORE_ANALYTICS => snapshot.analytics = extract_analytics(&store),
            MMKV_STORE_ANALYTICS_AGGREGATION => {
                snapshot.analytics_aggregation = extract_analytics_aggregation(&store);
            }
            MMKV_STORE_MUSHAF_SESSION => snapshot.mushaf_session = extract_mushaf_session(&store),
            MMKV_STORE_TIMING_SET_REWAYAH => {
                snapshot.timing_set_rewayah = extract_timing_set_rewayah(&store);
            }
            _ => {}
        }
        snapshot.stores.insert(store_id.to_owned(), store);
    }

    Ok(snapshot)
}

/// Extracts typed `"i18n"` fields from a decoded [`MmkvStoreData`].
pub fn extract_i18n(store: &MmkvStoreData) -> MmkvI18nData {
    MmkvI18nData {
        language_preference: store.get_string("language_preference"),
    }
}

/// Extracts typed `"tablet-sidebar"` fields from a decoded [`MmkvStoreData`].
pub fn extract_tablet_sidebar(store: &MmkvStoreData) -> MmkvTabletSidebarData {
    MmkvTabletSidebarData {
        collapsed: store.get_bool("collapsed"),
    }
}

/// Extracts typed `"analytics"` fields from a decoded [`MmkvStoreData`].
pub fn extract_analytics(store: &MmkvStoreData) -> MmkvAnalyticsData {
    MmkvAnalyticsData {
        device_id: store.get_string("device_id"),
    }
}

/// Extracts typed `"analytics-aggregation"` fields from a decoded [`MmkvStoreData`].
pub fn extract_analytics_aggregation(store: &MmkvStoreData) -> MmkvAnalyticsAggregationData {
    let mut out = MmkvAnalyticsAggregationData::default();
    for key in store.keys() {
        if let Some(date) = key.strip_prefix("analytics:daily:") {
            match store.get_json(key) {
                Ok(Some(val)) if val.is_object() && !date.is_empty() => {
                    out.daily_aggregates.insert(date.to_owned(), val);
                }
                _ => out.skipped_invalid_keys.push(key.to_owned()),
            }
        } else if key == "analytics:khatmah:current" {
            match store.get_string(key) {
                Some(raw) => match serde_json::from_str::<Value>(&raw) {
                    Ok(val) if val.is_object() => {
                        out.khatmah_current_raw = Some(raw);
                        out.khatmah_current = Some(val);
                    }
                    _ => out.skipped_invalid_keys.push(key.to_owned()),
                },
                None => out.skipped_invalid_keys.push(key.to_owned()),
            }
        } else if key == "analytics:goal" {
            let parsed = store
                .get_string(key)
                .and_then(|s| serde_json::from_str::<f64>(s.trim()).ok())
                .or_else(|| store.get_f64(key))
                .filter(|v| v.is_finite() && *v >= 0.0);
            match parsed {
                Some(goal) => out.daily_goal_minutes = Some(goal),
                None => out.skipped_invalid_keys.push(key.to_owned()),
            }
        }
    }
    out
}

/// Extracts typed `"mushaf-session"` fields from a decoded [`MmkvStoreData`].
pub fn extract_mushaf_session(store: &MmkvStoreData) -> MmkvMushafSessionData {
    MmkvMushafSessionData {
        last_screen_was_mushaf: store.get_bool("lastScreenWasMushaf"),
        last_read_page: store
            .get_f64("lastReadPage")
            .and_then(|v| f64_to_u16_in_range(v, 1, 604)),
        last_read_surah_id: store
            .get_f64("lastReadSurahId")
            .and_then(|v| f64_to_u16_in_range(v, 1, 114)),
        last_read_surah_page: store
            .get_f64("lastReadSurahPage")
            .and_then(|v| f64_to_u16_in_range(v, 1, 604)),
        last_opening_page: store
            .get_f64("lastOpeningPage")
            .and_then(|v| f64_to_u16_in_range(v, 1, 604)),
        last_opening_text: store.get_string("lastOpeningText"),
    }
}

/// Extracts typed `"timing-set-rewayah"` fields from a decoded [`MmkvStoreData`].
pub fn extract_timing_set_rewayah(store: &MmkvStoreData) -> MmkvTimingSetRewayahData {
    let mut entries = BTreeMap::new();
    for key in store.keys() {
        if let Some(rewayah_slug) = store.get_string(key)
            && !rewayah_slug.trim().is_empty()
        {
            entries.insert(key.to_owned(), rewayah_slug);
        }
    }
    MmkvTimingSetRewayahData { entries }
}

// ── Pure-Rust MMKVCore 2.4.0 Meta v4 Binary Builder (Test & Fixture Utility) ─

/// Pure-Rust synthesizer for byte-accurate MMKVCore 2.4.0 Meta v4 + `.crc` binary stores.
///
/// Exported publicly so unit tests and downstream integration suites (`bayaan-db`, `bayaan-ffi`,
/// iOS/Android sandbox fixture builders) can construct authentic Meta v4 stores including
/// `data[0..4] == 0` with `.crc[28..32]`, mmap page padding, append-log overwrites, tombstones,
/// last-confirmed checkpoints, legacy Meta v0..v2 headers, and crash-truncated tails.
#[derive(Debug, Clone)]
pub struct MmkvV4Builder {
    version: u32,
    sequence: u32,
    iv: [u8; 16],
    flags: u64,
    leading_varint: u32,
    write_legacy_header_size: bool,
    stale_header_size: Option<u32>,
    page_size_pad: Option<usize>,
    last_confirmed_actual_size: u32,
    last_confirmed_crc_digest: u32,
    records_buf: Vec<u8>,
    raw_tail: Vec<u8>,
    crc_override: Option<u32>,
    actual_size_override: Option<u32>,
}

impl Default for MmkvV4Builder {
    fn default() -> Self {
        Self::new()
    }
}

impl MmkvV4Builder {
    /// Creates a new Meta v4 (`m_version = 4`, unencrypted, `data[0..4] == 0`) store builder.
    pub fn new() -> Self {
        Self {
            version: MMKV_META_VERSION_FLAG,
            sequence: 1,
            iv: [0u8; 16],
            flags: 0,
            leading_varint: 0,
            write_legacy_header_size: false,
            stale_header_size: None,
            page_size_pad: None,
            last_confirmed_actual_size: 0,
            last_confirmed_crc_digest: 0,
            records_buf: Vec::new(),
            raw_tail: Vec::new(),
            crc_override: None,
            actual_size_override: None,
        }
    }

    /// Overrides `m_version` written to `.crc[4..8]` (defaults to `4`).
    pub fn with_version(mut self, version: u32) -> Self {
        self.version = version;
        self
    }

    /// Overrides `m_sequence` written to `.crc[8..12]`.
    pub fn with_sequence(mut self, sequence: u32) -> Self {
        self.sequence = sequence;
        self
    }

    /// Overrides `m_flags` written to `.crc[104..112]`.
    pub fn with_flags(mut self, flags: u64) -> Self {
        self.flags = flags;
        self
    }

    /// Overrides the 16-byte `m_vector` AES IV in `.crc[12..28]` (for encrypted rejection tests).
    pub fn with_iv(mut self, iv: [u8; 16]) -> Self {
        self.iv = iv;
        self
    }

    /// Overrides the leading protobuf varint32 written at file offset 4 (defaults to `0`).
    pub fn with_leading_varint(mut self, leading_varint: u32) -> Self {
        self.leading_varint = leading_varint;
        self
    }

    /// Forces writing `actual_size` into `data[0..4]` (emulating legacy Meta v0..v2 stores).
    pub fn with_legacy_header_size(mut self, enabled: bool) -> Self {
        self.write_legacy_header_size = enabled;
        self
    }

    /// Writes a custom stale `u32` into `data[0..4]` (emulating a v1/v2 store upgraded to v4).
    pub fn with_stale_header_size(mut self, stale_size: u32) -> Self {
        self.stale_header_size = Some(stale_size);
        self
    }

    /// Zero-pads both the data file and `.crc` file to multiples of `page_size` (e.g., 4096 or 16384).
    pub fn with_page_padding(mut self, page_size: usize) -> Self {
        self.page_size_pad = if page_size > 0 { Some(page_size) } else { None };
        self
    }

    /// Overrides `m_crcDigest` in `.crc[0..4]` (for CRC corruption tests).
    pub fn with_corrupt_crc(mut self, crc_digest: u32) -> Self {
        self.crc_override = Some(crc_digest);
        self
    }

    /// Overrides `m_actualSize` in `.crc[28..32]` (for truncated-file tests).
    pub fn with_declared_actual_size(mut self, declared_size: u32) -> Self {
        self.actual_size_override = Some(declared_size);
        self
    }

    /// Snapshots the current encoded payload size & CRC32 into `m_lastConfirmedMetaInfo`
    /// (`.crc[32..40]`) so subsequent records/corrupt tails can be tested against a checkpoint.
    pub fn mark_last_confirmed_checkpoint(&mut self) -> &mut Self {
        let payload = self.assemble_payload();
        self.last_confirmed_actual_size = payload.len() as u32;
        self.last_confirmed_crc_digest = crc32fast::hash(&payload);
        self
    }

    /// Appends a double-length-prefixed UTF-8 string record (`[outer_len][inner_len][utf8]`).
    pub fn put_string(&mut self, key: &str, value: &str) -> &mut Self {
        self.put_bytes(key, value.as_bytes())
    }

    /// Appends a double-length-prefixed binary buffer record (`[outer_len][inner_len][bytes]`).
    pub fn put_bytes(&mut self, key: &str, value: &[u8]) -> &mut Self {
        let mut inner = Vec::with_capacity(value.len() + 5);
        write_varint32(value.len() as u32, &mut inner);
        inner.extend_from_slice(value);
        self.append_raw_record(key, &inner);
        self
    }

    /// Appends an 8-byte IEEE-754 little-endian `f64` record (`outer_val_len = 8`).
    pub fn put_f64(&mut self, key: &str, value: f64) -> &mut Self {
        self.append_raw_record(key, &value.to_le_bytes());
        self
    }

    /// Appends a 1-byte boolean record (`outer_val_len = 1`, `[0x00]` or `[0x01]`).
    pub fn put_bool(&mut self, key: &str, value: bool) -> &mut Self {
        let byte = if value { [1u8] } else { [0u8] };
        self.append_raw_record(key, &byte);
        self
    }

    /// Appends a tombstone deletion record (`outer_val_len = 0`).
    pub fn put_tombstone(&mut self, key: &str) -> &mut Self {
        self.append_raw_record(key, &[]);
        self
    }

    /// Appends arbitrary raw bytes to the tail of the payload (for crash/truncation fixtures).
    pub fn append_raw_tail(&mut self, bytes: &[u8]) -> &mut Self {
        self.raw_tail.extend_from_slice(bytes);
        self
    }

    /// Synthesizes the `(data_bytes, crc_bytes)` binary pair.
    pub fn build(&self) -> (Vec<u8>, Vec<u8>) {
        let payload = self.assemble_payload();
        let actual_size = self.actual_size_override.unwrap_or(payload.len() as u32);
        let crc_digest = self
            .crc_override
            .unwrap_or_else(|| crc32fast::hash(&payload));

        let header_size: u32 = if let Some(stale) = self.stale_header_size {
            stale
        } else if self.write_legacy_header_size || self.version < MMKV_META_VERSION_ACTUAL_SIZE {
            actual_size
        } else {
            0
        };

        let mut data = Vec::with_capacity(4 + payload.len());
        data.extend_from_slice(&header_size.to_le_bytes());
        data.extend_from_slice(&payload);

        let mut crc = vec![0u8; MMKV_META_INFO_SIZE];
        write_u32_le(&mut crc, 0, crc_digest);
        write_u32_le(&mut crc, 4, self.version);
        write_u32_le(&mut crc, 8, self.sequence);
        if let Some(iv_dst) = crc.get_mut(12..28) {
            iv_dst.copy_from_slice(&self.iv);
        }
        write_u32_le(&mut crc, 28, actual_size);
        write_u32_le(&mut crc, 32, self.last_confirmed_actual_size);
        write_u32_le(&mut crc, 36, self.last_confirmed_crc_digest);
        write_u64_le(&mut crc, 104, self.flags);

        if let Some(page_size) = self.page_size_pad {
            pad_to_multiple(&mut data, page_size);
            pad_to_multiple(&mut crc, page_size);
        }

        (data, crc)
    }

    /// Writes `<dir>/<store_id>` and `<dir>/<store_id>.crc` to disk, creating parent dirs if needed.
    pub fn write_to_dir(&self, dir: &Path, store_id: &str) -> BayaanResult<(PathBuf, PathBuf)> {
        validate_store_id(store_id)?;
        std::fs::create_dir_all(dir).map_err(|e| BayaanError::IoError {
            message: format!("failed to create MMKV directory '{}': {e}", dir.display()),
        })?;
        let (data, crc) = self.build();
        let data_path = dir.join(store_id);
        let crc_path = dir.join(format!("{store_id}.crc"));
        std::fs::write(&data_path, &data).map_err(|e| BayaanError::IoError {
            message: format!("failed to write '{}': {e}", data_path.display()),
        })?;
        std::fs::write(&crc_path, &crc).map_err(|e| BayaanError::IoError {
            message: format!("failed to write '{}': {e}", crc_path.display()),
        })?;
        Ok((data_path, crc_path))
    }

    fn append_raw_record(&mut self, key: &str, raw_val: &[u8]) {
        let key_bytes = key.as_bytes();
        write_varint32(key_bytes.len() as u32, &mut self.records_buf);
        self.records_buf.extend_from_slice(key_bytes);
        write_varint32(raw_val.len() as u32, &mut self.records_buf);
        self.records_buf.extend_from_slice(raw_val);
    }

    fn assemble_payload(&self) -> Vec<u8> {
        if self.records_buf.is_empty() && self.raw_tail.is_empty() {
            return Vec::new();
        }
        let mut payload = Vec::with_capacity(5 + self.records_buf.len() + self.raw_tail.len());
        write_varint32(self.leading_varint, &mut payload);
        payload.extend_from_slice(&self.records_buf);
        payload.extend_from_slice(&self.raw_tail);
        payload
    }
}

// ── Internal Primitives (Zero-Unsafe, Checked Arithmetic) ───────────────────

fn validate_store_id(store_id: &str) -> BayaanResult<()> {
    if store_id.is_empty()
        || store_id == "."
        || store_id == ".."
        || store_id.contains('/')
        || store_id.contains('\\')
        || store_id.contains('\0')
    {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid MMKV store_id '{store_id}'"),
        });
    }
    Ok(())
}

fn mark_corrupt_tail(diag: &mut MmkvParseDiagnostics, offset: usize) {
    diag.truncated_tail = true;
    if diag.corrupt_tail_offset.is_none() {
        diag.corrupt_tail_offset = Some(offset);
    }
}

fn read_u32_le(buf: &[u8], offset: usize) -> Option<u32> {
    let end = offset.checked_add(4)?;
    let arr: [u8; 4] = buf.get(offset..end)?.try_into().ok()?;
    Some(u32::from_le_bytes(arr))
}

fn read_u64_le(buf: &[u8], offset: usize) -> Option<u64> {
    let end = offset.checked_add(8)?;
    let arr: [u8; 8] = buf.get(offset..end)?.try_into().ok()?;
    Some(u64::from_le_bytes(arr))
}

fn write_u32_le(buf: &mut [u8], offset: usize, value: u32) {
    if let Some(end) = offset.checked_add(4)
        && let Some(dst) = buf.get_mut(offset..end)
    {
        dst.copy_from_slice(&value.to_le_bytes());
    }
}

fn write_u64_le(buf: &mut [u8], offset: usize, value: u64) {
    if let Some(end) = offset.checked_add(8)
        && let Some(dst) = buf.get_mut(offset..end)
    {
        dst.copy_from_slice(&value.to_le_bytes());
    }
}

fn pad_to_multiple(buf: &mut Vec<u8>, multiple: usize) {
    if multiple == 0 {
        return;
    }
    let rem = buf.len() % multiple;
    if buf.is_empty() {
        buf.resize(multiple, 0);
    } else if rem != 0 {
        buf.resize(buf.len() + (multiple - rem), 0);
    }
}

/// Decodes a protobuf unsigned base-128 LEB128 varint fitting in `u32` (at most 5 bytes).
fn read_varint32(buf: &[u8], cursor: &mut usize) -> Option<u32> {
    let mut result: u32 = 0;
    let mut shift: u32 = 0;
    let start = *cursor;

    for i in 0..5 {
        let byte = *buf.get(start.checked_add(i)?)?;
        if i == 4 && (byte & 0xF0) != 0 {
            // Overflows u32 (either continuation bit set or high bits > 0x0F).
            return None;
        }
        result |= u32::from(byte & 0x7F) << shift;
        if (byte & 0x80) == 0 {
            *cursor = start + i + 1;
            return Some(result);
        }
        shift += 7;
    }
    None
}

/// Decodes a protobuf varint up to 10 bytes (used when skipping MMKV's leading `int32` holder).
fn read_varint64(buf: &[u8], cursor: &mut usize) -> Option<u64> {
    let mut result: u64 = 0;
    let mut shift: u32 = 0;
    let start = *cursor;

    for i in 0..10 {
        let byte = *buf.get(start.checked_add(i)?)?;
        if i == 9 && byte > 1 {
            return None;
        }
        result |= u64::from(byte & 0x7F) << shift;
        if (byte & 0x80) == 0 {
            *cursor = start + i + 1;
            return Some(result);
        }
        shift += 7;
    }
    None
}

/// Encodes an unsigned `u32` as protobuf base-128 LEB128 varint.
fn write_varint32(mut value: u32, out: &mut Vec<u8>) {
    loop {
        if value < 0x80 {
            out.push(value as u8);
            break;
        }
        out.push(((value & 0x7F) as u8) | 0x80);
        value >>= 7;
    }
}

fn f64_to_u16_in_range(val: f64, min: u16, max: u16) -> Option<u16> {
    if !val.is_finite() || val < f64::from(min) || val > f64::from(max) {
        return None;
    }
    let rounded = val.round();
    if (val - rounded).abs() > 1e-6 {
        return None;
    }
    let n = rounded as u16;
    if (min..=max).contains(&n) {
        Some(n)
    } else {
        None
    }
}
