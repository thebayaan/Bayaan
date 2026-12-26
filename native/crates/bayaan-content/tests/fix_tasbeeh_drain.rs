// @ai-generated
//! The widget Tasbeeh drain applies the whole queue or nothing: the caller queues the same payload
//! again after an error.

use std::collections::BTreeMap;
use std::error::Error;

use bayaan_content::widget_car_planner::reconcile_pending_widget_tasbeeh_into_db;
use bayaan_db::UserDb;
use bayaan_models::LocalTimeContext;
use rusqlite::Connection;

type TestResult = Result<(), Box<dyn Error>>;

#[test]
fn a_failed_tasbeeh_drain_applies_none_of_the_queue() -> TestResult {
    let dir = std::env::temp_dir().join(format!("bayaan-tasbeeh-drain-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir)?;
    let path = dir.join("user.db");
    let db = UserDb::open(&path)?;
    let today = LocalTimeContext {
        year: 2026,
        month: 12,
        day: 11,
        weekday: 6,
        hour: 9,
        minute: 0,
        tz_offset_seconds: 0,
    };
    let pending = r#"[{"dhikrId":"91","count":33,"day":"2026-12-11"},
        {"dhikrId":"95","count":10,"day":"2026-12-11"}]"#;
    let drain =
        || reconcile_pending_widget_tasbeeh_into_db(&db, pending, &today, 1, &BTreeMap::new());
    let count = |key: &str| {
        db.get_tasbih_progress(key, "2026-12-11")
            .map(|p| p.map(|p| p.count))
    };

    // The write of the second dhikr fails.
    let raw = Connection::open(&path)?;
    raw.execute_batch(
        "CREATE TRIGGER fail BEFORE INSERT ON tasbih_daily_counts WHEN NEW.dhikr_key = '95'
         BEGIN SELECT RAISE(ABORT, 'x'); END;",
    )?;
    assert!(drain().is_err());
    assert_eq!(count("91")?, None);

    raw.execute_batch("DROP TRIGGER fail;")?;
    assert_eq!(drain()?.applied_increments, 43);
    assert_eq!((count("91")?, count("95")?), (Some(33), Some(10)));
    std::fs::remove_dir_all(&dir)?;
    Ok(())
}
