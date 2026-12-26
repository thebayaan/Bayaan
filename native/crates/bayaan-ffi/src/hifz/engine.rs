//! The recitation engine object and its sessions.

use std::sync::{Arc, Mutex};
use std::time::Instant;

use bayaan_hifz::aligner::WordStatus;
use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::HifzPipeline;
use bayaan_hifz::identify::{AyahIdentifyEngine, IdentifyIndex};
use bayaan_hifz::marks::SessionLifecycleTracker;
use bayaan_hifz::practice::PracticeEngine;
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::session::WordState;
use bayaan_hifz::tokens::VOCAB_SIZE;
use bayaan_models::BayaanError;

use super::text_input::{arabic_text_to_tilawa_tokens, synthetic_ctc_logits_for};
use super::{
    FfiHifzMode, FfiHifzPcmStep, FfiHifzPcmStepLe, FfiHifzPipelineConfig, FfiHifzStepDiff,
    FfiHifzStepDiffLe, FfiHifzTailWindows, FfiHifzVerseRef, FfiHifzWordState, decode_f32_le,
    decode_i16_le, encode_f32_le,
};

pub(super) enum ActiveHifzSession {
    FollowAlong(Box<HifzPipeline>),
    Identify(Box<AyahIdentifyEngine>),
    Practice(Box<PracticeEngine>),
}

/// `(surah, ayah, word_in_ayah)` of a recited or expected word.
pub(super) type WordLocation = (u16, u16, u16);

pub(super) fn ayah_of((surah, ayah, _): WordLocation) -> (u16, u16) {
    (surah, ayah)
}

/// The search bias a free take gets from the open page: its hint ayah and every ayah on it.
pub(super) type PageBias = (Option<(u16, u16)>, Vec<(u16, u16)>);

pub(super) fn page_bias(
    hint_surah: Option<u16>,
    hint_ayah: Option<u16>,
    page_ayat: Vec<FfiHifzVerseRef>,
) -> PageBias {
    (
        hint_surah.zip(hint_ayah),
        page_ayat.into_iter().map(|v| (v.surah, v.ayah)).collect(),
    )
}

/// The last word the reader recited, or `None` before the first.
///
/// Peeks do not count: they show a word without changing its status. The expected word stays on a
/// suspected mistake until its check is answered, so words past it count too, from the second in
/// a row on: a single one can be a chance match ahead of the reader.
fn last_recited_word(words: &[WordState]) -> Option<WordLocation> {
    let recited = |w: &WordState| matches!(w.status, WordStatus::Revealed | WordStatus::Mistake);
    let expected = words
        .iter()
        .position(|w| w.status == WordStatus::Current)
        .unwrap_or(words.len());
    (0..words.len())
        .rev()
        .find(|&i| recited(&words[i]) && (i < expected || (i > 0 && recited(&words[i - 1]))))
        .map(|i| (words[i].surah, words[i].ayah, words[i].word_in_ayah))
}

/// Monotonic wall-clock domain shared by `SessionLifecycleTracker` (`MIC_SILENT_MS`,
/// `INTERRUPTION_GIVE_UP_MS`) and `HifzPipeline` (`CHECK_TIMEOUT_MS`), completely decoupled from
/// the audio sample-count clock (`audio_clock_ms()`) so holds and OS interruptions never trigger
/// false `MicSilent` kills or immediate judge timeouts.
pub(super) struct SessionWallClock {
    pub(super) anchor_instant: Instant,
    pub(super) anchor_ms: u64,
    pub(super) last_stamped_ms: u64,
}

impl SessionWallClock {
    pub(super) fn reset() -> Self {
        Self {
            anchor_instant: Instant::now(),
            anchor_ms: 0,
            last_stamped_ms: 0,
        }
    }

    pub(super) fn now_ms(&self) -> u64 {
        let elapsed = u64::try_from(self.anchor_instant.elapsed().as_millis()).unwrap_or(u64::MAX);
        self.anchor_ms
            .saturating_add(elapsed)
            .max(self.last_stamped_ms)
    }

    pub(super) fn stamp_now_ms(&mut self) -> u64 {
        let now = self.now_ms();
        self.last_stamped_ms = self.last_stamped_ms.max(now);
        now
    }

