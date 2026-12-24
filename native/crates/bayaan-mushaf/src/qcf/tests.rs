//! Unit tests for the `qcf` module.

use super::*;

#[test]
fn parses_qcf_pages_json_and_layouts_rtl() {
    let json = r#"{
          "pages": {
            "1": [
              {"line_number": 1, "line_type": "surah_name", "surah_number": 1, "is_centered": true, "words": []},
              {"line_number": 2, "line_type": "ayah", "is_centered": true, "words": [
                {"id": 1, "surah": 1, "ayah": 1, "position": 1, "glyph": "\uFC41", "is_ayah_end": false},
                {"id": 2, "surah": 1, "ayah": 1, "position": 2, "glyph": "\uFC42", "is_ayah_end": true}
              ]}
            ]
          }
        }"#;
    let idx = QcfPagesIndex::from_json(json).expect("valid qcf json");
    assert_eq!(idx.page_count(), 1);
    assert_eq!(idx.line_count(1), 2);
    let page = idx.page(1).expect("page 1 exists");
    assert_eq!(page.lines[1].words.len(), 2);

    let placed = layout_qcf_page_em(
        page,
        &[vec![], vec![2.5, 2.0]],
        360.0,
        600.0,
        10.0,
        100.0,
        40.0,
        true,
    );
    assert_eq!(placed.len(), 2);
    assert_eq!(placed[1].word_xs.len(), 2);
    // RTL: first word is placed further right than second word
    assert!(placed[1].word_xs[0] > placed[1].word_xs[1]);
}

#[test]
fn patches_colr_and_cpal_for_mono_and_dark() {
    // Minimal synthetic sfnt with 3 tables: head (12 bytes), COLR (4 bytes), CPAL (32 bytes)
    let mut font = Vec::new();
    // sfnt header: scaler + numTables(3) + searchRange/entrySelector/rangeShift
    font.extend_from_slice(&[0x00, 0x01, 0x00, 0x00]);
    font.extend_from_slice(&3u16.to_be_bytes());
    font.extend_from_slice(&[0u8; 6]);
    // Table directory starts at 12, 3 * 16 = 48 bytes -> tables start at 60
    let head_off: u32 = 60;
    let colr_off: u32 = 72;
    let cpal_off: u32 = 76;
    // head record
    font.extend_from_slice(b"head");
    font.extend_from_slice(&0u32.to_be_bytes());
    font.extend_from_slice(&head_off.to_be_bytes());
    font.extend_from_slice(&12u32.to_be_bytes());
    // COLR record
    font.extend_from_slice(b"COLR");
    font.extend_from_slice(&0u32.to_be_bytes());
    font.extend_from_slice(&colr_off.to_be_bytes());
    font.extend_from_slice(&4u32.to_be_bytes());
    // CPAL record
    font.extend_from_slice(b"CPAL");
    font.extend_from_slice(&0u32.to_be_bytes());
    font.extend_from_slice(&cpal_off.to_be_bytes());
    font.extend_from_slice(&24u32.to_be_bytes());
    // head payload (12 bytes)
    font.extend_from_slice(&[0u8; 12]);
    // COLR payload (4 bytes)
    font.extend_from_slice(&[1, 2, 3, 4]);
    // CPAL payload (24 bytes): version=0, numEntries=1, numPalettes=2, numColorRecords=2, offsetFirstColor=16
    font.extend_from_slice(&0u16.to_be_bytes());
    font.extend_from_slice(&1u16.to_be_bytes());
    font.extend_from_slice(&2u16.to_be_bytes());
    font.extend_from_slice(&2u16.to_be_bytes());
    font.extend_from_slice(&16u32.to_be_bytes());
    // palette 0 starts at index 0, palette 1 starts at index 1
    font.extend_from_slice(&0u16.to_be_bytes());
    font.extend_from_slice(&1u16.to_be_bytes());
    // color record 0 (light) = [0x10, 0x20, 0x30, 0xFF], record 1 (dark) = [0xAA, 0xBB, 0xCC, 0xFF]
    font.extend_from_slice(&[0x10, 0x20, 0x30, 0xFF]);
    font.extend_from_slice(&[0xAA, 0xBB, 0xCC, 0xFF]);

    let mono = patch_qcf_font_bytes(&font, QcfFontVariant::V4Mono);
    assert_eq!(&mono[28..32], b"COLX");
    assert_eq!(&mono[44..48], b"CPAX");
    // Verify head checksum adjustment satisfies sfnt invariant (full sum == 0xB1B0AFBA)
    assert_eq!(sfnt_checksum(&mono, 0, mono.len()), 0xB1B0_AFBA);

    let dark = patch_qcf_font_bytes(&font, QcfFontVariant::V4Dark);
    // colorRecordIndices[0] (2 bytes at cpal_off + 12) now points to palette 1 (index 1)
    assert_eq!(read_u16_be(&dark, 76 + 12), 1);
    assert_eq!(read_u16_be(&dark, 76 + 14), 1);
    // Original color record bytes stay untouched (matching QCFColorPalette.ts:108)
    assert_eq!(&dark[76 + 16..76 + 20], &[0x10, 0x20, 0x30, 0xFF]);
    assert_eq!(&dark[76 + 20..76 + 24], &[0xAA, 0xBB, 0xCC, 0xFF]);
    assert_eq!(sfnt_checksum(&dark, 0, dark.len()), 0xB1B0_AFBA);

    // Out-of-bounds numColorRecords (palette 1 index + entries > numColorRecords) is safely rejected
    let mut bad_cpal = font.clone();
    // Set palette 1 start index = 5 (exceeds numColorRecords = 2)
    write_u16_be(&mut bad_cpal, 76 + 14, 5);
    let rejected = patch_qcf_font_bytes(&bad_cpal, QcfFontVariant::V4Dark);
    assert_eq!(
        read_u16_be(&rejected, 76 + 12),
        0,
        "invalid palette 1 index must not overwrite colorRecordIndices[0]"
    );
}

