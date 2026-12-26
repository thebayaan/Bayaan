// @ai-generated
//! Regression tests for recitation over UniFFI: auto page-turn, the stop reason of a silent
//! practice take, marks on `37:130`, and the rewayah in verse links.

#![deny(clippy::unwrap_used)]

use std::ops::Range;
use std::sync::Arc;

use bayaan_ffi::hifz_mushaf_word_position;
use bayaan_ffi::{
    FfiHifzEngine, FfiHifzLineWordCharSpan, FfiHifzVerseRef, FfiHifzWordMarkKind, FfiPracticeMode,
    FfiPracticeOutcome, FfiPracticeStopReason, FfiPracticeTarget, FfiTilawaEngineVersion,
    hifz_mark_at_char, share_anchor_url, share_verse_url,
};
use bayaan_hifz::fbank::SAMPLE_RATE;
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::{BLANK, VOCAB_SIZE};
use bayaan_models::MushafScript;

const REF_MINI: &[u8] = include_bytes!("../../bayaan-hifz/tests/fixtures/ref-mini.json");

/// `37:130` and `37:131` as `ref-v3.json` has them.
const REF_SAFFAT: &str = r#"{"version":"ref-v3","inventory":{"id":"tilawa-atomic-v3","size":38,"compact_tokens":"|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"},"ayahs":[{"s":37,"a":130,"w":["سَلَـٰمٌ","عَلَىٰٓ","إِلْ","يَاسِينَ"],"p":"سaلAمuن|عaلA|ءiل|يAسIن","o":[0,8,13,17]},{"s":37,"a":131,"w":["إِنَّا","كَذَٰلِكَ","نَجْزِى","ٱلْمُحْسِنِينَ"],"p":"ءiنA|كaذAلiكa|نaجزi|لمuحسiنIن","o":[0,5,14,20]}]}"#;

/// An engine and the corpus it follows, to recite to it word by word.
struct Reader {
    engine: Arc<FfiHifzEngine>,
    corpus: ReferenceIndex,
}

impl Reader {
    fn new(corpus: &[u8]) -> Self {
        Self {
            engine: FfiHifzEngine::new_from_ref_bytes(corpus.to_vec()).expect("engine"),
            corpus: ReferenceIndex::from_json_bytes(corpus).expect("corpus"),
        }
    }

    /// Follows `from..=to` with mistake checking on.
    fn follow(&self, from: (u16, u16), to: (u16, u16), hide_text: bool, second_look: bool) {
        self.engine
            .start_follow_session_v1(from.0, from.1, to.0, to.1, hide_text, second_look, true)
            .expect("start follow-along");
    }

    /// Recites words of an ayah, by 0-based index.
    fn recite_words(&self, (surah, ayah): (u16, u16), words: Range<u32>) {
        let (first, _) = self.corpus.ayah_word_range(surah, ayah).expect("ayah");
        for word in words {
            self.say(self.corpus.primary_form(first + word));
        }
    }

    fn recite(&self, (surah, ayah): (u16, u16)) {
        let words = self.corpus.words_in_ayah(surah, ayah).expect("ayah");
        self.recite_words((surah, ayah), 0..u32::from(words));
    }

    /// Feeds the model output for these sounds, one 8-frame window at a time.
    fn say(&self, sounds: &[u8]) {
        let frames: Vec<u8> = sounds.iter().flat_map(|&s| [s, s, BLANK]).collect();
        for window in frames.chunks(8) {
            self.engine
                .feed_ctc_logits_le(model_output(window), window.len() as u32, VOCAB_SIZE as u32)
                .expect("feed model output");
        }
    }

    fn hear(&self, pcm_i16_le: Vec<u8>) {
        self.engine.feed_pcm_chunk_le(pcm_i16_le).expect("feed PCM");
    }

    fn open_page(&self, page: u16) {
        self.engine.set_current_mushaf_page(page).expect("set page");
    }

    /// The `(from, to)` pages of an auto page-turn due now.
    fn page_turn(&self) -> Option<(u16, u16)> {
        self.engine
            .check_auto_page_turn(MushafScript::Madani1421)
            .expect("check page turn")
            .map(|turn| (turn.from_page, turn.to_page))
    }
}

