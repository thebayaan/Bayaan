//! Widget commands: the ambient sounds and command types, their JSON and URI forms,
//! and the queued App Group command drain.

use super::*;

/// Canonical ambient sound identifiers accepted by `startBedtime` widget commands.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum WidgetAmbientSound {
    Rain,
    Forest,
    Ocean,
    Stream,
    Thunder,
    Fireplace,
    Wind,
}

impl WidgetAmbientSound {
    pub const ALL: [Self; 7] = [
        Self::Rain,
        Self::Forest,
        Self::Ocean,
        Self::Stream,
        Self::Thunder,
        Self::Fireplace,
        Self::Wind,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Rain => "rain",
            Self::Forest => "forest",
            Self::Ocean => "ocean",
            Self::Stream => "stream",
            Self::Thunder => "thunder",
            Self::Fireplace => "fireplace",
            Self::Wind => "wind",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "rain" => Some(Self::Rain),
            "forest" => Some(Self::Forest),
            "ocean" => Some(Self::Ocean),
            "stream" => Some(Self::Stream),
            "thunder" => Some(Self::Thunder),
            "fireplace" => Some(Self::Fireplace),
            "wind" => Some(Self::Wind),
            _ => None,
        }
    }
}

/// Canonical widget IPC command (`modules/bayaan-widgets/src/commands.ts` &
/// `targets/widgets/_shared/WidgetCommandQueue.swift`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase")]
pub enum WidgetCommand {
    /// Absolute target playback state (`playing: true | false`).
    SetPlayback { playing: bool },
    /// Play a surah with optional reciter, rewayah, and Hafs starting ayah.
    #[serde(rename_all = "camelCase")]
    PlayTrack {
        surah_id: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
        ayah: Option<u16>,
    },
    /// Play a reciter (resumes their last surah or defaults to Al-Fatihah).
    #[serde(rename_all = "camelCase")]
    PlayReciter { reciter_id: String },
    /// Play a playlist starting at `item_id` (wrapping prior items to the end).
    #[serde(rename_all = "camelCase")]
    PlayPlaylist {
        playlist_id: String,
        item_id: Option<String>,
    },
    /// Start bedtime playback with surah, sleep timer (1..=240 min), and optional ambient sound.
    #[serde(rename_all = "camelCase")]
    StartBedtime {
        surah_id: u16,
        reciter_id: Option<String>,
        sleep_minutes: u32,
        ambient: Option<WidgetAmbientSound>,
    },
    /// Start an Adhkar list playback from `dhikr_id` (or first with audio).
    #[serde(rename_all = "camelCase")]
    PlayAdhkar {
        super_id: String,
        dhikr_id: Option<String>,
    },
    /// Absolute target playback state for the separate Adhkar audio player.
    SetAdhkarPlayback { playing: bool },
}

impl WidgetCommand {
    /// Validates all domain invariants (`surah_id` in `1..=114`, `sleep_minutes` in `1..=240`, etc.).
    pub fn validate(&self) -> BayaanResult<()> {
        match self {
            Self::SetPlayback { .. } | Self::SetAdhkarPlayback { .. } => Ok(()),
            Self::PlayTrack {
                surah_id,
                reciter_id,
                rewayat_id,
                ayah,
            } => {
                validate_surah_id(*surah_id)?;
                if let Some(a) = *ayah {
                    validate_ayah_for_surah(*surah_id, a)?;
                }
                validate_optional_non_empty_id(reciter_id.as_deref(), "reciterId")?;
                validate_optional_non_empty_id(rewayat_id.as_deref(), "rewayatId")?;
                Ok(())
            }
            Self::PlayReciter { reciter_id } => validate_non_empty_id(reciter_id, "reciterId"),
            Self::PlayPlaylist {
                playlist_id,
                item_id,
            } => {
                validate_non_empty_id(playlist_id, "playlistId")?;
                validate_optional_non_empty_id(item_id.as_deref(), "itemId")?;
                Ok(())
            }
            Self::StartBedtime {
                surah_id,
                reciter_id,
                sleep_minutes,
                ..
            } => {
                validate_surah_id(*surah_id)?;
                validate_optional_non_empty_id(reciter_id.as_deref(), "reciterId")?;
                if *sleep_minutes == 0 || *sleep_minutes > WIDGET_MAX_SLEEP_MINUTES {
                    return Err(BayaanError::InvalidArgument {
                        message: format!(
                            "invalid sleepMinutes {sleep_minutes}: expected 1..={WIDGET_MAX_SLEEP_MINUTES}"
                        ),
                    });
                }
                Ok(())
            }
            Self::PlayAdhkar { super_id, dhikr_id } => {
                validate_safe_slug(super_id, "superId")?;
                if let Some(d) = dhikr_id.as_deref() {
                    validate_safe_slug(d, "dhikrId")?;
                }
                Ok(())
            }
        }
    }

