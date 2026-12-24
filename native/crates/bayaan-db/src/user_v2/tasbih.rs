//! Daily tasbih completion counts, adhkar progress and streak stats.

use crate::sqlite::{i64_to_u32, i64_to_u64_clamped, lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use crate::user_dates::{compute_streaks, parse_ymd};
use bayaan_models::{AdhkarDailyEntry, AdhkarDailySummary, BayaanResult, LocalTimeContext};
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};

// ── Daily Tasbih Progress & Streaks ─────────────────────────────────────────

/// Persisted daily Tasbih repetition counter for one dhikr (or `<super_id>:<dhikr_id>`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TasbihProgress {
    pub dhikr_key: String,
    pub date_ymd: String,
    pub count: u32,
    pub target_count: u32,
    pub completed: bool,
    pub updated_at_ms: i64,
}

/// Aggregated daily & lifetime Tasbih engagement statistics.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct TasbihStats {
    pub today_ymd: String,
    pub today_total_taps: u32,
    pub today_completed_items: u32,
    pub current_streak_days: u32,
    pub longest_streak_days: u32,
    pub lifetime_total_taps: u64,
    pub active_days_count: u32,
}

/// Queued resets and taps of one dhikr ([`UserDb::apply_tasbih_ops`]); the reset comes first.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TasbihOp {
    pub dhikr_key: String,
    pub reset: bool,
    pub increments: u32,
    pub target_count: u32,
}

