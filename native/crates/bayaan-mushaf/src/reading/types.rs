//! Reading-mode records: words, verses, audio cues and page/surah projections.

use crate::decorations::{AyahMedallionToken, BasmalaMarker, SajdahInfo, SurahBannerDescriptor};
#[cfg(doc)]
use crate::tajweed::TajweedConfig;
use crate::tajweed::{AllahNameSpan, TajweedSpan};
use bayaan_models::{MushafScript, RewayahId, VerseKey};
use serde::{Deserialize, Serialize};

/// Audio playback time span (`[start_ms, end_ms)`) for a word or verse.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct WordAudioTiming {
    pub start_ms: u64,
    pub end_ms: u64,
}

impl WordAudioTiming {
    /// Returns true if `position_ms` falls within `[start_ms, end_ms)`.
    pub const fn contains_ms(self, position_ms: u64) -> bool {
        position_ms >= self.start_ms && position_ms < self.end_ms
    }
}

/// Caller-supplied word-level audio timing cue (e.g. from Bayaan timestamps CDN/DB).
///
/// `word_position` uses canonical 1-based QUL / WBW content-word numbering
/// (which aligns cleanly via `bayaan_quran::dk_to_qul_position` even on the
/// 3 `بَعْدَ مَا` Digital Khatt split verses).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct AudioWordCue {
    pub verse_key: VerseKey,
    pub word_position: u16,
    pub start_ms: u64,
    pub end_ms: u64,
}

/// Active word highlight resolved for an audio playback timestamp.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct ActiveAudioHighlight {
    pub verse_key: VerseKey,
    pub word_id: u32,
    pub dk_position: u16,
    pub qul_position: u16,
    pub page_number: u16,
    pub line_number: u8,
    pub start_byte: usize,
    pub end_byte: usize,
    pub start_char: usize,
    pub end_char: usize,
}

/// One projected word inside a [`ReadingVerse`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReadingWord {
    pub word_id: u32,
    pub verse_key: VerseKey,
    /// 1-based Digital Khatt word slot within the verse.
    pub dk_position: u16,
    /// 1-based canonical QUL / WBW / audio word position within the verse.
    pub qul_position: u16,
    pub text: String,
    pub is_ayah_end: bool,
    pub page_number: u16,
    pub line_number: u8,
    /// Inclusive UTF-8 byte start inside [`ReadingVerse::arabic_text`] (`0` for ayah-end medallion).
    pub start_byte: usize,
    /// Exclusive UTF-8 byte end inside [`ReadingVerse::arabic_text`].
    pub end_byte: usize,
    /// Inclusive Unicode scalar start inside [`ReadingVerse::arabic_text`].
    pub start_char: usize,
    /// Exclusive Unicode scalar end inside [`ReadingVerse::arabic_text`].
    pub end_char: usize,
    /// Word-relative Tajweed spans (honors [`TajweedConfig::enabled`]).
    pub tajweed_spans: Vec<TajweedSpan>,
    /// Optional synchronized audio highlight timing for karaoke playback.
    pub audio_timing: Option<WordAudioTiming>,
}

/// How the translation of one Hafs verse is shown on a row holding words of it
/// (`verseUnitRows.ts::VerseRowPart`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReadingTranslationPart {
    pub hafs_key: String,
    /// The first row holding this Hafs verse. A list shows its translation under this row only.
    pub owned_here: bool,
    /// The rewayah divides this Hafs verse between rows.
    pub shared: bool,
    /// Shown under every row holding a shared verse.
    pub note: Option<String>,
}

/// Canonical row key for the unnumbered Fatiha Basmala row in Madani/Basri rewayat
/// (Warsh, Qalun, al-Duri, al-Susi), matching `verseUnitRows.ts::UNNUMBERED_BASMALA_ROW_KEY`.
pub const UNNUMBERED_BASMALA_ROW_KEY: &str = "basmala";

