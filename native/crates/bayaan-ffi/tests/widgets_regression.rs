// @ai-generated
//! Regression tests for the widget and car snapshots `BayaanEngine` builds. The React Native app
//! (`services/widgets` and `services/car`) is the reference for every expected value.

#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

use std::collections::BTreeSet;
use std::error::Error;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiAdhkarItemSpec, FfiAppSettingsPatch, FfiAudioChannel,
    FfiCarArtwork, FfiCarIconName, FfiCarSnapshot, FfiCompleteWidgetBundle, FfiCustomReciter,
    FfiIosMigrationPaths, FfiListeningHistoryEntry, FfiLocalTimeContext, FfiMushafPlaybackRequest,
    FfiMushafSessionState, FfiPinnedReciterWidgetState, FfiReadingProgress, FfiUserUpload,
    FfiUserUploadType, FfiWidgetLastRead,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, LocalTimeContext, MushafScript, PlaybackStatus, PlayerCommand,
    RewayahId, VerseKey,
};
use rusqlite::Connection;

type TestResult = Result<(), Box<dyn Error>>;

/// Mishary Alafasi, `BUILT_IN_DEFAULT_RECITER_ID` in `store/reciterStore.ts`.
const MISHARY_ID: &str = "b3bca7d8-b004-4511-b46e-f3527f6b1f67";

struct TempDir {
    path: PathBuf,
}

impl TempDir {
    fn new(tag: &str) -> Result<Self, Box<dyn Error>> {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_nanos());
        let path = std::env::temp_dir().join(format!(
            "bayaan_ffi_widgets_{tag}_{}_{nanos}",
            std::process::id()
        ));
        std::fs::create_dir_all(&path)?;
        Ok(Self { path })
    }

    fn join(&self, relative: &str) -> PathBuf {
        self.path.join(relative)
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.path);
    }
}

fn local_time(ymd: &str) -> FfiLocalTimeContext {
    FfiLocalTimeContext {
        now_unix_ms: 1_797_426_000_000,
        local_ymd: ymd.to_owned(),
        local_hour: 14,
        local_weekday: 6,
        tz_offset_minutes: 0,
    }
}

fn widget_bundle(engine: &BayaanEngine) -> Result<FfiCompleteWidgetBundle, Box<dyn Error>> {
    engine
        .build_widget_snapshot(local_time("2026-12-11"))?
        .bundle
        .ok_or_else(|| "expected a widget bundle".into())
}

fn track(id: &str, source: AudioSourceKind, title: &str, surah: Option<u16>) -> AudioTrack {
    AudioTrack {
        id: id.to_owned(),
        source,
        title: title.to_owned(),
        subtitle: String::new(),
        artist: "Mishary Alafasi".to_owned(),
        artwork_url: None,
        url: format!("https://cdn.example/{id}.mp3"),
        local_path: None,
        duration_ms: None,
        surah,
        ayah: None,
        reciter_id: Some(MISHARY_ID.to_owned()),
        rewayah_id: Some("mishary-hafs".to_owned()),
    }
}

// ── Now playing: always the main player (`collectSnapshotInput.ts`) ─────────

/// Plays Ya-Sin, the second of three surahs, at 1.25x up to 2:05 of 20:00.
fn play_main_queue(engine: &BayaanEngine) -> TestResult {
    let _ = engine.audio_load_queue(
        AudioSourceKind::Main,
        vec![
            track("s18", AudioSourceKind::Main, "Al-Kahf", Some(18)),
            track("s36", AudioSourceKind::Main, "Ya-Sin", Some(36)),
            track("s67", AudioSourceKind::Main, "Al-Mulk", Some(67)),
        ],
        1,
        true,
    )?;
    let _ = engine.audio_on_track_ready(AudioSourceKind::Main, 1_200_000)?;
    let _ = engine.audio_dispatch(PlayerCommand::SetRate { rate: 1.25 })?;
    let _ = engine.audio_sync_position_ms(AudioSourceKind::Main, 125_000)?;
    Ok(())
}

fn assert_now_playing_is_ya_sin(engine: &BayaanEngine, playing: bool, when: &str) -> TestResult {
    let bundle = widget_bundle(engine)?;
    let np = bundle
        .snapshot
        .now_playing
        .as_ref()
        .ok_or_else(|| format!("{when}: expected a now-playing track"))?;
    assert_eq!(np.track.surah_id, 36, "{when}: track");
    assert_eq!(np.is_playing, playing, "{when}: is_playing");
    assert!((np.position_sec - 125.0).abs() < 1e-9, "{when}: position");
    assert!((np.duration_sec - 1_200.0).abs() < 1e-9, "{when}: duration");
    assert!((np.rate - 1.25).abs() < 1e-6, "{when}: rate");
    let up_next: Vec<u16> = bundle.snapshot.up_next.iter().map(|t| t.surah_id).collect();
    assert_eq!(up_next, [67], "{when}: up next");

    assert_eq!(
        bundle.controls.playback_control.is_playing, playing,
        "{when}: Control Center toggle"
    );
    let activity = bundle
        .live_activities
        .now_playing
        .as_ref()
        .ok_or_else(|| format!("{when}: expected a now-playing activity"))?;
    assert_eq!(activity.surah_id, 36, "{when}: Live Activity track");
    assert_eq!(activity.is_playing, playing, "{when}: Live Activity state");
    Ok(())
}

