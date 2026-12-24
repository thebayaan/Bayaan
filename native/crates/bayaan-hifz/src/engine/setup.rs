//! Building a [`HifzPipeline`], its settings and its clocks.

use super::*;

impl HifzPipeline {
    /// Creates a pipeline for the inclusive ayah range `from..=to` with default constants.
    ///
    /// Returns `None` if either `(surah, ayah)` is not in `reference` or `to < from`.
    #[must_use]
    pub fn new(
        reference: Arc<ReferenceIndex>,
        from: (u16, u16),
        to: (u16, u16),
        cfg: PipelineConfig,
    ) -> Option<Self> {
        Self::new_with_assets(
            reference,
            from,
            to,
            cfg,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        )
    }

    /// Creates a pipeline wired to bundled `alternatives.json`, `v1/constants.json`, and
    /// `followerConstants.npl.json`.
    #[must_use]
    pub fn new_with_assets(
        reference: Arc<ReferenceIndex>,
        from: (u16, u16),
        to: (u16, u16),
        cfg: PipelineConfig,
        alternatives: Arc<AlternativesTable>,
        v1_constants: Arc<V1Constants>,
        follower_constants: Arc<FollowerConstants>,
    ) -> Option<Self> {
        let (first, end) = reference.passage_range(from, to)?;
        let align_cfg = AlignerConfig {
            check_mistakes: cfg.check_mistakes,
            hold_for_judge: cfg.check_mistakes && cfg.enable_second_look,
            resolve_on_restart: v1_constants.restart.on,
            ..AlignerConfig::default()
        };
        let aligner = Aligner::new(Arc::clone(&reference), first, end, align_cfg);
        let mut session = HifzSession::new(&reference, first, end, cfg.mode);
        session.hint_after_ms = cfg.hint_after_ms;
        Some(Self {
            reference,
            alternatives,
            v1_constants,
            follower_constants,
            frontend: AudioFrontend::new(),
            ctc: CtcDecoder::new(),
            istiadha: IstiadhaFilter::default(),
            aligner,
            session,
            take_archive: TakeArchive::default(),
            free_follow: None,
            acquire: None,
            tok_scratch: Vec::with_capacity(64),
            ev_scratch: Vec::with_capacity(32),
            ayah_entered_s: HashMap::new(),
            word_times_s: HashMap::new(),
            timeline_path: Vec::new(),
            first_take_ayah: Some(from),
            clock_ms: 0,
            use_external_clock: false,
            check_mistakes: cfg.check_mistakes,
            next_check_id: 1,
            deferred_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            pending_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            judge_stats: JudgeStats::default(),
            reported_log_len: 0,
            unreported: Vec::new(),
        })
    }

    /// Creates an `origin/develop` follow-along session using the single `hide_text` boolean
    /// (`recitationHideText`), `check_mistakes` (`recitationCheckMistakes`), and bundled
    /// `secondLook` assets.
    #[must_use]
    #[allow(clippy::too_many_arguments)]
    pub fn new_follow_v1_with_checking(
        reference: Arc<ReferenceIndex>,
        from: (u16, u16),
        to: (u16, u16),
        hide_text: bool,
        check_mistakes: bool,
        enable_second_look: bool,
        alternatives: Arc<AlternativesTable>,
        v1_constants: Arc<V1Constants>,
        follower_constants: Arc<FollowerConstants>,
    ) -> Option<Self> {
        let (first, end) = reference.passage_range(from, to)?;
        let align_cfg = AlignerConfig {
            check_mistakes,
            hold_for_judge: check_mistakes && enable_second_look,
            resolve_on_restart: v1_constants.restart.on,
            ..AlignerConfig::default()
        };
        let aligner = Aligner::new(Arc::clone(&reference), first, end, align_cfg);
        let session = HifzSession::new_follow(&reference, first, end, hide_text);
        Some(Self {
            reference,
            alternatives,
            v1_constants,
            follower_constants,
            frontend: AudioFrontend::new(),
            ctc: CtcDecoder::new(),
            istiadha: IstiadhaFilter::default(),
            aligner,
            session,
            take_archive: TakeArchive::default(),
            free_follow: None,
            acquire: None,
            tok_scratch: Vec::with_capacity(64),
            ev_scratch: Vec::with_capacity(32),
            ayah_entered_s: HashMap::new(),
            word_times_s: HashMap::new(),
            timeline_path: Vec::new(),
            first_take_ayah: Some(from),
            clock_ms: 0,
            use_external_clock: false,
            check_mistakes,
            next_check_id: 1,
            deferred_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            pending_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            judge_stats: JudgeStats::default(),
            reported_log_len: 0,
            unreported: Vec::new(),
        })
    }

