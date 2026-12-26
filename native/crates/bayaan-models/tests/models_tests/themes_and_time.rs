// @ai-generated
//! Reading themes and local time.

use super::*;

#[test]
fn canonical_14_reading_themes_match_develop_baseline() {
    use bayaan_models::{
        AllahNameHighlightColor, BOOKMARK_HIGHLIGHT_ARGB, BOOKMARK_HIGHLIGHT_HEX,
        DARK_READING_THEMES, DEFAULT_DARK_THEME_ID, DEFAULT_LIGHT_THEME_ID, LIGHT_READING_THEMES,
        REWAYAH_DIFF_HIGHLIGHT_ARGB, REWAYAH_DIFF_HIGHLIGHT_HEX, ReadingThemeMode,
        TOTAL_READING_THEMES, all_reading_themes, dark_reading_themes, light_reading_themes,
        reading_theme_by_id, resolve_reading_theme,
    };

    let all = all_reading_themes();
    assert_eq!(all.len(), TOTAL_READING_THEMES);
    assert_eq!(light_reading_themes().len(), 7);
    assert_eq!(dark_reading_themes().len(), 7);
    assert_eq!(LIGHT_READING_THEMES.len(), 7);
    assert_eq!(DARK_READING_THEMES.len(), 7);

    let expected_ids = [
        "default",
        "parchment",
        "white",
        "sage",
        "rose",
        "cool",
        "sand",
        "dark-default",
        "dark-sepia",
        "oled",
        "dark-sage",
        "charcoal",
        "indigo",
        "dark-amber",
    ];
    let actual_ids: Vec<&str> = all.iter().map(|t| t.id.as_str()).collect();
    assert_eq!(actual_ids, expected_ids);

    // Every light theme is positionally paired with its dark counterpart symmetrically.
    let mut seen_ids = HashSet::new();
    for theme in &all {
        assert!(seen_ids.insert(theme.id.clone()));
        assert_eq!(theme.is_dark, theme.mode == ReadingThemeMode::Dark);
        assert_eq!(theme.bookmark_tint_hex, BOOKMARK_HIGHLIGHT_HEX);
        assert_eq!(
            bayaan_models::reading_theme_english_label(&theme.id),
            Some(theme.name.as_str()),
            "StaticReadingTheme.name must match canonical en/content.json label for '{}'",
            theme.id
        );
        let paired = reading_theme_by_id(&theme.paired_theme_id).unwrap();
        assert_eq!(paired.paired_theme_id, theme.id);
        assert_ne!(paired.is_dark, theme.is_dark);
    }

    // Spot-check exact canonical hexes & packed ARGB values from readingThemes.ts.
    let cream = reading_theme_by_id(DEFAULT_LIGHT_THEME_ID).unwrap();
    assert_eq!(cream.name, "Cream");
    assert_eq!(cream.background_hex, "#f4f3ec");
    assert_eq!(cream.background_secondary_hex, "#edebe3");
    assert_eq!(cream.text_hex, "#06151C");
    assert_eq!(cream.text_secondary_hex, "#052c39");
    assert_eq!(cream.card_hex, "#dcdeda");
    assert_eq!(cream.background_argb, 0xFFF4_F3EC);
    assert_eq!(cream.text_argb, 0xFF06_151C);

    let navy = reading_theme_by_id(DEFAULT_DARK_THEME_ID).unwrap();
    assert_eq!(navy.name, "Dark Navy");
    assert!(navy.is_dark);
    assert_eq!(navy.background_hex, "#050b10");
    assert_eq!(navy.background_secondary_hex, "#06151C");
    assert_eq!(navy.text_hex, "#ffffff");
    assert_eq!(navy.text_secondary_hex, "#B0B0B0");
    assert_eq!(navy.card_hex, "#050b10");
    assert_eq!(navy.background_argb, 0xFF05_0B10);

    let oled = reading_theme_by_id("oled").unwrap();
    assert_eq!(oled.background_hex, "#000000");
    assert_eq!(oled.background_argb, 0xFF00_0000);
    assert_eq!(oled.paired_theme_id, "white");

    // Fallback resolution for unknown theme IDs.
    assert_eq!(
        resolve_reading_theme("unknown-theme", false).id,
        DEFAULT_LIGHT_THEME_ID
    );
    assert_eq!(
        resolve_reading_theme("unknown-theme", true).id,
        DEFAULT_DARK_THEME_ID
    );
    assert_eq!(resolve_reading_theme("dark-amber", false).id, "dark-amber");

    // Allah-name highlights & annotation constants.
    assert_eq!(BOOKMARK_HIGHLIGHT_HEX, "#40BEBE");
    assert_eq!(BOOKMARK_HIGHLIGHT_ARGB, 0x5740_BEBE);
    assert_eq!(REWAYAH_DIFF_HIGHLIGHT_HEX, "#FF6B35");
    assert_eq!(REWAYAH_DIFF_HIGHLIGHT_ARGB, 0x4DFF_6B35);
    assert_eq!(AllahNameHighlightColor::ALL.len(), 4);
    for color in AllahNameHighlightColor::ALL {
        assert_eq!(AllahNameHighlightColor::parse(color.as_id()), Some(color));
        assert!(color.light_hex().starts_with('#'));
        assert!(color.dark_hex().starts_with('#'));
        assert_eq!(color.hex_for_mode(false), color.light_hex());
        assert_eq!(color.hex_for_mode(true), color.dark_hex());
    }
    assert_eq!(AllahNameHighlightColor::parse("invalid"), None);
}

