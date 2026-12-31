//! App settings, reading aids and the saved mushaf session.

use bayaan_db::ReadingProgress;
use bayaan_models::{AllahNameHighlightColor, LanguageCode, MushafScript, RewayahId, VerseKey};
use serde::{Deserialize, Serialize};

/// User reading position and Khatm completion tracker (`UserDb`).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiReadingProgress {
    pub id: String,
    pub last_page: u16,
    pub last_verse_key: Option<VerseKey>,
    pub rewayah: RewayahId,
    pub scroll_offset: f64,
    pub pages_read: Vec<u16>,
    pub khatm_count: u32,
    pub updated_at_ms: i64,
}

impl From<ReadingProgress> for FfiReadingProgress {
    fn from(p: ReadingProgress) -> Self {
        Self {
            id: p.id,
            last_page: p.last_page,
            last_verse_key: p.last_verse_key,
            rewayah: p.rewayah,
            scroll_offset: p.scroll_offset,
            pages_read: p.pages_read,
            khatm_count: p.khatm_count,
            updated_at_ms: p.updated_at_ms,
        }
    }
}

impl From<FfiReadingProgress> for ReadingProgress {
    fn from(p: FfiReadingProgress) -> Self {
        Self {
            id: p.id,
            last_page: p.last_page,
            last_verse_key: p.last_verse_key,
            rewayah: p.rewayah,
            scroll_offset: p.scroll_offset,
            pages_read: p.pages_read,
            khatm_count: p.khatm_count,
            updated_at_ms: p.updated_at_ms,
        }
    }
}

fn default_true() -> bool {
    true
}

fn default_appearance_mode() -> String {
    "system".to_owned()
}

fn default_page_design() -> String {
    "book".to_owned()
}

fn default_arabic_text_weight() -> String {
    "normal".to_owned()
}

fn default_view_mode() -> String {
    "mushaf".to_owned()
}

fn default_scroll_direction() -> String {
    "horizontal".to_owned()
}

/// Canonical persisted app & Mushaf settings snapshot stored in `UserDb`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct FfiAppSettingsSnapshot {
    pub language: LanguageCode,
    pub reading_theme_id: String,
    pub dark_reading_theme_id: String,
    pub mushaf_script: MushafScript,
    pub rewayah: RewayahId,
    pub tajweed_enabled: bool,
    pub rewayah_highlights_enabled: bool,
    pub allah_name_highlight_color: Option<AllahNameHighlightColor>,
    pub keep_screen_awake: bool,
    pub arabic_font_scale: f32,
    pub translation_font_scale: f32,
    pub active_translation_ids: Vec<String>,
    pub active_tafseer_id: Option<String>,
    pub default_reciter_id: Option<String>,
    pub default_rewayat_id: Option<String>,
    pub playback_speed: f32,
    pub recitation_hide_text: bool,
    pub haptics_enabled: bool,
    pub analytics_consent: bool,
    pub updated_at_ms: i64,
    #[serde(default = "default_true")]
    #[uniffi(default = true)]
    pub recitation_check_mistakes: bool,
    #[serde(default = "default_true")]
    #[uniffi(default = true)]
    pub recitation_mistake_haptics: bool,
    /// App appearance preference (`"system"` | `"light"` | `"dark"`).
    #[serde(default = "default_appearance_mode")]
    #[uniffi(default = "system")]
    pub appearance_mode: String,
    /// Mushaf page framing design (`"book"` | `"fullscreen"`).
    #[serde(default = "default_page_design")]
    #[uniffi(default = "book")]
    pub page_design: String,
    /// Arabic glyph weight (`"normal"` | `"medium"` | `"bold"`).
    #[serde(default = "default_arabic_text_weight")]
    #[uniffi(default = "normal")]
    pub arabic_text_weight: String,
    /// Thematic passage highlighting toggle in Mushaf (`mushafSettingsStore.ts`).
    #[serde(default)]
    #[uniffi(default = false)]
    pub show_themes: bool,
    /// Word-by-word inline glosses toggle in Mushaf (`mushafSettingsStore.ts`, default `false`).
    #[serde(default)]
    #[uniffi(default = false)]
    pub show_wbw: bool,
    /// Mushaf view mode (`"mushaf"` | `"list"`).
    #[serde(default = "default_view_mode")]
    #[uniffi(default = "mushaf")]
    pub view_mode: String,
    /// Mushaf page scroll direction (`"horizontal"` | `"vertical"`).
    #[serde(default = "default_scroll_direction")]
    #[uniffi(default = "horizontal")]
    pub scroll_direction: String,
    /// Cold-launch Mushaf restoration flag (`_layout.tsx:lastScreenWasMushaf`).
    #[serde(default)]
    #[uniffi(default = false)]
    pub last_screen_was_mushaf: bool,
}