    /// Returns `true` when this command initiates new playback (vs toggling pause/resume).
    pub const fn is_play_command(&self) -> bool {
        !matches!(
            self,
            Self::SetPlayback { .. } | Self::SetAdhkarPlayback { .. }
        )
    }
}

/// Queued App Group / SharedPreferences widget command with enqueue timestamp.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QueuedWidgetCommand {
    pub command: WidgetCommand,
    #[serde(alias = "enqueued_at_ms")]
    pub enqueued_at: i64,
}

/// Deterministic drain result for `widgets.commandQueue` (`syncWidgets.ts:drainWidgetCommands`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WidgetCommandDrainPlan {
    /// Commands to execute in order after expiry filtering and deduplication.
    pub commands: Vec<WidgetCommand>,
    /// Maximum `enqueued_at` watermark across ALL taken entries (including stale commands)
    /// so waiting iOS AppIntents / Android `WidgetCommandActivity` release cleanly.
    pub handled_through_ms: i64,
    /// Number of stale commands dropped (`now_ms - enqueued_at > max_age_ms`).
    pub stale_dropped: usize,
    /// Whether the app must force-flush `ContinueListening` after draining.
    pub force_continue_listening_reload: bool,
}

/// Parses a single [`WidgetCommand`] from either:
/// - a JSON command object (`{"type":"playTrack","surahId":18,...}`), OR
/// - a widget action URI (`bayaan://widget/playTrack?surahId=18`, `bayaan://widget-command?...`).
pub fn parse_widget_command(raw: &str) -> BayaanResult<WidgetCommand> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "widget command input cannot be empty".to_owned(),
        });
    }
    if trimmed.starts_with('{') {
        let value: Value =
            serde_json::from_str(trimmed).map_err(|e| BayaanError::SerializationError {
                message: format!("invalid widget command JSON: {e}"),
            })?;
        return parse_widget_command_value(&value);
    }

    let parsed = parse_deep_link(trimmed)?;
    match parsed.route {
        DeepLinkRoute::WidgetAction { command } => Ok(command),
        other => Err(BayaanError::InvalidArgument {
            message: format!("URI is not a widget command action (parsed as {other:?})"),
        }),
    }
}

/// A time in milliseconds, rounded up when iOS wrote a fraction. The widget waits until the handled
/// watermark reaches the time it wrote, so rounding down would leave it waiting for its timeout.
fn value_as_i64_rounded_up(value: &Value) -> Option<i64> {
    match value.as_f64() {
        Some(ms) if value.as_i64().is_none() => value_as_i64(&Value::from(ms.ceil())),
        _ => value_as_i64(value),
    }
}

/// Decodes a JSON array of [`QueuedWidgetCommand`]s lossily (skipping malformed entries),
/// matching `modules/bayaan-widgets/src/commands.ts:parseQueuedCommands`.
pub fn parse_queued_widget_commands(json: &str) -> Vec<QueuedWidgetCommand> {
    let Ok(Value::Array(items)) = serde_json::from_str::<Value>(json.trim()) else {
        return Vec::new();
    };
    items
        .into_iter()
        .filter_map(|item| {
            let obj = item.as_object()?;
            let enqueued_at = obj
                .get("enqueuedAt")
                .or_else(|| obj.get("enqueued_at"))
                .or_else(|| obj.get("enqueued_at_ms"))
                .and_then(value_as_i64_rounded_up)?;
            let cmd_val = obj.get("command")?;
            let command = parse_widget_command_value(cmd_val).ok()?;
            Some(QueuedWidgetCommand {
                command,
                enqueued_at,
            })
        })
        .collect()
}

