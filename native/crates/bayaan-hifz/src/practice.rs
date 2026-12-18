//! Targeted Ayah Practice streaming engine (`PracticeService.ts`, `practice/judge.ts`,
//! `practice/types.ts`, and `flags.ts` parity).
//!
//! Supports both `Correction` (`structural: true`, with word-level + skipped-ayah + look-alike
//! similar-verse structural correction flags and Ayah retry loops) and `Tracking`
//! (`structural: false`, whole-Quran identification against `accept` / `expected` targets),
//! using the exact same 16 kHz PCM -> fbank -> `drain_tail_windows` -> CTC pipeline.

use std::collections::{HashMap, HashSet};
use std::sync::Arc;

use crate::aligner::{AlignEvent, Aligner, AlignerConfig, MistakeKind, WordStatus};
use crate::ctc::{CtcDecoder, DecodedToken};
use crate::engine::{AudioFrontend, PcmStep};
use crate::identify::{
    AyahIdentifyEngine, IdentifyConfig, IdentifyIndex, IdentifyWordProgress, TilawaEngineVersion,
};
use crate::reference::ReferenceIndex;
use crate::session::{HifzMode, HifzSession, WordState};

/// Listening this long without placing anything ends the practice take (`PracticeService.ts`).
pub const PRACTICE_TIMEOUT_MS: u64 = 25_000;
/// Maximum duration of any practice take (`PracticeService.ts`: 3 minutes).
pub const PRACTICE_MAX_MS: u64 = 3 * 60 * 1_000;
/// Grace period after completing the final expected ayah before stopping (`PracticeService.ts`).
pub const COMPLETE_GRACE_MS: u64 = 1_200;

/// Practice target mode (`practice/types.ts::PracticeTarget['mode']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum PracticeMode {
    /// Checks the expected passage with `structural: true` correction flags.
    #[default]
    Correction,
    /// Only places what was recited (quiz / tracking drills).
    Tracking,
}

/// Final verdict of a practice take (`practice/types.ts::PracticeOutcome`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PracticeOutcome {
    Clean,
    Flagged,
    Partial,
    Other,
    Nothing,
}

/// Reason a practice take should automatically stop (`PracticeService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PracticeStopReason {
    NotFound,
    Completed,
    User,
}

/// Origin of a structural or word correction flag (`take.ts::TakeFlag['source']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum PracticeCorrectionSource {
    AyahOrder,
    SimilarVerse,
    Word,
}

impl PracticeCorrectionSource {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::AyahOrder => "ayah_order",
            Self::SimilarVerse => "similar_verse",
            Self::Word => "word",
        }
    }
}

/// Engine correction issue kind (`take.ts::TakeFlag['kind']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum PracticeCorrectionKind {
    PossibleSkippedAyah,
    PossibleOmission,
    PossibleSubstitution,
}

impl PracticeCorrectionKind {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::PossibleSkippedAyah => "possible_skipped_ayah",
            Self::PossibleOmission => "possible_omission",
            Self::PossibleSubstitution => "possible_substitution",
        }
    }
}

/// Shown correction flag (`flags.ts::ShownFlag` + `take.ts::TakeFlag`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PracticeCorrectionFlag {
    pub kind: PracticeCorrectionKind,
    /// UI-facing flag kind (`"skippedAyah" | "skippedWord" | "similarAyah" | "differentWord"`).
    pub shown_kind: String,
    pub surah: u16,
    pub ayah: u16,
    /// 0-based word index (`0` for ayah-level kinds `skippedAyah` / `similarAyah`).
    pub word: u16,
    pub total_words: u16,
    pub source: PracticeCorrectionSource,
    /// Stable dismissal key (`"<shown_kind>:<surah>:<ayah>:<word>"` matching `flags.ts::flagKey`).
    pub key: String,
}