    pub(super) fn sync_from_caller(&mut self, caller_ms: u64) -> u64 {
        let aligned = caller_ms.max(self.last_stamped_ms);
        self.anchor_instant = Instant::now();
        self.anchor_ms = aligned;
        self.last_stamped_ms = aligned;
        aligned
    }
}

pub(super) struct HifzEngineState {
    pub(super) active: Option<ActiveHifzSession>,
    pub(super) alternatives: Arc<AlternativesTable>,
    pub(super) v1_constants: Arc<V1Constants>,
    pub(super) follower_constants: Arc<FollowerConstants>,
    pub(super) identify_index: Option<Arc<IdentifyIndex>>,
    pub(super) lifecycle: SessionLifecycleTracker,
    pub(super) wall_clock: SessionWallClock,
    pub(super) current_page: Option<u16>,
    /// Whether this take has looked for a page turn. A page set before that is the one it starts on.
    pub(super) page_checked: bool,
    /// Set while a page the reader opened by hand stays open: the word last recited before that,
    /// if any.
    pub(super) page_hold: Option<Option<WordLocation>>,
    /// Last word recited in this take. The pipeline starts over with no word recited when a free
    /// recitation loses its place or rolls on to its next window.
    pub(super) last_recited: Option<WordLocation>,
}

impl HifzEngineState {
    pub(super) fn new() -> Self {
        Self {
            active: None,
            alternatives: Arc::new(AlternativesTable::default()),
            v1_constants: Arc::new(V1Constants::default()),
            follower_constants: Arc::new(FollowerConstants::default()),
            identify_index: None,
            lifecycle: SessionLifecycleTracker::new(),
            wall_clock: SessionWallClock::reset(),
            current_page: None,
            page_checked: false,
            page_hold: None,
            last_recited: None,
        }
    }

    pub(super) fn begin_session(&mut self, session: ActiveHifzSession) {
        self.active = Some(session);
        self.wall_clock = SessionWallClock::reset();
        self.lifecycle.start_listening(0);
        self.page_checked = false;
        self.page_hold = None;
        self.last_recited = None;
    }

    /// The last word recited in this take, or `None` before the first.
    pub(super) fn recited_word(&mut self) -> Option<WordLocation> {
        match self.active.as_ref()? {
            ActiveHifzSession::FollowAlong(pipe) => {
                self.last_recited = last_recited_word(&pipe.snapshot()).or(self.last_recited);
                self.last_recited
            }
            ActiveHifzSession::Identify(engine) => engine.current_verse_location(),
            ActiveHifzSession::Practice(engine) => engine.current_verse_location(),
        }
    }

    pub(super) fn sync_caller_clock(&mut self, caller_ms: u64) {
        let aligned = self.wall_clock.sync_from_caller(caller_ms);
        if let Some(ActiveHifzSession::FollowAlong(pipe)) = self.active.as_mut() {
            pipe.set_clock_ms(aligned);
        }
    }

    pub(super) fn ensure_identify_index(
        &mut self,
        reference: &ReferenceIndex,
    ) -> Arc<IdentifyIndex> {
        if let Some(ref idx) = self.identify_index {
            return Arc::clone(idx);
        }
        let built = Arc::new(IdentifyIndex::build(reference));
        self.identify_index = Some(Arc::clone(&built));
        built
    }

