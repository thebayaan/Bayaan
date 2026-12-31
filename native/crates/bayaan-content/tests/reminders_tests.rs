// @ai-generated
//! The reminder planner, ported from `services/notifications/__tests__/reminderPlan.test.ts`,
//! and the rules around it: the saved choices, what counts as read today and the tap links.

use std::collections::BTreeSet;

use bayaan_content::widget_car_planner::{DeepLinkRoute, parse_deep_link};
use bayaan_content::{
    PlannedReminder, REMINDER_DAILY_DAYS_AHEAD, REMINDER_FRIDAYS_AHEAD, REMINDER_ID_PREFIX,
    ReminderKind, ReminderPreferences, plan_reminders, read_or_listened_on, reminder_link,
    with_active_day,
};
use bayaan_models::LocalTimeContext;

/// A local time in December 2026 or January 2027.
fn local(year: i32, month: u8, day: u8, hour: u8, minute: u8) -> LocalTimeContext {
    let mut time = LocalTimeContext {
        year,
        month,
        day,
        weekday: 1,
        hour,
        minute,
        tz_offset_seconds: 0,
    };
    time.weekday =
        LocalTimeContext::from_unix_ms_with_offset(time.local_epoch_day() * 86_400_000, 0).weekday;
    time
}

/// Wednesday 2026-12-16, 09:00.
fn wednesday_morning() -> LocalTimeContext {
    local(2026, 12, 16, 9, 0)
}

fn stamp(item: &PlannedReminder) -> String {
    format!(
        "{}-{}-{} {:02}:{:02}",
        item.year,
        item.month,
        item.day,
        item.minutes / 60,
        item.minutes % 60
    )
}

fn daily() -> ReminderPreferences {
    ReminderPreferences {
        daily_enabled: true,
        daily_minutes: 20 * 60,
        ..ReminderPreferences::default()
    }
}

fn kahf() -> ReminderPreferences {
    ReminderPreferences {
        kahf_enabled: true,
        kahf_minutes: 10 * 60,
        ..ReminderPreferences::default()
    }
}

#[test]
fn plans_nothing_while_every_reminder_is_off() {
    let off = ReminderPreferences::default();
    assert!(!off.any_enabled());
    assert!(plan_reminders(&off, &wednesday_morning(), false).is_empty());
}

#[test]
fn plans_a_month_of_daily_reminders_at_the_chosen_local_time() {
    let plan = plan_reminders(&daily(), &wednesday_morning(), false);
    assert_eq!(plan.len(), REMINDER_DAILY_DAYS_AHEAD as usize);
    assert!(plan.iter().all(|item| item.kind == ReminderKind::Daily));
    assert_eq!(stamp(&plan[0]), "2026-12-16 20:00");
    assert_eq!(stamp(&plan[1]), "2026-12-17 20:00");
    // Across the new year, still 8 PM local.
    assert_eq!(stamp(&plan[29]), "2027-1-14 20:00");
    let identifiers: BTreeSet<&str> = plan.iter().map(|i| i.identifier.as_str()).collect();
    assert_eq!(identifiers.len(), plan.len());
    assert!(
        identifiers
            .iter()
            .all(|i| i.starts_with(REMINDER_ID_PREFIX))
    );
    assert_eq!(plan[0].identifier, "bayaan-reminder:daily:2026-12-16");
    assert_eq!(plan[29].identifier, "bayaan-reminder:daily:2027-01-14");
}

#[test]
fn skips_today_once_you_have_read_and_a_time_that_has_passed() {
    let after_reading = plan_reminders(&daily(), &wednesday_morning(), true);
    assert_eq!(stamp(&after_reading[0]), "2026-12-17 20:00");
    assert_eq!(after_reading.len(), 29);

    let late_evening = plan_reminders(&daily(), &local(2026, 12, 16, 21, 0), false);
    assert_eq!(stamp(&late_evening[0]), "2026-12-17 20:00");

    // The reminder's own minute has begun: it has passed. The minute before has not.
    let on_the_minute = plan_reminders(&daily(), &local(2026, 12, 16, 20, 0), false);
    assert_eq!(stamp(&on_the_minute[0]), "2026-12-17 20:00");
    let just_before = plan_reminders(&daily(), &local(2026, 12, 16, 19, 59), false);
    assert_eq!(stamp(&just_before[0]), "2026-12-16 20:00");
}

#[test]
fn plans_the_next_fridays_for_al_kahf_read_or_not() {
    let plan = plan_reminders(&kahf(), &wednesday_morning(), true);
    assert_eq!(plan.len(), REMINDER_FRIDAYS_AHEAD as usize);
    assert_eq!(
        plan.iter().map(stamp).collect::<Vec<_>>(),
        [
            "2026-12-18 10:00",
            "2026-12-25 10:00",
            "2027-1-1 10:00",
            "2027-1-8 10:00",
            "2027-1-15 10:00",
        ]
    );
    assert!(plan.iter().all(|item| {
        local(item.year, item.month, item.day, 0, 0).weekday == 6 && item.kind == ReminderKind::Kahf
    }));
    assert_eq!(plan[0].identifier, "bayaan-reminder:kahf:2026-12-18");
}

#[test]
fn moves_to_next_friday_once_this_fridays_time_has_passed() {
    let friday_noon = local(2026, 12, 18, 12, 0);
    let plan = plan_reminders(&kahf(), &friday_noon, false);
    assert_eq!(plan.len(), 5);
    assert_eq!(stamp(&plan[0]), "2026-12-25 10:00");
    let friday_early = plan_reminders(&kahf(), &local(2026, 12, 18, 8, 0), false);
    assert_eq!(stamp(&friday_early[0]), "2026-12-18 10:00");
}