#[test]
fn now_playing_stays_on_the_paused_main_track_while_the_mushaf_plays() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    play_main_queue(&engine)?;
    assert_now_playing_is_ya_sin(&engine, true, "main queue playing")?;

    let _ = engine.mushaf_player_start(FfiMushafPlaybackRequest {
        rewayat_id: "hafs-1".to_owned(),
        reciter_name: "Mahmoud Khalil Al-Hussary".to_owned(),
        server_url: "https://cdn.example/hafs-1".to_owned(),
        surah: 112,
        start_ayah: 1,
        range_start_surah: None,
        range_start_ayah: None,
        range_end_surah: None,
        range_end_ayah: None,
        verse_repeat: 1,
        range_repeat: 1,
        rate: 1.0,
        reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
        mushaf_rewayah: Some(RewayahId::Hafs),
        reciter_id: None,
        // @ai-start
        start_unit: None,
        range_start_unit: None,
        range_end_unit: None,
        // @ai-end
    })?;
    let timings: Vec<String> = (1..=4u64)
        .map(|ayah| {
            format!(
                r#"{{"surah_number":112,"ayah_number":{ayah},"timestamp_from":{},"timestamp_to":{},"duration":4000}}"#,
                (ayah - 1) * 4_000,
                ayah * 4_000
            )
        })
        .collect();
    let _ = engine.mushaf_player_provide_timestamps_json(
        "hafs-1".to_owned(),
        112,
        format!("[{}]", timings.join(",")),
    )?;
    let mushaf = engine.mushaf_player_tick(9_000)?;
    assert_eq!(mushaf.active_channel, FfiAudioChannel::Mushaf);
    assert_eq!(mushaf.playback_state.status, PlaybackStatus::Playing);

    assert_now_playing_is_ya_sin(&engine, false, "Mushaf playing")
}

#[test]
fn now_playing_stays_on_the_paused_main_track_while_adhkar_plays() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    play_main_queue(&engine)?;

    let items = (1..=5)
        .map(|n| FfiAdhkarItemSpec {
            track: track(
                &format!("adhkar:{n}"),
                AudioSourceKind::Adhkar,
                "Morning Adhkar",
                None,
            ),
            repeat_count: 1,
        })
        .collect();
    let _ = engine.audio_start_adhkar_session(
        "morning-adhkar".to_owned(),
        "Morning Adhkar".to_owned(),
        items,
        4,
        true,
    )?;
    let _ = engine.audio_on_track_ready(AudioSourceKind::Adhkar, 15_000)?;

    assert_now_playing_is_ya_sin(&engine, false, "adhkar playing")?;
    assert!(
        widget_bundle(&engine)?
            .snapshot
            .adhkar
            .is_some_and(|a| a.is_playing)
    );
    Ok(())
}

#[test]
fn a_dhikr_is_never_the_now_playing_track() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    let _ = engine.audio_start_adhkar_session(
        "morning-adhkar".to_owned(),
        "Morning Adhkar".to_owned(),
        vec![FfiAdhkarItemSpec {
            track: track("adhkar:75", AudioSourceKind::Adhkar, "Morning Adhkar", None),
            repeat_count: 1,
        }],
        0,
        true,
    )?;
    // Reciting pauses the dhikr, which stays loaded once the microphone closes.
    let _ = engine.set_mic_active(true)?;
    let _ = engine.set_mic_active(false)?;

    let bundle = widget_bundle(&engine)?;
    assert!(bundle.snapshot.now_playing.is_none());
    assert!(bundle.live_activities.now_playing.is_none());
    Ok(())
}

#[test]
fn an_upload_tagged_with_a_surah_stays_an_upload_in_the_widget_queue() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    let _ = engine.audio_load_queue(
        AudioSourceKind::Main,
        vec![
            track("upload-6f1c", AudioSourceKind::Main, "Dad's Kahf", Some(18)),
            track(
                "upload:7a2d",
                AudioSourceKind::Main,
                "Grandpa's Mulk",
                Some(67),
            ),
            track("s36", AudioSourceKind::Main, "Ya-Sin", Some(36)),
        ],
        0,
        true,
    )?;

    let snapshot = widget_bundle(&engine)?.snapshot;
    let now = snapshot.now_playing.ok_or("expected a now-playing track")?;
    assert!(now.track.is_user_upload);
    assert_eq!(now.track.surah_name, "Dad's Kahf");
    let up_next: Vec<(&str, bool)> = snapshot
        .up_next
        .iter()
        .map(|t| (t.surah_name.as_str(), t.is_user_upload))
        .collect();
    assert_eq!(up_next, [("Grandpa's Mulk", true), ("Ya-Sin", false)]);
    Ok(())
}

// ── Adhkar Live Activity (`planAdhkarActivity.ts`) ──────────────────────────

