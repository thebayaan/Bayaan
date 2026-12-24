//! Passage reveal cursor (`reveal.ts`), mistake mark tap hit-testing (`recitationTap.ts`),
//! auto page-turn events, and interruption/recovery session lifecycle (`sessionRunner.ts`).
//!
//! Strictly matches `origin/develop` (`e7495f2e`) semantics with zero invented modes.

use crate::reference::ReferenceIndex;

// ── Passage Hide & Reveal (`services/recitation/reveal.ts`) ─────────────────

/// Position sentinel meaning "the whole ayah is revealed" (`reveal.ts::WHOLE_AYAH`).
pub const WHOLE_AYAH: u16 = u16::MAX;

/// Monotonic forward reveal cursor (`services/recitation/reveal.ts::RevealedThrough`).
///
/// Every word up to and including `(surah, ayah, position)` (1-based word position) is shown;
/// everything after it is hidden while `recitationHideText` is `true`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub struct RevealedThrough {
    /// 1-based surah number.
    pub surah: u16,
    /// 1-based ayah number.
    pub ayah: u16,
    /// Last 1-based word position revealed in `(surah, ayah)` (`WHOLE_AYAH` = whole ayah).
    pub position: u16,
}

impl RevealedThrough {
    /// Creates a reveal cursor at `(surah, ayah, position)`.
    #[must_use]
    pub const fn new(surah: u16, ayah: u16, position: u16) -> Self {
        Self {
            surah,
            ayah,
            position,
        }
    }
}

/// Returns the later of `current` and `next` (`reveal.ts::advanceRevealed`).
#[must_use]
pub fn advance_revealed(
    current: Option<RevealedThrough>,
    next: RevealedThrough,
) -> RevealedThrough {
    match current {
        Some(c) if c >= next => c,
        _ => next,
    }
}

/// Returns `true` when `(surah, ayah, position)` (1-based word position) is at or before
/// `through` (`reveal.ts::isRevealed`).
#[must_use]
pub fn is_revealed(through: Option<RevealedThrough>, surah: u16, ayah: u16, position: u16) -> bool {
    let Some(t) = through else {
        return false;
    };
    if surah != t.surah {
        return surah < t.surah;
    }
    if ayah != t.ayah {
        return ayah < t.ayah;
    }
    position <= t.position
}

/// The 1-based Mushaf position of the reference's 0-based word `word`. The two differ only at
/// 37:130, where the reference splits إِلْ يَاسِينَ and the Mushaf has one word
/// (`recitedWord.ts::TILAWA_WORD_OVERRIDES`).
#[must_use]
pub fn mushaf_word_position(surah: u16, ayah: u16, word: u16) -> u16 {
    if (surah, ayah) == (37, 130) && word >= 2 {
        3
    } else {
        word.saturating_add(1)
    }
}

/// Quran structural facts required by [`peek_word`] and [`peek_ayah`] (`reveal.ts::RevealSource`).
pub trait RevealSource {
    /// Number of ayahs in `surah` (1..=114).
    fn ayah_count(&self, surah: u16) -> u16;
    /// Last 1-based word position in `(surah, ayah)`, excluding the ayah-number medallion.
    fn last_position(&self, surah: u16, ayah: u16) -> u16;
}

impl RevealSource for ReferenceIndex {
    fn ayah_count(&self, surah: u16) -> u16 {
        self.surah_ayah_count(surah)
    }

    fn last_position(&self, surah: u16, ayah: u16) -> u16 {
        self.words_in_ayah(surah, ayah)
            .and_then(|words| words.checked_sub(1))
            .map_or(0, |last| mushaf_word_position(surah, ayah, last))
    }
}

fn next_ayah_ref(surah: u16, ayah: u16, source: &dyn RevealSource) -> Option<(u16, u16)> {
    let count = source.ayah_count(surah);
    if ayah < count {
        return Some((surah, ayah + 1));
    }
    if surah < 114 {
        let next_s = surah + 1;
        if source.ayah_count(next_s) > 0 {
            return Some((next_s, 1));
        }
    }
    None
}

fn is_ayah_complete(through: RevealedThrough, source: &dyn RevealSource) -> bool {
    through.position >= source.last_position(through.surah, through.ayah)
}

