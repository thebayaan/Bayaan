//! The daily reading reminder and Surat Al-Kahf on Fridays: the choices, the reminders to have
//! scheduled, what to change to match them, and what counts as having read today. A port of
//! `store/remindersStore.ts`, `services/notifications/reminderPlan.ts` and `syncOnce` /
//! `hasReadToday` of `services/notifications/reminderScheduler.ts`.
//!
//! All times are local wall-clock times. The platform turns a planned date and time into an
//! instant with its own calendar, so 8 PM stays 8 PM after a time-zone change.

use bayaan_db::async_storage::parse_reminders_store;
use bayaan_models::LocalTimeContext;
use serde_json::Value;

use crate::widget_car_planner::{DeepLinkRoute, build_deep_link_url};

/// Every identifier the apps schedule starts with this.
pub const REMINDER_ID_PREFIX: &str = "bayaan-reminder:";

/// Days of daily reminders scheduled ahead. They are one-off notifications, so that a day
/// already read can be left out. iOS keeps at most 64 pending notifications per app: 30 daily
/// and 5 Fridays fit. The window only runs out after a month without opening the app.
pub const REMINDER_DAILY_DAYS_AHEAD: u32 = 30;
pub const REMINDER_FRIDAYS_AHEAD: u32 = 5;

/// The choices made in this app, as a JSON object holding only the fields chosen here.
pub const REMINDER_PREFERENCES_PREF_KEY: &str = "app:reminders:v1";
/// The last local days (`YYYY-MM-DD`) the person read or listened on, as a JSON array.
pub const REMINDER_ACTIVE_DAYS_PREF_KEY: &str = "app:reminders:active_days:v1";
/// More than one, so that going west across the date line does not forget "today".
const ACTIVE_DAYS_KEPT: usize = 7;

const MINUTES_PER_DAY: u16 = 24 * 60;
/// `LocalTimeContext::weekday` of Friday (`1 = Sunday`).
const FRIDAY: u8 = 6;
const SURAH_AL_KAHF: u16 = 18;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ReminderKind {
    Daily,
    Kahf,
}

impl ReminderKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Daily => "daily",
            Self::Kahf => "kahf",
        }
    }

    /// The kind of a reminder scheduled by these apps or by the React Native app, which use
    /// the same identifiers. `None` for any other notification.
    pub fn from_identifier(identifier: &str) -> Option<Self> {
        let (kind, _day) = identifier
            .strip_prefix(REMINDER_ID_PREFIX)?
            .split_once(':')?;
        match kind {
            "daily" => Some(Self::Daily),
            "kahf" => Some(Self::Kahf),
            _ => None,
        }
    }

    /// The `bayaan-i18n` key of the notification's title.
    pub const fn title_key(self) -> &'static str {
        match self {
            Self::Daily => "settings:reminders.notification.daily.title",
            Self::Kahf => "settings:reminders.notification.kahf.title",
        }
    }

    /// The `bayaan-i18n` key of the notification's text.
    pub const fn body_key(self) -> &'static str {
        match self {
            Self::Daily => "settings:reminders.notification.daily.body",
            Self::Kahf => "settings:reminders.notification.kahf.body",
        }
    }
}

/// The deep link a tap on a reminder opens: Al-Kahf, or for the daily reminder the page last
/// read, or Al-Fatihah when nothing was read yet.
pub fn reminder_link(kind: ReminderKind, last_read_page: Option<u16>) -> String {
    let (page, surah) = match (kind, last_read_page.filter(|&page| page > 0)) {
        (ReminderKind::Kahf, _) => (None, Some(SURAH_AL_KAHF)),
        (ReminderKind::Daily, Some(page)) => (Some(page), None),
        (ReminderKind::Daily, None) => (None, Some(1)),
    };
    build_deep_link_url(&DeepLinkRoute::MushafQuery {
        page,
        surah,
        ayah: None,
        anchor: None,
        rewayah: None,
        theme: None,
    })
}

