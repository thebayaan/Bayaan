//! `sliceGolden.json` parity.

use std::collections::HashMap;

use super::*;
use bayaan_hifz::constants::SecondJudgeConstants;
use bayaan_hifz::judge::{self, SlicePlaces};
use serde::Deserialize;

// ── 3. `sliceGolden.json` Parity ────────────────────────────────────────────

#[derive(Deserialize)]
struct GoldenSliceCase {
    name: String,
    id: String,
    t: f64,
    tracked: HashMap<String, u32>,
    #[serde(default)]
    cursor: HashMap<String, f64>,
    length: usize,
    start: usize,
    end: usize,
    first: usize,
    frames: usize,
}

#[derive(Deserialize)]
struct SliceGolden {
    counts: HashMap<String, usize>,
    slices: Vec<GoldenSliceCase>,
}

struct MockSlicePlaces<'a> {
    tracked: &'a HashMap<String, u32>,
    cursor: &'a HashMap<String, f64>,
    counts: &'a HashMap<String, usize>,
}

impl SlicePlaces for MockSlicePlaces<'_> {
    fn word_frames(&self, surah: u16, ayah: u16, word: u16) -> Option<(u32, u32)> {
        self.tracked
            .get(&format!("{surah}:{ayah}:{word}"))
            .copied()
            .map(|f| (f, f))
    }

    fn ayah_entered_at(&self, surah: u16, ayah: u16) -> Option<f64> {
        self.cursor.get(&format!("{surah}:{ayah}")).copied()
    }

    fn word_count(&self, surah: u16, ayah: u16) -> usize {
        self.counts
            .get(&format!("{surah}:{ayah}"))
            .copied()
            .unwrap_or(0)
    }
}

#[test]
fn judge_slice_and_mel_range_match_slice_golden_exactly() {
    let golden: SliceGolden = serde_json::from_str(SLICE_GOLDEN_JSON).expect("parse sliceGolden");
    let cfg = SecondJudgeConstants::default();
    for c in &golden.slices {
        let mut parts = c.id.split(':');
        let surah: u16 = parts.next().expect("s").parse().expect("s u16");
        let ayah: u16 = parts.next().expect("a").parse().expect("a u16");
        let places = MockSlicePlaces {
            tracked: &c.tracked,
            cursor: &c.cursor,
            counts: &golden.counts,
        };
        let range = judge::judge_slice(&places, surah, ayah, c.t, c.length, &cfg);
        assert_eq!(range.start, c.start, "{}: start", c.name);
        assert_eq!(range.end, c.end, "{}: end", c.name);

        let mel = judge::mel_range(c.start, c.end);
        assert_eq!(mel.first, c.first, "{}: mel first", c.name);
        assert_eq!(mel.frames(), c.frames, "{}: mel frames", c.name);
    }
}
