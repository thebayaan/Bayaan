//! Carries the settings of the RN app over to the preferences the native apps read.

use std::collections::BTreeMap;

use bayaan_audio::MIN_PLAYBACK_SPEED;
use bayaan_content::native_translation_id;
use bayaan_db::UserDb;
use bayaan_i18n::{LanguagePreference, resolve_language_preference, supported_languages};
use bayaan_models::{
    AllahNameHighlightColor, BayaanError, LanguageCode, MushafRenderer, MushafScript,
    ReadingThemeMode, RewayahId, VerseKey, reading_theme_by_id,
};
use serde_json::Value;

use super::settings_store::{
    ALLAH_NAME_COLOR_PREF_KEY, APP_SETTINGS_PREF_KEY, MUSHAF_SESSION_PREF_KEY,
    READING_AIDS_PREF_KEY, SavedReadingAidsEntry,
};
use crate::types::{FfiAppSettingsSnapshot, FfiMushafSessionState};

/// Set once the settings of the RN app were carried over.
const APP_SETTINGS_IMPORTED_PREF_KEY: &str = "app:settings:rn_imported";

fn parse_pref_json(user_db: &UserDb, key: &str) -> Result<Option<Value>, BayaanError> {
    let Some(raw) = user_db.get_preference(key)? else {
        return Ok(None);
    };
    Ok(serde_json::from_str::<Value>(&raw).ok())
}

pub(super) fn parse_pref_str(user_db: &UserDb, key: &str) -> Result<Option<String>, BayaanError> {
    let Some(raw) = user_db.get_preference(key)? else {
        return Ok(None);
    };
    match serde_json::from_str::<Value>(&raw) {
        Ok(Value::String(s)) => Ok((!s.trim().is_empty()).then_some(s)),
        Ok(
            Value::Null | Value::Bool(_) | Value::Number(_) | Value::Array(_) | Value::Object(_),
        ) => Ok(None),
        Err(_) => {
            let trimmed = raw.trim().trim_matches('"');
            Ok(
                (!trimmed.is_empty() && !trimmed.eq_ignore_ascii_case("null"))
                    .then(|| trimmed.to_owned()),
            )
        }
    }
}

fn parse_pref_bool(user_db: &UserDb, key: &str) -> Result<Option<bool>, BayaanError> {
    Ok(parse_pref_json(user_db, key)?.and_then(|v| v.as_bool()))
}

fn parse_pref_f64(user_db: &UserDb, key: &str) -> Result<Option<f64>, BayaanError> {
    Ok(parse_pref_json(user_db, key)?
        .and_then(|v| v.as_f64())
        .filter(|f| f.is_finite()))
}

fn parse_pref_u64(user_db: &UserDb, key: &str) -> Result<Option<u64>, BayaanError> {
    Ok(parse_pref_json(user_db, key)?
        .and_then(|v| v.as_u64().or_else(|| v.as_f64().map(|f| f.round() as u64))))
}

fn set_pref_if_absent(
    user_db: &UserDb,
    key: &str,
    value: &str,
    now_ms: i64,
) -> Result<(), BayaanError> {
    if user_db.get_preference(key)?.is_none() {
        user_db.set_preference(key, value, now_ms)?;
    }
    Ok(())
}

fn mushaf_font_points_to_display_level(actual_pt: f64) -> i32 {
    ((((actual_pt - 10.0) / 4.0).round() as i32) + 1).clamp(1, 10)
}

fn mushaf_display_level_to_arabic_scale(level: i32) -> f32 {
    let clamped = level.clamp(1, 10);
    let scale = if clamped <= 5 {
        0.75 + (f64::from(clamped - 1) / 4.0) * 0.25
    } else {
        1.0 + (f64::from(clamped - 5) / 5.0) * 0.80
    };
    scale as f32
}