/// The reminder choices. Times are minutes after local midnight.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ReminderPreferences {
    pub daily_enabled: bool,
    pub daily_minutes: u16,
    /// Surat Al-Kahf on Fridays.
    pub kahf_enabled: bool,
    pub kahf_minutes: u16,
}

impl Default for ReminderPreferences {
    fn default() -> Self {
        Self {
            daily_enabled: false,
            daily_minutes: 20 * 60,
            kahf_enabled: false,
            kahf_minutes: 10 * 60,
        }
    }
}

pub const fn is_minute_of_day(minutes: u16) -> bool {
    minutes < MINUTES_PER_DAY
}

impl ReminderPreferences {
    /// The choices in effect: the defaults, then what the React Native app had saved
    /// (`reminders-store`, carried over at the update), then what was chosen in this app.
    pub fn from_saved(chosen_here: Option<&str>, old_app: Option<&str>) -> Self {
        let mut out = Self::default();
        for raw in [old_app, chosen_here].into_iter().flatten() {
            let Ok(value) = serde_json::from_str::<Value>(raw) else {
                continue;
            };
            let saved = parse_reminders_store(value.get("state").unwrap_or(&value));
            out.daily_enabled = saved.daily_enabled.unwrap_or(out.daily_enabled);
            out.daily_minutes = saved.daily_minutes.unwrap_or(out.daily_minutes);
            out.kahf_enabled = saved.kahf_enabled.unwrap_or(out.kahf_enabled);
            out.kahf_minutes = saved.kahf_minutes.unwrap_or(out.kahf_minutes);
        }
        out
    }

    pub const fn any_enabled(&self) -> bool {
        self.daily_enabled || self.kahf_enabled
    }
}

/// One reminder to have scheduled, at a local date and time.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannedReminder {
    pub kind: ReminderKind,
    /// Stable per local day, so a re-plan replaces rather than duplicates.
    pub identifier: String,
    pub year: i32,
    pub month: u8,
    pub day: u8,
    /// Minutes after local midnight.
    pub minutes: u16,
}

/// The local date `days` after 1970-01-01, at midnight.
fn date_of_epoch_day(days: i64) -> LocalTimeContext {
    LocalTimeContext::from_unix_ms_with_offset(days.saturating_mul(86_400_000), 0)
}

fn planned(kind: ReminderKind, date: &LocalTimeContext, minutes: u16) -> PlannedReminder {
    PlannedReminder {
        kind,
        identifier: format!("{REMINDER_ID_PREFIX}{}:{}", kind.as_str(), date.date_ymd()),
        year: date.year,
        month: date.month,
        day: date.day,
        minutes,
    }
}

/// The reminders to have scheduled from `now`: the daily ones first, then the Fridays.
///
/// `read_today`: the person has already read or listened today, so today's daily reminder is
/// left out. The Friday reminder is about one surah, so it stays.
pub fn plan_reminders(
    preferences: &ReminderPreferences,
    now: &LocalTimeContext,
    read_today: bool,
) -> Vec<PlannedReminder> {
    let today = now.local_epoch_day();
    let now_minutes = u16::from(now.hour) * 60 + u16::from(now.minute);
    // A planned time is a whole minute, so today's has passed once its minute has begun.
    let passed = |offset: u32, minutes: u16| offset == 0 && minutes <= now_minutes;
    let mut plan = Vec::new();
    if preferences.daily_enabled {
        let minutes = preferences.daily_minutes;
        for offset in 0..REMINDER_DAILY_DAYS_AHEAD {
            if (offset == 0 && read_today) || passed(offset, minutes) {
                continue;
            }
            let date = date_of_epoch_day(today + i64::from(offset));
            plan.push(planned(ReminderKind::Daily, &date, minutes));
        }
    }
    if preferences.kahf_enabled {
        let minutes = preferences.kahf_minutes;
        let until_friday = u32::from((FRIDAY + 7 - date_of_epoch_day(today).weekday) % 7);
        // One week more than needed, for a Friday whose time has passed today.
        plan.extend(
            (0..=REMINDER_FRIDAYS_AHEAD)
                .map(|week| until_friday + week * 7)
                .filter(|&offset| !passed(offset, minutes))
                .take(REMINDER_FRIDAYS_AHEAD as usize)
                .map(|offset| {
                    let date = date_of_epoch_day(today + i64::from(offset));
                    planned(ReminderKind::Kahf, &date, minutes)
                }),
        );
    }
    plan
}

