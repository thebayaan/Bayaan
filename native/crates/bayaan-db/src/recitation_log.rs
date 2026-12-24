//! `RecitationLog` v4 persistence inside [`UserDb`] (Schema v3 migration).
//!
//! Strictly mirrors `origin/develop` `services/recitation/RecitationLogDatabase.ts` (v4):
//! - `recitation_takes`: one row per take (events JSON only — never audio).
//! - `recitation_take_ayat`: one row per ayah touched by a take (recited, flagged, peeked, stalled).
//! - `recitation_word_results`: `PRIMARY KEY (take_id, surah, ayah, word, added)` so an `'added'`
//!   extra-word mark before `(surah, ayah, word)` coexists beside the word's own judgment row.
//! - `recitation_dismissed_flags`: "I read it correctly" dismissed flags.
//!
//! Keeps `UserDb` strictly aligned with `origin/develop` — adds zero Reminders or new Khatmah tables.

use std::collections::HashMap;

use bayaan_models::{
    BayaanError, BayaanResult, RecitationAnalyticsSummary, RecitationAyahHistoryRow,
    RecitationMistakeKind, RecitationPurpose, RecitationShownFlag, RecitationTakeAyah,
    RecitationTakeFlag, RecitationTakePeek, RecitationTakeRecord, RecitationTakeStall,
    RecitationTakeSummary, RecitationWordResult, RecitationWordResultKind, VerseKey,
};
use rusqlite::{Connection, OptionalExtension, params};
use serde::Deserialize;

use crate::sqlite::{i64_to_u16, i64_to_u32, lock_mutex, map_sqlite_err};
use crate::user::UserDb;

/// Schema v3 migration: adds `RecitationLog` v4 tables to [`UserDb`].
pub(crate) fn run_v3_migration(conn: &mut Connection) -> BayaanResult<()> {
    let tx = conn.transaction().map_err(map_sqlite_err)?;
    tx.execute_batch(
        "CREATE TABLE IF NOT EXISTS recitation_takes (
            id TEXT PRIMARY KEY,
            purpose TEXT NOT NULL,
            started_at_ms INTEGER NOT NULL,
            ended_at_ms INTEGER NOT NULL,
            hidden INTEGER NOT NULL,
            stop_reason TEXT NOT NULL,
            ayat_count INTEGER NOT NULL,
            flag_count INTEGER NOT NULL,
            peek_count INTEGER NOT NULL,
            stall_count INTEGER NOT NULL,
            payload TEXT NOT NULL
         );
         CREATE INDEX IF NOT EXISTS idx_recitation_takes_started
            ON recitation_takes(started_at_ms);

         CREATE TABLE IF NOT EXISTS recitation_take_ayat (
            take_id TEXT NOT NULL,
            ordinal INTEGER NOT NULL,
            surah INTEGER NOT NULL,
            ayah INTEGER NOT NULL,
            recited INTEGER NOT NULL,
            hidden INTEGER NOT NULL,
            flags INTEGER NOT NULL,
            peeks INTEGER NOT NULL,
            stalls INTEGER NOT NULL,
            recited_at_ms INTEGER NOT NULL,
            PRIMARY KEY (take_id, ordinal),
            FOREIGN KEY (take_id) REFERENCES recitation_takes(id) ON DELETE CASCADE
         );
         CREATE INDEX IF NOT EXISTS idx_recitation_take_ayat_verse
            ON recitation_take_ayat(surah, ayah, recited_at_ms);

         CREATE TABLE IF NOT EXISTS recitation_word_results (
            take_id TEXT NOT NULL,
            surah INTEGER NOT NULL,
            ayah INTEGER NOT NULL,
            word INTEGER NOT NULL,
            result TEXT NOT NULL,
            kind TEXT,
            hidden INTEGER NOT NULL,
            at_ms INTEGER NOT NULL,
            added INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (take_id, surah, ayah, word, added),
            FOREIGN KEY (take_id) REFERENCES recitation_takes(id) ON DELETE CASCADE
         );
         CREATE INDEX IF NOT EXISTS idx_recitation_word_results_word
            ON recitation_word_results(surah, ayah, word, at_ms);
         CREATE INDEX IF NOT EXISTS idx_recitation_word_results_result
            ON recitation_word_results(result, at_ms);

         CREATE TABLE IF NOT EXISTS recitation_dismissed_flags (
            key TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            surah INTEGER NOT NULL,
            ayah INTEGER NOT NULL,
            word INTEGER NOT NULL,
            dismissed_at_ms INTEGER NOT NULL
         );

         PRAGMA user_version = 3;",
    )
    .map_err(map_sqlite_err)?;
    tx.commit().map_err(map_sqlite_err)?;
    Ok(())
}