/// Filters fresh widget commands (`now_ms - enqueued_at <= max_age_ms`), sorts ascending by
/// `enqueued_at`, and deduplicates keeping only the latest play command plus any later
/// `setPlayback` and/or `setAdhkarPlayback` (`commands.ts:selectFreshCommands`).
pub fn select_fresh_widget_commands(
    queued: &[QueuedWidgetCommand],
    now_ms: i64,
    max_age_ms: i64,
) -> Vec<WidgetCommand> {
    let mut fresh: Vec<&QueuedWidgetCommand> = queued
        .iter()
        .filter(|q| now_ms.saturating_sub(q.enqueued_at) <= max_age_ms)
        .collect();
    fresh.sort_by_key(|q| q.enqueued_at);

    let mut last_play: Option<usize> = None;
    let mut last_set: Option<usize> = None;
    let mut last_adhkar_set: Option<usize> = None;

    for (idx, q) in fresh.iter().enumerate() {
        match q.command {
            WidgetCommand::SetPlayback { .. } => last_set = Some(idx),
            WidgetCommand::SetAdhkarPlayback { .. } => last_adhkar_set = Some(idx),
            _ => last_play = Some(idx),
        }
    }

    let mut picked: Vec<usize> = Vec::with_capacity(3);
    if let Some(lp) = last_play {
        picked.push(lp);
    }
    if let Some(ls) = last_set
        && last_play.is_none_or(|lp| ls > lp)
    {
        picked.push(ls);
    }
    if let Some(la) = last_adhkar_set
        && last_play.is_none_or(|lp| la > lp)
    {
        picked.push(la);
    }
    picked.sort_unstable();

    picked
        .into_iter()
        .filter_map(|i| fresh.get(i).map(|q| q.command.clone()))
        .collect()
}

/// Plans a full queue drain from raw App Group / SharedPreferences JSON, computing both the
/// deduplicated fresh commands and the monotonic `handled_through_ms` watermark (including stale
/// entries so waiting intents release immediately).
pub fn plan_widget_command_drain(
    queue_json: &str,
    now_ms: i64,
    max_age_ms: i64,
) -> WidgetCommandDrainPlan {
    let taken = parse_queued_widget_commands(queue_json);
    let handled_through_ms = taken.iter().map(|q| q.enqueued_at).max().unwrap_or(0);
    let fresh_count = taken
        .iter()
        .filter(|q| now_ms.saturating_sub(q.enqueued_at) <= max_age_ms)
        .count();
    let stale_dropped = taken.len().saturating_sub(fresh_count);
    let commands = select_fresh_widget_commands(&taken, now_ms, max_age_ms);
    let force_continue_listening_reload = !commands.is_empty();
    WidgetCommandDrainPlan {
        commands,
        handled_through_ms,
        stale_dropped,
        force_continue_listening_reload,
    }
}

/// Rotates playlist items so `item_id` is first and prior items wrap to the end
/// (`services/widgets/contentCommands.ts:rotateToItem`).
pub fn rotate_playlist_items<T: Clone>(entries: &[(String, T)], item_id: Option<&str>) -> Vec<T> {
    if entries.is_empty() {
        return Vec::new();
    }
    let start = item_id
        .and_then(|needle| entries.iter().position(|(id, _)| id == needle))
        .unwrap_or(0);
    entries[start..]
        .iter()
        .chain(entries[..start].iter())
        .map(|(_, value)| value.clone())
        .collect()
}

