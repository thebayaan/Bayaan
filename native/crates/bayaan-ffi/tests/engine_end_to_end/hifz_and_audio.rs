// @ai-generated
//! The recitation engine and the players.

use super::*;

#[test]
fn hifz_engine_packed_little_endian_ffi_and_validation() {
    let ref_mini = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("bayaan-hifz")
        .join("tests")
        .join("fixtures")
        .join("ref-mini.json");
    let ref_bytes = std::fs::read(&ref_mini).expect("read ref-mini.json");
    let hifz = FfiHifzEngine::new_from_ref_bytes(ref_bytes).expect("hifz engine from bytes");

    let cfg = FfiHifzPipelineConfig {
        mode: FfiHifzMode::HideAll,
        enable_second_look: false,
        hint_after_ms: 4_000,
        check_mistakes: true,
    };
    let words = hifz
        .start_session_range(1, 1, 1, 1, cfg)
        .expect("start session range");
    assert_eq!(words.len(), 4);

    // Switch mode and toggle hide_text
    let blurred = hifz.set_mode(FfiHifzMode::BlurWords).expect("blur mode");
    assert_eq!(blurred.len(), 4);
    let hidden_again = hifz.set_hide_text(true).expect("hide text again");
    assert_eq!(hidden_again.len(), 4);
    let _ = hifz.set_hide_text(false).expect("disable hide text");

    // Reject odd-length PCM LE bytes with InvalidArgument (zero panics!)
    assert!(matches!(
        hifz.feed_pcm_chunk_le(vec![0u8; 3]),
        Err(BayaanError::InvalidArgument { .. })
    ));

    // Feed valid 480 ms (7,680 samples = 15,360 bytes) of LE PCM
    let pcm_le: Vec<u8> = (0..7_680i16)
        .flat_map(|i| ((i % 200) * 10).to_le_bytes())
        .collect();
    let step = hifz.feed_pcm_chunk_le(pcm_le).expect("feed_pcm_chunk_le");
    assert_eq!(step.fbank_windows_f32_le.len() % 4, 0);

    // Drain tail windows cleanly
    let tail = hifz.drain_tail_windows().expect("drain_tail_windows");
    assert_eq!(tail.fbank_windows_f32_le.len() % 4, 0);

    // Reject misaligned f32 LE logits bytes
    assert!(matches!(
        hifz.feed_ctc_logits_le(vec![0u8; 5], 1, 38),
        Err(BayaanError::InvalidArgument { .. })
    ));
    assert!(matches!(
        hifz.submit_judge_logits_le(0, vec![0u8; 6], 1),
        Err(BayaanError::InvalidArgument { .. })
    ));

    // Feed valid 2-frame blank CTC logits (LE f32, VOCAB_SIZE = 38) & finish session
    let vocab = 38usize;
    let frames = 2usize;
    let mut logits_le = Vec::with_capacity(frames * vocab * 4);
    for _ in 0..frames {
        for v in 0..vocab {
            let val: f32 = if v == 0 { 0.0 } else { -10.0 };
            logits_le.extend_from_slice(&val.to_le_bytes());
        }
    }
    let diff = hifz
        .feed_ctc_logits_le(logits_le, frames as u32, vocab as u32)
        .expect("feed_ctc_logits_le");
    assert!(diff.judge_requests.is_empty());

    let _ = hifz.judge_fail_open_le(0).expect("judge_fail_open_le");
    let _summary = hifz.finish_session_le().expect("finish_session_le");
}

