//! Set-level numbering votes over discriminating sample surahs.

use super::{
    CanonicalRewayah, RawAyahTimestamp, SET_CLASS_MIN_OBSERVATIONS, SET_CLASS_RETRY_AFTER_MS,
    SET_CLASS_SAMPLE_SIZE, TimingNumberingService, TimingSetClass, TimingSetVotes,
    classify_timing_set, get_timing_entry_stats, hafs_verse_count,
};
use bayaan_models::TOTAL_SURAHS;

impl TimingNumberingService {
    /// Selects up to [`SET_CLASS_SAMPLE_SIZE`] (5) smallest discriminating surahs for `rewayah`
    /// where `verse_count(rewayah, s) != hafs_verse_count(s)`, filtered by `has_surah(s)`.
    ///
    /// For Warsh/Qalun with full coverage, returns `[96, 99, 101, 106, 107]` (sorted by
    /// `(hafs_verse_count(s), s)` ascending — exact `TimingNumberingService.ts:402-410` parity).
    pub fn discriminating_sample_surahs<F>(
        &self,
        rewayah: CanonicalRewayah,
        mut has_surah: F,
    ) -> Vec<u16>
    where
        F: FnMut(u16) -> bool,
    {
        let mut candidates: Vec<u16> = Vec::new();
        for s in 1..=TOTAL_SURAHS {
            if let Some(r) = self.verse_map.verse_count(rewayah, s)
                && r != hafs_verse_count(s)
            {
                candidates.push(s);
            }
        }
        candidates.sort_by_key(|&s| (hafs_verse_count(s), s));

        let mut sample = Vec::with_capacity(SET_CLASS_SAMPLE_SIZE);
        for s in candidates {
            if sample.len() >= SET_CLASS_SAMPLE_SIZE {
                break;
            }
            if has_surah(s) {
                sample.push(s);
            }
        }
        sample
    }
}

impl TimingNumberingService {
    /// Attempts a set-level vote strictly from locally available sample surahs WITHOUT
    /// stamping the 5-minute retry cooldown when fewer than [`SET_CLASS_MIN_OBSERVATIONS`]
    /// local surahs exist (so online callers can still fetch missing discriminating surahs
    /// from CDN and finalize the vote cleanly).
    pub fn try_local_set_class_with_loader<H, L>(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        has_surah: H,
        mut load_surah: L,
        now_ms: u64,
    ) -> Option<TimingSetClass>
    where
        H: FnMut(u16) -> bool,
        L: FnMut(&str, u16) -> Option<Vec<RawAyahTimestamp>>,
    {
        if let Some(known) = self.known_set_class(rewayat_id, rewayah, now_ms) {
            return Some(known);
        }
        let generation = self.generation;
        let sample = self.discriminating_sample_surahs(rewayah, has_surah);
        let mut results: Vec<(u16, Vec<RawAyahTimestamp>)> = Vec::with_capacity(sample.len());
        for s in sample {
            if let Some(entries) = load_surah(rewayat_id, s)
                && !entries.is_empty()
            {
                results.push((s, entries));
            }
        }
        let votes = self.tally_vote_samples(rewayah, &results);
        let verdict = classify_timing_set(votes, SET_CLASS_MIN_OBSERVATIONS)?;
        let key = (rewayat_id.to_owned(), rewayah);
        if generation == self.generation {
            self.retry_vote_at_ms.remove(&key);
            self.set_class_cache.insert(key, verdict);
            self.invalidate_rewayat(rewayat_id);
        }
        Some(verdict)
    }

    /// Returns discriminating sample surahs for `(rewayat_id, rewayah)` that are NOT yet
    /// present locally, consulting `catalog_has_surah` for partial reciters (`MAJOR-4`), or an
    /// empty vector if the set class is already known or inside an active retry cooldown.
    pub fn missing_discriminating_sample_surahs<C, H>(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        catalog_has_surah: C,
        mut has_local_surah: H,
        now_ms: u64,
    ) -> Vec<u16>
    where
        C: FnMut(u16) -> bool,
        H: FnMut(u16) -> bool,
    {
        if self.known_set_class(rewayat_id, rewayah, now_ms).is_some() {
            return Vec::new();
        }
        self.discriminating_sample_surahs(rewayah, catalog_has_surah)
            .into_iter()
            .filter(|&s| !has_local_surah(s))
            .collect()
    }

    /// Runs the set-level vote using a synchronous/local surah loader (e.g. local SQLite or
    /// fixture map) and caches the verdict (or retry cooldown on failure).
    pub fn get_set_class_with_loader<H, L>(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        has_surah: H,
        mut load_surah: L,
        now_ms: u64,
    ) -> TimingSetClass
    where
        H: FnMut(u16) -> bool,
        L: FnMut(&str, u16) -> Option<Vec<RawAyahTimestamp>>,
    {
        if let Some(known) = self.known_set_class(rewayat_id, rewayah, now_ms) {
            return known;
        }
        let generation = self.generation;
        let sample = self.discriminating_sample_surahs(rewayah, has_surah);
        let mut results: Vec<(u16, Vec<RawAyahTimestamp>)> = Vec::with_capacity(sample.len());
        for s in sample {
            if let Some(entries) = load_surah(rewayat_id, s)
                && !entries.is_empty()
            {
                results.push((s, entries));
            }
        }
        self.record_vote_samples(rewayat_id, rewayah, &results, generation, now_ms)
    }