pub(super) fn parse_widget_command_from_uri_parts(
    segments: &[String],
    query: &BTreeMap<String, String>,
) -> BayaanResult<WidgetCommand> {
    if let Some(payload) = query.get("payload") {
        let value: Value =
            serde_json::from_str(payload).map_err(|e| BayaanError::SerializationError {
                message: format!("invalid widget command URI payload JSON: {e}"),
            })?;
        return parse_widget_command_value(&value);
    }

    let action = if segments.len() >= 2 {
        segments[1].as_str()
    } else {
        query
            .get("type")
            .or_else(|| query.get("action"))
            .map(String::as_str)
            .ok_or_else(|| BayaanError::InvalidArgument {
                message: "widget command URI missing action or type".to_owned(),
            })?
    };

    let cmd = match action {
        "setPlayback" | "set-playback" => WidgetCommand::SetPlayback {
            playing: parse_strict_bool(query.get("playing").map(String::as_str), "playing")?,
        },
        "playTrack" | "play-track" => WidgetCommand::PlayTrack {
            surah_id: parse_strict_u16(
                query
                    .get("surahId")
                    .or_else(|| query.get("surah"))
                    .map(String::as_str)
                    .unwrap_or(""),
                "surahId",
            )?,
            reciter_id: non_empty_opt(query.get("reciterId").map(String::as_str)),
            rewayat_id: non_empty_opt(query.get("rewayatId").map(String::as_str)),
            ayah: match query.get("ayah") {
                Some(raw) if !raw.is_empty() => Some(parse_strict_u16(raw, "ayah")?),
                _ => None,
            },
        },
        "playReciter" | "play-reciter" => WidgetCommand::PlayReciter {
            reciter_id: query.get("reciterId").cloned().ok_or_else(|| {
                BayaanError::InvalidArgument {
                    message: "playReciter URI missing reciterId".to_owned(),
                }
            })?,
        },
        "playPlaylist" | "play-playlist" => WidgetCommand::PlayPlaylist {
            playlist_id: query.get("playlistId").cloned().ok_or_else(|| {
                BayaanError::InvalidArgument {
                    message: "playPlaylist URI missing playlistId".to_owned(),
                }
            })?,
            item_id: non_empty_opt(query.get("itemId").map(String::as_str)),
        },
        "startBedtime" | "start-bedtime" => {
            let ambient = match query.get("ambient").map(String::as_str) {
                None | Some("") | Some("off") | Some("none") => None,
                Some(raw) => Some(WidgetAmbientSound::parse(raw).ok_or_else(|| {
                    BayaanError::InvalidArgument {
                        message: format!("invalid ambient sound '{raw}'"),
                    }
                })?),
            };
            let sleep_raw = query
                .get("sleepMinutes")
                .or_else(|| query.get("minutes"))
                .map(String::as_str)
                .unwrap_or("");
            if sleep_raw.is_empty() || !sleep_raw.bytes().all(|b| b.is_ascii_digit()) {
                return Err(BayaanError::InvalidArgument {
                    message: format!("invalid sleepMinutes '{sleep_raw}'"),
                });
            }
            let sleep_minutes =
                sleep_raw
                    .parse::<u32>()
                    .map_err(|_| BayaanError::InvalidArgument {
                        message: format!("sleepMinutes '{sleep_raw}' out of range"),
                    })?;
            WidgetCommand::StartBedtime {
                surah_id: parse_strict_u16(
                    query
                        .get("surahId")
                        .or_else(|| query.get("surah"))
                        .map(String::as_str)
                        .unwrap_or(""),
                    "surahId",
                )?,
                reciter_id: non_empty_opt(query.get("reciterId").map(String::as_str)),
                sleep_minutes,
                ambient,
            }
        }
        "playAdhkar" | "play-adhkar" => WidgetCommand::PlayAdhkar {
            super_id: query.get("superId").cloned().ok_or_else(|| {
                BayaanError::InvalidArgument {
                    message: "playAdhkar URI missing superId".to_owned(),
                }
            })?,
            dhikr_id: non_empty_opt(query.get("dhikrId").map(String::as_str)),
        },
        "setAdhkarPlayback" | "set-adhkar-playback" => WidgetCommand::SetAdhkarPlayback {
            playing: parse_strict_bool(query.get("playing").map(String::as_str), "playing")?,
        },
        other => {
            return Err(BayaanError::InvalidArgument {
                message: format!("unsupported widget command action '{other}'"),
            });
        }
    };
    cmd.validate()?;
    Ok(cmd)
}