impl Default for FfiAppSettingsSnapshot {
    fn default() -> Self {
        Self {
            language: LanguageCode::En,
            reading_theme_id: bayaan_models::DEFAULT_LIGHT_THEME_ID.to_owned(),
            dark_reading_theme_id: bayaan_models::DEFAULT_DARK_THEME_ID.to_owned(),
            mushaf_script: MushafScript::Madani1405,
            rewayah: RewayahId::Hafs,
            tajweed_enabled: false,
            rewayah_highlights_enabled: true,
            allah_name_highlight_color: None,
            keep_screen_awake: true,
            arabic_font_scale: 1.0,
            translation_font_scale: 1.0,
            active_translation_ids: vec![bayaan_content::DEFAULT_TRANSLATION_ID.to_owned()],
            active_tafseer_id: Some("169".to_owned()),
            default_reciter_id: None,
            default_rewayat_id: None,
            playback_speed: 1.0,
            recitation_hide_text: false,
            haptics_enabled: true,
            analytics_consent: true,
            updated_at_ms: 0,
            recitation_check_mistakes: true,
            recitation_mistake_haptics: true,
            appearance_mode: default_appearance_mode(),
            page_design: default_page_design(),
            arabic_text_weight: default_arabic_text_weight(),
            show_themes: false,
            show_wbw: false,
            view_mode: default_view_mode(),
            scroll_direction: default_scroll_direction(),
            last_screen_was_mushaf: false,
        }
    }
}

/// Sparse patch applied atomically to [`FfiAppSettingsSnapshot`] inside `UserDb`.
#[derive(Debug, Clone, Default, PartialEq, uniffi::Record)]
pub struct FfiAppSettingsPatch {
    pub language: Option<LanguageCode>,
    pub reading_theme_id: Option<String>,
    pub dark_reading_theme_id: Option<String>,
    pub mushaf_script: Option<MushafScript>,
    pub rewayah: Option<RewayahId>,
    pub tajweed_enabled: Option<bool>,
    pub rewayah_highlights_enabled: Option<bool>,
    pub set_allah_name_highlight: bool,
    pub allah_name_highlight_color: Option<AllahNameHighlightColor>,
    pub keep_screen_awake: Option<bool>,
    pub arabic_font_scale: Option<f32>,
    pub translation_font_scale: Option<f32>,
    pub active_translation_ids: Option<Vec<String>>,
    pub set_active_tafseer: bool,
    pub active_tafseer_id: Option<String>,
    pub set_default_reciter: bool,
    pub default_reciter_id: Option<String>,
    pub default_rewayat_id: Option<String>,
    pub playback_speed: Option<f32>,
    pub recitation_hide_text: Option<bool>,
    pub haptics_enabled: Option<bool>,
    pub analytics_consent: Option<bool>,
    #[uniffi(default = None)]
    pub recitation_check_mistakes: Option<bool>,
    #[uniffi(default = None)]
    pub recitation_mistake_haptics: Option<bool>,
    #[uniffi(default = None)]
    pub appearance_mode: Option<String>,
    #[uniffi(default = None)]
    pub page_design: Option<String>,
    #[uniffi(default = None)]
    pub arabic_text_weight: Option<String>,
    #[uniffi(default = None)]
    pub show_themes: Option<bool>,
    #[uniffi(default = None)]
    pub show_wbw: Option<bool>,
    #[uniffi(default = None)]
    pub view_mode: Option<String>,
    #[uniffi(default = None)]
    pub scroll_direction: Option<String>,
    #[uniffi(default = None)]
    pub last_screen_was_mushaf: Option<bool>,
}

/// Per-UI-language reading-aid toggles (`store/readingAidsByLanguage.ts`):
/// isolated per language (`en` defaults `show_translation=true, wbw_show_translation=true`;
/// `ar` defaults all four flags to `false`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct FfiReadingAidsSettings {
    pub show_translation: bool,
    pub show_transliteration: bool,
    pub wbw_show_translation: bool,
    pub wbw_show_transliteration: bool,
}

/// Sparse patch applied to a single UI language's persisted reading-aid toggles.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiReadingAidsPatch {
    #[uniffi(default = None)]
    pub show_translation: Option<bool>,
    #[uniffi(default = None)]
    pub show_transliteration: Option<bool>,
    #[uniffi(default = None)]
    pub wbw_show_translation: Option<bool>,
    #[uniffi(default = None)]
    pub wbw_show_transliteration: Option<bool>,
}

/// Persisted Mushaf reader session restore state (`mushaf-session`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct FfiMushafSessionState {
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub page: u16,
    pub view_mode: String,
    pub last_verse_key: Option<VerseKey>,
    pub updated_at_ms: i64,
}
