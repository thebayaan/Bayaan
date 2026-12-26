//! Folded spellings and indexed search forms of one Quran word, with and without its proclitics
//! and article.

use super::chars::{
    fold_spelling, is_arabic_letter, is_hamza_char, is_unicode_mark, is_verse_marker,
};
use super::hamza::seated_hamzas;
use super::imlaei::{
    imlaei_alternates, imlaei_base_of, prepare_drawn, prepare_word,
    replace_hamza_before_silent_yeh, replace_vocative,
};
use super::{
    QURAN_TIER_FULL, QURAN_TIER_WITHOUT_ARTICLE, QURAN_TIER_WITHOUT_PROCLITICS, QuranProclitic,
    QuranWordForm, QuranWordMorph, QuranWordSpellings,
};
use std::collections::HashMap;

// ── Spellings & Word Forms (`quranWordSpellings`, `quranWordForms`) ─────────

pub(super) struct Spellings {
    pub(super) imlaei: String,
    alternates: Vec<String>,
    rasm: String,
    mixed: Vec<String>,
}

pub(super) fn spellings_of(prepared: &str) -> Spellings {
    let word = replace_vocative(prepared.trim());
    let imlaei_base = imlaei_base_of(&word);
    let imlaei = fold_spelling(&imlaei_base.replace('\u{0670}', "\u{0627}"));
    let rasm = fold_spelling(&word);

    let mut bases = vec![imlaei_base.clone()];
    bases.extend(imlaei_alternates(&imlaei_base));
    if let Some(replaced) = replace_hamza_before_silent_yeh(&word) {
        bases.push(imlaei_base_of(&replaced));
    }

    let mut alternates = Vec::new();
    for base in &bases {
        let mut candidates = vec![base.clone()];
        candidates.extend(seated_hamzas(base));
        for alternate in candidates {
            let form = fold_spelling(&alternate.replace('\u{0670}', "\u{0627}"));
            if !form.is_empty() && form != imlaei && !alternates.contains(&form) {
                alternates.push(form);
            }
        }
    }

    let mut mixed = Vec::new();
    let parts: Vec<&str> = imlaei_base.split('\u{0670}').collect();
    let daggers = parts.len().saturating_sub(1);
    if (2..=3).contains(&daggers) {
        let combos = 1usize << daggers;
        for mask in 0..combos {
            let mut out = String::with_capacity(imlaei_base.len() + daggers * 2);
            out.push_str(parts[0]);
            for i in 0..daggers {
                // Match TS choices(n): bit (daggers - 1 - i) varies slowest -> all-false first.
                let written = ((mask >> (daggers - 1 - i)) & 1) == 1;
                if written {
                    out.push('\u{0627}');
                }
                out.push_str(parts[i + 1]);
            }
            let form = fold_spelling(&out);
            if form != imlaei && form != rasm && !mixed.contains(&form) {
                mixed.push(form);
            }
        }
    }

    Spellings {
        imlaei,
        alternates,
        rasm,
        mixed,
    }
}

/// Computes all folded spellings (`imlaei`, `alternates`, `rasm`, `mixed`, `has_hamza`)
/// of a single Digital Khatt Uthmani word (`utils/search/quranText.ts` `quranWordSpellings`).
pub fn quran_word_spellings(uthmani: &str) -> QuranWordSpellings {
    let prepared = prepare_word(uthmani);
    let Spellings {
        imlaei,
        alternates,
        rasm,
        mixed,
    } = spellings_of(&prepared);
    let has_hamza = prepared.chars().any(is_hamza_char);
    QuranWordSpellings {
        imlaei,
        alternates,
        rasm,
        mixed,
        has_hamza,
    }
}

fn strip_letter(word: &str, letters: &[char], with_alif: bool) -> Option<String> {
    let chars: Vec<char> = word.chars().collect();
    let first = *chars.first()?;
    if !letters.contains(&first) {
        return None;
    }
    let mut i = 1;
    let mut alif = false;
    while i < chars.len() && is_unicode_mark(chars[i]) {
        if chars[i] == '\u{0670}' {
            alif = true;
        }
        i += 1;
    }
    if with_alif && !alif {
        if chars.get(i) != Some(&'\u{0627}') {
            return None;
        }
        i += 1;
        while i < chars.len() && is_unicode_mark(chars[i]) {
            i += 1;
        }
    }
    let rest: String = chars[i..].iter().collect();
    if rest.chars().any(is_arabic_letter) {
        Some(rest)
    } else {
        None
    }
}

