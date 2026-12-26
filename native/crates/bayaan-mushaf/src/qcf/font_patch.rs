//! In-memory sfnt patching of `COLR`/`CPAL` with table checksums.

use super::QcfFontVariant;

/// Patches raw QCF v4 TrueType font bytes for `v4-mono` (hide COLR/CPAL tables as
/// `COLX`/`CPAX`) or `v4-dark` (rewrite 2-byte `CPAL.colorRecordIndices[0]` to point at
/// palette 1, matching `QCFColorPalette.ts:108`), recomputing OpenType table checksums and
/// `head.checkSumAdjustment`.
pub fn patch_qcf_font_bytes(source: &[u8], variant: QcfFontVariant) -> Vec<u8> {
    if variant == QcfFontVariant::V4 || source.len() < 12 {
        return source.to_vec();
    }

    let mut data = source.to_vec();
    if read_u32_be(&data, 0) != 0x0001_0000 {
        return data;
    }
    let num_tables = read_u16_be(&data, 4) as usize;
    let Some(dir_end) = num_tables
        .checked_mul(16)
        .and_then(|n| 12usize.checked_add(n))
    else {
        return data;
    };
    if data.len() < dir_end {
        return data;
    }

    let mut head_offset: Option<usize> = None;
    let mut head_length: usize = 0;
    let mut modified = false;

    match variant {
        QcfFontVariant::V4 => return data,

        QcfFontVariant::V4Mono => {
            for i in 0..num_tables {
                let rec = 12 + i * 16;
                let tag = &data[rec..rec + 4];
                if tag == b"COLR" {
                    data[rec..rec + 4].copy_from_slice(b"COLX");
                    modified = true;
                } else if tag == b"CPAL" {
                    data[rec..rec + 4].copy_from_slice(b"CPAX");
                    modified = true;
                } else if tag == b"head" {
                    head_offset = Some(read_u32_be(&data, rec + 8) as usize);
                    head_length = read_u32_be(&data, rec + 12) as usize;
                }
            }
        }

        QcfFontVariant::V4Dark => {
            let mut cpal_rec: Option<usize> = None;
            for i in 0..num_tables {
                let rec = 12 + i * 16;
                let tag = &data[rec..rec + 4];
                if tag == b"CPAL" {
                    cpal_rec = Some(rec);
                } else if tag == b"head" {
                    head_offset = Some(read_u32_be(&data, rec + 8) as usize);
                    head_length = read_u32_be(&data, rec + 12) as usize;
                }
            }

            if let Some(rec) = cpal_rec {
                let tbl_off = read_u32_be(&data, rec + 8) as usize;
                let tbl_len = read_u32_be(&data, rec + 12) as usize;
                let tbl_end = tbl_off.checked_add(tbl_len);
                if tbl_len >= 16
                    && let Some(end) = tbl_end
                    && end <= data.len()
                {
                    let version = read_u16_be(&data, tbl_off);
                    let num_entries = read_u16_be(&data, tbl_off + 2) as usize;
                    let num_palettes = read_u16_be(&data, tbl_off + 4) as usize;
                    let num_color_records = read_u16_be(&data, tbl_off + 6) as usize;
                    let color_records_off = read_u32_be(&data, tbl_off + 8) as usize;

                    let header_end = num_palettes
                        .checked_mul(2)
                        .and_then(|n| 12usize.checked_add(n));
                    let colors_end = num_color_records
                        .checked_mul(4)
                        .and_then(|n| color_records_off.checked_add(n));

                    if version <= 1
                        && num_palettes > 1
                        && num_entries > 0
                        && let (Some(hdr_end), Some(col_end)) = (header_end, colors_end)
                        && hdr_end <= tbl_len
                        && color_records_off >= hdr_end
                        && col_end <= tbl_len
                    {
                        let p1_start = read_u16_be(&data, tbl_off + 14);
                        if (p1_start as usize)
                            .checked_add(num_entries)
                            .is_some_and(|needed| needed <= num_color_records)
                        {
                            // Rewrite only 2-byte `colorRecordIndices[0]` to point at palette 1
                            // (matching `QCFColorPalette.ts:108`).
                            write_u16_be(&mut data, tbl_off + 12, p1_start);
                            let cpal_csum = sfnt_checksum(&data, tbl_off, tbl_len);
                            write_u32_be(&mut data, rec + 4, cpal_csum);
                            modified = true;
                        }
                    }
                }
            }
        }
    }

    // Recompute `head.checkSumAdjustment` = 0xB1B0AFBA - whole_font_checksum
    if modified
        && let Some(h_off) = head_offset
        && head_length >= 12
        && h_off.checked_add(12).is_some_and(|end| end <= data.len())
    {
        write_u32_be(&mut data, h_off + 8, 0);
        let full_csum = sfnt_checksum(&data, 0, data.len());
        let adjustment = 0xB1B0_AFBAu32.wrapping_sub(full_csum);
        write_u32_be(&mut data, h_off + 8, adjustment);
    }

    data
}

pub(super) fn read_u16_be(data: &[u8], off: usize) -> u16 {
    if off + 2 > data.len() {
        return 0;
    }
    u16::from_be_bytes([data[off], data[off + 1]])
}

fn read_u32_be(data: &[u8], off: usize) -> u32 {
    if off + 4 > data.len() {
        return 0;
    }
    u32::from_be_bytes([data[off], data[off + 1], data[off + 2], data[off + 3]])
}

pub(super) fn write_u16_be(data: &mut [u8], off: usize, val: u16) {
    if off + 2 <= data.len() {
        data[off..off + 2].copy_from_slice(&val.to_be_bytes());
    }
}

fn write_u32_be(data: &mut [u8], off: usize, val: u32) {
    if off + 4 <= data.len() {
        data[off..off + 4].copy_from_slice(&val.to_be_bytes());
    }
}

pub(super) fn sfnt_checksum(data: &[u8], offset: usize, length: usize) -> u32 {
    let end = offset.saturating_add(length).min(data.len());
    let mut sum: u32 = 0;
    let mut i = offset;
    while i < end {
        let b0 = u32::from(data[i]);
        let b1 = if i + 1 < end {
            u32::from(data[i + 1])
        } else {
            0
        };
        let b2 = if i + 2 < end {
            u32::from(data[i + 2])
        } else {
            0
        };
        let b3 = if i + 3 < end {
            u32::from(data[i + 3])
        } else {
            0
        };
        sum = sum.wrapping_add((b0 << 24) | (b1 << 16) | (b2 << 8) | b3);
        i += 4;
    }
    sum
}

// ============================================================================
// Deterministic QCF 1440 Page Em-Layout Math (`QCFPageLayout.ts` 1:1)
// ============================================================================
