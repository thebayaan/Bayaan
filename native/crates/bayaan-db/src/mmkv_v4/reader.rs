//! Decoding of the MMKV data and `.crc` pair, from bytes, a file or a directory.

use std::collections::BTreeMap;
use std::path::Path;

use bayaan_models::{BayaanError, BayaanResult};

use super::*;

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
