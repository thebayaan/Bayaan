//! `TimingNumberingService`: caches and resolution.

use super::{
    CanonicalRewayah, RawAyahTimestamp, RewayahMemory, RewayahVerseMapService,
    SurahNumberingCacheKey, SurahNumberingInput, TimingNumbering, TimingNumberingService,
    TimingSetClass, decide_surah_numbering,
};
use std::collections::HashMap;
use std::sync::Arc;

/// Maximum number of resolved per-surah [`TimingNumbering`] tables retained in memory
/// inside [`TimingNumberingService`] for O(log n) zero-allocation 20 Hz Follow-Along ticks.
const SURAH_NUMBERING_CACHE_CAP: usize = 16;

impl Default for TimingNumberingService {
    fn default() -> Self {
        Self::new()
    }
}

impl TimingNumberingService {
    pub fn new() -> Self {
        Self {
            verse_map: RewayahVerseMapService::new(),
            set_class_cache: HashMap::new(),
            retry_vote_at_ms: HashMap::new(),
            rewayah_memory: RewayahMemory::new(),
            resolved_rewayah_cache: HashMap::new(),
            numbering_cache: Vec::new(),
            generation: 0,
        }
    }

    pub fn with_verse_map(verse_map: RewayahVerseMapService) -> Self {
        Self {
            verse_map,
            ..Self::new()
        }
    }

    pub fn verse_map(&self) -> &RewayahVerseMapService {
        &self.verse_map
    }

    pub fn rewayah_memory(&self) -> &RewayahMemory {
        &self.rewayah_memory
    }

    pub fn rewayah_memory_mut(&mut self) -> &mut RewayahMemory {
        &mut self.rewayah_memory
    }

    /// Monotonic generation bumped by [`Self::reset`] so stale async votes record nothing.
    pub const fn generation(&self) -> u64 {
        self.generation
    }

    /// Looks up a previously built [`TimingNumbering`] in the bounded MRU cache, promoting
    /// hits to the front for O(1) active-surah access during 20 Hz playback ticks.
    pub fn get_cached_numbering(
        &mut self,
        key: &SurahNumberingCacheKey,
    ) -> Option<Arc<TimingNumbering>> {
        let pos = self.numbering_cache.iter().position(|(k, _)| k == key)?;
        if pos > 0 {
            let entry = self.numbering_cache.remove(pos);
            self.numbering_cache.insert(0, entry);
        }
        self.numbering_cache.first().map(|(_, v)| Arc::clone(v))
    }

    /// Inserts or replaces a resolved [`TimingNumbering`] in the bounded MRU cache.
    pub fn cache_numbering(
        &mut self,
        key: SurahNumberingCacheKey,
        numbering: Arc<TimingNumbering>,
    ) {
        if let Some(pos) = self.numbering_cache.iter().position(|(k, _)| k == &key) {
            self.numbering_cache.remove(pos);
        }
        self.numbering_cache.insert(0, (key, numbering));
        if self.numbering_cache.len() > SURAH_NUMBERING_CACHE_CAP {
            self.numbering_cache.truncate(SURAH_NUMBERING_CACHE_CAP);
        }
    }

    /// Evicts any cached [`TimingNumbering`] entries for `(rewayat_id, surah)`.
    pub fn invalidate_surah(&mut self, rewayat_id: &str, surah: u16) {
        self.numbering_cache
            .retain(|(k, _)| !(k.rewayat_id == rewayat_id && k.surah == surah));
    }

    /// Evicts any cached [`TimingNumbering`] entries for `rewayat_id`.
    pub fn invalidate_rewayat(&mut self, rewayat_id: &str) {
        self.numbering_cache
            .retain(|(k, _)| k.rewayat_id != rewayat_id);
    }

    /// Clears all cached [`TimingNumbering`] tables (e.g. on memory pressure or cache reload).
    pub fn clear_numbering_cache(&mut self) {
        self.numbering_cache.clear();
    }

    /// O(1) lookup of a cached catalog/memory-resolved rewayah for `rewayat_id` at `catalog_epoch`,
    /// avoiding `reciters` RwLock acquisition and catalog scans on 20 Hz Follow-Along ticks.
    pub fn get_cached_resolved_rewayah(
        &self,
        rewayat_id: &str,
        catalog_epoch: u64,
    ) -> Option<Option<CanonicalRewayah>> {
        let &(epoch, resolved) = self.resolved_rewayah_cache.get(rewayat_id)?;
        if epoch == catalog_epoch {
            Some(resolved)
        } else {
            None
        }
    }

    /// Caches the resolved canonical rewayah for `rewayat_id` at `catalog_epoch`.
    pub fn cache_resolved_rewayah(
        &mut self,
        rewayat_id: &str,
        catalog_epoch: u64,
        resolved: Option<CanonicalRewayah>,
    ) {
        self.resolved_rewayah_cache
            .insert(rewayat_id.to_owned(), (catalog_epoch, resolved));
    }

