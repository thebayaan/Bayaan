//! Preparing a Digital Khatt Uthmani word and deriving its imla'i base and alternate spellings.

use super::chars::{is_harakah, is_unicode_letter, is_unicode_mark, is_verse_end_digit};
use bayaan_quran::normalize::unicode_nfc;

// ── Uthmani Preparation (`prepareDrawn` & `prepare`) ────────────────────────

/// Maddah removed -> Unicode NFC -> `VERSE_END` to space -> decorations removed ->
/// `FINAL_MAQSURA_DAGGER` (`ى([harakat]*)ٰ` at word end -> `ى$1`).
pub(super) fn prepare_drawn(text: &str) -> String {
    let without_maddah: String = text.chars().filter(|&c| c != '\u{0653}').collect();
    let nfc = unicode_nfc(&without_maddah);

    // Replace VERSE_END (`\u06DD[digits]*`) with ' ' and strip DECORATIONS (`\u06DE`, `\u06E9`, `\u034F`).
    let chars: Vec<char> = nfc.chars().collect();
    let mut cleaned = Vec::with_capacity(chars.len());
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        if c == '\u{06DD}' {
            cleaned.push(' ');
            i += 1;
            while i < chars.len() && is_verse_end_digit(chars[i]) {
                i += 1;
            }
            continue;
        }
        if matches!(c, '\u{06DE}' | '\u{06E9}' | '\u{034F}') {
            i += 1;
            continue;
        }
        cleaned.push(c);
        i += 1;
    }

    // FINAL_MAQSURA_DAGGER: \u0649([\u064B-\u0652]*)\u0670(?=\p{M}*(?:[^\p{L}\p{M}]|$)) -> \u0649$1
    let mut out = String::with_capacity(nfc.len());
    let mut idx = 0;
    while idx < cleaned.len() {
        if cleaned[idx] == '\u{0649}' {
            let mut j = idx + 1;
            while j < cleaned.len() && is_harakah(cleaned[j]) {
                j += 1;
            }
            if j < cleaned.len() && cleaned[j] == '\u{0670}' {
                let mut k = j + 1;
                while k < cleaned.len() && is_unicode_mark(cleaned[k]) {
                    k += 1;
                }
                let at_word_end = k == cleaned.len()
                    || (!is_unicode_letter(cleaned[k]) && !is_unicode_mark(cleaned[k]));
                if at_word_end {
                    out.push('\u{0649}');
                    for &mc in &cleaned[idx + 1..j] {
                        out.push(mc);
                    }
                    idx = j + 1;
                    continue;
                }
            }
        }
        out.push(cleaned[idx]);
        idx += 1;
    }
    out
}