    pub(super) fn follow_mut(&mut self) -> Result<&mut HifzPipeline, BayaanError> {
        match self.active.as_mut() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => Ok(pipe),
            _ => Err(BayaanError::InvalidArgument {
                message: "no active Hifz follow-along session".to_owned(),
            }),
        }
    }

    pub(super) fn follow_ref(&self) -> Result<&HifzPipeline, BayaanError> {
        match self.active.as_ref() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => Ok(pipe),
            _ => Err(BayaanError::InvalidArgument {
                message: "no active Hifz follow-along session".to_owned(),
            }),
        }
    }

    pub(super) fn identify_mut(&mut self) -> Result<&mut AyahIdentifyEngine, BayaanError> {
        match self.active.as_mut() {
            Some(ActiveHifzSession::Identify(engine)) => Ok(engine),
            _ => Err(BayaanError::InvalidArgument {
                message: "no active Identify ('Which Ayah?') session".to_owned(),
            }),
        }
    }

    pub(super) fn practice_mut(&mut self) -> Result<&mut PracticeEngine, BayaanError> {
        match self.active.as_mut() {
            Some(ActiveHifzSession::Practice(engine)) => Ok(engine),
            _ => Err(BayaanError::InvalidArgument {
                message: "no active Practice session".to_owned(),
            }),
        }
    }

    pub(super) fn practice_ref(&self) -> Result<&PracticeEngine, BayaanError> {
        match self.active.as_ref() {
            Some(ActiveHifzSession::Practice(engine)) => Ok(engine),
            _ => Err(BayaanError::InvalidArgument {
                message: "no active Practice session".to_owned(),
            }),
        }
    }
}

/// Thread-safe UniFFI facade over `bayaan-hifz` (`ReferenceIndex`, `HifzPipeline`,
/// 2-pass `secondLook`, `AyahIdentifyEngine`, `PracticeEngine`, reveal & lifecycle).
///
/// Lock Hierarchy Invariant (`FFI_SPEC.md` §1.4 Rule 7):
/// `FfiHifzEngine` owns strictly `self.state` and holds NO reference to `BayaanEngine`
/// or `UnifiedAudioState`. Native coordinators MUST drop any `FfiHifzEngine` call before
/// invoking `BayaanEngine::set_mic_active`.
#[derive(uniffi::Object)]
pub struct FfiHifzEngine {
    pub(super) reference: Arc<ReferenceIndex>,
    pub(super) state: Mutex<HifzEngineState>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync + 'static>() {}
    assert_send_sync::<FfiHifzEngine>();
};

impl FfiHifzEngine {
    pub(super) fn lock_state(
        &self,
    ) -> Result<std::sync::MutexGuard<'_, HifzEngineState>, BayaanError> {
        self.state.lock().map_err(|_| BayaanError::DatabaseError {
            message: "Hifz session lock poisoned".to_owned(),
        })
    }

    pub(super) fn decode_ctc_window(
        logits_f32_le: &[u8],
        frames: u32,
        vocab: u32,
    ) -> Result<Vec<f32>, BayaanError> {
        if vocab as usize != VOCAB_SIZE {
            return Err(BayaanError::InvalidArgument {
                message: format!("expected CTC vocab size {VOCAB_SIZE}, got {vocab}"),
            });
        }
        let mut logits = decode_f32_le(logits_f32_le, "logits_f32_le")?;
        let expected = (frames as usize).saturating_mul(VOCAB_SIZE);
        if frames > 0 && logits.len() < expected {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "CTC logits length {} smaller than frames ({frames}) * vocab ({vocab})",
                    logits.len()
                ),
            });
        }
        if frames > 0 {
            logits.truncate(expected);
        }
        Ok(logits)
    }
}

#[uniffi::export]
impl FfiHifzEngine {
    /// Loads Tilawa's `ref-v3.json` corpus from disk into a compact ~2 MB resident index.
    #[uniffi::constructor]
    pub fn new_from_ref_json(path: String) -> Result<Arc<Self>, BayaanError> {
        let reference =
            ReferenceIndex::from_path(&path).map_err(|e| BayaanError::SerializationError {
                message: e.to_string(),
            })?;
        Ok(Arc::new(Self {
            reference: Arc::new(reference),
            state: Mutex::new(HifzEngineState::new()),
        }))
    }

    /// Loads Tilawa's `ref-v3.json` corpus from raw UTF-8 JSON bytes.
    #[uniffi::constructor]
    pub fn new_from_ref_bytes(bytes: Vec<u8>) -> Result<Arc<Self>, BayaanError> {
        let reference = ReferenceIndex::from_json_bytes(&bytes).map_err(|e| {
            BayaanError::SerializationError {
                message: e.to_string(),
            }
        })?;
        Ok(Arc::new(Self {
            reference: Arc::new(reference),
            state: Mutex::new(HifzEngineState::new()),
        }))
    }

