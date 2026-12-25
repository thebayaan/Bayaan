//! Reads, patches and migrates the saved app settings and reading aids.

use std::collections::BTreeMap;

use bayaan_db::UserDb;
use bayaan_i18n::{LanguagePreference, resolve_language_preference, supported_languages};
use bayaan_models::{
    AllahNameHighlightColor, BayaanError, LanguageCode, MushafRenderer, MushafScript,
    ReadingThemeMode, RewayahId, VerseKey, reading_theme_by_id,
};
use serde_json::Value;

use super::{BayaanEngine, current_unix_ms};
use crate::types::{
    FfiAppSettingsPatch, FfiAppSettingsSnapshot, FfiMushafSessionState, FfiReadingAidsPatch,
    FfiReadingAidsSettings,
};

pub(crate) const APP_SETTINGS_PREF_KEY: &str = "app:settings:v1";
/// Set once the settings of the RN app were carried over.
const APP_SETTINGS_IMPORTED_PREF_KEY: &str = "app:settings:rn_imported";

pub(crate) const MUSHAF_SESSION_PREF_KEY: &str = "mushaf:session:v1";

pub(crate) const READING_AIDS_PREF_KEY: &str = "app:reading_aids:v1";

pub(crate) const LEGACY_APPEARANCE_MODE_PREF_KEY: &str = "ui.themeAppearanceMode";

/// The Allah-name colour to come back to. The RN import writes the same key.
const ALLAH_NAME_COLOR_PREF_KEY: &str = "mushaf.allahNameHighlightColor";

#[uniffi::export]
impl BayaanEngine {
    /// The on/off switch of the Allah-name highlight (`showAllahNameHighlight` in RN). The
    /// settings hold no colour while it is off, so turning it off saves the colour here and
    /// turning it on brings it back, or gold when none was chosen.
    pub fn set_allah_name_highlight_enabled(
        &self,
        enabled: bool,
    ) -> Result<FfiAppSettingsSnapshot, BayaanError> {
        let current = self.get_app_settings()?.allah_name_highlight_color;
        let color = if enabled {
            let color = match current {
                Some(color) => color,
                None => parse_pref_str(&self.user_db, ALLAH_NAME_COLOR_PREF_KEY)?
                    .as_deref()
                    .and_then(parse_allah_highlight_color)
                    .unwrap_or(AllahNameHighlightColor::Gold),
            };
            Some(color)
        } else {
            if let Some(color) = current {
                let value = format!("\"{}\"", color.as_id());
                self.user_db.set_preference(
                    ALLAH_NAME_COLOR_PREF_KEY,
                    &value,
                    current_unix_ms(),
                )?;
            }
            None
        };
        self.update_app_settings(FfiAppSettingsPatch {
            set_allah_name_highlight: true,
            allah_name_highlight_color: color,
            ..FfiAppSettingsPatch::default()
        })
    }
}

#[derive(Debug, Clone, Default, serde::Serialize, serde::Deserialize)]
struct SavedReadingAidsEntry {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    show_translation: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    show_transliteration: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    wbw_show_translation: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    wbw_show_transliteration: Option<bool>,
}

pub(crate) fn default_reading_aids_for_lang(
    lang: bayaan_models::LanguageCode,
) -> FfiReadingAidsSettings {
    let show_en_aids = bayaan_i18n::default_show_english_reading_aids(lang);
    FfiReadingAidsSettings {
        show_translation: show_en_aids,
        show_transliteration: false,
        wbw_show_translation: show_en_aids,
        wbw_show_transliteration: false,
    }
}

