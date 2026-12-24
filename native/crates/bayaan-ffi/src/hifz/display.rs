//! What the reader shows while following: marks, hidden words, page turns.

use bayaan_hifz::marks::is_revealed;
use bayaan_models::{BayaanError, MushafScript, VerseKey};

use super::engine::{ActiveHifzSession, FfiHifzEngine};
use super::text_input::resolve_page_for_word;
use super::{
    FfiHifzAutoPageTurn, FfiHifzMode, FfiHifzRevealedThrough, FfiHifzSessionSummary,
    FfiHifzVerseRef, FfiHifzWordMark, FfiHifzWordState,
};

#[uniffi::export]
impl FfiHifzEngine {
    /// Single-boolean `origin/develop` text hiding toggle (`recitationHideText`).
    ///
    /// When `hidden == false`, reveals EVERY word (`WordVisibility::Visible`) — no invented modes.
    pub fn set_hide_text(&self, hidden: bool) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe
            .set_hide_text(hidden)
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns the monotonic `RevealedThrough` cursor for the active follow-along session.
    pub fn revealed_through(&self) -> Result<Option<FfiHifzRevealedThrough>, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(pipe.revealed_through().map(Into::into))
    }

    /// Returns whether `(surah, ayah, position_1based)` is revealed under `recitationHideText`.
    pub fn is_word_revealed(
        &self,
        surah: u16,
        ayah: u16,
        position_1based: u16,
    ) -> Result<bool, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        if !pipe.is_hide_text() {
            return Ok(true);
        }
        Ok(is_revealed(
            pipe.revealed_through(),
            surah,
            ayah,
            position_1based,
        ))
    }

    /// Returns all active canvas mistake marks (`Missed`, `Wrong`, `Added`) in the follow session.
    pub fn active_marks(&self) -> Result<Vec<FfiHifzWordMark>, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(pipe.active_marks().into_iter().map(Into::into).collect())
    }

    /// Sets the currently displayed Mushaf page (1..=604) used by [`check_auto_page_turn`].
    pub fn set_current_mushaf_page(&self, page: u16) -> Result<(), BayaanError> {
        let mut guard = self.lock_state()?;
        guard.current_page = Some(page);
        Ok(())
    }

    /// Checks whether the active locked recitation cursor crossed onto a different Mushaf page
    /// and emits an [`FfiHifzAutoPageTurn`] event when it did.
    pub fn check_auto_page_turn(
        &self,
        script: MushafScript,
    ) -> Result<Option<FfiHifzAutoPageTurn>, BayaanError> {
        let mut guard = self.lock_state()?;
        let loc = match guard.active.as_ref() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => pipe.current_verse_location(),
            Some(ActiveHifzSession::Identify(engine)) => engine.current_verse_location(),
            Some(ActiveHifzSession::Practice(engine)) => engine.current_verse_location(),
            None => None,
        };
        let Some((surah, ayah, word_in_ayah)) = loc else {
            return Ok(None);
        };
        let key = VerseKey::new(surah, ayah)?;
        let to_page = resolve_page_for_word(&self.reference, script, key, word_in_ayah)?;
        match guard.current_page {
            Some(from_page) if from_page != to_page => {
                guard.current_page = Some(to_page);
                Ok(Some(FfiHifzAutoPageTurn {
                    from_page,
                    to_page,
                    surah,
                    ayah,
                    word_in_ayah,
                }))
            }
            Some(_) => Ok(None),
            None => {
                guard.current_page = Some(to_page);
                Ok(None)
            }
        }
    }

    /// Returns all other ayahs in Mushaf order with identical wording (`identicalAyat.ts`).
    pub fn identical_ayat_of(&self, surah: u16, ayah: u16) -> Vec<FfiHifzVerseRef> {
        self.reference
            .identical_ayat_of(surah, ayah)
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Changes masking mode mid-session and returns changed words.
    pub fn set_mode(&self, mode: FfiHifzMode) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe
            .set_mode(mode.into())
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Reveals the next unrecited word as a peek (half accuracy credit).
    pub fn peek_next_word(&self) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.peek_next_word().into_iter().map(Into::into).collect())
    }

    /// Reveals the rest of the current ayah as a peek.
    pub fn peek_next_ayah(&self) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.peek_next_ayah().into_iter().map(Into::into).collect())
    }

    /// Returns the full snapshot of all words in the active session.
    pub fn snapshot(&self) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let guard = self.lock_state()?;
        let snap = match guard.active.as_ref() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => pipe.snapshot(),
            Some(ActiveHifzSession::Practice(engine)) => engine.snapshot(),
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: "no active passage Hifz/Practice session".to_owned(),
                });
            }
        };
        Ok(snap.into_iter().map(Into::into).collect())
    }

    /// Returns the live summary for the active session.
    pub fn summary(&self) -> Result<FfiHifzSessionSummary, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(pipe.summary().into())
    }
}