/// `prepare_drawn` plus doubling the single drawn lam in `ٱلَّيْل`, `ٱلَّٰتِي`/`ٱلَّٰٓـِٔي`,
/// and dual relatives `ٱلَّذَانِ`/`ٱلَّذَيْنِ`.
pub(super) fn prepare_word(text: &str) -> String {
    let drawn = prepare_drawn(text);
    let chars: Vec<char> = drawn.chars().collect();
    let mut out = String::with_capacity(drawn.len() + 4);
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{0671}' && i + 1 < chars.len() && chars[i + 1] == '\u{0644}' {
            let mut j = i + 2;
            let mut has_shadda = false;
            while j < chars.len() && is_harakah(chars[j]) {
                if chars[j] == '\u{0651}' {
                    has_shadda = true;
                }
                j += 1;
            }
            if has_shadda {
                // LAYL: ... ي [harakat]* ل
                let is_layl = j < chars.len() && chars[j] == '\u{064A}' && {
                    let mut k = j + 1;
                    while k < chars.len() && is_harakah(chars[k]) {
                        k += 1;
                    }
                    k < chars.len() && chars[k] == '\u{0644}'
                };
                // LAM_DAGGER: ... \u0670
                let is_lam_dagger = j < chars.len() && chars[j] == '\u{0670}';
                // DUAL_RELATIVE: ... ذَ (\u0630\u064E)
                let is_dual_rel =
                    j + 1 < chars.len() && chars[j] == '\u{0630}' && chars[j + 1] == '\u{064E}';
                if is_layl || is_lam_dagger || is_dual_rel {
                    out.push('\u{0671}');
                    out.push('\u{0644}');
                    out.push('\u{0644}');
                    i += 2;
                    continue;
                }
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

// ── Imla'i Base & Alternates ────────────────────────────────────────────────

pub(super) fn replace_vocative(word: &str) -> String {
    let chars: Vec<char> = word.chars().collect();
    if chars.first() == Some(&'\u{064A}') {
        let mut j = 1;
        while j < chars.len() && is_harakah(chars[j]) {
            j += 1;
        }
        if j < chars.len() && chars[j] == '\u{0670}' {
            let mut out = String::with_capacity(word.len() + 2);
            out.push('\u{064A}');
            for &c in &chars[1..j] {
                out.push(c);
            }
            out.push('\u{0627}');
            for &c in &chars[j + 1..] {
                out.push(c);
            }
            return out;
        }
    }
    word.to_owned()
}

/// Spells out small Quranic letters (`ىٰ`, `وٰ`, `ۧ`, `ۨ`, `ۥ`/`ۦ` after non-`ه`) and drops silent yeh (`ي۟`).
pub(super) fn imlaei_base_of(word: &str) -> String {
    // 1. MEDIAL_MAQSURA_DAGGER: \u0649([\u064B-\u0652]*)\u0670 -> \u0627$1
    let chars: Vec<char> = word.chars().collect();
    let mut step1 = Vec::with_capacity(chars.len());
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{0649}' {
            let mut j = i + 1;
            while j < chars.len() && is_harakah(chars[j]) {
                j += 1;
            }
            if j < chars.len() && chars[j] == '\u{0670}' {
                step1.push('\u{0627}');
                step1.extend_from_slice(&chars[i + 1..j]);
                i = j + 1;
                continue;
            }
        }
        step1.push(chars[i]);
        i += 1;
    }

    // 2. WAW_ALIF: \u0648\u0670(?:\u0627\u06DF)? -> \u0627
    // 3. SMALL_HIGH_YEH (\u06E7 -> \u064A), SMALL_HIGH_NOON (\u06E8 -> \u0646)
    let mut step2 = Vec::with_capacity(step1.len());
    let mut i = 0;
    while i < step1.len() {
        if step1[i] == '\u{0648}' && i + 1 < step1.len() && step1[i + 1] == '\u{0670}' {
            step2.push('\u{0627}');
            i += 2;
            if i + 1 < step1.len() && step1[i] == '\u{0627}' && step1[i + 1] == '\u{06DF}' {
                i += 2;
            }
            continue;
        }
        match step1[i] {
            '\u{06E7}' => step2.push('\u{064A}'),
            '\u{06E8}' => step2.push('\u{0646}'),
            c => step2.push(c),
        }
        i += 1;
    }

    // 4. SMALL_WAW_YEH: (\u0647\p{M}*)?([\u06E5\u06E6])
    let mut step3 = Vec::with_capacity(step2.len());
    let mut i = 0;
    while i < step2.len() {
        if step2[i] == '\u{0647}' {
            let mut j = i + 1;
            while j < step2.len() && is_unicode_mark(step2[j]) {
                j += 1;
            }
            if j < step2.len() && matches!(step2[j], '\u{06E5}' | '\u{06E6}') {
                step3.extend_from_slice(&step2[i..j]);
                i = j + 1;
                continue;
            }
        }
        match step2[i] {
            '\u{06E5}' => step3.push('\u{0648}'),
            '\u{06E6}' => step3.push('\u{064A}'),
            c => step3.push(c),
        }
        i += 1;
    }

    // 5. SILENT_YEH: \u064A\u06DF -> ""
    let mut out = String::with_capacity(word.len());
    let mut i = 0;
    while i < step3.len() {
        if step3[i] == '\u{064A}' && i + 1 < step3.len() && step3[i + 1] == '\u{06DF}' {
            i += 2;
            continue;
        }
        out.push(step3[i]);
        i += 1;
    }
    out
}

