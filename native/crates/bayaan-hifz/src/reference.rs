//! Compact in-memory index of Tilawa's `ref-v3.json` Quran reference corpus.
//!
//! The 8.5 MB JSON is *streamed* ayah by ayah (never materialised as a DOM) into flat arenas:
//! one `u8` phoneme-id arena, one letter arena for the second-look judge, and per-word spans.
//! The resident index for the whole Quran is ≈ 2 MB, so 2 GB phones keep it loaded.

use std::fmt;

use serde::Deserialize;
use serde::de::{DeserializeSeed, IgnoredAny, MapAccess, SeqAccess, Visitor};

use crate::tokens::{COMPACT_TOKENS, WORD_BOUNDARY, id_of};

/// Errors raised while loading the reference corpus.
#[derive(Debug, thiserror::Error)]
pub enum ReferenceError {
    /// JSON was malformed or did not match the `ref-v3` schema.
    #[error("invalid ref-v3 JSON: {0}")]
    Json(#[from] serde_json::Error),
    /// The corpus uses a different phoneme inventory than this build understands.
    #[error("unsupported phoneme inventory (expected tilawa-atomic-v3 compact tokens)")]
    Inventory,
    /// The corpus held no ayahs.
    #[error("reference corpus is empty")]
    Empty,
    /// The reference file could not be read.
    #[error("cannot read reference file: {0}")]
    Io(String),
}

/// A `(start, len)` span into an arena.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
struct Span {
    start: u32,
    len: u16,
}

#[derive(Debug, Clone, Copy)]
struct AyahEntry {
    surah: u16,
    ayah: u16,
    first_word: u32,
    word_count: u16,
    /// FNV-1a 64-bit hash of the ayah's Uthmani words (excluding `۝`), for `identicalAyat` disambiguation.
    text_hash: u64,
}

#[derive(Debug, Clone, Copy)]
struct WordEntry {
    /// Index into `ayahs`.
    ayah_index: u32,
    /// 0-based word inside its ayah.
    word_in_ayah: u16,
    /// First pronunciation form (connected speech) — always present.
    forms_start: u32,
    forms_len: u8,
    letters: Span,
}

/// Immutable reference index over the whole Quran.
#[derive(Debug, Default)]
pub struct ReferenceIndex {
    ayahs: Vec<AyahEntry>,
    words: Vec<WordEntry>,
    form_spans: Vec<Span>,
    phonemes: Vec<u8>,
    letters: Vec<u8>,
}

/// Location of a reference word.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WordRef {
    /// Global word index in the corpus.
    pub global: u32,
    /// Surah (1-based).
    pub surah: u16,
    /// Ayah (1-based).
    pub ayah: u16,
    /// 0-based word within the ayah.
    pub word_in_ayah: u16,
}

/// Judge alphabet (`quran-asr-small`): ids are `index + 1`, word separator id is 30.
pub const JUDGE_ALPHABET: &str = "ءابتثجحخدذرزسشصضطظعغفقكلمنهوي";

fn judge_letter(c: char) -> Option<u8> {
    let folded = match c {
        'أ' | 'إ' | 'آ' | 'ٱ' | 'ٲ' | 'ٳ' => 'ا',
        'ى' | 'ئ' | 'ے' | 'ی' => 'ي',
        'ؤ' => 'و',
        'ة' => 'ه',
        'ک' => 'ك',
        other => other,
    };
    JUDGE_ALPHABET
        .chars()
        .position(|a| a == folded)
        .and_then(|i| u8::try_from(i + 1).ok())
}

#[derive(Deserialize)]
struct RawInventory {
    compact_tokens: String,
}

#[derive(Deserialize)]
struct RawAyah {
    s: u16,
    a: u16,
    w: Vec<String>,
    p: String,
    o: Vec<usize>,
    #[serde(default)]
    waqf: Vec<Vec<String>>,
    #[serde(default)]
    iso: Vec<Vec<String>>,
    #[serde(default)]
    we: Option<String>,
}

struct Builder {
    index: ReferenceIndex,
}

impl Builder {
    fn push_phonemes(&mut self, s: &str) -> Option<Span> {
        let start = u32::try_from(self.index.phonemes.len()).ok()?;
        let mut len = 0usize;
        for c in s.chars() {
            let id = id_of(c)?;
            if id == WORD_BOUNDARY {
                continue;
            }
            self.index.phonemes.push(id);
            len += 1;
        }
        Some(Span {
            start,
            len: u16::try_from(len).ok()?,
        })
    }

