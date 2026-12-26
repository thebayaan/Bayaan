//! Time-of-day and Friday ordering: day parts, `BayaanNow` mode, situational picks
//! and situationally ordered Adhkar and system playlists.

use super::{HomeSystemPlaylist, LastCompletedRecitation, MAX_SITUATIONAL_PICKS};
use crate::adhkar::{AdhkarEngine, SuperCategorySection};
use crate::catalog_data::SYSTEM_PLAYLISTS;
use crate::reciters::CatalogReciter;
use bayaan_models::{AdhkarTimeWindow, LocalTimeContext};
use bayaan_quran::surah_entry;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

// ── Situational Time-of-Day & Friday Context ────────────────────────────────

/// Local day part governing situational picks (`services/car/snapshot/situational.ts:47-65`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum LocalDayPart {
    /// `04:00..=10:59` local
    Morning,
    /// `11:00..=16:59` local
    Afternoon,
    /// `17:00..=20:59` local
    Evening,
    /// `21:00..=03:59` local
    Night,
}

impl LocalDayPart {
    pub const fn from_hour(hour: u8) -> Self {
        if hour >= 4 && hour < 11 {
            Self::Morning
        } else if hour >= 11 && hour < 17 {
            Self::Afternoon
        } else if hour >= 17 && hour < 21 {
            Self::Evening
        } else {
            Self::Night
        }
    }
}

/// Widget / Smart Stack `BayaanNow` mode (`home_adhkar_contract_reference.json:802-808`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum BayaanNowMode {
    Listening,
    MorningAdhkar,
    EveningAdhkar,
    Bedtime,
}

/// Action target for one situational pick (`services/car/snapshot/situational.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum SituationalPickTarget {
    Surah {
        surah_id: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
    },
    SystemPlaylist {
        playlist_id: String,
        surah_ids: Vec<u16>,
        color: String,
    },
}

/// One deduplicated situational pick ordered by contract priority 1..6 (`situational.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SituationalPick {
    pub id: String,
    pub title: String,
    pub subtitle: String,
    pub priority: u8,
    pub target: SituationalPickTarget,
}

/// Owned situational surah prompt (`"friday_kahf"` = 18 or `"bedtime_mulk"` = 67).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeSituationalSurah {
    pub surah: u16,
    pub reason_key: String,
}

/// Complete deterministic situational state for Home, CarPlay, and Widgets at `LocalTimeContext`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HomeSituationalContext {
    pub day_part: LocalDayPart,
    pub is_friday_kahf_window: bool,
    pub is_bedtime_mulk_window: bool,
    pub surah_of_the_day: u16,
    pub situational_surah: Option<HomeSituationalSurah>,
    pub adhkar_clock_window: AdhkarTimeWindow,
    pub adhkar_widget_period: AdhkarTimeWindow,
    pub situational_adhkar_super_id: Option<String>,
    pub bayaan_now_mode: BayaanNowMode,
    pub bayaan_now_relevance: f64,
    pub situational_picks: Vec<SituationalPick>,
    /// Main 13 Adhkar super-category IDs ordered with the active time-of-day super-category first.
    pub situational_adhkar_order: Vec<String>,
    /// All 12 system playlists ordered with Friday Essentials / active time-of-day playlist first.
    pub situational_playlist_order: Vec<HomeSystemPlaylist>,
    /// Up to 8 Featured reciters prioritized to have the active situational surah (Al-Kahf / Al-Mulk).
    pub situational_reciters: Vec<CatalogReciter>,
}

/// Computes `BayaanNowMode` and relevance score matching `home_adhkar_contract_reference.json:802-808`.
pub const fn bayaan_now_mode_for_time(
    time: &LocalTimeContext,
    is_audio_playing: bool,
) -> (BayaanNowMode, f64) {
    if is_audio_playing {
        return (BayaanNowMode::Listening, 1.0);
    }
    if time.hour >= 4 && time.hour < 11 {
        (BayaanNowMode::MorningAdhkar, 0.7)
    } else if time.hour >= 15 && time.hour < 20 {
        (BayaanNowMode::EveningAdhkar, 0.7)
    } else if time.hour >= 21 || time.hour < 4 {
        (BayaanNowMode::Bedtime, 0.6)
    } else {
        (BayaanNowMode::Listening, 0.2)
    }
}

