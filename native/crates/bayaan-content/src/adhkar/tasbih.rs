//! Daily Tasbih counts, progress and streaks stored in [`UserDb`].

use std::collections::{HashMap, HashSet};

use bayaan_db::{TasbihProgress, TasbihStats, UserDb};
use bayaan_models::{AdhkarDailySummary, BayaanError, BayaanResult, LocalTimeContext};

use super::*;

impl AdhkarEngine {
    // ── UserDb Tasbih & Streak Integration ──────────────────────────────────

    /// Increments the persisted daily Tasbih counter for `dhikr_id` (optionally scoped
    /// to `super_category_id` when that super-category has an explicit list like Morning/Evening).
    pub fn increment_tasbih(
        &self,
        user_db: &UserDb,
        dhikr_id: &str,
        super_category_id: Option<&str>,
        date_ymd: &str,
        now_ms: i64,
    ) -> BayaanResult<TasbihProgress> {
        let entry = self.dhikr(dhikr_id).ok_or_else(|| BayaanError::NotFound {
            entity: "dhikr".to_owned(),
            key: dhikr_id.to_owned(),
        })?;
        let key = self.count_key_for(dhikr_id, super_category_id);
        user_db.increment_tasbih(&key, date_ymd, u32::from(entry.repeat_count), now_ms)
    }

    /// Resets the persisted daily Tasbih counter for `dhikr_id` on `date_ymd`.
    pub fn reset_tasbih(
        &self,
        user_db: &UserDb,
        dhikr_id: &str,
        super_category_id: Option<&str>,
        date_ymd: &str,
        now_ms: i64,
    ) -> BayaanResult<()> {
        let key = self.count_key_for(dhikr_id, super_category_id);
        user_db.reset_tasbih(&key, date_ymd, now_ms)
    }

    /// Computes daily completion progress across every dhikr inside `super_id`.
    pub fn daily_progress_for_super_category(
        &self,
        user_db: &UserDb,
        super_id: &str,
        date_ymd: &str,
    ) -> BayaanResult<SuperCategoryDailyProgress> {
        let resolved =
            self.adhkar_for_super_category(super_id)
                .ok_or_else(|| BayaanError::NotFound {
                    entity: "adhkar_super_category".to_owned(),
                    key: super_id.to_owned(),
                })?;

        let day_records = user_db.list_tasbih_for_date(date_ymd)?;
        let by_key: HashMap<&str, &TasbihProgress> = day_records
            .iter()
            .map(|r| (r.dhikr_key.as_str(), r))
            .collect();

        let mut item_counts = HashMap::new();
        let mut completed_items: u32 = 0;
        let mut total_taps: u32 = 0;
        let mut seen_ids = HashSet::new();
        let mut total_items: u32 = 0;

        for group in &resolved.category_groups {
            for item in &group.adhkar {
                if !seen_ids.insert(item.id.as_str()) {
                    continue;
                }
                total_items = total_items.saturating_add(1);
                let key = dhikr_count_key(
                    &item.id,
                    if resolved.super_category.dhikr_ids.is_some() {
                        Some(super_id)
                    } else {
                        None
                    },
                );
                if let Some(rec) = by_key.get(key.as_str()) {
                    item_counts.insert(item.id.clone(), rec.count);
                    total_taps = total_taps.saturating_add(rec.count);
                    if rec.count >= u32::from(item.repeat_count) {
                        completed_items = completed_items.saturating_add(1);
                    }
                }
            }
        }

        let percent_complete = if total_items == 0 {
            0.0
        } else {
            (f64::from(completed_items) / f64::from(total_items)) * 100.0
        };

        Ok(SuperCategoryDailyProgress {
            super_category_id: super_id.to_owned(),
            date_ymd: date_ymd.to_owned(),
            completed_items,
            total_items,
            total_taps,
            percent_complete,
            is_fully_completed: total_items > 0 && completed_items >= total_items,
            item_counts,
        })
    }

    /// Returns global daily & lifetime Tasbih streak statistics from [`UserDb`].
    pub fn tasbih_stats(&self, user_db: &UserDb, today_ymd: &str) -> BayaanResult<TasbihStats> {
        user_db.tasbih_stats(today_ymd)
    }

    /// Increments daily Tasbih progress for `dhikr_id` using the deterministic local calendar date
    /// from [`LocalTimeContext`].
    pub fn increment_tasbih_at(
        &self,
        user_db: &UserDb,
        dhikr_id: &str,
        super_category_id: Option<&str>,
        time: &LocalTimeContext,
        now_ms: i64,
    ) -> BayaanResult<TasbihProgress> {
        time.validate()?;
        let date_ymd = time.date_ymd();
        self.increment_tasbih(user_db, dhikr_id, super_category_id, &date_ymd, now_ms)
    }

    /// Computes super-category daily completion progress for `time.date_ymd()`.
    pub fn daily_progress_for_super_category_at(
        &self,
        user_db: &UserDb,
        super_id: &str,
        time: &LocalTimeContext,
    ) -> BayaanResult<SuperCategoryDailyProgress> {
        time.validate()?;
        let date_ymd = time.date_ymd();
        self.daily_progress_for_super_category(user_db, super_id, &date_ymd)
    }

    /// Returns the global [`AdhkarDailySummary`] from [`UserDb`] for `time`.
    pub fn daily_summary_at(
        &self,
        user_db: &UserDb,
        time: &LocalTimeContext,
    ) -> BayaanResult<AdhkarDailySummary> {
        user_db.get_adhkar_daily_summary(time)
    }

    /// Computes the canonical Tasbih count key for `(dhikr_id, super_category_id)`.
    pub fn count_key_for(&self, dhikr_id: &str, super_category_id: Option<&str>) -> String {
        let scoped = super_category_id.filter(|sid| {
            self.super_category(sid)
                .is_some_and(|sc| sc.dhikr_ids.is_some())
        });
        dhikr_count_key(dhikr_id, scoped)
    }
}

// ── Public Helper Functions ─────────────────────────────────────────────────

/// Builds the canonical `dhikr_counts` key matching `Bayaan/services/adhkar/dhikrCountKey.ts`:
/// `"<super_id>:<dhikr_id>"` for explicit-list super-categories (`morning-adhkar`,
/// `evening-adhkar`), or plain `"<dhikr_id>"` elsewhere.
pub fn dhikr_count_key(dhikr_id: &str, explicit_super_category_id: Option<&str>) -> String {
    match explicit_super_category_id {
        Some(sid) if !sid.is_empty() => format!("{sid}:{dhikr_id}"),
        _ => dhikr_id.to_owned(),
    }
}