    fn push_ayah(&mut self, raw: &RawAyah) -> Option<()> {
        let ayah_index = u32::try_from(self.index.ayahs.len()).ok()?;
        let first_word = u32::try_from(self.index.words.len()).ok()?;
        let chars: Vec<char> = raw.p.chars().collect();
        for (i, text) in raw.w.iter().enumerate() {
            let start = *raw.o.get(i)?;
            let end = match raw.o.get(i + 1) {
                Some(next) => next.saturating_sub(1),
                None => chars.len(),
            };
            let connected: String = chars.get(start..end.min(chars.len()))?.iter().collect();
            let mut forms: Vec<String> = vec![connected.clone()];
            let mut add = |f: &str| {
                if !f.is_empty() && !forms.iter().any(|x| x == f) {
                    forms.push(f.to_owned());
                }
            };
            for f in raw.waqf.get(i).into_iter().flatten() {
                add(f);
            }
            for f in raw.iso.get(i).into_iter().flatten() {
                add(f);
            }
            if i + 1 == raw.w.len()
                && let Some(we) = raw.we.as_deref()
            {
                add(we);
            }
            let forms_start = u32::try_from(self.index.form_spans.len()).ok()?;
            let forms_len = u8::try_from(forms.len().min(255)).ok()?;
            for f in forms.iter().take(usize::from(forms_len)) {
                let span = self.push_phonemes(f)?;
                self.index.form_spans.push(span);
            }
            let letters_start = u32::try_from(self.index.letters.len()).ok()?;
            let mut letters_len = 0u16;
            // ref-v3 writes this word's hamza as a combining mark, which has no judge letter.
            // The app's text, which RN takes its letters from, writes the letter itself. The
            // same mark in any other word is dropped there too.
            let marked_hamza = (raw.s, raw.a, i) == (2, 72, 3);
            for c in text.chars() {
                let c = if marked_hamza && c == '\u{654}' {
                    'ء'
                } else {
                    c
                };
                if let Some(l) = judge_letter(c) {
                    self.index.letters.push(l);
                    letters_len += 1;
                }
            }
            self.index.words.push(WordEntry {
                ayah_index,
                word_in_ayah: u16::try_from(i).ok()?,
                forms_start,
                forms_len,
                letters: Span {
                    start: letters_start,
                    len: letters_len,
                },
            });
        }
        const FNV_OFFSET: u64 = 0xcbf2_9ce4_8422_2325;
        const FNV_PRIME: u64 = 0x0100_0000_01b3;
        let mut text_hash = FNV_OFFSET;
        for (idx, word_text) in raw.w.iter().enumerate() {
            let trimmed = word_text.trim_start();
            if trimmed.starts_with('۝') {
                continue;
            }
            if idx > 0 {
                text_hash ^= u64::from(b' ');
                text_hash = text_hash.wrapping_mul(FNV_PRIME);
            }
            for &b in word_text.as_bytes() {
                text_hash ^= u64::from(b);
                text_hash = text_hash.wrapping_mul(FNV_PRIME);
            }
        }
        self.index.ayahs.push(AyahEntry {
            surah: raw.s,
            ayah: raw.a,
            first_word,
            word_count: u16::try_from(raw.w.len()).ok()?,
            text_hash,
        });
        Some(())
    }
}

struct AyahsSeed<'a>(&'a mut Builder);

impl<'de> DeserializeSeed<'de> for AyahsSeed<'_> {
    type Value = ();
    fn deserialize<D: serde::Deserializer<'de>>(self, d: D) -> Result<(), D::Error> {
        struct V<'a>(&'a mut Builder);
        impl<'de> Visitor<'de> for V<'_> {
            type Value = ();
            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("an array of ref-v3 ayahs")
            }
            fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<(), A::Error> {
                while let Some(raw) = seq.next_element::<RawAyah>()? {
                    self.0
                        .push_ayah(&raw)
                        .ok_or_else(|| serde::de::Error::custom("malformed ayah entry"))?;
                }
                Ok(())
            }
        }
        d.deserialize_seq(V(self.0))
    }
}

struct RefSeed;

