//! Morning and Evening time windows: widget periods, window boundaries and
//! session expiry.

use bayaan_models::{AdhkarTimeWindow, LocalTimeContext};

use super::*;

impl AdhkarEngine {
    /// Resolves the widget Adhkar period (`04:00..11:59` Morning, `12:00..03:59` Evening)
    /// and returns its featured dhikr items with evening audio overrides applied when in Evening.
    pub fn featured_dhikr_for_period(&self, period: AdhkarTimeWindow) -> Vec<DhikrEntry> {
        let spec = adhkar_period_spec(period);
        let overrides = self
            .super_category(&spec.super_category_id)
            .map(|sc| &sc.audio_overrides);
        let mut out = Vec::with_capacity(spec.featured_dhikr_ids.len());
        for id in &spec.featured_dhikr_ids {
            if let Some(entry) = self.dhikr(id) {
                let mut item = entry.clone();
                if let Some(ov) = overrides.and_then(|map| map.get(id.as_str())) {
                    item.audio_file = Some(ov.clone());
                }
                out.push(item);
            }
        }
        out
    }

    /// Resolves the full [`SuperCategoryAdhkar`] payload for the widget period at `time`.
    pub fn adhkar_for_widget_period(&self, time: &LocalTimeContext) -> Option<SuperCategoryAdhkar> {
        self.adhkar_for_super_category(widget_adhkar_period(time).super_category_id())
    }

    // ── Deterministic `LocalTimeContext` Helpers (Home / CarPlay / Widgets) ──

    /// Returns the active clock-based Adhkar window (`Morning` 04:00..14:59, `Evening` 15:00..03:59).
    pub const fn active_time_window(time: &LocalTimeContext) -> AdhkarTimeWindow {
        time.adhkar_clock_window()
    }

    /// Returns the situational highlighted Adhkar super-category ID for `time`:
    /// - `"morning-adhkar"` (`04:00..=10:59`)
    /// - `"evening-adhkar"` (`17:00..=20:59`)
    /// - `"before-sleep"` (`21:00..=03:59`)
    /// - `None` during midday (`11:00..=16:59`)
    pub const fn situational_super_category_id(time: &LocalTimeContext) -> Option<&'static str> {
        if time.is_situational_morning_adhkar() {
            Some("morning-adhkar")
        } else if time.is_situational_evening_adhkar() {
            Some("evening-adhkar")
        } else if time.is_bedtime_mulk_window() {
            Some("before-sleep")
        } else {
            None
        }
    }

    /// Returns the featured Morning or Evening super-category for `time`.
    pub fn featured_super_category_for_time(
        &self,
        time: &LocalTimeContext,
    ) -> Option<&AdhkarSuperCategory> {
        self.super_category(Self::active_time_window(time).super_category_id())
    }

    /// Resolves the full [`SuperCategoryAdhkar`] payload for the active Morning/Evening window.
    pub fn adhkar_for_time_window(&self, time: &LocalTimeContext) -> Option<SuperCategoryAdhkar> {
        self.adhkar_for_super_category(Self::active_time_window(time).super_category_id())
    }
}

/// Widget Adhkar period rule matching `modules/bayaan-widgets/src/contextRules.ts`
/// & `targets/widgets/Support/ContentLogic.swift`:
/// `Morning` (`04:00..=11:59` local) vs `Evening` (`12:00..=03:59` local).
pub const fn widget_adhkar_period(time: &LocalTimeContext) -> AdhkarTimeWindow {
    if time.hour >= 4 && time.hour < 12 {
        AdhkarTimeWindow::Morning
    } else {
        AdhkarTimeWindow::Evening
    }
}

/// Returns the canonical Morning or Evening period metadata (`data/widgets/adhkar-periods.json`).
pub fn adhkar_period_spec(period: AdhkarTimeWindow) -> AdhkarPeriodSpec {
    match period {
        AdhkarTimeWindow::Morning => AdhkarPeriodSpec {
            period,
            super_category_id: "morning-adhkar".to_owned(),
            title: "Morning Adhkar".to_owned(),
            arabic_title: "أذكار الصباح".to_owned(),
            featured_dhikr_ids: MORNING_PERIOD_FEATURED_IDS
                .iter()
                .map(|s| (*s).to_owned())
                .collect(),
        },
        AdhkarTimeWindow::Evening => AdhkarPeriodSpec {
            period,
            super_category_id: "evening-adhkar".to_owned(),
            title: "Evening Adhkar".to_owned(),
            arabic_title: "أذكار المساء".to_owned(),
            featured_dhikr_ids: EVENING_PERIOD_FEATURED_IDS
                .iter()
                .map(|s| (*s).to_owned())
                .collect(),
        },
    }
}

/// Computes the UTC Unix millisecond timestamp of the first local Adhkar window boundary
/// (`04:00` or `15:00` local) strictly after `time`, matching `nextWindowBoundaryAfter`
/// in `services/adhkar/timeWindows.ts`.
pub const fn next_adhkar_window_boundary_ms(time: &LocalTimeContext) -> i64 {
    let days = time.local_epoch_day();
    let tz = time.tz_offset_seconds as i64;
    let boundary_local_secs = if time.hour < 4 {
        days.saturating_mul(86_400).saturating_add(4 * 3_600)
    } else if time.hour < 15 {
        days.saturating_mul(86_400).saturating_add(15 * 3_600)
    } else {
        days.saturating_add(1)
            .saturating_mul(86_400)
            .saturating_add(4 * 3_600)
    };
    boundary_local_secs.saturating_sub(tz).saturating_mul(1_000)
}

/// Computes the first local `04:00` or `15:00` boundary strictly after `unix_ms` in `tz_offset_seconds`.
pub fn next_adhkar_window_boundary_after_ms(unix_ms: i64, tz_offset_seconds: i32) -> i64 {
    let ctx = LocalTimeContext::from_unix_ms_with_offset(unix_ms, tz_offset_seconds);
    let days = ctx.local_epoch_day();
    let tz = i64::from(tz_offset_seconds);
    let candidates = [
        days.saturating_mul(86_400)
            .saturating_add(4 * 3_600)
            .saturating_sub(tz)
            .saturating_mul(1_000),
        days.saturating_mul(86_400)
            .saturating_add(15 * 3_600)
            .saturating_sub(tz)
            .saturating_mul(1_000),
        days.saturating_add(1)
            .saturating_mul(86_400)
            .saturating_add(4 * 3_600)
            .saturating_sub(tz)
            .saturating_mul(1_000),
    ];
    candidates
        .into_iter()
        .find(|&c| c > unix_ms)
        .unwrap_or(candidates[2])
}

/// Returns `true` if a persisted Adhkar playback session has expired at `now_unix_ms`,
/// matching `services/adhkar/playback/sessionPersistence.ts:15-39`:
/// - Period lists (`"morning-adhkar"`, `"evening-adhkar"`) expire at the first `04:00` or `15:00`
///   local boundary strictly after `last_active_unix_ms`.
/// - All other lists expire after 24 hours (`86_400_000` ms).
pub fn is_adhkar_session_expired(
    list_id: &str,
    last_active_unix_ms: i64,
    tz_offset_seconds: i32,
    now_unix_ms: i64,
) -> bool {
    if now_unix_ms < last_active_unix_ms {
        return false;
    }
    if matches!(list_id, "morning-adhkar" | "evening-adhkar") {
        now_unix_ms >= next_adhkar_window_boundary_after_ms(last_active_unix_ms, tz_offset_seconds)
    } else {
        now_unix_ms.saturating_sub(last_active_unix_ms) >= ADHKAR_SESSION_MAX_AGE_MS
    }
}
