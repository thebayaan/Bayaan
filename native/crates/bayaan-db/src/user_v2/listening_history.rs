//! Listening history and resume-last.

use crate::sqlite::{i64_to_u16, i64_to_u32, i64_to_u64_clamped, lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use crate::user_migrate::{RECITER_MERGES, canonical_reciter_id};
use bayaan_models::{BayaanError, BayaanResult, VerseKey};
use rusqlite::{Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

/// Preference holding RN's `dismissedKey` (`"reciter:surah"`): the catalogue track that was in the
/// player when the user cleared Continue Listening or removed the track's card. Set until another
/// track reports or a new play starts. A JSON list of keys when more than one track was loaded,
/// such as a paused surah under the mushaf player; the engine notes those before it clears.
const DISMISSED_RECITATION_PREFERENCE_KEY: &str = "player.recently_played_dismissed_key";

// ── Listening History ───────────────────────────────────────────────────────

/// Persisted audio listening entry supporting resume-last across reciters, surahs, and uploads.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ListeningHistoryEntry {
    pub id: String,
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    /// Surah number (`1..=114`), or `None` for non-surah user uploads (`"other"`).
    pub surah_number: Option<u16>,
    pub position_ms: u64,
    pub duration_ms: u64,
    pub is_user_upload: bool,
    pub user_recitation_id: Option<String>,
    pub title_override: Option<String>,
    pub artist_override: Option<String>,
    pub play_count: u32,
    pub updated_at_ms: i64,
}

impl UserDb {
    // ── Listening History ───────────────────────────────────────────────────

    /// Records a listening history entry: a new play when `increment_plays` is true, otherwise a
    /// position report from the track in the player.
    ///
    /// Rows are one per recitation: (reciter, rewayah, surah), or the upload. Callers and the RN
    /// import build ids differently, so an existing row of the same recitation is updated and takes
    /// `entry.id`, and duplicates stored earlier are merged into it. As in RN's
    /// `recentlyPlayedStore.ts`:
    /// - a position report never brings back a card the user removed or cleared; a new play does,
    ///   and so does a report after another track has reported;
    /// - a position report of an upload only updates the row that its play created, in place.
    pub fn record_listening_history(
        &self,
        entry: &ListeningHistoryEntry,
        increment_plays: bool,
    ) -> BayaanResult<()> {
        self.write_listening_history(entry, increment_plays, false)
    }

    /// `keep_stored_id`: an existing row of the recitation keeps its id instead of taking `entry.id`.
    fn write_listening_history(
        &self,
        entry: &ListeningHistoryEntry,
        increment_plays: bool,
        keep_stored_id: bool,
    ) -> BayaanResult<()> {
        if let Some(s) = entry.surah_number {
            let _ = VerseKey::max_ayah_for_surah(s)?;
        }
        let pos_i = i64::try_from(entry.position_ms).unwrap_or(i64::MAX);
        let dur_i = i64::try_from(entry.duration_ms).unwrap_or(i64::MAX);
        let upload_id = history_upload_id(entry);
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let stored = same_recitation_rows(&tx, entry)?;
        if increment_plays {
            set_dismissed_recitations(&tx, &[])?;
        } else {
            let dismissed = dismissed_recitations(&tx)?;
            if !dismissed.is_empty() {
                if history_recitation_key(entry).is_none_or(|key| !dismissed.contains(&key)) {
                    set_dismissed_recitations(&tx, &[])?;
                } else if stored.is_empty() {
                    return Ok(());
                }
            }
            if upload_id.is_some() && stored.is_empty() {
                return tx.commit().map_err(map_sqlite_err);
            }
        }

        let mut row_id = entry.id.as_str();
        if let Some((newest, older)) = stored.split_first() {
            if keep_stored_id {
                row_id = &newest.id;
            }
            merge_history_rows(&tx, newest, older, row_id)?;
        }

        let sql = if increment_plays {
            "INSERT INTO listening_history (
                id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                is_user_upload, user_recitation_id, title_override, artist_override,
                play_count, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)
             ON CONFLICT(id) DO UPDATE SET
                reciter_id = excluded.reciter_id,
                rewayat_id = excluded.rewayat_id,
                surah_number = excluded.surah_number,
                position_ms = excluded.position_ms,
                duration_ms = CASE WHEN excluded.duration_ms > 0 THEN excluded.duration_ms ELSE listening_history.duration_ms END,
                is_user_upload = excluded.is_user_upload,
                user_recitation_id = excluded.user_recitation_id,
                title_override = COALESCE(excluded.title_override, listening_history.title_override),
                artist_override = COALESCE(excluded.artist_override, listening_history.artist_override),
                play_count = listening_history.play_count + 1,
                updated_at_ms = excluded.updated_at_ms"
        } else {
            "INSERT INTO listening_history (
                id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                is_user_upload, user_recitation_id, title_override, artist_override,
                play_count, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)
             ON CONFLICT(id) DO UPDATE SET
                reciter_id = excluded.reciter_id,
                rewayat_id = excluded.rewayat_id,
                surah_number = excluded.surah_number,
                position_ms = excluded.position_ms,
                duration_ms = CASE WHEN excluded.duration_ms > 0 THEN excluded.duration_ms ELSE listening_history.duration_ms END,
                is_user_upload = excluded.is_user_upload,
                user_recitation_id = excluded.user_recitation_id,
                title_override = COALESCE(excluded.title_override, listening_history.title_override),
                artist_override = COALESCE(excluded.artist_override, listening_history.artist_override),
                updated_at_ms = CASE WHEN excluded.is_user_upload = 1 THEN listening_history.updated_at_ms ELSE excluded.updated_at_ms END"
        };

        tx.execute(
            sql,
            (
                row_id,
                &entry.reciter_id,
                entry.rewayat_id.as_deref().unwrap_or(""),
                i64::from(entry.surah_number.unwrap_or(0)),
                pos_i,
                dur_i,
                if entry.is_user_upload { 1i64 } else { 0i64 },
                entry.user_recitation_id.as_deref(),
                entry.title_override.as_deref(),
                entry.artist_override.as_deref(),
                i64::from(entry.play_count.max(1)),
                entry.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)
    }

    /// Entries saved while the phone's clock was ahead would stay the most recent ones until that
    /// time has come. They keep their order and move to just before `now_ms`.
    pub fn settle_listening_history_from_the_future(&self, now_ms: i64) -> BayaanResult<()> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let ahead: Vec<String> = {
            let mut stmt = conn
                .prepare(
                    "SELECT id FROM listening_history WHERE updated_at_ms > ?1
                      ORDER BY updated_at_ms DESC, id",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([now_ms], |row| row.get(0))
                .map_err(map_sqlite_err)?;
            rows.collect::<Result<_, _>>().map_err(map_sqlite_err)?
        };
        if ahead.is_empty() {
            return Ok(());
        }
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        for (id, before_now_ms) in ahead.iter().zip(1i64..) {
            tx.execute(
                "UPDATE listening_history SET updated_at_ms = ?1 WHERE id = ?2",
                (now_ms - before_now_ms, id),
            )
            .map_err(map_sqlite_err)?;
        }
        tx.commit().map_err(map_sqlite_err)
    }

    /// Convenience helper updating playback position for a standard `(reciter_id, rewayat_id, surah)`.
    pub fn update_listening_position(
        &self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
        surah_number: u16,
        position_ms: u64,
        duration_ms: u64,
        updated_at_ms: i64,
    ) -> BayaanResult<()> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        let id = format!("{}:{}:{surah_number}", reciter_id, rewayat_id.unwrap_or(""));
        self.write_listening_history(
            &ListeningHistoryEntry {
                id,
                reciter_id: reciter_id.to_owned(),
                rewayat_id: rewayat_id.map(str::to_owned),
                surah_number: Some(surah_number),
                position_ms,
                duration_ms,
                is_user_upload: false,
                user_recitation_id: None,
                title_override: None,
                artist_override: None,
                play_count: 1,
                updated_at_ms,
            },
            false,
            true,
        )
    }

    /// Returns the most recently listened track for "Resume Last" playback.
    pub fn last_listened(&self) -> BayaanResult<Option<ListeningHistoryEntry>> {
        let mut items = self.list_listening_history(1)?;
        Ok(items.pop())
    }

    /// Lists the Continue Listening cards, most recent first: the newest entry of each reciter and
    /// of each upload (`recentlyPlayedStore.ts`: one card per reciter). Entries that name no
    /// recitation are left out.
    pub fn list_recent_listening_cards(
        &self,
        limit: u32,
    ) -> BayaanResult<Vec<ListeningHistoryEntry>> {
        let newest_per_stored_id = self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                            is_user_upload, user_recitation_id, title_override, artist_override,
                            play_count, updated_at_ms
                       FROM (SELECT *, ROW_NUMBER() OVER (
                                    PARTITION BY is_user_upload,
                                        CASE WHEN is_user_upload = 1 THEN user_recitation_id
                                             ELSE reciter_id END
                                    ORDER BY updated_at_ms DESC, id) AS nth
                               FROM listening_history
                              WHERE (is_user_upload = 1 AND TRIM(COALESCE(user_recitation_id, '')) != '')
                                 OR (is_user_upload = 0 AND TRIM(reciter_id) != ''
                                     AND surah_number BETWEEN 1 AND 114))
                      WHERE nth = 1
                      ORDER BY updated_at_ms DESC, id",
                )
                .map_err(map_sqlite_err)?;
            read_listening_history(&mut stmt, [])
        })?;
        let mut seen: HashSet<String> = HashSet::new();
        Ok(newest_per_stored_id
            .into_iter()
            .filter(|row| {
                row.is_user_upload || seen.insert(canonical_reciter_id(&row.reciter_id).to_owned())
            })
            .take(limit as usize)
            .collect())
    }

    /// Lists every listening history entry, one per recitation, most recently played first. These
    /// hold the resume positions; for cards use [`Self::list_recent_listening_cards`].
    pub fn list_listening_history(&self, limit: u32) -> BayaanResult<Vec<ListeningHistoryEntry>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                        is_user_upload, user_recitation_id, title_override, artist_override,
                        play_count, updated_at_ms
                   FROM listening_history
                  ORDER BY updated_at_ms DESC, id
                  LIMIT ?1",
            )
            .map_err(map_sqlite_err)?;
        read_listening_history(&mut stmt, [i64::from(limit.max(1))])
    }

    /// Retrieves saved resume position for `(reciter_id, rewayat_id, surah_number)`.
    pub fn get_listening_position(
        &self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
        surah_number: u16,
    ) -> BayaanResult<Option<ListeningHistoryEntry>> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                        is_user_upload, user_recitation_id, title_override, artist_override,
                        play_count, updated_at_ms
                   FROM listening_history
                  WHERE is_user_upload = 0
                    AND reciter_id = ?1 AND rewayat_id = ?2 AND surah_number = ?3
                  ORDER BY updated_at_ms DESC
                  LIMIT 1",
            )
            .map_err(map_sqlite_err)?;
        let mut list = read_listening_history(
            &mut stmt,
            (
                reciter_id,
                rewayat_id.unwrap_or(""),
                i64::from(surah_number),
            ),
        )?;
        Ok(list.pop())
    }

    /// Removes the Continue Listening card that shows entry `id`: every entry of its reciter, or of
    /// its upload, so that no older surah takes its place. Position reports of a removed card that
    /// is still in the player do not make it again (see [`Self::record_listening_history`]).
    pub fn remove_listening_history_entry(&self, id: &str) -> BayaanResult<bool> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let Some(row) = history_row_for_card_id(&tx, id)? else {
            return Ok(false);
        };
        dismiss_loaded_track(&tx, Some(&row))?;
        if let Some(upload_id) = history_upload_id(&row) {
            tx.execute(
                "DELETE FROM listening_history WHERE is_user_upload = 1 AND user_recitation_id = ?1",
                [upload_id],
            )
            .map_err(map_sqlite_err)?;
        } else if !row.is_user_upload && !row.reciter_id.trim().is_empty() {
            let reciter = canonical_reciter_id(&row.reciter_id);
            let merged = RECITER_MERGES
                .iter()
                .map(|rule| rule.from_id)
                .filter(|from| canonical_reciter_id(from) == reciter);
            for reciter_id in std::iter::once(reciter).chain(merged) {
                tx.execute(
                    "DELETE FROM listening_history WHERE is_user_upload = 0 AND reciter_id = ?1",
                    [reciter_id],
                )
                .map_err(map_sqlite_err)?;
            }
        } else {
            tx.execute("DELETE FROM listening_history WHERE id = ?1", [&row.id])
                .map_err(map_sqlite_err)?;
        }
        tx.commit().map_err(map_sqlite_err)?;
        Ok(true)
    }

    /// Clears all listening history entries. Position reports of the track in the player do not
    /// bring its entry back (see [`Self::record_listening_history`]).
    pub fn clear_listening_history(&self) -> BayaanResult<usize> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        dismiss_loaded_track(&tx, None)?;
        let deleted = tx
            .execute("DELETE FROM listening_history", [])
            .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(deleted)
    }
}