    /// Finalizes an in-flight or background set-level vote using locally cached sample surahs.
    ///
    /// Unlike [`Self::get_set_class_with_loader`], this method short-circuits ONLY when
    /// `set_class_cache` already holds a conclusive session verdict — NEVER on an active
    /// `retry_vote_at_ms` cooldown (`MAJOR-1`, matching `origin/develop`
    /// `TimingNumberingService.ts:360-391, 430-439`):
    /// - When `timed_out` is `true`, stamps the 5-minute retry cooldown (`retry_vote_at_ms`)
    ///   without prematurely tallying incomplete downloads, so concurrent/subsequent loads see
    ///   `known_set_class == Some(TimingSetClass::Unknown)` and do not launch duplicate network
    ///   votes.
    /// - When the background downloads finish (`timed_out == false`), reads the newly cached
    ///   discriminating sample surahs and calls [`Self::record_vote_samples`]:
    ///   - If `>= SET_CLASS_MIN_OBSERVATIONS` agree, clears `retry_vote_at_ms`, caches the
    ///     conclusive verdict in `set_class_cache`, and invalidates cached per-surah numberings.
    ///   - If `< SET_CLASS_MIN_OBSERVATIONS` are available (e.g. offline/network failure),
    ///     stamps/retains `retry_vote_at_ms` so repeated failures remain throttled for 5 minutes.
    pub fn complete_vote_with_loader<H, L>(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        has_surah: H,
        mut load_surah: L,
        timed_out: bool,
        now_ms: u64,
    ) -> TimingSetClass
    where
        H: FnMut(u16) -> bool,
        L: FnMut(&str, u16) -> Option<Vec<RawAyahTimestamp>>,
    {
        let key = (rewayat_id.to_owned(), rewayah);
        if let Some(&verdict) = self.set_class_cache.get(&key) {
            return verdict;
        }
        let generation = self.generation;
        if timed_out {
            self.remember_failed_vote(key, generation, now_ms);
            return TimingSetClass::Unknown;
        }
        let sample = self.discriminating_sample_surahs(rewayah, has_surah);
        let mut results: Vec<(u16, Vec<RawAyahTimestamp>)> = Vec::with_capacity(sample.len());
        for s in sample {
            if let Some(entries) = load_surah(rewayat_id, s)
                && !entries.is_empty()
            {
                results.push((s, entries));
            }
        }
        self.record_vote_samples(rewayat_id, rewayah, &results, generation, now_ms)
    }

    fn tally_vote_samples(
        &self,
        rewayah: CanonicalRewayah,
        samples: &[(u16, Vec<RawAyahTimestamp>)],
    ) -> TimingSetVotes {
        let mut votes = TimingSetVotes::default();
        for (surah, entries) in samples {
            if entries.is_empty() {
                continue;
            }
            let stats = get_timing_entry_stats(entries);
            if stats.contiguous && stats.count == hafs_verse_count(*surah) {
                votes.hafs += 1;
            } else if stats.contiguous
                && self.verse_map.verse_count(rewayah, *surah) == Some(stats.count)
            {
                votes.riwayah += 1;
            } else {
                votes.neither += 1;
            }
        }
        votes
    }

    /// Evaluates sampled discriminating surahs, tallies votes, and records either a session
    /// verdict or a retry cooldown (ignoring stale votes started before [`Self::reset`]).
    pub fn record_vote_samples(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        samples: &[(u16, Vec<RawAyahTimestamp>)],
        generation: u64,
        now_ms: u64,
    ) -> TimingSetClass {
        let votes = self.tally_vote_samples(rewayah, samples);

        let key = (rewayat_id.to_owned(), rewayah);
        match classify_timing_set(votes, SET_CLASS_MIN_OBSERVATIONS) {
            None => {
                self.remember_failed_vote(key, generation, now_ms);
                TimingSetClass::Unknown
            }
            Some(verdict) => {
                if generation == self.generation {
                    self.retry_vote_at_ms.remove(&key);
                    self.set_class_cache.insert(key, verdict);
                    self.invalidate_rewayat(rewayat_id);
                }
                verdict
            }
        }
    }

    /// Records a timed-out vote so callers immediately get `Unknown` for `SET_CLASS_RETRY_AFTER_MS`
    /// while a background vote can still later record a conclusive verdict via [`Self::record_vote_samples`].
    pub fn record_vote_timeout(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        generation: u64,
        now_ms: u64,
    ) {
        self.remember_failed_vote((rewayat_id.to_owned(), rewayah), generation, now_ms);
    }
}

impl TimingNumberingService {
    fn remember_failed_vote(
        &mut self,
        key: (String, CanonicalRewayah),
        generation: u64,
        now_ms: u64,
    ) {
        if generation != self.generation || self.set_class_cache.contains_key(&key) {
            return;
        }
        self.retry_vote_at_ms
            .insert(key, now_ms.saturating_add(SET_CLASS_RETRY_AFTER_MS));
    }
}