#[test]
fn the_adhkar_live_activity_previews_the_dhikr_text() -> TestResult {
    let dhikr = "أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ وَالْحَمْدُ لِلَّهِ لَا إِلَهَ إِلَّا اللَّهُ";
    let preview: String = dhikr.chars().take(60).collect();
    assert_ne!(preview, dhikr);

    // Both apps' readers put the list name in the title and the dhikr in the subtitle. The Android
    // widget command puts them the other way round.
    for (title, subtitle) in [("Morning Adhkar", dhikr), (dhikr, "Morning Adhkar")] {
        let engine = BayaanEngine::in_memory()?;
        let mut item = track("adhkar:77", AudioSourceKind::Adhkar, title, None);
        item.subtitle = subtitle.to_owned();
        let _ = engine.audio_start_adhkar_session(
            "morning-adhkar".to_owned(),
            "Morning Adhkar".to_owned(),
            vec![FfiAdhkarItemSpec {
                track: item,
                repeat_count: 1,
            }],
            0,
            true,
        )?;

        let bundle = widget_bundle(&engine)?;
        let activity = bundle
            .live_activities
            .adhkar_session
            .ok_or("expected an adhkar activity")?;
        assert_eq!(activity.list_title, "Morning Adhkar");
        assert_eq!(activity.preview, preview);
        assert_eq!((activity.position, activity.total), (1, 1));
        let playback = bundle.snapshot.adhkar.ok_or("expected adhkar playback")?;
        assert_eq!(playback.dhikr_id, "77");
    }
    Ok(())
}

// ── Continue Reading (`collectSnapshotInput.ts`) ────────────────────────────

fn save_session(
    engine: &BayaanEngine,
    rewayah: RewayahId,
    page: u16,
    last_verse_key: Option<VerseKey>,
) -> TestResult {
    engine.save_mushaf_session_state(FfiMushafSessionState {
        script: MushafScript::Madani1421,
        rewayah,
        page,
        view_mode: "mushaf".to_owned(),
        last_verse_key,
        updated_at_ms: 1_797_426_000_000,
    })?;
    Ok(())
}

fn last_read(engine: &BayaanEngine) -> Result<FfiWidgetLastRead, Box<dyn Error>> {
    widget_bundle(engine)?
        .snapshot
        .last_read
        .ok_or_else(|| "expected a last-read page".into())
}

/// Writes a Mushaf assets folder with one line per verse: `(page, id, surah, ayah, word, text)`.
fn write_mushaf(
    dir: &Path,
    words_db: &str,
    words: &[(u16, u32, u16, u16, u16, &str)],
) -> TestResult {
    let digital_khatt = dir.join("digitalkhatt");
    std::fs::create_dir_all(&digital_khatt)?;

    let layout = Connection::open(digital_khatt.join("digital-khatt-15-lines.db"))?;
    layout.execute_batch(
        "CREATE TABLE pages (page_number INTEGER, line_number INTEGER, line_type TEXT,
            is_centered INTEGER, first_word_id INTEGER, last_word_id INTEGER, surah_number INTEGER)",
    )?;
    let text = Connection::open(digital_khatt.join(words_db))?;
    text.execute_batch(
        "CREATE TABLE words (id INTEGER PRIMARY KEY, location TEXT, surah INTEGER,
            ayah INTEGER, word INTEGER, text TEXT)",
    )?;

    let mut line = 0;
    for verse in words.chunk_by(|a, b| (a.0, a.2, a.3) == (b.0, b.2, b.3)) {
        line += 1;
        let (Some(first), Some(last)) = (verse.first(), verse.last()) else {
            continue;
        };
        layout.execute(
            "INSERT INTO pages VALUES (?1, ?2, 'ayah', 0, ?3, ?4, '')",
            (first.0, line, first.1, last.1),
        )?;
    }
    for &(_, id, surah, ayah, word, word_text) in words {
        text.execute(
            "INSERT INTO words VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            (
                id,
                format!("{surah}:{ayah}:{word}"),
                surah,
                ayah,
                word,
                word_text,
            ),
        )?;
    }
    Ok(())
}

fn engine_with_mushaf(mushaf_dir: &Path) -> Result<Arc<BayaanEngine>, Box<dyn Error>> {
    Ok(BayaanEngine::new(BayaanEngineConfig {
        mushaf_dir: Some(mushaf_dir.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    })?)
}

#[test]
fn continue_reading_follows_the_reader_after_an_upgrade_from_rn() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    // The row the RN migration inserts. iOS never updates it.
    engine.save_reading_progress(FfiReadingProgress {
        id: "default".to_owned(),
        last_page: 50,
        last_verse_key: None,
        rewayah: RewayahId::Hafs,
        scroll_offset: 0.0,
        pages_read: vec![50],
        khatm_count: 0,
        updated_at_ms: 1_797_000_000_000,
    })?;
    let migrated = last_read(&engine)?;
    assert_eq!((migrated.page, migrated.surah_id), (50, 3));

    save_session(&engine, RewayahId::Hafs, 293, None)?;
    let current = last_read(&engine)?;
    assert_eq!(
        (current.page, current.surah_id, current.juz),
        (293, 18, 15),
        "the widget must show the page the reader is on"
    );
    Ok(())
}

