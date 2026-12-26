//! Auto-scroll (teleprompter) line cadence.

use super::*;
use crate::justify::PageGeometry;
use bayaan_models::{MushafLineType, PageLayout, VerseKey};
use serde::{Deserialize, Serialize};

// ---------------------------------------------------------------------------
// Auto-Scroll Line Cadence Helper (Teleprompter)
// ---------------------------------------------------------------------------

/// Convenient reading pace presets for Mushaf auto-scroll.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AutoScrollPreset {
    /// ~35 WPM — slow, reflective memorization / tajweed focus.
    Slow,
    /// ~60 WPM — standard comfortable recitation cadence.
    Normal,
    /// ~90 WPM — fluent daily wird pace.
    Moderate,
    /// ~130 WPM — brisk hifz revision pace.
    Fast,
}

impl AutoScrollPreset {
    /// Target Arabic words per minute for this preset.
    pub const fn words_per_minute(self) -> f32 {
        match self {
            Self::Slow => 35.0,
            Self::Normal => 60.0,
            Self::Moderate => 90.0,
            Self::Fast => 130.0,
        }
    }
}

/// Configurable timing parameters for Mushaf / Verse-by-Verse auto-scroll cadence.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct AutoScrollConfig {
    /// Target reading speed in Arabic words per minute (`15.0..=300.0`).
    pub words_per_minute: f32,
    /// Visual pause on an ornamental Surah header banner (ms).
    pub surah_header_pause_ms: u64,
    /// Visual pause for reciting the Basmala line (ms).
    pub basmala_pause_ms: u64,
    /// Brief breath pause at each Ayah-end medallion (ms).
    pub ayah_end_pause_ms: u64,
    /// Floor duration for sparse lines so scrolling never jumps abruptly (ms).
    pub min_line_duration_ms: u64,
}

impl Default for AutoScrollConfig {
    fn default() -> Self {
        Self::from_preset(AutoScrollPreset::Normal)
    }
}

impl AutoScrollConfig {
    /// Builds an [`AutoScrollConfig`] calibrated to `preset`.
    pub const fn from_preset(preset: AutoScrollPreset) -> Self {
        Self {
            words_per_minute: preset.words_per_minute(),
            surah_header_pause_ms: 1_200,
            basmala_pause_ms: 1_800,
            ayah_end_pause_ms: 450,
            min_line_duration_ms: 600,
        }
    }

    /// Returns the clamped reading speed in WPM (`15.0..=300.0`).
    pub fn effective_wpm(&self) -> f32 {
        if !self.words_per_minute.is_finite() {
            return 60.0;
        }
        self.words_per_minute.clamp(15.0, 300.0)
    }

    /// Milliseconds allocated per Arabic content word.
    pub fn ms_per_word(&self) -> f32 {
        60_000.0 / self.effective_wpm()
    }
}

/// Timed scroll cue for one Mushaf line (or one verse in Verse-by-Verse mode).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AutoScrollLineCue {
    pub line_number: u8,
    pub line_type: MushafLineType,
    pub start_ms: u64,
    pub end_ms: u64,
    pub duration_ms: u64,
    pub content_word_count: u16,
    pub ayah_end_count: u16,
    pub first_verse_key: Option<VerseKey>,
    pub last_verse_key: Option<VerseKey>,
    pub first_word_id: Option<u32>,
    /// Target vertical scroll coordinate (viewport px when geometry provided, else `normalized_y`).
    pub target_y: f32,
    /// Normalized vertical position (`0.0..=1.0`).
    pub normalized_y: f32,
}

/// Interpolated auto-scroll state sampled at a given elapsed millisecond timestamp.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct AutoScrollSample {
    pub elapsed_ms: u64,
    pub total_duration_ms: u64,
    pub normalized_progress: f32,
    pub scroll_y: f32,
    pub active_line_number: u8,
    pub active_line_index: usize,
    pub active_verse_key: Option<VerseKey>,
    pub active_word_id: Option<u32>,
    /// True once `elapsed_ms >= total_duration_ms`, signaling the UI to turn to the next page.
    pub should_advance_page: bool,
}

/// Deterministic, word-weighted auto-scroll timeline for a Mushaf page or verse list.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AutoScrollPlan {
    pub page_number: u16,
    pub total_duration_ms: u64,
    pub total_content_words: u16,
    pub words_per_minute: f32,
    pub cues: Vec<AutoScrollLineCue>,
}

