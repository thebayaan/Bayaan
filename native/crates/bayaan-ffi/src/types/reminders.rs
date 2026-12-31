//! The daily reading reminder and Surat Al-Kahf on Fridays.

use bayaan_content::{
    ReminderKind, ReminderNotification, ReminderPreferences, ReminderSync, ScheduledReminder,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiReminderKind {
    Daily,
    Kahf,
}

impl From<FfiReminderKind> for ReminderKind {
    fn from(kind: FfiReminderKind) -> Self {
        match kind {
            FfiReminderKind::Daily => Self::Daily,
            FfiReminderKind::Kahf => Self::Kahf,
        }
    }
}

impl From<ReminderKind> for FfiReminderKind {
    fn from(kind: ReminderKind) -> Self {
        match kind {
            ReminderKind::Daily => Self::Daily,
            ReminderKind::Kahf => Self::Kahf,
        }
    }
}

/// The reminder choices. Times are local clock times in minutes after midnight (`0..=1439`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiReminderPreferences {
    pub daily_enabled: bool,
    pub daily_minutes: u16,
    pub kahf_enabled: bool,
    pub kahf_minutes: u16,
}

impl From<ReminderPreferences> for FfiReminderPreferences {
    fn from(p: ReminderPreferences) -> Self {
        Self {
            daily_enabled: p.daily_enabled,
            daily_minutes: p.daily_minutes,
            kahf_enabled: p.kahf_enabled,
            kahf_minutes: p.kahf_minutes,
        }
    }
}

/// A notification to schedule, at a local date and time of the device's time zone.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiReminderNotification {
    pub kind: FfiReminderKind,
    pub identifier: String,
    pub year: i32,
    pub month: u8,
    pub day: u8,
    pub hour: u8,
    pub minute: u8,
    pub title: String,
    pub body: String,
    /// Keep it with the scheduled notification and hand it back in [`FfiScheduledReminder`].
    pub fingerprint: String,
}

impl From<ReminderNotification> for FfiReminderNotification {
    fn from(n: ReminderNotification) -> Self {
        Self {
            kind: n.reminder.kind.into(),
            identifier: n.reminder.identifier,
            year: n.reminder.year,
            month: n.reminder.month,
            day: n.reminder.day,
            hour: (n.reminder.minutes / 60) as u8,
            minute: (n.reminder.minutes % 60) as u8,
            title: n.title,
            body: n.body,
            fingerprint: n.fingerprint,
        }
    }
}

/// A notification the platform has pending, whether or not it is a reminder.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiScheduledReminder {
    pub identifier: String,
    pub fingerprint: Option<String>,
}

impl From<FfiScheduledReminder> for ScheduledReminder {
    fn from(s: FfiScheduledReminder) -> Self {
        Self {
            identifier: s.identifier,
            fingerprint: s.fingerprint,
        }
    }
}

/// What to do to the pending notifications: cancel every identifier in `cancel`, then schedule
/// every one in `schedule`. A changed reminder is in both.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiReminderSyncPlan {
    pub cancel: Vec<String>,
    pub schedule: Vec<FfiReminderNotification>,
}

impl From<ReminderSync> for FfiReminderSyncPlan {
    fn from(sync: ReminderSync) -> Self {
        Self {
            cancel: sync.cancel,
            schedule: sync.schedule.into_iter().map(Into::into).collect(),
        }
    }
}