#[test]
fn continue_reading_names_the_last_surah_that_starts_on_the_page() -> TestResult {
    let dir = TempDir::new("page_surah")?;
    // Page 440 ends Fatir and starts Ya-Sin. Page 604 holds three surahs.
    write_mushaf(
        &dir.path,
        "digital-khatt-v2.db",
        &[
            (440, 1, 35, 45, 1, "وَلَوْ"),
            (440, 2, 35, 45, 2, "۝٤٥"),
            (440, 3, 36, 1, 1, "يسٓ"),
            (440, 4, 36, 1, 2, "۝١"),
            (604, 5, 112, 1, 1, "قُلْ"),
            (604, 6, 113, 1, 1, "قُلْ"),
            (604, 7, 114, 1, 1, "قُلْ"),
        ],
    )?;
    let engine = engine_with_mushaf(&dir.path)?;

    save_session(&engine, RewayahId::Hafs, 440, None)?;
    let page_440 = last_read(&engine)?;
    assert!(
        page_440.opening_text.starts_with("وَلَوْ"),
        "the page opens in Fatir"
    );
    assert_eq!(
        (page_440.surah_id, page_440.surah_name.as_str()),
        (36, "Ya-Sin")
    );
    save_session(&engine, RewayahId::Hafs, 604, None)?;
    assert_eq!(last_read(&engine)?.surah_id, 114);

    // The surah the reader's header named wins over the page.
    save_session(&engine, RewayahId::Hafs, 604, Some(VerseKey::new(112, 1)?))?;
    assert_eq!(last_read(&engine)?.surah_id, 112);
    Ok(())
}

#[test]
fn the_opening_text_is_the_first_six_tokens_of_the_first_verse() -> TestResult {
    let warsh = TempDir::new("warsh_opening")?;
    // In Warsh, 89:23 ends inside the Hafs verse, so one slot holds a word and the verse marker.
    write_mushaf(
        &warsh.path,
        "dk_words_warsh.db",
        &[
            (594, 1, 89, 23, 1, "وَجِىٓءَ"),
            (594, 2, 89, 23, 2, "يَو۟مَئِذِۭ"),
            (594, 3, 89, 23, 3, "بِجَهَنَّمَ ۝٢٥"),
            (594, 4, 89, 23, 4, "يَو۟مَئِذࣲ"),
            (594, 5, 89, 23, 5, "يَتَذَكَّرُ"),
            (594, 6, 89, 23, 6, "اُ۬لِانسَٰنُ"),
        ],
    )?;
    let engine = engine_with_mushaf(&warsh.path)?;
    let _ = engine.update_app_settings(FfiAppSettingsPatch {
        mushaf_script: Some(MushafScript::Madani1421),
        rewayah: Some(RewayahId::Warsh),
        ..FfiAppSettingsPatch::default()
    })?;
    save_session(&engine, RewayahId::Warsh, 594, None)?;
    assert_eq!(
        last_read(&engine)?.opening_text,
        "وَجِىٓءَ يَو۟مَئِذِۭ بِجَهَنَّمَ ۝٢٥ يَو۟مَئِذࣲ يَتَذَكَّرُ"
    );

    // A short verse ends the line. The next verse is never run into it.
    let hafs = TempDir::new("hafs_opening")?;
    write_mushaf(
        &hafs.path,
        "digital-khatt-v2.db",
        &[
            (604, 1, 112, 1, 1, "قُلْ"),
            (604, 2, 112, 1, 2, "هُوَ"),
            (604, 3, 112, 1, 3, "ٱللَّهُ"),
            (604, 4, 112, 1, 4, "أَحَدٌ"),
            (604, 5, 112, 1, 5, "۝١"),
            (604, 6, 112, 2, 1, "ٱللَّهُ"),
            (604, 7, 112, 2, 2, "ٱلصَّمَدُ"),
        ],
    )?;
    let engine = engine_with_mushaf(&hafs.path)?;
    save_session(&engine, RewayahId::Hafs, 604, None)?;
    assert_eq!(last_read(&engine)?.opening_text, "قُلْ هُوَ ٱللَّهُ أَحَدٌ ۝١");
    Ok(())
}