pub(crate) fn load_reading_aids_for_lang(
    user_db: &UserDb,
    lang: bayaan_models::LanguageCode,
) -> Result<FfiReadingAidsSettings, BayaanError> {
    let mut resolved = default_reading_aids_for_lang(lang);
    let Some(raw) = user_db.get_preference(READING_AIDS_PREF_KEY)? else {
        return Ok(resolved);
    };
    let map: BTreeMap<String, SavedReadingAidsEntry> =
        serde_json::from_str(&raw).unwrap_or_default();
    if let Some(saved) = map.get(lang.as_bcp47()) {
        if let Some(v) = saved.show_translation {
            resolved.show_translation = v;
        }
        if let Some(v) = saved.show_transliteration {
            resolved.show_transliteration = v;
        }
        if let Some(v) = saved.wbw_show_translation {
            resolved.wbw_show_translation = v;
        }
        if let Some(v) = saved.wbw_show_transliteration {
            resolved.wbw_show_transliteration = v;
        }
    }
    Ok(resolved)
}

pub(crate) fn save_reading_aids_patch_for_lang(
    user_db: &UserDb,
    lang: bayaan_models::LanguageCode,
    patch: FfiReadingAidsPatch,
    now_ms: i64,
) -> Result<FfiReadingAidsSettings, BayaanError> {
    let mut map: BTreeMap<String, SavedReadingAidsEntry> = user_db
        .get_preference(READING_AIDS_PREF_KEY)?
        .and_then(|raw| serde_json::from_str(&raw).ok())
        .unwrap_or_default();
    let entry = map.entry(lang.as_bcp47().to_owned()).or_default();
    if let Some(v) = patch.show_translation {
        entry.show_translation = Some(v);
    }
    if let Some(v) = patch.show_transliteration {
        entry.show_transliteration = Some(v);
    }
    if let Some(v) = patch.wbw_show_translation {
        entry.wbw_show_translation = Some(v);
    }
    if let Some(v) = patch.wbw_show_transliteration {
        entry.wbw_show_transliteration = Some(v);
    }
    let encoded = serde_json::to_string(&map).map_err(|e| BayaanError::SerializationError {
        message: format!("failed to serialize reading aids: {e}"),
    })?;
    user_db.set_preference(READING_AIDS_PREF_KEY, &encoded, now_ms)?;
    load_reading_aids_for_lang(user_db, lang)
}