impl PracticeCorrectionFlag {
    /// Constructs a canonical shown flag matching `flags.ts::toShownFlag`.
    #[must_use]
    pub fn build(
        kind: PracticeCorrectionKind,
        source: PracticeCorrectionSource,
        surah: u16,
        ayah: u16,
        word: u16,
        total_words: u16,
    ) -> Self {
        let shown_kind = match kind {
            PracticeCorrectionKind::PossibleSkippedAyah => "skippedAyah",
            PracticeCorrectionKind::PossibleOmission => "skippedWord",
            PracticeCorrectionKind::PossibleSubstitution => match source {
                PracticeCorrectionSource::SimilarVerse => "similarAyah",
                _ => "differentWord",
            },
        };
        let ayah_level = shown_kind == "skippedAyah" || shown_kind == "similarAyah";
        let normalized_word = if ayah_level { 0 } else { word };
        let key = format!("{shown_kind}:{surah}:{ayah}:{normalized_word}");
        Self {
            kind,
            shown_kind: shown_kind.to_owned(),
            surah,
            ayah,
            word: normalized_word,
            total_words,
            source,
            key,
        }
    }
}

/// What a practice take asks the reader to recite (`practice/types.ts::PracticeTarget`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PracticeTarget {
    /// Expected passage start `(surah, ayah)` (required for `Correction` mode; optional for `Tracking`).
    pub from: Option<(u16, u16)>,
    /// Expected passage end `(surah, ayah)` inclusive (defaults to `from` when `None`).
    pub to: Option<(u16, u16)>,
    /// `Correction` (`structural: true`) vs `Tracking` (`structural: false`).
    pub mode: PracticeMode,
    /// Tracking targets: accepted `(surah, ayah)` pairs. Empty means use `from..=to`.
    pub accept: Vec<(u16, u16)>,
    /// Timeout (ms) before ending as `Nothing` if nothing was placed (default `25_000`).
    pub timeout_ms: u64,
    /// Stable flag keys (`flags.ts::flagKey`) previously dismissed by the reader.
    pub dismissed_flag_keys: Vec<String>,
    /// Tilawa engine contract version (`V1` default).
    pub engine_version: TilawaEngineVersion,
}

impl Default for PracticeTarget {
    fn default() -> Self {
        Self {
            from: None,
            to: None,
            mode: PracticeMode::Correction,
            accept: Vec::new(),
            timeout_ms: PRACTICE_TIMEOUT_MS,
            dismissed_flag_keys: Vec::new(),
            engine_version: TilawaEngineVersion::V1,
        }
    }
}

/// Incremental update emitted by [`PracticeEngine::push_ctc_logits`].
#[derive(Debug, Clone, PartialEq)]
pub struct PracticeUpdate {
    /// Passage word state diffs (populated in `Correction` mode).
    pub word_updates: Vec<WordState>,
    /// Currently tracked `(surah, ayah)`.
    pub current: Option<(u16, u16)>,
    /// Word-level cursor progress (`word_progress` event parity).
    pub word_progress: Option<IdentifyWordProgress>,
    /// Newly completed ayahs `(surah, ayah, confidence)` (`verse_match` parity).
    pub verse_matches: Vec<(u16, u16, f32)>,
    /// Newly emitted structural or word correction flags (`structural: correction` parity).
    pub new_flags: Vec<PracticeCorrectionFlag>,
    /// 1-based retry attempt counter.
    pub attempt: u32,
    /// Whether the `COMPLETE_GRACE_MS` (1.2s) end-of-target countdown has started.
    pub completed_grace_started: bool,
    /// Set when timeout, cap, or completion grace advises stopping the session.
    pub should_stop_reason: Option<PracticeStopReason>,
    pub elapsed_ms: u64,
}

/// Final verdict & summary returned by [`PracticeEngine::finish`].
#[derive(Debug, Clone, PartialEq)]
pub struct PracticeSummary {
    pub outcome: PracticeOutcome,
    pub flags: Vec<PracticeCorrectionFlag>,
    pub recited: Vec<(u16, u16, f32)>,
    pub attempt: u32,
    pub total_words: u32,
    pub correct_words: u32,
    pub accuracy_percent: f32,
    pub listened_ms: u64,
    pub engine_version: TilawaEngineVersion,
}

