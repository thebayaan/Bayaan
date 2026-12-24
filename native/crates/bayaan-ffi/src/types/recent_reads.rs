//! Recent reading places in the mushaf.

use bayaan_db::RecentRead;

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRecentRead {
    /// `None` only for a place imported without one.
    pub surah_id: Option<u16>,
    pub page: u16,
    pub timestamp_ms: i64,
}

impl From<RecentRead> for FfiRecentRead {
    fn from(r: RecentRead) -> Self {
        Self {
            surah_id: r.surah_id,
            page: r.page,
            timestamp_ms: r.timestamp_ms,
        }
    }
}
