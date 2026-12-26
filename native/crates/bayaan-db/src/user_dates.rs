//! Pure-Rust civil calendar date helpers (`YYYY-MM-DD`) and streak math.
//!
//! Uses Howard Hinnant's proleptic Gregorian `days_from_civil` algorithm so
//! Khatmah daily targets, leap years, and Tasbih/reading streaks are 100%
//! deterministic without external date-crate dependencies.

use std::collections::BTreeSet;

use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::Connection;

use crate::sqlite::map_sqlite_err;

/// Parses a strict `YYYY-MM-DD` date string into `(year, month, day)`.
pub fn parse_ymd(date_ymd: &str) -> BayaanResult<(i32, u8, u8)> {
    let trimmed = date_ymd.trim();
    let mut parts = trimmed.split('-');
    let Some(y_str) = parts.next() else {
        return Err(invalid_date(date_ymd));
    };
    let Some(m_str) = parts.next() else {
        return Err(invalid_date(date_ymd));
    };
    let Some(d_str) = parts.next() else {
        return Err(invalid_date(date_ymd));
    };
    if parts.next().is_some() || y_str.len() != 4 || m_str.len() != 2 || d_str.len() != 2 {
        return Err(invalid_date(date_ymd));
    }

    let year: i32 = y_str.parse().map_err(|_| invalid_date(date_ymd))?;
    let month: u8 = m_str.parse().map_err(|_| invalid_date(date_ymd))?;
    let day: u8 = d_str.parse().map_err(|_| invalid_date(date_ymd))?;

    if !(1..=12).contains(&month) {
        return Err(invalid_date(date_ymd));
    }
    let max_day = days_in_month(year, month);
    if day == 0 || day > max_day {
        return Err(invalid_date(date_ymd));
    }

    Ok((year, month, day))
}

/// Converts a validated `YYYY-MM-DD` string into days since `1970-01-01`.
pub fn ymd_to_epoch_day(date_ymd: &str) -> BayaanResult<i64> {
    let (y, m, d) = parse_ymd(date_ymd)?;
    Ok(days_from_civil(y, m, d))
}

/// Converts a millisecond UTC timestamp to a `YYYY-MM-DD` string.
pub fn epoch_ms_to_ymd(timestamp_ms: i64) -> String {
    let days = timestamp_ms.div_euclid(86_400_000);
    let (y, m, d) = civil_from_days(days);
    format!("{y:04}-{m:02}-{d:02}")
}

/// Converts a millisecond UTC timestamp to the `YYYY-MM-DD` it was on the device's own clock.
///
/// SQLite does the conversion: it follows the device time zone, including the daylight-saving
/// offset in force at the timestamp. Falls back to the UTC day for a time it cannot represent.
pub(crate) fn epoch_ms_to_local_ymd(conn: &Connection, timestamp_ms: i64) -> BayaanResult<String> {
    let local: Option<String> = conn
        .query_row(
            "SELECT strftime('%Y-%m-%d', ?1, 'unixepoch', 'localtime')",
            [timestamp_ms.div_euclid(1000)],
            |row| row.get(0),
        )
        .map_err(map_sqlite_err)?;
    Ok(local.unwrap_or_else(|| epoch_ms_to_ymd(timestamp_ms)))
}

/// Computes `(current_streak_days, longest_streak_days)` for a set of active
/// `YYYY-MM-DD` dates relative to `today_ymd`.
///
/// Current streak counts consecutive active days ending on `today_ymd`, or
/// ending on `today_ymd - 1` (yesterday) when today has not been logged yet.
pub fn compute_streaks(active_dates: &[String], today_ymd: &str) -> BayaanResult<(u32, u32)> {
    let today = ymd_to_epoch_day(today_ymd)?;

    let mut days = BTreeSet::new();
    for d in active_dates {
        if let Ok(day) = ymd_to_epoch_day(d) {
            days.insert(day);
        }
    }

    if days.is_empty() {
        return Ok((0, 0));
    }

    let mut longest: u32 = 0;
    let mut run: u32 = 0;
    let mut prev: Option<i64> = None;

    for &day in &days {
        if prev == Some(day - 1) {
            run = run.saturating_add(1);
        } else {
            run = 1;
        }
        if run > longest {
            longest = run;
        }
        prev = Some(day);
    }

    let start_day = if days.contains(&today) {
        Some(today)
    } else if days.contains(&(today - 1)) {
        Some(today - 1)
    } else {
        None
    };

    let current = match start_day {
        None => 0,
        Some(mut cursor) => {
            let mut streak: u32 = 0;
            while days.contains(&cursor) {
                streak = streak.saturating_add(1);
                cursor -= 1;
            }
            streak
        }
    };

    Ok((current, longest))
}

fn is_leap_year(year: i32) -> bool {
    (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
}

fn days_in_month(year: i32, month: u8) -> u8 {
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

/// Howard Hinnant's `days_from_civil` (days since 1970-01-01).
fn days_from_civil(year: i32, month: u8, day: u8) -> i64 {
    let y = i64::from(year) - if month <= 2 { 1 } else { 0 };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let m = i64::from(month);
    let d = i64::from(day);
    let doy = (153 * (m + if m > 2 { -3 } else { 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

/// Inverse of [`days_from_civil`].
fn civil_from_days(z: i64) -> (i32, u8, u8) {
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

fn invalid_date(input: &str) -> BayaanError {
    BayaanError::InvalidArgument {
        message: format!("invalid YYYY-MM-DD date '{input}'"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn civil_calendar_leap_year_and_round_trip() {
        assert_eq!(ymd_to_epoch_day("1970-01-01").expect("epoch"), 0);
        assert_eq!(epoch_ms_to_ymd(0), "1970-01-01");
        assert_eq!(
            ymd_to_epoch_day("2024-03-01").expect("mar 1")
                - ymd_to_epoch_day("2024-02-28").expect("feb 28"),
            2
        );
        assert!(parse_ymd("2023-02-29").is_err());
        assert!(parse_ymd("2024-02-29").is_ok());
        assert!(parse_ymd("2024-13-01").is_err());
        assert!(parse_ymd("bad").is_err());
    }

    #[test]
    fn streak_computation_handles_today_yesterday_gaps_and_rollover() {
        let dates: Vec<String> = [
            "2024-02-27",
            "2024-02-28",
            "2024-02-29",
            "2024-03-01",
            // gap
            "2024-03-05",
            "2024-03-06",
        ]
        .into_iter()
        .map(str::to_owned)
        .collect();

        assert_eq!(
            compute_streaks(&dates, "2024-03-06").expect("today"),
            (2, 4)
        );
        assert_eq!(
            compute_streaks(&dates, "2024-03-07").expect("yesterday grace"),
            (2, 4)
        );
        assert_eq!(
            compute_streaks(&dates, "2024-03-08").expect("broken streak"),
            (0, 4)
        );
    }
}