/// The pages the bug reports name, on the word databases the apps ship.
#[test]
fn shipped_mushaf_pages_match_rn_in_every_rewayah() -> TestResult {
    let mushaf_dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../assets-linked/mushaf");
    if !mushaf_dir
        .join("digitalkhatt/digital-khatt-15-lines.db")
        .is_file()
    {
        eprintln!("skipping shipped Mushaf pages: assets-linked/mushaf absent");
        return Ok(());
    }
    let engine = engine_with_mushaf(&mushaf_dir)?;
    for rewayah in RewayahId::ALL {
        let _ = engine.update_app_settings(FfiAppSettingsPatch {
            rewayah: Some(rewayah),
            ..FfiAppSettingsPatch::default()
        })?;
        // RN: getVerseText(first verse on the page).split(' ').slice(0, 6)
        let words = Connection::open(
            mushaf_dir
                .join("digitalkhatt")
                .join(rewayah.words_db_filename()),
        )?;
        for (page, first_verse, surah) in [
            (1, (1, 1), 1),
            (106, (4, 176), 5),
            (440, (35, 45), 36),
            (535, (56, 17), 56),
            (594, (89, 23), 90),
            (604, (112, 1), 114),
        ] {
            let slots: Vec<String> = words
                .prepare(
                    "SELECT text FROM words WHERE surah = ?1 AND ayah = ?2 AND text != '' ORDER BY word",
                )?
                .query_map(first_verse, |row| row.get(0))?
                .collect::<Result<_, _>>()?;
            let verse = slots.join(" ");
            let opening: Vec<&str> = verse.split(' ').take(6).collect();

            save_session(&engine, rewayah, page, None)?;
            let shown = last_read(&engine)?;
            assert_eq!(
                shown.opening_text,
                opening.join(" "),
                "{rewayah:?} page {page}"
            );
            assert_eq!(shown.surah_id, surah, "{rewayah:?} page {page}");
        }
    }
    Ok(())
}

// ── Default reciter (`store/reciterStore.ts` resolveDefaultReciter) ─────────

fn reciter_json(id: &str, name: &str, rewayah: &str) -> String {
    let surahs: Vec<String> = (1..=114).map(|surah| surah.to_string()).collect();
    let surahs = surahs.join(",");
    format!(
        r#"{{"id":"{id}","name":"{name}","rewayat":[{{"id":"{id}-stream","name":"{rewayah}","style":"murattal","server":"https://cdn.example/{id}","surah_total":114,"surah_list":[{surahs}]}}]}}"#
    )
}

fn engine_with_reciters(reciters: &[String]) -> Result<Arc<BayaanEngine>, Box<dyn Error>> {
    let engine = BayaanEngine::in_memory()?;
    engine.load_reciters_json(format!("[{}]", reciters.join(",")))?;
    Ok(engine)
}

fn pick_default_reciter(engine: &BayaanEngine, id: &str) -> TestResult {
    let _ = engine.update_app_settings(FfiAppSettingsPatch {
        set_default_reciter: true,
        default_reciter_id: Some(id.to_owned()),
        ..FfiAppSettingsPatch::default()
    })?;
    Ok(())
}

fn car_snapshot(engine: &BayaanEngine) -> Result<FfiCarSnapshot, Box<dyn Error>> {
    Ok(engine.car_build_snapshot(local_time("2026-12-11"))?)
}

fn widget_default_reciter(engine: &BayaanEngine) -> Result<Option<String>, Box<dyn Error>> {
    Ok(widget_bundle(engine)?
        .snapshot
        .default_reciter
        .map(|r| r.id))
}

#[test]
fn widgets_and_car_suggest_the_built_in_reciter_until_the_user_picks_one() -> TestResult {
    let warsh = reciter_json("warsh", "Abdelaziz Sheim", "Warsh A'n Nafi'");
    let hafs = reciter_json("hafs", "Bandar Balilah", "Hafs A'n Assem");
    let mishary = reciter_json(MISHARY_ID, "Mishary Alafasi", "Hafs A'n Assem");
    let engine = engine_with_reciters(&[warsh.clone(), hafs.clone(), mishary])?;

    let bundle = widget_bundle(&engine)?;
    let default_reciter = bundle
        .snapshot
        .default_reciter
        .ok_or("expected a default reciter")?;
    assert_eq!(default_reciter.id, MISHARY_ID);
    let suggestions: Vec<(u16, &str)> = bundle
        .snapshot
        .up_next
        .iter()
        .map(|t| (t.surah_id, t.reciter_id.as_str()))
        .collect();
    assert_eq!(
        suggestions,
        [(bundle.situational.surah_of_the_day, MISHARY_ID)],
        "a new user gets the surah of the day"
    );
    assert!(matches!(
        &bundle.situational.default_pinned_reciter,
        FfiPinnedReciterWidgetState::Ready { id, .. } if id == MISHARY_ID
    ));
    assert_eq!(
        car_snapshot(&engine)?.top_reciter_id.as_deref(),
        Some(MISHARY_ID)
    );
    assert_eq!(
        engine.get_app_settings()?.default_reciter_id,
        None,
        "the fallback is not a pick"
    );

    // A pick wins while the catalog has it.
    pick_default_reciter(&engine, "warsh")?;
    assert_eq!(widget_default_reciter(&engine)?.as_deref(), Some("warsh"));
    assert_eq!(
        car_snapshot(&engine)?.top_reciter_id.as_deref(),
        Some("warsh")
    );
    pick_default_reciter(&engine, "no-longer-listed")?;
    assert_eq!(
        widget_default_reciter(&engine)?.as_deref(),
        Some(MISHARY_ID)
    );

    // Without the built-in reciter: any Hafs reciter, then the first one, then none.
    let no_mishary = engine_with_reciters(&[warsh.clone(), hafs])?;
    assert_eq!(
        widget_default_reciter(&no_mishary)?.as_deref(),
        Some("hafs")
    );
    let only_warsh = engine_with_reciters(&[warsh])?;
    assert_eq!(
        widget_default_reciter(&only_warsh)?.as_deref(),
        Some("warsh")
    );
    let no_catalog = BayaanEngine::in_memory()?;
    assert_eq!(widget_default_reciter(&no_catalog)?, None);
    Ok(())
}