/// Pure verdict function ported 1:1 from `develop-ref/services/recitation/practice/judge.ts`.
#[must_use]
pub fn judge_practice(
    wanted_ayat: &[(u16, u16)],
    accept_any: bool,
    recited: &[(u16, u16, f32)],
    flags: &[PracticeCorrectionFlag],
    dismissed: &HashSet<String>,
) -> (PracticeOutcome, Vec<PracticeCorrectionFlag>) {
    let mut by_key: HashMap<String, PracticeCorrectionFlag> = HashMap::new();
    for flag in flags {
        if !dismissed.contains(&flag.key) {
            by_key.insert(flag.key.clone(), flag.clone());
        }
    }
    let mut shown: Vec<PracticeCorrectionFlag> = by_key.into_values().collect();
    shown.sort_by_key(|a| (a.surah, a.ayah, a.word));

    if recited.is_empty() && shown.is_empty() {
        return (PracticeOutcome::Nothing, shown);
    }

    let wanted: HashSet<(u16, u16)> = wanted_ayat.iter().copied().collect();
    let heard: HashSet<(u16, u16)> = recited.iter().map(|&(s, a, _)| (s, a)).collect();
    let hits = heard.iter().filter(|k| wanted.contains(k)).count();

    if hits == 0 && shown.is_empty() {
        return (PracticeOutcome::Other, shown);
    }
    if !shown.is_empty() {
        return (PracticeOutcome::Flagged, shown);
    }
    let complete = if accept_any {
        hits > 0
    } else {
        !wanted.is_empty() && hits == wanted.len()
    };
    let outcome = if complete {
        PracticeOutcome::Clean
    } else {
        PracticeOutcome::Partial
    };
    (outcome, shown)
}

/// Stateful streaming Ayah Practice engine (`PracticeService.ts` parity).
#[derive(Debug)]
pub struct PracticeEngine {
    reference: Arc<ReferenceIndex>,
    target: PracticeTarget,
    wanted_ayat: Vec<(u16, u16)>,
    dismissed: HashSet<String>,
    frontend: AudioFrontend,
    ctc: CtcDecoder,
    tok_scratch: Vec<DecodedToken>,
    ev_scratch: Vec<AlignEvent>,
    /// Passage aligner + session active in `Correction` mode (`structural: true`).
    aligner: Option<Aligner>,
    session: Option<HifzSession>,
    /// Whole-Quran identifier for `Tracking` mode AND for `similar_verse` detection in `Correction`.
    identifier: AyahIdentifyEngine,
    attempt: u32,
    placed: bool,
    current: Option<(u16, u16)>,
    recited: Vec<(u16, u16, f32)>,
    flags: Vec<PracticeCorrectionFlag>,
    target_completed_at_ms: Option<u64>,
    should_stop_reason: Option<PracticeStopReason>,
}

impl PracticeEngine {
    /// Starts a practice session for `target`.
    ///
    /// Returns `None` if `Correction` mode specifies an invalid or missing expected passage.
    #[must_use]
    pub fn new(
        reference: Arc<ReferenceIndex>,
        index: Arc<IdentifyIndex>,
        target: PracticeTarget,
    ) -> Option<Self> {
        let mut wanted_ayat = Vec::new();
        let (aligner, session) = if let Some(from) = target.from {
            let to = target.to.unwrap_or(from);
            let (first_global, end_global) = reference.passage_range(from, to)?;
            let start_idx = reference.ayah_index(from.0, from.1)?;
            let end_idx = reference.ayah_index(to.0, to.1)?;
            for idx in start_idx..=end_idx {
                if let Some((s, a, _, _)) = reference.ayah_meta(idx) {
                    wanted_ayat.push((s, a));
                }
            }
            if target.mode == PracticeMode::Correction {
                let aligner = Aligner::new(
                    Arc::clone(&reference),
                    first_global,
                    end_global,
                    AlignerConfig::default(),
                );
                let session =
                    HifzSession::new(&reference, first_global, end_global, HifzMode::HideAll);
                (Some(aligner), Some(session))
            } else {
                (None, None)
            }
        } else if target.mode == PracticeMode::Correction {
            return None;
        } else {
            (None, None)
        };

        if !target.accept.is_empty() {
            wanted_ayat = target.accept.clone();
        }

        let dismissed: HashSet<String> = target.dismissed_flag_keys.iter().cloned().collect();
        let id_cfg = IdentifyConfig {
            hint: target.from,
            timeout_ms: target.timeout_ms,
            engine_version: target.engine_version,
        };
        let identifier = AyahIdentifyEngine::new(Arc::clone(&reference), index, id_cfg);

        Some(Self {
            reference,
            target,
            wanted_ayat,
            dismissed,
            frontend: AudioFrontend::new(),
            ctc: CtcDecoder::new(),
            tok_scratch: Vec::with_capacity(64),
            ev_scratch: Vec::with_capacity(32),
            aligner,
            session,
            identifier,
            attempt: 1,
            placed: false,
            current: None,
            recited: Vec::new(),
            flags: Vec::new(),
            target_completed_at_ms: None,
            should_stop_reason: None,
        })
    }

