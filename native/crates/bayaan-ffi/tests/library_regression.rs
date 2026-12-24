// @ai-generated
//! Regression tests for the language of audio notices, and for Continue Listening cards that the
//! user dismisses while their track is still loaded.

#![deny(clippy::unwrap_used)]

use std::fs;
use std::path::PathBuf;
use std::sync::{Arc, Barrier, Mutex};
use std::thread;

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, BayaanEngineObserver, FfiAudioNotice, FfiAudioNoticeKind,
    FfiEngineEvent, FfiListeningHistoryEntry, FfiMushafPlaybackRequest, FfiTimingNumberingMode,
    FfiUnifiedAudioTransition, FfiUserDataDomain,
};
use bayaan_models::{AudioSourceKind, AudioTrack, LanguageCode, PlayerCommand, RewayahId};

const DISMISSED_KEY: &str = "player.recently_played_dismissed_key";

/// Records the notices and the changed data domains that reach the app.
#[derive(Default)]
struct Recorder {
    notices: Mutex<Vec<FfiAudioNotice>>,
    domains: Mutex<Vec<FfiUserDataDomain>>,
}

struct RecorderObserver(Arc<Recorder>);

impl BayaanEngineObserver for RecorderObserver {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        match event {
            FfiEngineEvent::AudioTransition { transition } => self
                .0
                .notices
                .lock()
                .expect("notices")
                .extend(transition.notices),
            FfiEngineEvent::UserDataChanged { domains } => {
                self.0.domains.lock().expect("domains").extend(domains);
            }
            _ => {}
        }
    }
}

fn engine() -> Arc<BayaanEngine> {
    BayaanEngine::in_memory().expect("in-memory engine")
}

fn observe(engine: &BayaanEngine) -> Arc<Recorder> {
    let recorder = Arc::new(Recorder::default());
    engine
        .set_observer(Box::new(RecorderObserver(Arc::clone(&recorder))))
        .expect("set observer");
    recorder
}

fn track(id: &str, reciter_id: &str, rewayah_id: &str, surah: u16) -> AudioTrack {
    AudioTrack {
        id: id.to_owned(),
        source: AudioSourceKind::Main,
        title: format!("Surah {surah}"),
        subtitle: String::new(),
        artist: "Reciter".to_owned(),
        url: format!("https://cdn.thebayaan.com/audio/{surah:03}.mp3"),
        local_path: None,
        artwork_url: None,
        duration_ms: Some(90_000),
        surah: Some(surah),
        ayah: None,
        reciter_id: Some(reciter_id.to_owned()),
        rewayah_id: Some(rewayah_id.to_owned()),
    }
}

fn load_main(engine: &BayaanEngine, tracks: Vec<AudioTrack>) {
    engine
        .audio_unified_load_queue(AudioSourceKind::Main, tracks, 0, true)
        .expect("load main queue");
}

fn mushaf_request(
    reciter_id: &str,
    rewayah_name: &str,
    surah: u16,
    start_ayah: u16,
) -> FfiMushafPlaybackRequest {
    FfiMushafPlaybackRequest {
        rewayat_id: "mushaf-set".to_owned(),
        reciter_name: "Reciter".to_owned(),
        server_url: "https://cdn.thebayaan.com/audio/mushaf-set".to_owned(),
        surah,
        start_ayah,
        range_start_surah: None,
        range_start_ayah: None,
        range_end_surah: None,
        range_end_ayah: None,
        verse_repeat: 1,
        range_repeat: 1,
        rate: 1.0,
        reciter_rewayah_name: Some(rewayah_name.to_owned()),
        mushaf_rewayah: Some(RewayahId::Hafs),
        reciter_id: Some(reciter_id.to_owned()),
        // @ai-start
        start_unit: None,
        range_start_unit: None,
        range_end_unit: None,
        // @ai-end
    }
}

/// Timings with more entries than Al-Mulk has verses in any count, so the surah plays untracked.
fn untrackable_mulk_timings() -> String {
    let entries: Vec<String> = (1..=40u64)
        .map(|ayah| {
            format!(
                r#"{{"surah_number":67,"ayah_number":{ayah},"timestamp_from":{},"timestamp_to":{},"duration":4000}}"#,
                (ayah - 1) * 4_000,
                ayah * 4_000
            )
        })
        .collect();
    format!("[{}]", entries.join(","))
}

