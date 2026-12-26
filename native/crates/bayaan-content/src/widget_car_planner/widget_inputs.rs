//! Inputs of the widget planner, plus the parsers and file names for artwork requests
//! and pending widget events.

use super::*;

/// Input reciter record accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerReciterInput {
    pub id: String,
    pub name: String,
    pub image_url: Option<String>,
    pub is_favorite: bool,
    pub is_spotlight_candidate: bool,
    pub rewayat: Vec<PlannerRewayahInput>,
}

/// Input rewayah stream record accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerRewayahInput {
    pub id: String,
    pub name: String,
    pub style: String,
    /// Available surah IDs (`1..=114`). Empty means full 114-surah Quran.
    pub surah_ids: Vec<u16>,
}

/// Input listening history / queue track record accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq)]
pub struct PlannerTrackInput {
    pub surah_id: u16,
    pub surah_name: Option<String>,
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: Option<String>,
    pub is_user_upload: bool,
    pub user_recitation_id: Option<String>,
    pub progress: f64,
    pub duration_sec: f64,
    pub timestamp_ms: i64,
}

/// Input downloaded surah entry accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerDownloadInput {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_id: u16,
    pub completed: bool,
    pub download_date_ms: i64,
}

/// Input playlist item entry accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerPlaylistItemInput {
    pub id: String,
    pub surah_id: u16,
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub order_index: i64,
    pub user_recitation_id: Option<String>,
}

/// Input user playlist accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerUserPlaylistInput {
    pub id: String,
    pub name: String,
    pub color: String,
    pub updated_at_ms: i64,
    pub items: Vec<PlannerPlaylistItemInput>,
}

/// Input seed dhikr for `catalog.json` Tasbeeh pick list.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerDhikrCatalogInput {
    pub id: String,
    pub arabic: String,
    pub translation: Option<String>,
    pub repeat_count: u32,
}

/// Input for [`build_complete_widget_bundle`].
#[derive(Debug, Clone, Default)]
pub struct WidgetBundleInput {
    pub now_unix_ms: i64,
    pub theme: WidgetThemeMode,
    pub queue_tracks: Vec<PlannerTrackInput>,
    pub current_index: usize,
    pub is_playing: bool,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub rate: f64,
    pub active_ayah: Option<NowPlayingActivityAyah>,
    pub recent_tracks: Vec<PlannerTrackInput>,
    pub default_reciter_id: Option<String>,
    pub reciters: Vec<PlannerReciterInput>,
    pub last_read_page: Option<u16>,
    pub last_read_surah_id: Option<u16>,
    pub last_read_opening_text: String,
    pub tasbeeh_counts: BTreeMap<String, u32>,
    pub tasbeeh_counts_day: Option<String>,
    pub catalog_adhkar: Vec<PlannerDhikrCatalogInput>,
    pub adhkar_playback: Option<WidgetAdhkarPlayback>,
    pub adhkar_live_activity: Option<AdhkarSessionActivityState>,
    pub downloads: Vec<PlannerDownloadInput>,
    pub playlists: Vec<PlannerUserPlaylistInput>,
    pub sleep_timer_ends_at_ms: Option<i64>,
    pub ayat_of_the_day_pool: Vec<StaticAyahEntry>,
    pub cached_surah_artwork_ids: BTreeSet<u16>,
    pub cached_reciter_artwork_ids: BTreeSet<String>,
    pub configured_play_surah_control_id: Option<u16>,
    pub adhkar_feature_enabled: bool,
    pub bedtime_feature_enabled: bool,
}

/// Parsed payload from the shared App Group key `widgets.artworkRequests`
/// (`{"surahIds":[...],"reciterIds":[...]}` written by `WidgetStores.swift:24-33`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetArtworkRequests {
    pub surah_ids: Vec<u16>,
    pub reciter_ids: Vec<String>,
}

