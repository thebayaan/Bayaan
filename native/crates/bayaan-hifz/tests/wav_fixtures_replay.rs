//! Real-speech frozen 16 kHz WAV fixture replay integration tests (`MINOR-4`).
//!
//! Replays all 8 immutable 16 kHz mono PCM WAV fixtures from
//! `.bayaan-migration/m0_baseline/m3_fixtures/audio/pcm16k/` through `HifzPipeline`,
//! `AyahIdentifyEngine`, `PracticeEngine`, `drain_tail_windows`, the 60-second `PcmRing`,
//! `Vad`, and `fbank::compute_offline`.

#![deny(clippy::unwrap_used)]

use std::path::{Path, PathBuf};
use std::sync::Arc;

use bayaan_hifz::engine::{HifzPipeline, PipelineConfig, RING_SECONDS, TILAWA_WINDOW_FRAMES};
use bayaan_hifz::fbank::{self, NUM_BINS, SAMPLE_RATE};
use bayaan_hifz::identify::{AyahIdentifyEngine, IdentifyConfig, IdentifyIndex};
use bayaan_hifz::practice::{PracticeEngine, PracticeMode, PracticeTarget};
use bayaan_hifz::reference::ReferenceIndex;

const REF_MINI: &[u8] = include_bytes!("fixtures/ref-mini.json");
/// Realistic mic-stream chunk size matching `origin/develop` `micStream.ts` (480 ms @ 16 kHz).
const MIC_CHUNK_SAMPLES: usize = 7_680;

fn fixtures_audio_dir() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../.bayaan-migration/m0_baseline/m3_fixtures/audio/pcm16k")
}

/// Minimal pure-Rust RIFF/WAVE 16-bit PCM mono 16 kHz reader (zero external crates).
fn read_pcm16_wav(path: &Path) -> Vec<i16> {
    let bytes = std::fs::read(path).expect("read wav fixture");
    assert!(bytes.len() >= 44, "WAV too small: {}", path.display());
    assert_eq!(&bytes[0..4], b"RIFF", "expected RIFF header");
    assert_eq!(&bytes[8..12], b"WAVE", "expected WAVE header");

    let mut pos = 12usize;
    let mut sample_rate = 0u32;
    let mut channels = 0u16;
    let mut bits_per_sample = 0u16;
    let mut data_slice: Option<&[u8]> = None;

    while pos + 8 <= bytes.len() {
        let id = &bytes[pos..pos + 4];
        let size = u32::from_le_bytes([
            bytes[pos + 4],
            bytes[pos + 5],
            bytes[pos + 6],
            bytes[pos + 7],
        ]) as usize;
        let payload_start = pos + 8;
        let payload_end = payload_start.saturating_add(size).min(bytes.len());
        if id == b"fmt " && payload_end >= payload_start + 16 {
            let p = &bytes[payload_start..payload_end];
            channels = u16::from_le_bytes([p[2], p[3]]);
            sample_rate = u32::from_le_bytes([p[4], p[5], p[6], p[7]]);
            bits_per_sample = u16::from_le_bytes([p[14], p[15]]);
        } else if id == b"data" {
            data_slice = Some(&bytes[payload_start..payload_end]);
            break;
        }
        // Chunks are word-aligned (padded to even byte boundary).
        pos = payload_end + (size & 1);
    }

    assert_eq!(sample_rate, SAMPLE_RATE as u32, "expected 16 kHz WAV");
    assert_eq!(channels, 1, "expected mono WAV");
    assert_eq!(bits_per_sample, 16, "expected 16-bit PCM WAV");

    let data = data_slice.expect("missing data chunk in WAV");
    assert_eq!(data.len() % 2, 0, "odd PCM byte count");
    data.as_chunks::<2>()
        .0
        .iter()
        .map(|c| i16::from_le_bytes(*c))
        .collect()
}

