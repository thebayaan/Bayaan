//! Khatmah and reading plans: daily targets, reading logs, streaks and stats.

use crate::sqlite::{i64_to_u16, i64_to_u32, i64_to_u64_clamped, lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use crate::user_dates::{compute_streaks, parse_ymd, ymd_to_epoch_day};
use bayaan_models::{BayaanError, BayaanResult, RewayahId};
use serde::{Deserialize, Serialize};

// ── Khatmah & Reading Plans ─────────────────────────────────────────────────

/// Persistent Quran reading plan (Khatmah) with daily target tracking.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct KhatmahPlan {
    pub id: String,
    pub title: String,
    /// 1-based starting page (default `1`).
    pub start_page: u16,
    /// 1-based inclusive target ending page (default `604`).
    pub end_page: u16,
    /// Highest 1-based page reached (0 or `start_page - 1` before reading begins).
    pub current_page: u16,
    /// Planned duration in days (`>= 1`).
    pub target_days: u32,
    /// Plan start date in `YYYY-MM-DD`.
    pub start_date_ymd: String,
    /// Timestamp when the plan was completed (`None` while in progress).
    pub completed_at_ms: Option<i64>,
    pub is_active: bool,
    pub rewayah: RewayahId,
    /// Optional daily reminder time string (e.g. `"06:00"` or `"21:30"`).
    pub reminder_time: Option<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// One daily reading session logged against a [`KhatmahPlan`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct KhatmahDailyLog {
    pub id: String,
    pub plan_id: String,
    pub date_ymd: String,
    pub from_page: u16,
    pub to_page: u16,
    pub pages_read: u16,
    pub duration_ms: u64,
    pub logged_at_ms: i64,
}

/// Computed progress, pace, daily targets, and streaks for one [`KhatmahPlan`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct KhatmahPlanSummary {
    pub plan: KhatmahPlan,
    pub total_pages: u16,
    pub pages_completed: u16,
    pub pages_remaining: u16,
    pub percent_complete: f64,
    pub days_elapsed: u32,
    pub days_remaining: u32,
    /// Baseline daily pages required (`ceil(total_pages / target_days)`).
    pub original_daily_target: u16,
    /// Dynamic daily pages required from today (`ceil(pages_remaining / max(1, days_remaining))`).
    pub adjusted_daily_target: u16,
    pub pages_read_today: u16,
    pub is_on_track: bool,
    pub is_completed: bool,
    pub current_streak_days: u32,
    pub longest_streak_days: u32,
}

/// Global Quran reading statistics aggregated across all Khatmah plans & daily logs.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReadingStats {
    pub total_pages_read: u64,
    pub total_reading_duration_ms: u64,
    pub total_khatmahs_completed: u32,
    pub active_plans_count: u32,
    pub current_streak_days: u32,
    pub longest_streak_days: u32,
    pub pages_read_today: u32,
    pub active_days_count: u32,
}

impl UserDb {
    // ── Khatmah & Reading Plans ─────────────────────────────────────────────

    /// Creates or updates a [`KhatmahPlan`].
    pub fn upsert_khatmah_plan(&self, plan: &KhatmahPlan) -> BayaanResult<()> {
        validate_khatmah_plan(plan)?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO khatmah_plans (
                id, title, start_page, end_page, current_page, target_days,
                start_date_ymd, completed_at_ms, is_active, rewayah,
                reminder_time, created_at_ms, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)
             ON CONFLICT(id) DO UPDATE SET
                title = excluded.title,
                start_page = excluded.start_page,
                end_page = excluded.end_page,
                current_page = excluded.current_page,
                target_days = excluded.target_days,
                start_date_ymd = excluded.start_date_ymd,
                completed_at_ms = excluded.completed_at_ms,
                is_active = excluded.is_active,
                rewayah = excluded.rewayah,
                reminder_time = excluded.reminder_time,
                updated_at_ms = excluded.updated_at_ms",
            (
                &plan.id,
                &plan.title,
                i64::from(plan.start_page),
                i64::from(plan.end_page),
                i64::from(plan.current_page),
                i64::from(plan.target_days),
                &plan.start_date_ymd,
                plan.completed_at_ms,
                if plan.is_active { 1i64 } else { 0i64 },
                plan.rewayah.canonical_slug(),
                plan.reminder_time.as_deref(),
                plan.created_at_ms,
                plan.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Loads one Khatmah plan by `id`.
    pub fn get_khatmah_plan(&self, id: &str) -> BayaanResult<Option<KhatmahPlan>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, title, start_page, end_page, current_page, target_days,
                        start_date_ymd, completed_at_ms, is_active, rewayah,
                        reminder_time, created_at_ms, updated_at_ms
                   FROM khatmah_plans
                  WHERE id = ?1",
            )
            .map_err(map_sqlite_err)?;
        let mut list = read_khatmah_plans(&mut stmt, [id])?;
        Ok(list.pop())
    }