/// A planned reminder with its words.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReminderNotification {
    pub reminder: PlannedReminder,
    pub title: String,
    pub body: String,
    /// What a scheduled notification must carry to be kept as it is: the local date and time,
    /// the time zone the platform turned it into an instant in, and the words.
    pub fingerprint: String,
}

impl ReminderNotification {
    pub fn new(reminder: PlannedReminder, title: String, body: String, time_zone_id: &str) -> Self {
        let at = format!(
            "{:04}-{:02}-{:02}T{:02}:{:02}",
            reminder.year,
            reminder.month,
            reminder.day,
            reminder.minutes / 60,
            reminder.minutes % 60
        );
        let fingerprint = serde_json::json!([at, time_zone_id, title, body]).to_string();
        Self {
            reminder,
            title,
            body,
            fingerprint,
        }
    }
}

/// A notification the platform has pending.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ScheduledReminder {
    pub identifier: String,
    /// The fingerprint it was scheduled with; `None` when it carries none.
    pub fingerprint: Option<String>,
}

/// What to do to the pending notifications: cancel first, then schedule.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ReminderSync {
    pub cancel: Vec<String>,
    pub schedule: Vec<ReminderNotification>,
}

/// Matches the pending notifications to `wanted`. A pending reminder that is as wanted stays.
/// Notifications that are not reminders are left alone.
pub fn sync_reminders(
    wanted: Vec<ReminderNotification>,
    scheduled: &[ScheduledReminder],
) -> ReminderSync {
    let as_wanted = |pending: &ScheduledReminder, item: &ReminderNotification| {
        pending.identifier == item.reminder.identifier
            && pending.fingerprint.as_deref() == Some(item.fingerprint.as_str())
    };
    let cancel = scheduled
        .iter()
        .filter(|pending| pending.identifier.starts_with(REMINDER_ID_PREFIX))
        .filter(|pending| !wanted.iter().any(|item| as_wanted(pending, item)))
        .map(|pending| pending.identifier.clone())
        .collect();
    let schedule = wanted
        .into_iter()
        .filter(|item| !scheduled.iter().any(|pending| as_wanted(pending, item)))
        .collect();
    ReminderSync { cancel, schedule }
}

fn saved_days(saved: Option<&str>) -> Vec<String> {
    saved
        .and_then(|raw| serde_json::from_str(raw).ok())
        .unwrap_or_default()
}

/// The saved days with `day` noted, or `None` when it is already there.
pub fn with_active_day(saved: Option<&str>, day: &str) -> Option<String> {
    let mut days = saved_days(saved);
    if days.iter().any(|d| d == day) {
        return None;
    }
    days.push(day.to_owned());
    let dropped = days.len().saturating_sub(ACTIVE_DAYS_KEPT);
    days.drain(..dropped);
    Some(serde_json::json!(days).to_string())
}

/// Whether the person read or listened on `day`: noted by this app, or counted by the React
/// Native app before the update (`analytics:daily:<day>`, a page read or a meaningful listen).
pub fn read_or_listened_on(
    day: &str,
    active_days: Option<&str>,
    old_app_totals: Option<&str>,
) -> bool {
    if saved_days(active_days).iter().any(|d| d == day) {
        return true;
    }
    old_app_totals
        .and_then(|raw| serde_json::from_str::<Value>(raw).ok())
        .is_some_and(|totals| {
            ["pagesRead", "meaningfulListens"]
                .iter()
                .any(|name| totals.get(name).and_then(Value::as_f64) > Some(0.0))
        })
}