const LISTENING_HISTORY_SELECT: &str = "SELECT id, reciter_id, rewayat_id, surah_number,
    position_ms, duration_ms, is_user_upload, user_recitation_id, title_override, artist_override,
    play_count, updated_at_ms
    FROM listening_history";

/// The upload an entry belongs to, or `None` for a catalogue entry.
fn history_upload_id(entry: &ListeningHistoryEntry) -> Option<&str> {
    entry
        .user_recitation_id
        .as_deref()
        .filter(|id| entry.is_user_upload && !id.trim().is_empty())
}

/// RN's `reciterId:surahId` key of a catalogue entry.
fn history_recitation_key(entry: &ListeningHistoryEntry) -> Option<String> {
    let surah = entry.surah_number.filter(|_| !entry.is_user_upload)?;
    Some(format!("{}:{surah}", entry.reciter_id))
}

/// Stored rows of the same recitation as `entry`, newest first, whatever their ids.
fn same_recitation_rows(
    conn: &Connection,
    entry: &ListeningHistoryEntry,
) -> BayaanResult<Vec<ListeningHistoryEntry>> {
    let identity = if entry.is_user_upload {
        "is_user_upload = 1 AND user_recitation_id = ?1"
    } else {
        "is_user_upload = 0 AND reciter_id = ?1 AND rewayat_id = ?2 AND surah_number = ?3"
    };
    let mut stmt = conn
        .prepare(&format!(
            "{LISTENING_HISTORY_SELECT} WHERE {identity} ORDER BY updated_at_ms DESC, id"
        ))
        .map_err(map_sqlite_err)?;
    if entry.is_user_upload {
        match history_upload_id(entry) {
            Some(upload_id) => read_listening_history(&mut stmt, [upload_id]),
            None => Ok(Vec::new()),
        }
    } else {
        read_listening_history(
            &mut stmt,
            (
                &entry.reciter_id,
                entry.rewayat_id.as_deref().unwrap_or(""),
                entry.surah_number.unwrap_or(0),
            ),
        )
    }
}