fn model_output(frames: &[u8]) -> Vec<u8> {
    let mut log_probs = vec![-12.0f32; frames.len() * VOCAB_SIZE];
    for (row, &token) in frames.iter().enumerate() {
        log_probs[row * VOCAB_SIZE + usize::from(token)] = -0.02;
    }
    log_probs.iter().flat_map(|v| v.to_le_bytes()).collect()
}

fn silence_le(ms: usize) -> Vec<u8> {
    vec![0; SAMPLE_RATE * ms / 1_000 * 2]
}

fn speech_le(ms: usize) -> Vec<u8> {
    (0..SAMPLE_RATE * ms / 1_000)
        .map(|i| {
            let t = i as f32 / SAMPLE_RATE as f32;
            let v = 0.25 * (std::f32::consts::TAU * 240.0 * t).sin()
                + 0.10 * (std::f32::consts::TAU * 720.0 * t).sin();
            (v * 32_767.0) as i16
        })
        .flat_map(i16::to_le_bytes)
        .collect()
}

/// `ayahs` ayahs of surah 2, five made-up words each, no two ayahs alike.
fn long_corpus(ayahs: u16) -> Vec<u8> {
    const LETTERS: [char; 12] = ['ب', 'ج', 'د', 'ر', 'ف', 'ل', 'م', 'ن', 'و', 'ي', 'ح', 'ك'];
    const VOWELS: [char; 3] = ['a', 'i', 'u'];
    let entries: Vec<String> = (1..=usize::from(ayahs))
        .map(|a| {
            let words: Vec<String> = (0..5)
                .map(|w| {
                    let code = a * 131 + w * 17 + 5;
                    [
                        LETTERS[code % 12],
                        VOWELS[w % 3],
                        LETTERS[(code / 12 + 3) % 12],
                        VOWELS[(a + w) % 3],
                        LETTERS[(code / 144 + 7) % 12],
                        VOWELS[(a + 2) % 3],
                    ]
                    .iter()
                    .collect()
                })
                .collect();
            format!(
                r#"{{"s":2,"a":{a},"w":["{}"],"p":"{}","o":[0,7,14,21,28]}}"#,
                words.join(r#"",""#),
                words.join("|")
            )
        })
        .collect();
    format!(
        r#"{{"version":"ref-v3","inventory":{{"compact_tokens":"|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"}},"ayahs":[{}]}}"#,
        entries.join(",")
    )
    .into_bytes()
}

#[test]
fn hidden_text_keeps_the_page_until_the_next_one_is_recited() {
    let reader = Reader::new(REF_MINI);
    reader.follow((1, 6), (2, 2), true, false);
    reader.open_page(1);

    reader.recite((1, 6));
    reader.recite((1, 7));
    assert_eq!(reader.page_turn(), None, "page 2 shown before any of it");
    reader.engine.peek_next_word().expect("peek into page 2");
    assert_eq!(reader.page_turn(), None, "a peek is not a recitation");

    reader.recite((2, 1));
    assert_eq!(reader.page_turn(), Some((1, 2)));
    assert_eq!(reader.page_turn(), None);
}

#[test]
fn shown_text_turns_the_page_on_its_last_word() {
    let reader = Reader::new(REF_MINI);
    reader.follow((1, 6), (2, 2), true, false);
    reader.open_page(1);
    reader.recite((1, 6));
    reader.recite((1, 7));
    assert_eq!(reader.page_turn(), None);

    // Showing the text again lifts the wait.
    reader.engine.set_hide_text(false).expect("show text");
    assert_eq!(reader.page_turn(), Some((1, 2)));
}

/// The expected word waits on a suspected mistake until its check is answered. The page follows
/// the reader meanwhile.
#[test]
fn hidden_text_turns_the_page_while_a_mistake_before_it_is_checked() {
    let reader = Reader::new(REF_MINI);
    reader.follow((1, 6), (2, 2), true, true);
    reader.open_page(1);
    reader.hear(silence_le(400));
    reader.hear(speech_le(4_000));

    reader.recite((1, 6));
    reader.recite_words((1, 7), 0..8);
    reader.recite_words((112, 3), 0..1); // instead of the last word of page 1
    reader.recite((2, 1));
    reader.recite_words((2, 2), 0..2);

    let stats = reader.engine.judge_stats().expect("judge stats");
    assert_eq!(stats.pending_count, 1, "the check is still running");
    assert_eq!(reader.page_turn(), Some((1, 2)));
}

/// A free recitation follows 60 ayahs at a time. Pausing at the end of a page can roll it on to
/// the next 60, where no word is recited yet.
#[test]
fn hidden_text_keeps_the_page_when_the_followed_window_rolls_on() {
    let reader = Reader::new(&long_corpus(80));
    reader.open_page(2);
    reader
        .engine
        .start_free_follow_session_v1(None, None, Vec::new(), true, false, true)
        .expect("start free recitation");
    reader.hear(silence_le(400));
    reader.hear(speech_le(800));

    // Page 8 ends with 2:57, 20 words before the end of 2:2..=2:61.
    let mut last_page = 2;
    for ayah in 2..=57 {
        reader.recite((2, ayah));
        if let Some((_, to)) = reader.page_turn() {
            last_page = to;
        }
    }
    assert_eq!(last_page, 8);

    reader.hear(silence_le(2_000));
    let first = reader.engine.snapshot().expect("snapshot")[0];
    assert_eq!((first.surah, first.ayah), (2, 58), "a new window");
    assert_eq!(reader.page_turn(), None, "page 9 shown before any of it");

    reader.recite_words((2, 58), 0..1);
    assert_eq!(reader.page_turn(), Some((8, 9)));
}

#[test]
fn a_page_opened_by_hand_stays_open_until_the_recited_ayah_changes() {
    for hide_text in [false, true] {
        let reader = Reader::new(REF_MINI);
        reader.follow((1, 6), (2, 3), hide_text, false);
        reader.open_page(1);
        for ayah in [(1, 6), (1, 7), (2, 1)] {
            reader.recite(ayah);
        }
        reader.recite_words((2, 2), 0..2);
        assert_eq!(reader.page_turn(), Some((1, 2)));

        reader.open_page(1);
        for word in 2..7 {
            reader.recite_words((2, 2), word..word + 1);
            assert_eq!(reader.page_turn(), None, "still reciting 2:2 (word {word})");
        }
        reader.recite_words((2, 3), 0..1);
        assert_eq!(reader.page_turn(), Some((1, 2)));
        assert_eq!(reader.page_turn(), None);
    }
}

#[test]
fn a_page_opened_before_reciting_stays_open_until_the_first_word() {
    let reader = Reader::new(REF_MINI);
    reader.open_page(1);
    reader.follow((2, 2), (2, 3), false, false);
    assert_eq!(reader.page_turn(), Some((1, 2)), "to the passage");

    reader.open_page(1);
    assert_eq!(reader.page_turn(), None);
    reader.recite_words((2, 2), 0..1);
    assert_eq!(reader.page_turn(), Some((1, 2)));
}

#[test]
fn going_back_to_the_recited_page_by_hand_ends_the_hold() {
    let reader = Reader::new(REF_MINI);
    reader.follow((1, 6), (2, 2), false, false);
    reader.open_page(1);
    reader.recite((1, 6));
    reader.recite_words((1, 7), 0..4);
    assert_eq!(reader.page_turn(), None);

    reader.open_page(2);
    assert_eq!(reader.page_turn(), None);
    reader.open_page(1);
    assert_eq!(reader.page_turn(), None);

    reader.recite_words((1, 7), 4..9);
    assert_eq!(reader.page_turn(), Some((1, 2)));
}

/// With the text shown the page turns on its last word, so the last recited word is on the page
/// the reader goes back to.
#[test]
fn going_back_after_an_automatic_turn_lasts_until_the_next_word() {
    let reader = Reader::new(REF_MINI);
    reader.follow((1, 6), (2, 2), false, false);
    reader.open_page(1);
    reader.recite((1, 6));
    reader.recite((1, 7));
    assert_eq!(reader.page_turn(), Some((1, 2)));

    reader.open_page(1);
    for _ in 0..3 {
        assert_eq!(reader.page_turn(), None, "no new word");
    }
    reader.recite_words((2, 1), 0..1);
    assert_eq!(reader.page_turn(), Some((1, 2)));
}

#[test]
fn a_page_opened_by_hand_does_not_hold_the_next_take() {
    let reader = Reader::new(REF_MINI);
    reader.follow((2, 2), (2, 3), false, false);
    reader.open_page(2);
    reader.recite_words((2, 2), 0..3);
    assert_eq!(reader.page_turn(), None);
    reader.open_page(1);
    assert_eq!(reader.page_turn(), None);

    reader.follow((2, 2), (2, 3), false, false);
    assert_eq!(reader.page_turn(), Some((1, 2)));
}

/// iOS hands the open page over with the first check of a take, when words are recited already.
#[test]
fn a_page_opened_between_takes_does_not_hold_the_next_one() {
    let reader = Reader::new(REF_MINI);
    reader.follow((1, 6), (1, 7), false, false);
    reader.open_page(1);
    reader.recite_words((1, 6), 0..2);
    assert_eq!(reader.page_turn(), None);

    reader.follow((1, 6), (1, 7), false, false);
    reader.recite_words((1, 6), 0..1);
    reader.open_page(5);
    assert_eq!(reader.page_turn(), Some((5, 1)));

    reader.open_page(5);
    assert_eq!(reader.page_turn(), None, "opened by hand during the take");
}

fn practice(from: (u16, u16), to: (u16, u16)) -> FfiPracticeTarget {
    FfiPracticeTarget {
        from_surah: Some(from.0),
        from_ayah: Some(from.1),
        to_surah: Some(to.0),
        to_ayah: Some(to.1),
        mode: FfiPracticeMode::Correction,
        accept: Vec::<FfiHifzVerseRef>::new(),
        timeout_ms: 0,
        dismissed_flag_keys: Vec::new(),
        engine_version: FfiTilawaEngineVersion::V1,
    }
}

/// Silence decodes no window, so the PCM step is the only place a host can learn of the timeout.
#[test]
fn a_silent_practice_take_stops_as_not_found_after_25_seconds() {
    let engine = FfiHifzEngine::new_from_ref_bytes(REF_MINI.to_vec()).expect("engine");
    engine
        .start_practice_session(practice((1, 1), (1, 4)))
        .expect("start practice");

    for second in 1..=24 {
        let step = engine
            .practice_feed_pcm_chunk_le(silence_le(1_000))
            .expect("silence");
        assert_eq!(step.window_count, 0);
        assert_eq!(step.should_stop_reason, None, "after {second} s");
    }
    let step = engine
        .practice_feed_pcm_chunk_le(silence_le(1_000))
        .expect("silence");
    assert_eq!(step.window_count, 0);
    assert_eq!(
        step.should_stop_reason,
        Some(FfiPracticeStopReason::NotFound)
    );
    let step = engine
        .practice_feed_pcm_chunk_le_at(silence_le(20), 26_000)
        .expect("silence");
    assert_eq!(
        step.should_stop_reason,
        Some(FfiPracticeStopReason::NotFound)
    );
    let summary = engine.finish_practice_session().expect("finish");
    assert_eq!(summary.outcome, FfiPracticeOutcome::Nothing);

    engine.practice_retry_attempt().expect("retry");
    let step = engine
        .practice_feed_pcm_chunk_le(silence_le(1_000))
        .expect("silence");
    assert_eq!(step.should_stop_reason, None, "a retry starts over");
}

#[test]
fn a_finished_practice_take_stops_as_completed_after_its_grace() {
    let reader = Reader::new(REF_MINI);
    let engine = &reader.engine;
    engine
        .start_practice_session(practice((112, 1), (112, 1)))
        .expect("start practice");

    let (first, end) = reader.corpus.ayah_word_range(112, 1).expect("112:1");
    let frames: Vec<u8> = (first..end)
        .flat_map(|word| reader.corpus.primary_form(word))
        .flat_map(|&s| [s, s, BLANK])
        .collect();
    let update = engine
        .practice_feed_ctc_logits_le(
            model_output(&frames),
            frames.len() as u32,
            VOCAB_SIZE as u32,
        )
        .expect("recite 112:1");
    assert!(update.completed_grace_started);
    assert_eq!(update.should_stop_reason, None);

    let step = engine
        .practice_feed_pcm_chunk_le(silence_le(1_000))
        .expect("silence");
    assert_eq!(step.should_stop_reason, None);
    let step = engine
        .practice_feed_pcm_chunk_le(silence_le(200))
        .expect("silence");
    assert_eq!(
        step.should_stop_reason,
        Some(FfiPracticeStopReason::Completed)
    );
}

/// Tilawa hears `إِلْ يَاسِينَ` as two words. The Mushaf draws one, then the ayah medallion.
#[test]
fn a_mark_on_the_last_word_of_37_130_is_on_its_third_mushaf_word() {
    let reader = Reader::new(REF_SAFFAT.as_bytes());
    reader.follow((37, 130), (37, 131), false, false);
    reader.recite_words((37, 130), 0..3);
    reader.recite_words((37, 131), 3..4); // instead of `يَاسِينَ`
    reader.recite((37, 131));

    let marks = reader.engine.active_marks().expect("marks");
    assert_eq!(marks.len(), 1);
    let mark = marks[0];
    assert_eq!(
        (mark.surah, mark.ayah, mark.word, mark.kind),
        (37, 130, 3, FfiHifzWordMarkKind::Wrong)
    );

    // One letter span per Mushaf word, and the medallion after them.
    let line: Vec<FfiHifzLineWordCharSpan> = (1..=4u16)
        .map(|position| FfiHifzLineWordCharSpan {
            start_char: u32::from(position) * 10,
            word_end_char: u32::from(position) * 10 + 7,
            surah: 37,
            ayah: 130,
            word_position_1based: position,
        })
        .collect();
    assert_eq!(
        hifz_mark_at_char(line.clone(), 33, marks.clone()),
        Some(mark)
    );
    assert_eq!(hifz_mark_at_char(line.clone(), 23, marks.clone()), None);
    assert_eq!(hifz_mark_at_char(line, 43, marks), None);
}

#[test]
fn tilawa_words_map_to_mushaf_positions() {
    assert_eq!(
        [0, 1, 2, 3].map(|word| hifz_mushaf_word_position(37, 130, word)),
        [1, 2, 3, 3]
    );
    assert_eq!(
        [0, 1, 2, 3].map(|word| hifz_mushaf_word_position(37, 129, word)),
        [1, 2, 3, 4]
    );
}

#[test]
fn verse_links_carry_the_canonical_rewayah_id() {
    let verse = |rewayah: &str| share_verse_url(2, 255, false, Some(rewayah.to_owned()));
    for (alias, id) in [
        ("duri", "al-duri-abi-amr"),
        ("susi", "al-susi"),
        ("bazzi", "al-bazzi"),
        ("warsh", "warsh"),
        ("hisham", "hisham"), // no Mushaf of its own
    ] {
        assert_eq!(
            verse(alias),
            format!("https://app.thebayaan.com/quran/2/255?rewayah={id}")
        );
    }
    assert_eq!(
        verse("hafs-an-assem"),
        "https://app.thebayaan.com/quran/2/255"
    );

    let anchor =
        |rewayah: &str| share_anchor_url("1:7:5".to_owned(), false, Some(rewayah.to_owned()));
    assert_eq!(
        anchor("bazzi").as_deref(),
        Some("https://app.thebayaan.com/quran/1/7?rewayah=al-bazzi&word=5")
    );
    assert_eq!(
        anchor("hafs-an-assem").as_deref(),
        Some("https://app.thebayaan.com/quran/1/7")
    );
}