    /// Approximate resident memory of the loaded `ref-v3.json` index in bytes.
    pub fn reference_resident_bytes(&self) -> u64 {
        self.reference.resident_bytes() as u64
    }

    /// Loads bundled `secondLook/alternatives.json` (`1,364,715` B) into the engine for
    /// 2-pass `secondLook` verification and returns the number of indexed word slots.
    pub fn load_second_look_alternatives_json(&self, json: String) -> Result<u32, BayaanError> {
        let table =
            AlternativesTable::from_json(&json).map_err(|e| BayaanError::SerializationError {
                message: e.to_string(),
            })?;
        let slots = u32::try_from(table.word_slot_count()).unwrap_or(u32::MAX);
        let mut guard = self.lock_state()?;
        guard.alternatives = Arc::new(table);
        Ok(slots)
    }

    /// Loads bundled `v1/constants.json` and `followerConstants.npl.json` (preserving NPL-1.2
    /// attribution notice) for tuned 2-pass judge and follower thresholds.
    pub fn load_follower_constants_json(
        &self,
        v1_constants_json: String,
        follower_constants_npl_json: String,
    ) -> Result<(), BayaanError> {
        let v1 = V1Constants::from_json(&v1_constants_json).map_err(|e| {
            BayaanError::SerializationError {
                message: e.to_string(),
            }
        })?;
        let follower = FollowerConstants::from_json(&follower_constants_npl_json).map_err(|e| {
            BayaanError::SerializationError {
                message: e.to_string(),
            }
        })?;
        let mut guard = self.lock_state()?;
        guard.v1_constants = Arc::new(v1);
        guard.follower_constants = Arc::new(follower);
        Ok(())
    }