#[test]
fn replay_frozen_real_speech_wavs_through_frontend_vad_fbank_and_60s_ring() {
    let dir = fixtures_audio_dir();
    if !dir.is_dir() {
        // CI / external environments without `.bayaan-migration` skip gracefully.
        return;
    }

    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("load ref-mini"));
    let id_index = Arc::new(IdentifyIndex::build(&ref_idx));

    // 1. Pure 1 s silence fixture -> VAD must stay silent and emit 0 streaming windows.
    let silence_pcm = read_pcm16_wav(&dir.join("silence_1s_16k.wav"));
    assert_eq!(silence_pcm.len(), SAMPLE_RATE);
    {
        let mut pipe = HifzPipeline::new(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            PipelineConfig::default(),
        )
        .expect("pipe");
        let step = pipe.push_pcm(&silence_pcm);
        assert!(
            !step.is_speech,
            "1s digital silence must not trigger speech"
        );
        assert_eq!(step.window_count, 0);
        assert_eq!(pipe.audio_clock_ms(), 1_000);
        assert_eq!(pipe.ring_written(), SAMPLE_RATE as u64);
        assert_eq!(pipe.ring_oldest(), 0);
    }

    // 2. Ayat al-Kursi (`quran_2_255_ayat_al_kursi_16k.wav`, ~61.8 s > 60 s ring!):
    //    Validates 60 s RING_SECONDS wrap to exact 960,000 samples, VAD activation, finite
    //    streaming [1, 45, 80] fbank windows, and idempotent drain_tail_windows!
    let kursi_pcm = read_pcm16_wav(&dir.join("quran_2_255_ayat_al_kursi_16k.wav"));
    assert!(
        kursi_pcm.len() > SAMPLE_RATE * RING_SECONDS,
        "Ayat al-Kursi fixture must exceed 60 s ({}) to exercise ring wrap",
        kursi_pcm.len()
    );
    {
        let mut pipe = HifzPipeline::new(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 7),
            PipelineConfig::default(),
        )
        .expect("pipe");
        let mut speech_chunks = 0usize;
        let mut total_windows = 0u32;
        for chunk in kursi_pcm.chunks(MIC_CHUNK_SAMPLES) {
            let step = pipe.push_pcm(chunk);
            if step.is_speech {
                speech_chunks += 1;
            }
            total_windows += step.window_count;
            assert_eq!(
                step.fbank_windows.len(),
                step.window_count as usize * TILAWA_WINDOW_FRAMES * NUM_BINS
            );
            assert!(
                step.fbank_windows.iter().all(|v| v.is_finite()),
                "all real-speech fbank features must be finite"
            );
        }
        assert!(
            speech_chunks > 20,
            "real Ayat al-Kursi audio must trigger VAD speech across chunks (got {speech_chunks})"
        );
        assert!(
            total_windows > 50,
            "61.8 s recitation must emit > 50 Tilawa windows (got {total_windows})"
        );
        assert_eq!(pipe.ring_written(), kursi_pcm.len() as u64);
        assert!(pipe.ring_oldest() > 0, "61.8 s must wrap past 60 s ring");
        assert_eq!(
            pipe.ring_written() - pipe.ring_oldest(),
            (SAMPLE_RATE * RING_SECONDS) as u64,
            "ring must retain exact 60 s = 960,000 samples"
        );
        let (tail1, tail1_cnt) = pipe.drain_tail_windows();
        assert_eq!(
            tail1.len(),
            tail1_cnt as usize * TILAWA_WINDOW_FRAMES * NUM_BINS
        );
        assert!(tail1.iter().all(|v| v.is_finite()));
        let (_, tail2_cnt) = pipe.drain_tail_windows();
        assert_eq!(tail2_cnt, 0, "drain_tail_windows must be idempotent");
    }

    // 3. Quls (`quran_112_113_114_quls_16k.wav`, ~57.7 s < 60 s ring!):
    //    Fits completely inside the 60 s ring (`ring_oldest == 0` at end of take!) — proving why
    //    RING_SECONDS = 60 (vs old 30 s) prevents premature eviction on long recitations!
    let quls_pcm = read_pcm16_wav(&dir.join("quran_112_113_114_quls_16k.wav"));
    assert!(quls_pcm.len() > SAMPLE_RATE * 50 && quls_pcm.len() < SAMPLE_RATE * RING_SECONDS);
    {
        let mut pipe = HifzPipeline::new(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 7),
            PipelineConfig::default(),
        )
        .expect("pipe");
        let mut windows = 0u32;
        for chunk in quls_pcm.chunks(MIC_CHUNK_SAMPLES) {
            let step = pipe.push_pcm(chunk);
            windows += step.window_count;
            assert!(step.fbank_windows.iter().all(|v| v.is_finite()));
        }
        assert!(windows > 40);
        assert_eq!(pipe.ring_written(), quls_pcm.len() as u64);
        assert_eq!(
            pipe.ring_oldest(),
            0,
            "57.7 s take must remain 100% resident inside 60 s ring without eviction"
        );
    }

    // 4. Ayat al-Kursi with Isti'adha (`quran_2_255_with_istiadha_16k.wav`, ~47.2 s) +
    //    offline fbank parity check on a 3 s real-speech slice (`snip_edges = false`).
    let istiadha_pcm = read_pcm16_wav(&dir.join("quran_2_255_with_istiadha_16k.wav"));
    assert!(
        istiadha_pcm.len() > SAMPLE_RATE * 40 && istiadha_pcm.len() < SAMPLE_RATE * RING_SECONDS
    );
    {
        let slice_f32: Vec<f32> = istiadha_pcm[..SAMPLE_RATE * 3]
            .iter()
            .map(|&s| f32::from(s) / 32_768.0)
            .collect();
        let offline = fbank::compute_offline(&slice_f32, false);
        assert_eq!(offline.len(), fbank::num_frames(slice_f32.len()) * NUM_BINS);
        assert!(offline.iter().all(|v| v.is_finite()));
    }

    // 5. Replay all 4 short real-speech ClArTTS fixtures through Identify & Practice frontends!
    for name in [
        "clartts_ch_02_16k.wav",
        "clartts_ch_09_16k.wav",
        "clartts_ch_11_16k.wav",
        "clartts_ch_18_16k.wav",
    ] {
        let clip = read_pcm16_wav(&dir.join(name));
        assert!(
            clip.len() >= SAMPLE_RATE * 2,
            "{name} expected >= 2s speech"
        );

        let mut id_engine = AyahIdentifyEngine::new(
            Arc::clone(&ref_idx),
            Arc::clone(&id_index),
            IdentifyConfig::default(),
        );
        let mut id_windows = 0u32;
        for chunk in clip.chunks(MIC_CHUNK_SAMPLES) {
            let step = id_engine.push_pcm(chunk);
            id_windows += step.window_count;
            assert!(step.fbank_windows.iter().all(|v| v.is_finite()));
        }
        let (id_tail, id_tail_cnt) = id_engine.drain_tail_windows();
        assert!(id_tail.iter().all(|v| v.is_finite()));
        assert!(
            id_windows + id_tail_cnt >= 1,
            "{name}: Identify frontend must produce >= 1 window"
        );

        let mut practice = PracticeEngine::new(
            Arc::clone(&ref_idx),
            Arc::clone(&id_index),
            PracticeTarget {
                from: Some((1, 1)),
                to: Some((1, 2)),
                mode: PracticeMode::Correction,
                ..PracticeTarget::default()
            },
        )
        .expect("practice");
        let mut p_windows = 0u32;
        for chunk in clip.chunks(MIC_CHUNK_SAMPLES) {
            let step = practice.push_pcm(chunk);
            p_windows += step.window_count;
            assert!(step.fbank_windows.iter().all(|v| v.is_finite()));
        }
        let (p_tail, p_tail_cnt) = practice.drain_tail_windows();
        assert!(p_tail.iter().all(|v| v.is_finite()));
        assert!(
            p_windows + p_tail_cnt >= 1,
            "{name}: Practice frontend must produce >= 1 window"
        );
    }
}