fn only_notice(transition: &FfiUnifiedAudioTransition) -> (FfiAudioNoticeKind, &str, Option<&str>) {
    assert_eq!(transition.notices.len(), 1, "{:?}", transition.notices);
    let notice = &transition.notices[0];
    (notice.kind, &notice.title, notice.message.as_deref())
}

/// A row as iOS saves it: its own id form, and `increment_plays` only for a play the user starts.
fn ios_row(id: &str, reciter_id: &str, surah: u16, position_ms: u64) -> FfiListeningHistoryEntry {
    FfiListeningHistoryEntry {
        id: id.to_owned(),
        reciter_id: reciter_id.to_owned(),
        rewayat_id: Some("hafs".to_owned()),
        surah_number: Some(surah),
        position_ms,
        duration_ms: 90_000,
        is_user_upload: false,
        user_recitation_id: None,
        title_override: None,
        artist_override: None,
        play_count: 1,
        updated_at_ms: 1_000,
    }
}

/// The position save that Android makes every 10 seconds and on each pause.
fn report(engine: &BayaanEngine, reciter_id: &str, surah: u16) {
    engine
        .update_listening_position(
            reciter_id.to_owned(),
            Some("hafs".to_owned()),
            surah,
            30_000,
            90_000,
            2_000,
        )
        .expect("report position");
}

/// A play the user starts, under the id that `report` updates.
fn play(engine: &BayaanEngine, reciter_id: &str, surah: u16) {
    engine
        .record_listening_history(
            ios_row(&format!("{reciter_id}:hafs:{surah}"), reciter_id, surah, 0),
            true,
        )
        .expect("record play");
}

fn cards(engine: &BayaanEngine) -> Vec<String> {
    let mut ids: Vec<String> = engine
        .list_listening_history(50)
        .expect("list history")
        .into_iter()
        .map(|entry| entry.id)
        .collect();
    ids.sort();
    ids
}

// ── Audio and rewayah notices in the app language ───────────────────────────

#[test]
fn rewayah_notices_follow_the_app_language() {
    let engine = engine();
    engine.set_language(LanguageCode::Ar);
    let recorder = observe(&engine);
    load_main(
        &engine,
        vec![
            track("t1", "rec-1", "hafs", 1),
            track("t2", "rec-1", "warsh", 2),
            // Hisham has no text data, so the mushaf shows Hafs.
            track("t3", "rec-1", "hisham", 3),
        ],
    );

    let warsh = engine
        .audio_queue_jump_to(AudioSourceKind::Main, 1, true)
        .expect("jump to warsh");
    assert_eq!(
        only_notice(&warsh),
        (
            FfiAudioNoticeKind::PlayingRewayahSwitch,
            "الرواية الحالية",
            Some("ورش")
        )
    );

    let hisham = engine
        .audio_unified_dispatch(PlayerCommand::SkipNext)
        .expect("skip to hisham");
    assert_eq!(
        only_notice(&hisham),
        (
            FfiAudioNoticeKind::PlayingRewayahFallbackToHafs,
            "العرض برواية حفص",
            None
        )
    );

    let saved = engine
        .audio_report_saved_rewayah_fallback(RewayahId::Warsh)
        .expect("saved rewayah fallback");
    assert_eq!(
        only_notice(&saved),
        (
            FfiAudioNoticeKind::SavedRewayahFallback,
            "تعذّر تحميل رواية ورش",
            Some("تُعرض رواية حفص بدلًا منها.")
        )
    );

    // The observer gets the same text as the caller.
    let observed = recorder.notices.lock().expect("notices").clone();
    let returned: Vec<FfiAudioNotice> = [warsh, hisham, saved]
        .into_iter()
        .flat_map(|transition| transition.notices)
        .collect();
    assert_eq!(observed, returned);
}