    /// Lists Khatmah plans (`active_only = true` filters to active plans only).
    pub fn list_khatmah_plans(&self, active_only: bool) -> BayaanResult<Vec<KhatmahPlan>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let sql = if active_only {
            "SELECT id, title, start_page, end_page, current_page, target_days,
                    start_date_ymd, completed_at_ms, is_active, rewayah,
                    reminder_time, created_at_ms, updated_at_ms
               FROM khatmah_plans
              WHERE is_active = 1
              ORDER BY updated_at_ms DESC, id"
        } else {
            "SELECT id, title, start_page, end_page, current_page, target_days,
                    start_date_ymd, completed_at_ms, is_active, rewayah,
                    reminder_time, created_at_ms, updated_at_ms
               FROM khatmah_plans
              ORDER BY is_active DESC, updated_at_ms DESC, id"
        };
        let mut stmt = conn.prepare(sql).map_err(map_sqlite_err)?;
        read_khatmah_plans(&mut stmt, [])
    }

    /// Deletes a Khatmah plan and cascades its daily reading logs.
    pub fn delete_khatmah_plan(&self, plan_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM khatmah_plans WHERE id = ?1", [plan_id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Logs a reading session on `plan_id`, advancing `current_page` and auto-completing
    /// the plan if `to_page >= plan.end_page`. Returns the refreshed [`KhatmahPlanSummary`].
    #[allow(clippy::too_many_arguments)]
    pub fn log_khatmah_reading(
        &self,
        log_id: &str,
        plan_id: &str,
        date_ymd: &str,
        from_page: u16,
        to_page: u16,
        duration_ms: u64,
        logged_at_ms: i64,
    ) -> BayaanResult<KhatmahPlanSummary> {
        let _ = parse_ymd(date_ymd)?;
        if from_page == 0 || to_page < from_page {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "invalid page range {from_page}..={to_page}: expected 1 <= from_page <= to_page"
                ),
            });
        }
        let pages_read = to_page - from_page + 1;

        let mut plan = self
            .get_khatmah_plan(plan_id)?
            .ok_or_else(|| BayaanError::NotFound {
                entity: "khatmah_plan".to_owned(),
                key: plan_id.to_owned(),
            })?;

        let clamped_to = to_page.min(plan.end_page);
        if clamped_to > plan.current_page {
            plan.current_page = clamped_to;
        }
        if plan.current_page >= plan.end_page && plan.completed_at_ms.is_none() {
            plan.completed_at_ms = Some(logged_at_ms);
        }
        plan.updated_at_ms = logged_at_ms;

        {
            let mut conn = lock_mutex(&self.conn, "user")?;
            let tx = conn.transaction().map_err(map_sqlite_err)?;
            tx.execute(
                "INSERT INTO khatmah_daily_logs (
                    id, plan_id, date_ymd, from_page, to_page, pages_read, duration_ms, logged_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                 ON CONFLICT(id) DO UPDATE SET
                    date_ymd = excluded.date_ymd,
                    from_page = excluded.from_page,
                    to_page = excluded.to_page,
                    pages_read = excluded.pages_read,
                    duration_ms = excluded.duration_ms,
                    logged_at_ms = excluded.logged_at_ms",
                (
                    log_id,
                    plan_id,
                    date_ymd,
                    i64::from(from_page),
                    i64::from(to_page),
                    i64::from(pages_read),
                    i64::try_from(duration_ms).unwrap_or(i64::MAX),
                    logged_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;

            tx.execute(
                "UPDATE khatmah_plans
                    SET current_page = ?1, completed_at_ms = ?2, updated_at_ms = ?3
                  WHERE id = ?4",
                (
                    i64::from(plan.current_page),
                    plan.completed_at_ms,
                    plan.updated_at_ms,
                    &plan.id,
                ),
            )
            .map_err(map_sqlite_err)?;
            tx.commit().map_err(map_sqlite_err)?;
        }

        self.khatmah_plan_summary(plan_id, date_ymd)?
            .ok_or_else(|| BayaanError::NotFound {
                entity: "khatmah_plan".to_owned(),
                key: plan_id.to_owned(),
            })
    }

    /// Lists all daily reading logs for `plan_id`, newest first.
    pub fn list_khatmah_logs(&self, plan_id: &str) -> BayaanResult<Vec<KhatmahDailyLog>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, plan_id, date_ymd, from_page, to_page, pages_read, duration_ms, logged_at_ms
                   FROM khatmah_daily_logs
                  WHERE plan_id = ?1
                  ORDER BY date_ymd DESC, logged_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([plan_id], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, i64>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                    row.get::<_, i64>(7)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut out = Vec::new();
        for row in rows {
            let (id, pid, date_ymd, from_i, to_i, pages_i, dur_i, logged_at_ms) =
                row.map_err(map_sqlite_err)?;
            out.push(KhatmahDailyLog {
                id,
                plan_id: pid,
                date_ymd,
                from_page: i64_to_u16(from_i.max(1), "khatmah_daily_logs.from_page")?,
                to_page: i64_to_u16(to_i.max(1), "khatmah_daily_logs.to_page")?,
                pages_read: i64_to_u16(pages_i.max(0), "khatmah_daily_logs.pages_read")?,
                duration_ms: i64_to_u64_clamped(dur_i),
                logged_at_ms,
            });
        }
        Ok(out)
    }

    /// Computes live daily targets, completion %, pace, and streak for `plan_id` on `today_ymd`.
    pub fn khatmah_plan_summary(
        &self,
        plan_id: &str,
        today_ymd: &str,
    ) -> BayaanResult<Option<KhatmahPlanSummary>> {
        let today_day = ymd_to_epoch_day(today_ymd)?;
        let Some(plan) = self.get_khatmah_plan(plan_id)? else {
            return Ok(None);
        };
        let logs = self.list_khatmah_logs(plan_id)?;

        let total_pages = plan
            .end_page
            .saturating_sub(plan.start_page)
            .saturating_add(1);
        let pages_completed = if plan.current_page < plan.start_page {
            0
        } else {
            plan.current_page
                .min(plan.end_page)
                .saturating_sub(plan.start_page)
                .saturating_add(1)
        };
        let pages_remaining = total_pages.saturating_sub(pages_completed);
        let percent_complete = if total_pages == 0 {
            100.0
        } else {
            (f64::from(pages_completed) / f64::from(total_pages)) * 100.0
        };

        let start_day = ymd_to_epoch_day(&plan.start_date_ymd)?;
        let days_elapsed = if today_day >= start_day {
            u32::try_from(today_day - start_day).unwrap_or(u32::MAX)
        } else {
            0
        };
        let days_remaining = plan.target_days.saturating_sub(days_elapsed);

        let original_daily_target = ceil_div_u16(total_pages, plan.target_days.max(1));
        let adjusted_daily_target = if pages_remaining == 0 {
            0
        } else {
            ceil_div_u16(pages_remaining, days_remaining.max(1))
        };

        let pages_read_today: u16 = logs
            .iter()
            .filter(|l| l.date_ymd == today_ymd)
            .fold(0u16, |acc, l| acc.saturating_add(l.pages_read));

        let expected_completed_by_today = if plan.target_days == 0 {
            u32::from(total_pages)
        } else {
            let elapsed_inclusive = days_elapsed.saturating_add(1).min(plan.target_days);
            (u32::from(total_pages) * elapsed_inclusive) / plan.target_days
        };
        let is_completed = plan.completed_at_ms.is_some() || pages_remaining == 0;
        let is_on_track = is_completed || u32::from(pages_completed) >= expected_completed_by_today;

        let log_dates: Vec<String> = logs.iter().map(|l| l.date_ymd.clone()).collect();
        let (current_streak_days, longest_streak_days) = compute_streaks(&log_dates, today_ymd)?;

        Ok(Some(KhatmahPlanSummary {
            plan,
            total_pages,
            pages_completed,
            pages_remaining,
            percent_complete,
            days_elapsed,
            days_remaining,
            original_daily_target,
            adjusted_daily_target,
            pages_read_today,
            is_on_track,
            is_completed,
            current_streak_days,
            longest_streak_days,
        }))
    }

    /// Computes global Quran reading statistics across all Khatmah plans & daily logs.
    pub fn reading_stats(&self, today_ymd: &str) -> BayaanResult<ReadingStats> {
        let _ = parse_ymd(today_ymd)?;
        let conn = lock_mutex(&self.conn, "user")?;

        let (total_pages_i, total_dur_i): (i64, i64) = conn
            .query_row(
                "SELECT COALESCE(SUM(pages_read), 0), COALESCE(SUM(duration_ms), 0)
                   FROM khatmah_daily_logs",
                [],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .map_err(map_sqlite_err)?;

        let pages_today_i: i64 = conn
            .query_row(
                "SELECT COALESCE(SUM(pages_read), 0)
                   FROM khatmah_daily_logs
                  WHERE date_ymd = ?1",
                [today_ymd],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;

        let completed_plans_i: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM khatmah_plans WHERE completed_at_ms IS NOT NULL",
                [],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;

        let legacy_khatms_i: i64 = conn
            .query_row(
                "SELECT COALESCE(SUM(khatm_count), 0) FROM reading_progress",
                [],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;

        let active_plans_i: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM khatmah_plans WHERE is_active = 1 AND completed_at_ms IS NULL",
                [],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;

        let mut stmt = conn
            .prepare(
                "SELECT DISTINCT date_ymd
                   FROM khatmah_daily_logs
                  WHERE pages_read > 0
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

        let (current_streak_days, longest_streak_days) = compute_streaks(&active_dates, today_ymd)?;

        let completed_plans = i64_to_u32(completed_plans_i.max(0), "reading_stats.completed")?;
        let legacy_khatms = i64_to_u32(legacy_khatms_i.max(0), "reading_stats.legacy_khatms")?;

        Ok(ReadingStats {
            total_pages_read: i64_to_u64_clamped(total_pages_i),
            total_reading_duration_ms: i64_to_u64_clamped(total_dur_i),
            total_khatmahs_completed: completed_plans.saturating_add(legacy_khatms),
            active_plans_count: i64_to_u32(active_plans_i.max(0), "reading_stats.active_plans")?,
            current_streak_days,
            longest_streak_days,
            pages_read_today: i64_to_u32(pages_today_i.max(0), "reading_stats.pages_today")?,
            active_days_count: u32::try_from(active_dates.len()).unwrap_or(u32::MAX),
        })
    }
}

fn validate_khatmah_plan(plan: &KhatmahPlan) -> BayaanResult<()> {
    if plan.id.trim().is_empty() || plan.title.trim().is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "khatmah plan id and title must be non-empty".to_owned(),
        });
    }
    if plan.start_page == 0 || plan.end_page < plan.start_page {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "invalid khatmah page bounds {}..={}",
                plan.start_page, plan.end_page
            ),
        });
    }
    if plan.target_days == 0 {
        return Err(BayaanError::InvalidArgument {
            message: "khatmah target_days must be >= 1".to_owned(),
        });
    }
    let _ = parse_ymd(&plan.start_date_ymd)?;
    Ok(())
}