#[derive(Debug, Clone)]
struct AyahTally {
    surah: u16,
    ayah: u16,
    recited: bool,
    flags: u32,
    peeks: u32,
    stalls: u32,
}

fn get_or_insert_tally<'a>(
    order: &mut Vec<(u16, u16)>,
    map: &'a mut HashMap<(u16, u16), AyahTally>,
    surah: u16,
    ayah: u16,
) -> &'a mut AyahTally {
    let key = (surah, ayah);
    map.entry(key).or_insert_with(|| {
        order.push(key);
        AyahTally {
            surah,
            ayah,
            recited: false,
            flags: 0,
            peeks: 0,
            stalls: 0,
        }
    })
}

/// Computes one tally per ayah touched by `take` (recited ayat first, in insertion order),
/// matching `RecitationLogDatabase.ts::tallyAyat`.
fn tally_ayat(take: &RecitationTakeRecord) -> Vec<AyahTally> {
    let mut order: Vec<(u16, u16)> = Vec::new();
    let mut map: HashMap<(u16, u16), AyahTally> = HashMap::new();

    for a in &take.ayat {
        get_or_insert_tally(&mut order, &mut map, a.surah, a.ayah).recited = true;
    }
    for f in &take.flags {
        let entry = get_or_insert_tally(&mut order, &mut map, f.surah, f.ayah);
        entry.flags = entry.flags.saturating_add(1);
    }
    for p in &take.peeks {
        let entry = get_or_insert_tally(&mut order, &mut map, p.surah, p.ayah);
        entry.peeks = entry.peeks.saturating_add(1);
    }
    for s in &take.stalls {
        let entry = get_or_insert_tally(&mut order, &mut map, s.surah, s.ayah);
        entry.stalls = entry.stalls.saturating_add(1);
    }

    order
        .into_iter()
        .filter_map(|key| map.remove(&key))
        .collect()
}

// ── React Native payloads (`services/recitation/take.ts`) ───────────────────

/// `TakeRecord` as `RecitationLogDatabase.recordTake` saved it. The import keeps that JSON as it
/// was, so it is decoded here.
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RnTake {
    id: String,
    purpose: RecitationPurpose,
    started_at: i64,
    ended_at: i64,
    hidden: bool,
    expected: Option<serde_json::Value>,
    stop_reason: String,
    ayat: Vec<RecitationTakeAyah>,
    flags: Vec<RecitationTakeFlag>,
    peeks: Vec<RnPeek>,
    stalls: Vec<RnStall>,
    /// Absent on takes saved before word results.
    #[serde(default)]
    words: Vec<RnWord>,
}