#[test]
fn unified_audio_mic_exclusion_and_offline_cross_surah_mushaf_playback() {
    let tmp = TempDir::new().expect("tempdir");
    let assets_dir = tmp.path().join("bayaan_data");
    create_synthetic_assets_dir(&assets_dir);

    let engine = BayaanEngine::open_assets_dir(
        assets_dir.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_assets_dir");

    let events = Arc::new(Mutex::new(Vec::new()));
    let dropped = Arc::new(AtomicBool::new(false));
    engine
        .set_observer(Box::new(RecordingObserver {
            events: Arc::clone(&events),
            engine_for_reentrancy_check: Some(Arc::clone(&engine)),
            dropped,
        }))
        .expect("set_observer");

    // 1. Start Main surah + enable Ambient Rain (Ambient must NOT steal active_channel!)
    let track = AudioTrack {
        id: "s1".into(),
        source: AudioSourceKind::Main,
        title: "Al-Fatihah".into(),
        subtitle: "Hafs".into(),
        artist: "Alafasy".into(),
        url: "https://server8.mp3quran.net/afs/001.mp3".into(),
        local_path: None,
        artwork_url: None,
        duration_ms: Some(35_000),
        surah: Some(1),
        ayah: None,
        reciter_id: Some("alafasy".into()),
        rewayah_id: Some("hafs-1".into()),
    };
    let t_main = engine
        .audio_unified_load_queue(AudioSourceKind::Main, vec![track], 0, true)
        .expect("load main");
    assert_eq!(t_main.active_channel, FfiAudioChannel::Main);

    let t_rain = engine
        .audio_set_ambient(FfiAmbientSoundId::Rain, 0.35, true)
        .expect("ambient rain");
    assert_eq!(t_rain.active_channel, FfiAudioChannel::Main);

    // Position sync MUST NOT spam observer AudioTransition events
    let event_count_before_sync = events.lock().expect("events").len();
    let _ = engine
        .audio_unified_sync_position_ms(AudioSourceKind::Main, 1_000)
        .expect("sync pos");
    assert_eq!(
        events.lock().expect("events").len(),
        event_count_before_sync
    );

    // 2. Activating Tilawa mic atomically pauses Main + Ambient and switches session to MicCapture
    let t_mic = engine.set_mic_active(true).expect("mic on");
    assert_eq!(t_mic.active_channel, FfiAudioChannel::MicActive);
    assert!(t_mic.mic_active);
    assert_eq!(t_mic.session_mode, FfiAudioSessionMode::MicCapture);
    assert!(t_mic.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::PauseChannel {
            channel: FfiAudioChannel::Main
        }
    )));
    assert!(
        t_mic
            .effects
            .iter()
            .any(|e| matches!(e, FfiUnifiedAudioEffect::PauseAllAmbient))
    );

    // 3. Starting Mushaf playback at 1:7 stops Mic & loads local timings (ZERO CDN FetchTimestamps!)
    let t_mushaf = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "hafs-1".into(),
            reciter_name: "Alafasy".into(),
            server_url: "https://server8.mp3quran.net/afs".into(),
            surah: 1,
            start_ayah: 7,
            range_start_surah: None,
            range_start_ayah: None,
            range_end_surah: None,
            range_end_ayah: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".into()),
            mushaf_rewayah: None,
            reciter_id: None,
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("mushaf start");
    assert_eq!(t_mushaf.active_channel, FfiAudioChannel::Mushaf);
    assert!(!t_mushaf.mic_active);
    assert!(
        t_mushaf
            .effects
            .iter()
            .any(|e| matches!(e, FfiUnifiedAudioEffect::StopRecitation { .. }))
    );
    assert!(!t_mushaf.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { .. }
        }
    )));

    // 4. Cross-surah offline transition: 1:7 -> 2:1 via mushaf_player_on_surah_ended (ZERO CDN FetchTimestamps!)
    let t_s2 = engine
        .mushaf_player_on_surah_ended()
        .expect("offline transition to surah 2");
    assert_eq!(t_s2.mushaf_state.current_surah, 2);
    assert_eq!(t_s2.mushaf_state.current_ayah, 1);
    assert!(!t_s2.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { .. }
        }
    )));
    assert!(t_s2.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::LoadSurahAudio {
                surah: 2,
                ayah: 1,
                ..
            }
        }
    )));

    // @ai-start
    // 5. Previous on 2:1 stays in the surah.
    let t_back = engine
        .mushaf_player_previous_verse()
        .expect("previous on 2:1");
    assert_eq!(t_back.mushaf_state.current_surah, 2);
    assert_eq!(t_back.mushaf_state.current_ayah, 1);
    assert!(
        !t_back
            .effects
            .iter()
            .any(|e| matches!(e, FfiUnifiedAudioEffect::MushafPlayer { .. }))
    );
    // @ai-end

    // 6. Playing ephemeral Word Study clip pauses Mushaf
    let t_word = engine
        .audio_play_word(
            VerseKey {
                surah: 2,
                ayah: 255,
            },
            3,
            None,
        )
        .expect("play word");
    assert_eq!(t_word.active_channel, FfiAudioChannel::Word);
    assert!(t_word.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::PauseChannel {
            channel: FfiAudioChannel::Mushaf
        }
    )));
    let t_word_done = engine.audio_on_word_ended().expect("word ended");
    // @ai-start
    // The paused Mushaf session gets the channel back.
    assert_eq!(t_word_done.active_channel, FfiAudioChannel::Mushaf);
    // @ai-end

    engine.clear_observer().expect("clear_observer");
}