/// Complete projected verse for Verse-by-Verse reading mode.
///
/// For non-Hafs rewayat, rows are grouped by the rewayah's authentic [`bayaan_quran::VerseUnit`]s
/// (never Hafs verses relabeled): `row_key`, `unit_key`, `display_label`, `rewayah_ayah`, and
/// `ayah_medallion` carry the rewayah's numbering while `verse_key` and `hafs_keys` preserve
/// valid Hafs coordinates for translations, Tafaseer, and Word Study.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ReadingVerse {
    /// Canonical valid Hafs [`VerseKey`] anchor (e.g. `1:2` for Warsh `1:1`, `1:1` for unnumbered Basmala).
    pub verse_key: VerseKey,
    /// Unique row key: `"basmala"` for unnumbered Fatiha Basmala, else `"S:A"` in rewayah numbering.
    pub row_key: String,
    /// Rewayah-native `"S:A"` unit key (`None` for unnumbered Fatiha Basmala `1:0`).
    pub unit_key: Option<String>,
    /// Display badge label in rewayah numbering (`None` for unnumbered Fatiha Basmala `1:0`).
    pub display_label: Option<String>,
    /// 1-based ayah number in rewayah numbering (`None` for unnumbered Fatiha Basmala `1:0`).
    pub rewayah_ayah: Option<u16>,
    /// True iff this row is the unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Duri/Susi).
    pub is_unnumbered_basmala: bool,
    /// Ordered Hafs `"S:A"` verse keys held by this row (e.g. `["2:1", "2:2"]` for Warsh `2:1`).
    pub hafs_keys: Vec<String>,
    /// The Hafs translations this row draws on, in reading order.
    pub translation_parts: Vec<ReadingTranslationPart>,
    /// Canonical storage anchor (`"S:A"` or `"S:A:W"`), or `None` for unnumbered Basmala.
    pub hafs_anchor: Option<String>,
    /// First Mushaf page on which this verse appears (may precede the page the row was projected for).
    pub page_number: u16,
    /// Last Mushaf page on which this verse appears (differs from `page_number` for cross-page verses).
    pub end_page_number: u16,
    pub juz_number: u8,
    pub hizb_number: u8,
    pub rub_number: u8,
    pub sajdah: Option<SajdahInfo>,
    /// Clean Arabic verse text (content words joined by `' '`, excluding trailing ayah medallion).
    pub arabic_text: String,
    /// Full Arabic verse text including the ayah-end medallion token if present.
    pub arabic_text_with_medallion: String,
    pub ayah_medallion: Option<AyahMedallionToken>,
    /// Tajweed spans indexed over [`Self::arabic_text`].
    pub tajweed_spans: Vec<TajweedSpan>,
    /// Allah/Rabb name spans indexed over [`Self::arabic_text`].
    pub allah_name_spans: Vec<AllahNameSpan>,
    /// All words in reading order (including trailing ayah-end token if present).
    pub words: Vec<ReadingWord>,
    /// Distinct Mushaf line numbers spanned by this verse.
    pub line_numbers: Vec<u8>,
    /// Aggregate audio time span `[min_start_ms, max_end_ms)` derived from word cues.
    pub audio_range_ms: Option<WordAudioTiming>,
    /// True when this verse starts on an earlier page whose words were not given to the projection.
    pub is_partial_start: bool,
    /// True when this verse continues onto a later page whose words were not given to the projection.
    pub is_partial_end: bool,
}

impl ReadingVerse {
    /// Finds the active content word at playback timestamp `position_ms`.
    pub fn active_word_at_ms(&self, position_ms: u64) -> Option<&ReadingWord> {
        self.words.iter().find(|w| {
            !w.is_ayah_end
                && w.audio_timing
                    .is_some_and(|timing| timing.contains_ms(position_ms))
        })
    }

    /// Finds the first word matching a 1-based QUL / WBW word position.
    pub fn word_by_qul_position(&self, qul_position: u16) -> Option<&ReadingWord> {
        self.words
            .iter()
            .find(|w| !w.is_ayah_end && w.qul_position == qul_position)
    }