#[test]
fn local_time_context_validation_windows_and_unix_roundtrip() {
    use bayaan_models::{AdhkarTimeWindow, LocalTimeContext};

    let thu_before = LocalTimeContext {
        year: 2026,
        month: 4,
        day: 16,
        weekday: 5, // Thursday
        hour: 17,
        minute: 59,
        tz_offset_seconds: -25_200,
    };
    assert!(thu_before.validate().is_ok());
    assert_eq!(thu_before.date_ymd(), "2026-04-16");
    assert_eq!(thu_before.tz_offset_minutes(), -420);
    assert!(!thu_before.is_friday_kahf_window());
    assert!(thu_before.is_situational_evening_adhkar());
    assert_eq!(thu_before.adhkar_clock_window(), AdhkarTimeWindow::Evening);

    let thu_maghrib = LocalTimeContext {
        hour: 18,
        minute: 0,
        ..thu_before
    };
    assert!(thu_maghrib.is_friday_kahf_window());

    let fri_afternoon = LocalTimeContext {
        day: 17,
        weekday: 6, // Friday
        hour: 18,
        minute: 59,
        ..thu_before
    };
    assert!(fri_afternoon.is_friday_kahf_window());

    let fri_evening = LocalTimeContext {
        hour: 19,
        minute: 0,
        ..fri_afternoon
    };
    assert!(!fri_evening.is_friday_kahf_window());

    // Bedtime Al-Mulk window: 21:00..=03:59
    assert!(
        !LocalTimeContext {
            hour: 20,
            ..thu_before
        }
        .is_bedtime_mulk_window()
    );
    assert!(
        LocalTimeContext {
            hour: 21,
            ..thu_before
        }
        .is_bedtime_mulk_window()
    );
    assert!(
        LocalTimeContext {
            hour: 0,
            ..thu_before
        }
        .is_bedtime_mulk_window()
    );
    assert!(
        LocalTimeContext {
            hour: 3,
            ..thu_before
        }
        .is_bedtime_mulk_window()
    );
    assert!(
        !LocalTimeContext {
            hour: 4,
            ..thu_before
        }
        .is_bedtime_mulk_window()
    );

    // Morning vs Evening Adhkar clock boundaries (04:00..=14:59 Morning, 15:00..=03:59 Evening).
    assert_eq!(
        LocalTimeContext {
            hour: 4,
            ..thu_before
        }
        .adhkar_clock_window(),
        AdhkarTimeWindow::Morning
    );
    assert!(
        LocalTimeContext {
            hour: 4,
            ..thu_before
        }
        .is_situational_morning_adhkar()
    );
    assert!(
        !LocalTimeContext {
            hour: 11,
            ..thu_before
        }
        .is_situational_morning_adhkar()
    );
    assert_eq!(
        LocalTimeContext {
            hour: 14,
            ..thu_before
        }
        .adhkar_clock_window(),
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        LocalTimeContext {
            hour: 15,
            ..thu_before
        }
        .adhkar_clock_window(),
        AdhkarTimeWindow::Evening
    );

    // Leap year validation + Unix roundtrip across positive and negative timezone offsets.
    let leap = LocalTimeContext {
        year: 2024,
        month: 2,
        day: 29,
        weekday: 5, // 2024-02-29 was Thursday
        hour: 23,
        minute: 45,
        tz_offset_seconds: 10_800, // UTC+3
    };
    assert!(leap.validate().is_ok());
    let roundtrip = LocalTimeContext::from_unix_ms_with_offset(leap.to_unix_ms(), 10_800);
    assert_eq!(roundtrip, leap);

    let non_leap_feb29 = LocalTimeContext { year: 2025, ..leap };
    assert!(non_leap_feb29.validate().is_err());
    assert!(
        LocalTimeContext {
            month: 13,
            ..thu_before
        }
        .validate()
        .is_err()
    );
    assert!(
        LocalTimeContext {
            weekday: 0,
            ..thu_before
        }
        .validate()
        .is_err()
    );
    assert!(
        LocalTimeContext {
            hour: 24,
            ..thu_before
        }
        .validate()
        .is_err()
    );
    assert!(
        LocalTimeContext {
            minute: 60,
            ..thu_before
        }
        .validate()
        .is_err()
    );
    assert!(
        LocalTimeContext {
            tz_offset_seconds: 70_000,
            ..thu_before
        }
        .validate()
        .is_err()
    );
}
