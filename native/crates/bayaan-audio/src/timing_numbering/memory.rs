//! Remembered rewayah per timing set.

use super::CanonicalRewayah;
use std::collections::BTreeMap;

// ── RewayahMemory (`timing-set-rewayah`) & TimingNumberingService ────────────

/// Persisted mapping of `rewayatId -> CanonicalRewayah` remembered across app launches
/// (`REWAYAH_MEMORY_STORAGE_ID = "timing-set-rewayah"`).
#[derive(Debug, Clone, Default)]
pub struct RewayahMemory {
    known: BTreeMap<String, CanonicalRewayah>,
}

impl RewayahMemory {
    pub fn new() -> Self {
        Self::default()
    }

    /// Loads remembered entries from a string map (e.g. MMKV or `UserDb` JSON), ignoring
    /// any invalid values not in the 20 canonical rewayah slugs.
    pub fn from_string_map(raw: &BTreeMap<String, String>) -> Self {
        let mut known = BTreeMap::new();
        for (k, v) in raw {
            if let Some(rw) = CanonicalRewayah::from_canonical_slug(v) {
                known.insert(k.clone(), rw);
            }
        }
        Self { known }
    }

    /// Exports remembered entries as canonical slug strings for persistence.
    pub fn to_string_map(&self) -> BTreeMap<String, String> {
        self.known
            .iter()
            .map(|(k, v)| (k.clone(), v.as_slug().to_owned()))
            .collect()
    }

    pub fn get(&self, rewayat_id: &str) -> Option<CanonicalRewayah> {
        self.known.get(rewayat_id).copied()
    }

    /// Updates memory for `rewayat_id`: `Some(rw)` remembers `rw`, `None` removes any stored entry.
    /// Returns `true` if the stored state actually changed (for dirty-write persistence).
    pub fn set(&mut self, rewayat_id: &str, rewayah: Option<CanonicalRewayah>) -> bool {
        let current = self.known.get(rewayat_id).copied();
        if current == rewayah {
            return false;
        }
        match rewayah {
            Some(rw) => {
                self.known.insert(rewayat_id.to_owned(), rw);
            }
            None => {
                self.known.remove(rewayat_id);
            }
        }
        true
    }

    pub fn clear(&mut self) {
        self.known.clear();
    }
}
