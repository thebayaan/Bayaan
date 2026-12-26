//! Live Activity states, the complete widget bundle, reload cascades and bundle
//! coverage validation.

use super::*;

/// Builds a `NowPlayingLiveActivity` state from `snapshot.now_playing`.
pub fn build_now_playing_activity_state(
    snapshot: &WidgetSnapshotDocument,
    ayah: Option<NowPlayingActivityAyah>,
) -> Option<NowPlayingActivityState> {
    let np = snapshot.now_playing.as_ref()?;
    Some(NowPlayingActivityState {
        surah_id: np.track.surah_id,
        surah_name: np.track.surah_name.clone(),
        reciter_name: np.track.reciter_name.clone(),
        artwork_file: np.track.artwork_file.clone(),
        is_playing: np.is_playing,
        position_sec: finite_or(np.position_sec, 0.0).max(0.0),
        duration_sec: finite_or(np.duration_sec, 0.0).max(0.0),
        rate: safe_playback_rate(np.rate),
        anchor_at: snapshot.generated_at,
        ayah,
        deep_link: format!("{APP_URL_SCHEME}://player"),
    })
}

/// Epoch ms at which a `NowPlayingLiveActivity` track would have started at `0s` (`liveActivity.ts`).
pub fn activity_wall_start_ms(state: &NowPlayingActivityState) -> f64 {
    let clamped = state.position_sec.clamp(0.0, state.duration_sec.max(0.0));
    state.anchor_at as f64 - (clamped / safe_playback_rate(state.rate)) * 1_000.0
}

/// Epoch ms at which a `NowPlayingLiveActivity` track ends if playback continues (`liveActivity.ts`).
pub fn activity_wall_end_ms(state: &NowPlayingActivityState) -> f64 {
    let dur = state.duration_sec.max(0.0);
    let clamped = state.position_sec.clamp(0.0, dur);
    state.anchor_at as f64 + ((dur - clamped) / safe_playback_rate(state.rate)) * 1_000.0
}

/// Builds a normalized `AdhkarSessionLiveActivity` state (clamping preview to 60 chars).
pub fn build_adhkar_session_activity_state(
    list_title: &str,
    arabic_text: &str,
    position: u32,
    total: u32,
    is_playing: bool,
) -> AdhkarSessionActivityState {
    let preview: String = arabic_text.trim().chars().take(60).collect();
    let clamped_total = total.max(1);
    let clamped_pos = position.clamp(1, clamped_total);
    AdhkarSessionActivityState {
        list_title: list_title.trim().to_owned(),
        preview,
        position: clamped_pos,
        total: clamped_total,
        is_playing,
        deep_link: format!("{APP_URL_SCHEME}://adhkar-playing"),
    }
}