/// Parses a `widgets.artworkRequests` JSON string into deduplicated, validated surah IDs
/// (`1..=114`) and reciter IDs (capped at [`WIDGET_MAX_REQUESTED_RECITERS`]).
///
/// Accepts both the canonical object format (`{"surahIds":[18,36],"reciterIds":["mishary"]}`
/// and snake_case equivalents) and legacy JSON string arrays (`["surah-18","reciter:mishary"]`).
pub fn parse_widget_artwork_requests(raw_json: &str) -> WidgetArtworkRequests {
    let trimmed = raw_json.trim();
    if trimmed.is_empty() {
        return WidgetArtworkRequests::default();
    }
    let Ok(val) = serde_json::from_str::<serde_json::Value>(trimmed) else {
        return WidgetArtworkRequests::default();
    };

    let mut seen_surahs: HashSet<u16> = HashSet::new();
    let mut surah_ids: Vec<u16> = Vec::new();
    let mut seen_reciters: HashSet<String> = HashSet::new();
    let mut reciter_ids: Vec<String> = Vec::new();

    let push_surah = |id: u16, seen: &mut HashSet<u16>, out: &mut Vec<u16>| {
        if (1..=TOTAL_SURAHS).contains(&id) && seen.insert(id) {
            out.push(id);
        }
    };
    let push_reciter = |raw: &str, seen: &mut HashSet<String>, out: &mut Vec<String>| {
        let clean = raw.trim();
        if !clean.is_empty()
            && out.len() < WIDGET_MAX_REQUESTED_RECITERS
            && seen.insert(clean.to_owned())
        {
            out.push(clean.to_owned());
        }
    };

    match val {
        serde_json::Value::Object(map) => {
            if let Some(arr) = map
                .get("surahIds")
                .or_else(|| map.get("surah_ids"))
                .and_then(serde_json::Value::as_array)
            {
                for item in arr {
                    if let Some(n) = item.as_u64().and_then(|v| u16::try_from(v).ok()) {
                        push_surah(n, &mut seen_surahs, &mut surah_ids);
                    } else if let Some(s) = item.as_str()
                        && let Ok(n) = s.trim().parse::<u16>()
                    {
                        push_surah(n, &mut seen_surahs, &mut surah_ids);
                    }
                }
            }
            if let Some(arr) = map
                .get("reciterIds")
                .or_else(|| map.get("reciter_ids"))
                .and_then(serde_json::Value::as_array)
            {
                for item in arr {
                    if let Some(s) = item.as_str() {
                        push_reciter(s, &mut seen_reciters, &mut reciter_ids);
                    }
                }
            }
        }
        serde_json::Value::Array(arr) => {
            for item in arr {
                if let Some(n) = item.as_u64().and_then(|v| u16::try_from(v).ok()) {
                    push_surah(n, &mut seen_surahs, &mut surah_ids);
                } else if let Some(s) = item.as_str() {
                    let s = s.trim();
                    if let Some(rest) = s
                        .strip_prefix("surah-")
                        .or_else(|| s.strip_prefix("surah:"))
                    {
                        let numeric = rest.strip_suffix(".jpg").unwrap_or(rest);
                        if let Ok(n) = numeric.parse::<u16>() {
                            push_surah(n, &mut seen_surahs, &mut surah_ids);
                        }
                    } else if let Some(rest) = s
                        .strip_prefix("reciter:")
                        .or_else(|| s.strip_prefix("reciter-"))
                    {
                        let clean = rest.strip_suffix(".jpg").unwrap_or(rest);
                        push_reciter(clean, &mut seen_reciters, &mut reciter_ids);
                    } else if let Ok(n) = s.parse::<u16>() {
                        push_surah(n, &mut seen_surahs, &mut surah_ids);
                    }
                }
            }
        }
        _ => {}
    }

    WidgetArtworkRequests {
        surah_ids,
        reciter_ids,
    }
}

/// One pending analytics event written by the widget extension into `widgets.pendingEvents`
/// (`WidgetStores.swift:82-97`, e.g. `adhkar_session_completed`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetPendingEvent {
    pub name: String,
    /// Canonical JSON object string of event properties (defaults to `"{}"`).
    pub props_json: String,
    /// Optional completion timestamp in epoch milliseconds.
    pub completed_at_ms: Option<i64>,
}

/// Parses a `widgets.pendingEvents` JSON array written by the widget extension, ignoring
/// malformed entries or empty event names.
pub fn parse_widget_pending_events(raw_json: &str) -> Vec<WidgetPendingEvent> {
    let trimmed = raw_json.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    let Ok(serde_json::Value::Array(items)) = serde_json::from_str::<serde_json::Value>(trimmed)
    else {
        return Vec::new();
    };

    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let Some(obj) = item.as_object() else {
            continue;
        };
        let Some(name) = obj
            .get("name")
            .and_then(serde_json::Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
        else {
            continue;
        };
        let props_json = match obj.get("props") {
            Some(v @ serde_json::Value::Object(_)) => {
                serde_json::to_string(v).unwrap_or_else(|_| "{}".to_owned())
            }
            _ => "{}".to_owned(),
        };
        let completed_at_ms = obj
            .get("completedAtMs")
            .or_else(|| obj.get("completed_at_ms"))
            .and_then(|v| {
                v.as_i64().or_else(|| {
                    v.as_f64()
                        .filter(|f| f.is_finite())
                        .map(|f| f.round() as i64)
                })
            });
        out.push(WidgetPendingEvent {
            name: name.to_owned(),
            props_json,
            completed_at_ms,
        });
    }
    out
}

/// Deterministic artwork cache filename for a reciter (`buildSnapshot.ts:artworkFileName`).
pub fn widget_reciter_artwork_filename(reciter_id: &str) -> String {
    let sanitized: String = reciter_id
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
                c
            } else {
                '_'
            }
        })
        .collect();
    format!("reciter-{sanitized}.jpg")
}

/// Deterministic artwork cache filename for a surah card (`artworkNames.ts`).
pub fn widget_surah_artwork_filename(surah_id: u16) -> String {
    format!("surah-{surah_id}.jpg")
}

/// Valid surah ID eligible for a surah artwork card (`None` for uploads or invalid IDs).
pub const fn widget_card_surah_id(surah_id: u16, is_user_upload: bool) -> Option<u16> {
    if !is_user_upload && surah_id >= 1 && surah_id <= TOTAL_SURAHS {
        Some(surah_id)
    } else {
        None
    }
}