    /// Starts a single-surah Hifz recitation session (`surah:start_ayah..=surah:end_ayah`).
    pub fn start_session(
        &self,
        surah: u16,
        start_ayah: u16,
        end_ayah: u16,
        mode: FfiHifzMode,
    ) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        self.start_session_range(
            surah,
            start_ayah,
            surah,
            end_ayah,
            FfiHifzPipelineConfig {
                mode,
                enable_second_look: false,
                hint_after_ms: 4_000,
                check_mistakes: true,
            },
        )
    }

    /// Starts a Hifz recitation session over an arbitrary cross-surah range with full config.
    pub fn start_session_range(
        &self,
        from_surah: u16,
        from_ayah: u16,
        to_surah: u16,
        to_ayah: u16,
        config: FfiHifzPipelineConfig,
    ) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let mut pipeline = HifzPipeline::new_with_assets(
            Arc::clone(&self.reference),
            (from_surah, from_ayah),
            (to_surah, to_ayah),
            config.into(),
            Arc::clone(&guard.alternatives),
            Arc::clone(&guard.v1_constants),
            Arc::clone(&guard.follower_constants),
        )
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!(
                "invalid Hifz passage {from_surah}:{from_ayah}..={to_surah}:{to_ayah}"
            ),
        })?;
        pipeline.set_clock_ms(0);
        let snap = pipeline.snapshot().into_iter().map(Into::into).collect();
        guard.begin_session(ActiveHifzSession::FollowAlong(Box::new(pipeline)));
        Ok(snap)
    }

    /// Starts an `origin/develop` follow-along session using the single `hide_text` boolean
    /// (`recitationHideText`), `check_mistakes` (`recitationCheckMistakes`), and loaded 2-pass
    /// `secondLook` assets over a cross-surah range.
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(check_mistakes = true))]
    pub fn start_follow_session_v1(
        &self,
        from_surah: u16,
        from_ayah: u16,
        to_surah: u16,
        to_ayah: u16,
        hide_text: bool,
        enable_second_look: bool,
        check_mistakes: bool,
    ) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let mut pipeline = HifzPipeline::new_follow_v1_with_checking(
            Arc::clone(&self.reference),
            (from_surah, from_ayah),
            (to_surah, to_ayah),
            hide_text,
            check_mistakes,
            enable_second_look,
            Arc::clone(&guard.alternatives),
            Arc::clone(&guard.v1_constants),
            Arc::clone(&guard.follower_constants),
        )
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!(
                "invalid follow-along passage {from_surah}:{from_ayah}..={to_surah}:{to_ayah}"
            ),
        })?;
        pipeline.set_clock_ms(0);
        let snap = pipeline.snapshot().into_iter().map(Into::into).collect();
        guard.begin_session(ActiveHifzSession::FollowAlong(Box::new(pipeline)));
        Ok(snap)
    }

    /// Starts a whole-Quran Free-Recitation follow-along session matching `origin/develop`
    /// (`services/recitation/v1/engine.ts::startFreeRecitation`):
    ///
    /// Starts unlocked ("Finding your place…") over all 6,236 ayahs using `hint_surah`/`hint_ayah`
    /// and `page_ayat` strictly as soft tie-breakers, emitting zero mistakes until locked onto
    /// the reader's actual starting ayah, then seamlessly transitioning into locked follow-along
    /// + 2-pass `secondLook` checking + auto page-turn.
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(check_mistakes = true))]
    pub fn start_free_follow_session_v1(
        &self,
        hint_surah: Option<u16>,
        hint_ayah: Option<u16>,
        page_ayat: Vec<FfiHifzVerseRef>,
        hide_text: bool,
        enable_second_look: bool,
        check_mistakes: bool,
    ) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let index = guard.ensure_identify_index(&self.reference);
        let (hint, page_pairs) = page_bias(hint_surah, hint_ayah, page_ayat);
        let mut pipeline = HifzPipeline::new_free_follow_v1(
            Arc::clone(&self.reference),
            index,
            hint,
            page_pairs,
            hide_text,
            check_mistakes,
            enable_second_look,
            Arc::clone(&guard.alternatives),
            Arc::clone(&guard.v1_constants),
            Arc::clone(&guard.follower_constants),
        );
        pipeline.set_clock_ms(0);
        let snap = pipeline.snapshot().into_iter().map(Into::into).collect();
        guard.begin_session(ActiveHifzSession::FollowAlong(Box::new(pipeline)));
        Ok(snap)
    }

    /// Returns `true` when the active follow-along session is locked onto a passage (`false` while
    /// still searching / "Finding your place…" in free-recitation mode).
    pub fn is_follow_locked(&self) -> Result<bool, BayaanError> {
        let guard = self.lock_state()?;
        Ok(guard.follow_ref()?.is_locked())
    }

    /// Returns whether mistake checking (`recitationCheckMistakes`) is enabled for the active
    /// follow-along take.
    pub fn is_check_mistakes(&self) -> Result<bool, BayaanError> {
        let guard = self.lock_state()?;
        Ok(guard.follow_ref()?.check_mistakes())
    }

    /// Feeds 16 kHz mono `i16` PCM audio chunks as packed Little-Endian bytes (`len % 2 == 0`).
    ///
    /// Preferred hot-path entrypoint (`FFI_SPEC.md` §1.2): triggers `FfiConverterData` bulk copy
    /// in Swift and unboxed `ByteArray` in Kotlin with zero element-by-element byte-swapping.
    /// Stamps watchdog and judge timeout clocks with the unified monotonic wall clock (NOT the
    /// audio sample clock) so holds and interruptions never trigger false `MicSilent` kills.
    pub fn feed_pcm_chunk_le(&self, pcm_i16_le: Vec<u8>) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.follow_mut()?.push_pcm_at(&pcm, wall_ms);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Explicit wall-clock variant of [`feed_pcm_chunk_le`] allowing callers to supply their
    /// monotonic session clock (`now_ms`) directly.
    pub fn feed_pcm_chunk_le_at(
        &self,
        pcm_i16_le: Vec<u8>,
        now_ms: u64,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.follow_mut()?.push_pcm_at(&pcm, wall_ms);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Drains any trailing padded Tilawa fbank windows at end-of-take (`FFI_SPEC.md` §3.4)
    /// so the final ~320–450 ms of every take are decoded before `finish_session()`.
    pub fn drain_tail_windows(&self) -> Result<FfiHifzTailWindows, BayaanError> {
        let mut guard = self.lock_state()?;
        let (windows, window_count) = match guard.active.as_mut() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => pipe.drain_tail_windows(),
            Some(ActiveHifzSession::Identify(engine)) => engine.drain_tail_windows(),
            Some(ActiveHifzSession::Practice(engine)) => engine.drain_tail_windows(),
            None => {
                return Err(BayaanError::InvalidArgument {
                    message: "no active Hifz session".to_owned(),
                });
            }
        };
        Ok(FfiHifzTailWindows {
            fbank_windows_f32_le: encode_f32_le(&windows),
            window_count,
        })
    }

    /// Feeds Tilawa ONNX CTC `log_probs` (`[frames, vocab]` flattened) as packed Little-Endian
    /// `f32` bytes (`len % 4 == 0`; expects `vocab == 38`).
    pub fn feed_ctc_logits_le(
        &self,
        logits_f32_le: Vec<u8>,
        frames: u32,
        vocab: u32,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let logits = Self::decode_ctc_window(&logits_f32_le, frames, vocab)?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .push_ctc_logits_at(&logits, wall_ms)
            .into())
    }

    /// Explicit wall-clock variant of [`feed_ctc_logits_le`].
    pub fn feed_ctc_logits_le_at(
        &self,
        logits_f32_le: Vec<u8>,
        frames: u32,
        vocab: u32,
        now_ms: u64,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let logits = Self::decode_ctc_window(&logits_f32_le, frames, vocab)?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .push_ctc_logits_at(&logits, wall_ms)
            .into())
    }

    /// Finalizes the active Hifz session, settling trailing aligner words and emitting any
    /// Pass-1 `judge_requests` for final-word suspects before `fail_open_all_pending_judges_le`.
    pub fn finish_session_le(&self) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let diff = guard.follow_mut()?.finish_at(wall_ms).into();
        guard.lifecycle.stop();
        Ok(diff)
    }

    /// Legacy `Vec<i16>` PCM entrypoint retained for Android/Swift transitional compatibility.
    /// Prefer [`feed_pcm_chunk_le`] on hot paths.
    pub fn feed_pcm_chunk(&self, pcm_i16: Vec<i16>) -> Result<FfiHifzPcmStep, BayaanError> {
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.follow_mut()?.push_pcm_at(&pcm_i16, wall_ms);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Legacy `Vec<f32>` CTC entrypoint retained for transitional compatibility.
    /// Prefer [`feed_ctc_logits_le`] on hot paths.
    pub fn feed_ctc_logits(
        &self,
        logits: Vec<f32>,
        frames: u32,
        vocab: u32,
    ) -> Result<FfiHifzStepDiff, BayaanError> {
        if vocab as usize != VOCAB_SIZE {
            return Err(BayaanError::InvalidArgument {
                message: format!("expected CTC vocab size {VOCAB_SIZE}, got {vocab}"),
            });
        }
        let expected = (frames as usize).saturating_mul(VOCAB_SIZE);
        if frames > 0 && logits.len() < expected {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "CTC logits length {} smaller than frames ({frames}) * vocab ({vocab})",
                    logits.len()
                ),
            });
        }
        let slice = if frames > 0 {
            &logits[..expected]
        } else {
            &logits
        };

        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .push_ctc_logits_at(slice, wall_ms)
            .into())
    }

    /// Feeds recognized Arabic text (e.g. from OS speech recognition or text-driven tests)
    /// into the live Tilawa aligner and session tracker.
    pub fn feed_recognized_text(
        &self,
        arabic_text: String,
    ) -> Result<FfiHifzStepDiff, BayaanError> {
        let tokens = arabic_text_to_tilawa_tokens(&arabic_text);
        let logits = synthetic_ctc_logits_for(&tokens);
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .push_ctc_logits_at(&logits, wall_ms)
            .into())
    }

    /// Legacy non-LE session finalize entrypoint retained for transitional compatibility.
    /// Prefer [`finish_session_le`] on hot paths.
    pub fn finish_session(&self) -> Result<FfiHifzStepDiff, BayaanError> {
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let diff = guard.follow_mut()?.finish_at(wall_ms).into();
        guard.lifecycle.stop();
        Ok(diff)
    }
}
