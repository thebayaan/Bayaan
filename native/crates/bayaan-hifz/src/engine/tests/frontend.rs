//! Audio frontend and window framing tests.

use super::*;

#[test]
fn pcm_vad_gate_and_tilawa_window_framing() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("load"));
    let mut pipe =
        HifzPipeline::new(ref_idx, (1, 1), (1, 2), PipelineConfig::default()).expect("start");
    let snap = pipe.snapshot();
    assert_eq!(snap.len(), 8);
    assert_eq!(snap[0].visibility, WordVisibility::Hidden);

    let quiet = pipe.push_pcm(&vec![0i16; SAMPLE_RATE / 2]);
    assert_eq!(quiet.window_count, 0);
    assert!(!quiet.is_speech);

    let speech = pipe.push_pcm(&voiced_pcm(1.0));
    assert!(speech.is_speech);
    assert!(speech.window_count >= 2, "got {}", speech.window_count);
    assert_eq!(
        speech.fbank_windows.len(),
        speech.window_count as usize * TILAWA_WINDOW_FRAMES * NUM_BINS
    );
    assert!(speech.level > 0.4);
}

#[test]
fn tilawa_output_frames_matches_reference_formula() {
    assert_eq!(tilawa_output_frames(0), 0);
    assert_eq!(tilawa_output_frames(6), 0);
    assert_eq!(tilawa_output_frames(45), 10);
    assert_eq!(tilawa_output_frames(77), 18);
}

#[test]
fn immediate_speech_at_sample_zero_emits_fbank_windows_in_iphone_chunks() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("load"));
    let mut pipe =
        HifzPipeline::new(ref_idx, (1, 1), (1, 2), PipelineConfig::default()).expect("start");

    // Stream 1.2s of immediate speech in realistic 682-sample iPhone 48kHz->16kHz tap chunks
    // with ZERO leading silence.
    let pcm = voiced_pcm(1.2);
    let mut total_windows = 0u32;
    let mut saw_speech = false;
    for chunk in pcm.chunks(682) {
        let step = pipe.push_pcm(chunk);
        if step.is_speech {
            saw_speech = true;
        }
        total_windows += step.window_count;
        assert_eq!(
            step.fbank_windows.len(),
            step.window_count as usize * TILAWA_WINDOW_FRAMES * NUM_BINS
        );
        assert!(step.fbank_windows.iter().all(|v| v.is_finite()));
    }
    assert!(saw_speech, "immediate speech must open VAD gate");
    assert!(
        total_windows >= 2,
        "immediate 1.2s speech must emit >= 2 Tilawa windows, got {total_windows}"
    );
}

#[test]
fn audio_frontend_preserves_ring_sample_timestamps_across_leading_silence_and_vad_pause() {
    let mut fe = AudioFrontend::new();
    // 2.0 seconds of leading digital silence before speech starts (32,000 samples).
    let _ = fe.push_pcm(&vec![0i16; SAMPLE_RATE * 2]);
    assert_eq!(fe.ring.written(), (SAMPLE_RATE * 2) as u64);

    // 1.0 second of speech -> should emit windows whose ring start is ~1.8s (2.0s - 0.2s preroll),
    // NOT 0.0s!
    let step1 = fe.push_pcm(&voiced_pcm(1.0));
    assert!(step1.window_count >= 2);
    let first_s = fe.ctc_frame_to_s(0);
    assert!(
        (1.6..=2.2).contains(&first_s),
        "first CTC frame after 2.0s silence must map to ~1.8s in ring, got {first_s:.3}s"
    );

    // 2.0 seconds of silence (triggers VAD pause at 1.6s), then another 1.0s of speech at ~5.0s!
    let pause_step = fe.push_pcm(&vec![0i16; SAMPLE_RATE * 2]);
    assert!(pause_step.triggered_pause);
    let ctc_before_second = (fe.windows_emitted * 8) as u32;
    let step2 = fe.push_pcm(&voiced_pcm(1.0));
    assert!(step2.window_count >= 2);
    let resumed_s = fe.ctc_frame_to_s(ctc_before_second);
    assert!(
        (4.6..=5.2).contains(&resumed_s),
        "resumed CTC frame after 2.0s VAD pause must map to ~4.8s in ring, got {resumed_s:.3}s"
    );
}