fn replace_final_waw_hamza(base: &str) -> Option<(String, String)> {
    // \u0624(\p{M}*)\u0627\u06DF(\p{M}*)$
    let chars: Vec<char> = base.chars().collect();
    let mut non_mark_end = chars.len();
    while non_mark_end > 0 && is_unicode_mark(chars[non_mark_end - 1]) {
        non_mark_end -= 1;
    }
    if non_mark_end == 0
        || chars[non_mark_end - 1] != '\u{0627}'
        || chars.get(non_mark_end) != Some(&'\u{06DF}')
    {
        return None;
    }
    let alif_pos = non_mark_end - 1;
    let m2_start = non_mark_end + 1;
    let mut m1_start = alif_pos;
    while m1_start > 0 && is_unicode_mark(chars[m1_start - 1]) {
        m1_start -= 1;
    }
    if m1_start == 0 || chars[m1_start - 1] != '\u{0624}' {
        return None;
    }
    let waw_pos = m1_start - 1;
    let prefix: String = chars[..waw_pos].iter().collect();
    let m1: String = chars[m1_start..alif_pos].iter().collect();
    let m2: String = chars[m2_start..].iter().collect();
    Some((
        format!("{prefix}\u{0623}{m1}{m2}"),
        format!("{prefix}\u{0621}{m1}{m2}"),
    ))
}

fn replace_final_silent_alif(base: &str) -> String {
    // \u0627\u06DF(\p{M}*)$ -> $1
    let chars: Vec<char> = base.chars().collect();
    let mut non_mark_end = chars.len();
    while non_mark_end > 0 && is_unicode_mark(chars[non_mark_end - 1]) {
        non_mark_end -= 1;
    }
    if non_mark_end >= 1
        && chars[non_mark_end - 1] == '\u{0627}'
        && chars.get(non_mark_end) == Some(&'\u{06DF}')
    {
        let mut out = String::with_capacity(base.len());
        out.extend(&chars[..non_mark_end - 1]);
        out.extend(&chars[non_mark_end + 1..]);
        out
    } else {
        base.to_owned()
    }
}