/// Peeks the next hidden word after `through`, or the first word of `start` before anything is
/// revealed (`reveal.ts::peekWord`).
#[must_use]
pub fn peek_word(
    through: Option<RevealedThrough>,
    start: (u16, u16),
    source: &dyn RevealSource,
) -> RevealedThrough {
    let Some(cur) = through else {
        return RevealedThrough::new(start.0, start.1, 1);
    };
    if !is_ayah_complete(cur, source) {
        return RevealedThrough::new(cur.surah, cur.ayah, cur.position.saturating_add(1));
    }
    match next_ayah_ref(cur.surah, cur.ayah, source) {
        Some((s, a)) => RevealedThrough::new(s, a, 1),
        None => cur,
    }
}

/// Peeks the rest of the current ayah, or the whole next ayah when the current ayah is already
/// fully revealed (`reveal.ts::peekAyah`).
#[must_use]
pub fn peek_ayah(
    through: Option<RevealedThrough>,
    start: (u16, u16),
    source: &dyn RevealSource,
) -> RevealedThrough {
    let Some(cur) = through else {
        return RevealedThrough::new(start.0, start.1, WHOLE_AYAH);
    };
    if !is_ayah_complete(cur, source) {
        return RevealedThrough::new(cur.surah, cur.ayah, WHOLE_AYAH);
    }
    match next_ayah_ref(cur.surah, cur.ayah, source) {
        Some((s, a)) => RevealedThrough::new(s, a, WHOLE_AYAH),
        None => cur,
    }
}

// ── Mistake Marks & `markAtChar` Tap Lookup (`recitationTap.ts`) ────────────

/// Kind of visible canvas mistake mark (`wordMarks.ts::MarkKind`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum WordMarkKind {
    /// Word was omitted / skipped.
    Missed,
    /// A different / mispronounced word was recited.
    Wrong,
    /// Extra word(s) heard in the gap immediately before this word.
    Added,
}

/// Status of a mistake mark (`wordMarks.ts::MarkStatus`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum WordMarkStatus {
    Suspect,
    Checking,
    Mistake,
    Corrected,
    Noted,
}

/// One live recitation mistake mark shown on a Mushaf page (`wordMarks.ts::WordMark`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RecitationWordMark {
    /// 1-based surah number.
    pub surah: u16,
    /// 1-based ayah number.
    pub ayah: u16,
    /// 0-based word index within the ayah (Tilawa index).
    pub word: u16,
    /// Total words in `(surah, ayah)`.
    pub total_words: u16,
    /// Kind (`Missed`, `Wrong`, `Added`).
    pub kind: WordMarkKind,
    /// Lifecycle status (`Mistake`, `Corrected`, etc.).
    pub status: WordMarkStatus,
    /// Audio-clock timestamp (ms) when first suspected.
    pub since_ms: u64,
}

/// Character span of one Mushaf line word, used by [`mark_at_char`] (`lineWordSpans.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct LineWordCharSpan {
    /// Start character index (inclusive) in the line string.
    pub start_char: u32,
    /// End character index of the word letters (inclusive) in the line string.
    pub word_end_char: u32,
    /// 1-based surah number.
    pub surah: u16,
    /// 1-based ayah number.
    pub ayah: u16,
    /// 1-based Hafs word position in the ayah (`wordPositionInVerse`).
    pub word_position_1based: u16,
}

fn mark_on_span(
    span: &LineWordCharSpan,
    marks: &[RecitationWordMark],
    added: bool,
) -> Option<RecitationWordMark> {
    for &m in marks {
        if m.surah != span.surah || m.ayah != span.ayah {
            continue;
        }
        if (m.kind == WordMarkKind::Added) != added {
            continue;
        }
        if mushaf_word_position(m.surah, m.ayah, m.word) == span.word_position_1based {
            return Some(m);
        }
    }
    None
}

