//! Reader and writer of the iOS `RCTAsyncLocalStorage_V1` directory, with the MD5 that names its overflow files.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::*;

// ── Pure-Rust RFC 1321 MD5 (Zero External Dependencies) ──────────────────────

/// Computes the 16-byte RFC 1321 MD5 digest of `input`.
///
/// Used exclusively to resolve React Native iOS `RCTAsyncLocalStorage_V1` external overflow
/// filenames (`RCTMD5Hash(key)` in `RCTUtils.mm`), NOT for cryptographic security.
pub fn md5_digest(input: &[u8]) -> [u8; 16] {
    const SHIFT: [u32; 64] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5,
        9, 14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10,
        15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ];

    const K: [u32; 64] = [
        0xd76a_a478,
        0xe8c7_b756,
        0x2420_70db,
        0xc1bd_ceee,
        0xf57c_0faf,
        0x4787_c62a,
        0xa830_4613,
        0xfd46_9501,
        0x6980_98d8,
        0x8b44_f7af,
        0xffff_5bb1,
        0x895c_d7be,
        0x6b90_1122,
        0xfd98_7193,
        0xa679_438e,
        0x49b4_0821,
        0xf61e_2562,
        0xc040_b340,
        0x265e_5a51,
        0xe9b6_c7aa,
        0xd62f_105d,
        0x0244_1453,
        0xd8a1_e681,
        0xe7d3_fbc8,
        0x21e1_cde6,
        0xc337_07d6,
        0xf4d5_0d87,
        0x455a_14ed,
        0xa9e3_e905,
        0xfcef_a3f8,
        0x676f_02d9,
        0x8d2a_4c8a,
        0xfffa_3942,
        0x8771_f681,
        0x6d9d_6122,
        0xfde5_380c,
        0xa4be_ea44,
        0x4bde_cfa9,
        0xf6bb_4b60,
        0xbebf_bc70,
        0x289b_7ec6,
        0xeaa1_27fa,
        0xd4ef_3085,
        0x0488_1d05,
        0xd9d4_d039,
        0xe6db_99e5,
        0x1fa2_7cf8,
        0xc4ac_5665,
        0xf429_2244,
        0x432a_ff97,
        0xab94_23a7,
        0xfc93_a039,
        0x655b_59c3,
        0x8f0c_cc92,
        0xffef_f47d,
        0x8584_5dd1,
        0x6fa8_7e4f,
        0xfe2c_e6e0,
        0xa301_4314,
        0x4e08_11a1,
        0xf753_7e82,
        0xbd3a_f235,
        0x2ad7_d2bb,
        0xeb86_d391,
    ];

    let mut a0: u32 = 0x6745_2301;
    let mut b0: u32 = 0xefcd_ab89;
    let mut c0: u32 = 0x98ba_dcfe;
    let mut d0: u32 = 0x1032_5476;

    let bit_len = (input.len() as u64).wrapping_mul(8);
    let mut msg = Vec::with_capacity(input.len() + 72);
    msg.extend_from_slice(input);
    msg.push(0x80);
    while (msg.len() % 64) != 56 {
        msg.push(0x00);
    }
    msg.extend_from_slice(&bit_len.to_le_bytes());

    for chunk in msg.as_chunks::<64>().0 {
        let mut m = [0u32; 16];
        for (word, bytes) in m.iter_mut().zip(chunk.as_chunks::<4>().0) {
            *word = u32::from_le_bytes(*bytes);
        }

        let mut a = a0;
        let mut b = b0;
        let mut c = c0;
        let mut d = d0;

        for i in 0..64 {
            let (f, g) = match i {
                0..=15 => ((b & c) | ((!b) & d), i),
                16..=31 => ((d & b) | ((!d) & c), (5 * i + 1) % 16),
                32..=47 => (b ^ c ^ d, (3 * i + 5) % 16),
                _ => (c ^ (b | (!d)), (7 * i) % 16),
            };
            let temp = d;
            d = c;
            c = b;
            let sum = a
                .wrapping_add(f)
                .wrapping_add(K[i])
                .wrapping_add(m[g])
                .rotate_left(SHIFT[i]);
            b = b.wrapping_add(sum);
            a = temp;
        }

        a0 = a0.wrapping_add(a);
        b0 = b0.wrapping_add(b);
        c0 = c0.wrapping_add(c);
        d0 = d0.wrapping_add(d);
    }

    let mut digest = [0u8; 16];
    digest[0..4].copy_from_slice(&a0.to_le_bytes());
    digest[4..8].copy_from_slice(&b0.to_le_bytes());
    digest[8..12].copy_from_slice(&c0.to_le_bytes());
    digest[12..16].copy_from_slice(&d0.to_le_bytes());
    digest
}