fn proclitic_chain(
    prepared: &str,
    proclitics: &[QuranProclitic],
    definite: bool,
    is_allah: bool,
) -> Vec<String> {
    let mut chain = Vec::new();
    let mut word = prepared.trim().to_owned();
    for (k, &p) in proclitics.iter().enumerate() {
        let Some(mut rest) = strip_letter(&word, p.letters(), p.with_alif()) else {
            break;
        };
        let is_last = k + 1 == proclitics.len();
        if is_last && p == QuranProclitic::Li && definite && rest.starts_with('\u{0644}') {
            if is_allah {
                rest = format!("\u{0671}\u{0644}{rest}");
            } else {
                rest = format!("\u{0671}{rest}");
            }
        }
        word = rest.clone();
        chain.push(rest);
    }
    chain
}

/// Returns the word without its first `1, 2, ...` proclitics as folded imla'i spellings.
pub fn strip_proclitics(
    uthmani: &str,
    proclitics: &[QuranProclitic],
    definite: bool,
    is_allah: bool,
) -> Vec<String> {
    proclitic_chain(&prepare_word(uthmani), proclitics, definite, is_allah)
        .into_iter()
        .map(|w| spellings_of(&w).imlaei)
        .collect()
}

fn strip_article_of(prepared: &str) -> Option<String> {
    let trimmed = prepared.trim();
    let chars: Vec<char> = trimmed.chars().collect();
    if chars.len() < 2 || !matches!(chars[0], '\u{0671}' | '\u{0627}') || chars[1] != '\u{0644}' {
        return None;
    }
    let mut i = 2;
    while i < chars.len() && is_unicode_mark(chars[i]) {
        i += 1;
    }
    let rest: String = chars[i..].iter().collect();
    if spellings_of(&rest).imlaei.chars().count() >= 2 {
        Some(rest)
    } else {
        None
    }
}

/// Returns the folded imla'i spelling without a leading article (`ال` / `ٱل`), or `None`.
pub fn strip_article(uthmani: &str) -> Option<String> {
    strip_article_of(&prepare_word(uthmani)).map(|rest| spellings_of(&rest).imlaei)
}

fn form_score(form: &QuranWordForm) -> i32 {
    i32::from(form.tier) * 10 - if form.rasm_only { 5 } else { 0 }
}

struct WordFormCollector {
    order: Vec<String>,
    best: HashMap<String, QuranWordForm>,
}

impl WordFormCollector {
    fn new() -> Self {
        Self {
            order: Vec::new(),
            best: HashMap::new(),
        }
    }

    fn put(&mut self, candidate: QuranWordForm) {
        if candidate.form.is_empty() {
            return;
        }
        match self.best.get(&candidate.form) {
            Some(existing) if form_score(&candidate) <= form_score(existing) => {}
            Some(_) => {
                self.best.insert(candidate.form.clone(), candidate);
            }
            None => {
                self.order.push(candidate.form.clone());
                self.best.insert(candidate.form.clone(), candidate);
            }
        }
    }

    fn add(&mut self, word: &str, tier: u8) {
        let Spellings {
            imlaei,
            alternates,
            rasm,
            mixed,
        } = spellings_of(word);
        let has_hamza = word.chars().any(is_hamza_char);
        self.put(QuranWordForm {
            form: imlaei,
            tier,
            rasm_only: false,
            has_hamza,
            as_drawn: false,
        });
        for form in alternates {
            self.put(QuranWordForm {
                form,
                tier,
                rasm_only: false,
                has_hamza,
                as_drawn: false,
            });
        }
        self.put(QuranWordForm {
            form: rasm,
            tier,
            rasm_only: true,
            has_hamza,
            as_drawn: false,
        });
        for form in mixed {
            self.put(QuranWordForm {
                form,
                tier,
                rasm_only: true,
                has_hamza,
                as_drawn: false,
            });
        }
    }

    fn add_drawn(&mut self, word: &str, tier: u8) {
        self.put(QuranWordForm {
            form: fold_spelling(word),
            tier,
            rasm_only: true,
            has_hamza: word.chars().any(is_hamza_char),
            as_drawn: true,
        });
    }

    fn respell(&mut self, ending: &str, everyday: &str) {
        let snapshot: Vec<QuranWordForm> = self
            .order
            .iter()
            .filter_map(|k| self.best.get(k).cloned())
            .collect();
        for form in snapshot {
            if !form.rasm_only
                && let Some(stem_part) = form.form.strip_suffix(ending)
            {
                let mut next = form.clone();
                next.form = format!("{stem_part}{everyday}");
                self.put(next);
            }
        }
    }

    fn into_vec(mut self) -> Vec<QuranWordForm> {
        self.order
            .into_iter()
            .filter_map(|k| self.best.remove(&k))
            .collect()
    }
}