#[test]
fn compact_qcf_pages_marks_ayah_end_tokens_accurately() {
    let compact = r#"{
          "format": 2,
          "pages": [
            {
              "p": 1,
              "l": [
                {"n": 1, "k": "s", "s": 1, "c": 1},
                {"n": 2, "k": "a", "c": 1, "w": [
                  [1, "1:1:1", "\uFC41"],
                  [2, "1:1:2", "\uFC42"],
                  [3, "1:1:3", "\uFC43"],
                  [4, "1:1:4", "\uFC44"],
                  [5, "1:1:5", "\uFC45"]
                ]},
                {"n": 3, "k": "a", "c": 1, "w": [
                  [6, "1:2:1", "\uFC46"],
                  [7, "1:2:2", "\uFC47"]
                ]}
              ]
            },
            {
              "p": 2,
              "l": [
                {"n": 1, "k": "a", "w": [
                  [8, "1:2:3", "\uFC48"]
                ]}
              ]
            }
          ]
        }"#;
    let idx = QcfPagesIndex::from_json(compact).expect("parse compact qcf");
    let p1 = idx.page(1).expect("page 1");
    let l2 = &p1.lines[1];
    assert!(!l2.words[0].is_ayah_end);
    assert!(!l2.words[1].is_ayah_end);
    assert!(!l2.words[2].is_ayah_end);
    assert!(!l2.words[3].is_ayah_end);
    assert!(l2.words[4].is_ayah_end, "1:1:5 must be marked is_ayah_end");
    // Cross-page verse 1:2 continues onto page 2 -> 1:2:2 is NOT end, 1:2:3 IS end
    assert!(!p1.lines[2].words[1].is_ayah_end);
    let p2 = idx.page(2).expect("page 2");
    assert!(p2.lines[0].words[0].is_ayah_end);
}