#[test]
fn playback_failure_notices_follow_the_app_language() {
    let engine = engine();
    engine.set_language(LanguageCode::Ar);
    let recorder = observe(&engine);
    let failure = (
        FfiAudioNoticeKind::PlaybackFailure,
        "تعذّر تشغيل هذه التلاوة",
        Some("يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."),
    );
    load_main(&engine, vec![track("t1", "rec-1", "hafs", 1)]);

    let main = engine
        .audio_unified_on_load_failed(AudioSourceKind::Main, "offline".to_owned())
        .expect("main load failed");
    assert_eq!(only_notice(&main), failure);

    let mushaf = engine
        .mushaf_player_on_load_failed("offline".to_owned())
        .expect("mushaf load failed");
    // The reader names the exact reason itself.
    assert!(mushaf.notices.is_empty());

    // The older entry point returns no notices, but its event carries them. The track is loaded
    // again first: a player that was not asked to play fails silently.
    load_main(&engine, vec![track("t1", "rec-1", "hafs", 1)]);
    engine
        .audio_on_load_failed(AudioSourceKind::Main, "offline".to_owned())
        .expect("legacy load failed");
    let observed = recorder.notices.lock().expect("notices").clone();
    assert_eq!(observed.len(), 2);
    for notice in &observed {
        assert_eq!(
            (
                notice.kind,
                notice.title.as_str(),
                notice.message.as_deref()
            ),
            failure
        );
    }
}

#[test]
fn untracked_surah_notices_name_the_surah_in_the_app_language() {
    let engine = engine();
    let start = |start_ayah: u16| {
        engine
            .mushaf_player_start(mushaf_request("rec-1", "Warsh", 67, start_ayah))
            .expect("start mushaf");
        let transition = engine
            .mushaf_player_provide_timestamps_json(
                "mushaf-set".to_owned(),
                67,
                untrackable_mulk_timings(),
            )
            .expect("provide timings");
        assert_eq!(
            transition.mushaf_state.numbering_mode,
            FfiTimingNumberingMode::Disabled
        );
        transition
    };

    engine.set_language(LanguageCode::Ar);
    assert_eq!(
        only_notice(&start(1)),
        (
            FfiAudioNoticeKind::MushafUntrackedSurah,
            "تتبّع الآيات غير متاح",
            Some("تُشغّل الملك دون تمييز الآيات لهذا القارئ.")
        )
    );
    // A later start verse is skipped, because the surah plays from its beginning.
    assert_eq!(
        only_notice(&start(5)),
        (
            FfiAudioNoticeKind::MushafUntrackedSurah,
            "تتبّع الآيات غير متاح",
            Some("تُشغّل الملك من البداية دون تتبّع الآيات لهذا القارئ.")
        )
    );

    engine.set_language(LanguageCode::En);
    assert_eq!(
        only_notice(&start(1)),
        (
            FfiAudioNoticeKind::MushafUntrackedSurah,
            "Verse tracking unavailable",
            Some("Al-Mulk plays without verse highlighting for this reciter.")
        )
    );
    assert_eq!(
        only_notice(&start(5)),
        (
            FfiAudioNoticeKind::MushafUntrackedSurah,
            "Verse tracking unavailable",
            Some("Al-Mulk plays from the beginning without verse tracking for this reciter.")
        )
    );
}

#[test]
fn english_notices_use_the_same_labels_as_the_react_native_app() {
    let engine = engine();
    load_main(
        &engine,
        vec![
            track("t1", "rec-1", "hafs", 1),
            track("t2", "rec-1", "al-duri-abi-amr", 2),
        ],
    );
    let duri = engine
        .audio_queue_jump_to(AudioSourceKind::Main, 1, true)
        .expect("jump to al-duri");
    // Two rewayat are called Al-Duri, so the label names the reader too.
    assert_eq!(
        only_notice(&duri),
        (
            FfiAudioNoticeKind::PlayingRewayahSwitch,
            "Now reading",
            Some("Al-Duri (Abu Amr)")
        )
    );
    let failed = engine
        .audio_unified_on_load_failed(AudioSourceKind::Main, "offline".to_owned())
        .expect("load failed");
    assert_eq!(
        only_notice(&failed),
        (
            FfiAudioNoticeKind::PlaybackFailure,
            "Couldn't play this recitation",
            Some("Check your internet connection and try again.")
        )
    );
}

// ── Continue Listening cards dismissed while their track is loaded ──────────