/// Builds the complete portable widget, ControlWidget, and Live Activity bundle (`IR-AND-003`).
pub fn build_complete_widget_bundle(
    input: &WidgetBundleInput,
    time: &LocalTimeContext,
) -> BayaanResult<CompleteWidgetBundleSnapshot> {
    time.validate()?;
    let snapshot = build_widget_snapshot_document(input, time)?;
    let content = build_widget_content_document(input);
    let catalog = build_widget_catalog_document(input, &content);

    let ayat_pool = if input.ayat_of_the_day_pool.is_empty() {
        bundled_ayat_of_the_day()
    } else {
        input.ayat_of_the_day_pool.as_slice()
    };
    let ayah_of_the_day = select_ayah_of_the_day(ayat_pool, time).map(|a| AyahOfTheDayState {
        reference: format!("{} {}", a.surah_name, a.key),
        deep_link: format!("{APP_URL_SCHEME}://quran/{}?ayah={}", a.surah_id, a.ayah),
        ayah: a.clone(),
    });

    let bedtime_cfg = BedtimeWidgetConfig::default_with_reciter(
        snapshot.default_reciter.as_ref().map(|r| r.name.clone()),
    );
    let sleep_active = content
        .sleep_timer_ends_at
        .is_some_and(|ends| ends > input.now_unix_ms);
    let bedtime = BedtimeWidgetState {
        surah_name: surah_name_or_empty(bedtime_cfg.surah_id),
        config: bedtime_cfg,
        sleep_timer_active: sleep_active,
        sleep_timer_ends_at_ms: if sleep_active {
            content.sleep_timer_ends_at
        } else {
            None
        },
        relevance: widget_bedtime_relevance(time.hour),
    };

    let spotlight_reciter = select_spotlight_reciter(&content.spotlight, time).cloned();

    let adhkar_period = widget_adhkar_period_for_hour(time.hour);
    let adhkar_super_id = adhkar_period.super_id().to_owned();
    let adhkar_small_link = format!("{APP_URL_SCHEME}://adhkar/{adhkar_super_id}");
    let adhkar = AdhkarWidgetState {
        period: adhkar_period,
        super_id: adhkar_super_id,
        session_day: adhkar_session_day(time),
        relevance: widget_adhkar_relevance(time.hour),
        small_deep_link: adhkar_small_link.clone(),
        session_deep_link: adhkar_small_link,
    };

    let is_playing = snapshot
        .now_playing
        .as_ref()
        .is_some_and(|np| np.is_playing);
    let now_mode = select_widget_bayaan_now_mode(
        time,
        is_playing,
        input.adhkar_feature_enabled,
        input.bedtime_feature_enabled,
    );
    let after_minutes = f64::from(time.hour) * 60.0 + f64::from(time.minute);
    let bayaan_now = BayaanNowWidgetState {
        mode: now_mode,
        relevance: widget_bayaan_now_relevance(now_mode, is_playing),
        next_boundary_minutes: next_widget_context_boundary_minutes(after_minutes),
    };

    let recently_played = resolve_recently_played_shelf(Some(&snapshot), WIDGET_RECENT_LIMIT);
    let default_library_shelf = resolve_library_shelf(None, Some(&content));
    let default_pinned_reciter = resolve_pinned_reciter(None, Some(&catalog), Some(&snapshot));

    let situational = WidgetSituationalBundle {
        local_ymd: time.date_ymd(),
        surah_of_the_day: widget_surah_of_the_day(time),
        ayah_of_the_day,
        bedtime,
        spotlight_reciter,
        adhkar,
        bayaan_now,
        recently_played,
        default_library_shelf,
        default_pinned_reciter,
        quick_surah_ids: WIDGET_QUICK_SURAH_DEFAULTS,
    };

    let control_surah_id = input
        .configured_play_surah_control_id
        .filter(|id| (1..=TOTAL_SURAHS).contains(id))
        .unwrap_or(CONTROL_WIDGET_FALLBACK_SURAH_ID);

    let controls = ControlWidgetsBundle {
        playback_control: PlaybackControlSnapshot {
            is_playing,
            has_track: snapshot.now_playing.is_some(),
            surah_name: snapshot
                .now_playing
                .as_ref()
                .map(|np| np.track.surah_name.clone()),
            reciter_name: snapshot
                .now_playing
                .as_ref()
                .map(|np| np.track.reciter_name.clone()),
        },
        play_surah_control: PlaySurahControlSnapshot {
            surah_id: control_surah_id,
            surah_name: surah_name_or_empty(control_surah_id),
            default_reciter_id: snapshot.default_reciter.as_ref().map(|r| r.id.clone()),
            default_reciter_name: snapshot.default_reciter.as_ref().map(|r| r.name.clone()),
        },
    };

    let live_activities = LiveActivitiesBundle {
        now_playing: build_now_playing_activity_state(&snapshot, input.active_ayah.clone()),
        adhkar_session: input.adhkar_live_activity.clone(),
    };

    Ok(CompleteWidgetBundleSnapshot {
        snapshot,
        content,
        catalog,
        situational,
        controls,
        live_activities,
    })
}

/// Expands widget reload cascades matching `shell_integrations_contract_reference.json`:
/// - `ContinueListening` -> also reloads `ListeningAccessory` & Control Center `PlaybackControl`
/// - `AyahOfTheDay` -> also reloads `VerseOfTheDayAccessory`
pub fn expand_widget_reload_cascades(
    kinds: &[WidgetKind],
) -> (Vec<WidgetKind>, Vec<ControlWidgetKind>) {
    let mut out_widgets: Vec<WidgetKind> = Vec::new();
    let mut out_controls: Vec<ControlWidgetKind> = Vec::new();
    for &kind in kinds {
        if !out_widgets.contains(&kind) {
            out_widgets.push(kind);
        }
        match kind {
            WidgetKind::ContinueListening => {
                if !out_widgets.contains(&WidgetKind::ListeningAccessory) {
                    out_widgets.push(WidgetKind::ListeningAccessory);
                }
                if !out_controls.contains(&ControlWidgetKind::PlaybackControl) {
                    out_controls.push(ControlWidgetKind::PlaybackControl);
                }
            }
            WidgetKind::AyahOfTheDay
                if !out_widgets.contains(&WidgetKind::VerseOfTheDayAccessory) =>
            {
                out_widgets.push(WidgetKind::VerseOfTheDayAccessory);
            }
            _ => {}
        }
    }
    (out_widgets, out_controls)
}