// ── Reciter Spotlight (`syncContentWidgets.ts` spotlightReciters) ───────────

#[test]
fn the_spotlight_rotates_through_featured_originals_and_trending_in_rn_order() -> TestResult {
    let names = [
        "Yasser Al-Dosari",       // Trending
        "Hazem Hassan",           // Bayaan Originals
        "Mahmoud Ali Albanna",    // in none of them
        "Albaraa Basfar",         // Featured and Bayaan Originals
        "Bandar Balilah",         // Featured
        "Ahmad Talib bin Humaid", // Featured and Trending
    ];
    let reciters: Vec<String> = names
        .iter()
        .map(|name| reciter_json(&name.replace(' ', "-"), name, "Hafs A'n Assem"))
        .collect();
    let engine = engine_with_reciters(&reciters)?;

    let bundle = widget_bundle(&engine)?;
    let spotlight: Vec<&str> = bundle
        .content
        .spotlight
        .iter()
        .map(|r| r.name.as_str())
        .collect();
    assert_eq!(
        spotlight,
        [
            "Bandar Balilah",
            "Ahmad Talib bin Humaid",
            "Albaraa Basfar",
            "Hazem Hassan",
            "Yasser Al-Dosari",
        ]
    );

    // A fork's own catalog names none of them, so every reciter takes a turn, in catalog order.
    let fork = engine_with_reciters(&[
        reciter_json("b", "Reciter B", "Hafs A'n Assem"),
        reciter_json("a", "Reciter A", "Hafs A'n Assem"),
    ])?;
    let everyone: Vec<String> = widget_bundle(&fork)?
        .content
        .spotlight
        .into_iter()
        .map(|r| r.id)
        .collect();
    assert_eq!(everyone, ["b", "a"]);
    Ok(())
}

// ── Ayah of the Day (`ayat.json`, `WidgetLogic.ayahIndex`) ──────────────────

#[test]
fn the_ayah_of_the_day_rotates_through_all_390_verses() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    let ayah_on = |ymd: &str| -> Result<(String, String), Box<dyn Error>> {
        let bundle = engine
            .build_widget_snapshot(local_time(ymd))?
            .bundle
            .ok_or("expected a widget bundle")?;
        let shown = bundle
            .situational
            .ayah_of_the_day
            .ok_or("expected an ayah of the day")?;
        Ok((shown.ayah.key, shown.ayah.arabic))
    };

    // `WidgetLogicTest.kt` pins 2024-02-29 to index 282 of 390.
    assert_eq!(ayah_on("2024-02-29")?.0, "54:54");

    let day_ms = 86_400_000;
    let mut keys = BTreeSet::new();
    for day in 0..390 {
        let ymd = LocalTimeContext::from_unix_ms_with_offset(1_797_426_000_000 + day * day_ms, 0)
            .date_ymd();
        let (key, arabic) = ayah_on(&ymd)?;
        assert!(
            arabic
                .split(' ')
                .next_back()
                .is_some_and(|word| word.starts_with('\u{06DD}')),
            "{key} is cut off: {arabic}"
        );
        keys.insert(key);
    }
    assert_eq!(keys.len(), 390);
    Ok(())
}

// ── Recitation settings carried over from RN (`mushafSettingsStore.ts`) ─────

#[test]
fn the_upgrade_keeps_mistake_checking_and_its_haptics_off() -> TestResult {
    let sandbox = TempDir::new("recitation_settings")?;
    let engine = BayaanEngine::in_memory()?;
    // The import stores each `mushaf-settings` field as a `mushaf.<field>` preference.
    for key in [
        "mushaf.recitationCheckMistakes",
        "mushaf.recitationMistakeHaptics",
    ] {
        engine.set_preference(key.to_owned(), "false".to_owned(), 1_797_000_000_000)?;
    }
    let path = |relative: &str| sandbox.join(relative).to_string_lossy().into_owned();
    let _ = engine.migrate_ios_rn_v2(
        FfiIosMigrationPaths {
            documents_dir: path("Documents"),
            sqlite_dir: path("Documents/SQLite"),
            async_storage_dir: path("AsyncStorage"),
            app_group_dir: path("AppGroup"),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        },
        None,
    )?;

    let settings = engine.get_app_settings()?;
    assert!(!settings.recitation_check_mistakes);
    assert!(!settings.recitation_mistake_haptics);
    Ok(())
}

// ── Uploads in the car (`services/car/snapshot/uploads.ts`) ─────────────────