impl UserDb {
    /// Lists Tasbih progress records for keys matching `key_prefix` (e.g. `"morning-adhkar:"`)
    /// on `date_ymd`.
    pub fn list_tasbih_for_prefix(
        &self,
        key_prefix: &str,
        date_ymd: &str,
    ) -> BayaanResult<Vec<TasbihProgress>> {
        let _ = parse_ymd(date_ymd)?;
        let like_pattern = format!("{key_prefix}%");
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                       FROM tasbih_daily_counts
                      WHERE date_ymd = ?1 AND dhikr_key LIKE ?2
                      ORDER BY updated_at_ms DESC, dhikr_key",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map((date_ymd, &like_pattern), |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                        row.get::<_, i64>(4)?,
                        row.get::<_, i64>(5)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row in rows {
                let (key, date, count_i, target_i, completed_i, updated_at_ms) =
                    row.map_err(map_sqlite_err)?;
                out.push(TasbihProgress {
                    dhikr_key: key,
                    date_ymd: date,
                    count: i64_to_u32(count_i.max(0), "tasbih_daily_counts.count")?,
                    target_count: i64_to_u32(target_i.max(1), "tasbih_daily_counts.target_count")?,
                    completed: completed_i != 0,
                    updated_at_ms,
                });
            }
            Ok(out)
        })
    }

    // ── Daily Tasbih Completion Counts & Streaks ────────────────────────────

    /// Increments the daily Tasbih counter for `dhikr_key` on `date_ymd` by 1.
    pub fn increment_tasbih(
        &self,
        dhikr_key: &str,
        date_ymd: &str,
        target_count: u32,
        now_ms: i64,
    ) -> BayaanResult<TasbihProgress> {
        let _ = parse_ymd(date_ymd)?;
        let target = target_count.max(1);
        let conn = lock_mutex(&self.conn, "user")?;

        let current: i64 = conn
            .query_row(
                "SELECT count FROM tasbih_daily_counts WHERE dhikr_key = ?1 AND date_ymd = ?2",
                (dhikr_key, date_ymd),
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?
            .unwrap_or(0);

        let new_count = i64_to_u32(current.max(0), "tasbih_daily_counts.count")?.saturating_add(1);
        let completed = new_count >= target;

        conn.execute(
            "INSERT INTO tasbih_daily_counts (
                dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(dhikr_key, date_ymd) DO UPDATE SET
                count = excluded.count,
                target_count = excluded.target_count,
                completed = excluded.completed,
                updated_at_ms = excluded.updated_at_ms",
            (
                dhikr_key,
                date_ymd,
                i64::from(new_count),
                i64::from(target),
                if completed { 1i64 } else { 0i64 },
                now_ms,
            ),
        )
        .map_err(map_sqlite_err)?;

        Ok(TasbihProgress {
            dhikr_key: dhikr_key.to_owned(),
            date_ymd: date_ymd.to_owned(),
            count: new_count,
            target_count: target,
            completed,
            updated_at_ms: now_ms,
        })
    }

    /// Sets an explicit daily Tasbih count for `dhikr_key` on `date_ymd`.
    pub fn set_tasbih_count(
        &self,
        dhikr_key: &str,
        date_ymd: &str,
        count: u32,
        target_count: u32,
        now_ms: i64,
    ) -> BayaanResult<TasbihProgress> {
        let _ = parse_ymd(date_ymd)?;
        let target = target_count.max(1);
        let completed = count >= target;
        let conn = lock_mutex(&self.conn, "user")?;

        conn.execute(
            "INSERT INTO tasbih_daily_counts (
                dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(dhikr_key, date_ymd) DO UPDATE SET
                count = excluded.count,
                target_count = excluded.target_count,
                completed = excluded.completed,
                updated_at_ms = excluded.updated_at_ms",
            (
                dhikr_key,
                date_ymd,
                i64::from(count),
                i64::from(target),
                if completed { 1i64 } else { 0i64 },
                now_ms,
            ),
        )
        .map_err(map_sqlite_err)?;

        Ok(TasbihProgress {
            dhikr_key: dhikr_key.to_owned(),
            date_ymd: date_ymd.to_owned(),
            count,
            target_count: target,
            completed,
            updated_at_ms: now_ms,
        })
    }

    /// Resets the daily Tasbih count for `dhikr_key` on `date_ymd` to zero.
    pub fn reset_tasbih(&self, dhikr_key: &str, date_ymd: &str, now_ms: i64) -> BayaanResult<()> {
        let _ = parse_ymd(date_ymd)?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "UPDATE tasbih_daily_counts
                SET count = 0, completed = 0, updated_at_ms = ?1
              WHERE dhikr_key = ?2 AND date_ymd = ?3",
            (now_ms, dhikr_key, date_ymd),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Applies queued Tasbih resets and taps for `date_ymd` in one transaction: after an error none
    /// of them is applied, so the caller can queue them all again.
    pub fn apply_tasbih_ops(
        &self,
        date_ymd: &str,
        ops: &[TasbihOp],
        now_ms: i64,
    ) -> BayaanResult<()> {
        let _ = parse_ymd(date_ymd)?;
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        for op in ops {
            if op.reset {
                tx.execute(
                    "UPDATE tasbih_daily_counts
                        SET count = 0, completed = 0, updated_at_ms = ?1
                      WHERE dhikr_key = ?2 AND date_ymd = ?3",
                    (now_ms, &op.dhikr_key, date_ymd),
                )
                .map_err(map_sqlite_err)?;
            }
            if op.increments > 0 {
                tx.execute(
                    "INSERT INTO tasbih_daily_counts (
                        dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?3 >= ?4, ?5)
                     ON CONFLICT(dhikr_key, date_ymd) DO UPDATE SET
                        count = MIN(MAX(count, 0) + excluded.count, 4294967295),
                        target_count = excluded.target_count,
                        completed = MAX(count, 0) + excluded.count >= excluded.target_count,
                        updated_at_ms = excluded.updated_at_ms",
                    (
                        &op.dhikr_key,
                        date_ymd,
                        op.increments,
                        op.target_count.max(1),
                        now_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            }
        }
        tx.commit().map_err(map_sqlite_err)
    }

    /// Gets the Tasbih progress for one `dhikr_key` on `date_ymd`.
    pub fn get_tasbih_progress(
        &self,
        dhikr_key: &str,
        date_ymd: &str,
    ) -> BayaanResult<Option<TasbihProgress>> {
        let _ = parse_ymd(date_ymd)?;
        self.with_read_conn(|conn| {
            let row = conn
                .query_row(
                    "SELECT dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                       FROM tasbih_daily_counts
                      WHERE dhikr_key = ?1 AND date_ymd = ?2",
                    (dhikr_key, date_ymd),
                    |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, i64>(5)?,
                        ))
                    },
                )
                .optional()
                .map_err(map_sqlite_err)?;

            let Some((key, date, count_i, target_i, completed_i, updated_at_ms)) = row else {
                return Ok(None);
            };
            Ok(Some(TasbihProgress {
                dhikr_key: key,
                date_ymd: date,
                count: i64_to_u32(count_i.max(0), "tasbih_daily_counts.count")?,
                target_count: i64_to_u32(target_i.max(1), "tasbih_daily_counts.target_count")?,
                completed: completed_i != 0,
                updated_at_ms,
            }))
        })
    }

    /// Lists all Tasbih progress records recorded on `date_ymd`.
    pub fn list_tasbih_for_date(&self, date_ymd: &str) -> BayaanResult<Vec<TasbihProgress>> {
        let _ = parse_ymd(date_ymd)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                       FROM tasbih_daily_counts
                      WHERE date_ymd = ?1 AND count > 0
                      ORDER BY updated_at_ms DESC, dhikr_key",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([date_ymd], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                        row.get::<_, i64>(4)?,
                        row.get::<_, i64>(5)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            let mut out = Vec::new();
            for row in rows {
                let (key, date, count_i, target_i, completed_i, updated_at_ms) =
                    row.map_err(map_sqlite_err)?;
                out.push(TasbihProgress {
                    dhikr_key: key,
                    date_ymd: date,
                    count: i64_to_u32(count_i.max(0), "tasbih_daily_counts.count")?,
                    target_count: i64_to_u32(target_i.max(1), "tasbih_daily_counts.target_count")?,
                    completed: completed_i != 0,
                    updated_at_ms,
                });
            }
            Ok(out)
        })
    }

    /// Computes daily & lifetime Tasbih streaks and tap counts relative to `today_ymd`.
    pub fn tasbih_stats(&self, today_ymd: &str) -> BayaanResult<TasbihStats> {
        let _ = parse_ymd(today_ymd)?;
        self.with_read_conn(|conn| {
            let (today_taps_i, today_completed_i): (i64, i64) = conn
                .query_row(
                    "SELECT COALESCE(SUM(count), 0), COALESCE(SUM(CASE WHEN completed != 0 THEN 1 ELSE 0 END), 0)
                       FROM tasbih_daily_counts
                      WHERE date_ymd = ?1",
                    [today_ymd],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .map_err(map_sqlite_err)?;

            let lifetime_taps_i: i64 = conn
                .query_row(
                    "SELECT COALESCE(SUM(count), 0) FROM tasbih_daily_counts",
                    [],
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;

            let mut stmt = conn
                .prepare(
                    "SELECT DISTINCT date_ymd
                       FROM tasbih_daily_counts
                      WHERE count > 0
                      ORDER BY date_ymd ASC",
                )
                .map_err(map_sqlite_err)?;
            let date_rows = stmt
                .query_map([], |row| row.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            let mut active_dates = Vec::new();
            for r in date_rows {
                active_dates.push(r.map_err(map_sqlite_err)?);
            }

            let (current_streak_days, longest_streak_days) =
                compute_streaks(&active_dates, today_ymd)?;

            Ok(TasbihStats {
                today_ymd: today_ymd.to_owned(),
                today_total_taps: i64_to_u32(today_taps_i.max(0), "tasbih.today_total_taps")?,
                today_completed_items: i64_to_u32(
                    today_completed_i.max(0),
                    "tasbih.today_completed_items",
                )?,
                current_streak_days,
                longest_streak_days,
                lifetime_total_taps: i64_to_u64_clamped(lifetime_taps_i),
                active_days_count: u32::try_from(active_dates.len()).unwrap_or(u32::MAX),
            })
        })
    }

    // ── Adhkar Daily Progress & Streaks (replaces Swift AdhkarDailyProgressStore) ──

    /// Increments daily Adhkar repetition count for `dhikr_key` on `time.date_ymd()`.
    ///
    /// When `wrap_at_target` is `true`, tapping after reaching `target_count` resets to `0`
    /// (matching `AdhkarDailyProgressStore.increment` cycling semantics); when `false`,
    /// increments monotonically.
    pub fn increment_adhkar_progress(
        &self,
        dhikr_key: &str,
        time: &LocalTimeContext,
        target_count: u32,
        wrap_at_target: bool,
        now_ms: i64,
    ) -> BayaanResult<AdhkarDailyEntry> {
        time.validate()?;
        let date_ymd = time.date_ymd();
        let target = target_count.max(1);
        let current = self
            .get_tasbih_progress(dhikr_key, &date_ymd)?
            .map_or(0, |p| p.count);
        let next = if wrap_at_target && current >= target {
            0
        } else {
            current.saturating_add(1)
        };
        let saved = self.set_tasbih_count(dhikr_key, &date_ymd, next, target, now_ms)?;
        Ok(AdhkarDailyEntry {
            dhikr_key: saved.dhikr_key,
            date_ymd: saved.date_ymd,
            count: saved.count,
            target_count: saved.target_count,
            completed: saved.completed,
            updated_at_ms: saved.updated_at_ms,
        })
    }

    /// Resets all daily Adhkar progress rows for `date_ymd` to zero
    /// (replaces `AdhkarDailyProgressStore.resetAll`).
    pub fn reset_all_adhkar_for_date(&self, date_ymd: &str, now_ms: i64) -> BayaanResult<usize> {
        let _ = parse_ymd(date_ymd)?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "UPDATE tasbih_daily_counts
                SET count = 0, completed = 0, updated_at_ms = ?1
              WHERE date_ymd = ?2",
            (now_ms, date_ymd),
        )
        .map_err(map_sqlite_err)
    }

    /// Returns the complete daily Adhkar progress & streak summary for `time.date_ymd()`.
    pub fn get_adhkar_daily_summary(
        &self,
        time: &LocalTimeContext,
    ) -> BayaanResult<AdhkarDailySummary> {
        time.validate()?;
        let date_ymd = time.date_ymd();
        let stats = self.tasbih_stats(&date_ymd)?;
        let entries = self
            .list_tasbih_for_date(&date_ymd)?
            .into_iter()
            .map(|p| AdhkarDailyEntry {
                dhikr_key: p.dhikr_key,
                date_ymd: p.date_ymd,
                count: p.count,
                target_count: p.target_count,
                completed: p.completed,
                updated_at_ms: p.updated_at_ms,
            })
            .collect();
        Ok(AdhkarDailySummary {
            date_ymd,
            today_total_taps: stats.today_total_taps,
            today_completed_items: stats.today_completed_items,
            current_streak_days: stats.current_streak_days,
            longest_streak_days: stats.longest_streak_days,
            lifetime_total_taps: stats.lifetime_total_taps,
            active_days_count: stats.active_days_count,
            entries,
        })
    }
}