impl<'de> DeserializeSeed<'de> for RefSeed {
    type Value = Result<ReferenceIndex, ReferenceError>;
    fn deserialize<D: serde::Deserializer<'de>>(self, d: D) -> Result<Self::Value, D::Error> {
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value = Result<ReferenceIndex, ReferenceError>;
            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("a ref-v3 object")
            }
            fn visit_map<A: MapAccess<'de>>(self, mut map: A) -> Result<Self::Value, A::Error> {
                let mut builder = Builder {
                    index: ReferenceIndex::default(),
                };
                let mut inventory_ok = false;
                let mut bad_inventory = false;
                while let Some(key) = map.next_key::<String>()? {
                    match key.as_str() {
                        "inventory" => {
                            let inv: RawInventory = map.next_value()?;
                            inventory_ok = inv.compact_tokens == COMPACT_TOKENS;
                            bad_inventory |= !inventory_ok;
                        }
                        "ayahs" if inventory_ok => {
                            map.next_value_seed(AyahsSeed(&mut builder))?;
                        }
                        "ayahs" => {
                            bad_inventory = true;
                            map.next_value::<IgnoredAny>()?;
                        }
                        _ => {
                            map.next_value::<IgnoredAny>()?;
                        }
                    }
                }
                if bad_inventory {
                    return Ok(Err(ReferenceError::Inventory));
                }
                if builder.index.ayahs.is_empty() {
                    return Ok(Err(ReferenceError::Empty));
                }
                builder.index.phonemes.shrink_to_fit();
                builder.index.letters.shrink_to_fit();
                builder.index.words.shrink_to_fit();
                builder.index.form_spans.shrink_to_fit();
                Ok(Ok(builder.index))
            }
        }
        d.deserialize_map(V)
    }
}

impl ReferenceIndex {
    /// Streams `ref-v3.json` bytes into a compact index.
    ///
    /// # Errors
    /// Returns [`ReferenceError`] if the JSON is malformed or uses a different inventory.
    pub fn from_json_bytes(bytes: &[u8]) -> Result<Self, ReferenceError> {
        let mut de = serde_json::Deserializer::from_slice(bytes);
        let out = RefSeed.deserialize(&mut de)?;
        de.end()?;
        out
    }

    /// Reads and streams a `ref-v3.json` file.
    ///
    /// # Errors
    /// Returns [`ReferenceError::Io`] when the file cannot be read, or a parse error.
    pub fn from_path(path: &str) -> Result<Self, ReferenceError> {
        let file = std::fs::File::open(path).map_err(|e| ReferenceError::Io(e.to_string()))?;
        let mut de = serde_json::Deserializer::from_reader(std::io::BufReader::new(file));
        RefSeed.deserialize(&mut de)?
    }

    /// Number of ayahs loaded.
    #[must_use]
    pub fn ayah_count(&self) -> usize {
        self.ayahs.len()
    }

    /// Number of words loaded.
    #[must_use]
    pub fn word_count(&self) -> usize {
        self.words.len()
    }

    /// Approximate resident bytes of the index (for diagnostics / memory-tier decisions).
    #[must_use]
    pub fn resident_bytes(&self) -> usize {
        self.ayahs.len() * size_of::<AyahEntry>()
            + self.words.len() * size_of::<WordEntry>()
            + self.form_spans.len() * size_of::<Span>()
            + self.phonemes.len()
            + self.letters.len()
    }

    fn ayah_pos(&self, surah: u16, ayah: u16) -> Option<usize> {
        self.ayahs
            .binary_search_by(|e| (e.surah, e.ayah).cmp(&(surah, ayah)))
            .ok()
    }

    /// Global word range `[start, end)` of an ayah.
    #[must_use]
    pub fn ayah_word_range(&self, surah: u16, ayah: u16) -> Option<(u32, u32)> {
        let e = self.ayahs.get(self.ayah_pos(surah, ayah)?)?;
        Some((e.first_word, e.first_word + u32::from(e.word_count)))
    }

    /// Global word range covering ayahs `from..=to` (inclusive, `(surah, ayah)` pairs).
    #[must_use]
    pub fn passage_range(&self, from: (u16, u16), to: (u16, u16)) -> Option<(u32, u32)> {
        let a = self.ayah_pos(from.0, from.1)?;
        let b = self.ayah_pos(to.0, to.1)?;
        if b < a {
            return None;
        }
        let first = self.ayahs.get(a)?.first_word;
        let last = self.ayahs.get(b)?;
        Some((first, last.first_word + u32::from(last.word_count)))
    }

    /// Location of a global word.
    #[must_use]
    pub fn word_ref(&self, global: u32) -> Option<WordRef> {
        let w = self.words.get(usize::try_from(global).ok()?)?;
        let a = self.ayahs.get(usize::try_from(w.ayah_index).ok()?)?;
        Some(WordRef {
            global,
            surah: a.surah,
            ayah: a.ayah,
            word_in_ayah: w.word_in_ayah,
        })
    }

