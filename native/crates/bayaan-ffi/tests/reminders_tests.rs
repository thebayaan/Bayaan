// @ai-generated
//! Reminders as the apps call them: the sync plan (ported from
//! `services/notifications/__tests__/reminderScheduler.test.ts`), the saved choices, what
//! counts as read today, the tap links and the import of the React Native app's choices.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::async_storage::{write_android_rk_storage, write_ios_async_storage};
use bayaan_db::mmkv_v4::{MMKV_STORE_ANALYTICS_AGGREGATION, MmkvV4Builder};
use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiAndroidMigrationPaths, FfiIosMigrationPaths,
    FfiLocalTimeContext, FfiMushafSessionState, FfiReminderKind, FfiReminderPreferences,
    FfiReminderSyncPlan, FfiScheduledReminder,
};
use bayaan_models::{BayaanError, LanguageCode, MushafScript, RewayahId};
use serde_json::{Value, json};

static SEQ: AtomicU64 = AtomicU64::new(0);

struct Sandbox(PathBuf);

impl Sandbox {
    fn new() -> Self {
        let dir = std::env::temp_dir().join(format!(
            "bayaan_ffi_reminders_{}_{}",
            std::process::id(),
            SEQ.fetch_add(1, Ordering::Relaxed)
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(dir.join("Documents/SQLite")).expect("sandbox");
        Self(dir)
    }

    fn engine(&self) -> Arc<BayaanEngine> {
        BayaanEngine::new(BayaanEngineConfig {
            user_db_path: Some(self.path("user.db")),
            ..BayaanEngineConfig::default()
        })
        .expect("engine")
    }

    fn path(&self, name: &str) -> String {
        self.0.join(name).to_string_lossy().into_owned()
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// A December 2026 day at UTC offset 0. The 16th is a Wednesday.
fn at(day: u8, hour: u8, minute: u8) -> FfiLocalTimeContext {
    // 2026-12-01T00:00:00Z
    const DECEMBER_1_MS: i64 = 1_796_083_200_000;
    FfiLocalTimeContext {
        now_unix_ms: DECEMBER_1_MS
            + i64::from(day - 1) * 86_400_000
            + i64::from(hour) * 3_600_000
            + i64::from(minute) * 60_000,
        local_ymd: format!("2026-12-{day:02}"),
        local_hour: hour,
        // 2026-12-01 is a Tuesday (3).
        local_weekday: (day + 1) % 7 + 1,
        tz_offset_minutes: 0,
    }
}

fn now() -> FfiLocalTimeContext {
    at(16, 9, 0)
}

fn sync(
    engine: &BayaanEngine,
    allowed: bool,
    pending: &[FfiScheduledReminder],
) -> Result<FfiReminderSyncPlan, BayaanError> {
    engine.reminder_sync_plan(now(), "Europe/London".to_owned(), allowed, pending.to_vec())
}

/// Does to `pending` what a platform does with `plan`.
fn apply(pending: &mut Vec<FfiScheduledReminder>, plan: &FfiReminderSyncPlan) {
    pending.retain(|p| !plan.cancel.contains(&p.identifier));
    pending.extend(plan.schedule.iter().map(|n| FfiScheduledReminder {
        identifier: n.identifier.clone(),
        fingerprint: Some(n.fingerprint.clone()),
    }));
}

#[test]
fn schedules_the_plan_once_and_leaves_matching_reminders_alone() -> Result<(), BayaanError> {
    let sb = Sandbox::new();
    let engine = sb.engine();
    engine.set_reminder_enabled(FfiReminderKind::Daily, true)?;
    let mut pending = Vec::new();

    let first = sync(&engine, true, &pending)?;
    assert_eq!(first.schedule.len(), 30);
    assert!(first.cancel.is_empty());
    let today = &first.schedule[0];
    assert_eq!(today.kind, FfiReminderKind::Daily);
    assert_eq!(today.identifier, "bayaan-reminder:daily:2026-12-16");
    assert_eq!(
        (today.year, today.month, today.day, today.hour, today.minute),
        (2026, 12, 16, 20, 0)
    );
    assert_eq!(today.title, "Time with the Quran");
    assert_eq!(
        today.body,
        "A few verses today? Pick up where you left off."
    );
    apply(&mut pending, &first);

    let second = sync(&engine, true, &pending)?;
    assert_eq!(second, FfiReminderSyncPlan::default());
    Ok(())
}

#[test]
fn drops_todays_reminder_after_reading_and_reschedules_a_changed_time() -> Result<(), BayaanError> {
    let sb = Sandbox::new();
    let engine = sb.engine();
    engine.set_reminder_enabled(FfiReminderKind::Daily, true)?;
    let mut pending = Vec::new();
    apply(&mut pending, &sync(&engine, true, &[])?);

    engine.record_reminder_activity(now())?;
    let after_reading = sync(&engine, true, &pending)?;
    assert_eq!(after_reading.cancel, ["bayaan-reminder:daily:2026-12-16"]);
    assert!(after_reading.schedule.is_empty());
    apply(&mut pending, &after_reading);
    assert_eq!(pending.len(), 29);

    engine.set_reminder_minutes(FfiReminderKind::Daily, 21 * 60)?;
    let moved = sync(&engine, true, &pending)?;
    assert_eq!(moved.cancel.len(), 29);
    assert_eq!(moved.schedule.len(), 29);
    assert!(moved.schedule.iter().all(|n| n.hour == 21));
    apply(&mut pending, &moved);
    assert_eq!(pending.len(), 29);
    Ok(())
}

#[test]
fn clears_its_reminders_without_the_permission() -> Result<(), BayaanError> {
    let sb = Sandbox::new();
    let engine = sb.engine();
    engine.set_reminder_enabled(FfiReminderKind::Kahf, true)?;
    let mut pending = vec![FfiScheduledReminder {
        identifier: "someone-else".to_owned(),
        fingerprint: None,
    }];
    let allowed = sync(&engine, true, &pending)?;
    assert_eq!(allowed.schedule.len(), 5);
    assert_eq!(allowed.schedule[0].title, "Jumu'ah Mubarak");
    assert_eq!(
        allowed.schedule[0].identifier,
        "bayaan-reminder:kahf:2026-12-18"
    );
    apply(&mut pending, &allowed);

    let refused = sync(&engine, false, &pending)?;
    assert_eq!(refused.cancel.len(), 5);
    assert!(refused.schedule.is_empty());
    apply(&mut pending, &refused);
    assert_eq!(pending.len(), 1);
    assert_eq!(pending[0].identifier, "someone-else");
    Ok(())
}

#[test]
fn a_new_language_or_time_zone_reschedules() -> Result<(), BayaanError> {
    let sb = Sandbox::new();
    let engine = sb.engine();
    engine.set_reminder_enabled(FfiReminderKind::Kahf, true)?;
    let mut pending = Vec::new();
    apply(&mut pending, &sync(&engine, true, &[])?);

    let elsewhere =
        engine.reminder_sync_plan(now(), "Asia/Riyadh".to_owned(), true, pending.clone())?;
    assert_eq!((elsewhere.cancel.len(), elsewhere.schedule.len()), (5, 5));

    engine.set_language(LanguageCode::Ar);
    let arabic = sync(&engine, true, &pending)?;
    assert_eq!((arabic.cancel.len(), arabic.schedule.len()), (5, 5));
    assert_eq!(arabic.schedule[0].title, "جمعة مباركة");
    assert_eq!(arabic.schedule[0].body, "خصّص لحظة لقراءة سورة الكهف اليوم.");
    assert_eq!(
        engine.translate("settings:reminders.channelName".to_owned()),
        "تذكيرات القراءة"
    );
    Ok(())
}

#[test]
fn the_choices_are_saved_and_a_time_past_the_day_is_ignored() -> Result<(), BayaanError> {
    let sb = Sandbox::new();
    let engine = sb.engine();
    let defaults = FfiReminderPreferences {
        daily_enabled: false,
        daily_minutes: 1200,
        kahf_enabled: false,
        kahf_minutes: 600,
    };
    assert_eq!(engine.reminder_preferences()?, defaults);
    assert!(sync(&engine, true, &[])?.schedule.is_empty());

    engine.set_reminder_enabled(FfiReminderKind::Kahf, true)?;
    engine.set_reminder_minutes(FfiReminderKind::Daily, 0)?;
    let chosen = engine.set_reminder_minutes(FfiReminderKind::Kahf, 1440)?;
    let expected = FfiReminderPreferences {
        daily_minutes: 0,
        kahf_enabled: true,
        ..defaults
    };
    assert_eq!(chosen, expected);
    drop(engine);
    assert_eq!(sb.engine().reminder_preferences()?, expected);
    Ok(())
}

#[test]
fn reading_counts_for_its_own_day_only() -> Result<(), BayaanError> {
    let sb = Sandbox::new();
    let engine = sb.engine();
    // The analytics consent has no say in it.
    engine.analytics_set_consent(false)?;
    assert!(!engine.has_read_today(now())?);
    engine.record_reminder_activity(now())?;
    engine.record_reminder_activity(at(16, 23, 59))?;
    assert!(engine.has_read_today(at(16, 22, 0))?);
    assert!(!engine.has_read_today(at(17, 0, 0))?);
    Ok(())
}

#[test]
fn a_tap_opens_the_page_last_read_or_al_kahf() -> Result<(), BayaanError> {
    let sb = Sandbox::new();
    let engine = sb.engine();
    let daily = || engine.reminder_link(FfiReminderKind::Daily);
    assert_eq!(daily(), "bayaan://mushaf?surah=1");
    engine.save_mushaf_session_state(FfiMushafSessionState {
        script: MushafScript::Madani1405,
        rewayah: RewayahId::Hafs,
        page: 293,
        view_mode: "mushaf".to_owned(),
        last_verse_key: None,
        updated_at_ms: 1,
    })?;
    assert_eq!(daily(), "bayaan://mushaf?page=293");
    assert_eq!(
        engine.reminder_link(FfiReminderKind::Kahf),
        "bayaan://mushaf?surah=18"
    );
    engine.parse_deep_link(daily())?;
    assert_eq!(
        engine.reminder_kind_of("bayaan-reminder:kahf:2026-12-18".to_owned()),
        Some(FfiReminderKind::Kahf)
    );
    assert_eq!(engine.reminder_kind_of("download-42".to_owned()), None);
    Ok(())
}

/// The React Native app's saved reminder choices.
fn old_choices() -> BTreeMap<String, String> {
    let state = json!({
        "state": {"dailyEnabled": true, "dailyMinutes": 390,
                  "kahfEnabled": true, "kahfMinutes": 660},
        "version": 1
    });
    BTreeMap::from([("reminders-store".to_owned(), state.to_string())])
}

/// The React Native app's totals of 2026-12-16.
fn write_old_totals(dir: &Path, totals: &Value) {
    std::fs::create_dir_all(dir).expect("mmkv dir");
    let mut store = MmkvV4Builder::new();
    store.put_string("analytics:daily:2026-12-16", &totals.to_string());
    store
        .write_to_dir(dir, MMKV_STORE_ANALYTICS_AGGREGATION)
        .expect("mmkv");
}

const OLD: FfiReminderPreferences = FfiReminderPreferences {
    daily_enabled: true,
    daily_minutes: 390,
    kahf_enabled: true,
    kahf_minutes: 660,
};

#[test]
fn the_android_update_carries_the_choices_and_todays_reading() -> Result<(), BayaanError> {
    let sb = Sandbox::new();
    write_android_rk_storage(&sb.0.join("RKStorage"), &old_choices()).expect("rk storage");
    write_old_totals(
        &sb.0.join("Documents/mmkv"),
        &json!({"pagesRead": 2, "meaningfulListens": 0, "listeningMs": 0}),
    );
    let engine = sb.engine();
    engine.migrate_android_rn_v2(
        FfiAndroidMigrationPaths {
            files_dir: sb.path("Documents"),
            sqlite_dir: sb.path("Documents/SQLite"),
            rk_storage_db_path: Some(sb.path("RKStorage")),
            mmkv_dir: Some(sb.path("Documents/mmkv")),
            widgets_prefs_json: None,
            i18n_util_prefs_json: None,
            current_system_locales: vec!["en-US".to_owned()],
        },
        None,
    )?;

    assert_eq!(engine.reminder_preferences()?, OLD);
    assert!(engine.has_read_today(now())?);
    assert!(!engine.has_read_today(at(17, 9, 0))?);
    let plan = sync(&engine, true, &[])?;
    // Read today, so the daily ones start tomorrow.
    assert_eq!(plan.schedule.len(), 29 + 5);
    assert_eq!(
        plan.schedule[0].identifier,
        "bayaan-reminder:daily:2026-12-17"
    );
    assert_eq!((plan.schedule[0].hour, plan.schedule[0].minute), (6, 30));
    Ok(())
}

#[test]
fn a_choice_made_before_the_ios_update_import_stays() -> Result<(), BayaanError> {
    let sb = Sandbox::new();
    write_ios_async_storage(&sb.0.join("AsyncStorage"), &old_choices()).expect("async storage");
    let engine = sb.engine();
    engine.set_reminder_enabled(FfiReminderKind::Daily, false)?;
    engine.migrate_ios_rn_v2(
        FfiIosMigrationPaths {
            documents_dir: sb.path("Documents"),
            sqlite_dir: sb.path("Documents/SQLite"),
            async_storage_dir: sb.path("AsyncStorage"),
            app_group_dir: sb.path("AppGroup"),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        },
        None,
    )?;

    assert_eq!(
        engine.reminder_preferences()?,
        FfiReminderPreferences {
            daily_enabled: false,
            ..OLD
        }
    );
    assert!(!engine.has_read_today(now())?);
    Ok(())
}
