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

mod builder;
mod model;
mod primitives;
mod reader;
mod views;

pub use builder::*;
pub use model::*;
use primitives::*;
pub use reader::*;
pub use views::*;