    /// Returns the number of content words (excluding ayah-end medallion).
    pub fn content_word_count(&self) -> usize {
        self.words.iter().filter(|w| !w.is_ayah_end).count()
    }
}

/// Ordered item inside a Verse-by-Verse reading list (mirrors `ReadingPageItem` in Bayaan).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum ReadingEntry {
    SurahHeader {
        banner: SurahBannerDescriptor,
        basmala: Option<BasmalaMarker>,
    },
    Verse(ReadingVerse),
}

/// Verse-by-Verse reading projection for a single Mushaf page.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ReadingPageProjection {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub juz_number: Option<u8>,
    pub hizb_number: Option<u8>,
    pub rub_number: Option<u8>,
    pub entries: Vec<ReadingEntry>,
}

impl ReadingPageProjection {
    /// Iterates over all projected verses on this page in reading order.
    pub fn verses(&self) -> impl Iterator<Item = &ReadingVerse> {
        self.entries.iter().filter_map(|e| match e {
            ReadingEntry::Verse(v) => Some(v),
            ReadingEntry::SurahHeader { .. } => None,
        })
    }

    /// Looks up a projected verse by `verse_key`.
    pub fn verse(&self, verse_key: VerseKey) -> Option<&ReadingVerse> {
        self.verses().find(|v| v.verse_key == verse_key)
    }

    /// Looks up a projected row by `row_key` (`"basmala"` or rewayah `"S:A"`).
    pub fn row(&self, row_key: &str) -> Option<&ReadingVerse> {
        self.verses().find(|v| v.row_key == row_key)
    }

    /// Resolves the active karaoke word highlight for `position_ms` across this page.
    pub fn active_highlight_at_ms(&self, position_ms: u64) -> Option<ActiveAudioHighlight> {
        for verse in self.verses() {
            if let Some(word) = verse.active_word_at_ms(position_ms) {
                return Some(ActiveAudioHighlight {
                    verse_key: word.verse_key,
                    word_id: word.word_id,
                    dk_position: word.dk_position,
                    qul_position: word.qul_position,
                    page_number: word.page_number,
                    line_number: word.line_number,
                    start_byte: word.start_byte,
                    end_byte: word.end_byte,
                    start_char: word.start_char,
                    end_char: word.end_char,
                });
            }
        }
        None
    }
}

/// Complete Verse-by-Verse reading projection for an entire Surah (merging verses across page breaks).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ReadingSurahProjection {
    pub surah_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub start_page: u16,
    pub end_page: u16,
    pub banner: SurahBannerDescriptor,
    pub basmala: Option<BasmalaMarker>,
    pub verses: Vec<ReadingVerse>,
}

impl ReadingSurahProjection {
    /// Looks up a verse by 1-based `ayah` number.
    pub fn verse(&self, ayah: u16) -> Option<&ReadingVerse> {
        self.verses.iter().find(|v| v.verse_key.ayah == ayah)
    }

    /// Resolves the active karaoke word highlight for `position_ms` across this surah.
    pub fn active_highlight_at_ms(&self, position_ms: u64) -> Option<ActiveAudioHighlight> {
        for verse in &self.verses {
            if let Some(range) = verse.audio_range_ms
                && (position_ms < range.start_ms || position_ms >= range.end_ms)
            {
                continue;
            }
            if let Some(word) = verse.active_word_at_ms(position_ms) {
                return Some(ActiveAudioHighlight {
                    verse_key: word.verse_key,
                    word_id: word.word_id,
                    dk_position: word.dk_position,
                    qul_position: word.qul_position,
                    page_number: word.page_number,
                    line_number: word.line_number,
                    start_byte: word.start_byte,
                    end_byte: word.end_byte,
                    start_char: word.start_char,
                    end_char: word.end_char,
                });
            }
        }
        None
    }
}