/// Returns the 13 main Adhkar super-category IDs ordered situationally for `time`:
/// - `04:00..=10:59`: `"morning-adhkar"` first
/// - `11:00..=14:59`: `"morning-adhkar"` first (clock window is Morning)
/// - `15:00..=20:59`: `"evening-adhkar"` first
/// - `21:00..=03:59`: `"before-sleep"` first, followed by `"evening-adhkar"`
pub fn situational_adhkar_order_for_time(
    time: &LocalTimeContext,
    adhkar: Option<&AdhkarEngine>,
) -> Vec<String> {
    const CANONICAL_MAIN_INTERLEAVED: [&str; 13] = [
        "morning-adhkar",
        "evening-adhkar",
        "salah",
        "before-sleep",
        "after-salah",
        "waking-up",
        "salawat",
        "praises-of-allah",
        "istighfar",
        "nightmares",
        "protection-of-iman",
        "difficulties-happiness",
        "quranic-duas",
    ];

    let base_ids: Vec<String> = match adhkar {
        Some(engine) => engine
            .bento_interleaved(SuperCategorySection::Main)
            .into_iter()
            .map(|sc| sc.id.clone())
            .collect(),
        None => CANONICAL_MAIN_INTERLEAVED
            .iter()
            .map(|s| (*s).to_owned())
            .collect(),
    };

    let mut preferred: Vec<&str> = Vec::with_capacity(2);
    if let Some(sit_id) = AdhkarEngine::situational_super_category_id(time) {
        preferred.push(sit_id);
    }
    let clock_id = AdhkarEngine::active_time_window(time).super_category_id();
    if !preferred.contains(&clock_id) {
        preferred.push(clock_id);
    }

    let mut out = Vec::with_capacity(base_ids.len());
    let mut seen = HashSet::with_capacity(base_ids.len());
    for pref in preferred {
        if base_ids.iter().any(|id| id == pref) && seen.insert(pref.to_owned()) {
            out.push(pref.to_owned());
        }
    }
    for id in base_ids {
        if seen.insert(id.clone()) {
            out.push(id);
        }
    }
    out
}

/// Returns all 12 curated [`SYSTEM_PLAYLISTS`] ordered situationally for `time`:
/// - During Friday window (`Thu 18:00..Fri 18:59`): `"friday-essentials"` comes first!
/// - Active day-part playlist (`"morning-reflections"` 04..10, `"quick-listen"` 11..16,
///   `"evening-serenity"` 17..03) comes next (or first outside Friday window).
/// - Remaining playlists follow in canonical `SYSTEM_PLAYLISTS` order.
pub fn situational_system_playlist_order(time: &LocalTimeContext) -> Vec<HomeSystemPlaylist> {
    let mut priority_ids: Vec<&str> = Vec::with_capacity(2);
    if time.is_friday_kahf_window() {
        priority_ids.push("friday-essentials");
    }
    match LocalDayPart::from_hour(time.hour) {
        LocalDayPart::Morning => priority_ids.push("morning-reflections"),
        LocalDayPart::Afternoon => priority_ids.push("quick-listen"),
        LocalDayPart::Evening | LocalDayPart::Night => priority_ids.push("evening-serenity"),
    }

    let mut out = Vec::with_capacity(SYSTEM_PLAYLISTS.len());
    let mut seen = HashSet::with_capacity(SYSTEM_PLAYLISTS.len());
    for pid in priority_ids {
        if let Some(spec) = SYSTEM_PLAYLISTS.iter().find(|p| p.id == pid)
            && seen.insert(spec.id)
        {
            out.push(HomeSystemPlaylist::from(spec));
        }
    }
    for spec in &SYSTEM_PLAYLISTS {
        if seen.insert(spec.id) {
            out.push(HomeSystemPlaylist::from(spec));
        }
    }
    out
}