    /// Creates a whole-Quran Free-Recitation follow-along session matching `origin/develop`
    /// (`services/recitation/v1/engine.ts::startFreeRecitation` + `RecitationTrackingService.ts`):
    ///
    /// - Starts unlocked (`is_locked() == false`, UI shows "Finding your place…") using the open
    ///   page's ayahs (`page_ayat`) and `hint` ONLY as soft tie-breakers.
    /// - Emits ZERO mistakes, skipped marks, or page turns until the reader's actual starting ayah
    ///   in the 6,236-ayah Quran is identified.
    /// - Upon locking, creates a generous forward passage starting at the locked ayah, replays
    ///   buffered tokens cleanly (trimming leading Isti'adha or Surah-opening Basmala), and emits
    ///   the full passage snapshot + auto page-turn trigger if on a different page.
    #[must_use]
    #[allow(clippy::too_many_arguments)]
    pub fn new_free_follow_v1(
        reference: Arc<ReferenceIndex>,
        identify_index: Arc<IdentifyIndex>,
        hint: Option<(u16, u16)>,
        page_ayat: Vec<(u16, u16)>,
        hide_text: bool,
        check_mistakes: bool,
        enable_second_look: bool,
        alternatives: Arc<AlternativesTable>,
        v1_constants: Arc<V1Constants>,
        follower_constants: Arc<FollowerConstants>,
    ) -> Self {
        let align_cfg = AlignerConfig {
            check_mistakes,
            hold_for_judge: check_mistakes && enable_second_look,
            resolve_on_restart: v1_constants.restart.on,
            ..AlignerConfig::default()
        };
        let aligner = Aligner::new(Arc::clone(&reference), 0, 0, align_cfg);
        let session = HifzSession::new_follow(&reference, 0, 0, hide_text);
        let resolved_hint = hint.or_else(|| page_ayat.first().copied());
        Self {
            reference,
            alternatives,
            v1_constants,
            follower_constants,
            frontend: AudioFrontend::new(),
            ctc: CtcDecoder::new(),
            istiadha: IstiadhaFilter::default(),
            aligner,
            session,
            take_archive: TakeArchive::default(),
            free_follow: Some(FreeFollowContext {
                index: identify_index,
                hint: resolved_hint,
                page_ayat,
                hide_text,
                enable_second_look,
                recent_tokens: Vec::with_capacity(MAX_RECENT_LOCKED_TOKENS),
                pending_basmala_tokens: Vec::with_capacity(32),
                relocate_candidate: None,
                relocate_streak: 0,
            }),
            acquire: Some(AcquireState {
                buffered_tokens: Vec::with_capacity(MAX_ACQUIRE_TOKENS),
                saw_basmala: false,
                peeks: Vec::new(),
            }),
            tok_scratch: Vec::with_capacity(64),
            ev_scratch: Vec::with_capacity(32),
            ayah_entered_s: HashMap::new(),
            word_times_s: HashMap::new(),
            timeline_path: Vec::new(),
            first_take_ayah: None,
            clock_ms: 0,
            use_external_clock: false,
            check_mistakes,
            next_check_id: 1,
            deferred_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            pending_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            judge_stats: JudgeStats::default(),
            reported_log_len: 0,
            unreported: Vec::new(),
        }
    }

    /// The reader opened another page during a free take: the next search for their place, and a
    /// peek made while it goes on with nothing revealed yet, start from this page. `hint` and
    /// `page_ayat` are as in [`Self::new_free_follow_v1`]. A locked passage and revealed words
    /// stay. Does nothing on a fixed passage.
    pub fn set_page_hint(&mut self, hint: Option<(u16, u16)>, page_ayat: Vec<(u16, u16)>) {
        if let Some(ff) = self.free_follow.as_mut() {
            ff.hint = hint.or_else(|| page_ayat.first().copied());
            ff.page_ayat = page_ayat;
        }
    }