fn canonical_accent_color_name(raw: &str) -> Option<&'static str> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "blue" | "#2196f3" => Some("Blue"),
        "green" | "#4caf50" | "#2e7d32" => Some("Green"),
        "red" | "#f44336" => Some("Red"),
        "orange" | "#ff9800" => Some("Orange"),
        "purple" | "#673ab7" => Some("Purple"),
        "deepblue" | "deep_blue" | "deep-blue" | "#1565c0" => Some("DeepBlue"),
        "teal" | "#009688" => Some("Teal"),
        "cyan" | "#00bcd4" => Some("Cyan"),
        "indigo" | "#3f51b5" => Some("Indigo"),
        "deeporange" | "deep_orange" | "deep-orange" | "#ff5722" => Some("DeepOrange"),
        "rose" | "#e91e63" => Some("Rose"),
        "amber" | "#ffc107" => Some("Amber"),
        "brown" | "#795548" => Some("Brown"),
        "pink" | "#ff4081" => Some("Pink"),
        "lime" | "#cddc39" => Some("Lime"),
        "deeppurple" | "deep_purple" | "deep-purple" | "#7e57c2" => Some("DeepPurple"),
        "slate" | "#607d8b" => Some("Slate"),
        "steel" | "#455a64" => Some("Steel"),
        _ => None,
    }
}

fn adhkar_default_reading_aids_for_lang(lang: &str) -> (bool, bool) {
    match lang.trim().to_ascii_lowercase().as_str() {
        "ar" => (false, false),
        "ur" | "fa" => (true, false),
        _ => (true, true),
    }
}

pub(super) fn parse_allah_highlight_color(raw: &str) -> Option<AllahNameHighlightColor> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "gold" | "amber" | "yellow" => Some(AllahNameHighlightColor::Gold),
        "emerald" | "green" | "teal" => Some(AllahNameHighlightColor::Emerald),
        "blue" | "indigo" | "sky" => Some(AllahNameHighlightColor::Blue),
        "rose" | "pink" | "red" | "crimson" | "purple" => Some(AllahNameHighlightColor::Rose),
        _ => None,
    }
}

/// `existing` with each field still at its default (`untouched`) taken from `imported`.
fn with_untouched_fields_from(
    existing: &FfiAppSettingsSnapshot,
    imported: &FfiAppSettingsSnapshot,
    untouched: &FfiAppSettingsSnapshot,
) -> Result<FfiAppSettingsSnapshot, BayaanError> {
    let to_map = |settings: &FfiAppSettingsSnapshot| {
        serde_json::to_value(settings).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to serialize app settings: {e}"),
        })
    };
    let mut merged = to_map(existing)?;
    let (imported, untouched) = (to_map(imported)?, to_map(untouched)?);
    if let (Some(fields), Some(imported)) = (merged.as_object_mut(), imported.as_object()) {
        for (name, value) in fields.iter_mut() {
            // Where the old app was left says nothing about this one.
            if name == "last_screen_was_mushaf" || untouched.get(name) != Some(value) {
                continue;
            }
            if let Some(old) = imported.get(name) {
                *value = old.clone();
            }
        }
    }
    serde_json::from_value(merged).map_err(|e| BayaanError::SerializationError {
        message: format!("failed to read merged app settings: {e}"),
    })
}

const ADHKAR_ARABIC_FONT_SIZE: f64 = 26.0;
const ADHKAR_TRANSLATION_FONT_SIZE: f64 = 18.0;
const ADHKAR_TRANSLITERATION_FONT_SIZE: f64 = 14.0;

/// The saved dhikr layout with what is still at its default taken from `imported`. The apps save
/// the whole layout whenever one part of it changes.
fn with_untouched_adhkar_layout_from(
    mut saved: serde_json::Map<String, Value>,
    imported: serde_json::Map<String, Value>,
) -> serde_json::Map<String, Value> {
    for (name, default) in [
        ("arabicFontSize", ADHKAR_ARABIC_FONT_SIZE),
        ("translationFontSize", ADHKAR_TRANSLATION_FONT_SIZE),
        ("transliterationFontSize", ADHKAR_TRANSLITERATION_FONT_SIZE),
    ] {
        if saved
            .get(name)
            .and_then(Value::as_f64)
            .is_none_or(|size| size == default)
            && let Some(old) = imported.get(name)
        {
            saved.insert(name.to_owned(), old.clone());
        }
    }
    if let Some(old_aids) = imported
        .get("readingAidsByLanguage")
        .and_then(Value::as_object)
    {
        let aids = saved
            .entry("readingAidsByLanguage")
            .or_insert_with(|| Value::Object(serde_json::Map::new()));
        if let Some(aids) = aids.as_object_mut() {
            for (lang, old) in old_aids {
                let entry = aids.entry(lang.clone()).or_insert_with(|| old.clone());
                let (translation, transliteration) = adhkar_default_reading_aids_for_lang(lang);
                for (name, default) in [
                    ("showTranslation", translation),
                    ("showTransliteration", transliteration),
                ] {
                    if entry.get(name).and_then(Value::as_bool) == Some(default)
                        && let (Some(entry), Some(old)) = (entry.as_object_mut(), old.get(name))
                    {
                        entry.insert(name.to_owned(), old.clone());
                    }
                }
            }
        }
    }
    saved
}

