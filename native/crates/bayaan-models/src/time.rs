//! Deterministic wall-clock local time context for CarPlay, Home, Widgets, and Adhkar.
//!
//! Passed across UniFFI from iOS (`Calendar.current`) and Android (`ZonedDateTime`)
//! so Rust never calls OS timezone APIs directly and all situational rules (Friday Al-Kahf,
//! Bedtime Al-Mulk, Morning/Evening Adhkar, daily streak rollovers) are 100% deterministic.

use serde::{Deserialize, Serialize};

use crate::content::AdhkarTimeWindow;
use crate::error::{BayaanError, BayaanResult};

/// Deterministic local wall-clock time snapshot.
///
/// `weekday` follows Gregorian `Calendar.component(.weekday)` numbering:
/// `1 = Sunday`, `2 = Monday`, `3 = Tuesday`, `4 = Wednesday`,
/// `5 = Thursday`, `6 = Friday`, `7 = Saturday`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Record)]
pub struct LocalTimeContext {
    /// Proleptic Gregorian year (e.g. `2026`).
    pub year: i32,
    /// Month of year (`1..=12`).
    pub month: u8,
    /// Day of month (`1..=31`).
    pub day: u8,
    /// Gregorian weekday (`1 = Sun .. 7 = Sat`).
    pub weekday: u8,
    /// Hour of day (`0..=23`).
    pub hour: u8,
    /// Minute of hour (`0..=59`).
    pub minute: u8,
    /// Local timezone offset from UTC in seconds (e.g. `-28800` for UTC-8, `+10800` for UTC+3).
    pub tz_offset_seconds: i32,
}

impl LocalTimeContext {
    /// Validates all calendar and clock fields (`month`, `day`, `weekday`, `hour`, `minute`).
    pub fn validate(&self) -> BayaanResult<()> {
        if !(1..=12).contains(&self.month) {
            return Err(BayaanError::InvalidArgument {
                message: format!("invalid month {}: expected 1..=12", self.month),
            });
        }
        let max_day = days_in_month(self.year, self.month);
        if self.day == 0 || self.day > max_day {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "invalid day {} for {:04}-{:02}: expected 1..={max_day}",
                    self.day, self.year, self.month
                ),
            });
        }
        if !(1..=7).contains(&self.weekday) {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "invalid weekday {}: expected 1..=7 (1=Sun..7=Sat)",
                    self.weekday
                ),
            });
        }
        if self.hour > 23 {
            return Err(BayaanError::InvalidArgument {
                message: format!("invalid hour {}: expected 0..=23", self.hour),
            });
        }
        if self.minute > 59 {
            return Err(BayaanError::InvalidArgument {
                message: format!("invalid minute {}: expected 0..=59", self.minute),
            });
        }
        if self.tz_offset_seconds.abs() > 18 * 3600 {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "invalid tz_offset_seconds {}: expected within +/-64800",
                    self.tz_offset_seconds
                ),
            });
        }
        Ok(())
    }

    /// Formats the local calendar date as `"YYYY-MM-DD"`.
    pub fn date_ymd(&self) -> String {
        format!("{:04}-{:02}-{:02}", self.year, self.month, self.day)
    }

    /// Timezone offset from UTC in whole minutes.
    pub const fn tz_offset_minutes(&self) -> i32 {
        self.tz_offset_seconds / 60
    }

    /// True during the Friday Al-Kahf window:
    /// Thursday (`weekday == 5`) from `18:00` onward OR Friday (`weekday == 6`) before `19:00`.
    pub const fn is_friday_kahf_window(&self) -> bool {
        (self.weekday == 5 && self.hour >= 18) || (self.weekday == 6 && self.hour < 19)
    }

    /// True during the Bedtime Al-Mulk window (`21:00..=23:59` or `00:00..=03:59`).
    pub const fn is_bedtime_mulk_window(&self) -> bool {
        self.hour >= 21 || self.hour < 4
    }

    /// True during the situational Morning Adhkar highlight window (`04:00..=10:59`).
    pub const fn is_situational_morning_adhkar(&self) -> bool {
        self.hour >= 4 && self.hour < 11
    }

    /// True during the situational Evening Adhkar highlight window (`17:00..=20:59`).
    pub const fn is_situational_evening_adhkar(&self) -> bool {
        self.hour >= 17 && self.hour < 21
    }

    /// Returns the clock-based Adhkar window matching `services/adhkar/timeWindows.ts`:
    /// `Morning` (`04:00..=14:59`) vs `Evening` (`15:00..=03:59`).
    pub const fn adhkar_clock_window(&self) -> AdhkarTimeWindow {
        if self.hour >= 4 && self.hour < 15 {
            AdhkarTimeWindow::Morning
        } else {
            AdhkarTimeWindow::Evening
        }
    }

    /// Constructs a deterministic [`LocalTimeContext`] from a UTC Unix timestamp in milliseconds
    /// and a local timezone offset in seconds (using Howard Hinnant's proleptic Gregorian calendar).
    pub fn from_unix_ms_with_offset(unix_ms: i64, tz_offset_seconds: i32) -> Self {
        let local_secs = unix_ms
            .div_euclid(1_000)
            .saturating_add(i64::from(tz_offset_seconds));
        let days = local_secs.div_euclid(86_400);
        let secs_of_day = local_secs.rem_euclid(86_400);
        let (year, month, day) = civil_from_days(days);
        // 1970-01-01 was Thursday (weekday = 5 in 1=Sun..7=Sat)
        let weekday = ((days + 4).rem_euclid(7) + 1) as u8;
        let hour = (secs_of_day / 3_600) as u8;
        let minute = ((secs_of_day % 3_600) / 60) as u8;
        Self {
            year,
            month,
            day,
            weekday,
            hour,
            minute,
            tz_offset_seconds,
        }
    }

    /// Computes proleptic Gregorian days since `1970-01-01` for this local date.
    pub const fn local_epoch_day(&self) -> i64 {
        days_from_civil(self.year, self.month, self.day)
    }

    /// Converts this local calendar timestamp (at second 0) back into UTC Unix milliseconds.
    pub const fn to_unix_ms(&self) -> i64 {
        let days = self.local_epoch_day();
        let local_secs = days
            .saturating_mul(86_400)
            .saturating_add((self.hour as i64) * 3_600)
            .saturating_add((self.minute as i64) * 60);
        local_secs
            .saturating_sub(self.tz_offset_seconds as i64)
            .saturating_mul(1_000)
    }
}

const fn is_leap_year(year: i32) -> bool {
    (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
}

const fn days_in_month(year: i32, month: u8) -> u8 {
    match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 => {
            if is_leap_year(year) {
                29
            } else {
                28
            }
        }
        _ => 0,
    }
}

const fn days_from_civil(year: i32, month: u8, day: u8) -> i64 {
    let y = (year as i64) - if month <= 2 { 1 } else { 0 };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let m = month as i64;
    let d = day as i64;
    let doy = (153 * (m + if m > 2 { -3 } else { 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

const fn civil_from_days(z: i64) -> (i32, u8, u8) {
    let z = z + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = mp + if mp < 10 { 3 } else { -9 };
    let year = y + if m <= 2 { 1 } else { 0 };
    (year as i32, m as u8, d as u8)
}
