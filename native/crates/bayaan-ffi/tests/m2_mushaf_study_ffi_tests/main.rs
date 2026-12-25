mod fonts;
mod real_assets;
mod staged_rewayat;

use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::thread;

use bayaan_ffi::{
    BayaanEngine, FfiCancellationToken, FfiMemoryTier, FfiNavigationCommand, FfiReadingEntry,
    analyze_text_tajweed_spans, find_text_allah_name_spans, is_divine_name_word,
    patch_qcf_font_variant, word_audio_url,
};
use bayaan_models::{
    BayaanError, LanguageCode, MushafRenderer, MushafScript, NumberingSystem, RewayahId, VerseKey,
};

fn assets_linked_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
}

/// Builds a minimal valid TrueType sfnt font with `head`, `hhea`, `maxp`, `cmap`, `hmtx`,
/// `COLR`, `CPAL` (for testing QCF V4 atomic commit, `COLR`/`CPAL` patching, and `ttf-parser` layout).
fn build_minimal_valid_qcf_ttf() -> Vec<u8> {
    let mut head = vec![0u8; 54];
    head[0..4].copy_from_slice(&0x0001_0000u32.to_be_bytes());
    head[12..16].copy_from_slice(&0x5F0F_3CF5u32.to_be_bytes());
    head[18..20].copy_from_slice(&1000u16.to_be_bytes());
    head[50..52].copy_from_slice(&1i16.to_be_bytes());

    let mut hhea = vec![0u8; 36];
    hhea[0..4].copy_from_slice(&0x0001_0000u32.to_be_bytes());
    hhea[4..6].copy_from_slice(&800i16.to_be_bytes());
    hhea[6..8].copy_from_slice(&(-200i16).to_be_bytes());
    hhea[34..36].copy_from_slice(&2u16.to_be_bytes());

    let mut maxp = vec![0u8; 6];
    maxp[0..4].copy_from_slice(&0x0000_5000u32.to_be_bytes());
    maxp[4..6].copy_from_slice(&2u16.to_be_bytes());

    // Map U+FC41 -> gid 1
    let mut cmap_sub = Vec::new();
    cmap_sub.extend_from_slice(&4u16.to_be_bytes());
    cmap_sub.extend_from_slice(&32u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    cmap_sub.extend_from_slice(&4u16.to_be_bytes());
    cmap_sub.extend_from_slice(&2u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    cmap_sub.extend_from_slice(&2u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0xFC41u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0xFFFFu16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0xFC41u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0xFFFFu16.to_be_bytes());
    let delta0: i16 = 1i32.wrapping_sub(0xFC41) as i16;
    cmap_sub.extend_from_slice(&delta0.to_be_bytes());
    cmap_sub.extend_from_slice(&1i16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());
    cmap_sub.extend_from_slice(&0u16.to_be_bytes());

    let mut cmap = Vec::new();
    cmap.extend_from_slice(&0u16.to_be_bytes());
    cmap.extend_from_slice(&1u16.to_be_bytes());
    cmap.extend_from_slice(&3u16.to_be_bytes());
    cmap.extend_from_slice(&1u16.to_be_bytes());
    cmap.extend_from_slice(&12u32.to_be_bytes());
    cmap.extend_from_slice(&cmap_sub);

    let mut hmtx = Vec::new();
    hmtx.extend_from_slice(&950u16.to_be_bytes());
    hmtx.extend_from_slice(&0i16.to_be_bytes());
    hmtx.extend_from_slice(&1450u16.to_be_bytes());
    hmtx.extend_from_slice(&0i16.to_be_bytes());

    let mut colr = vec![0u8; 14];
    colr[0..2].copy_from_slice(&0u16.to_be_bytes());

    let mut cpal = Vec::new();
    cpal.extend_from_slice(&0u16.to_be_bytes());
    cpal.extend_from_slice(&1u16.to_be_bytes());
    cpal.extend_from_slice(&2u16.to_be_bytes());
    cpal.extend_from_slice(&2u16.to_be_bytes());
    cpal.extend_from_slice(&16u32.to_be_bytes());
    cpal.extend_from_slice(&0u16.to_be_bytes());
    cpal.extend_from_slice(&1u16.to_be_bytes());
    cpal.extend_from_slice(&[0x10, 0x20, 0x30, 0xFF]);
    cpal.extend_from_slice(&[0xAA, 0xBB, 0xCC, 0xFF]);

    // Pad with an extra dummy table so file length >= QCF_MIN_VALID_FONT_BYTES (1024 bytes)
    let pad_table = vec![0u8; 1024];

    let mut tables: Vec<([u8; 4], Vec<u8>)> = vec![
        (*b"COLR", colr),
        (*b"CPAL", cpal),
        (*b"cmap", cmap),
        (*b"head", head),
        (*b"hhea", hhea),
        (*b"hmtx", hmtx),
        (*b"maxp", maxp),
        (*b"zzzz", pad_table),
    ];
    tables.sort_by_key(|(tag, _)| *tag);

    let mut out = Vec::new();
    out.extend_from_slice(&0x0001_0000u32.to_be_bytes());
    out.extend_from_slice(&(tables.len() as u16).to_be_bytes());
    out.extend_from_slice(&[0u8; 6]);

    let mut offset = 12 + tables.len() * 16;
    let mut payloads = Vec::new();
    for (tag, mut data) in tables {
        let len = data.len() as u32;
        while data.len() % 4 != 0 {
            data.push(0);
        }
        out.extend_from_slice(&tag);
        out.extend_from_slice(&0u32.to_be_bytes());
        out.extend_from_slice(&(offset as u32).to_be_bytes());
        out.extend_from_slice(&len.to_be_bytes());
        offset += data.len();
        payloads.push(data);
    }
    for p in payloads {
        out.extend_from_slice(&p);
    }
    out
}