pub(crate) fn apply_settings_patch(
    mut current: FfiAppSettingsSnapshot,
    patch: FfiAppSettingsPatch,
    now_ms: i64,
) -> Result<FfiAppSettingsSnapshot, BayaanError> {
    if let Some(lang) = patch.language {
        current.language = lang;
    }
    if let Some(theme_id) = patch.reading_theme_id {
        let Some(def) = reading_theme_by_id(&theme_id) else {
            return Err(BayaanError::InvalidArgument {
                message: format!("unknown reading_theme_id '{theme_id}'"),
            });
        };
        if def.mode == ReadingThemeMode::Dark {
            current.dark_reading_theme_id = def.id;
        } else {
            current.reading_theme_id = def.id;
        }
    }
    if let Some(dark_id) = patch.dark_reading_theme_id {
        let Some(def) = reading_theme_by_id(&dark_id) else {
            return Err(BayaanError::InvalidArgument {
                message: format!("unknown dark_reading_theme_id '{dark_id}'"),
            });
        };
        current.dark_reading_theme_id = def.id;
    }
    if let Some(script) = patch.mushaf_script {
        current.mushaf_script = script;
    }
    if let Some(rewayah) = patch.rewayah {
        current.rewayah = rewayah;
    }
    if let Some(v) = patch.tajweed_enabled {
        current.tajweed_enabled = v;
    }
    if let Some(v) = patch.rewayah_highlights_enabled {
        current.rewayah_highlights_enabled = v;
    }
    if patch.set_allah_name_highlight {
        current.allah_name_highlight_color = patch.allah_name_highlight_color;
    }
    if let Some(v) = patch.keep_screen_awake {
        current.keep_screen_awake = v;
    }
    if let Some(scale) = patch.arabic_font_scale {
        if !scale.is_finite() {
            return Err(BayaanError::InvalidArgument {
                message: "arabic_font_scale must be finite".to_owned(),
            });
        }
        current.arabic_font_scale = scale.clamp(0.5, 2.5);
    }
    if let Some(scale) = patch.translation_font_scale {
        if !scale.is_finite() {
            return Err(BayaanError::InvalidArgument {
                message: "translation_font_scale must be finite".to_owned(),
            });
        }
        current.translation_font_scale = scale.clamp(0.5, 2.5);
    }
    if let Some(ids) = patch.active_translation_ids {
        current.active_translation_ids = ids;
    }
    if patch.set_active_tafseer {
        current.active_tafseer_id = patch.active_tafseer_id;
    }
    if patch.set_default_reciter {
        current.default_reciter_id = patch.default_reciter_id;
        current.default_rewayat_id = patch.default_rewayat_id;
    }
    if let Some(speed) = patch.playback_speed {
        if !speed.is_finite() {
            return Err(BayaanError::InvalidArgument {
                message: "playback_speed must be finite".to_owned(),
            });
        }
        current.playback_speed = speed.clamp(0.5, 2.5);
    }
    if let Some(v) = patch.recitation_hide_text {
        current.recitation_hide_text = v;
    }
    if let Some(v) = patch.recitation_check_mistakes {
        current.recitation_check_mistakes = v;
    }
    if let Some(v) = patch.recitation_mistake_haptics {
        current.recitation_mistake_haptics = v;
    }
    if let Some(v) = patch.haptics_enabled {
        current.haptics_enabled = v;
    }
    if let Some(v) = patch.analytics_consent {
        current.analytics_consent = v;
    }
    if let Some(raw_mode) = patch.appearance_mode {
        let mode = raw_mode.trim().to_ascii_lowercase();
        match mode.as_str() {
            "system" | "light" | "dark" => current.appearance_mode = mode,
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "invalid appearance_mode '{raw_mode}' (expected system|light|dark)"
                    ),
                });
            }
        }
    }
    if let Some(raw_design) = patch.page_design {
        let design = raw_design.trim().to_ascii_lowercase();
        match design.as_str() {
            "book" | "fullscreen" => current.page_design = design,
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "invalid page_design '{raw_design}' (expected book|fullscreen)"
                    ),
                });
            }
        }
    }
    if let Some(raw_weight) = patch.arabic_text_weight {
        let weight = raw_weight.trim().to_ascii_lowercase();
        match weight.as_str() {
            "normal" | "medium" | "bold" => current.arabic_text_weight = weight,
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "invalid arabic_text_weight '{raw_weight}' (expected normal|medium|bold)"
                    ),
                });
            }
        }
    }
    if let Some(v) = patch.show_themes {
        current.show_themes = v;
    }
    if let Some(v) = patch.show_wbw {
        current.show_wbw = v;
    }
    if let Some(raw_view) = patch.view_mode {
        let view = raw_view.trim().to_ascii_lowercase();
        match view.as_str() {
            "mushaf" | "list" => current.view_mode = view,
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!("invalid view_mode '{raw_view}' (expected mushaf|list)"),
                });
            }
        }
    }
    if let Some(raw_scroll) = patch.scroll_direction {
        let scroll = raw_scroll.trim().to_ascii_lowercase();
        match scroll.as_str() {
            "horizontal" | "vertical" => current.scroll_direction = scroll,
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "invalid scroll_direction '{raw_scroll}' (expected horizontal|vertical)"
                    ),
                });
            }
        }
    }
    if let Some(v) = patch.last_screen_was_mushaf {
        current.last_screen_was_mushaf = v;
    }
    current.updated_at_ms = now_ms;
    Ok(current)
}

fn parse_pref_json(user_db: &UserDb, key: &str) -> Result<Option<Value>, BayaanError> {
    let Some(raw) = user_db.get_preference(key)? else {
        return Ok(None);
    };
    Ok(serde_json::from_str::<Value>(&raw).ok())
}