fn upload(id: &str, created_at_ms: i64) -> FfiUserUpload {
    FfiUserUpload {
        id: id.to_owned(),
        local_path: format!("{id}.m4a"),
        original_filename: format!("{id}.m4a"),
        title: None,
        reciter_id: None,
        custom_reciter_id: None,
        surah_number: None,
        start_verse: None,
        end_verse: None,
        duration_ms: Some(60_000),
        upload_type: None,
        category: None,
        rewayah: Some("hafs".to_owned()),
        style: None,
        recording_type: None,
        is_personal: true,
        created_at_ms,
        updated_at_ms: created_at_ms,
    }
}

type CarRow = (String, String, Option<u16>);

/// `(title, subtitle, surah card)` of every row in the car's Uploads list.
fn car_upload_rows(car: &FfiCarSnapshot) -> Result<Vec<CarRow>, Box<dyn Error>> {
    let list = car
        .lists
        .iter()
        .find(|l| l.id == "uploads")
        .ok_or("expected an uploads list")?;
    list.items
        .iter()
        .map(|item| {
            let surah = match &item.artwork {
                FfiCarArtwork::Surah { surah_id } => Some(*surah_id),
                FfiCarArtwork::Icon {
                    name: FfiCarIconName::Uploads,
                    ..
                } => None,
                other => return Err(format!("unexpected artwork {other:?}").into()),
            };
            Ok((
                item.title.clone(),
                item.subtitle.clone().unwrap_or_default(),
                surah,
            ))
        })
        .collect()
}

fn car_row(title: &str, subtitle: &str, surah: Option<u16>) -> CarRow {
    (title.to_owned(), subtitle.to_owned(), surah)
}

#[test]
fn car_uploads_are_named_after_their_surah_and_reciter() -> TestResult {
    let engine = engine_with_reciters(&[reciter_json(
        MISHARY_ID,
        "Mishary Alafasi",
        "Hafs A'n Assem",
    )])?;
    engine.upsert_custom_reciter(FfiCustomReciter {
        id: "c1".to_owned(),
        name: "Dad".to_owned(),
        image_uri: None,
        created_at_ms: 1,
    })?;
    let uploads = [
        FfiUserUpload {
            original_filename: "AUD-20250318-WA0004.m4a".to_owned(),
            upload_type: Some(FfiUserUploadType::Surah),
            surah_number: Some(18),
            reciter_id: Some(MISHARY_ID.to_owned()),
            ..upload("a", 6_000)
        },
        FfiUserUpload {
            upload_type: Some(FfiUserUploadType::Other),
            title: Some("Dua Qunoot".to_owned()),
            custom_reciter_id: Some("c1".to_owned()),
            ..upload("b", 5_000)
        },
        FfiUserUpload {
            title: Some("Imported title".to_owned()),
            original_filename: "voice.memo.m4a".to_owned(),
            ..upload("c", 4_000)
        },
        FfiUserUpload {
            upload_type: Some(FfiUserUploadType::Other),
            ..upload("d", 3_000)
        },
        FfiUserUpload {
            upload_type: Some(FfiUserUploadType::Surah),
            surah_number: Some(2),
            reciter_id: Some("unknown".to_owned()),
            ..upload("e", 2_000)
        },
    ];
    for row in &uploads {
        engine.upsert_user_upload(row.clone())?;
    }

    assert_eq!(
        car_upload_rows(&car_snapshot(&engine)?)?,
        [
            car_row("Al-Kahf", "Mishary Alafasi", Some(18)),
            car_row("Dua Qunoot", "Dad", None),
            car_row("voice.memo", "Untagged", None),
            car_row("d", "d", None),
            car_row("Al-Baqarah", "e", Some(2)),
        ]
    );
    Ok(())
}

#[test]
fn car_uploads_that_would_look_the_same_show_their_date() -> TestResult {
    let engine = engine_with_reciters(&[reciter_json(
        MISHARY_ID,
        "Mishary Alafasi",
        "Hafs A'n Assem",
    )])?;
    let hud = |id: &str, created_at_ms: i64| FfiUserUpload {
        upload_type: Some(FfiUserUploadType::Surah),
        surah_number: Some(11),
        reciter_id: Some(MISHARY_ID.to_owned()),
        ..upload(id, created_at_ms)
    };
    // 2025-04-02 22:30 UTC and 2025-03-18 07:27 UTC.
    engine.upsert_user_upload(hud("april", 1_743_633_000_000))?;
    engine.upsert_user_upload(hud("march", 1_742_282_820_000))?;
    engine.upsert_user_upload(FfiUserUpload {
        upload_type: Some(FfiUserUploadType::Other),
        title: Some("Qunoot".to_owned()),
        reciter_id: Some(MISHARY_ID.to_owned()),
        ..upload("qunoot", 1_742_000_000_000)
    })?;
    engine.record_listening_history(
        FfiListeningHistoryEntry {
            id: "recent".to_owned(),
            reciter_id: MISHARY_ID.to_owned(),
            rewayat_id: None,
            surah_number: Some(11),
            position_ms: 1_000,
            duration_ms: 60_000,
            is_user_upload: true,
            user_recitation_id: Some("march".to_owned()),
            title_override: None,
            artist_override: None,
            play_count: 1,
            updated_at_ms: 1_797_000_000_000,
        },
        true,
    )?;

    let time = FfiLocalTimeContext {
        tz_offset_minutes: 180, // Makkah, where the first upload is already on 3 April
        ..local_time("2026-12-11")
    };
    let car = engine.car_build_snapshot(time)?;
    assert_eq!(
        car_upload_rows(&car)?,
        [
            car_row("Hud", "Mishary Alafasi · Apr 3, 2025", Some(11)),
            car_row("Hud", "Mishary Alafasi · Mar 18, 2025", Some(11)),
            car_row("Qunoot", "Mishary Alafasi", None),
        ]
    );

    // RN adds the date in the Uploads list only.
    let recent = car
        .home_sections
        .iter()
        .find(|s| s.id == "jump-back-in")
        .and_then(|s| s.items.first())
        .ok_or("expected a recent upload")?;
    assert_eq!(recent.title, "Hud");
    assert_eq!(recent.subtitle.as_deref(), Some("Mishary Alafasi"));
    Ok(())
}