#[test]
fn stays_under_the_64_notifications_ios_keeps_per_app() {
    let both = ReminderPreferences {
        daily_enabled: true,
        daily_minutes: 0,
        kahf_enabled: true,
        kahf_minutes: 1439,
    };
    let plan = plan_reminders(&both, &local(2026, 12, 16, 0, 0), false);
    assert!(plan.len() <= 64);
    assert_eq!(plan.len(), 29 + 5);
}

#[test]
fn the_choices_are_the_old_apps_with_what_was_chosen_here_over_them() {
    let old = r#"{"state":{"dailyEnabled":true,"dailyMinutes":390,"kahfEnabled":true,"kahfMinutes":600},"version":1}"#;
    assert_eq!(
        ReminderPreferences::from_saved(None, Some(old)),
        ReminderPreferences {
            daily_enabled: true,
            daily_minutes: 390,
            kahf_enabled: true,
            kahf_minutes: 600,
        }
    );
    let here = r#"{"kahfEnabled":false,"dailyMinutes":1260}"#;
    assert_eq!(
        ReminderPreferences::from_saved(Some(here), Some(old)),
        ReminderPreferences {
            daily_enabled: true,
            daily_minutes: 1260,
            kahf_enabled: false,
            kahf_minutes: 600,
        }
    );
    assert_eq!(
        ReminderPreferences::from_saved(None, None),
        ReminderPreferences::default()
    );
    assert_eq!(ReminderPreferences::default().daily_minutes, 20 * 60);
    assert_eq!(ReminderPreferences::default().kahf_minutes, 10 * 60);
}

#[test]
fn a_saved_value_that_is_not_valid_keeps_the_default() {
    let bad = r#"{"state":{"dailyEnabled":"yes","dailyMinutes":1440,"kahfMinutes":-1}}"#;
    assert_eq!(
        ReminderPreferences::from_saved(None, Some(bad)),
        ReminderPreferences::default()
    );
    for raw in ["", "null", "[1]", "{\"state\":null}", "{broken"] {
        assert_eq!(
            ReminderPreferences::from_saved(Some(raw), Some(raw)),
            ReminderPreferences::default(),
            "{raw}"
        );
    }
    let half = r#"{"dailyMinutes":90.5,"kahfMinutes":45.0}"#;
    let read = ReminderPreferences::from_saved(Some(half), None);
    assert_eq!((read.daily_minutes, read.kahf_minutes), (1200, 45));
}

#[test]
fn a_page_read_or_a_meaningful_listen_counts_as_read() {
    let day = "2026-12-16";
    assert!(!read_or_listened_on(day, None, None));
    for (totals, counts) in [
        (r#"{"pagesRead":1,"meaningfulListens":0}"#, true),
        (r#"{"pagesRead":0,"meaningfulListens":2}"#, true),
        // Time listened or pages only opened are not enough.
        (
            r#"{"pagesRead":0,"meaningfulListens":0,"listeningMs":90000,"pagesOpened":4}"#,
            false,
        ),
        ("{broken", false),
    ] {
        assert_eq!(
            read_or_listened_on(day, None, Some(totals)),
            counts,
            "{totals}"
        );
    }
    let days = with_active_day(None, day).expect("noted");
    assert!(read_or_listened_on(day, Some(&days), None));
    assert!(!read_or_listened_on("2026-12-17", Some(&days), None));
}

#[test]
fn keeps_only_the_last_days_read_on() {
    let mut saved: Option<String> = None;
    for day in 1..=9 {
        saved = with_active_day(saved.as_deref(), &format!("2026-12-{day:02}"));
    }
    let saved = saved.expect("noted");
    assert!(!read_or_listened_on("2026-12-02", Some(&saved), None));
    assert!(read_or_listened_on("2026-12-03", Some(&saved), None));
    assert!(read_or_listened_on("2026-12-09", Some(&saved), None));
    assert_eq!(with_active_day(Some(&saved), "2026-12-09"), None);
}

#[test]
fn names_the_kind_of_its_own_notifications_only() {
    assert_eq!(
        ReminderKind::from_identifier("bayaan-reminder:daily:2026-12-16"),
        Some(ReminderKind::Daily)
    );
    assert_eq!(
        ReminderKind::from_identifier("bayaan-reminder:kahf:2026-12-18"),
        Some(ReminderKind::Kahf)
    );
    for other in [
        "someone-else",
        "bayaan-reminder:",
        "bayaan-reminder:other:1",
    ] {
        assert_eq!(ReminderKind::from_identifier(other), None, "{other}");
    }
}

#[test]
fn a_tap_opens_al_kahf_or_the_page_last_read() {
    assert_eq!(
        reminder_link(ReminderKind::Kahf, Some(42)),
        "bayaan://mushaf?surah=18"
    );
    assert_eq!(
        reminder_link(ReminderKind::Daily, Some(42)),
        "bayaan://mushaf?page=42"
    );
    assert_eq!(
        reminder_link(ReminderKind::Daily, None),
        "bayaan://mushaf?surah=1"
    );
    // The apps' own link parser takes each of them.
    for link in [
        reminder_link(ReminderKind::Kahf, None),
        reminder_link(ReminderKind::Daily, Some(604)),
        reminder_link(ReminderKind::Daily, None),
    ] {
        let parsed = parse_deep_link(&link).expect("a reader link");
        assert!(
            matches!(parsed.route, DeepLinkRoute::MushafQuery { .. }),
            "{link}"
        );
    }
}
