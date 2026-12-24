//! Practising a single ayah.

use std::sync::Arc;

use bayaan_hifz::practice::PracticeEngine;
use bayaan_models::BayaanError;

use super::engine::{ActiveHifzSession, FfiHifzEngine, HifzEngineState, SessionWallClock};
use super::{
    FfiHifzPcmStepLe, FfiHifzTailWindows, FfiHifzWordState, FfiPracticeSummary, FfiPracticeTarget,
    FfiPracticeUpdate, decode_i16_le, encode_f32_le,
};

impl HifzEngineState {
    fn practice_push_pcm(
        &mut self,
        pcm: &[i16],
        wall_ms: u64,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let engine = self.practice_mut()?;
        let step = engine.push_pcm(pcm);
        let should_stop_reason = engine.should_stop_reason().map(Into::into);
        self.lifecycle.on_pcm_chunk(wall_ms);
        Ok(FfiHifzPcmStepLe {
            should_stop_reason,
            ..step.into()
        })
    }
}

#[uniffi::export]
impl FfiHifzEngine {
    /// Starts a targeted Ayah Practice session (`Correction` with `structural: true` retry loops,
    /// or `Tracking` with `accept` targets).
    pub fn start_practice_session(
        &self,
        target: FfiPracticeTarget,
    ) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let index = guard.ensure_identify_index(&self.reference);
        let engine = PracticeEngine::new(Arc::clone(&self.reference), index, target.into())
            .ok_or_else(|| BayaanError::InvalidArgument {
                message: "invalid practice target passage".to_owned(),
            })?;
        let snap = engine.snapshot().into_iter().map(Into::into).collect();
        guard.begin_session(ActiveHifzSession::Practice(Box::new(engine)));
        Ok(snap)
    }

    /// Feeds 16 kHz mono `i16` LE PCM into the active Practice session and returns Tilawa fbank windows.
    ///
    /// Stop the take once `should_stop_reason` is set: silence decodes no window, so
    /// [`practice_feed_ctc_logits_le`] never gets to report it.
    pub fn practice_feed_pcm_chunk_le(
        &self,
        pcm_i16_le: Vec<u8>,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        guard.practice_push_pcm(&pcm, wall_ms)
    }

    /// Explicit wall-clock variant of [`practice_feed_pcm_chunk_le`].
    pub fn practice_feed_pcm_chunk_le_at(
        &self,
        pcm_i16_le: Vec<u8>,
        now_ms: u64,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        guard.practice_push_pcm(&pcm, wall_ms)
    }

    /// Drains trailing padded Tilawa fbank windows from the active Practice session.
    pub fn practice_drain_tail_windows(&self) -> Result<FfiHifzTailWindows, BayaanError> {
        let mut guard = self.lock_state()?;
        let (windows, window_count) = guard.practice_mut()?.drain_tail_windows();
        Ok(FfiHifzTailWindows {
            fbank_windows_f32_le: encode_f32_le(&windows),
            window_count,
        })
    }

    /// Feeds Tilawa CTC logits (packed LE `f32`, `[frames, vocab]`) into the active Practice session
    /// and emits word updates, verse matches, and `structural: correction` flags.
    pub fn practice_feed_ctc_logits_le(
        &self,
        logits_f32_le: Vec<u8>,
        frames: u32,
        vocab: u32,
    ) -> Result<FfiPracticeUpdate, BayaanError> {
        let logits = Self::decode_ctc_window(&logits_f32_le, frames, vocab)?;
        let mut guard = self.lock_state()?;
        Ok(guard.practice_mut()?.push_ctc_logits(&logits).into())
    }

    /// Resets the active Practice session for a fresh retry attempt, incrementing `attempt`
    /// and returning the reset passage word snapshot (empty in `Tracking` mode).
    pub fn practice_retry_attempt(&self) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let snap = guard
            .practice_mut()?
            .retry_attempt()
            .into_iter()
            .map(Into::into)
            .collect();
        guard.wall_clock = SessionWallClock::reset();
        guard.lifecycle.start_listening(0);
        Ok(snap)
    }

    /// Returns the active Practice session's authoritative 1-based attempt counter (works in
    /// both `Correction` and `Tracking` modes).
    pub fn practice_attempt(&self) -> Result<u32, BayaanError> {
        let guard = self.lock_state()?;
        Ok(guard.practice_ref()?.attempt())
    }

    /// Finalizes the active Practice session and returns the verdict (`Clean`/`Flagged`/`Partial`/`Other`/`Nothing`).
    pub fn finish_practice_session(&self) -> Result<FfiPracticeSummary, BayaanError> {
        let mut guard = self.lock_state()?;
        let summary = guard.practice_mut()?.finish().into();
        guard.lifecycle.stop();
        Ok(summary)
    }
}