/// Returns the 32-character lowercase hexadecimal RFC 1321 MD5 hash of `input`.
pub fn md5_hex(input: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let digest = md5_digest(input);
    let mut out = String::with_capacity(32);
    for byte in digest {
        out.push(char::from(HEX[usize::from(byte >> 4)]));
        out.push(char::from(HEX[usize::from(byte & 0x0F)]));
    }
    out
}

/// Computes the companion overflow filename `<lowercase_md5(utf8(key))>` used by iOS
/// `RCTAsyncLocalStorage_V1` when `manifest.json[key]` is `null`.
pub fn ios_async_storage_overflow_filename(key: &str) -> String {
    md5_hex(key.as_bytes())
}

// ── iOS RCTAsyncLocalStorage_V1 Reader & Writer ──────────────────────────────

/// Detailed diagnostics from reading an iOS `RCTAsyncLocalStorage_V1` directory.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct IosAsyncStorageReadReport {
    /// Decoded key -> value entries (inline strings + resolved MD5 overflow files).
    pub entries: BTreeMap<String, String>,
    /// Number of entries read inline from `manifest.json`.
    pub inline_count: usize,
    /// Number of entries read from companion `<md5(key)>` overflow files.
    pub overflow_count: usize,
    /// Manifest keys mapped to `null` whose companion MD5 file was missing on disk.
    pub missing_overflow_keys: Vec<String>,
    /// Manifest keys mapped to `null` whose companion MD5 file contained invalid UTF-8.
    pub invalid_utf8_overflow_keys: Vec<String>,
    /// Manifest keys whose value was neither a JSON string nor `null`.
    pub skipped_non_string_keys: Vec<String>,
    /// Directory where `manifest.json` was found (if any).
    pub source_dir: Option<PathBuf>,
}

/// Reads an iOS `RCTAsyncLocalStorage_V1` directory in read-only mode.
///
/// - Returns an empty map if `dir` or `dir/manifest.json` does not exist or `manifest.json` is empty.
/// - Non-null JSON string values in `manifest.json` are returned directly (inline `<= 1024` UTF-16 units).
/// - JSON `null` values in `manifest.json` resolve companion file `<dir>/<lowercase_md5(utf8(key))>`.
/// - Missing or invalid-UTF-8 companion files are skipped safely without aborting other keys.
pub fn read_ios_async_storage(dir: &Path) -> BayaanResult<BTreeMap<String, String>> {
    Ok(read_ios_async_storage_detailed(dir)?.entries)
}

