//! SHA-256 / CRC32 verification of staged `.part` files and their atomic promotion.

use std::fs::File;
use std::io::Read;
use std::path::Path;

use bayaan_models::{BayaanError, BayaanResult, DownloadCommitAction, DownloadSpec};
use sha2::{Digest, Sha256};

// ── Pure-Rust Integrity Verification & Atomic `.part` Promotion ─────────────

/// Computes lowercase hex SHA-256 of an in-memory byte slice using pure-Rust `sha2`.
pub fn sha256_hex_bytes(data: &[u8]) -> String {
    let digest = Sha256::digest(data);
    encode_lower_hex(&digest)
}

/// Streams a file through pure-Rust `sha2::Sha256` (64 KiB buffer) returning `(byte_count, hex_digest)`.
pub fn sha256_hex_file(path: &Path) -> BayaanResult<(u64, String)> {
    let mut file = File::open(path).map_err(|e| BayaanError::IoError {
        message: format!("failed to open '{}' for sha256: {e}", path.display()),
    })?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    let mut total: u64 = 0;
    loop {
        let n = file.read(&mut buf).map_err(|e| BayaanError::IoError {
            message: format!("failed to read '{}' for sha256: {e}", path.display()),
        })?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        total = total.saturating_add(n as u64);
    }
    let digest = hasher.finalize();
    Ok((total, encode_lower_hex(&digest)))
}

/// Computes IEEE CRC32 checksum of a byte slice using pure-Rust `crc32fast`.
pub fn crc32_bytes(data: &[u8]) -> u32 {
    crc32fast::hash(data)
}

/// Streams a file through pure-Rust `crc32fast::Hasher` returning `(byte_count, crc32)`.
pub fn crc32_file(path: &Path) -> BayaanResult<(u64, u32)> {
    let mut file = File::open(path).map_err(|e| BayaanError::IoError {
        message: format!("failed to open '{}' for crc32: {e}", path.display()),
    })?;
    let mut hasher = crc32fast::Hasher::new();
    let mut buf = [0u8; 64 * 1024];
    let mut total: u64 = 0;
    loop {
        let n = file.read(&mut buf).map_err(|e| BayaanError::IoError {
            message: format!("failed to read '{}' for crc32: {e}", path.display()),
        })?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        total = total.saturating_add(n as u64);
    }
    Ok((total, hasher.finalize()))
}

/// Extracts expected uncompressed byte length from HTTP response headers (case-insensitive).
///
/// Mirrors `downloadService.ts::expectedBytes`: returns `None` when `Content-Encoding` is
/// present and not `"identity"` because compressed wire lengths differ from decoded file sizes.
pub fn parse_expected_content_length(headers: &[(String, String)]) -> Option<u64> {
    for (k, v) in headers {
        if k.eq_ignore_ascii_case("content-encoding") {
            let trimmed = v.trim();
            if !trimmed.is_empty() && !trimmed.eq_ignore_ascii_case("identity") {
                return None;
            }
        }
    }
    for (k, v) in headers {
        if k.eq_ignore_ascii_case("content-length")
            && let Ok(len) = v.trim().parse::<u64>()
            && len > 0
        {
            return Some(len);
        }
    }
    None
}

/// Verifies a staged `.part` file against `spec.expected_bytes` (or `header_expected_bytes`)
/// and `spec.expected_sha256` without mutating the filesystem.
pub fn verify_staged_file(
    spec: &DownloadSpec,
    header_expected_bytes: Option<u64>,
) -> BayaanResult<DownloadCommitAction> {
    let part = Path::new(&spec.part_path);
    if !part.is_file() {
        return Ok(DownloadCommitAction::DeleteCorruptAndFail {
            part_path: spec.part_path.clone(),
            reason: format!("staged file missing at '{}'", spec.part_path),
        });
    }

    let (actual_bytes, actual_sha256) = sha256_hex_file(part)?;
    if actual_bytes == 0 {
        return Ok(DownloadCommitAction::DeleteCorruptAndFail {
            part_path: spec.part_path.clone(),
            reason: "downloaded file is empty (0 bytes)".to_owned(),
        });
    }

    if let Some(expected) = spec.expected_bytes.or(header_expected_bytes)
        && actual_bytes != expected
    {
        return Ok(DownloadCommitAction::DeleteCorruptAndFail {
            part_path: spec.part_path.clone(),
            reason: format!("size mismatch: got {actual_bytes} bytes, expected {expected} bytes"),
        });
    }

    if let Some(expected_hash) = &spec.expected_sha256
        && !actual_sha256.eq_ignore_ascii_case(expected_hash.trim())
    {
        return Ok(DownloadCommitAction::DeleteCorruptAndFail {
            part_path: spec.part_path.clone(),
            reason: format!(
                "sha256 mismatch: got {actual_sha256}, expected {}",
                expected_hash.trim()
            ),
        });
    }

    Ok(DownloadCommitAction::CommitAtomicRename {
        part_path: spec.part_path.clone(),
        final_path: spec.final_path.clone(),
        verified_bytes: actual_bytes,
        sha256_hex: actual_sha256,
    })
}

/// Verifies a staged `.part` file and either promotes it atomically to `spec.final_path`
/// or deletes the corrupt `.part` file idempotently.
pub fn commit_staged_file_atomic(
    spec: &DownloadSpec,
    header_expected_bytes: Option<u64>,
) -> BayaanResult<DownloadCommitAction> {
    let action = verify_staged_file(spec, header_expected_bytes)?;
    match &action {
        DownloadCommitAction::CommitAtomicRename {
            part_path,
            final_path,
            ..
        } => {
            let dest = Path::new(final_path);
            if let Some(parent) = dest.parent()
                && !parent.as_os_str().is_empty()
            {
                std::fs::create_dir_all(parent).map_err(|e| BayaanError::IoError {
                    message: format!("failed to create directory '{}': {e}", parent.display()),
                })?;
            }
            std::fs::rename(part_path, dest).map_err(|e| BayaanError::IoError {
                message: format!("failed to commit '{part_path}' -> '{final_path}': {e}"),
            })?;
        }
        DownloadCommitAction::DeleteCorruptAndFail { part_path, .. } => {
            let _ = std::fs::remove_file(part_path);
        }
        DownloadCommitAction::AlreadyComplete { .. } => {}
    }
    Ok(action)
}

fn encode_lower_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 0x0f) as usize] as char);
    }
    out
}
