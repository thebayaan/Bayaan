//! Interruptions, holds and the silence watchdog.

use bayaan_models::BayaanError;

use super::engine::FfiHifzEngine;
use super::{FfiHifzLifecycleState, FfiHifzStopReason};

#[uniffi::export]
impl FfiHifzEngine {
    pub fn on_interruption_began(&self, now_ms: u64) -> Result<bool, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        Ok(guard.lifecycle.on_interruption_began(now_ms))
    }

    pub fn on_interruption_ended(
        &self,
        now_ms: u64,
        mic_resumed: bool,
    ) -> Result<Option<FfiHifzStopReason>, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        Ok(guard
            .lifecycle
            .on_interruption_ended(now_ms, mic_resumed)
            .map(Into::into))
    }

    pub fn hold_session(&self) -> Result<bool, BayaanError> {
        let mut guard = self.lock_state()?;
        Ok(guard.lifecycle.hold())
    }

    pub fn release_session(&self, now_ms: u64) -> Result<bool, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        Ok(guard.lifecycle.release(now_ms))
    }

    pub fn check_watchdog(&self, now_ms: u64) -> Result<Option<FfiHifzStopReason>, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        Ok(guard.lifecycle.check_watchdog(now_ms).map(Into::into))
    }

    pub fn session_lifecycle_state(&self) -> Result<FfiHifzLifecycleState, BayaanError> {
        let guard = self.lock_state()?;
        Ok(guard.lifecycle.state().into())
    }
}