    /// Evicts any cached resolved rewayah entry for `rewayat_id`.
    pub fn invalidate_resolved_rewayah(&mut self, rewayat_id: &str) {
        self.resolved_rewayah_cache.remove(rewayat_id);
    }

    /// Resolves the canonical rewayah of a timing set (`TimingNumberingService.resolveReciterRewayah`):
    ///
    /// 1. When `catalog_name` is `Some(name)`: resolves via [`CanonicalRewayah::resolve_from_name`],
    ///    persists into [`RewayahMemory`] (removing if `None`), and returns it.
    /// 2. When `catalog_name` is `None` (not listed in catalog): returns `rewayah_memory.get(rewayat_id)`
    ///    ONLY when `catalog_loaded == true`; before catalog load returns `None` (never guesses).
    pub fn resolve_reciter_rewayah(
        &mut self,
        rewayat_id: &str,
        catalog_name: Option<&str>,
        catalog_loaded: bool,
    ) -> Option<CanonicalRewayah> {
        if let Some(name) = catalog_name {
            let resolved = CanonicalRewayah::resolve_from_name(name);
            self.rewayah_memory.set(rewayat_id, resolved);
            return resolved;
        }
        if catalog_loaded {
            self.rewayah_memory.get(rewayat_id)
        } else {
            None
        }
    }
}

impl TimingNumberingService {
    /// Returns a cached set-level verdict, or `Some(Unknown)` while a failed/timed-out vote
    /// is inside its `SET_CLASS_RETRY_AFTER_MS` cooldown window. Returns `None` when a vote is needed.
    pub fn known_set_class(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        now_ms: u64,
    ) -> Option<TimingSetClass> {
        let key = (rewayat_id.to_owned(), rewayah);
        if let Some(&verdict) = self.set_class_cache.get(&key) {
            return Some(verdict);
        }
        if let Some(&retry_at) = self.retry_vote_at_ms.get(&key) {
            if now_ms < retry_at {
                return Some(TimingSetClass::Unknown);
            }
            self.retry_vote_at_ms.remove(&key);
        }
        None
    }

    /// Resolves surah numbering synchronously without fetching additional surahs.
    ///
    /// Returns `None` ONLY when `decide_surah_numbering` requires a set-level vote that
    /// has neither a cached verdict nor an active retry cooldown.
    pub fn resolve_sync(
        &mut self,
        rewayat_id: &str,
        surah: u16,
        entries: &[RawAyahTimestamp],
        reciter_rewayah: Option<CanonicalRewayah>,
        now_ms: u64,
    ) -> Option<TimingNumbering> {
        let set_class = reciter_rewayah.and_then(|rw| self.known_set_class(rewayat_id, rw, now_ms));
        let decision = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah,
                surah,
                entries,
                set_class,
            },
            &self.verse_map,
        );
        if decision.needs_set_class {
            return None;
        }
        Some(TimingNumbering::create(
            surah,
            decision.mode,
            reciter_rewayah,
            decision.reason,
            entries,
            &self.verse_map,
        ))
    }
}

impl TimingNumberingService {
    /// Full resolution including the set-level vote when needed (`TimingNumberingService.resolve`).
    #[allow(clippy::too_many_arguments)]
    pub fn resolve_with_loader<H, L>(
        &mut self,
        rewayat_id: &str,
        surah: u16,
        entries: &[RawAyahTimestamp],
        reciter_rewayah: Option<CanonicalRewayah>,
        has_surah: H,
        load_surah: L,
        now_ms: u64,
    ) -> TimingNumbering
    where
        H: FnMut(u16) -> bool,
        L: FnMut(&str, u16) -> Option<Vec<RawAyahTimestamp>>,
    {
        if let Some(sync) = self.resolve_sync(rewayat_id, surah, entries, reciter_rewayah, now_ms) {
            return sync;
        }
        let set_class = match reciter_rewayah {
            Some(rw) => {
                self.get_set_class_with_loader(rewayat_id, rw, has_surah, load_surah, now_ms)
            }
            None => TimingSetClass::Unknown,
        };
        let decision = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah,
                surah,
                entries,
                set_class: Some(set_class),
            },
            &self.verse_map,
        );
        TimingNumbering::create(
            surah,
            decision.mode,
            reciter_rewayah,
            decision.reason,
            entries,
            &self.verse_map,
        )
    }

    /// Forgets all cached verdicts, retry windows, cached numberings, and remembered rewayat; bumps generation.
    pub fn reset(&mut self) {
        self.set_class_cache.clear();
        self.retry_vote_at_ms.clear();
        self.resolved_rewayah_cache.clear();
        self.numbering_cache.clear();
        self.generation = self.generation.wrapping_add(1);
        self.rewayah_memory.clear();
    }
}
