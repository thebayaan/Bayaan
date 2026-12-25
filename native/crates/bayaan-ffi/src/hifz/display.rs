//! What the reader shows while following: marks, hidden words, page turns.

use bayaan_hifz::marks::is_revealed;
use bayaan_models::{BayaanError, MushafScript, VerseKey};

use super::engine::{ActiveHifzSession, FfiHifzEngine, WordLocation, ayah_of, page_bias};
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
    ///
    /// Once a take has looked for a page turn, a page other than the one last set or turned to is
    /// one the reader opened by hand: [`check_auto_page_turn`] leaves it open until the recited
    /// ayah changes, or until the next word when that ayah is on this page.
    pub fn set_current_mushaf_page(&self, page: u16) -> Result<(), BayaanError> {
        let mut guard = self.lock_state()?;
        if guard.page_checked && guard.current_page.is_some_and(|open| open != page) {
            guard.page_hold = Some(guard.recited_word());
        }
        guard.current_page = Some(page);
        Ok(())
    }

    /// Call during a free take when the open page changes, with what
    /// [`start_free_follow_session_v1`](Self::start_free_follow_session_v1) takes for that page.
    /// The next search for the reader's place, and a peek made while it goes on with nothing
    /// revealed yet, start there. A locked passage and revealed words stay, and a fixed passage is
    /// not affected. [`set_current_mushaf_page`](Self::set_current_mushaf_page) is still needed.
    pub fn set_page_hint(
        &self,
        hint_surah: Option<u16>,
        hint_ayah: Option<u16>,
        page_ayat: Vec<FfiHifzVerseRef>,
    ) -> Result<(), BayaanError> {
        let (hint, page) = page_bias(hint_surah, hint_ayah, page_ayat);
        self.lock_state()?.follow_mut()?.set_page_hint(hint, page);
        Ok(())
    }

    /// Checks whether the active locked recitation moved onto a different Mushaf page and emits
    /// an [`FfiHifzAutoPageTurn`] event when it did (`hooks/useMushafAutoPageTurn.ts`).
    ///
    /// With the text shown, the page turns as its last word is recited. With the text hidden, it
    /// turns on the next page's first word, so that page is not given away.
    pub fn check_auto_page_turn(
        &self,
        script: MushafScript,
    ) -> Result<Option<FfiHifzAutoPageTurn>, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.page_checked = true;
        let recited = guard.recited_word();
        let place = match guard.active.as_ref() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => match pipe.current_verse_location() {
                Some(expected) if pipe.is_hide_text() => Some(recited.unwrap_or(expected)),
                expected => expected,
            },
            _ => recited,
        };
        let Some((surah, ayah, word_in_ayah)) = place else {
            return Ok(None);
        };
        let page_of = |(surah, ayah, word): WordLocation| {
            resolve_page_for_word(&self.reference, script, VerseKey::new(surah, ayah)?, word)
        };
        let to_page = page_of((surah, ayah, word_in_ayah))?;
        if let Some(held) = guard.page_hold {
            let recited_page = recited.map(page_of).transpose()?;
            let is_same_ayah = held.map(ayah_of) == recited.map(ayah_of);
            if held == recited || (is_same_ayah && guard.current_page != recited_page) {
                return Ok(None);
            }
            guard.page_hold = None;
        }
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

    /// The outcome of every word of the take, passages left behind included: one row a word, in
    /// Quran order, to save once the take is finished. Only words read or marked have a row, and
    /// none has while mistake checking is off. A dismissed mistake, or one read again right, is
    /// `Revealed`: `dismissed_mistakes` and `active_marks` say which, and hold the added sounds.
    /// `visibility` is always `Visible`; whether the text was hidden when a word was judged is not
    /// kept. `index` counts in the current passage, and is `u32::MAX` for a word outside it.
    pub fn take_word_states(&self) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(pipe
            .take_word_outcomes()
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns the live summary for the active session.
    pub fn summary(&self) -> Result<FfiHifzSessionSummary, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(pipe.summary().into())
    }
}