/// Builds deduplicated situational picks (max 4) following exact priority 1..6 rules
/// from `services/car/snapshot/situational.ts:35-189`.
pub fn build_situational_picks(
    time: &LocalTimeContext,
    top_reciter: Option<&CatalogReciter>,
    last_completed: Option<&LastCompletedRecitation>,
) -> Vec<SituationalPick> {
    const KAHF: u16 = 18;
    const MULK: u16 = 67;

    let mut candidates: Vec<SituationalPick> = Vec::with_capacity(6);

    let make_surah_pick =
        |id: &str, surah_id: u16, subtitle: &str, priority: u8| -> Option<SituationalPick> {
            let title = surah_entry(surah_id)
                .map(|s| s.name.to_owned())
                .unwrap_or_else(|_| format!("Surah {surah_id}"));
            match top_reciter {
                Some(rec) => {
                    let rw = rec.rewayat.iter().find(|r| r.has_surah(surah_id))?;
                    Some(SituationalPick {
                        id: id.to_owned(),
                        title,
                        subtitle: subtitle.to_owned(),
                        priority,
                        target: SituationalPickTarget::Surah {
                            surah_id,
                            reciter_id: Some(rec.id.clone()),
                            rewayat_id: Some(rw.id.clone()),
                        },
                    })
                }
                None => Some(SituationalPick {
                    id: id.to_owned(),
                    title,
                    subtitle: subtitle.to_owned(),
                    priority,
                    target: SituationalPickTarget::Surah {
                        surah_id,
                        reciter_id: None,
                        rewayat_id: None,
                    },
                }),
            }
        };

    let make_playlist_pick =
        |id: &str, playlist_id: &str, priority: u8| -> Option<SituationalPick> {
            let spec = SYSTEM_PLAYLISTS.iter().find(|p| p.id == playlist_id)?;
            let count = spec.surah_ids.len();
            let subtitle = if count == 0 {
                "None yet".to_owned()
            } else if count == 1 {
                "1 surah".to_owned()
            } else {
                format!("{count} surahs")
            };
            Some(SituationalPick {
                id: id.to_owned(),
                title: spec.title.to_owned(),
                subtitle,
                priority,
                target: SituationalPickTarget::SystemPlaylist {
                    playlist_id: spec.id.to_owned(),
                    surah_ids: spec.surah_ids.to_vec(),
                    color: spec.background_color.to_owned(),
                },
            })
        };

    // Priority 1: Friday Al-Kahf window (Thu 18:00..Fri 18:59 local)
    if time.is_friday_kahf_window()
        && let Some(pick) = make_surah_pick("now:kahf", KAHF, "Friday", 1)
    {
        candidates.push(pick);
    }

    // Priority 2..5: Time-of-day window
    match LocalDayPart::from_hour(time.hour) {
        LocalDayPart::Morning => {
            if let Some(pick) = make_playlist_pick("now:morning", "morning-reflections", 2) {
                candidates.push(pick);
            }
        }
        LocalDayPart::Afternoon => {
            if let Some(pick) = make_playlist_pick("now:afternoon", "quick-listen", 3) {
                candidates.push(pick);
            }
        }
        LocalDayPart::Evening => {
            if let Some(pick) = make_playlist_pick("now:evening", "evening-serenity", 4) {
                candidates.push(pick);
            }
        }
        LocalDayPart::Night => {
            if let Some(pick) = make_surah_pick("now:mulk", MULK, "Bedtime", 5) {
                candidates.push(pick);
            }
            if let Some(pick) = make_playlist_pick("now:evening", "evening-serenity", 5) {
                candidates.push(pick);
            }
        }
    }

    // Priority 6: Up Next after completed surah
    if let Some(last) = last_completed {
        let mut sorted = last.available_surah_ids.clone();
        sorted.sort_unstable();
        if let Some(&next_surah) = sorted.iter().find(|&&id| id > last.surah_id) {
            let title = surah_entry(next_surah)
                .map(|s| s.name.to_owned())
                .unwrap_or_else(|_| format!("Surah {next_surah}"));
            candidates.push(SituationalPick {
                id: "now:upnext".to_owned(),
                title,
                subtitle: "Up next".to_owned(),
                priority: 6,
                target: SituationalPickTarget::Surah {
                    surah_id: next_surah,
                    reciter_id: Some(last.reciter_id.clone()),
                    rewayat_id: Some(last.rewayat_id.clone()),
                },
            });
        }
    }

    // Deduplicate by id (first occurrence wins), cap at MAX_SITUATIONAL_PICKS (4)
    let mut seen = HashSet::with_capacity(MAX_SITUATIONAL_PICKS);
    let mut picks = Vec::with_capacity(MAX_SITUATIONAL_PICKS);
    for candidate in candidates {
        if seen.insert(candidate.id.clone()) {
            picks.push(candidate);
            if picks.len() >= MAX_SITUATIONAL_PICKS {
                break;
            }
        }
    }
    picks
}