    fn effective_timeout_ms(&self) -> u64 {
        if self.target.timeout_ms == 0 {
            PRACTICE_TIMEOUT_MS
        } else {
            self.target.timeout_ms
        }
    }

    fn compute_stop_reason(&self, now_ms: u64) -> Option<PracticeStopReason> {
        if let Some(done_at) = self.target_completed_at_ms
            && now_ms.saturating_sub(done_at) >= COMPLETE_GRACE_MS
        {
            Some(PracticeStopReason::Completed)
        } else if now_ms >= PRACTICE_MAX_MS {
            Some(PracticeStopReason::Completed)
        } else if !self.placed && now_ms >= self.effective_timeout_ms() {
            Some(PracticeStopReason::NotFound)
        } else {
            None
        }
    }

    /// Non-`None` once silence timeout (`PRACTICE_TIMEOUT_MS`), completion grace
    /// (`COMPLETE_GRACE_MS`), or maximum duration (`PRACTICE_MAX_MS`) has been reached.
    #[must_use]
    pub fn should_stop_reason(&self) -> Option<PracticeStopReason> {
        self.should_stop_reason
    }

    /// Returns `true` when the practice session timed out (`PRACTICE_TIMEOUT_MS`) without placing
    /// any recitation.
    #[must_use]
    pub fn is_timed_out(&self) -> bool {
        self.should_stop_reason == Some(PracticeStopReason::NotFound)
    }

    /// Current 1-based retry attempt number.
    #[must_use]
    pub fn attempt(&self) -> u32 {
        self.attempt
    }

    /// Snapshot of expected passage words (empty in `Tracking` mode).
    #[must_use]
    pub fn snapshot(&self) -> Vec<WordState> {
        self.session
            .as_ref()
            .map(HifzSession::snapshot)
            .unwrap_or_default()
    }

    /// Current audio clock in ms.
    #[must_use]
    pub fn audio_clock_ms(&self) -> u64 {
        self.frontend.audio_clock_ms()
    }

    /// Current tracked `(surah, ayah, word_in_ayah)` location, if placed.
    #[must_use]
    pub fn current_verse_location(&self) -> Option<(u16, u16, u16)> {
        if let Some(ref s) = self.session
            && let Some(loc) = s.current_verse_location()
        {
            return Some(loc);
        }
        self.identifier
            .current_verse_location()
            .or_else(|| self.current.map(|(s, a)| (s, a, 0)))
    }

    /// Starts a fresh retry attempt on the same [`PracticeTarget`], preserving the incremented
    /// attempt counter and returning the fresh passage word snapshot.
    pub fn retry_attempt(&mut self) -> Vec<WordState> {
        self.attempt = self.attempt.saturating_add(1);
        self.frontend.reset();
        self.ctc.reset();
        self.tok_scratch.clear();
        self.ev_scratch.clear();
        self.identifier.reset();
        self.placed = false;
        self.current = None;
        self.recited.clear();
        self.flags.clear();
        self.target_completed_at_ms = None;
        self.should_stop_reason = None;

        if self.target.mode == PracticeMode::Correction
            && let Some(from) = self.target.from
        {
            let to = self.target.to.unwrap_or(from);
            if let Some((first_global, end_global)) = self.reference.passage_range(from, to) {
                self.aligner = Some(Aligner::new(
                    Arc::clone(&self.reference),
                    first_global,
                    end_global,
                    AlignerConfig::default(),
                ));
                self.session = Some(HifzSession::new(
                    &self.reference,
                    first_global,
                    end_global,
                    HifzMode::HideAll,
                ));
            }
        }
        self.snapshot()
    }

