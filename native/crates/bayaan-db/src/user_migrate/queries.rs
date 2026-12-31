//! Read queries over the migrated tafseer, translation and timestamp tables, and the
//! clearing of that offline staging.

use super::*;

impl UserDb {
    /// Lists all preserved offline tafseer editions imported from `tafaseer.db`.
    pub fn list_migrated_tafseer_editions(&self) -> BayaanResult<Vec<MigratedTafseerEdition>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, name, english_name, language, direction, downloaded_at_ms, verse_count
                   FROM migrated_tafseer_metadata
                  ORDER BY identifier ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id, name, en_name, lang, dir, dl_at, vc) = row.map_err(map_sqlite_err)?;
            out.push(MigratedTafseerEdition {
                identifier: id,
                name,
                english_name: en_name,
                language: lang,
                direction: dir,
                downloaded_at_ms: dl_at,
                verse_count: usize::try_from(vc.max(0)).unwrap_or(0),
            });
        }
        Ok(out)
    }

    /// Lists all preserved offline translation editions imported from `translations.db`.
    pub fn list_migrated_translation_editions(
        &self,
    ) -> BayaanResult<Vec<MigratedTranslationEdition>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, name, english_name, language, direction, downloaded_at_ms, verse_count
                   FROM migrated_translation_metadata
                  ORDER BY identifier ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id, name, en_name, lang, dir, dl_at, vc) = row.map_err(map_sqlite_err)?;
            out.push(MigratedTranslationEdition {
                identifier: id,
                name,
                english_name: en_name,
                language: lang,
                direction: dir,
                downloaded_at_ms: dl_at,
                verse_count: usize::try_from(vc.max(0)).unwrap_or(0),
            });
        }
        Ok(out)
    }

    /// Returns total migrated tafseer verse rows preserved from `tafaseer.db`.
    pub fn count_migrated_tafaseer_verses(&self) -> BayaanResult<usize> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        count_table_rows(&conn, "migrated_tafaseer")
    }

    /// Returns total migrated translation verse rows preserved from `translations.db`.
    pub fn count_migrated_translation_verses(&self) -> BayaanResult<usize> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        count_table_rows(&conn, "migrated_translations")
    }

    /// Returns total migrated cached surah entries preserved from `timestamps_v5.db`.
    pub fn count_migrated_timestamp_cached_surahs(&self) -> BayaanResult<usize> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        count_table_rows(&conn, "migrated_cached_surahs")
    }

    /// Returns total migrated ayah timing rows preserved from `timestamps_v5.db`.
    pub fn count_migrated_timestamp_ayahs(&self) -> BayaanResult<usize> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        count_table_rows(&conn, "migrated_ayah_timestamps")
    }

    /// Lists all preserved offline tafseer verse rows for `identifier` from `migrated_tafaseer`.
    pub fn list_migrated_tafaseer_verses_for_edition(
        &self,
        identifier: &str,
    ) -> BayaanResult<Vec<MigratedTafseerVerseRow>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, verse_key, surah_number, ayah_number, text,
                        group_verse_key, from_ayah, to_ayah
                   FROM migrated_tafaseer
                  WHERE identifier = ?1
                  ORDER BY surah_number ASC, ayah_number ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([identifier], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, Option<String>>(5)?,
                    row.get::<_, Option<i64>>(6)?,
                    row.get::<_, Option<i64>>(7)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id, vk, surah_i, ayah_i, text, group_vk, from_opt, to_opt) =
                row.map_err(map_sqlite_err)?;
            let Ok(surah_number) = u16::try_from(surah_i) else {
                continue;
            };
            let Ok(ayah_number) = u16::try_from(ayah_i) else {
                continue;
            };
            out.push(MigratedTafseerVerseRow {
                identifier: id,
                verse_key: vk,
                surah_number,
                ayah_number,
                text,
                group_verse_key: group_vk.filter(|s| !s.trim().is_empty()),
                from_ayah: from_opt.and_then(|v| u16::try_from(v).ok()),
                to_ayah: to_opt.and_then(|v| u16::try_from(v).ok()),
            });
        }
        Ok(out)
    }

    /// The preserved footnote bodies of translation `identifier`, keyed by footnote id.
    pub fn list_migrated_translation_footnotes(
        &self,
        identifier: &str,
    ) -> BayaanResult<BTreeMap<String, String>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT footnote_id, text
                   FROM migrated_translation_footnotes
                  WHERE identifier = ?1",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([identifier], |row| Ok((row.get(0)?, row.get(1)?)))
            .map_err(map_sqlite_err)?;
        rows.collect::<Result<_, _>>().map_err(map_sqlite_err)
    }

    /// Lists all preserved offline translation verse rows for `identifier` from `migrated_translations`.
    pub fn list_migrated_translation_verses_for_edition(
        &self,
        identifier: &str,
    ) -> BayaanResult<Vec<MigratedTranslationVerseRow>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, verse_key, surah_number, ayah_number, text
                   FROM migrated_translations
                  WHERE identifier = ?1
                  ORDER BY surah_number ASC, ayah_number ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([identifier], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, String>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id, vk, surah_i, ayah_i, text) = row.map_err(map_sqlite_err)?;
            let Ok(surah_number) = u16::try_from(surah_i) else {
                continue;
            };
            let Ok(ayah_number) = u16::try_from(ayah_i) else {
                continue;
            };
            out.push(MigratedTranslationVerseRow {
                identifier: id,
                verse_key: vk,
                surah_number,
                ayah_number,
                text,
            });
        }
        Ok(out)
    }

    /// Lists all migrated cached surah metadata rows from `migrated_cached_surahs`.
    pub fn list_migrated_cached_surahs(&self) -> BayaanResult<Vec<MigratedCachedSurahRow>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT rewayat_id, surah_number, source, fetched_at_ms, data_version
                   FROM migrated_cached_surahs
                  ORDER BY rewayat_id ASC, surah_number ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, i64>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (rewayat_id, surah_i, source, fetched_at_ms, data_version_i) =
                row.map_err(map_sqlite_err)?;
            let Ok(surah_number) = u16::try_from(surah_i) else {
                continue;
            };
            if !(1..=114).contains(&surah_number) {
                continue;
            }
            out.push(MigratedCachedSurahRow {
                rewayat_id,
                surah_number,
                source,
                fetched_at_ms,
                data_version: u32::try_from(data_version_i.max(0)).unwrap_or(0),
            });
        }
        Ok(out)
    }

    /// Lists all migrated ayah timestamp rows for `(rewayat_id, surah_number)` from
    /// `migrated_ayah_timestamps`, preserving `ayah_number == 0` pre-roll entries.
    pub fn list_migrated_ayah_timestamps_for_surah(
        &self,
        rewayat_id: &str,
        surah_number: u16,
    ) -> BayaanResult<Vec<MigratedAyahTimestampRow>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT rewayat_id, surah_number, ayah_number,
                        timestamp_from_ms, timestamp_to_ms, duration_ms
                   FROM migrated_ayah_timestamps
                  WHERE rewayat_id = ?1 AND surah_number = ?2
                  ORDER BY ayah_number ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map(params![rewayat_id, i64::from(surah_number)], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, i64>(4)?,
                    row.get::<_, i64>(5)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (rid, surah_i, ayah_i, from_i, to_i, dur_i) = row.map_err(map_sqlite_err)?;
            let Ok(sn) = u16::try_from(surah_i) else {
                continue;
            };
            let Ok(ayah) = u16::try_from(ayah_i) else {
                continue;
            };
            let from_ms = u64::try_from(from_i.max(0)).unwrap_or(0);
            let to_ms = u64::try_from(to_i.max(0)).unwrap_or(from_ms).max(from_ms);
            let duration_ms = u64::try_from(dur_i.max(0)).unwrap_or(0);
            out.push(MigratedAyahTimestampRow {
                rewayat_id: rid,
                surah_number: sn,
                ayah_number: ayah,
                timestamp_from_ms: from_ms,
                timestamp_to_ms: to_ms,
                duration_ms,
            });
        }
        Ok(out)
    }

    /// Empties the staging copies of imported tafaseer, translations and verse timings, which the
    /// live databases hold once they have been synced and verified. The journal still says the
    /// stages ran, so a later run does not import them again.
    pub fn clear_migrated_offline_staging(&self) -> BayaanResult<()> {
        self.ensure_migration_tables()?;
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;
        let mut removed = 0usize;
        for table in [
            "migrated_tafaseer",
            "migrated_tafseer_metadata",
            "migrated_translations",
            "migrated_translation_footnotes",
            "migrated_translation_metadata",
            "migrated_ayah_timestamps",
            "migrated_cached_surahs",
        ] {
            removed += tx
                .execute(&format!("DELETE FROM {table}"), [])
                .map_err(map_sqlite_err)?;
        }
        tx.commit().map_err(map_sqlite_err)?;
        if removed > 0 {
            // Gives the space back. When it cannot (a full disk, say) the pages are reused.
            let _ = conn.execute_batch("VACUUM; PRAGMA wal_checkpoint(TRUNCATE);");
        }
        Ok(())
    }
}
