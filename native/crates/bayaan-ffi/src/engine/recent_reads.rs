//! The "Recent reads" places of the mushaf search view.
//!
//! No event is emitted: no data domain covers them, and each change returns the new list.

use bayaan_db::RecentRead;
use bayaan_models::BayaanError;

use crate::engine::BayaanEngine;
use crate::types::FfiRecentRead;

fn to_ffi(reads: Vec<RecentRead>) -> Vec<FfiRecentRead> {
    reads.into_iter().map(Into::into).collect()
}

#[uniffi::export]
impl BayaanEngine {
    /// Lists the recent reading places, the active one first.
    pub fn list_recent_reads(&self) -> Result<Vec<FfiRecentRead>, BayaanError> {
        self.user_db.list_recent_reads().map(to_ffi)
    }

    /// Moves the active reading place; call when a page settles.
    pub fn update_active_read(
        &self,
        surah_id: u16,
        page: u16,
        now_ms: i64,
    ) -> Result<Vec<FfiRecentRead>, BayaanError> {
        self.user_db
            .update_active_read(surah_id, page, now_ms)
            .map(to_ffi)
    }

    /// Starts a new reading place; call on a jump, and when the mushaf opens at a page.
    pub fn start_recent_read(
        &self,
        surah_id: u16,
        page: u16,
        now_ms: i64,
    ) -> Result<Vec<FfiRecentRead>, BayaanError> {
        self.user_db
            .start_recent_read(surah_id, page, now_ms)
            .map(to_ffi)
    }

    /// Goes back to the place at `index` of [`Self::list_recent_reads`], moving it to the front.
    pub fn resume_recent_read(
        &self,
        index: u32,
        now_ms: i64,
    ) -> Result<Vec<FfiRecentRead>, BayaanError> {
        let index = usize::try_from(index).unwrap_or(usize::MAX);
        self.user_db.resume_recent_read(index, now_ms).map(to_ffi)
    }

    /// Forgets all recent reading places.
    pub fn clear_recent_reads(&self) -> Result<(), BayaanError> {
        self.user_db.clear_recent_reads()
    }
}