    /// Pushes 16 kHz mono `i16` PCM samples and returns Tilawa `[1, 45, 80]` fbank windows.
    ///
    /// Also enforces `PRACTICE_TIMEOUT_MS` (default 25 s), `COMPLETE_GRACE_MS`, and
    /// `PRACTICE_MAX_MS` on continuous silence when VAD emits zero Tilawa windows.
    pub fn push_pcm(&mut self, pcm: &[i16]) -> PcmStep {
        let fe = self.frontend.push_pcm(pcm);
        let now_ms = self.frontend.audio_clock_ms();
        let mut word_updates = Vec::new();
        if fe.triggered_pause
            && let (Some(aligner), Some(session)) = (self.aligner.as_mut(), self.session.as_mut())
        {
            self.ev_scratch.clear();
            aligner.on_pause(&mut self.ev_scratch);
            session.apply(&self.ev_scratch, now_ms, &mut word_updates);
            if !word_updates.is_empty() {
                let snap = session.snapshot();
                let mut per_ayah: Vec<(u16, u16, usize, usize, Vec<u16>)> = Vec::new();
                for w in &snap {
                    let entry = match per_ayah.last_mut() {
                        Some(e) if e.0 == w.surah && e.1 == w.ayah => e,
                        _ => {
                            per_ayah.push((w.surah, w.ayah, 0, 0, Vec::new()));
                            let last = per_ayah.len() - 1;
                            &mut per_ayah[last]
                        }
                    };
                    entry.2 += 1;
                    if w.status == WordStatus::Revealed {
                        entry.3 += 1;
                        entry.4.push(w.word_in_ayah);
                    }
                }
                for &(s, a, total, revealed, ref indices) in &per_ayah {
                    if !indices.is_empty() {
                        self.placed = true;
                        self.current = Some((s, a));
                    }
                    let complete = total > 0
                        && (revealed == total
                            || (revealed * 4 >= total * 3
                                && indices.last().copied().unwrap_or(0) as usize + 1 == total));
                    if complete {
                        let conf = revealed as f32 / total as f32;
                        if self.record_recited_ayah(s, a, conf)
                            && self.ends_target(s, a)
                            && self.target_completed_at_ms.is_none()
                        {
                            self.target_completed_at_ms = Some(now_ms);
                        }
                    }
                }
            }
        }
        if self.should_stop_reason.is_none() {
            self.should_stop_reason = self.compute_stop_reason(now_ms);
        }
        PcmStep {
            level: fe.level,
            is_speech: fe.is_speech,
            snr_db: fe.snr_db,
            fbank_windows: fe.fbank_windows,
            window_count: fe.window_count,
            word_updates,
            judge_requests: Vec::new(),
        }
    }

    /// Drains any trailing padded Tilawa fbank windows at end-of-take (idempotent).
    pub fn drain_tail_windows(&mut self) -> (Vec<f32>, u32) {
        self.frontend.drain_tail_windows(self.ctc.frames() as usize)
    }

    /// Feeds Tilawa CTC logits (`[frames, 38]` flattened) and emits word updates, verse matches,
    /// and `structural: correction` flags.
    pub fn push_ctc_logits(&mut self, log_probs: &[f32]) -> PracticeUpdate {
        self.tok_scratch.clear();
        self.ctc.push_window(log_probs, &mut self.tok_scratch);
        let tokens = self.tok_scratch.clone();
        self.step_tokens(&tokens, false)
    }

