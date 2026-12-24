//! Listening time per surah and local day, which the car Home's "On repeat" section counts
//! (`services/analytics/LocalAggregationStore.ts`).
//!
//! Like React Native, which never deletes an `analytics:daily:<date>` entry, every day is kept.
//! Only the last days are read.

use crate::sqlite::{lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use bayaan_models::{BayaanError, BayaanResult, TOTAL_SURAHS};
use rusqlite::{Connection, TransactionBehavior};
use serde_json::Value;

/// A surah counts as played on a day once it got this much listening (`personalized.ts`).
const MIN_DAY_LISTEN_MS: i64 = 60_000;

/// How often a surah was listened to in a window of days.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SurahPlayDays {
    pub surah_number: u16,
    /// Days with at least a minute of listening.
    pub days: u32,
    /// Midnight UTC of the last such day, to order surahs by recency.
    pub last_day_ms: i64,
}

/// Creates the tables on new and existing databases. `surah_listening_seeded` names the imported
/// React Native days already added to `surah_listening`.
pub(crate) fn ensure_surah_listening_schema(conn: &Connection) -> BayaanResult<()> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS surah_listening (
            date_ymd TEXT NOT NULL,
            surah_number INTEGER NOT NULL,
            listened_ms INTEGER NOT NULL,
            PRIMARY KEY (date_ymd, surah_number)
         );
         CREATE TABLE IF NOT EXISTS surah_listening_seeded (
            date_ymd TEXT PRIMARY KEY
         );",
    )
    .map_err(map_sqlite_err)
}

fn add_listening(
    conn: &Connection,
    date_ymd: &str,
    surah_number: u16,
    listened_ms: i64,
) -> BayaanResult<()> {
    conn.execute(
        "INSERT INTO surah_listening (date_ymd, surah_number, listened_ms)
         VALUES (?1, ?2, ?3)
         ON CONFLICT(date_ymd, surah_number) DO UPDATE SET
            listened_ms = listened_ms + excluded.listened_ms",
        (date_ymd, surah_number, listened_ms),
    )
    .map_err(map_sqlite_err)?;
    Ok(())
}

/// Adds the per-surah time of the days the upgrade import kept as `analytics:daily:<date>`
/// preferences, each day once. It runs before every read, not when the table is created, because
/// the import runs after the database is opened.
fn seed_from_rn_daily_aggregates(conn: &mut Connection) -> BayaanResult<()> {
    let tx = conn
        .transaction_with_behavior(TransactionBehavior::Immediate)
        .map_err(map_sqlite_err)?;
    // The pattern leaves out the `analytics:daily:reading:` and `:listening:` totals.
    let pending: Vec<(String, String)> = {
        let mut stmt = tx
            .prepare(
                "SELECT substr(key, 17), value_json FROM user_preferences
                  WHERE key GLOB 'analytics:daily:[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
                    AND substr(key, 17) NOT IN (SELECT date_ymd FROM surah_listening_seeded)",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))
            .map_err(map_sqlite_err)?;
        rows.collect::<Result<_, _>>().map_err(map_sqlite_err)?
    };
    for (date_ymd, value_json) in pending {
        // An unreadable day is skipped, as in `CarSnapshotService.ts:readDailyAggregate`.
        let day: Value = serde_json::from_str(&value_json).unwrap_or_default();
        for (surah, ms) in day["surahs"].as_object().into_iter().flatten() {
            let Ok(surah) = surah.parse::<u16>() else {
                continue;
            };
            let ms = ms.as_f64().unwrap_or_default().round() as i64;
            if (1..=TOTAL_SURAHS).contains(&surah) && ms > 0 {
                add_listening(&tx, &date_ymd, surah, ms)?;
            }
        }
        tx.execute(
            "INSERT INTO surah_listening_seeded (date_ymd) VALUES (?1)",
            [&date_ymd],
        )
        .map_err(map_sqlite_err)?;
    }
    tx.commit().map_err(map_sqlite_err)
}

impl UserDb {
    /// Adds `listened_ms` of playback of `surah_number` to the local day `date_ymd`
    /// (`LocalAggregationStore.addListeningTime`). It stays on the device, so like in React Native
    /// it does not depend on the analytics consent.
    pub fn record_surah_listening(
        &self,
        date_ymd: &str,
        surah_number: u16,
        listened_ms: u64,
    ) -> BayaanResult<()> {
        if !(1..=TOTAL_SURAHS).contains(&surah_number) {
            return Err(BayaanError::InvalidArgument {
                message: format!("invalid surah {surah_number}: expected 1..={TOTAL_SURAHS}"),
            });
        }
        if listened_ms == 0 {
            return Ok(());
        }
        let conn = lock_mutex(&self.conn, "user")?;
        add_listening(
            &conn,
            date_ymd,
            surah_number,
            i64::try_from(listened_ms).unwrap_or(i64::MAX),
        )
    }

    /// For each surah, on how many of the `window_days` days ending on `today_ymd` it was listened
    /// to for at least a minute (`personalized.ts:playCountsFromDailyListening`), by surah number.
    pub fn surah_play_days(
        &self,
        today_ymd: &str,
        window_days: u32,
    ) -> BayaanResult<Vec<SurahPlayDays>> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        // A failed import (a full disk) must not hide the car Home. The next read tries again.
        let _ = seed_from_rn_daily_aggregates(&mut conn);
        let mut stmt = conn
            .prepare(
                "SELECT surah_number, COUNT(*),
                        CAST(strftime('%s', MAX(date_ymd)) AS INTEGER) * 1000
                   FROM surah_listening
                  WHERE date_ymd > date(?1, ?2) AND date_ymd <= ?1 AND listened_ms >= ?3
                  GROUP BY surah_number
                  ORDER BY surah_number",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map(
                (today_ymd, format!("-{window_days} days"), MIN_DAY_LISTEN_MS),
                |row| {
                    Ok(SurahPlayDays {
                        surah_number: row.get(0)?,
                        days: row.get(1)?,
                        last_day_ms: row.get(2)?,
                    })
                },
            )
            .map_err(map_sqlite_err)?;
        rows.collect::<Result<_, _>>().map_err(map_sqlite_err)
    }
}
