//! Unit tests for this module.

use crate::{TajweedConfig, TajweedEngine};
use bayaan_models::{MushafScript, NumberingSystem, RewayahId, VerseKey};
use std::path::PathBuf;

use super::*;
use crate::justify::{PageMetrics, layout_page_geometry};
use crate::reader::MushafReader;

fn assets_mushaf_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf")
}

#[test]
fn real_page_and_surah_verse_by_verse_projection_with_audio_karaoke() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }
    let reader = MushafReader::open_assets_dir(&dir).expect("open reader");
    let tajweed = TajweedEngine::new_algorithmic();
    let cfg = TajweedConfig::default();

    // Page 1 (Al-Fatihah): 1 SurahHeader + 7 Verses, with audio karaoke cues on 1:1
    let page1 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
        .expect("load p.1");
    let cues = vec![
        AudioWordCue {
            verse_key: VerseKey { surah: 1, ayah: 1 },
            word_position: 1,
            start_ms: 0,
            end_ms: 600,
        },
        AudioWordCue {
            verse_key: VerseKey { surah: 1, ayah: 1 },
            word_position: 2,
            start_ms: 600,
            end_ms: 1400,
        },
        AudioWordCue {
            verse_key: VerseKey { surah: 1, ayah: 1 },
            word_position: 3,
            start_ms: 1400,
            end_ms: 2300,
        },
        AudioWordCue {
            verse_key: VerseKey { surah: 1, ayah: 1 },
            word_position: 4,
            start_ms: 2300,
            end_ms: 3400,
        },
    ];

    let proj = project_page_verses(&page1, &tajweed, &cfg, NumberingSystem::Arab, &cues);
    assert_eq!(proj.page_number, 1);
    assert_eq!(proj.entries.len(), 8); // 1 header + 7 verses
    assert_eq!(proj.verses().count(), 7);

    let v1 = proj.verse(VerseKey { surah: 1, ayah: 1 }).expect("1:1");
    assert_eq!(v1.content_word_count(), 4);
    assert!(!v1.tajweed_spans.is_empty());
    assert!(!v1.allah_name_spans.is_empty()); // ٱللَّهِ
    assert_eq!(
        v1.audio_range_ms,
        Some(WordAudioTiming {
            start_ms: 0,
            end_ms: 3400
        })
    );
    assert_eq!(
        v1.ayah_medallion
            .as_ref()
            .expect("medallion")
            .localized_numeral,
        "١"
    );

    let hl = proj
        .active_highlight_at_ms(950)
        .expect("active highlight at 950ms");
    assert_eq!(hl.verse_key, VerseKey { surah: 1, ayah: 1 });
    assert_eq!(hl.qul_position, 2);
    assert_eq!(&v1.arabic_text[hl.start_byte..hl.end_byte], "ٱللَّهِ");

    // Page 604: multi-surah projection (Surahs 112, 113, 114 -> 3 headers + 15 verses)
    let page604 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 604)
        .expect("load p.604");
    let proj604 = project_page_verses(
        &page604,
        &tajweed,
        &TajweedConfig::disabled(),
        NumberingSystem::Latn,
        &[],
    );
    let header_count = proj604
        .entries
        .iter()
        .filter(|e| matches!(e, ReadingEntry::SurahHeader { .. }))
        .count();
    assert_eq!(header_count, 3);
    assert_eq!(proj604.verses().count(), 15);
    assert!(proj604.verses().all(|v| v.tajweed_spans.is_empty()));

    // Whole-surah projection for Surah 112 (Al-Ikhlas) on page 604
    let surah112 =
        project_surah_verses(112, &[page604], &tajweed, &cfg, NumberingSystem::Arab, &[])
            .expect("project Surah 112");
    assert_eq!(surah112.surah_number, 112);
    assert!(surah112.basmala.is_some());
    assert_eq!(surah112.verses.len(), 4);

    // Verify DK <-> QUL split-word alignment on 2:181 (page 27)
    let page27 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 27)
        .expect("load p.27");
    let proj27 = project_page_verses(&page27, &tajweed, &cfg, NumberingSystem::Arab, &[]);
    if let Some(v_2_181) = proj27.verse(VerseKey {
        surah: 2,
        ayah: 181,
    }) {
        let slot3 = v_2_181.words.iter().find(|w| w.dk_position == 3);
        let slot4 = v_2_181.words.iter().find(|w| w.dk_position == 4);
        if let (Some(w3), Some(w4)) = (slot3, slot4) {
            assert_eq!(w3.qul_position, 3);
            assert_eq!(w4.qul_position, 3);
        }
    }
}

#[test]
fn auto_scroll_plan_computes_monotonic_word_weighted_cadence() {
    let dir = assets_mushaf_dir();
    if !dir.is_dir() {
        return;
    }
    let reader = MushafReader::open_assets_dir(&dir).expect("open reader");
    let page3 = reader
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 3)
        .expect("load p.3");
    let metrics = PageMetrics::for_viewport(390.0, 844.0);
    let geom3 = layout_page_geometry(&page3, 390.0, 844.0, &metrics).expect("geom p.3");

    let slow = AutoScrollPlan::build_for_page(
        &page3,
        Some(&geom3),
        &AutoScrollConfig::from_preset(AutoScrollPreset::Slow),
    );
    let fast = AutoScrollPlan::build_for_page(
        &page3,
        Some(&geom3),
        &AutoScrollConfig::from_preset(AutoScrollPreset::Fast),
    );

    assert_eq!(slow.cues.len(), 15);
    assert!(slow.total_duration_ms > fast.total_duration_ms);
    assert!(slow.total_content_words > 80);

    // Sampling across timeline produces monotonically non-decreasing scroll_y & progress
    let mut prev_y = -1.0_f32;
    for step in 0..=20 {
        let t = slow.total_duration_ms * step / 20;
        let sample = slow.sample_at_ms(t).expect("sample");
        assert!(
            sample.scroll_y >= prev_y - 1e-4,
            "scroll_y must be monotonic ({} >= {prev_y})",
            sample.scroll_y
        );
        prev_y = sample.scroll_y;
        if step < 20 {
            assert!(!sample.should_advance_page);
        } else {
            assert!(sample.should_advance_page);
        }
    }
}