/// Reads an iOS `RCTAsyncLocalStorage_V1` directory and returns both entries and integrity diagnostics.
pub fn read_ios_async_storage_detailed(dir: &Path) -> BayaanResult<IosAsyncStorageReadReport> {
    let mut report = IosAsyncStorageReadReport::default();
    let manifest_path = dir.join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME);
    if !manifest_path.is_file() {
        return Ok(report);
    }

    report.source_dir = Some(dir.to_path_buf());
    let manifest_raw =
        std::fs::read_to_string(&manifest_path).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to read iOS AsyncStorage manifest '{}': {e}",
                manifest_path.display()
            ),
        })?;

    if manifest_raw.trim().is_empty() {
        return Ok(report);
    }

    let manifest_val: Value =
        serde_json::from_str(&manifest_raw).map_err(|e| BayaanError::SerializationError {
            message: format!(
                "invalid JSON in iOS AsyncStorage manifest '{}': {e}",
                manifest_path.display()
            ),
        })?;

    let Some(obj) = manifest_val.as_object() else {
        return Err(BayaanError::SerializationError {
            message: format!(
                "iOS AsyncStorage manifest '{}' root must be a JSON object",
                manifest_path.display()
            ),
        });
    };

    for (key, value) in obj {
        match value {
            Value::String(inline) => {
                report.entries.insert(key.clone(), inline.clone());
                report.inline_count += 1;
            }
            Value::Null => {
                let overflow_path = dir.join(ios_async_storage_overflow_filename(key));
                if !overflow_path.is_file() {
                    report.missing_overflow_keys.push(key.clone());
                    continue;
                }
                let raw_bytes =
                    std::fs::read(&overflow_path).map_err(|e| BayaanError::IoError {
                        message: format!(
                            "failed to read iOS AsyncStorage overflow file '{}' for key '{key}': {e}",
                            overflow_path.display()
                        ),
                    })?;
                match String::from_utf8(raw_bytes) {
                    Ok(content) => {
                        report.entries.insert(key.clone(), content);
                        report.overflow_count += 1;
                    }
                    Err(_) => {
                        report.invalid_utf8_overflow_keys.push(key.clone());
                    }
                }
            }
            _ => {
                report.skipped_non_string_keys.push(key.clone());
            }
        }
    }

    Ok(report)
}

/// Reads iOS AsyncStorage from `primary_dir`, falling back in order to the first directory in
/// `fallback_dirs` that contains a `manifest.json` file.
pub fn read_ios_async_storage_with_fallbacks(
    primary_dir: &Path,
    fallback_dirs: &[&Path],
) -> BayaanResult<IosAsyncStorageReadReport> {
    if primary_dir
        .join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME)
        .is_file()
    {
        return read_ios_async_storage_detailed(primary_dir);
    }
    for &fb in fallback_dirs {
        if fb.join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME).is_file() {
            return read_ios_async_storage_detailed(fb);
        }
    }
    Ok(IosAsyncStorageReadReport::default())
}

/// Synthesizes an authentic iOS `RCTAsyncLocalStorage_V1` directory (`manifest.json` + MD5
/// overflow files using the exact UTF-16 `NSString.length > 1024` threshold) for tests/fixtures.
pub fn write_ios_async_storage(dir: &Path, entries: &BTreeMap<String, String>) -> BayaanResult<()> {
    std::fs::create_dir_all(dir).map_err(|e| BayaanError::IoError {
        message: format!(
            "failed to create iOS AsyncStorage directory '{}': {e}",
            dir.display()
        ),
    })?;

    let mut manifest = serde_json::Map::new();
    for (key, value) in entries {
        if value.encode_utf16().count() <= IOS_ASYNC_STORAGE_INLINE_THRESHOLD {
            manifest.insert(key.clone(), Value::String(value.clone()));
        } else {
            manifest.insert(key.clone(), Value::Null);
            let overflow_path = dir.join(ios_async_storage_overflow_filename(key));
            std::fs::write(&overflow_path, value.as_bytes()).map_err(|e| BayaanError::IoError {
                message: format!(
                    "failed to write iOS AsyncStorage overflow file '{}': {e}",
                    overflow_path.display()
                ),
            })?;
        }
    }

    let manifest_json = serde_json::to_string_pretty(&Value::Object(manifest)).map_err(|e| {
        BayaanError::SerializationError {
            message: format!("failed to serialize iOS AsyncStorage manifest: {e}"),
        }
    })?;
    let manifest_path = dir.join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME);
    std::fs::write(&manifest_path, manifest_json.as_bytes()).map_err(|e| BayaanError::IoError {
        message: format!(
            "failed to write iOS AsyncStorage manifest '{}': {e}",
            manifest_path.display()
        ),
    })?;
    Ok(())
}