    /// Finalizes the practice take, runs end-of-take structural rules (skipped-ayah and
    /// similar-verse checks), and computes the exact [`PracticeSummary`] verdict.
    pub fn finish(&mut self) -> PracticeSummary {
        self.tok_scratch.clear();
        self.ctc.finish(&mut self.tok_scratch);
        let tokens = self.tok_scratch.clone();
        let _ = self.step_tokens(&tokens, true);

        let id_summary = self.identifier.finish();
        if self.target.mode == PracticeMode::Tracking {
            for &(s, a, conf) in &id_summary.recited_ayat {
                self.record_recited_ayah(s, a, conf);
            }
        } else {
            self.evaluate_structural_corrections(&id_summary.recited_ayat, true);
        }

        let accept_any = !self.target.accept.is_empty();
        let (outcome, shown_flags) = judge_practice(
            &self.wanted_ayat,
            accept_any,
            &self.recited,
            &self.flags,
            &self.dismissed,
        );

        let (total_words, correct_words, accuracy_percent) = match &self.session {
            Some(s) => {
                let sum = s.summary();
                (sum.total_words, sum.correct, sum.accuracy_percent)
            }
            None => (
                0,
                0,
                if outcome == PracticeOutcome::Clean {
                    100.0
                } else {
                    0.0
                },
            ),
        };

        PracticeSummary {
            outcome,
            flags: shown_flags,
            recited: self.recited.clone(),
            attempt: self.attempt,
            total_words,
            correct_words,
            accuracy_percent,
            listened_ms: self.audio_clock_ms(),
            engine_version: self.target.engine_version,
        }
    }

    fn ends_target(&self, surah: u16, ayah: u16) -> bool {
        if !self.target.accept.is_empty() {
            return self.target.accept.contains(&(surah, ayah));
        }
        let Some(from) = self.target.from else {
            return false;
        };
        let to = self.target.to.unwrap_or(from);
        surah == to.0 && ayah == to.1
    }

    fn record_recited_ayah(&mut self, surah: u16, ayah: u16, conf: f32) -> bool {
        if self
            .recited
            .iter()
            .any(|&(s, a, _)| s == surah && a == ayah)
        {
            return false;
        }
        self.recited.push((surah, ayah, conf));
        true
    }

    fn push_flag(
        &mut self,
        flag: PracticeCorrectionFlag,
        new_flags: &mut Vec<PracticeCorrectionFlag>,
    ) {
        if self.dismissed.contains(&flag.key) {
            return;
        }
        if !self.flags.iter().any(|f| f.key == flag.key) {
            self.flags.push(flag.clone());
            new_flags.push(flag);
        }
    }