fn ceil_div_u16(numerator: u16, denominator: u32) -> u16 {
    if numerator == 0 {
        return 0;
    }
    let denom = denominator.max(1);
    let q = u32::from(numerator).div_ceil(denom);
    u16::try_from(q).unwrap_or(u16::MAX)
}

fn read_khatmah_plans<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<KhatmahPlan>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, String>(6)?,
                row.get::<_, Option<i64>>(7)?,
                row.get::<_, i64>(8)?,
                row.get::<_, String>(9)?,
                row.get::<_, Option<String>>(10)?,
                row.get::<_, i64>(11)?,
                row.get::<_, i64>(12)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            title,
            start_i,
            end_i,
            cur_i,
            target_days_i,
            start_date_ymd,
            completed_at_ms,
            active_i,
            rewayah_str,
            reminder_time,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        out.push(KhatmahPlan {
            id,
            title,
            start_page: i64_to_u16(start_i.max(1), "khatmah_plans.start_page")?,
            end_page: i64_to_u16(end_i.max(1), "khatmah_plans.end_page")?,
            current_page: i64_to_u16(cur_i.max(0), "khatmah_plans.current_page")?,
            target_days: i64_to_u32(target_days_i.max(1), "khatmah_plans.target_days")?,
            start_date_ymd,
            completed_at_ms,
            is_active: active_i != 0,
            rewayah: RewayahId::parse(&rewayah_str).unwrap_or(RewayahId::Hafs),
            reminder_time,
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}