/// Finds the recitation mark under tapped character `char_index` on a Mushaf line
/// (exact 1:1 port of `develop-ref/components/mushaf/skia/recitationTap.ts::markAtChar`).
///
/// Rules:
/// 1. When tapping inside a word (`start_char <= char_index <= word_end_char`), red marks
///    (`Missed`/`Wrong`) take precedence over an `Added` mark on that same word.
/// 2. An `Added` mark sits in the narrow gap immediately before its word, so tapping either
///    the gap (`char_index == start_char - 1` or `char_index == start_char`) OR anywhere on
///    that word (when no red mark is present) hits the `Added` mark.
#[must_use]
pub fn mark_at_char(
    spans: &[LineWordCharSpan],
    char_index: u32,
    marks: &[RecitationWordMark],
) -> Option<RecitationWordMark> {
    if marks.is_empty() {
        return None;
    }
    if let Some(on) = spans
        .iter()
        .find(|s| char_index >= s.start_char && char_index <= s.word_end_char)
        && let Some(found) =
            mark_on_span(on, marks, false).or_else(|| mark_on_span(on, marks, true))
    {
        return Some(found);
    }
    let after = spans.iter().find(|s| {
        char_index == s.start_char || (s.start_char > 0 && char_index == s.start_char - 1)
    });
    after.and_then(|s| mark_on_span(s, marks, true))
}

// ── Cross-Page Auto-Turn Event ──────────────────────────────────────────────

/// Emitted when the active locked recitation cursor crosses onto a different Mushaf page.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AutoPageTurnEvent {
    pub from_page: u16,
    pub to_page: u16,
    pub surah: u16,
    pub ayah: u16,
    pub word_in_ayah: u16,
}

// ── Interruption, Hold & Watchdog Lifecycle (`sessionRunner.ts`) ────────────

/// No PCM chunk for this long while listening means the microphone died (`sessionRunner.ts`).
pub const MIC_SILENT_MS: u64 = 3_000;
/// An OS audio interruption lasting this long ends the session (`sessionRunner.ts`).
pub const INTERRUPTION_GIVE_UP_MS: u64 = 60_000;
/// Idle unload deadline after a session stops (`sessionRunner.ts`).
pub const IDLE_UNLOAD_MS: u64 = 5 * 60 * 1_000;

/// Active lifecycle state of a recitation listening session (`sessionRunner.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum RecitationLifecycleState {
    #[default]
    Idle,
    Downloading,
    Loading,
    Listening,
    /// Paused by OS audio interruption (phone call, Siri, etc.).
    Paused,
    /// Held while the user inspects a mistake sheet (mic open, PCM ignored).
    Held,
    Stopping,
    Error,
}

/// Reason a listening session stopped (`sessionRunner.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RecitationStopReason {
    User,
    Completed,
    NotFound,
    MicSilent,
    Interruption,
    Background,
    Superseded,
    ModelRemoved,
}

/// Pure-Rust interruption, hold, and watchdog transition state machine matching `sessionRunner.ts`.
#[derive(Debug, Clone, Default)]
pub struct SessionLifecycleTracker {
    state: RecitationLifecycleState,
    last_chunk_at_ms: u64,
    paused_at_ms: Option<u64>,
    held: bool,
}

impl SessionLifecycleTracker {
    /// Creates an idle lifecycle tracker.
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// Current lifecycle state.
    #[must_use]
    pub fn state(&self) -> RecitationLifecycleState {
        self.state
    }

    /// True when PCM input should be dropped (paused or held).
    #[must_use]
    pub fn should_ignore_pcm(&self) -> bool {
        self.held || self.state != RecitationLifecycleState::Listening
    }

    /// Marks the session as actively listening at `now_ms`.
    pub fn start_listening(&mut self, now_ms: u64) {
        self.state = RecitationLifecycleState::Listening;
        self.last_chunk_at_ms = now_ms;
        self.paused_at_ms = None;
        self.held = false;
    }

    /// Records arrival of a microphone PCM chunk at `now_ms` (resets watchdog).
    pub fn on_pcm_chunk(&mut self, now_ms: u64) {
        self.last_chunk_at_ms = now_ms;
    }

    /// Transitions `Listening -> Paused` when an OS audio interruption begins.
    /// Returns `true` if state transitioned.
    pub fn on_interruption_began(&mut self, now_ms: u64) -> bool {
        if self.state != RecitationLifecycleState::Listening
            && self.state != RecitationLifecycleState::Held
        {
            return false;
        }
        self.state = RecitationLifecycleState::Paused;
        self.paused_at_ms = Some(now_ms);
        true
    }

