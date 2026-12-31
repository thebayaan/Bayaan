//! Reminders: the saved choices, the sync plan of the pending notifications, what counts as
//! read today and the link a tap opens. The platform asks for the permission, schedules and
//! shows the notifications.

use bayaan_content::{
    REMINDER_ACTIVE_DAYS_PREF_KEY, REMINDER_PREFERENCES_PREF_KEY, ReminderKind,
    ReminderNotification, ReminderPreferences, ScheduledReminder, is_minute_of_day, plan_reminders,
    read_or_listened_on, reminder_link, sync_reminders, with_active_day,
};
use bayaan_db::async_storage::KEY_REMINDERS_STORE;
use bayaan_models::BayaanError;
use serde_json::{Map, Value};

use super::{BayaanEngine, current_unix_ms, lock_state, read_lock};
use crate::types::{
    FfiLocalTimeContext, FfiReminderKind, FfiReminderPreferences, FfiReminderSyncPlan,
    FfiScheduledReminder, FfiUserDataDomain,
};

impl BayaanEngine {
    fn load_reminder_preferences(&self) -> Result<ReminderPreferences, BayaanError> {
        let chosen_here = self.user_db.get_preference(REMINDER_PREFERENCES_PREF_KEY)?;
        let old_app = self.user_db.get_preference(KEY_REMINDERS_STORE)?;
        Ok(ReminderPreferences::from_saved(
            chosen_here.as_deref(),
            old_app.as_deref(),
        ))
    }

    /// Saves one field chosen here. Only the chosen fields are saved, so that the others still
    /// come from the old app's choices when those are carried over later.
    fn save_reminder_choice(
        &self,
        field: &str,
        value: Value,
    ) -> Result<FfiReminderPreferences, BayaanError> {
        {
            let _settings_guard = lock_state(&self.app_settings_lock, "app_settings")?;
            let mut saved: Map<String, Value> = self
                .user_db
                .get_preference(REMINDER_PREFERENCES_PREF_KEY)?
                .and_then(|raw| serde_json::from_str(&raw).ok())
                .unwrap_or_default();
            saved.insert(field.to_owned(), value);
            self.user_db.set_preference(
                REMINDER_PREFERENCES_PREF_KEY,
                &Value::Object(saved).to_string(),
                current_unix_ms(),
            )?;
        }
        self.emit_user_data_changed(vec![FfiUserDataDomain::Settings]);
        Ok(self.load_reminder_preferences()?.into())
    }

    fn read_or_listened(&self, date_ymd: &str) -> Result<bool, BayaanError> {
        let active_days = self.user_db.get_preference(REMINDER_ACTIVE_DAYS_PREF_KEY)?;
        let old_app_totals = self
            .user_db
            .get_preference(&format!("analytics:daily:{date_ymd}"))?;
        Ok(read_or_listened_on(
            date_ymd,
            active_days.as_deref(),
            old_app_totals.as_deref(),
        ))
    }

    fn last_read_page(&self) -> Option<u16> {
        let in_reader = self.get_mushaf_session_state().ok().flatten();
        in_reader
            .map(|session| session.page)
            .or_else(|| {
                let progress = self.user_db.get_reading_progress("default").ok().flatten();
                progress.map(|progress| progress.last_page)
            })
            .filter(|page| (1..=604).contains(page))
    }
}

#[uniffi::export]
impl BayaanEngine {
    /// The reminder choices in effect. Until something is chosen here, they are the ones the
    /// React Native app had saved.
    pub fn reminder_preferences(&self) -> Result<FfiReminderPreferences, BayaanError> {
        Ok(self.load_reminder_preferences()?.into())
    }

    /// Turns a reminder on or off and returns the choices. Ask for the notification permission
    /// when turning one on; a refusal keeps the choice.
    pub fn set_reminder_enabled(
        &self,
        kind: FfiReminderKind,
        enabled: bool,
    ) -> Result<FfiReminderPreferences, BayaanError> {
        let field = match kind {
            FfiReminderKind::Daily => "dailyEnabled",
            FfiReminderKind::Kahf => "kahfEnabled",
        };
        self.save_reminder_choice(field, Value::Bool(enabled))
    }

