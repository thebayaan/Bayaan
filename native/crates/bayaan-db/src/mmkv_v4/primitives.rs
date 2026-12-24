//! Store id checks and checked byte, padding and varint primitives shared by the reader and the builder.

use bayaan_models::{BayaanError, BayaanResult};

use super::*;

// ── Internal Primitives (Zero-Unsafe, Checked Arithmetic) ───────────────────

pub(super) fn validate_store_id(store_id: &str) -> BayaanResult<()> {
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

pub(super) fn mark_corrupt_tail(diag: &mut MmkvParseDiagnostics, offset: usize) {
    diag.truncated_tail = true;
    if diag.corrupt_tail_offset.is_none() {
        diag.corrupt_tail_offset = Some(offset);
    }
}

pub(super) fn read_u32_le(buf: &[u8], offset: usize) -> Option<u32> {
    let end = offset.checked_add(4)?;
    let arr: [u8; 4] = buf.get(offset..end)?.try_into().ok()?;
    Some(u32::from_le_bytes(arr))
}

pub(super) fn read_u64_le(buf: &[u8], offset: usize) -> Option<u64> {
    let end = offset.checked_add(8)?;
    let arr: [u8; 8] = buf.get(offset..end)?.try_into().ok()?;
    Some(u64::from_le_bytes(arr))
}

pub(super) fn write_u32_le(buf: &mut [u8], offset: usize, value: u32) {
    if let Some(end) = offset.checked_add(4)
        && let Some(dst) = buf.get_mut(offset..end)
    {
        dst.copy_from_slice(&value.to_le_bytes());
    }
}

pub(super) fn write_u64_le(buf: &mut [u8], offset: usize, value: u64) {
    if let Some(end) = offset.checked_add(8)
        && let Some(dst) = buf.get_mut(offset..end)
    {
        dst.copy_from_slice(&value.to_le_bytes());
    }
}

pub(super) fn pad_to_multiple(buf: &mut Vec<u8>, multiple: usize) {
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
pub(super) fn read_varint32(buf: &[u8], cursor: &mut usize) -> Option<u32> {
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
pub(super) fn read_varint64(buf: &[u8], cursor: &mut usize) -> Option<u64> {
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
pub(super) fn write_varint32(mut value: u32, out: &mut Vec<u8>) {
    loop {
        if value < 0x80 {
            out.push(value as u8);
            break;
        }
        out.push(((value & 0x7F) as u8) | 0x80);
        value >>= 7;
    }
}