fn parse_widget_command_value(value: &Value) -> BayaanResult<WidgetCommand> {
    let obj = value
        .as_object()
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: "widget command must be a JSON object".to_owned(),
        })?;
    let kind =
        obj.get("type")
            .and_then(Value::as_str)
            .ok_or_else(|| BayaanError::InvalidArgument {
                message: "widget command missing string 'type'".to_owned(),
            })?;

    let cmd = match kind {
        "setPlayback" => WidgetCommand::SetPlayback {
            playing: json_required_bool(obj, "playing")?,
        },
        "playTrack" => WidgetCommand::PlayTrack {
            surah_id: json_required_u16(obj, "surahId")?,
            reciter_id: json_optional_nullable_string(obj, "reciterId")?,
            rewayat_id: json_optional_nullable_string(obj, "rewayatId")?,
            ayah: json_optional_nullable_u16(obj, "ayah")?,
        },
        "playReciter" => WidgetCommand::PlayReciter {
            reciter_id: json_required_string(obj, "reciterId")?,
        },
        "playPlaylist" => WidgetCommand::PlayPlaylist {
            playlist_id: json_required_string(obj, "playlistId")?,
            item_id: json_optional_nullable_string(obj, "itemId")?,
        },
        "startBedtime" => {
            let ambient = match obj.get("ambient") {
                None | Some(Value::Null) => None,
                Some(Value::String(s)) => {
                    if s == "off" {
                        None
                    } else {
                        Some(WidgetAmbientSound::parse(s).ok_or_else(|| {
                            BayaanError::InvalidArgument {
                                message: format!("invalid ambient sound '{s}'"),
                            }
                        })?)
                    }
                }
                Some(_) => {
                    return Err(BayaanError::InvalidArgument {
                        message: "startBedtime 'ambient' must be string or null".to_owned(),
                    });
                }
            };
            WidgetCommand::StartBedtime {
                surah_id: json_required_u16(obj, "surahId")?,
                reciter_id: json_optional_nullable_string(obj, "reciterId")?,
                sleep_minutes: json_required_u32(obj, "sleepMinutes")?,
                ambient,
            }
        }
        "playAdhkar" => WidgetCommand::PlayAdhkar {
            super_id: json_required_string(obj, "superId")?,
            dhikr_id: json_optional_nullable_string(obj, "dhikrId")?,
        },
        "setAdhkarPlayback" => WidgetCommand::SetAdhkarPlayback {
            playing: json_required_bool(obj, "playing")?,
        },
        other => {
            return Err(BayaanError::InvalidArgument {
                message: format!("unknown widget command type '{other}'"),
            });
        }
    };
    cmd.validate()?;
    Ok(cmd)
}

pub(super) fn build_widget_command_uri(cmd: &WidgetCommand) -> String {
    match cmd {
        WidgetCommand::SetPlayback { playing } => {
            format!("{APP_URL_SCHEME}://widget/setPlayback?playing={playing}")
        }
        WidgetCommand::PlayTrack {
            surah_id,
            reciter_id,
            rewayat_id,
            ayah,
        } => {
            let mut params = vec![format!("surahId={surah_id}")];
            if let Some(r) = reciter_id {
                params.push(format!("reciterId={r}"));
            }
            if let Some(rw) = rewayat_id {
                params.push(format!("rewayatId={rw}"));
            }
            if let Some(a) = ayah {
                params.push(format!("ayah={a}"));
            }
            format!("{APP_URL_SCHEME}://widget/playTrack?{}", params.join("&"))
        }
        WidgetCommand::PlayReciter { reciter_id } => {
            format!("{APP_URL_SCHEME}://widget/playReciter?reciterId={reciter_id}")
        }
        WidgetCommand::PlayPlaylist {
            playlist_id,
            item_id,
        } => match item_id {
            Some(item) => {
                format!(
                    "{APP_URL_SCHEME}://widget/playPlaylist?playlistId={playlist_id}&itemId={item}"
                )
            }
            None => format!("{APP_URL_SCHEME}://widget/playPlaylist?playlistId={playlist_id}"),
        },
        WidgetCommand::StartBedtime {
            surah_id,
            reciter_id,
            sleep_minutes,
            ambient,
        } => {
            let mut params = vec![
                format!("surahId={surah_id}"),
                format!("sleepMinutes={sleep_minutes}"),
            ];
            if let Some(r) = reciter_id {
                params.push(format!("reciterId={r}"));
            }
            if let Some(a) = ambient {
                params.push(format!("ambient={}", a.as_str()));
            }
            format!(
                "{APP_URL_SCHEME}://widget/startBedtime?{}",
                params.join("&")
            )
        }
        WidgetCommand::PlayAdhkar { super_id, dhikr_id } => match dhikr_id {
            Some(d) => {
                format!("{APP_URL_SCHEME}://widget/playAdhkar?superId={super_id}&dhikrId={d}")
            }
            None => format!("{APP_URL_SCHEME}://widget/playAdhkar?superId={super_id}"),
        },
        WidgetCommand::SetAdhkarPlayback { playing } => {
            format!("{APP_URL_SCHEME}://widget/setAdhkarPlayback?playing={playing}")
        }
    }
}