/// Computes every indexed search spelling form of one Digital Khatt word with its best tier
/// (`utils/search/quranText.ts` `quranWordForms`).
pub fn quran_word_forms(uthmani: &str, morph: Option<&QuranWordMorph>) -> Vec<QuranWordForm> {
    if is_verse_marker(uthmani) {
        return Vec::new();
    }
    let mut collector = WordFormCollector::new();

    let prepared = prepare_word(uthmani);
    let drawn = prepare_drawn(uthmani);
    collector.add(&prepared, QURAN_TIER_FULL);
    collector.add_drawn(&drawn, QURAN_TIER_FULL);

    if let Some(m) = morph {
        let lemma = m.lemma.as_deref().unwrap_or("");
        let definite = m.definite_by_article || lemma.starts_with('\u{0671}');
        let is_allah = !lemma.is_empty() && fold_spelling(lemma) == "الله";

        let chain = proclitic_chain(&prepared, &m.proclitics, definite, is_allah);
        for word in &chain {
            collector.add(word, QURAN_TIER_WITHOUT_PROCLITICS);
        }
        for word in &proclitic_chain(&drawn, &m.proclitics, definite, is_allah) {
            collector.add_drawn(word, QURAN_TIER_WITHOUT_PROCLITICS);
        }

        let innermost = chain.last().map_or(prepared.as_str(), String::as_str);
        let bare = if m.definite_by_article {
            strip_article_of(innermost)
        } else {
            None
        };
        if let Some(ref b) = bare {
            collector.add(b, QURAN_TIER_WITHOUT_ARTICLE);
        }

        let stem = spellings_of(innermost).imlaei;
        let lemma_prepared = prepare_word(lemma);
        let lemma_spelling = if lemma.is_empty() {
            String::new()
        } else {
            spellings_of(&lemma_prepared).imlaei
        };

        // Feminine open taa (`رَحْمَتَ` -> `رحمه`)
        if stem.chars().count() > 1
            && let Some(stem_base) = stem.strip_suffix('ت')
            && let Some(lemma_base) = lemma_spelling.strip_suffix('ه')
            && stem_base == lemma_base
        {
            collector.respell("ت", "ه");
        }

        // Alif maqsura drawn as final alif (`طَغَا` -> `طغي`)
        let lemma_ends_maqsura = {
            let lc: Vec<char> = lemma_prepared.chars().collect();
            let mut end = lc.len();
            while end > 0 && is_unicode_mark(lc[end - 1]) {
                end -= 1;
            }
            end > 0 && lc[end - 1] == '\u{0649}'
        };
        if lemma_ends_maqsura {
            let lemma_base = lemma_spelling.strip_suffix('ي');
            let matches_alif = [Some(innermost), bare.as_deref()].into_iter().any(|w| {
                let Some(word) = w else {
                    return false;
                };
                let sp = spellings_of(word).imlaei;
                sp.chars().count() > 1
                    && sp
                        .strip_suffix('ا')
                        .is_some_and(|sb| lemma_base == Some(sb))
            });
            if matches_alif {
                collector.respell("ا", "ي");
            }
        }

        // Plural waw drawn with sukun and no alif (`وَعَتَوْ` -> `وعتوا`)
        let core = innermost.trim();
        let core_chars: Vec<char> = core.chars().collect();
        let core_letter_count = core_chars.iter().filter(|&&c| !is_unicode_mark(c)).count();
        let ends_fatha_waw_sukun = {
            let mut k = core_chars.len();
            while k > 0 && is_unicode_mark(core_chars[k - 1]) && core_chars[k - 1] != '\u{0652}' {
                k -= 1;
            }
            k >= 3
                && core_chars[k - 1] == '\u{0652}'
                && core_chars[k - 2] == '\u{0648}'
                && core_chars[k - 3] == '\u{064E}'
        };
        if ends_fatha_waw_sukun && core_letter_count >= 3 {
            collector.respell("و", "وا");
        }

        // Root `ح ي ي` drawn with one final yeh (`يُحْيِ` -> `يحيي`)
        let ends_sukun_yeh_kasra = {
            let mut k = core_chars.len();
            while k > 0 && is_unicode_mark(core_chars[k - 1]) && core_chars[k - 1] != '\u{0650}' {
                k -= 1;
            }
            k >= 3
                && core_chars[k - 1] == '\u{0650}'
                && core_chars[k - 2] == '\u{064A}'
                && core_chars[k - 3] == '\u{0652}'
        };
        if m.root.as_deref() == Some("ح ي ي") && ends_sukun_yeh_kasra {
            collector.respell("ي", "يي");
        }
    }

    collector.into_vec()
}