    /// Number of words in an ayah.
    #[must_use]
    pub fn words_in_ayah(&self, surah: u16, ayah: u16) -> Option<u16> {
        self.ayahs
            .get(self.ayah_pos(surah, ayah)?)
            .map(|e| e.word_count)
    }

    /// Returns `(surah, ayah, first_global_word, word_count)` for dense ayah index `idx`.
    #[must_use]
    pub fn ayah_meta(&self, idx: usize) -> Option<(u16, u16, u32, u16)> {
        self.ayahs
            .get(idx)
            .map(|e| (e.surah, e.ayah, e.first_word, e.word_count))
    }

    /// Dense index into `0..ayah_count()` for `(surah, ayah)`.
    #[must_use]
    pub fn ayah_index(&self, surah: u16, ayah: u16) -> Option<usize> {
        self.ayah_pos(surah, ayah)
    }

    /// Maximum ayah number present in `surah` in this reference corpus.
    #[must_use]
    pub fn surah_ayah_count(&self, surah: u16) -> u16 {
        self.ayahs
            .iter()
            .filter(|e| e.surah == surah)
            .map(|e| e.ayah)
            .max()
            .unwrap_or(0)
    }

    /// Next ayah in Mushaf order after `(surah, ayah)` within this corpus.
    #[must_use]
    pub fn next_ayah(&self, surah: u16, ayah: u16) -> Option<(u16, u16)> {
        let idx = self.ayah_pos(surah, ayah)?;
        self.ayahs.get(idx + 1).map(|e| (e.surah, e.ayah))
    }

    /// Returns all OTHER ayahs in Mushaf order that have the exact same wording as
    /// `(surah, ayah)` (`identify/identicalAyat.ts::identicalAyatOf`).
    #[must_use]
    pub fn identical_ayat_of(&self, surah: u16, ayah: u16) -> Vec<(u16, u16)> {
        let Some(pos) = self.ayah_pos(surah, ayah) else {
            return Vec::new();
        };
        let target = self.ayahs[pos];
        let target_words = target.word_count;
        let target_first = target.first_word;
        let mut out = Vec::new();
        for (idx, entry) in self.ayahs.iter().enumerate() {
            if idx == pos || entry.text_hash != target.text_hash || entry.word_count != target_words
            {
                continue;
            }
            // Verify per-word letters match to avoid any theoretical hash collision.
            let same_letters = (0..u32::from(target_words))
                .all(|w| self.letters(entry.first_word + w) == self.letters(target_first + w));
            if same_letters {
                out.push((entry.surah, entry.ayah));
            }
        }
        out
    }

    fn slice(&self, span: Span) -> &[u8] {
        let start = span.start as usize;
        self.phonemes
            .get(start..start + usize::from(span.len))
            .unwrap_or(&[])
    }

    /// Pronunciation forms (phoneme ids) of a global word; the first is connected speech.
    pub fn forms(&self, global: u32) -> impl Iterator<Item = &[u8]> {
        let (start, len) = usize::try_from(global)
            .ok()
            .and_then(|g| self.words.get(g))
            .map_or((0, 0), |w| {
                (w.forms_start as usize, usize::from(w.forms_len))
            });
        self.form_spans
            .get(start..start + len)
            .unwrap_or(&[])
            .iter()
            .map(|s| self.slice(*s))
    }

    /// Connected-speech phoneme ids of a global word (empty if out of range).
    #[must_use]
    pub fn primary_form(&self, global: u32) -> &[u8] {
        self.forms(global).next().unwrap_or(&[])
    }