    fn step_tokens(&mut self, tokens: &[DecodedToken], finishing: bool) -> PracticeUpdate {
        let now_ms = self.audio_clock_ms();
        let mut word_updates = Vec::new();
        let mut new_flags = Vec::new();
        let mut verse_matches = Vec::new();
        let mut word_progress = None;

        // Always feed the whole-Quran identifier (powers Tracking mode AND similar-verse structural checks).
        let id_update = self.identifier.push_decoded_tokens(tokens);

        if self.target.mode == PracticeMode::Correction {
            let mut mistake_flags_to_add = Vec::new();
            let mut resolved_coords = Vec::new();
            let mut snap = Vec::new();

            if let (Some(aligner), Some(session)) = (self.aligner.as_mut(), self.session.as_mut()) {
                self.ev_scratch.clear();
                if !tokens.is_empty() {
                    aligner.push_tokens(tokens, &mut self.ev_scratch);
                }
                if finishing {
                    aligner.finish(&mut self.ev_scratch);
                }
                session.apply(&self.ev_scratch, now_ms, &mut word_updates);

                let first_global = aligner.first_global();
                for ev in &self.ev_scratch {
                    match *ev {
                        AlignEvent::Resolved { index } => {
                            if let Some(wref) = self.reference.word_ref(first_global + index) {
                                resolved_coords.push((wref.surah, wref.ayah, wref.word_in_ayah));
                            }
                        }
                        AlignEvent::Mistake(m) => {
                            if let Some(wref) = self.reference.word_ref(first_global + m.index) {
                                let total_words = self
                                    .reference
                                    .words_in_ayah(wref.surah, wref.ayah)
                                    .unwrap_or(1);
                                let corr_kind = match m.kind {
                                    MistakeKind::Omitted => {
                                        PracticeCorrectionKind::PossibleOmission
                                    }
                                    MistakeKind::Wrong | MistakeKind::Added => {
                                        PracticeCorrectionKind::PossibleSubstitution
                                    }
                                };
                                mistake_flags_to_add.push(PracticeCorrectionFlag::build(
                                    corr_kind,
                                    PracticeCorrectionSource::Word,
                                    wref.surah,
                                    wref.ayah,
                                    wref.word_in_ayah,
                                    total_words,
                                ));
                            }
                        }
                        _ => {}
                    }
                }
                snap = session.snapshot();
            }

            // Remove flags for self-corrected words.
            for (s, a, w) in resolved_coords {
                self.flags.retain(|f| {
                    !(f.source == PracticeCorrectionSource::Word
                        && f.surah == s
                        && f.ayah == a
                        && f.word == w)
                });
            }
            for flag in mistake_flags_to_add {
                self.push_flag(flag, &mut new_flags);
            }

            if !snap.is_empty() {
                // Derive active cursor & completed ayahs from passage word states.
                let mut per_ayah: Vec<(u16, u16, usize, usize, Vec<u16>)> = Vec::new();
                for w in &snap {
                    let entry = match per_ayah.last_mut() {
                        Some(e) if e.0 == w.surah && e.1 == w.ayah => e,
                        _ => {
                            per_ayah.push((w.surah, w.ayah, 0, 0, Vec::new()));
                            let last = per_ayah.len() - 1;
                            &mut per_ayah[last]
                        }
                    };
                    entry.2 += 1;
                    if w.status == WordStatus::Revealed {
                        entry.3 += 1;
                        entry.4.push(w.word_in_ayah);
                    }
                }

                for &(s, a, total, revealed, ref indices) in &per_ayah {
                    if !indices.is_empty() {
                        self.placed = true;
                        self.current = Some((s, a));
                        let last_w = indices.last().copied().unwrap_or(0);
                        word_progress = Some(IdentifyWordProgress {
                            surah: s,
                            ayah: a,
                            word_index: last_w,
                            total_words: total as u16,
                            matched_indices: indices.clone(),
                        });
                    }
                    // Ayah counts as recited once all words (or >= 75% including last word / on finish) matched.
                    let complete = total > 0
                        && (revealed == total
                            || (finishing && revealed * 4 >= total * 3)
                            || (revealed * 4 >= total * 3
                                && indices.last().copied().unwrap_or(0) as usize + 1 == total));
                    if complete {
                        let conf = revealed as f32 / total as f32;
                        if self.record_recited_ayah(s, a, conf) {
                            verse_matches.push((s, a, conf));
                            if self.ends_target(s, a) && self.target_completed_at_ms.is_none() {
                                self.target_completed_at_ms = Some(now_ms);
                            }
                        }
                    }
                }
            }

            // Detect live structural issues (skipped ayah / look-alike similar verse).
            let outside_cand: Vec<(u16, u16, f32)> = id_update
                .verse_candidates
                .first()
                .filter(|c| c.confidence >= 0.72)
                .map(|c| vec![(c.surah, c.ayah, c.confidence)])
                .unwrap_or_default();
            let extra_flags = self.evaluate_structural_corrections(&outside_cand, finishing);
            new_flags.extend(extra_flags);
        } else {
            // Tracking mode (`structural: false`): driven by whole-Quran identifier.
            word_progress = id_update.word_progress.clone();
            if let Some(cur) = id_update.current {
                self.placed = true;
                self.current = Some(cur);
            }
            if let Some(best) = id_update.verse_candidates.first()
                && best.confidence >= 0.65
                && (best.matched_words >= best.total_words
                    || (best.total_words > 0
                        && usize::from(best.matched_words) * 4
                            >= usize::from(best.total_words) * 3))
                && self.record_recited_ayah(best.surah, best.ayah, best.confidence)
            {
                verse_matches.push((best.surah, best.ayah, best.confidence));
                if self.ends_target(best.surah, best.ayah) && self.target_completed_at_ms.is_none()
                {
                    self.target_completed_at_ms = Some(now_ms);
                }
            }
        }

        let should_stop_reason = self
            .should_stop_reason
            .or_else(|| self.compute_stop_reason(now_ms));
        self.should_stop_reason = should_stop_reason;

        PracticeUpdate {
            word_updates,
            current: self.current,
            word_progress,
            verse_matches,
            new_flags,
            attempt: self.attempt,
            completed_grace_started: self.target_completed_at_ms.is_some(),
            should_stop_reason,
            elapsed_ms: now_ms,
        }
    }

