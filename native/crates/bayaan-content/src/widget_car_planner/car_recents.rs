//! CarPlay search recents, playback rate cycling and list paging.

use super::*;

/// Extracts the exact top-6 CarPlay Search tab recents from `snapshot.home.sections["jump-back-in"]`
/// (`CarTemplateBuilder.swift:searchRecent`).
pub fn car_search_recents(snapshot: &CarSnapshotDocument) -> Vec<CarItem> {
    snapshot
        .home
        .sections
        .iter()
        .find(|s| s.id == "jump-back-in")
        .map(|sec| {
            sec.items
                .iter()
                .take(CAR_SEARCH_RECENTS_LIMIT)
                .cloned()
                .collect()
        })
        .unwrap_or_default()
}

/// Bounded ring-buffer of capacity 6 (`CAR_SEARCH_RECENTS_LIMIT`) maintaining CarPlay Search
/// recents in most-recent-first order with deduplication by `CarItem.id`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CarSearchRecentsBuffer {
    items: VecDeque<CarItem>,
    capacity: usize,
}

impl Default for CarSearchRecentsBuffer {
    fn default() -> Self {
        Self::new()
    }
}

impl CarSearchRecentsBuffer {
    /// Creates an empty ring buffer with the canonical capacity of `6` (`CAR_SEARCH_RECENTS_LIMIT`).
    pub fn new() -> Self {
        Self::with_capacity(CAR_SEARCH_RECENTS_LIMIT)
    }

    /// Creates a ring buffer capped at `capacity.clamp(1, CAR_SEARCH_RECENTS_LIMIT)`.
    pub fn with_capacity(capacity: usize) -> Self {
        let cap = capacity.clamp(1, CAR_SEARCH_RECENTS_LIMIT);
        Self {
            items: VecDeque::with_capacity(cap),
            capacity: cap,
        }
    }

    /// Seeds the buffer from an ordered slice (most-recent first), deduplicating by `id`.
    pub fn from_items(items: &[CarItem]) -> Self {
        let mut buf = Self::new();
        for item in items.iter().take(CAR_SEARCH_RECENTS_LIMIT).rev() {
            buf.push(item.clone());
        }
        buf
    }

    /// Inserts `item` at the front, removing any prior duplicate by `id` and evicting the oldest
    /// item once length exceeds capacity (`6`).
    pub fn push(&mut self, item: CarItem) {
        self.items.retain(|existing| existing.id != item.id);
        self.items.push_front(item);
        while self.items.len() > self.capacity {
            let _ = self.items.pop_back();
        }
    }

    /// Removes an item by `id`, returning `true` if removed.
    pub fn remove(&mut self, id: &str) -> bool {
        let before = self.items.len();
        self.items.retain(|item| item.id != id);
        self.items.len() != before
    }

    pub fn clear(&mut self) {
        self.items.clear();
    }

    pub fn len(&self) -> usize {
        self.items.len()
    }

    pub fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    pub const fn capacity(&self) -> usize {
        self.capacity
    }

    /// Returns items in most-recent-first order.
    pub fn to_vec(&self) -> Vec<CarItem> {
        self.items.iter().cloned().collect()
    }
}

/// Cycles to the next supported CarPlay playback rate (`0.75 -> 1.0 -> 1.25 -> 1.5 -> 0.75`).
/// A rate the car does not offer (such as the phone's 2x) goes back to 1.
pub fn car_next_playback_rate(current: f64) -> f64 {
    CAR_PLAYBACK_RATES
        .iter()
        .position(|&r| (r - current).abs() < 0.01)
        .map_or(1.0, |idx| {
            CAR_PLAYBACK_RATES[(idx + 1) % CAR_PLAYBACK_RATES.len()]
        })
}

/// Pagination helper matching Android Auto `CarBrowseTree.kt:slice` (clamped at 500 items/page).
pub fn car_slice_page<T: Clone>(items: &[T], page: usize, page_size: usize) -> Vec<T> {
    if page_size == 0 {
        return Vec::new();
    }
    let from = page.saturating_mul(page_size);
    if from >= items.len() {
        return Vec::new();
    }
    let capped_size = page_size.min(CAR_MAX_PAGE_CHILDREN);
    let to = items.len().min(from.saturating_add(capped_size));
    items[from..to].to_vec()
}
