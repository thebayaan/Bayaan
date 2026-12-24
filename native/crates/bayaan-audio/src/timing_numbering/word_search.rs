//! Word-level timing segments and word search.

use serde::{Deserialize, Serialize};

/// Word-level timing segment inside an ayah (1-based word position, sorted by `timestamp_from_ms`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct WordTimingSegment {
    pub word_position: u16,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
}

/// O(log n) binary search for the active word segment containing `position_ms`.
///
/// Expects `segments` sorted ascending by `timestamp_from_ms`. Returns `None` when empty,
/// before the first word's `timestamp_from_ms`, or after the matched word's `timestamp_to_ms`.
pub fn binary_search_word(
    segments: &[WordTimingSegment],
    position_ms: u64,
) -> Option<&WordTimingSegment> {
    let first = segments.first()?;
    if position_ms < first.timestamp_from_ms {
        return None;
    }
    let idx = segments.partition_point(|w| w.timestamp_from_ms <= position_ms);
    let candidate = segments.get(idx.saturating_sub(1))?;
    if candidate.timestamp_to_ms > candidate.timestamp_from_ms
        && position_ms >= candidate.timestamp_to_ms
    {
        return None;
    }
    Some(candidate)
}
