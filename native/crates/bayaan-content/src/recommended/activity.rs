//! Continue Reading, Recent Activity and Pinned item models and their helpers.

use bayaan_db::ListeningHistoryEntry;
use bayaan_quran::SURAH_ENTRIES;
use serde::{Deserialize, Serialize};

// ── Continue Reading, Recent Activity & Pinned Items ────────────────────────

/// Resolved Continue Reading state for Home / Surahs hero (`utils/quranPages.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ContinueReadingState {
    pub surah_id: u16,
    pub surah_name: String,
    pub surah_name_arabic: String,
    pub ayah: Option<u16>,
    pub page: u16,
    pub juz: u8,
    pub updated_at_ms: i64,
}

/// Active Adhkar playback session summary surfaced as the leading tile of `"continue-listening"`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ActiveAdhkarSessionSummary {
    pub list_id: String,
    pub list_title: String,
    pub dhikr_id: String,
    pub current_index: usize,
    pub total_items: usize,
    pub is_playing: bool,
}

impl ActiveAdhkarSessionSummary {
    /// Progress fraction `(current_index + 1) / total_items` matching `AdhkarSessionCard.tsx`.
    pub fn progress_fraction(&self) -> f64 {
        if self.total_items == 0 {
            0.0
        } else {
            ((self.current_index + 1) as f64 / self.total_items as f64).clamp(0.0, 1.0)
        }
    }

    /// Remaining dhikr count `total_items - current_index - 1` matching `AdhkarSessionCard.tsx`.
    pub fn remaining_items(&self) -> usize {
        self.total_items
            .saturating_sub(self.current_index.saturating_add(1))
    }
}

/// Enriched recent-listening card item (`RecentReciterCard.tsx`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HomeRecentActivityItem {
    pub entry: ListeningHistoryEntry,
    pub remaining_label: String,
    pub progress_fraction: f64,
}

/// Kind of pinned quick-access item surfaced on Home.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum HomePinnedKind {
    ActiveAdhkarSession,
    ReadingBookmark,
    SavedAdhkarCollection,
    Custom,
}

/// Pinned / quick-resume item surfaced on Home.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomePinnedItem {
    pub id: String,
    pub kind: HomePinnedKind,
    pub title: String,
    pub subtitle: Option<String>,
    pub route: String,
}

/// Completed-surah listening context used for situational `"now:upnext"` pick generation.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LastCompletedRecitation {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_id: u16,
    pub available_surah_ids: Vec<u16>,
}

/// Exact Continue Reading surah resolution matching `utils/quranPages.ts:46-60` (`getLastReadSurah`):
/// prefers `saved_surah_id` (when valid `1..=114`), otherwise returns the last surah whose
/// `start_page <= page` (fixes mid-page surah starts like Ya-Sin).
pub fn last_read_surah_for_page(page: u16, saved_surah_id: Option<u16>) -> u16 {
    if let Some(id) = saved_surah_id
        && (1..=114).contains(&id)
    {
        return id;
    }
    let clamped = page.clamp(1, 604);
    let mut last_started = 1u16;
    for entry in &SURAH_ENTRIES {
        if entry.start_page <= clamped {
            last_started = entry.id;
        }
    }
    last_started
}

/// Validates a listening history entry against corruption (`components/RecitersView.tsx:527-538`).
pub fn is_valid_recent_track(entry: &ListeningHistoryEntry) -> bool {
    if entry.is_user_upload {
        entry
            .user_recitation_id
            .as_deref()
            .is_some_and(|id| !id.trim().is_empty())
    } else {
        !entry.reciter_id.trim().is_empty()
            && entry.surah_number.is_some_and(|s| (1..=114).contains(&s))
    }
}

/// Formats remaining playback duration matching `components/cards/RecentReciterCard.tsx:146-177`.
pub fn format_remaining_time(remaining_seconds: f64, effective_duration_seconds: f64) -> String {
    if !effective_duration_seconds.is_finite() || effective_duration_seconds <= 0.0 {
        return "—".to_owned();
    }
    if !remaining_seconds.is_finite() || remaining_seconds <= 0.0 {
        return "0s".to_owned();
    }
    if remaining_seconds < 60.0 {
        let secs = remaining_seconds.ceil().max(1.0) as u64;
        return format!("{secs}s");
    }
    let total_minutes = (remaining_seconds / 60.0).round() as u64;
    if total_minutes < 60 {
        format!("{total_minutes}m")
    } else {
        let hours = ((total_minutes as f64) / 60.0).round().max(1.0) as u64;
        format!("{hours}h")
    }
}
