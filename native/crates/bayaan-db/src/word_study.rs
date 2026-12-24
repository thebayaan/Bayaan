//! Read-only SQLite adapter for Bayaan's five Word Study & Thematic databases:
//! - `gharib-v1.db`: Classical Arabic rare-word explanations (Gharib al-Quran)
//! - `rasm-v1.db`: Imla'i vs. Uthmani Mushaf orthographic comparison (Rasm)
//! - `matching-ayah.db`: Precomputed similar-verse pairs
//! - `mutashabihat.db`: Recurring Quranic phrase clusters
//! - `ayah-themes.db`: Thematic verse ranges. RN reads the corrected `quran-themes.json`
//!   (and its Arabic titles, `quran-themes.ar.json`) instead, because the database has no theme
//!   for 36 verses. Here those files are used when they are staged beside the database, and the
//!   database is the fallback.
//!
//! Each database is **individually optional**: if a file has not been downloaded yet,
//! its handle stays `None` and queries against that capability return an empty `Vec`.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use bayaan_models::{
    BayaanResult, GharibEntry, RasmBasis, RasmKind, RasmNote, SimilarVerseGroup, SimilarVerseMatch,
    VerseKey, WordRange, WordStudySource,
};
use rusqlite::Connection;
use serde::{Deserialize, Serialize};
use serde_json::Value as JsonValue;

use crate::sqlite::{
    i64_to_u8, i64_to_u16, i64_to_u32, lock_mutex, map_sqlite_err, open_read_only,
};

/// Thematic range record decoded from `quran-themes.json` or `ayah-themes.db`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AyahTheme {
    /// English title.
    pub theme: String,
    /// Arabic title from `quran-themes.ar.json`; `None` when that file has none.
    pub theme_ar: Option<String>,
    pub surah_number: u16,
    /// Inclusive 1-based surah-relative start ayah.
    pub ayah_from: u16,
    /// Inclusive 1-based surah-relative end ayah.
    pub ayah_to: u16,
    pub keywords: Vec<String>,
    pub total_ayahs: u16,
}

/// Recurring Quranic shared-phrase group (`'phrases'` screen from `mutashabihat.db`,
/// distinct from `'similar'` / `matching-ayah.db`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SharedPhraseGroup {
    pub phrase_id: u32,
    /// The verse the phrase is quoted from. It is often not the verse that was asked about.
    pub source_verse_key: VerseKey,
    /// 1-based word positions in `source_verse_key`, never in the verse that was asked about.
    /// They are QUL positions. To show the phrase in a rewayah, read that rewayah's mushaf words
    /// at [`bayaan_quran::qul_to_dk_positions`]; the word-by-word table has Hafs text only.
    /// The range can run past the last word, onto the verse-end marker.
    pub source_from: u16,
    pub source_to: u16,
    pub surahs_count: u16,
    pub ayahs_count: u16,
    pub total_occurrences: u16,
    pub matches: Vec<SimilarVerseMatch>,
}

/// Optional filesystem paths for the five word-study SQLite databases.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct WordStudyPaths {
    pub gharib: Option<PathBuf>,
    pub rasm: Option<PathBuf>,
    pub matching_ayah: Option<PathBuf>,
    pub mutashabihat: Option<PathBuf>,
    pub ayah_themes: Option<PathBuf>,
}

impl WordStudyPaths {
    /// Discovers whichever of the 5 standard DB files currently exist in `dir`.
    /// Missing files are left as `None` without error.
    pub fn from_dir(dir: impl AsRef<Path>) -> Self {
        let base = dir.as_ref();
        let existing = |name: &str| {
            let candidate = base.join(name);
            candidate.exists().then_some(candidate)
        };
        Self {
            gharib: existing("gharib-v1.db"),
            rasm: existing("rasm-v1.db"),
            matching_ayah: existing("matching-ayah.db"),
            mutashabihat: existing("mutashabihat.db"),
            ayah_themes: existing("ayah-themes.db"),
        }
    }
}