#[test]
fn a_surah_asked_for_without_a_rewayah_plays_a_recording_that_has_it() -> TestResult {
    let stream = |id: &str, name: &str, surahs: &str| {
        format!(
            r#"{{"id":"{id}","name":"{name}","style":"murattal","server":"https://cdn.example/{id}","surah_list":[{surahs}]}}"#
        )
    };
    let all: Vec<String> = (1..=114).map(|surah| surah.to_string()).collect();
    let mishary = format!(
        r#"{{"id":"{MISHARY_ID}","name":"Mishary Alafasi","rewayat":[{},{}]}}"#,
        stream("ad-dorai", "AlDorai A'n Al-Kisa'ai", "12,14,87"),
        stream("hafs", "Hafs A'n Assem", &all.join(",")),
    );
    let other = format!(
        r#"{{"id":"other","name":"Bandar Balilah","rewayat":[{}]}}"#,
        stream("other-hafs", "Hafs A'n Assem", "1,2,3"),
    );
    let engine = engine_with_reciters(&[other, mishary])?;
    let default_id = || -> Result<Option<String>, Box<dyn Error>> {
        Ok(engine.get_default_reciter()?.map(|r| r.id))
    };

    // Nobody has picked a reciter: Mishary Alafasi, in the recording that has Al-Kahf.
    assert_eq!(default_id()?.as_deref(), Some(MISHARY_ID));
    let from_list = |surah, preferred: Option<&str>| {
        engine.default_reciter_rewayat_id_for_surah(surah, preferred.map(str::to_owned))
    };
    assert_eq!(from_list(18, None)?.as_deref(), Some("hafs"));
    assert_eq!(
        from_list(12, Some("ad-dorai"))?.as_deref(),
        Some("ad-dorai")
    );
    assert_eq!(from_list(18, Some("ad-dorai"))?.as_deref(), Some("hafs"));

    let from_widget = |surah, reciter: Option<&str>, has_ayah| {
        engine.widget_rewayat_id_for_surah(surah, reciter.map(str::to_owned), has_ayah)
    };
    assert_eq!(from_widget(12, None, false)?.as_deref(), Some("hafs"));
    assert_eq!(
        from_widget(12, Some(MISHARY_ID), true)?.as_deref(),
        Some("hafs")
    );
    assert_eq!(from_widget(18, Some("other"), false)?, None);
    assert_eq!(from_widget(18, Some("nobody"), false)?, None);

    // A picked reciter who has not recorded the surah: the caller opens the reciter list.
    pick_default_reciter(&engine, "other")?;
    assert_eq!(default_id()?.as_deref(), Some("other"));
    assert_eq!(from_list(18, None)?, None);
    Ok(())
}

#[test]
fn a_finished_adhkar_session_leaves_the_widgets() -> TestResult {
    let start = |engine: &BayaanEngine| -> TestResult {
        let _ = engine.audio_start_adhkar_session(
            "morning-adhkar".to_owned(),
            "Morning Adhkar".to_owned(),
            vec![FfiAdhkarItemSpec {
                track: track("adhkar:75", AudioSourceKind::Adhkar, "Morning Adhkar", None),
                repeat_count: 1,
            }],
            0,
            true,
        )?;
        let _ = engine.audio_on_track_ready(AudioSourceKind::Adhkar, 15_000)?;
        assert!(
            widget_bundle(engine)?
                .live_activities
                .adhkar_session
                .is_some()
        );
        Ok(())
    };
    let assert_gone = |engine: &BayaanEngine, when: &str| -> TestResult {
        let bundle = widget_bundle(engine)?;
        assert!(bundle.live_activities.adhkar_session.is_none(), "{when}");
        assert!(
            bundle.snapshot.adhkar.is_none_or(|a| !a.is_playing),
            "{when}"
        );
        Ok(())
    };

    let engine = BayaanEngine::in_memory()?;
    start(&engine)?;
    let _ = engine.audio_on_track_ended(AudioSourceKind::Adhkar)?;
    assert_gone(&engine, "after the last dhikr")?;

    start(&engine)?;
    let _ = engine.audio_unified_dispatch(PlayerCommand::Stop)?;
    assert_gone(&engine, "after Stop")
}