    /// Judge-alphabet letter ids (1-based) of a global word.
    #[must_use]
    pub fn letters(&self, global: u32) -> &[u8] {
        usize::try_from(global)
            .ok()
            .and_then(|g| self.words.get(g))
            .and_then(|w| {
                let s = w.letters.start as usize;
                self.letters.get(s..s + usize::from(w.letters.len))
            })
            .unwrap_or(&[])
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const MINI: &[u8] = include_bytes!("../tests/fixtures/ref-mini.json");

    #[test]
    fn loads_fixture_and_indexes_words() {
        let r = ReferenceIndex::from_json_bytes(MINI).expect("fixture loads");
        assert_eq!(r.ayah_count(), 22);
        let (s, e) = r.ayah_word_range(1, 1).expect("fatiha 1");
        assert_eq!(e - s, 4);
        let w = r.word_ref(s + 1).expect("word");
        assert_eq!((w.surah, w.ayah, w.word_in_ayah), (1, 1, 1));
        // "ٱللَّهِ" connected form is لAهi.
        let form: Vec<char> = r
            .primary_form(s + 1)
            .iter()
            .filter_map(|&i| crate::tokens::char_of(i))
            .collect();
        assert_eq!(form.iter().collect::<String>(), "لAهi");
        // Judge letters of الله = ا ل ل ه.
        assert_eq!(r.letters(s + 1).len(), 4);
        assert!(
            r.forms(s + 1).count() >= 2,
            "isolated form with hamza present"
        );
    }

    // @ai-start
    #[test]
    fn baqarah_72_keeps_the_hamza_the_judge_listens_for() {
        let mini: serde_json::Value = serde_json::from_slice(MINI).expect("fixture json");
        let word = |text: &str| {
            serde_json::json!({"s": 2, "a": 72, "w": [
            "\u{648}", "\u{642}", "\u{646}", text], "p": "a|a|a|a", "o": [0, 2, 4, 6]})
        };
        // Word 3 as ref-v3 spells it, then the same mark on 2:4's tatweel.
        let marked = "\u{641}\u{64e}\u{671}\u{62f}\u{651}\u{64e}\u{670}\u{631}\u{64e}\u{670}\u{654}\u{652}\u{62a}\u{64f}\u{645}\u{652}";
        let mut elsewhere = word("\u{640}\u{654}\u{62e}");
        elsewhere["a"] = 73.into();
        // The inventory has to be read before the ayahs.
        let json = format!(
            r#"{{"inventory":{},"ayahs":[{},{}]}}"#,
            mini["inventory"],
            word(marked),
            elsewhere
        );
        let r = ReferenceIndex::from_json_bytes(json.as_bytes()).expect("ref");
        let letters = |spelt: &str| spelt.chars().filter_map(judge_letter).collect::<Vec<_>>();
        assert_eq!(
            r.letters(3),
            letters("\u{641}\u{627}\u{62f}\u{631}\u{621}\u{62a}\u{645}")
        );
        assert_eq!(r.letters(7), letters("\u{62e}"));
    }
    // @ai-end

    #[test]
    fn passage_ranges_are_contiguous() {
        let r = ReferenceIndex::from_json_bytes(MINI).expect("fixture loads");
        let (a, b) = r.passage_range((1, 1), (1, 7)).expect("whole fatiha");
        assert_eq!(a, 0);
        assert_eq!(b, 29);
        assert!(r.passage_range((1, 7), (1, 1)).is_none());
        assert!(r.passage_range((3, 1), (3, 2)).is_none());
        assert_eq!(r.words_in_ayah(112, 1), Some(4));
    }

    #[test]
    fn rejects_foreign_inventory_and_garbage() {
        let bad = br#"{"inventory":{"compact_tokens":"xyz"},"ayahs":[]}"#;
        assert!(matches!(
            ReferenceIndex::from_json_bytes(bad),
            Err(ReferenceError::Inventory)
        ));
        assert!(ReferenceIndex::from_json_bytes(b"not json").is_err());
    }

    #[test]
    fn resident_size_is_small() {
        let r = ReferenceIndex::from_json_bytes(MINI).expect("fixture loads");
        assert!(r.resident_bytes() < 32 * 1024);
    }

    #[test]
    fn full_corpus_when_available() {
        let path = std::env::var("BAYAAN_TILAWA_REF_V3_PATH")
            .ok()
            .filter(|v| !v.is_empty())
            .map(std::path::PathBuf::from)
            .or_else(|| {
                std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                    .parent()
                    .and_then(|p| p.parent())
                    .and_then(|p| p.parent())
                    .map(|p| p.join("node_modules/@tilawa/core-v1/assets/ref-v3.json"))
            });
        let Some(path) = path.filter(|p| p.is_file()) else {
            return;
        };
        let r = ReferenceIndex::from_path(path.to_str().expect("utf8 path"))
            .expect("real ref-v3 loads");
        assert_eq!(r.ayah_count(), 6236);
        assert!(r.word_count() > 77_000);
        assert!(
            r.resident_bytes() < 4 * 1024 * 1024,
            "{}",
            r.resident_bytes()
        );
        let (s, e) = r.passage_range((2, 255), (2, 255)).expect("ayat al-kursi");
        assert_eq!(e - s, 50);
    }
}
