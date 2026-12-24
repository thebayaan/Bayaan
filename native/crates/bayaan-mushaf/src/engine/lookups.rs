//! Spread, verse, word and reading lookups, and page validation.

use bayaan_models::{BayaanResult, MushafScript, RewayahId, VerseKey};

use crate::{PageSpread, WordReadingSlot, get_spread_for_page};

use super::*;

impl MushafEngine {
    /// Resolves the Dual-Page tablet spread containing `page_number`.
    pub fn spread_for_page(script: MushafScript, page_number: u16) -> BayaanResult<PageSpread> {
        get_spread_for_page(script, page_number)
    }

    /// Resolves the page containing `verse_key` for `script`.
    pub fn page_for_verse(&self, script: MushafScript, verse_key: VerseKey) -> BayaanResult<u16> {
        self.reader.page_for_verse(script, verse_key)
    }
}

impl MushafEngine {
    /// Reads all Digital Khatt words belonging to `verse_key` for `(script, rewayah)`.
    pub fn verse_words(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        verse_key: VerseKey,
    ) -> BayaanResult<Vec<bayaan_models::MushafWord>> {
        self.reader.verse_words(script, rewayah, verse_key)
    }

    /// Returns the number of Mushaf lines on `page_number` for `script`.
    pub fn page_line_count(&self, script: MushafScript, page_number: u16) -> BayaanResult<u8> {
        self.reader.page_line_count(script, page_number)
    }

    /// Returns the first verse on `page_number` for `script`.
    pub fn first_verse_on_page(
        &self,
        script: MushafScript,
        page_number: u16,
    ) -> BayaanResult<Option<VerseKey>> {
        self.reader.first_verse_on_page(script, page_number)
    }

    /// Reads cross-rewayah reading differences for a single Hafs word slot.
    pub fn read_word_readings(
        &self,
        verse_key: VerseKey,
        position: u16,
    ) -> BayaanResult<Option<WordReadingSlot>> {
        self.reader.read_word_readings(verse_key, position)
    }

    /// Reads all cross-rewayah reading differences across `verse_key`.
    pub fn read_verse_readings(&self, verse_key: VerseKey) -> BayaanResult<Vec<WordReadingSlot>> {
        self.reader.read_verse_readings(verse_key)
    }
}

/// Validates that a page number is within bounds for the given Mushaf script.
pub fn validate_mushaf_page(script: MushafScript, page: u16) -> BayaanResult<()> {
    script.validate_page(page)
}

/// Returns the Digital Khatt SQLite words filename for a rewayah.
pub const fn rewayah_words_db(rewayah: RewayahId) -> &'static str {
    rewayah.words_db_filename()
}