/// Optional pre-opened SQLite connections (intended for synthetic in-memory tests).
#[derive(Default)]
pub struct WordStudyConnections {
    pub gharib: Option<Connection>,
    pub rasm: Option<Connection>,
    pub matching_ayah: Option<Connection>,
    pub mutashabihat: Option<Connection>,
    pub ayah_themes: Option<Connection>,
}

struct ThemesHandle {
    conn: Connection,
    /// True when `ayah_from`/`ayah_to` store 1-based global Quran verse numbers (`1..=6236`),
    /// as in QUL's production `ayah-themes.db`.
    uses_global_ayah_index: bool,
}

/// Thread-safe, read-only adapter unifying all five Word Study SQLite databases.
pub struct WordStudyDb {
    gharib: Option<Mutex<Connection>>,
    rasm: Option<Mutex<Connection>>,
    matching_ayah: Option<Mutex<Connection>>,
    mutashabihat: Option<Mutex<Connection>>,
    ayah_themes: Option<Mutex<ThemesHandle>>,
    /// Passages of `quran-themes.json` by surah; `None` when only the database is available.
    json_themes: Option<HashMap<u16, Vec<AyahTheme>>>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<WordStudyDb>();
};

impl WordStudyDb {
    /// Opens every database whose path is `Some(...)` in strict read-only mode, and loads
    /// `quran-themes.json` when it is staged beside `ayah-themes.db`.
    pub fn open(paths: WordStudyPaths) -> BayaanResult<Self> {
        let json_themes = paths.ayah_themes.as_deref().and_then(load_json_themes);
        let conns = WordStudyConnections {
            gharib: paths.gharib.map(open_read_only).transpose()?,
            rasm: paths.rasm.map(open_read_only).transpose()?,
            matching_ayah: paths.matching_ayah.map(open_read_only).transpose()?,
            mutashabihat: paths.mutashabihat.map(open_read_only).transpose()?,
            ayah_themes: paths.ayah_themes.map(open_read_only).transpose()?,
        };
        let mut db = Self::from_connections(conns)?;
        db.json_themes = json_themes;
        Ok(db)
    }

    /// Convenience constructor opening whichever of the 5 standard DB files exist in `dir`.
    pub fn open_available(dir: impl AsRef<Path>) -> BayaanResult<Self> {
        Self::open(WordStudyPaths::from_dir(dir))
    }

    /// Wraps optional pre-opened connections (for synthetic in-memory tests).
    pub fn from_connections(conns: WordStudyConnections) -> BayaanResult<Self> {
        let ayah_themes = match conns.ayah_themes {
            Some(conn) => {
                let uses_global_ayah_index = detect_global_theme_indexing(&conn)?;
                Some(Mutex::new(ThemesHandle {
                    conn,
                    uses_global_ayah_index,
                }))
            }
            None => None,
        };

        Ok(Self {
            gharib: conns.gharib.map(Mutex::new),
            rasm: conns.rasm.map(Mutex::new),
            matching_ayah: conns.matching_ayah.map(Mutex::new),
            mutashabihat: conns.mutashabihat.map(Mutex::new),
            ayah_themes,
            json_themes: None,
        })
    }

    pub fn has_gharib(&self) -> bool {
        self.gharib.is_some()
    }

    pub fn has_rasm(&self) -> bool {
        self.rasm.is_some()
    }

    pub fn has_matching_ayah(&self) -> bool {
        self.matching_ayah.is_some()
    }

    pub fn has_mutashabihat(&self) -> bool {
        self.mutashabihat.is_some()
    }

    pub fn has_themes(&self) -> bool {
        self.ayah_themes.is_some()
    }

    // ── Gharib (`gharib-v1.db`) ─────────────────────────────────────────────

    /// Lists attribution sources from `gharib-v1.db` (`ORDER BY ord, id`).
    pub fn gharib_sources(&self) -> BayaanResult<Vec<WordStudySource>> {
        let Some(mutex) = &self.gharib else {
            return Ok(Vec::new());
        };
        let conn = lock_mutex(mutex, "gharib")?;
        read_sources(&conn)
    }