#[derive(Deserialize)]
struct RnPeek {
    surah: u16,
    ayah: u16,
    kind: String,
    at: i64,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RnStall {
    surah: u16,
    ayah: u16,
    word_index: u16,
    ms: u64,
    at: i64,
}

#[derive(Deserialize)]
struct RnWord {
    surah: u16,
    ayah: u16,
    word: u16,
    result: RecitationWordResultKind,
    kind: Option<RecitationMistakeKind>,
    hidden: bool,
    at: i64,
}

impl From<RnTake> for RecitationTakeRecord {
    fn from(take: RnTake) -> Self {
        let take_id = take.id.clone();
        Self {
            id: take.id,
            purpose: take.purpose,
            started_at_ms: take.started_at,
            ended_at_ms: take.ended_at,
            hidden: take.hidden,
            stop_reason: take.stop_reason,
            expected_json: take.expected.map(|v| v.to_string()),
            ayat: take.ayat,
            flags: take.flags,
            peeks: take
                .peeks
                .into_iter()
                .map(|p| RecitationTakePeek {
                    surah: p.surah,
                    ayah: p.ayah,
                    kind: p.kind,
                    at_ms: p.at,
                })
                .collect(),
            stalls: take
                .stalls
                .into_iter()
                .map(|s| RecitationTakeStall {
                    surah: s.surah,
                    ayah: s.ayah,
                    word_index: s.word_index,
                    duration_ms: s.ms,
                    at_ms: s.at,
                })
                .collect(),
            words: take
                .words
                .into_iter()
                .map(|w| RecitationWordResult {
                    take_id: take_id.clone(),
                    surah: w.surah,
                    ayah: w.ayah,
                    word: w.word,
                    result: w.result,
                    kind: w.kind,
                    hidden: w.hidden,
                    at_ms: w.at,
                    added: w.kind == Some(RecitationMistakeKind::Added),
                })
                .collect(),
        }
    }
}

/// Decodes `recitation_takes.payload`, written by this app or imported from the React Native app.
fn decode_take_payload(json: &str) -> serde_json::Result<RecitationTakeRecord> {
    serde_json::from_str::<RecitationTakeRecord>(json).or_else(|native_err| {
        serde_json::from_str::<RnTake>(json)
            .map(Into::into)
            .map_err(|_| native_err)
    })
}

impl UserDb {
    /// Persists a finished recitation take atomically.
    ///
    /// Matches `RecitationLogDatabase.recordTake`: takes that touched zero ayat (no recited
    /// ayat, flags, peeks, or stalls) are dropped and return `Ok(false)`.
    pub fn record_recitation_take(&self, take: &RecitationTakeRecord) -> BayaanResult<bool> {
        if take.id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "recitation take id cannot be empty".to_owned(),
            });
        }
        let tallies = tally_ayat(take);
        if tallies.is_empty() {
            return Ok(false);
        }

        // Canonicalize `added` flag on embedded words so payload JSON and `word_results` agree.
        let mut normalized = take.clone();
        for w in &mut normalized.words {
            if w.kind == Some(RecitationMistakeKind::Added) {
                w.added = true;
            }
            if w.take_id.is_empty() {
                w.take_id = normalized.id.clone();
            }
        }

        let payload_json =
            serde_json::to_string(&normalized).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to serialize RecitationTakeRecord: {e}"),
            })?;

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        tx.execute(
            "INSERT OR REPLACE INTO recitation_takes (
                id, purpose, started_at_ms, ended_at_ms, hidden, stop_reason,
                ayat_count, flag_count, peek_count, stall_count, payload
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
            params![
                &normalized.id,
                normalized.purpose.as_str(),
                normalized.started_at_ms,
                normalized.ended_at_ms,
                if normalized.hidden { 1i64 } else { 0i64 },
                &normalized.stop_reason,
                i64::try_from(normalized.ayat.len()).unwrap_or(i64::MAX),
                i64::try_from(normalized.flags.len()).unwrap_or(i64::MAX),
                i64::try_from(normalized.peeks.len()).unwrap_or(i64::MAX),
                i64::try_from(normalized.stalls.len()).unwrap_or(i64::MAX),
                payload_json,
            ],
        )
        .map_err(map_sqlite_err)?;

        tx.execute(
            "DELETE FROM recitation_take_ayat WHERE take_id = ?1",
            [&normalized.id],
        )
        .map_err(map_sqlite_err)?;
        for (ordinal, t) in tallies.iter().enumerate() {
            tx.execute(
                "INSERT INTO recitation_take_ayat (
                    take_id, ordinal, surah, ayah, recited, hidden,
                    flags, peeks, stalls, recited_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                params![
                    &normalized.id,
                    i64::try_from(ordinal).unwrap_or(i64::MAX),
                    i64::from(t.surah),
                    i64::from(t.ayah),
                    if t.recited { 1i64 } else { 0i64 },
                    if normalized.hidden { 1i64 } else { 0i64 },
                    i64::from(t.flags),
                    i64::from(t.peeks),
                    i64::from(t.stalls),
                    normalized.started_at_ms,
                ],
            )
            .map_err(map_sqlite_err)?;
        }

        tx.execute(
            "DELETE FROM recitation_word_results WHERE take_id = ?1",
            [&normalized.id],
        )
        .map_err(map_sqlite_err)?;
        for w in &normalized.words {
            let added_flag = if w.added || w.kind == Some(RecitationMistakeKind::Added) {
                1i64
            } else {
                0i64
            };
            tx.execute(
                "INSERT OR REPLACE INTO recitation_word_results (
                    take_id, surah, ayah, word, result, kind, hidden, at_ms, added
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                params![
                    &normalized.id,
                    i64::from(w.surah),
                    i64::from(w.ayah),
                    i64::from(w.word),
                    w.result.as_str(),
                    w.kind.map(RecitationMistakeKind::as_str),
                    if w.hidden { 1i64 } else { 0i64 },
                    w.at_ms,
                    added_flag,
                ],
            )
            .map_err(map_sqlite_err)?;
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(true)
    }

    /// Lists recent recitation takes, newest first (`RecitationLogDatabase.recentTakes`).
    pub fn list_recitation_takes(&self, limit: u32) -> BayaanResult<Vec<RecitationTakeSummary>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, purpose, started_at_ms, ended_at_ms, hidden,
                            ayat_count, flag_count, peek_count, stall_count
                       FROM recitation_takes
                      ORDER BY started_at_ms DESC, id DESC
                      LIMIT ?1",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([i64::from(limit.max(1))], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                        row.get::<_, i64>(4)?,
                        row.get::<_, i64>(5)?,
                        row.get::<_, i64>(6)?,
                        row.get::<_, i64>(7)?,
                        row.get::<_, i64>(8)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            let mut out = Vec::new();
            for row in rows {
                let (
                    id,
                    purpose_str,
                    started_at_ms,
                    ended_at_ms,
                    hidden_i,
                    ayat_i,
                    flag_i,
                    peek_i,
                    stall_i,
                ) = row.map_err(map_sqlite_err)?;
                out.push(RecitationTakeSummary {
                    id,
                    purpose: RecitationPurpose::parse(&purpose_str)
                        .unwrap_or(RecitationPurpose::Follow),
                    started_at_ms,
                    ended_at_ms,
                    hidden: hidden_i != 0,
                    ayat_count: i64_to_u32(ayat_i.max(0), "recitation_takes.ayat_count")?,
                    flag_count: i64_to_u32(flag_i.max(0), "recitation_takes.flag_count")?,
                    peek_count: i64_to_u32(peek_i.max(0), "recitation_takes.peek_count")?,
                    stall_count: i64_to_u32(stall_i.max(0), "recitation_takes.stall_count")?,
                });
            }
            Ok(out)
        })
    }

    /// Loads one complete recitation take by `take_id` (`RecitationLogDatabase.getTake`).
    pub fn get_recitation_take(&self, take_id: &str) -> BayaanResult<Option<RecitationTakeRecord>> {
        self.with_read_conn(|conn| {
            let payload: Option<String> = conn
                .query_row(
                    "SELECT payload FROM recitation_takes WHERE id = ?1",
                    [take_id],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            let Some(json) = payload else {
                return Ok(None);
            };
            let record: RecitationTakeRecord =
                decode_take_payload(&json).map_err(|e| BayaanError::SerializationError {
                    message: format!("failed to decode RecitationTakeRecord '{take_id}': {e}"),
                })?;
            Ok(Some(record))
        })
    }

    /// Returns every take that started at or after `since_ms`, oldest first
    /// (`RecitationLogDatabase.takesSince`).
    pub fn recitation_takes_since(&self, since_ms: i64) -> BayaanResult<Vec<RecitationTakeRecord>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT payload
                       FROM recitation_takes
                      WHERE started_at_ms >= ?1
                      ORDER BY started_at_ms ASC, id ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([since_ms], |row| row.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row in rows {
                let json = row.map_err(map_sqlite_err)?;
                let record: RecitationTakeRecord =
                    decode_take_payload(&json).map_err(|e| BayaanError::SerializationError {
                        message: format!("failed to decode RecitationTakeRecord: {e}"),
                    })?;
                out.push(record);
            }
            Ok(out)
        })
    }

    /// Returns every take that touched `(surah, ayah)`, newest first
    /// (`RecitationLogDatabase.ayahHistory`).
    pub fn get_ayah_recitation_history(
        &self,
        surah: u16,
        ayah: u16,
        limit: u32,
    ) -> BayaanResult<Vec<RecitationAyahHistoryRow>> {
        let _ = VerseKey::new(surah, ayah)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT take_id, recited_at_ms, recited, hidden, flags, peeks, stalls
                       FROM recitation_take_ayat
                      WHERE surah = ?1 AND ayah = ?2
                      ORDER BY recited_at_ms DESC, take_id DESC
                      LIMIT ?3",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map(
                    params![i64::from(surah), i64::from(ayah), i64::from(limit.max(1))],
                    |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, i64>(5)?,
                            row.get::<_, i64>(6)?,
                        ))
                    },
                )
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row in rows {
                let (take_id, recited_at_ms, recited_i, hidden_i, flags_i, peeks_i, stalls_i) =
                    row.map_err(map_sqlite_err)?;
                out.push(RecitationAyahHistoryRow {
                    take_id,
                    recited_at_ms,
                    recited: recited_i != 0,
                    hidden: hidden_i != 0,
                    flags: i64_to_u32(flags_i.max(0), "recitation_take_ayat.flags")?,
                    peeks: i64_to_u32(peeks_i.max(0), "recitation_take_ayat.peeks")?,
                    stalls: i64_to_u32(stalls_i.max(0), "recitation_take_ayat.stalls")?,
                });
            }
            Ok(out)
        })
    }

    /// Returns every mistake marked across takes, newest first (`RecitationLogDatabase.mistakes`).
    ///
    /// When `include_corrected` is `true`, includes both `'mistake'` and `'corrected'` rows.
    pub fn list_recitation_mistakes(
        &self,
        include_corrected: bool,
        limit: Option<u32>,
    ) -> BayaanResult<Vec<RecitationWordResult>> {
        if limit == Some(0) {
            return Ok(Vec::new());
        }
        self.with_read_conn(|conn| {
            let sql = if include_corrected {
                "SELECT take_id, surah, ayah, word, result, kind, hidden, at_ms, added
                   FROM recitation_word_results
                  WHERE result IN ('mistake', 'corrected')
                  ORDER BY at_ms DESC, take_id DESC, word ASC, added ASC
                  LIMIT ?1"
            } else {
                "SELECT take_id, surah, ayah, word, result, kind, hidden, at_ms, added
                   FROM recitation_word_results
                  WHERE result = 'mistake'
                  ORDER BY at_ms DESC, take_id DESC, word ASC, added ASC
                  LIMIT ?1"
            };
            let limit_i = limit.map_or(-1i64, i64::from);
            let mut stmt = conn.prepare(sql).map_err(map_sqlite_err)?;
            read_word_results(&mut stmt, [limit_i])
        })
    }

    /// Returns every judged word of `(surah, ayah)`, oldest first (`RecitationLogDatabase.wordResults`).
    pub fn get_recitation_word_results(
        &self,
        surah: u16,
        ayah: u16,
    ) -> BayaanResult<Vec<RecitationWordResult>> {
        let _ = VerseKey::new(surah, ayah)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT take_id, surah, ayah, word, result, kind, hidden, at_ms, added
                       FROM recitation_word_results
                      WHERE surah = ?1 AND ayah = ?2
                      ORDER BY at_ms ASC, word ASC, added ASC",
                )
                .map_err(map_sqlite_err)?;
            read_word_results(&mut stmt, params![i64::from(surah), i64::from(ayah)])
        })
    }

    /// Dismisses a marked word (or its coexisting `added` extra-word mark) in both
    /// `recitation_word_results` and `recitation_takes.payload` atomically
    /// (`RecitationLogDatabase.dismissWord`).
    pub fn dismiss_recitation_word(
        &self,
        take_id: &str,
        surah: u16,
        ayah: u16,
        word: u16,
        added: bool,
    ) -> BayaanResult<bool> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let updated = tx
            .execute(
                "UPDATE recitation_word_results
                    SET result = 'dismissed'
                  WHERE take_id = ?1 AND surah = ?2 AND ayah = ?3 AND word = ?4 AND added = ?5",
                params![
                    take_id,
                    i64::from(surah),
                    i64::from(ayah),
                    i64::from(word),
                    if added { 1i64 } else { 0i64 },
                ],
            )
            .map_err(map_sqlite_err)?;

        let payload: Option<String> = tx
            .query_row(
                "SELECT payload FROM recitation_takes WHERE id = ?1",
                [take_id],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?;

        if let Some(json) = payload {
            let mut take: RecitationTakeRecord =
                decode_take_payload(&json).map_err(|e| BayaanError::SerializationError {
                    message: format!("failed to decode RecitationTakeRecord '{take_id}': {e}"),
                })?;
            for w in &mut take.words {
                let is_added = w.added || w.kind == Some(RecitationMistakeKind::Added);
                if w.surah == surah && w.ayah == ayah && w.word == word && is_added == added {
                    w.result = RecitationWordResultKind::Dismissed;
                }
            }
            let updated_json =
                serde_json::to_string(&take).map_err(|e| BayaanError::SerializationError {
                    message: format!("failed to re-encode RecitationTakeRecord '{take_id}': {e}"),
                })?;
            tx.execute(
                "UPDATE recitation_takes SET payload = ?1 WHERE id = ?2",
                params![updated_json, take_id],
            )
            .map_err(map_sqlite_err)?;
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }

    /// Remembers that the reader dismissed a shown flag ("I read it correctly").
    pub fn dismiss_recitation_flag(
        &self,
        flag: &RecitationShownFlag,
        dismissed_at_ms: i64,
    ) -> BayaanResult<()> {
        let key = if flag.key.is_empty() {
            RecitationShownFlag::build_key(&flag.kind, flag.surah, flag.ayah, flag.word)
        } else {
            flag.key.clone()
        };
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT OR REPLACE INTO recitation_dismissed_flags (
                key, kind, surah, ayah, word, dismissed_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            params![
                key,
                &flag.kind,
                i64::from(flag.surah),
                i64::from(flag.ayah),
                i64::from(flag.word),
                dismissed_at_ms,
            ],
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Returns all dismissed flag keys (`RecitationLogDatabase.dismissedKeys`).
    pub fn list_dismissed_recitation_flags(&self) -> BayaanResult<Vec<String>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare("SELECT key FROM recitation_dismissed_flags ORDER BY key ASC")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| row.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row in rows {
                out.push(row.map_err(map_sqlite_err)?);
            }
            Ok(out)
        })
    }

    /// Computes offline recitation analytics & session summary metrics over persisted takes
    /// (optionally filtered to takes started at or after `since_ms`).
    pub fn get_recitation_analytics_summary(
        &self,
        since_ms: Option<i64>,
    ) -> BayaanResult<RecitationAnalyticsSummary> {
        let floor_ms = since_ms.unwrap_or(i64::MIN);
        self.with_read_conn(|conn| {
            let (
                total_takes,
                follow_takes,
                identify_takes,
                practice_takes,
                total_duration_ms,
                total_ayat_recited,
                total_peeks,
                total_stalls,
            ) = conn
                .query_row(
                    "SELECT
                        COUNT(*),
                        COALESCE(SUM(CASE WHEN purpose = 'follow' THEN 1 ELSE 0 END), 0),
                        COALESCE(SUM(CASE WHEN purpose = 'identify' THEN 1 ELSE 0 END), 0),
                        COALESCE(SUM(CASE WHEN purpose = 'practice' THEN 1 ELSE 0 END), 0),
                        COALESCE(SUM(MAX(0, ended_at_ms - started_at_ms)), 0),
                        COALESCE(SUM(ayat_count), 0),
                        COALESCE(SUM(peek_count), 0),
                        COALESCE(SUM(stall_count), 0)
                       FROM recitation_takes
                      WHERE started_at_ms >= ?1",
                    [floor_ms],
                    |row| {
                        Ok((
                            row.get::<_, i64>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, i64>(5)?,
                            row.get::<_, i64>(6)?,
                            row.get::<_, i64>(7)?,
                        ))
                    },
                )
                .map_err(map_sqlite_err)?;

            let unique_ayat_recited: i64 = conn
                .query_row(
                    "SELECT COUNT(*) FROM (
                        SELECT DISTINCT ta.surah, ta.ayah
                          FROM recitation_take_ayat ta
                          JOIN recitation_takes t ON t.id = ta.take_id
                         WHERE ta.recited = 1 AND t.started_at_ms >= ?1
                     )",
                    [floor_ms],
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;

            let (
                total_words_judged,
                correct_words,
                mistake_words,
                corrected_words,
                dismissed_words,
                added_word_mistakes,
            ) = conn
                .query_row(
                    "SELECT
                        COUNT(*),
                        COALESCE(SUM(CASE WHEN wr.result = 'correct' THEN 1 ELSE 0 END), 0),
                        COALESCE(SUM(CASE WHEN wr.result = 'mistake' THEN 1 ELSE 0 END), 0),
                        COALESCE(SUM(CASE WHEN wr.result = 'corrected' THEN 1 ELSE 0 END), 0),
                        COALESCE(SUM(CASE WHEN wr.result = 'dismissed' THEN 1 ELSE 0 END), 0),
                        COALESCE(SUM(CASE WHEN wr.added = 1 AND wr.result IN ('mistake', 'corrected') THEN 1 ELSE 0 END), 0)
                       FROM recitation_word_results wr
                       JOIN recitation_takes t ON t.id = wr.take_id
                      WHERE t.started_at_ms >= ?1",
                    [floor_ms],
                    |row| {
                        Ok((
                            row.get::<_, i64>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, i64>(5)?,
                        ))
                    },
                )
                .map_err(map_sqlite_err)?;

            let dismissed_flags_count: i64 = conn
                .query_row(
                    "SELECT COUNT(*) FROM recitation_dismissed_flags",
                    [],
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;

            let accuracy_denom = (correct_words + mistake_words + corrected_words).max(0);
            let accuracy_percent = if accuracy_denom == 0 {
                100.0
            } else {
                ((correct_words + corrected_words) as f64 / accuracy_denom as f64 * 100.0) as f32
            };

            Ok(RecitationAnalyticsSummary {
                total_takes: i64_to_u32(total_takes.max(0), "analytics.total_takes")?,
                follow_takes: i64_to_u32(follow_takes.max(0), "analytics.follow_takes")?,
                identify_takes: i64_to_u32(identify_takes.max(0), "analytics.identify_takes")?,
                practice_takes: i64_to_u32(practice_takes.max(0), "analytics.practice_takes")?,
                total_duration_ms: u64::try_from(total_duration_ms.max(0)).unwrap_or(0),
                total_ayat_recited: i64_to_u32(
                    total_ayat_recited.max(0),
                    "analytics.total_ayat_recited",
                )?,
                unique_ayat_recited: i64_to_u32(
                    unique_ayat_recited.max(0),
                    "analytics.unique_ayat_recited",
                )?,
                total_words_judged: i64_to_u32(
                    total_words_judged.max(0),
                    "analytics.total_words_judged",
                )?,
                correct_words: i64_to_u32(correct_words.max(0), "analytics.correct_words")?,
                mistake_words: i64_to_u32(mistake_words.max(0), "analytics.mistake_words")?,
                corrected_words: i64_to_u32(corrected_words.max(0), "analytics.corrected_words")?,
                dismissed_words: i64_to_u32(dismissed_words.max(0), "analytics.dismissed_words")?,
                added_word_mistakes: i64_to_u32(
                    added_word_mistakes.max(0),
                    "analytics.added_word_mistakes",
                )?,
                accuracy_percent,
                total_peeks: i64_to_u32(total_peeks.max(0), "analytics.total_peeks")?,
                total_stalls: i64_to_u32(total_stalls.max(0), "analytics.total_stalls")?,
                dismissed_flags_count: i64_to_u32(
                    dismissed_flags_count.max(0),
                    "analytics.dismissed_flags_count",
                )?,
            })
        })
    }

    /// Deletes all recitation takes, per-ayah rows, word results, and dismissed flags
    /// (`RecitationLogDatabase.clearHistory`).
    pub fn clear_recitation_history(&self) -> BayaanResult<()> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        tx.execute_batch(
            "DELETE FROM recitation_take_ayat;
             DELETE FROM recitation_word_results;
             DELETE FROM recitation_takes;
             DELETE FROM recitation_dismissed_flags;",
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }
}

fn read_word_results<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<RecitationWordResult>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, i64>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, Option<String>>(5)?,
                row.get::<_, i64>(6)?,
                row.get::<_, i64>(7)?,
                row.get::<_, i64>(8)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (take_id, surah_i, ayah_i, word_i, result_str, kind_opt, hidden_i, at_ms, added_i) =
            row.map_err(map_sqlite_err)?;
        out.push(RecitationWordResult {
            take_id,
            surah: i64_to_u16(surah_i.max(1), "recitation_word_results.surah")?,
            ayah: i64_to_u16(ayah_i.max(1), "recitation_word_results.ayah")?,
            word: i64_to_u16(word_i.max(0), "recitation_word_results.word")?,
            result: RecitationWordResultKind::parse(&result_str)
                .unwrap_or(RecitationWordResultKind::Unclear),
            kind: kind_opt.as_deref().and_then(RecitationMistakeKind::parse),
            hidden: hidden_i != 0,
            at_ms,
            added: added_i != 0,
        });
    }
    Ok(out)
}
