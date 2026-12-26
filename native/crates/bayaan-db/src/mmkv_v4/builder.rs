//! [`MmkvV4Builder`], which writes byte-accurate Meta v4 stores for tests and fixtures.

use std::path::{Path, PathBuf};

use bayaan_models::{BayaanError, BayaanResult};

use super::*;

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