/// Merges `older` duplicates of a recitation into its `newest` row and gives that row `row_id`.
fn merge_history_rows(
    conn: &Connection,
    newest: &ListeningHistoryEntry,
    older: &[ListeningHistoryEntry],
    row_id: &str,
) -> BayaanResult<()> {
    if older.is_empty() && newest.id == row_id {
        return Ok(());
    }
    let mut merged = newest.clone();
    for row in older {
        merged.play_count = merged.play_count.saturating_add(row.play_count);
        merged.title_override = merged.title_override.or_else(|| row.title_override.clone());
        merged.artist_override = merged
            .artist_override
            .or_else(|| row.artist_override.clone());
        if merged.duration_ms == 0 {
            merged.duration_ms = row.duration_ms;
        }
        conn.execute("DELETE FROM listening_history WHERE id = ?1", [&row.id])
            .map_err(map_sqlite_err)?;
    }
    conn.execute(
        "UPDATE OR REPLACE listening_history
            SET id = ?1, play_count = ?2, duration_ms = ?3, title_override = ?4, artist_override = ?5
          WHERE id = ?6",
        (
            row_id,
            merged.play_count,
            i64::try_from(merged.duration_ms).unwrap_or(i64::MAX),
            merged.title_override,
            merged.artist_override,
            &newest.id,
        ),
    )
    .map_err(map_sqlite_err)?;
    Ok(())
}