/// Puts the other records of the reading place on `page`, as the apps do when it is turned to.
fn move_reading_place(
    user_db: &UserDb,
    page: u16,
    verse: Option<VerseKey>,
    now_ms: i64,
) -> Result<(), BayaanError> {
    if let Some(mut progress) = user_db.get_reading_progress("default")? {
        progress.last_page = page;
        progress.last_verse_key = verse;
        progress.pages_read.push(page);
        progress.updated_at_ms = now_ms;
        user_db.save_reading_progress(&progress)?;
    }
    if let Some(verse) = verse {
        user_db.set_preference("lastReadSurahId", &verse.surah.to_string(), now_ms)?;
        user_db.set_preference("lastReadSurahPage", &page.to_string(), now_ms)?;
    }
    Ok(())
}

/// Non-destructively projects migrated RN v2 `user_preferences` into Bayaan 4.0's canonical
/// `app:settings:v1`, `app:reading_aids:v1`, `mushaf:session:v1`, and live native UI preference
/// slots (`adhkar-settings-v1`, `settings.*`, `browseViewMode`, `browseSortOption`,
/// `reciterProfileViewMode`, `reciterProfileSortOption`, `reciterPreferences:<id>`,
/// `home.reciters_view_open_count`, `lastReadSurahId`, `ui.accentColor`,
/// `ui.mushafTranslationFontSize`, `ui.mushafTransliterationFontSize`) when the destination key
/// does not exist yet. The first time settings are carried over, the parts of an existing one that
/// are still at their default are filled in too. What the user has changed is never overwritten.
///
/// Returns `Some(resolved_language)` if a migrated language preference was hydrated.
pub(crate) fn hydrate_canonical_settings_from_migrated_prefs(
    user_db: &UserDb,
    current_locales: &[String],
    now_ms: i64,
) -> Result<Option<LanguageCode>, BayaanError> {
    let mut hydrated_lang: Option<LanguageCode> = None;
    let mut carried_over = false;
    // An app opened without the old data saves its own settings before a later import comes: that
    // import fills in what the user has not chosen here. An import that runs again leaves it alone.
    let already_imported = user_db
        .get_preference(APP_SETTINGS_IMPORTED_PREF_KEY)?
        .is_some();

    // 1. Hydrate `app:reading_aids:v1` if absent and `mushaf.readingAidsByLanguage` was migrated.
    let saved_aids = user_db.get_preference(READING_AIDS_PREF_KEY)?;
    if (saved_aids.is_none() || !already_imported)
        && let Some(Value::Object(by_lang)) =
            parse_pref_json(user_db, "mushaf.readingAidsByLanguage")?
    {
        let mut map: BTreeMap<String, SavedReadingAidsEntry> = saved_aids
            .as_deref()
            .and_then(|raw| serde_json::from_str(raw).ok())
            .unwrap_or_default();
        for (lang_key, val) in by_lang {
            let Some(obj) = val.as_object() else {
                continue;
            };
            let entry = SavedReadingAidsEntry {
                show_translation: obj.get("showTranslation").and_then(Value::as_bool),
                show_transliteration: obj.get("showTransliteration").and_then(Value::as_bool),
                wbw_show_translation: obj.get("wbwShowTranslation").and_then(Value::as_bool),
                wbw_show_transliteration: obj
                    .get("wbwShowTransliteration")
                    .and_then(Value::as_bool),
            };
            if entry.show_translation.is_some()
                || entry.show_transliteration.is_some()
                || entry.wbw_show_translation.is_some()
                || entry.wbw_show_transliteration.is_some()
            {
                let saved = map.entry(lang_key).or_default();
                saved.show_translation = saved.show_translation.or(entry.show_translation);
                saved.show_transliteration =
                    saved.show_transliteration.or(entry.show_transliteration);
                saved.wbw_show_translation =
                    saved.wbw_show_translation.or(entry.wbw_show_translation);
                saved.wbw_show_transliteration = saved
                    .wbw_show_transliteration
                    .or(entry.wbw_show_transliteration);
            }
        }
        if !map.is_empty()
            && let Ok(encoded) = serde_json::to_string(&map)
        {
            user_db.set_preference(READING_AIDS_PREF_KEY, &encoded, now_ms)?;
        }
    }

    // 2. Hydrate `app:settings:v1` if absent and at least one migrated preference is present.
    let mut resolved_script = MushafScript::Madani1405;
    let mut resolved_rewayah = RewayahId::Hafs;
    let mut resolved_view_mode = "mushaf".to_owned();

    let existing_raw = user_db.get_preference(APP_SETTINGS_PREF_KEY)?;
    let existing = existing_raw
        .as_deref()
        .and_then(|raw| serde_json::from_str::<FfiAppSettingsSnapshot>(raw).ok());
    if existing_raw.is_some() && (already_imported || existing.is_none()) {
        if let Some(existing) = existing {
            resolved_script = existing.mushaf_script;
            resolved_rewayah = existing.rewayah;
            resolved_view_mode = existing.view_mode;
        }
    } else {
        let untouched = FfiAppSettingsSnapshot::default();
        // Match `origin/develop` default renderer `'dk_v1'` (`MushafScript::Madani1405`) whenever
        // `mushafRenderer` was not explicitly overridden by the user.
        let mut settings = FfiAppSettingsSnapshot {
            mushaf_script: MushafScript::Madani1405,
            ..Default::default()
        };
        let mut any_migrated = false;

        if let Some(raw_lang) = parse_pref_str(user_db, "i18n.language_preference")? {
            let tags: Vec<&str> = current_locales.iter().map(String::as_str).collect();
            let supported = supported_languages();
            let pref = LanguagePreference::parse(&raw_lang);
            let resolved = resolve_language_preference(pref, &tags, &supported);
            settings.language = resolved;
            hydrated_lang = Some(resolved);
            any_migrated = true;
        }

        if let Some(light_id) = parse_pref_str(user_db, "mushaf.lightThemeId")?
            && let Some(def) = reading_theme_by_id(&light_id)
            && def.mode == ReadingThemeMode::Light
        {
            settings.reading_theme_id = def.id;
            any_migrated = true;
        }
        if let Some(dark_id) = parse_pref_str(user_db, "mushaf.darkThemeId")?
            && let Some(def) = reading_theme_by_id(&dark_id)
            && def.mode == ReadingThemeMode::Dark
        {
            settings.dark_reading_theme_id = def.id;
            any_migrated = true;
        }
        if let Some(rew_slug) = parse_pref_str(user_db, "mushaf.rewayah")?
            && let Ok(rew) = RewayahId::parse(&rew_slug)
        {
            settings.rewayah = rew;
            any_migrated = true;
        }
        if let Some(renderer) = parse_pref_str(user_db, "mushaf.mushafRenderer")?
            && let Some(parsed) = MushafRenderer::parse(&renderer)
        {
            settings.mushaf_script = match parsed {
                MushafRenderer::DkV1 => MushafScript::Madani1405,
                MushafRenderer::DkV2 => MushafScript::Madani1421,
                MushafRenderer::DkIndopak => MushafScript::IndoPak,
                MushafRenderer::QcfV2 => MushafScript::QcfV2,
            };
            any_migrated = true;
        }
        if let Some(pt) = parse_pref_f64(user_db, "mushaf.arabicFontSize")?.filter(|&p| p >= 10.0) {
            let level = mushaf_font_points_to_display_level(pt);
            settings.arabic_font_scale = mushaf_display_level_to_arabic_scale(level);
            any_migrated = true;
        }
        if let Some(pt) =
            parse_pref_f64(user_db, "mushaf.translationFontSize")?.filter(|&p| p >= 10.0)
        {
            settings.translation_font_scale = ((pt / 18.0) as f32).clamp(0.5, 2.6);
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.showTajweed")? {
            settings.tajweed_enabled = v;
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.showRewayahDiffs")? {
            settings.rewayah_highlights_enabled = v;
            any_migrated = true;
        }
        let show_allah = parse_pref_bool(user_db, "mushaf.showAllahNameHighlight")?;
        if let Some(show) = show_allah {
            any_migrated = true;
            if show {
                let color = parse_pref_str(user_db, ALLAH_NAME_COLOR_PREF_KEY)?
                    .as_deref()
                    .and_then(parse_allah_highlight_color)
                    .unwrap_or(AllahNameHighlightColor::Gold);
                settings.allah_name_highlight_color = Some(color);
            } else {
                settings.allah_name_highlight_color = None;
            }
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.showThemes")? {
            settings.show_themes = v;
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.showWBW")? {
            settings.show_wbw = v;
            any_migrated = true;
        }
        if let Some(vm) = parse_pref_str(user_db, "mushaf.viewMode")? {
            let norm = vm.trim().to_ascii_lowercase();
            if matches!(norm.as_str(), "mushaf" | "list") {
                settings.view_mode = norm;
                any_migrated = true;
            }
        }
        if let Some(sd) = parse_pref_str(user_db, "mushaf.scrollDirection")? {
            let norm = sd.trim().to_ascii_lowercase();
            if matches!(norm.as_str(), "horizontal" | "vertical") {
                settings.scroll_direction = norm;
                any_migrated = true;
            }
        }
        if let Some(pl) = parse_pref_str(user_db, "mushaf.pageLayout")? {
            let norm = pl.trim().to_ascii_lowercase();
            if matches!(norm.as_str(), "book" | "fullscreen") {
                settings.page_design = norm;
                any_migrated = true;
            }
        }
        if let Some(aw) = parse_pref_str(user_db, "mushaf.arabicTextWeight")? {
            let norm = aw.trim().to_ascii_lowercase();
            if matches!(norm.as_str(), "normal" | "medium" | "bold") {
                settings.arabic_text_weight = norm;
                any_migrated = true;
            }
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.recitationHideText")? {
            settings.recitation_hide_text = v;
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.recitationCheckMistakes")? {
            settings.recitation_check_mistakes = v;
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.recitationMistakeHaptics")? {
            settings.recitation_mistake_haptics = v;
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.recitationCheckMistakes")? {
            settings.recitation_check_mistakes = v;
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.recitationMistakeHaptics")? {
            settings.recitation_mistake_haptics = v;
            any_migrated = true;
        }
        if let Some(tr_id) = parse_pref_str(user_db, "mushaf.selectedTranslationId")? {
            let imported: Vec<String> = user_db
                .list_migrated_translation_editions()?
                .into_iter()
                .map(|edition| edition.identifier)
                .collect();
            settings.active_translation_ids = vec![native_translation_id(&tr_id, &imported)];
            any_migrated = true;
        }
        if let Some(raw_taf) = user_db.get_preference("tafseer.selectedTafseerId")? {
            match serde_json::from_str::<Value>(&raw_taf) {
                Ok(Value::Null) => {
                    settings.active_tafseer_id = None;
                    any_migrated = true;
                    if existing
                        .as_ref()
                        .is_none_or(|e| e.active_tafseer_id == untouched.active_tafseer_id)
                    {
                        set_pref_if_absent(user_db, "settings.activeTafseerCleared", "1", now_ms)?;
                    }
                }
                Ok(Value::String(taf_id)) if !taf_id.trim().is_empty() => {
                    settings.active_tafseer_id = Some(taf_id);
                    any_migrated = true;
                }
                Ok(Value::Number(num)) => {
                    settings.active_tafseer_id = Some(num.to_string());
                    any_migrated = true;
                }
                Err(_) => {
                    let trimmed = raw_taf.trim().trim_matches('"');
                    if !trimmed.is_empty() && !trimmed.eq_ignore_ascii_case("null") {
                        settings.active_tafseer_id = Some(trimmed.to_owned());
                        any_migrated = true;
                    }
                }
                _ => {}
            }
        }
        if let Some(theme_val) = parse_pref_json(user_db, "theme-storage")? {
            let state = theme_val.get("state").unwrap_or(&theme_val);
            if let Some(mode) = state
                .get("themeMode")
                .or_else(|| state.get("mode"))
                .and_then(Value::as_str)
            {
                let norm = mode.trim().to_ascii_lowercase();
                if matches!(norm.as_str(), "system" | "light" | "dark") {
                    settings.appearance_mode = norm;
                    any_migrated = true;
                }
            }
        }
        if let Some(rec_val) = parse_pref_json(user_db, "reciter-storage")? {
            let state = rec_val.get("state").unwrap_or(&rec_val);
            if let Some(rid) = state
                .get("defaultReciterId")
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
            {
                settings.default_reciter_id = Some(rid.to_owned());
                any_migrated = true;
            }
        }
        if let Some(player_val) = parse_pref_json(user_db, "player-store")? {
            let state = player_val.get("state").unwrap_or(&player_val);
            if let Some(rate) = state
                .get("playback")
                .and_then(|p| p.get("rate"))
                .or_else(|| state.get("settings").and_then(|s| s.get("playbackRate")))
                .and_then(Value::as_f64)
                .filter(|r| r.is_finite() && *r > 0.0)
            {
                settings.playback_speed = (rate as f32).clamp(MIN_PLAYBACK_SPEED, 2.5);
                any_migrated = true;
            }
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf_session.lastScreenWasMushaf")? {
            settings.last_screen_was_mushaf = v;
            any_migrated = true;
        }
        if user_db.get_preference("analytics-consent-store")?.is_some() {
            settings.analytics_consent = user_db.analytics_get_consent()?;
            any_migrated = true;
        }

        if let Some(existing) = &existing {
            settings = with_untouched_fields_from(existing, &settings, &untouched)?;
            // The first save records the language of the phone, chosen or not. A choice made here
            // is the saved preference, which the import does not replace.
            if let Some(language) = hydrated_lang {
                settings.language = language;
            }
        }
        resolved_script = settings.mushaf_script;
        resolved_rewayah = settings.rewayah;
        resolved_view_mode = settings.view_mode.clone();

        if any_migrated {
            settings.updated_at_ms = now_ms;
            carried_over = true;
            if let Ok(encoded) = serde_json::to_string(&settings) {
                user_db.set_preference(APP_SETTINGS_PREF_KEY, &encoded, now_ms)?;
            }
        }
    }

    // 3. Hydrate `mushaf:session:v1` if absent, or still on the page the Mushaf first opens at, and
    //    a migrated last-read page exists.
    let session = user_db.get_preference(MUSHAF_SESSION_PREF_KEY)?;
    let opened_at_start = !already_imported
        && session
            .as_deref()
            .and_then(|raw| serde_json::from_str::<FfiMushafSessionState>(raw).ok())
            .is_some_and(|state| state.page == 1);
    if session.is_none() || opened_at_start {
        let session_page = parse_pref_u64(user_db, "mushaf_session.lastReadPage")?
            .filter(|&p| (1..=604).contains(&p))
            .map(|p| p as u16)
            .or_else(|| {
                user_db
                    .get_reading_progress("default")
                    .ok()
                    .flatten()
                    .map(|rp| rp.last_page)
                    .filter(|&p| (1..=604).contains(&p))
            });
        if let Some(page) = session_page
            && resolved_script.validate_page(page).is_ok()
        {
            // The saved surah holds only for the page it was shown on. The session carries it
            // as that surah's first verse.
            let surah_page = parse_pref_u64(user_db, "mushaf_session.lastReadSurahPage")?;
            let last_verse_key = if surah_page == Some(u64::from(page)) {
                parse_pref_u64(user_db, "mushaf_session.lastReadSurahId")?
                    .and_then(|surah| u16::try_from(surah).ok())
                    .and_then(|surah| VerseKey::new(surah, 1).ok())
            } else {
                None
            };
            let state = FfiMushafSessionState {
                script: resolved_script,
                rewayah: resolved_rewayah,
                page,
                view_mode: resolved_view_mode,
                last_verse_key,
                updated_at_ms: now_ms,
            };
            if opened_at_start {
                move_reading_place(user_db, page, last_verse_key, now_ms)?;
            }
            if let Ok(encoded) = serde_json::to_string(&state) {
                user_db.set_preference(MUSHAF_SESSION_PREF_KEY, &encoded, now_ms)?;
            }
        }
    }

    // 4. Project Mushaf list-view font levels into `ui.mushafTranslationFontSize` &
    //    `ui.mushafTransliterationFontSize` (if absent).
    if let Some(pt) = parse_pref_f64(user_db, "mushaf.translationFontSize")?.filter(|&p| p >= 10.0)
    {
        let level = mushaf_font_points_to_display_level(pt);
        set_pref_if_absent(
            user_db,
            "ui.mushafTranslationFontSize",
            &level.to_string(),
            now_ms,
        )?;
    }
    if let Some(pt) =
        parse_pref_f64(user_db, "mushaf.transliterationFontSize")?.filter(|&p| p >= 10.0)
    {
        let level = mushaf_font_points_to_display_level(pt);
        set_pref_if_absent(
            user_db,
            "ui.mushafTransliterationFontSize",
            &level.to_string(),
            now_ms,
        )?;
    }

    // 5. Project `theme-storage.primaryColor` -> `ui.accentColor` (if absent).
    if let Some(theme_val) = parse_pref_json(user_db, "theme-storage")? {
        let state = theme_val.get("state").unwrap_or(&theme_val);
        if let Some(raw_color) = state.get("primaryColor").and_then(Value::as_str)
            && let Some(canonical_name) = canonical_accent_color_name(raw_color)
        {
            set_pref_if_absent(user_db, "ui.accentColor", canonical_name, now_ms)?;
        }
    }

    // 6. Project Fixed Key #4 `adhkar-settings` (Zustand envelope) -> flat `adhkar-settings-v1`
    //    matching `AdhkarLayoutSettingsStore.PersistedPayload` (if absent).
    let saved_layout = user_db.get_preference("adhkar-settings-v1")?;
    if (saved_layout.is_none() || !already_imported)
        && let Some(adhkar_val) = parse_pref_json(user_db, "adhkar-settings")?
    {
        let state = adhkar_val.get("state").unwrap_or(&adhkar_val);
        if let Some(obj) = state.as_object() {
            let arabic_font = obj
                .get("arabicFontSize")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite() && *v >= 10.0)
                .unwrap_or(ADHKAR_ARABIC_FONT_SIZE);
            let translation_font = obj
                .get("translationFontSize")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite() && *v >= 10.0)
                .unwrap_or(ADHKAR_TRANSLATION_FONT_SIZE);
            let transliteration_font = obj
                .get("transliterationFontSize")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite() && *v >= 10.0)
                .unwrap_or(ADHKAR_TRANSLITERATION_FONT_SIZE);

            let mut by_lang_out = serde_json::Map::new();
            if let Some(by_lang) = obj.get("readingAidsByLanguage").and_then(Value::as_object) {
                for (lang_key, entry_val) in by_lang {
                    let Some(entry_obj) = entry_val.as_object() else {
                        continue;
                    };
                    let (def_tr, def_tl) = adhkar_default_reading_aids_for_lang(lang_key);
                    let show_tr = entry_obj
                        .get("showTranslation")
                        .and_then(Value::as_bool)
                        .unwrap_or(def_tr);
                    let show_tl = entry_obj
                        .get("showTransliteration")
                        .and_then(Value::as_bool)
                        .unwrap_or(def_tl);
                    by_lang_out.insert(
                        lang_key.clone(),
                        serde_json::json!({
                            "showTranslation": show_tr,
                            "showTransliteration": show_tl,
                        }),
                    );
                }
            } else if obj.contains_key("showTranslation") || obj.contains_key("showTransliteration")
            {
                let show_tr = obj
                    .get("showTranslation")
                    .and_then(Value::as_bool)
                    .unwrap_or(true);
                let show_tl = obj
                    .get("showTransliteration")
                    .and_then(Value::as_bool)
                    .unwrap_or(true);
                by_lang_out.insert(
                    "en".to_owned(),
                    serde_json::json!({
                        "showTranslation": show_tr,
                        "showTransliteration": show_tl,
                    }),
                );
            }

            let mut flat = serde_json::Map::new();
            if !by_lang_out.is_empty() {
                flat.insert(
                    "readingAidsByLanguage".to_owned(),
                    Value::Object(by_lang_out),
                );
            }
            flat.insert("arabicFontSize".to_owned(), serde_json::json!(arabic_font));
            flat.insert(
                "translationFontSize".to_owned(),
                serde_json::json!(translation_font),
            );
            flat.insert(
                "transliterationFontSize".to_owned(),
                serde_json::json!(transliteration_font),
            );
            if let Some(Value::Object(saved)) = saved_layout
                .as_deref()
                .and_then(|raw| serde_json::from_str(raw).ok())
            {
                flat = with_untouched_adhkar_layout_from(saved, flat);
            }
            user_db.set_preference(
                "adhkar-settings-v1",
                &Value::Object(flat).to_string(),
                now_ms,
            )?;
        }
    }

    // 7. Project `settings-storage` (`hooks/useSettings.ts`) -> live BayaanUI preference keys (if absent).
    if let Some(settings_val) = parse_pref_json(user_db, "settings-storage")? {
        let state = settings_val.get("state").unwrap_or(&settings_val);
        if let Some(obj) = state.as_object() {
            if let Some(ask) = obj.get("askEveryTime").and_then(Value::as_bool) {
                set_pref_if_absent(
                    user_db,
                    "settings.askEveryTime",
                    if ask { "1" } else { "0" },
                    now_ms,
                )?;
            }
            if let Some(sel) = obj.get("defaultReciterSelection").and_then(Value::as_str) {
                let trimmed = sel.trim();
                if matches!(trimmed, "browseAll" | "useDefault" | "randomReciter") {
                    set_pref_if_absent(
                        user_db,
                        "settings.defaultReciterSelection",
                        trimmed,
                        now_ms,
                    )?;
                }
            }
            if let Some(mode) = obj.get("browseViewMode").and_then(Value::as_str) {
                let norm = mode.trim().to_ascii_lowercase();
                if matches!(norm.as_str(), "card" | "list") {
                    set_pref_if_absent(user_db, "browseViewMode", &norm, now_ms)?;
                }
            }
            if let Some(sort) = obj.get("browseSortOption").and_then(Value::as_str) {
                let norm = sort.trim().to_ascii_lowercase();
                if matches!(norm.as_str(), "asc" | "desc" | "revelation") {
                    set_pref_if_absent(user_db, "browseSortOption", &norm, now_ms)?;
                }
            }
            if let Some(mode) = obj.get("reciterProfileViewMode").and_then(Value::as_str) {
                let norm = mode.trim().to_ascii_lowercase();
                if matches!(norm.as_str(), "card" | "list") {
                    set_pref_if_absent(user_db, "reciterProfileViewMode", &norm, now_ms)?;
                }
            }
            if let Some(sort) = obj.get("reciterProfileSortOption").and_then(Value::as_str) {
                let norm = sort.trim().to_ascii_lowercase();
                if matches!(norm.as_str(), "asc" | "desc" | "revelation") {
                    set_pref_if_absent(user_db, "reciterProfileSortOption", &norm, now_ms)?;
                }
            }
            if let Some(rec_prefs) = obj.get("reciterPreferences").and_then(Value::as_object) {
                for (reciter_id, rewayat_val) in rec_prefs {
                    let rid = reciter_id.trim();
                    if rid.is_empty() {
                        continue;
                    }
                    if let Some(rewayat_id) = rewayat_val
                        .as_str()
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                    {
                        set_pref_if_absent(
                            user_db,
                            &format!("reciterPreferences:{rid}"),
                            rewayat_id,
                            now_ms,
                        )?;
                    }
                }
            }
            if let Some(open_count) = obj.get("recitersViewOpenCount").and_then(|v| {
                v.as_u64().or_else(|| {
                    v.as_f64()
                        .filter(|f| f.is_finite() && *f >= 0.0)
                        .map(|f| f.round() as u64)
                })
            }) {
                set_pref_if_absent(
                    user_db,
                    "home.reciters_view_open_count",
                    &open_count.to_string(),
                    now_ms,
                )?;
            }
        }
    }

    // 8. Project `mushaf_session.lastReadSurahId` -> `"lastReadSurahId"` (read by `SurahsListView.swift`).
    if user_db.get_preference("lastReadSurahId")?.is_none()
        && let Some(raw_surah) = parse_pref_json(user_db, "mushaf_session.lastReadSurahId")?
        && let Some(surah_id) = raw_surah
            .as_u64()
            .or_else(|| {
                raw_surah
                    .as_f64()
                    .filter(|f| f.is_finite() && *f >= 1.0)
                    .map(|f| f.round() as u64)
            })
            .or_else(|| {
                raw_surah
                    .as_str()
                    .and_then(|s| s.trim().parse::<u64>().ok())
            })
            .filter(|&s| (1..=114).contains(&s))
    {
        user_db.set_preference("lastReadSurahId", &surah_id.to_string(), now_ms)?;
    }

    // Last, so that an import cut short before this fills in the rest when it runs again.
    if carried_over {
        user_db.set_preference(APP_SETTINGS_IMPORTED_PREF_KEY, "1", now_ms)?;
    }

    Ok(hydrated_lang)
}