    /// Returns all Gharib al-Quran entries for `verse_key` (both word-aligned and verse-level),
    /// ordered by source display order then entry order.
    pub fn gharib_for_verse(&self, verse_key: VerseKey) -> BayaanResult<Vec<GharibEntry>> {
        verse_key.validate()?;
        let Some(mutex) = &self.gharib else {
            return Ok(Vec::new());
        };
        let conn = lock_mutex(mutex, "gharib")?;
        let key_str = verse_key.as_key_string();
        let mut stmt = conn
            .prepare(
                "SELECT g.source_id, g.ord, g.word_from, g.word_to, g.tier,
                        h.text AS headword, x.text AS gloss, n.text AS note, g.part, g.page
                   FROM gharib g
                   JOIN sources s ON s.id = g.source_id
                   JOIN texts h ON h.id = g.headword_id
                   JOIN texts x ON x.id = g.gloss_id
                   JOIN texts n ON n.id = g.note_id
                  WHERE g.verse_key = ?1
                  ORDER BY s.ord, g.ord",
            )
            .map_err(map_sqlite_err)?;

        let rows = stmt
            .query_map([&key_str], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, Option<i64>>(2)?,
                    row.get::<_, Option<i64>>(3)?,
                    row.get::<_, i64>(4)?,
                    row.get::<_, String>(5)?,
                    row.get::<_, String>(6)?,
                    row.get::<_, String>(7)?,
                    row.get::<_, String>(8)?,
                    row.get::<_, String>(9)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut out = Vec::new();
        for row in rows {
            let (source_id, ord, word_from, word_to, tier, headword, gloss, note, part, page) =
                row.map_err(map_sqlite_err)?;
            let (wf, wt) = match (word_from, word_to) {
                (Some(f), Some(t)) => (
                    Some(i64_to_u16(f, "gharib.word_from")?),
                    Some(i64_to_u16(t, "gharib.word_to")?),
                ),
                _ => (None, None),
            };
            out.push(GharibEntry {
                verse_key,
                source_id: i64_to_u32(source_id, "gharib.source_id")?,
                ord: i64_to_u32(ord, "gharib.ord")?,
                word_from: wf,
                word_to: wt,
                tier: i64_to_u8(tier, "gharib.tier")?,
                headword,
                gloss,
                note,
                part,
                page,
            });
        }
        Ok(out)
    }

    /// Returns Gharib entries whose word span `[word_from, word_to]` covers 1-based `position`.
    /// Verse-level entries (`word_from == None`) are excluded.
    pub fn gharib_for_word(
        &self,
        verse_key: VerseKey,
        position: u16,
    ) -> BayaanResult<Vec<GharibEntry>> {
        if position == 0 {
            return Ok(Vec::new());
        }
        let entries = self.gharib_for_verse(verse_key)?;
        Ok(entries
            .into_iter()
            .filter(|e| matches!((e.word_from, e.word_to), (Some(f), Some(t)) if f <= position && position <= t))
            .collect())
    }

    // ── Rasm (`rasm-v1.db`) ─────────────────────────────────────────────────

    /// Lists attribution sources from `rasm-v1.db` (`ORDER BY ord, id`).
    pub fn rasm_sources(&self) -> BayaanResult<Vec<WordStudySource>> {
        let Some(mutex) = &self.rasm else {
            return Ok(Vec::new());
        };
        let conn = lock_mutex(mutex, "rasm")?;
        read_sources(&conn)
    }

    /// Returns all **confirmed** (`basis.is_shown()`) orthographic Rasm notes for `verse_key`,
    /// ordered by `word_from`. Unconfirmed (`basis = "u"`) notes are filtered out.
    pub fn rasm_for_verse(&self, verse_key: VerseKey) -> BayaanResult<Vec<RasmNote>> {
        self.rasm_for_verse_filtered(verse_key, true)
    }

    /// Returns all Rasm notes for `verse_key`, optionally including `RasmBasis::Unconfirmed`.
    pub fn rasm_for_verse_filtered(
        &self,
        verse_key: VerseKey,
        only_shown: bool,
    ) -> BayaanResult<Vec<RasmNote>> {
        verse_key.validate()?;
        let Some(mutex) = &self.rasm else {
            return Ok(Vec::new());
        };
        let conn = lock_mutex(mutex, "rasm")?;
        let key_str = verse_key.as_key_string();
        let mut stmt = conn
            .prepare(
                "SELECT word_from, word_to, imlaei, notes, reviewed
                   FROM rasm
                  WHERE verse_key = ?1
                  ORDER BY word_from",
            )
            .map_err(map_sqlite_err)?;

        let rows = stmt
            .query_map([&key_str], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, i64>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut out = Vec::new();
        for row in rows {
            let (wf_i, wt_i, imlaei, notes_json, reviewed_i) = row.map_err(map_sqlite_err)?;
            let word_from = i64_to_u16(wf_i, "rasm.word_from")?;
            let word_to = i64_to_u16(wt_i, "rasm.word_to")?;
            let reviewed = reviewed_i == 1;
            let decoded = decode_rasm_notes(
                verse_key,
                word_from,
                word_to,
                &imlaei,
                reviewed,
                &notes_json,
            );
            for note in decoded {
                if !only_shown || note.basis.is_shown() {
                    out.push(note);
                }
            }
        }
        Ok(out)
    }

    /// Returns confirmed Rasm notes covering 1-based WBW `position` in `verse_key`.
    pub fn rasm_for_word(&self, verse_key: VerseKey, position: u16) -> BayaanResult<Vec<RasmNote>> {
        if position == 0 {
            return Ok(Vec::new());
        }
        let notes = self.rasm_for_verse(verse_key)?;
        Ok(notes
            .into_iter()
            .filter(|n| n.word_from <= position && position <= n.word_to)
            .collect())
    }

    // ── Similar Verses (`matching-ayah.db` + `mutashabihat.db`) ─────────────

    /// Returns all similar-verse matches from `matching-ayah.db` with `score >= min_score`,
    /// ordered by `score DESC`. Equal scores keep the dataset's order, as in RN.
    pub fn matching_ayahs_for_verse(
        &self,
        verse_key: VerseKey,
        min_score: u16,
    ) -> BayaanResult<Vec<SimilarVerseMatch>> {
        verse_key.validate()?;
        let Some(mutex) = &self.matching_ayah else {
            return Ok(Vec::new());
        };
        let conn = lock_mutex(mutex, "matching-ayah")?;
        let key_str = verse_key.as_key_string();
        let mut stmt = conn
            .prepare(
                "SELECT matched_ayah_key, matched_words_count, coverage, score, match_words_range
                   FROM similar_ayahs
                  WHERE verse_key = ?1 AND score >= ?2
                  ORDER BY score DESC, rowid",
            )
            .map_err(map_sqlite_err)?;

        let rows = stmt
            .query_map((&key_str, i64::from(min_score)), |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, Option<String>>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut out = Vec::new();
        for row in rows {
            let (matched_key_str, words_count, coverage, score, ranges_json) =
                row.map_err(map_sqlite_err)?;
            let Ok(matched_verse_key) = VerseKey::parse(&matched_key_str) else {
                continue;
            };
            let word_ranges = ranges_json
                .as_deref()
                .map(decode_word_ranges)
                .unwrap_or_default();
            out.push(SimilarVerseMatch {
                matched_verse_key,
                matched_words_count: i64_to_u16(words_count, "similar_ayahs.matched_words_count")?,
                coverage: i64_to_u16(coverage, "similar_ayahs.coverage")?,
                score: i64_to_u16(score, "similar_ayahs.score")?,
                word_ranges,
            });
        }
        Ok(out)
    }

    /// Fast presence check for the `'similar'` Actions Hub button (`matching-ayah.db`).
    pub fn has_similar_verses(&self, verse_key: VerseKey) -> BayaanResult<bool> {
        verse_key.validate()?;
        let Some(mutex) = &self.matching_ayah else {
            return Ok(false);
        };
        let conn = lock_mutex(mutex, "matching-ayah")?;
        let key_str = verse_key.as_key_string();
        let count: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM similar_ayahs WHERE verse_key = ?1",
                [&key_str],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;
        Ok(count > 0)
    }

    /// Fast presence check for the `'phrases'` Actions Hub button (`mutashabihat.db`).
    pub fn has_shared_phrases(&self, verse_key: VerseKey) -> BayaanResult<bool> {
        verse_key.validate()?;
        let Some(mutex) = &self.mutashabihat else {
            return Ok(false);
        };
        let conn = lock_mutex(mutex, "mutashabihat")?;
        let key_str = verse_key.as_key_string();
        let count: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM phrase_verses WHERE verse_key = ?1",
                [&key_str],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;
        Ok(count > 0)
    }

    /// Returns recurring Shared Phrases (`'phrases'` screen from `mutashabihat.db`) including
    /// `phrases.count` (`total_occurrences`), completely separate from `matching-ayah.db`.
    ///
    /// Phrases, and the verses of each phrase, keep the dataset's order, as in RN.
    pub fn shared_phrases_for_verse(
        &self,
        verse_key: VerseKey,
    ) -> BayaanResult<Vec<SharedPhraseGroup>> {
        verse_key.validate()?;
        let Some(mutex) = &self.mutashabihat else {
            return Ok(Vec::new());
        };
        let conn = lock_mutex(mutex, "mutashabihat")?;
        let key_str = verse_key.as_key_string();

        let mut phrase_stmt = conn
            .prepare(
                "SELECT p.id, p.source_verse, p.source_from, p.source_to, p.surahs, p.ayahs, p.count
                   FROM phrase_verses pv
                   JOIN phrases p ON p.id = pv.phrase_id
                  WHERE pv.verse_key = ?1
                  GROUP BY p.id
                  ORDER BY MIN(pv.rowid)",
            )
            .map_err(map_sqlite_err)?;

        let phrase_rows = phrase_stmt
            .query_map([&key_str], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, i64>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut phrases = Vec::new();
        for row in phrase_rows {
            phrases.push(row.map_err(map_sqlite_err)?);
        }
        drop(phrase_stmt);

        let mut match_stmt = conn
            .prepare(
                "SELECT verse_key, word_from, word_to
                   FROM phrase_matches
                  WHERE phrase_id = ?1
                  ORDER BY rowid",
            )
            .map_err(map_sqlite_err)?;

        let mut groups = Vec::with_capacity(phrases.len());
        for (
            phrase_id_i,
            source_verse_str,
            source_from_i,
            source_to_i,
            surahs_i,
            ayahs_i,
            count_i,
        ) in phrases
        {
            let Ok(source_verse_key) = VerseKey::parse(&source_verse_str) else {
                continue;
            };
            let phrase_id = i64_to_u32(phrase_id_i, "phrases.id")?;
            let source_from = i64_to_u16(source_from_i, "phrases.source_from")?;
            let source_to = i64_to_u16(source_to_i, "phrases.source_to")?;
            let surahs_count = i64_to_u16(surahs_i, "phrases.surahs")?;
            let ayahs_count = i64_to_u16(ayahs_i, "phrases.ayahs")?;
            let total_occurrences = i64_to_u16(count_i, "phrases.count")?;

            let mut by_verse: Vec<(VerseKey, Vec<WordRange>)> = Vec::new();
            let mut verse_slots: HashMap<VerseKey, usize> = HashMap::new();
            let match_rows = match_stmt
                .query_map([phrase_id_i], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, i64>(1)?,
                        row.get::<_, i64>(2)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            for m_row in match_rows {
                let (vk_str, wf_i, wt_i) = m_row.map_err(map_sqlite_err)?;
                let Ok(vk) = VerseKey::parse(&vk_str) else {
                    continue;
                };
                let range = WordRange {
                    from: i64_to_u16(wf_i, "phrase_matches.word_from")?,
                    to: i64_to_u16(wt_i, "phrase_matches.word_to")?,
                };
                let slot = *verse_slots.entry(vk).or_insert_with(|| {
                    by_verse.push((vk, Vec::new()));
                    by_verse.len() - 1
                });
                by_verse[slot].1.push(range);
            }

            let matches = by_verse
                .into_iter()
                .map(|(matched_verse_key, word_ranges)| {
                    let matched_words_count: u16 = word_ranges
                        .iter()
                        .map(|r| r.to.saturating_sub(r.from).saturating_add(1))
                        .fold(0u16, u16::saturating_add);
                    SimilarVerseMatch {
                        matched_verse_key,
                        matched_words_count,
                        coverage: 100,
                        score: 100,
                        word_ranges,
                    }
                })
                .collect();

            groups.push(SharedPhraseGroup {
                phrase_id,
                source_verse_key,
                source_from,
                source_to,
                surahs_count,
                ayahs_count,
                total_occurrences,
                matches,
            });
        }
        Ok(groups)
    }

    /// Returns recurring Mutashabihat phrase groups referencing `verse_key` from `mutashabihat.db`.
    pub fn mutashabihat_for_verse(
        &self,
        verse_key: VerseKey,
    ) -> BayaanResult<Vec<SimilarVerseGroup>> {
        Ok(self
            .shared_phrases_for_verse(verse_key)?
            .into_iter()
            .map(|group| SimilarVerseGroup {
                source_verse_key: group.source_verse_key,
                phrase_id: Some(group.phrase_id),
                source_from: Some(group.source_from),
                source_to: Some(group.source_to),
                surahs_count: group.surahs_count,
                ayahs_count: group.ayahs_count,
                matches: group.matches,
            })
            .collect())
    }

    /// Unified similar-verses lookup combining `matching-ayah.db` (if present) and
    /// `mutashabihat.db` phrase clusters (if present).
    pub fn similar_verses_for_verse(
        &self,
        verse_key: VerseKey,
    ) -> BayaanResult<Vec<SimilarVerseGroup>> {
        verse_key.validate()?;
        let mut groups = Vec::new();

        let direct_matches = self.matching_ayahs_for_verse(verse_key, 0)?;
        if !direct_matches.is_empty() {
            let distinct_surahs: HashSet<u16> = direct_matches
                .iter()
                .map(|m| m.matched_verse_key.surah)
                .collect();
            groups.push(SimilarVerseGroup {
                source_verse_key: verse_key,
                phrase_id: None,
                source_from: None,
                source_to: None,
                surahs_count: distinct_surahs.len() as u16,
                ayahs_count: direct_matches.len() as u16,
                matches: direct_matches,
            });
        }

        groups.extend(self.mutashabihat_for_verse(verse_key)?);
        Ok(groups)
    }

    // ── Ayah Themes (`quran-themes.json`, else `ayah-themes.db`) ────────────

    /// Returns thematic ranges covering `verse_key`.
    ///
    /// The database path supports both QUL's production 1-based global ayah coordinates
    /// (`1..=6236` with `total_ayahs` span) and surah-relative `(ayah_from, ayah_to)` coordinates.
    pub fn themes_for_verse(&self, verse_key: VerseKey) -> BayaanResult<Vec<AyahTheme>> {
        verse_key.validate()?;
        let surah_themes = self.themes_for_surah(verse_key.surah)?;
        Ok(surah_themes
            .into_iter()
            .filter(|t| verse_key.ayah >= t.ayah_from && verse_key.ayah <= t.ayah_to)
            .collect())
    }

    /// Lists all thematic ranges in `surah` (1..=114), normalized to surah-relative ayahs.
    pub fn themes_for_surah(&self, surah: u16) -> BayaanResult<Vec<AyahTheme>> {
        let max_ayah = VerseKey::max_ayah_for_surah(surah)?;
        if let Some(json_themes) = &self.json_themes {
            return Ok(json_themes.get(&surah).cloned().unwrap_or_default());
        }
        let Some(mutex) = &self.ayah_themes else {
            return Ok(Vec::new());
        };
        let handle = lock_mutex(mutex, "ayah-themes")?;
        let surah_start_global = VerseKey::new(surah, 1)?.to_verse_index()? + 1;

        let mut stmt = handle
            .conn
            .prepare(
                "SELECT theme, ayah_from, ayah_to, keywords, total_ayahs
                   FROM themes
                  WHERE surah_number = ?1
                  ORDER BY ayah_from, ayah_to, theme",
            )
            .map_err(map_sqlite_err)?;

        let rows = stmt
            .query_map([i64::from(surah)], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, Option<String>>(3)?,
                    row.get::<_, i64>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut out = Vec::new();
        for row in rows {
            let (theme, raw_from_i, raw_to_i, keywords_opt, total_i) =
                row.map_err(map_sqlite_err)?;
            let raw_from = i64_to_u16(raw_from_i.max(1), "themes.ayah_from")?;
            let raw_to = i64_to_u16(raw_to_i.max(raw_from_i.max(1)), "themes.ayah_to")?;
            let total_ayahs = i64_to_u16(total_i.max(1), "themes.total_ayahs")?;

            let span_end_raw = raw_to.max(raw_from.saturating_add(total_ayahs.saturating_sub(1)));

            let (ayah_from, ayah_to) = if handle.uses_global_ayah_index {
                let rel_from = raw_from
                    .saturating_sub(surah_start_global)
                    .saturating_add(1)
                    .clamp(1, max_ayah);
                let rel_to = span_end_raw
                    .saturating_sub(surah_start_global)
                    .saturating_add(1)
                    .clamp(rel_from, max_ayah);
                (rel_from, rel_to)
            } else {
                let rel_from = raw_from.clamp(1, max_ayah);
                let rel_to = span_end_raw.clamp(rel_from, max_ayah);
                (rel_from, rel_to)
            };

            let keywords = keywords_opt
                .unwrap_or_default()
                .split(',')
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_owned)
                .collect();

            out.push(AyahTheme {
                theme,
                theme_ar: None,
                surah_number: surah,
                ayah_from,
                ayah_to,
                keywords,
                total_ayahs,
            });
        }
        Ok(out)
    }
}

fn read_sources(conn: &Connection) -> BayaanResult<Vec<WordStudySource>> {
    let mut stmt = conn
        .prepare(
            "SELECT id, ord, name_ar, name_en, author_ar, author_en, via_ar, via_en, url, version
               FROM sources
              ORDER BY ord, id",
        )
        .map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, i64>(0)?,
                row.get::<_, i64>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, String>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, String>(5)?,
                row.get::<_, String>(6)?,
                row.get::<_, String>(7)?,
                row.get::<_, String>(8)?,
                row.get::<_, String>(9)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, ord, name_ar, name_en, author_ar, author_en, via_ar, via_en, url, version) =
            row.map_err(map_sqlite_err)?;
        out.push(WordStudySource {
            id: i64_to_u32(id, "sources.id")?,
            ord: i64_to_u32(ord, "sources.ord")?,
            name_ar,
            name_en,
            author_ar,
            author_en,
            via_ar,
            via_en,
            url,
            version,
        });
    }
    Ok(out)
}

#[derive(Deserialize)]
struct ThemesFile {
    themes: Vec<ThemesFileEntry>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ThemesFileEntry {
    theme: String,
    surah: u16,
    ayah_from: u16,
    ayah_to: u16,
    total_ayahs: u16,
    #[serde(default)]
    keywords: Vec<String>,
}

/// Arabic titles keyed by the first verse of each passage (`"2:133"`).
#[derive(Deserialize)]
struct ArabicThemesFile {
    themes: HashMap<String, String>,
}

/// Loads `quran-themes.json` for the `ayah-themes.db` at `themes_db`, from the staged app layout
/// (`<root>/databases` + `<root>/data`), the development layout (`<root>/db` + `<root>/catalogs`)
/// or the same folder. `None` when there is no usable file, so that the database is used.
fn load_json_themes(themes_db: &Path) -> Option<HashMap<u16, Vec<AyahTheme>>> {
    let db_dir = themes_db.parent()?;
    let staged = db_dir.parent().and_then(|root| {
        ["data", "catalogs"]
            .iter()
            .find_map(|dir| read_json_themes(&root.join(dir)))
    });
    staged.or_else(|| read_json_themes(db_dir))
}

fn read_json_themes(dir: &Path) -> Option<HashMap<u16, Vec<AyahTheme>>> {
    let file: ThemesFile = read_json_file(&dir.join("quran-themes.json"))?;
    let mut arabic_titles = read_json_file::<ArabicThemesFile>(&dir.join("quran-themes.ar.json"))
        .map(|arabic| arabic.themes)
        .unwrap_or_default();

    let mut by_surah: HashMap<u16, Vec<AyahTheme>> = HashMap::new();
    for entry in file.themes {
        let first = VerseKey::new(entry.surah, entry.ayah_from).ok()?;
        let last = VerseKey::new(entry.surah, entry.ayah_to).ok()?;
        if last < first {
            return None;
        }
        let theme_ar = arabic_titles
            .remove(&first.as_key_string())
            .filter(|title| !title.trim().is_empty());
        by_surah.entry(entry.surah).or_default().push(AyahTheme {
            theme: entry.theme,
            theme_ar,
            surah_number: entry.surah,
            ayah_from: entry.ayah_from,
            ayah_to: entry.ayah_to,
            keywords: entry.keywords,
            total_ayahs: entry.total_ayahs,
        });
    }
    (!by_surah.is_empty()).then_some(by_surah)
}

fn read_json_file<T: serde::de::DeserializeOwned>(path: &Path) -> Option<T> {
    serde_json::from_slice(&std::fs::read(path).ok()?).ok()
}

fn detect_global_theme_indexing(conn: &Connection) -> BayaanResult<bool> {
    // Surah 2 has at most 286 ayahs (the longest surah in the Quran); any ayah_from > 286
    // proves the table stores 1-based global Quran verse indices (1..=6236).
    let count: i64 = conn
        .query_row(
            "SELECT COUNT(*) FROM themes WHERE ayah_from > 286",
            [],
            |row| row.get(0),
        )
        .map_err(map_sqlite_err)?;
    Ok(count > 0)
}

fn decode_rasm_notes(
    verse_key: VerseKey,
    word_from: u16,
    word_to: u16,
    imlaei: &str,
    reviewed: bool,
    json: &str,
) -> Vec<RasmNote> {
    let Ok(JsonValue::Array(rows)) = serde_json::from_str::<JsonValue>(json) else {
        return Vec::new();
    };
    let mut out = Vec::with_capacity(rows.len());
    for item in rows {
        let Some(arr) = item.as_array() else {
            continue;
        };
        if arr.len() < 6 {
            continue;
        }
        let Some(kind_code) = arr[0].as_str() else {
            continue;
        };
        let Some(kind) = RasmKind::from_code(kind_code) else {
            continue;
        };
        let (Some(standard), Some(mushaf)) = (arr[1].as_str(), arr[2].as_str()) else {
            continue;
        };
        let (mark_from, mark_to) = match (arr[3].as_i64(), arr[4].as_i64()) {
            (Some(f), Some(t)) if f >= 0 && t > f => {
                match (u32::try_from(f).ok(), u32::try_from(t).ok()) {
                    (Some(uf), Some(ut)) => (Some(uf), Some(ut)),
                    _ => (None, None),
                }
            }
            _ => (None, None),
        };
        let basis = arr[5]
            .as_str()
            .map(RasmBasis::from_code)
            .unwrap_or(RasmBasis::Unconfirmed);

        out.push(RasmNote {
            verse_key,
            word_from,
            word_to,
            imlaei: imlaei.to_owned(),
            kind,
            standard: standard.to_owned(),
            mushaf: mushaf.to_owned(),
            mark_from,
            mark_to,
            basis,
            reviewed,
        });
    }
    out
}

fn decode_word_ranges(json: &str) -> Vec<WordRange> {
    let Ok(JsonValue::Array(items)) = serde_json::from_str::<JsonValue>(json) else {
        return Vec::new();
    };
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let Some(pair) = item.as_array() else {
            continue;
        };
        if pair.len() < 2 {
            continue;
        }
        if let (Some(f), Some(t)) = (
            pair[0].as_u64().and_then(|n| u16::try_from(n).ok()),
            pair[1].as_u64().and_then(|n| u16::try_from(n).ok()),
        ) {
            out.push(WordRange { from: f, to: t });
        }
    }
    out
}