/// The row a card with `id` shows. A row takes the id of its last writer, so a card drawn earlier
/// can hold another form of the id.
fn history_row_for_card_id(
    conn: &Connection,
    id: &str,
) -> BayaanResult<Option<ListeningHistoryEntry>> {
    let mut stmt = conn
        .prepare(&format!(
            "{LISTENING_HISTORY_SELECT}
              WHERE id = ?1
                 OR (is_user_upload = 1
                     AND ?1 IN ('upload:' || user_recitation_id, 'upload-' || user_recitation_id))
                 OR (is_user_upload = 0
                     AND ?1 IN (reciter_id || ':' || rewayat_id || ':' || surah_number,
                                reciter_id || '-' || rewayat_id || '-' || surah_number))
              ORDER BY id = ?1 DESC, updated_at_ms DESC
              LIMIT 1"
        ))
        .map_err(map_sqlite_err)?;
    Ok(read_listening_history(&mut stmt, [id])?.pop())
}

pub(super) fn dismissed_recitations(conn: &Connection) -> BayaanResult<Vec<String>> {
    let stored: Option<String> = conn
        .query_row(
            "SELECT value_json FROM user_preferences WHERE key = ?1",
            [DISMISSED_RECITATION_PREFERENCE_KEY],
            |row| row.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)?;
    Ok(stored
        .and_then(|json| {
            serde_json::from_str(&json)
                .or_else(|_| serde_json::from_str(&json).map(|key| vec![key]))
                .ok()
        })
        .unwrap_or_default())
}

