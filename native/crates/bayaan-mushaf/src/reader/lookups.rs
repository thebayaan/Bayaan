//! Readings and word lookups on MushafReader, with the connection helpers they use.

use super::*;
use bayaan_models::{BayaanError, BayaanResult, MushafScript, MushafWord, RewayahId, VerseKey};
use rusqlite::{Connection, OptionalExtension, params};

impl MushafReader {
    /// Reads the `info` header of `dk_readings.db`.
    pub fn readings_info(&self) -> BayaanResult<ReadingsDbInfo> {
        self.with_readings_conn(query_readings_info)
    }

    /// Looks up cross-rewayah reading differences for a single Hafs word slot
    /// `(verse_key, position)` in `dk_readings.db`.
    ///
    /// Returns `Ok(None)` when all 8 rewayat read this word identically.
    pub fn read_word_readings(
        &self,
        verse_key: VerseKey,
        position: u16,
    ) -> BayaanResult<Option<WordReadingSlot>> {
        verse_key.validate()?;
        if position == 0 {
            return Err(BayaanError::InvalidArgument {
                message: "word position must be >= 1".to_owned(),
            });
        }

        let key_str = verse_key.as_key_string();
        let row: Option<(u32, String)> = self.with_readings_conn(|conn| {
            conn.query_row(
                "SELECT word_id, data FROM slots WHERE verse_key = ?1 AND position = ?2",
                params![key_str, position],
                |r| Ok((r.get::<_, u32>(0)?, r.get::<_, String>(1)?)),
            )
            .optional()
            .map_err(map_sqlite_err)
        })?;

        match row {
            Some((word_id, data_json)) => {
                decode_reading_slot(verse_key, position, word_id, &data_json).map(Some)
            }
            None => Ok(None),
        }
    }

    /// Looks up all word slots in `verse_key` that differ across the 8 rewayat in `dk_readings.db`.
    pub fn read_verse_readings(&self, verse_key: VerseKey) -> BayaanResult<Vec<WordReadingSlot>> {
        verse_key.validate()?;

        let key_str = verse_key.as_key_string();
        let raw_rows: Vec<(u16, u32, String)> = self.with_readings_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT position, word_id, data FROM slots WHERE verse_key = ?1 ORDER BY position ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map(params![key_str], |r| {
                    Ok((
                        r.get::<_, u16>(0)?,
                        r.get::<_, u32>(1)?,
                        r.get::<_, String>(2)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            let mut collected = Vec::new();
            for row_res in rows {
                collected.push(row_res.map_err(map_sqlite_err)?);
            }
            Ok(collected)
        })?;

        let mut slots = Vec::with_capacity(raw_rows.len());
        for (position, word_id, data_json) in raw_rows {
            slots.push(decode_reading_slot(
                verse_key, position, word_id, &data_json,
            )?);
        }
        Ok(slots)
    }

    /// Reads all Digital Khatt words belonging to `verse_key` for `(script, rewayah)`.
    pub fn verse_words(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        verse_key: VerseKey,
    ) -> BayaanResult<Vec<MushafWord>> {
        verse_key.validate()?;
        self.with_words_conn(script, rewayah, |words_conn| {
            let mut stmt = words_conn
                .prepare(
                    "SELECT id, word, text FROM words WHERE surah = ?1 AND ayah = ?2 ORDER BY word ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map(params![verse_key.surah, verse_key.ayah], |r| {
                    Ok((
                        r.get::<_, u32>(0)?,
                        r.get::<_, u16>(1)?,
                        r.get::<_, String>(2)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row_res in rows {
                let (id, position, text) = row_res.map_err(map_sqlite_err)?;
                let trimmed = text.trim();
                let is_ayah_end = !trimmed.is_empty()
                    && trimmed
                        .chars()
                        .all(|c| ('\u{0660}'..='\u{0669}').contains(&c) || c == '\u{06DD}');
                out.push(MushafWord {
                    id,
                    location: format!("{}:{}:{}", verse_key.surah, verse_key.ayah, position),
                    verse_key,
                    position,
                    text,
                    is_ayah_end,
                    page_number: 0,
                    line_number: 0,
                });
            }
            Ok(out)
        })
    }

    /// Returns the number of Mushaf lines on `page_number` for `script`.
    pub fn page_line_count(&self, script: MushafScript, page_number: u16) -> BayaanResult<u8> {
        script.validate_page(page_number)?;
        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                let conn = lock_conn(&pair.layout_conn, "layout")?;
                query_page_line_count(&conn, page_number)
            }
            ReaderBackend::SingleFilePools(pair) => {
                let conn = pair.layout_pool.checkout()?;
                query_page_line_count(&conn, page_number)
            }
            ReaderBackend::AssetsDir(dir) => {
                if uses_qcf_json_layout(script)
                    && let Some(qcf_path) = dir.resolve_qcf_pages_path()
                {
                    let qcf_data = dir.load_qcf_pages(&qcf_path)?;
                    if let Some(p) = qcf_data.pages.iter().find(|p| p.p == page_number) {
                        return Ok(p.l.len().max(1) as u8);
                    }
                }
                let layout_path = resolve_layout_db_path(&dir.root, script)?;
                let layout_conn = dir.checkout_path(&layout_path)?;
                query_page_line_count(&layout_conn, page_number)
            }
        }
    }

    /// Returns the first verse appearing on `page_number` for `script`.
    pub fn first_verse_on_page(
        &self,
        script: MushafScript,
        page_number: u16,
    ) -> BayaanResult<Option<VerseKey>> {
        script.validate_page(page_number)?;
        let layout = self.load_page(script, RewayahId::Hafs, page_number)?;
        for line in &layout.lines {
            if let Some(first_word) = line.words.first() {
                return Ok(Some(first_word.verse_key));
            }
        }
        Ok(None)
    }

    fn with_readings_conn<T, F>(&self, f: F) -> BayaanResult<T>
    where
        F: FnOnce(&Connection) -> BayaanResult<T>,
    {
        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                let mutex =
                    pair.readings_conn
                        .as_ref()
                        .ok_or_else(|| BayaanError::DatabaseNotOpen {
                            name: "dk_readings.db".to_owned(),
                        })?;
                let conn = lock_conn(mutex, "readings")?;
                f(&conn)
            }
            ReaderBackend::SingleFilePools(pair) => {
                let pool =
                    pair.readings_pool
                        .as_ref()
                        .ok_or_else(|| BayaanError::DatabaseNotOpen {
                            name: "dk_readings.db".to_owned(),
                        })?;
                let conn = pool.checkout()?;
                f(&conn)
            }
            ReaderBackend::AssetsDir(dir) => {
                let path = dir.root.join("digitalkhatt").join("dk_readings.db");
                let conn = dir.checkout_path(&path)?;
                f(&conn)
            }
        }
    }

    fn with_words_conn<T, F>(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        f: F,
    ) -> BayaanResult<T>
    where
        F: FnOnce(&Connection) -> BayaanResult<T>,
    {
        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                let conn = lock_conn(&pair.words_conn, "words")?;
                f(&conn)
            }
            ReaderBackend::SingleFilePools(pair) => {
                let conn = pair.words_pool.checkout()?;
                f(&conn)
            }
            ReaderBackend::AssetsDir(dir) => {
                let words_path = resolve_words_db_path(&dir.root, script, rewayah)?;
                let conn = dir.checkout_path(&words_path)?;
                f(&conn)
            }
        }
    }
}
