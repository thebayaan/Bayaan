//! Naming the ayah from a recording ("Which Ayah?").

use std::sync::Arc;

use bayaan_hifz::identify::AyahIdentifyEngine;
use bayaan_models::BayaanError;

use super::engine::{ActiveHifzSession, FfiHifzEngine, SessionWallClock};
use super::{
    FfiHifzPcmStepLe, FfiHifzTailWindows, FfiIdentifyConfig, FfiIdentifySummary, FfiIdentifyUpdate,
    decode_i16_le, encode_f32_le,
};

#[uniffi::export]
impl FfiHifzEngine {
    /// Starts a whole-Quran "Which Ayah?" identification session (no passage pipeline required).
    pub fn start_identify_session(&self, config: FfiIdentifyConfig) -> Result<(), BayaanError> {
        let mut guard = self.lock_state()?;
        let index = guard.ensure_identify_index(&self.reference);
        let engine = AyahIdentifyEngine::new(Arc::clone(&self.reference), index, config.into());
        guard.active = Some(ActiveHifzSession::Identify(Box::new(engine)));
        guard.wall_clock = SessionWallClock::reset();
        guard.lifecycle.start_listening(0);
        Ok(())
    }

    /// Feeds 16 kHz mono `i16` LE PCM into the active Identify session and returns Tilawa fbank windows.
    pub fn identify_feed_pcm_chunk_le(
        &self,
        pcm_i16_le: Vec<u8>,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.identify_mut()?.push_pcm(&pcm);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Explicit wall-clock variant of [`identify_feed_pcm_chunk_le`].
    pub fn identify_feed_pcm_chunk_le_at(
        &self,
        pcm_i16_le: Vec<u8>,
        now_ms: u64,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.identify_mut()?.push_pcm(&pcm);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Drains trailing padded Tilawa fbank windows from the active Identify session.
    pub fn identify_drain_tail_windows(&self) -> Result<FfiHifzTailWindows, BayaanError> {
        let mut guard = self.lock_state()?;
        let (windows, window_count) = guard.identify_mut()?.drain_tail_windows();
        Ok(FfiHifzTailWindows {
            fbank_windows_f32_le: encode_f32_le(&windows),
            window_count,
        })
    }

    /// Feeds Tilawa CTC logits (packed LE `f32`, `[frames, vocab]`) into the active Identify session
    /// and emits ranked `verse_candidates` + `word_progress` + `twins`.
    pub fn identify_feed_ctc_logits_le(
        &self,
        logits_f32_le: Vec<u8>,
        frames: u32,
        vocab: u32,
    ) -> Result<FfiIdentifyUpdate, BayaanError> {
        let logits = Self::decode_ctc_window(&logits_f32_le, frames, vocab)?;
        let mut guard = self.lock_state()?;
        Ok(guard.identify_mut()?.push_ctc_logits(&logits).into())
    }

    /// Finalizes the active Identify session and returns the summary with `twins` & `recited_ayat`.
    pub fn finish_identify_session(&self) -> Result<FfiIdentifySummary, BayaanError> {
        let mut guard = self.lock_state()?;
        let summary = guard.identify_mut()?.finish().into();
        guard.lifecycle.stop();
        Ok(summary)
    }
}