#[test]
fn a_cleared_card_stays_cleared_while_its_track_is_loaded() {
    let engine = engine();
    load_main(
        &engine,
        vec![
            track("t18", "rec-1", "hafs", 18),
            track("t19", "rec-1", "hafs", 19),
        ],
    );
    play(&engine, "rec-1", 18);
    report(&engine, "rec-1", 18);
    let recorder = observe(&engine);

    assert_eq!(engine.clear_listening_history().expect("clear"), 1);
    report(&engine, "rec-1", 18);
    engine
        .record_listening_history(ios_row("rec-1-hafs-18", "rec-1", 18, 40_000), false)
        .expect("ios report");
    assert_eq!(cards(&engine), Vec::<String>::new());
    // Only the clear changed the list.
    assert_eq!(
        *recorder.domains.lock().expect("domains"),
        [FfiUserDataDomain::RecentlyPlayed]
    );

    // The queue moves on: the next surah gets its card.
    report(&engine, "rec-1", 19);
    assert_eq!(cards(&engine), ["rec-1:hafs:19"]);

    // Once another track has played, the first one gets a card again.
    report(&engine, "rec-1", 18);
    assert_eq!(cards(&engine), ["rec-1:hafs:18", "rec-1:hafs:19"]);
}

#[test]
fn a_new_play_brings_a_dismissed_card_back() {
    let engine = engine();
    load_main(&engine, vec![track("t18", "rec-1", "hafs", 18)]);
    play(&engine, "rec-1", 18);
    engine.clear_listening_history().expect("clear");
    report(&engine, "rec-1", 18);
    assert_eq!(cards(&engine), Vec::<String>::new());

    play(&engine, "rec-1", 18);
    report(&engine, "rec-1", 18);
    let history = engine.list_listening_history(10).expect("history");
    assert_eq!(history.len(), 1);
    assert_eq!(history[0].id, "rec-1:hafs:18");
    assert_eq!(history[0].position_ms, 30_000);
}

#[test]
fn a_removed_card_stays_removed_while_its_track_is_loaded() {
    let engine = engine();
    load_main(&engine, vec![track("t18", "rec-1", "hafs", 18)]);
    play(&engine, "rec-2", 67);
    play(&engine, "rec-1", 18);

    assert!(
        engine
            .remove_listening_history_entry("rec-1:hafs:18".to_owned())
            .expect("remove")
    );
    report(&engine, "rec-1", 18);
    assert_eq!(cards(&engine), ["rec-2:hafs:67"]);
}

#[test]
fn removing_another_card_does_not_hold_back_the_loaded_track() {
    let engine = engine();
    // Nothing has reported this track yet.
    load_main(&engine, vec![track("t18", "rec-1", "hafs", 18)]);
    play(&engine, "rec-2", 67);

    assert!(
        engine
            .remove_listening_history_entry("rec-2:hafs:67".to_owned())
            .expect("remove")
    );
    assert!(
        !engine
            .remove_listening_history_entry("no-such-row".to_owned())
            .expect("remove a missing row")
    );
    report(&engine, "rec-1", 18);
    assert_eq!(cards(&engine), ["rec-1:hafs:18"]);
}