fn parse_pref_str(user_db: &UserDb, key: &str) -> Result<Option<String>, BayaanError> {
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

fn parse_allah_highlight_color(raw: &str) -> Option<AllahNameHighlightColor> {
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

/// Non-destructively projects migrated RN v2 `user_preferences` into Bayaan 4.0's canonical
/// `app:settings:v1`, `app:reading_aids:v1`, `mushaf:session:v1`, and live native UI preference
/// slots (`adhkar-settings-v1`, `settings.*`, `browseViewMode`, `browseSortOption`,
/// `reciterProfileViewMode`, `reciterProfileSortOption`, `reciterPreferences:<id>`,
/// `home.reciters_view_open_count`, `lastReadSurahId`, `ui.accentColor`,
/// `ui.mushafTranslationFontSize`, `ui.mushafTransliterationFontSize`) ONLY when each destination
/// key does not already exist (guaranteeing post-upgrade user edits are never overwritten).
///
/// Returns `Some(resolved_language)` if a migrated language preference was hydrated.
pub(crate) fn hydrate_canonical_settings_from_migrated_prefs(
    user_db: &UserDb,
    current_locales: &[String],
    now_ms: i64,
) -> Result<Option<LanguageCode>, BayaanError> {
    let mut hydrated_lang: Option<LanguageCode> = None;

    // 1. Hydrate `app:reading_aids:v1` if absent and `mushaf.readingAidsByLanguage` was migrated.
    if user_db.get_preference(READING_AIDS_PREF_KEY)?.is_none()
        && let Some(Value::Object(by_lang)) =
            parse_pref_json(user_db, "mushaf.readingAidsByLanguage")?
    {
        let mut map: BTreeMap<String, SavedReadingAidsEntry> = BTreeMap::new();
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
                map.insert(lang_key, entry);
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

    // An app opened without the old data saves its settings before a later import comes: that import
    // fills in what the user has not chosen here. An import that runs again leaves them alone.
    let existing_raw = user_db.get_preference(APP_SETTINGS_PREF_KEY)?;
    let already_imported = user_db
        .get_preference(APP_SETTINGS_IMPORTED_PREF_KEY)?
        .is_some();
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
            if existing
                .as_ref()
                .is_none_or(|e| e.language == untouched.language)
            {
                hydrated_lang = Some(resolved);
            }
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
            settings.active_translation_ids = vec![tr_id];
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
                settings.playback_speed = (rate as f32).clamp(0.5, 2.5);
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
        }
        resolved_script = settings.mushaf_script;
        resolved_rewayah = settings.rewayah;
        resolved_view_mode = settings.view_mode.clone();

        if any_migrated {
            settings.updated_at_ms = now_ms;
            user_db.set_preference(APP_SETTINGS_IMPORTED_PREF_KEY, "1", now_ms)?;
            if let Ok(encoded) = serde_json::to_string(&settings) {
                user_db.set_preference(APP_SETTINGS_PREF_KEY, &encoded, now_ms)?;
            }
        }
    }

    // 3. Hydrate `mushaf:session:v1` if absent and a migrated last-read page exists.
    if user_db.get_preference(MUSHAF_SESSION_PREF_KEY)?.is_none() {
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
    if user_db.get_preference("adhkar-settings-v1")?.is_none()
        && let Some(adhkar_val) = parse_pref_json(user_db, "adhkar-settings")?
    {
        let state = adhkar_val.get("state").unwrap_or(&adhkar_val);
        if let Some(obj) = state.as_object() {
            let arabic_font = obj
                .get("arabicFontSize")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite() && *v >= 10.0)
                .unwrap_or(26.0);
            let translation_font = obj
                .get("translationFontSize")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite() && *v >= 10.0)
                .unwrap_or(18.0);
            let transliteration_font = obj
                .get("transliterationFontSize")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite() && *v >= 10.0)
                .unwrap_or(14.0);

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

    Ok(hydrated_lang)
}