    /// Handles the end of an OS audio interruption.
    ///
    /// If `mic_resumed` is `true`, restores `Listening` (or `Held` if still held) and returns
    /// `None`; otherwise stops the session with `Some(RecitationStopReason::Interruption)`.
    pub fn on_interruption_ended(
        &mut self,
        now_ms: u64,
        mic_resumed: bool,
    ) -> Option<RecitationStopReason> {
        if self.state != RecitationLifecycleState::Paused {
            return None;
        }
        self.paused_at_ms = None;
        if !mic_resumed {
            self.state = RecitationLifecycleState::Idle;
            self.held = false;
            return Some(RecitationStopReason::Interruption);
        }
        self.last_chunk_at_ms = now_ms;
        self.state = if self.held {
            RecitationLifecycleState::Held
        } else {
            RecitationLifecycleState::Listening
        };
        None
    }

    /// Holds the session while the reader inspects a mistake (`sessionRunner.ts::holdSession`).
    pub fn hold(&mut self) -> bool {
        if self.state != RecitationLifecycleState::Listening {
            return false;
        }
        self.held = true;
        self.state = RecitationLifecycleState::Held;
        true
    }

    /// Releases a held session (`sessionRunner.ts::releaseSession`).
    pub fn release(&mut self, now_ms: u64) -> bool {
        if !self.held {
            return false;
        }
        self.held = false;
        self.last_chunk_at_ms = now_ms;
        if self.state == RecitationLifecycleState::Held {
            self.state = RecitationLifecycleState::Listening;
        }
        true
    }

    /// Checks microphone silence (`> 3000 ms`) and interruption timeout (`>= 60_000 ms`).
    pub fn check_watchdog(&mut self, now_ms: u64) -> Option<RecitationStopReason> {
        match self.state {
            RecitationLifecycleState::Listening => {
                if now_ms.saturating_sub(self.last_chunk_at_ms) > MIC_SILENT_MS {
                    self.state = RecitationLifecycleState::Idle;
                    return Some(RecitationStopReason::MicSilent);
                }
                None
            }
            RecitationLifecycleState::Paused => {
                if let Some(since) = self.paused_at_ms
                    && now_ms.saturating_sub(since) >= INTERRUPTION_GIVE_UP_MS
                {
                    self.state = RecitationLifecycleState::Idle;
                    self.paused_at_ms = None;
                    self.held = false;
                    return Some(RecitationStopReason::Interruption);
                }
                None
            }
            _ => None,
        }
    }

    /// Stops the session cleanly back to `Idle`.
    pub fn stop(&mut self) {
        self.state = RecitationLifecycleState::Idle;
        self.paused_at_ms = None;
        self.held = false;
    }
}

// @ai-start
#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    /// 37:130, four Tilawa words on three Mushaf words, and 37:131.
    pub(crate) const SAFFAT: &str = r#"{"version":"ref-v3",
        "inventory":{"compact_tokens":"|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"},
        "ayahs":[{"s":37,"a":130,"w":["ب","ت","ث","ج"],"p":"ب|ت|ث|ج","o":[0,2,4,6]},
                 {"s":37,"a":131,"w":["د"],"p":"د","o":[0]}]}"#;

    #[test]
    fn the_two_tilawa_words_of_ilyasin_are_one_mushaf_word() {
        let index = ReferenceIndex::from_json_bytes(SAFFAT.as_bytes()).expect("ref");
        assert_eq!(index.last_position(37, 130), 3);
        let through = Some(RevealedThrough::new(37, 130, 3));
        assert_eq!(
            peek_word(through, (37, 130), &index),
            RevealedThrough::new(37, 131, 1)
        );
        assert_eq!(
            peek_ayah(through, (37, 130), &index),
            RevealedThrough::new(37, 131, WHOLE_AYAH)
        );

        let span = LineWordCharSpan {
            start_char: 10,
            word_end_char: 18,
            surah: 37,
            ayah: 130,
            word_position_1based: 3,
        };
        for word in [2, 3] {
            let mark = RecitationWordMark {
                surah: 37,
                ayah: 130,
                word,
                total_words: 4,
                kind: WordMarkKind::Wrong,
                status: WordMarkStatus::Mistake,
                since_ms: 0,
            };
            assert_eq!(mark_at_char(&[span], 12, &[mark]), Some(mark), "{word}");
        }
    }
}
// @ai-end