    /// Structural correction rules (`structural: true` in `PracticeService.ts` / `flags.ts`):
    /// 1. `possible_skipped_ayah` (`source: ayah_order`): an expected ayah earlier in the passage
    ///    was skipped while a later expected ayah was recited.
    /// 2. `possible_substitution` (`source: similar_verse`): the reader recited an ayah outside
    ///    the expected passage instead of the expected ayah.
    fn evaluate_structural_corrections(
        &mut self,
        identified_ayat: &[(u16, u16, f32)],
        finishing: bool,
    ) -> Vec<PracticeCorrectionFlag> {
        let mut emitted = Vec::new();
        if self.target.mode != PracticeMode::Correction || self.wanted_ayat.is_empty() {
            return emitted;
        }

        let wanted_set: HashSet<(u16, u16)> = self.wanted_ayat.iter().copied().collect();
        // If the whole-Quran identifier locked onto a later expected ayah inside `wanted_ayat`
        // (for instance when the reader skipped an ayah longer than the local word-aligner
        // lookahead), include it in `self.recited` so skipped-ayah order analysis catches it.
        for &(s, a, conf) in identified_ayat {
            if conf >= 0.72 && wanted_set.contains(&(s, a)) {
                let _ = self.record_recited_ayah(s, a, conf);
            }
        }

        let recited_set: HashSet<(u16, u16)> =
            self.recited.iter().map(|&(s, a, _)| (s, a)).collect();

        // 1. Skipped ayah rule: if expected ayah index `k` was recited, any earlier expected ayah
        //    `i < k` that was not recited was skipped.
        let max_recited_pos = self
            .wanted_ayat
            .iter()
            .enumerate()
            .filter(|&(_, key)| recited_set.contains(key))
            .map(|(i, _)| i)
            .max();
        if let Some(max_pos) = max_recited_pos {
            let skipped_candidates: Vec<(u16, u16)> = self.wanted_ayat[..max_pos]
                .iter()
                .copied()
                .filter(|key| !recited_set.contains(key))
                .collect();
            for (s, a) in skipped_candidates {
                // Ayah-level `skippedAyah` supersedes per-word flags on that skipped ayah.
                self.flags.retain(|f| {
                    !(f.source == PracticeCorrectionSource::Word && f.surah == s && f.ayah == a)
                });
                let total_words = self.reference.words_in_ayah(s, a).unwrap_or(1);
                let flag = PracticeCorrectionFlag::build(
                    PracticeCorrectionKind::PossibleSkippedAyah,
                    PracticeCorrectionSource::AyahOrder,
                    s,
                    a,
                    0,
                    total_words,
                );
                self.push_flag(flag, &mut emitted);
            }
        }

        // 2. Similar-verse substitution rule: reader clearly recited an ayah outside `wanted_ayat`
        //    instead of an expected ayah.
        let has_outside = identified_ayat
            .iter()
            .any(|&(s, a, conf)| conf >= 0.72 && !wanted_set.contains(&(s, a)));
        if has_outside && (finishing || self.recited.is_empty()) {
            // Find the first unrecited expected ayah as the target of the similar-verse flag.
            if let Some(&(exp_s, exp_a)) = self
                .wanted_ayat
                .iter()
                .find(|key| !recited_set.contains(key))
            {
                let total_words = self.reference.words_in_ayah(exp_s, exp_a).unwrap_or(1);
                let flag = PracticeCorrectionFlag::build(
                    PracticeCorrectionKind::PossibleSubstitution,
                    PracticeCorrectionSource::SimilarVerse,
                    exp_s,
                    exp_a,
                    0,
                    total_words,
                );
                self.push_flag(flag, &mut emitted);
            }
        }

        emitted
    }
}