fn replace_medial_silent_alif(base: &str) -> String {
    // \u0627\u06DF(?=\p{M}*\p{L}) -> ""
    let chars: Vec<char> = base.chars().collect();
    let mut out = String::with_capacity(base.len());
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{0627}' && i + 1 < chars.len() && chars[i + 1] == '\u{06DF}' {
            let mut k = i + 2;
            while k < chars.len() && is_unicode_mark(chars[k]) {
                k += 1;
            }
            if k < chars.len() && is_unicode_letter(chars[k]) {
                i += 2;
                continue;
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

fn replace_final_hamza_alif(base: &str) -> String {
    // (\u0621\u064E|\u064E\u0654|\u0654\u064E)\u0627(\p{M}*)$ -> $1\u0649$2
    let chars: Vec<char> = base.chars().collect();
    let mut tail_end = chars.len();
    while tail_end > 0 && is_unicode_mark(chars[tail_end - 1]) {
        tail_end -= 1;
    }
    if tail_end >= 3 && chars[tail_end - 1] == '\u{0627}' {
        let pair = (chars[tail_end - 3], chars[tail_end - 2]);
        if matches!(
            pair,
            ('\u{0621}', '\u{064E}') | ('\u{064E}', '\u{0654}') | ('\u{0654}', '\u{064E}')
        ) {
            let mut out = String::with_capacity(base.len());
            out.extend(&chars[..tail_end - 1]);
            out.push('\u{0649}');
            out.extend(&chars[tail_end..]);
            return out;
        }
    }
    base.to_owned()
}

fn replace_final_hamza_waw(base: &str) -> String {
    // ((?:\u0621|\u0654)\p{M}*\u{0648})(\p{M}*)$ -> $1\u0627$2
    let chars: Vec<char> = base.chars().collect();
    let mut tail_end = chars.len();
    while tail_end > 0 && is_unicode_mark(chars[tail_end - 1]) {
        tail_end -= 1;
    }
    if tail_end >= 2 && chars[tail_end - 1] == '\u{0648}' {
        let mut pos = tail_end - 1;
        while pos > 0 && is_unicode_mark(chars[pos - 1]) {
            if chars[pos - 1] == '\u{0654}' {
                let mut out = String::with_capacity(base.len() + 2);
                out.extend(&chars[..tail_end]);
                out.push('\u{0627}');
                out.extend(&chars[tail_end..]);
                return out;
            }
            pos -= 1;
        }
        if pos > 0 && chars[pos - 1] == '\u{0621}' {
            let mut out = String::with_capacity(base.len() + 2);
            out.extend(&chars[..tail_end]);
            out.push('\u{0627}');
            out.extend(&chars[tail_end..]);
            return out;
        }
    }
    base.to_owned()
}

fn replace_saal_imperative(base: &str) -> String {
    // ^([\u0641\u0648]\p{M}*)(\u0633\u0652\u0640) -> $1\u0627$2
    let chars: Vec<char> = base.chars().collect();
    if chars
        .first()
        .is_some_and(|&c| matches!(c, '\u{0641}' | '\u{0648}'))
    {
        let mut j = 1;
        while j < chars.len() && is_unicode_mark(chars[j]) {
            j += 1;
        }
        if j + 2 < chars.len()
            && chars[j] == '\u{0633}'
            && chars[j + 1] == '\u{0652}'
            && chars[j + 2] == '\u{0640}'
        {
            let mut out = String::with_capacity(base.len() + 2);
            out.extend(&chars[..j]);
            out.push('\u{0627}');
            out.extend(&chars[j..]);
            return out;
        }
    }
    base.to_owned()
}

fn replace_final_seated_hamza_after_madd(base: &str) -> String {
    // ([\u0627\u0648])[\u0623\u0626](\p{M}*)$ -> $1\u0621$2
    let chars: Vec<char> = base.chars().collect();
    let mut tail_end = chars.len();
    while tail_end > 0 && is_unicode_mark(chars[tail_end - 1]) {
        tail_end -= 1;
    }
    if tail_end >= 2
        && matches!(chars[tail_end - 2], '\u{0627}' | '\u{0648}')
        && matches!(chars[tail_end - 1], '\u{0623}' | '\u{0626}')
    {
        let mut out = String::with_capacity(base.len());
        out.extend(&chars[..tail_end - 1]);
        out.push('\u{0621}');
        out.extend(&chars[tail_end..]);
        return out;
    }
    base.to_owned()
}

fn replace_sad_with_small_seen(base: &str) -> String {
    // \u0635(\p{M}*[\u06DC\u06E3]) -> \u0633$1 (global)
    let chars: Vec<char> = base.chars().collect();
    let mut out = String::with_capacity(base.len());
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{0635}' {
            let mut j = i + 1;
            let mut has_small_seen = false;
            while j < chars.len() && is_unicode_mark(chars[j]) {
                if matches!(chars[j], '\u{06DC}' | '\u{06E3}') {
                    has_small_seen = true;
                }
                j += 1;
            }
            if has_small_seen {
                out.push('\u{0633}');
                i += 1;
                continue;
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

fn replace_silent_waw(base: &str) -> String {
    // \u0648\u06DF(?!\p{M}*\u{0644}) -> "" (global)
    let chars: Vec<char> = base.chars().collect();
    let mut out = String::with_capacity(base.len());
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{0648}' && i + 1 < chars.len() && chars[i + 1] == '\u{06DF}' {
            let mut k = i + 2;
            while k < chars.len() && is_unicode_mark(chars[k]) {
                k += 1;
            }
            if !(k < chars.len() && chars[k] == '\u{0644}') {
                i += 2;
                continue;
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

pub(super) fn replace_hamza_before_silent_yeh(word: &str) -> Option<String> {
    // \u0625(\p{M}*)\u064A\u06DF(?=\p{M}*\u{0647}) -> \u0626$1
    let chars: Vec<char> = word.chars().collect();
    for i in 0..chars.len() {
        if chars[i] == '\u{0625}' {
            let mut j = i + 1;
            while j < chars.len() && is_unicode_mark(chars[j]) {
                j += 1;
            }
            if j + 1 < chars.len() && chars[j] == '\u{064A}' && chars[j + 1] == '\u{06DF}' {
                let mut k = j + 2;
                while k < chars.len() && is_unicode_mark(chars[k]) {
                    k += 1;
                }
                if k < chars.len() && chars[k] == '\u{0647}' {
                    let mut out = String::with_capacity(word.len());
                    out.extend(&chars[..i]);
                    out.push('\u{0626}');
                    out.extend(&chars[i + 1..j]);
                    out.extend(&chars[j + 2..]);
                    return Some(out);
                }
            }
        }
    }
    None
}

pub(super) fn imlaei_alternates(base: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut push = |alt: String| {
        if alt != base {
            out.push(alt);
        }
    };
    if let Some((a, b)) = replace_final_waw_hamza(base) {
        push(a);
        push(b);
    } else {
        push(replace_final_silent_alif(base));
    }
    push(replace_medial_silent_alif(base));
    push(replace_final_hamza_alif(base));
    push(replace_final_hamza_waw(base));
    push(replace_saal_imperative(base));
    push(replace_final_seated_hamza_after_madd(base));
    push(replace_sad_with_small_seen(base));
    push(replace_silent_waw(base));
    out
}