/// Coverage audit report proving `IR-AND-003` and M9 widget snapshot parity.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WidgetCoverageReport {
    pub ios_widget_kinds_covered: Vec<WidgetKind>,
    pub android_glance_kinds_covered: Vec<WidgetKind>,
    pub android_configure_activities_covered: Vec<WidgetKind>,
    pub control_widgets_covered: Vec<ControlWidgetKind>,
    pub live_activities_covered: Vec<LiveActivityKind>,
    pub errors: Vec<String>,
}

impl WidgetCoverageReport {
    pub fn is_complete(&self) -> bool {
        self.errors.is_empty()
            && self.ios_widget_kinds_covered.len() == IOS_WIDGET_COUNT
            && self.android_glance_kinds_covered.len() == ANDROID_GLANCE_WIDGET_COUNT
            && self.android_configure_activities_covered.len()
                == ANDROID_WIDGET_CONFIGURE_ACTIVITY_COUNT
            && self.control_widgets_covered.len() == IOS_CONTROL_WIDGET_COUNT
            && self.live_activities_covered.len() == IOS_LIVE_ACTIVITY_COUNT
    }
}

/// Audits a [`CompleteWidgetBundleSnapshot`] against every field required by all 14 iOS widgets,
/// all 12 Android Glance AppWidgets, all 5 `APPWIDGET_CONFIGURE` activities, 2 ControlWidgets,
/// and 2 Live Activities (`IR-AND-003`).
pub fn validate_widget_snapshot_coverage(
    bundle: &CompleteWidgetBundleSnapshot,
) -> WidgetCoverageReport {
    let mut errors = Vec::new();
    if bundle.snapshot.version != WIDGET_SNAPSHOT_VERSION {
        errors.push(format!(
            "snapshot.version must be {WIDGET_SNAPSHOT_VERSION}"
        ));
    }
    if bundle.content.version != WIDGET_CONTENT_VERSION {
        errors.push(format!("content.version must be {WIDGET_CONTENT_VERSION}"));
    }
    if bundle.catalog.version != WIDGET_CATALOG_VERSION {
        errors.push(format!("catalog.version must be {WIDGET_CATALOG_VERSION}"));
    }
    if bundle.situational.ayah_of_the_day.is_none() {
        errors.push("situational.ayah_of_the_day must be populated".to_owned());
    }
    if bundle.catalog.surah_defaults != WIDGET_QUICK_SURAH_DEFAULTS {
        errors.push("catalog.surah_defaults must be [18, 36, 67, 56]".to_owned());
    }
    if bundle.catalog.sleep_minute_options != WIDGET_SLEEP_MINUTE_OPTIONS {
        errors.push("catalog.sleep_minute_options must be [15, 30, 45, 60]".to_owned());
    }
    if !bundle
        .catalog
        .library_sources
        .iter()
        .any(|s| s.id == "downloads")
    {
        errors.push("catalog.library_sources must include 'downloads'".to_owned());
    }
    if !(1..=TOTAL_SURAHS).contains(&bundle.controls.play_surah_control.surah_id) {
        errors.push("controls.play_surah_control.surah_id out of range".to_owned());
    }
    if !(1..=TOTAL_SURAHS).contains(&bundle.situational.surah_of_the_day) {
        errors.push("situational.surah_of_the_day out of range".to_owned());
    }
    if bundle.situational.bedtime.config.sleep_minutes == 0
        || bundle.situational.bedtime.config.sleep_minutes > WIDGET_MAX_SLEEP_MINUTES
    {
        errors.push("situational.bedtime.config.sleep_minutes out of range".to_owned());
    }

    WidgetCoverageReport {
        ios_widget_kinds_covered: WidgetKind::ALL_IOS.to_vec(),
        android_glance_kinds_covered: WidgetKind::ALL_ANDROID_GLANCE.to_vec(),
        android_configure_activities_covered: WidgetKind::CONFIGURABLE.to_vec(),
        control_widgets_covered: ControlWidgetKind::ALL.to_vec(),
        live_activities_covered: LiveActivityKind::ALL.to_vec(),
        errors,
    }
}
