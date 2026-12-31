//! Reads and patches the saved app settings and reading aids.

use std::collections::BTreeMap;

use bayaan_audio::MIN_PLAYBACK_SPEED;
use bayaan_db::UserDb;
use bayaan_models::{AllahNameHighlightColor, BayaanError, ReadingThemeMode, reading_theme_by_id};

use super::settings_import::{parse_allah_highlight_color, parse_pref_str};
use super::{BayaanEngine, current_unix_ms};
use crate::types::{
    FfiAppSettingsPatch, FfiAppSettingsSnapshot, FfiReadingAidsPatch, FfiReadingAidsSettings,
};

pub(crate) const APP_SETTINGS_PREF_KEY: &str = "app:settings:v1";

pub(crate) const MUSHAF_SESSION_PREF_KEY: &str = "mushaf:session:v1";

pub(crate) const READING_AIDS_PREF_KEY: &str = "app:reading_aids:v1";

pub(crate) const LEGACY_APPEARANCE_MODE_PREF_KEY: &str = "ui.themeAppearanceMode";

/// The Allah-name colour to come back to. The RN import writes the same key.
pub(super) const ALLAH_NAME_COLOR_PREF_KEY: &str = "mushaf.allahNameHighlightColor";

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
pub(super) struct SavedReadingAidsEntry {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(super) show_translation: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(super) show_transliteration: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(super) wbw_show_translation: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(super) wbw_show_transliteration: Option<bool>,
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
        current.playback_speed = speed.clamp(MIN_PLAYBACK_SPEED, 2.5);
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
