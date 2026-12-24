// @ai-generated
//! Listening time per surah and day for the car's "On repeat" section, compared with
//! `services/analytics/LocalAggregationStore.ts`, `services/car/CarSnapshotService.ts` and
//! `services/car/snapshot/personalized.ts`.

use bayaan_db::{SurahPlayDays, UserDb};
use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::Connection;
use serde_json::json;

const MINUTE: u64 = 60_000;
const DAY_MS: i64 = 86_400_000;
/// 2026-10-01T00:00:00Z.
const OCT_1_MS: i64 = 1_790_812_800_000;

fn october(day: i64) -> i64 {
    OCT_1_MS + (day - 1) * DAY_MS
}

fn counts(db: &UserDb, today: &str) -> BayaanResult<Vec<(u16, u32, i64)>> {
    Ok(db
        .surah_play_days(today, 30)?
        .into_iter()
        .map(|s: SurahPlayDays| (s.surah_number, s.days, s.last_day_ms))
        .collect())
}

/// An `analytics:daily:<date>` entry as the upgrade import stores it.
fn imported_day(db: &UserDb, date: &str, surahs: serde_json::Value) -> BayaanResult<()> {
    let day = json!({
        "date": date,
        "listeningMs": 0,
        "meaningfulListens": 0,
        "pagesOpened": 0,
        "pagesRead": 0,
        "adhkarSessions": 0,
        "tasbeehCount": 0,
        "surahs": surahs,
        "reciters": {},
    });
    db.set_preference(&format!("analytics:daily:{date}"), &day.to_string(), 1)
}

// personalized.test.ts: "counts the days each surah got at least a minute of listening".
#[test]
fn counts_the_days_each_surah_got_at_least_a_minute() -> BayaanResult<()> {
    let db = UserDb::open_in_memory()?;
    db.record_surah_listening("2026-10-01", 18, 20 * MINUTE)?;
    db.record_surah_listening("2026-10-01", 36, 30_000)?;
    db.record_surah_listening("2026-10-03", 18, MINUTE)?;
    db.record_surah_listening("2026-10-03", 36, 5 * MINUTE)?;
    db.record_surah_listening("2026-10-02", 18, 3 * MINUTE)?;
    assert_eq!(
        counts(&db, "2026-10-03")?,
        [(18, 3, october(3)), (36, 1, october(3))]
    );
    Ok(())
}

#[test]
fn segments_of_one_day_add_up() -> BayaanResult<()> {
    let db = UserDb::open_in_memory()?;
    db.record_surah_listening("2026-10-01", 2, 30_000)?;
    db.record_surah_listening("2026-10-01", 2, 29_999)?;
    db.record_surah_listening("2026-10-01", 3, 0)?;
    assert!(counts(&db, "2026-10-01")?.is_empty());
    db.record_surah_listening("2026-10-01", 2, 1)?;
    assert_eq!(counts(&db, "2026-10-01")?, [(2, 1, october(1))]);
    for surah in [0, 115] {
        assert!(matches!(
            db.record_surah_listening("2026-10-01", surah, MINUTE),
            Err(BayaanError::InvalidArgument { .. })
        ));
    }
    Ok(())
}

// CarSnapshotService.ts reads today and the 29 days before it.
#[test]
fn reads_thirty_days_ending_today() -> BayaanResult<()> {
    let db = UserDb::open_in_memory()?;
    for date in ["2026-09-01", "2026-09-02", "2026-10-01", "2026-10-02"] {
        db.record_surah_listening(date, 18, MINUTE)?;
    }
    // 2026-09-02 is 29 days before 2026-10-01, and 2026-10-02 is tomorrow.
    assert_eq!(counts(&db, "2026-10-01")?, [(18, 2, october(1))]);
    Ok(())
}

// personalized.test.ts "skips malformed dates and surah ids", and CarSnapshotService.test.ts "skips
// an unreadable day of listening history instead of failing".
#[test]
fn skips_malformed_imported_days() -> BayaanResult<()> {
    let db = UserDb::open_in_memory()?;
    imported_day(&db, "not-a-date", json!({"18": 10 * MINUTE}))?;
    imported_day(
        &db,
        "2026-10-01",
        json!({"abc": 10 * MINUTE, "115": 10 * MINUTE, "2": "long"}),
    )?;
    db.set_preference("analytics:daily:2026-10-03", "{corrupt", 1)?;
    imported_day(&db, "2026-10-02", json!({"18": 5 * MINUTE}))?;
    // The native day totals are numbers under longer keys.
    db.set_preference("analytics:daily:listening:2026-10-02", "900000", 1)?;
    db.set_preference("analytics:daily:reading:2026-10-02", "4", 1)?;
    assert_eq!(counts(&db, "2026-10-03")?, [(18, 1, october(2))]);
    Ok(())
}

#[test]
fn each_imported_day_is_added_once_also_after_the_first_read() -> BayaanResult<()> {
    let db = UserDb::open_in_memory()?;
    db.record_surah_listening("2026-10-02", 18, 30_000)?;
    assert!(counts(&db, "2026-10-03")?.is_empty());

    // The upgrade import runs after the database is open.
    imported_day(&db, "2026-10-02", json!({"18": 30_000, "36": 40_000}))?;
    imported_day(&db, "2026-10-01", json!({"18": 2 * MINUTE}))?;
    let expected = [(18, 2, october(2))];
    assert_eq!(counts(&db, "2026-10-03")?, expected);
    // A second read does not add the 40 s of surah 36 again.
    assert_eq!(counts(&db, "2026-10-03")?, expected);
    Ok(())
}

#[test]
fn an_existing_database_gets_the_table_and_its_imported_days() -> BayaanResult<()> {
    let dir = std::env::temp_dir().join(format!("bayaan_fix_onrepeat_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).map_err(|e| BayaanError::InvalidArgument {
        message: e.to_string(),
    })?;
    let path = dir.join("user.db");
    imported_day(&UserDb::open(&path)?, "2026-10-01", json!({"18": MINUTE}))?;
    // A database from a build without the tables, which had already imported the RN data.
    Connection::open(&path)
        .and_then(|c| {
            c.execute_batch("DROP TABLE surah_listening; DROP TABLE surah_listening_seeded;")
        })
        .map_err(|e| BayaanError::InvalidArgument {
            message: e.to_string(),
        })?;

    assert_eq!(
        counts(&UserDb::open(&path)?, "2026-10-01")?,
        [(18, 1, october(1))]
    );
    assert_eq!(
        counts(&UserDb::open(&path)?, "2026-10-01")?,
        [(18, 1, october(1))]
    );
    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}