pub(super) fn set_dismissed_recitations(conn: &Connection, keys: &[String]) -> BayaanResult<()> {
    let json = match keys {
        [] => {
            conn.execute(
                "DELETE FROM user_preferences WHERE key = ?1",
                [DISMISSED_RECITATION_PREFERENCE_KEY],
            )
            .map_err(map_sqlite_err)?;
            return Ok(());
        }
        [key] => serde_json::to_string(key),
        keys => serde_json::to_string(keys),
    }
    .map_err(|e| BayaanError::SerializationError {
        message: format!("failed to serialize dismissed recitations: {e}"),
    })?;
    conn.execute(
        "INSERT INTO user_preferences (key, value_json, updated_at_ms)
         VALUES (?1, ?2, CAST(strftime('%s', 'now') AS INTEGER) * 1000)
         ON CONFLICT(key) DO UPDATE SET
            value_json = excluded.value_json, updated_at_ms = excluded.updated_at_ms",
        (DISMISSED_RECITATION_PREFERENCE_KEY, json),
    )
    .map_err(map_sqlite_err)?;
    Ok(())
}

/// Notes the track in the player as dismissed before its card is removed (`removed`) or the list is
/// cleared (`None`). The track in the player is the last one to have written its position, so it has
/// the newest row; or none, if it was dismissed before and nothing else has reported since. Uploads
/// need no note: their position reports never make a card.
fn dismiss_loaded_track(
    conn: &Connection,
    removed: Option<&ListeningHistoryEntry>,
) -> BayaanResult<()> {
    if !dismissed_recitations(conn)?.is_empty() {
        return Ok(());
    }
    let mut stmt = conn
        .prepare(&format!(
            "{LISTENING_HISTORY_SELECT} ORDER BY updated_at_ms DESC, id LIMIT 1"
        ))
        .map_err(map_sqlite_err)?;
    let Some(loaded) = read_listening_history(&mut stmt, [])?.pop() else {
        return Ok(());
    };
    let is_removed = removed.is_none_or(|row| {
        canonical_reciter_id(&row.reciter_id) == canonical_reciter_id(&loaded.reciter_id)
            && !row.is_user_upload
    });
    if is_removed && let Some(key) = history_recitation_key(&loaded) {
        set_dismissed_recitations(conn, &[key])?;
    }
    Ok(())
}

fn read_listening_history<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<ListeningHistoryEntry>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, i64>(6)?,
                row.get::<_, Option<String>>(7)?,
                row.get::<_, Option<String>>(8)?,
                row.get::<_, Option<String>>(9)?,
                row.get::<_, i64>(10)?,
                row.get::<_, i64>(11)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            reciter_id,
            rewayat_s,
            surah_i,
            pos_i,
            dur_i,
            is_upload_i,
            upload_id,
            title_override,
            artist_override,
            plays_i,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        let surah_number = if surah_i <= 0 {
            None
        } else {
            Some(i64_to_u16(surah_i, "listening_history.surah_number")?)
        };
        out.push(ListeningHistoryEntry {
            id,
            reciter_id,
            rewayat_id: if rewayat_s.is_empty() {
                None
            } else {
                Some(rewayat_s)
            },
            surah_number,
            position_ms: i64_to_u64_clamped(pos_i),
            duration_ms: i64_to_u64_clamped(dur_i),
            is_user_upload: is_upload_i != 0,
            user_recitation_id: upload_id,
            title_override,
            artist_override,
            play_count: i64_to_u32(plays_i.max(1), "listening_history.play_count")?,
            updated_at_ms,
        });
    }
    Ok(out)
}