#[test]
fn clearing_with_nothing_loaded_holds_no_track_back() {
    let engine = engine();
    engine
        .set_preference(DISMISSED_KEY.to_owned(), r#""rec-1:18""#.to_owned(), 1)
        .expect("earlier dismissal");
    play(&engine, "rec-2", 67);
    engine.clear_listening_history().expect("clear");
    report(&engine, "rec-1", 18);
    assert_eq!(cards(&engine), ["rec-1:hafs:18"]);
}

#[test]
fn removing_a_card_removes_every_copy_of_it() {
    let engine = engine();
    load_main(&engine, vec![track("t18", "rec-1", "hafs", 18)]);
    // A card imported from the React Native app, and the id that iOS gives the same recitation.
    play(&engine, "rec-1", 18);
    engine
        .record_listening_history(ios_row("rec-1-hafs-18", "rec-1", 18, 1_000), true)
        .expect("ios play");
    assert_eq!(cards(&engine), ["rec-1-hafs-18"]);

    engine
        .remove_listening_history_entry("rec-1-hafs-18".to_owned())
        .expect("remove");
    engine
        .record_listening_history(ios_row("rec-1-hafs-18", "rec-1", 18, 40_000), false)
        .expect("ios report");
    assert_eq!(cards(&engine), Vec::<String>::new());
}

#[test]
fn an_upload_card_stays_dismissed_while_the_upload_is_loaded() {
    // iOS and Android use `upload-`; some Android screens still use `upload:`.
    for track_id in ["upload-u1", "upload:u1"] {
        let engine = engine();
        load_main(&engine, vec![track(track_id, "rec-1", "hafs", 18)]);
        let upload = |position_ms| FfiListeningHistoryEntry {
            is_user_upload: true,
            user_recitation_id: Some("u1".to_owned()),
            ..ios_row("upload-u1", "rec-1", 18, position_ms)
        };
        engine
            .record_listening_history(upload(0), true)
            .expect("play upload");

        engine
            .remove_listening_history_entry("upload-u1".to_owned())
            .expect("remove");
        engine
            .record_listening_history(upload(5_000), false)
            .expect("ios report");
        assert_eq!(cards(&engine), Vec::<String>::new(), "{track_id}");

        // Android reports an upload under the reciter and surah it is tagged with.
        engine.clear_listening_history().expect("clear");
        report(&engine, "rec-1", 18);
        assert_eq!(cards(&engine), Vec::<String>::new(), "{track_id}");
    }
}

#[test]
fn clearing_during_mushaf_playback_holds_back_both_loaded_tracks() {
    fn verse_by_verse(engine: &BayaanEngine) {
        engine
            .mushaf_player_start(mushaf_request("rec-7", "Hafs", 2, 1))
            .expect("start mushaf");
    }
    // Android also plays from the mushaf as a queue of one surah.
    fn as_a_queue(engine: &BayaanEngine) {
        let surah = AudioTrack {
            source: AudioSourceKind::Mushaf,
            ..track("m2", "rec-7", "hafs", 2)
        };
        engine
            .audio_unified_load_queue(AudioSourceKind::Mushaf, vec![surah], 0, true)
            .expect("load mushaf queue");
    }
    for start_mushaf in [verse_by_verse, as_a_queue] {
        let engine = engine();
        load_main(&engine, vec![track("t18", "rec-1", "hafs", 18)]);
        play(&engine, "rec-1", 18);
        start_mushaf(&engine);
        play(&engine, "rec-7", 2);

        engine.clear_listening_history().expect("clear");
        // Android saves the position of the mushaf surah, and of the paused main track after it.
        report(&engine, "rec-7", 2);
        report(&engine, "rec-1", 18);
        assert_eq!(cards(&engine), Vec::<String>::new());
    }
}

#[test]
fn a_dismissal_survives_a_relaunch() {
    struct TempDir(PathBuf);
    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }
    let dir = TempDir(
        std::env::temp_dir().join(format!("bayaan_library_regression_{}", std::process::id())),
    );
    fs::create_dir_all(&dir.0).expect("create temp dir");
    let launch = || {
        let engine = BayaanEngine::new(BayaanEngineConfig {
            user_db_path: Some(dir.0.join("user.db").to_string_lossy().into_owned()),
            ..BayaanEngineConfig::default()
        })
        .expect("engine");
        // iOS restores the paused queue on each launch.
        load_main(&engine, vec![track("t18", "rec-1", "hafs", 18)]);
        engine
    };

    let first = launch();
    play(&first, "rec-1", 18);
    first.clear_listening_history().expect("clear");
    drop(first);

    let second = launch();
    report(&second, "rec-1", 18);
    assert_eq!(cards(&second), Vec::<String>::new());
}

#[test]
fn a_dismissal_imported_from_the_react_native_app_is_kept() {
    let engine = engine();
    // The form in which the import stores `recentlyPlayedStore.dismissedKey`.
    engine
        .set_preference(DISMISSED_KEY.to_owned(), r#""rec-1:18""#.to_owned(), 1)
        .expect("imported dismissal");
    load_main(&engine, vec![track("t18", "rec-1", "hafs", 18)]);

    report(&engine, "rec-1", 18);
    assert_eq!(cards(&engine), Vec::<String>::new());

    report(&engine, "rec-1", 19);
    report(&engine, "rec-1", 18);
    assert_eq!(cards(&engine), ["rec-1:hafs:18", "rec-1:hafs:19"]);
}

#[test]
fn a_position_save_during_a_clear_does_not_bring_the_card_back() {
    const REPORTERS: usize = 8;
    let engine = engine();
    load_main(&engine, vec![track("t18", "rec-1", "hafs", 18)]);
    for round in 0..50 {
        play(&engine, "rec-1", 18);
        let start = Barrier::new(REPORTERS + 1);
        thread::scope(|scope| {
            for _ in 0..REPORTERS {
                scope.spawn(|| {
                    start.wait();
                    for _ in 0..5 {
                        report(&engine, "rec-1", 18);
                    }
                });
            }
            start.wait();
            engine.clear_listening_history().expect("clear");
        });
        assert_eq!(cards(&engine), Vec::<String>::new(), "round {round}");
    }
}