    /// Sets a reminder's local time, in minutes after midnight, and returns the choices. A value
    /// past the end of the day changes nothing.
    pub fn set_reminder_minutes(
        &self,
        kind: FfiReminderKind,
        minutes: u16,
    ) -> Result<FfiReminderPreferences, BayaanError> {
        if !is_minute_of_day(minutes) {
            return self.reminder_preferences();
        }
        let field = match kind {
            FfiReminderKind::Daily => "dailyMinutes",
            FfiReminderKind::Kahf => "kahfMinutes",
        };
        self.save_reminder_choice(field, Value::from(minutes))
    }

    /// Notes that the person read or listened on the local day of `time`: a Mushaf page shown
    /// long enough to count as read, or a meaningful listen in the main player. It stays on the
    /// device, so it does not depend on the analytics consent. Emits no event.
    pub fn record_reminder_activity(&self, time: FfiLocalTimeContext) -> Result<(), BayaanError> {
        let date_ymd = time.to_model()?.date_ymd();
        let _settings_guard = lock_state(&self.app_settings_lock, "app_settings")?;
        let saved = self.user_db.get_preference(REMINDER_ACTIVE_DAYS_PREF_KEY)?;
        if let Some(days) = with_active_day(saved.as_deref(), &date_ymd) {
            self.user_db
                .set_preference(REMINDER_ACTIVE_DAYS_PREF_KEY, &days, current_unix_ms())?;
        }
        Ok(())
    }

    /// Whether the person has read or listened on the local day of `time`.
    pub fn has_read_today(&self, time: FfiLocalTimeContext) -> Result<bool, BayaanError> {
        self.read_or_listened(&time.to_model()?.date_ymd())
    }

    /// What to change so that the pending notifications match the choices, at `now`.
    ///
    /// `time_zone_id` names the zone the platform schedules in: a change of it reschedules.
    /// `notifications_allowed`: without the permission, every pending reminder is cancelled and
    /// nothing is scheduled. `scheduled`: all pending notifications, or at least every one whose
    /// identifier starts with `bayaan-reminder:`.
    pub fn reminder_sync_plan(
        &self,
        now: FfiLocalTimeContext,
        time_zone_id: String,
        notifications_allowed: bool,
        scheduled: Vec<FfiScheduledReminder>,
    ) -> Result<FfiReminderSyncPlan, BayaanError> {
        let now = now.to_model()?;
        let wanted = if notifications_allowed {
            let preferences = self.load_reminder_preferences()?;
            let read_today = self.read_or_listened(&now.date_ymd())?;
            plan_reminders(&preferences, &now, read_today)
        } else {
            Vec::new()
        };
        let wanted = {
            let locales = read_lock(&self.locales, "locales")?;
            wanted
                .into_iter()
                .map(|reminder| {
                    let title = locales.t(reminder.kind.title_key());
                    let body = locales.t(reminder.kind.body_key());
                    ReminderNotification::new(reminder, title, body, &time_zone_id)
                })
                .collect()
        };
        let scheduled: Vec<ScheduledReminder> = scheduled.into_iter().map(Into::into).collect();
        Ok(sync_reminders(wanted, &scheduled).into())
    }

    /// The `bayaan://` link a tap on a reminder opens. Ask at the time of the tap: the daily
    /// reminder goes to the page last read by then.
    pub fn reminder_link(&self, kind: FfiReminderKind) -> String {
        reminder_link(kind.into(), self.last_read_page())
    }

    /// The kind of a reminder by its notification identifier, also for one the React Native app
    /// scheduled. `None` for any other notification.
    pub fn reminder_kind_of(&self, identifier: String) -> Option<FfiReminderKind> {
        ReminderKind::from_identifier(&identifier).map(Into::into)
    }
}