    /// Returns `true` when the follow-along pipeline is locked onto a passage (`false` while still
    /// searching / "Finding your place…" in free-recitation mode).
    #[must_use]
    pub fn is_locked(&self) -> bool {
        self.acquire.is_none()
    }

    /// Returns the first `(surah, ayah)` the pipeline locked onto, or `None` while acquiring.
    #[must_use]
    pub fn locked_ayah(&self) -> Option<(u16, u16)> {
        if self.acquire.is_some() {
            None
        } else {
            self.first_take_ayah
        }
    }

    /// Creates an `origin/develop` follow-along session using the single `hide_text` boolean
    /// (`recitationHideText`) and bundled `secondLook` assets (with `check_mistakes = true`).
    #[must_use]
    #[allow(clippy::too_many_arguments)]
    pub fn new_follow_v1(
        reference: Arc<ReferenceIndex>,
        from: (u16, u16),
        to: (u16, u16),
        hide_text: bool,
        enable_second_look: bool,
        alternatives: Arc<AlternativesTable>,
        v1_constants: Arc<V1Constants>,
        follower_constants: Arc<FollowerConstants>,
    ) -> Option<Self> {
        Self::new_follow_v1_with_checking(
            reference,
            from,
            to,
            hide_text,
            true,
            enable_second_look,
            alternatives,
            v1_constants,
            follower_constants,
        )
    }

    /// Whether mistake marking & second-look checking are active for this take.
    #[must_use]
    pub fn check_mistakes(&self) -> bool {
        self.check_mistakes
    }

    /// Current audio clock in milliseconds (derived from total PCM pushed; strictly for
    /// sample/ring-buffer offsets and audio timeline).
    #[must_use]
    pub fn audio_clock_ms(&self) -> u64 {
        self.frontend.audio_clock_ms()
    }

    /// Total PCM samples written into the ring buffer so far.
    #[must_use]
    pub fn ring_written(&self) -> u64 {
        self.frontend.ring.written()
    }

    /// Oldest PCM sample index still retained in the 60 s ring buffer.
    #[must_use]
    pub fn ring_oldest(&self) -> u64 {
        self.frontend.ring.oldest()
    }

    /// Synchronises the monotonic wall-clock timestamp (ms) used for `PendingJudgeCheck` timeout
    /// tracking (`CHECK_TIMEOUT_MS`), decoupling judge deadlines from the sample clock during
    /// holds and OS audio interruptions.
    pub fn set_clock_ms(&mut self, now_ms: u64) {
        self.use_external_clock = true;
        self.clock_ms = self.clock_ms.max(now_ms);
    }

    #[must_use]
    pub(super) fn judge_clock_ms(&self) -> u64 {
        if self.use_external_clock {
            self.clock_ms
        } else {
            self.audio_clock_ms()
        }
    }

    /// Reference to loaded `v1/constants.json`.
    #[must_use]
    pub fn v1_constants(&self) -> &V1Constants {
        &self.v1_constants
    }

    /// Reference to loaded `followerConstants.npl.json`.
    #[must_use]
    pub fn follower_constants(&self) -> &FollowerConstants {
        &self.follower_constants
    }

    /// Toggles the single `origin/develop` `recitationHideText` boolean.
    pub fn set_hide_text(&mut self, hidden: bool) -> Vec<WordState> {
        if let Some(ff) = self.free_follow.as_mut() {
            ff.hide_text = hidden;
        }
        let mut diffs = Vec::new();
        self.session.set_hide_text(hidden, &mut diffs);
        self.on_the_page(diffs)
    }

    /// Switches masking mode and returns changed words.
    pub fn set_mode(&mut self, mode: HifzMode) -> Vec<WordState> {
        let mut diffs = Vec::new();
        self.session.set_mode(mode, &mut diffs);
        self.on_the_page(diffs)
    }
}