impl AutoScrollPlan {
    /// Builds a word-weighted auto-scroll plan for a Mushaf [`PageLayout`],
    /// optionally anchored to exact pixel coordinates from [`PageGeometry`].
    pub fn build_for_page(
        layout: &PageLayout,
        geometry: Option<&PageGeometry>,
        config: &AutoScrollConfig,
    ) -> Self {
        let mut ordered_lines: Vec<_> = layout.lines.iter().collect();
        ordered_lines.sort_by_key(|l| l.line_number);

        let line_count = ordered_lines.len().max(1) as f32;
        let ms_per_word = config.ms_per_word();

        let mut cues = Vec::with_capacity(ordered_lines.len());
        let mut cursor_ms = 0_u64;
        let mut total_content_words = 0_u16;

        for (idx, line) in ordered_lines.iter().enumerate() {
            let content_words = line.words.iter().filter(|w| !w.is_ayah_end).count() as u16;
            let ayah_ends = line.words.iter().filter(|w| w.is_ayah_end).count() as u16;
            total_content_words = total_content_words.saturating_add(content_words);

            let duration_ms = match line.line_type {
                MushafLineType::SurahName => config.surah_header_pause_ms,
                MushafLineType::Basmallah => config.basmala_pause_ms,
                MushafLineType::Ayah => {
                    let word_time = (f32::from(content_words) * ms_per_word).round() as u64;
                    let breath_time = u64::from(ayah_ends) * config.ayah_end_pause_ms;
                    (word_time + breath_time).max(config.min_line_duration_ms)
                }
            };

            let geom_line =
                geometry.and_then(|g| g.lines.iter().find(|gl| gl.line_number == line.line_number));
            let normalized_y = geom_line
                .map(|gl| gl.normalized_rect.center_y())
                .unwrap_or_else(|| ((idx as f32) + 0.5) / line_count);
            let target_y = geom_line
                .map(|gl| gl.rect.center_y())
                .unwrap_or(normalized_y);

            let first_word = line.words.first();
            let last_word = line.words.last();
            let end_ms = cursor_ms.saturating_add(duration_ms);

            cues.push(AutoScrollLineCue {
                line_number: line.line_number,
                line_type: line.line_type,
                start_ms: cursor_ms,
                end_ms,
                duration_ms,
                content_word_count: content_words,
                ayah_end_count: ayah_ends,
                first_verse_key: first_word.map(|w| w.verse_key),
                last_verse_key: last_word.map(|w| w.verse_key),
                first_word_id: first_word.map(|w| w.id),
                target_y,
                normalized_y,
            });
            cursor_ms = end_ms;
        }

        Self {
            page_number: layout.page_number,
            total_duration_ms: cursor_ms,
            total_content_words,
            words_per_minute: config.effective_wpm(),
            cues,
        }
    }

    /// Builds a word-weighted auto-scroll plan for a Verse-by-Verse list.
    pub fn build_for_verses(
        page_number: u16,
        verses: &[ReadingVerse],
        verse_y_positions: Option<&[f32]>,
        config: &AutoScrollConfig,
    ) -> Self {
        let count = verses.len().max(1) as f32;
        let ms_per_word = config.ms_per_word();
        let mut cues = Vec::with_capacity(verses.len());
        let mut cursor_ms = 0_u64;
        let mut total_content_words = 0_u16;

        for (idx, verse) in verses.iter().enumerate() {
            let words = verse.content_word_count().min(usize::from(u16::MAX)) as u16;
            total_content_words = total_content_words.saturating_add(words);
            let duration_ms = ((f32::from(words) * ms_per_word).round() as u64
                + config.ayah_end_pause_ms)
                .max(config.min_line_duration_ms);
            let end_ms = cursor_ms.saturating_add(duration_ms);
            let normalized_y = ((idx as f32) + 0.5) / count;
            let target_y = verse_y_positions
                .and_then(|ys| ys.get(idx).copied())
                .unwrap_or(normalized_y);

            cues.push(AutoScrollLineCue {
                line_number: ((idx + 1).min(usize::from(u8::MAX))) as u8,
                line_type: MushafLineType::Ayah,
                start_ms: cursor_ms,
                end_ms,
                duration_ms,
                content_word_count: words,
                ayah_end_count: 1,
                first_verse_key: Some(verse.verse_key),
                last_verse_key: Some(verse.verse_key),
                first_word_id: verse.words.first().map(|w| w.word_id),
                target_y,
                normalized_y,
            });
            cursor_ms = end_ms;
        }

        Self {
            page_number,
            total_duration_ms: cursor_ms,
            total_content_words,
            words_per_minute: config.effective_wpm(),
            cues,
        }
    }

    /// Samples smooth interpolated scroll position and active line/verse at `elapsed_ms`.
    pub fn sample_at_ms(&self, elapsed_ms: u64) -> Option<AutoScrollSample> {
        let last = self.cues.last()?;
        if self.total_duration_ms == 0 {
            return Some(AutoScrollSample {
                elapsed_ms,
                total_duration_ms: 0,
                normalized_progress: 1.0,
                scroll_y: last.target_y,
                active_line_number: last.line_number,
                active_line_index: self.cues.len().saturating_sub(1),
                active_verse_key: last.first_verse_key,
                active_word_id: last.first_word_id,
                should_advance_page: true,
            });
        }

        if elapsed_ms >= self.total_duration_ms {
            return Some(AutoScrollSample {
                elapsed_ms,
                total_duration_ms: self.total_duration_ms,
                normalized_progress: 1.0,
                scroll_y: last.target_y,
                active_line_number: last.line_number,
                active_line_index: self.cues.len().saturating_sub(1),
                active_verse_key: last.last_verse_key.or(last.first_verse_key),
                active_word_id: last.first_word_id,
                should_advance_page: true,
            });
        }

        // O(log L) binary search for the cue containing `elapsed_ms`.
        let idx = self
            .cues
            .partition_point(|c| c.end_ms <= elapsed_ms)
            .min(self.cues.len().saturating_sub(1));
        let cue = &self.cues[idx];
        let local_frac = if cue.duration_ms > 0 {
            (elapsed_ms.saturating_sub(cue.start_ms) as f32 / cue.duration_ms as f32)
                .clamp(0.0, 1.0)
        } else {
            0.0
        };
        let next_y = self
            .cues
            .get(idx + 1)
            .map_or(cue.target_y, |next| next.target_y);
        let scroll_y = cue.target_y + (next_y - cue.target_y) * local_frac;

        Some(AutoScrollSample {
            elapsed_ms,
            total_duration_ms: self.total_duration_ms,
            normalized_progress: (elapsed_ms as f32 / self.total_duration_ms as f32)
                .clamp(0.0, 1.0),
            scroll_y,
            active_line_number: cue.line_number,
            active_line_index: idx,
            active_verse_key: cue.first_verse_key,
            active_word_id: cue.first_word_id,
            should_advance_page: false,
        })
    }
}
