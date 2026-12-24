//! Seated-hamza engine: the everyday seats of a hamza drawn on the line or on a tatweel.

use super::chars::is_unicode_mark;

// ── Seated Hamza Engine (`utils/search/quranText.ts:182-347`) ───────────────

#[derive(Clone, Copy, PartialEq, Eq)]
enum Vowel {
    A,
    U,
    I,
}

impl Vowel {
    const fn seat(self) -> char {
        match self {
            Self::A => '\u{0623}',
            Self::U => '\u{0624}',
            Self::I => '\u{0626}',
        }
    }
}

#[derive(Clone)]
struct Unit {
    letter: char,
    marks: String,
}

fn units_of(word: &str) -> Vec<Unit> {
    let mut units: Vec<Unit> = Vec::new();
    for ch in word.chars() {
        if is_unicode_mark(ch)
            && let Some(last) = units.last_mut()
        {
            last.marks.push(ch);
        } else {
            units.push(Unit {
                letter: ch,
                marks: String::new(),
            });
        }
    }
    units
}

fn vowel_of(marks: &str) -> Option<Vowel> {
    if marks
        .chars()
        .any(|c| matches!(c, '\u{064D}' | '\u{0650}' | '\u{08F2}'))
    {
        return Some(Vowel::I);
    }
    if marks
        .chars()
        .any(|c| matches!(c, '\u{064C}' | '\u{064F}' | '\u{08F1}'))
    {
        return Some(Vowel::U);
    }
    if marks
        .chars()
        .any(|c| matches!(c, '\u{064B}' | '\u{064E}' | '\u{08F0}'))
    {
        return Some(Vowel::A);
    }
    None
}

fn is_unseated_hamza(unit: &Unit) -> bool {
    unit.letter == '\u{0621}'
        || (unit.letter == '\u{0640}'
            && unit
                .marks
                .chars()
                .any(|c| matches!(c, '\u{0654}' | '\u{0655}')))
}

const fn is_non_joining(c: char) -> bool {
    matches!(
        c,
        '\u{0621}'..='\u{0625}'
            | '\u{0627}'
            | '\u{0629}'
            | '\u{062F}'..='\u{0632}'
            | '\u{0648}'
            | '\u{0649}'
            | '\u{0671}'
    )
}

fn everyday_seats(units: &[Unit], i: usize) -> Vec<char> {
    let Some(unit) = units.get(i) else {
        return Vec::new();
    };
    let own = vowel_of(&unit.marks);
    let prev = if i > 0 { units.get(i - 1) } else { None };
    let next = units.get(i + 1);
    let alif_after =
        unit.marks.contains('\u{0670}') || next.is_some_and(|n| n.letter == '\u{0627}');

    let Some(prev) = prev else {
        if own == Some(Vowel::A) && alif_after {
            return Vec::new();
        }
        return vec![if own == Some(Vowel::I) {
            '\u{0625}'
        } else {
            '\u{0623}'
        }];
    };

    let before = vowel_of(&prev.marks);
    let long_alif = prev.letter == '\u{0627}' || prev.marks.contains('\u{0670}');
    let yeh = matches!(prev.letter, '\u{064A}' | '\u{0649}') && before.is_none();
    let waw = prev.letter == '\u{0648}' && before.is_none();
    let tanween_fath = unit
        .marks
        .chars()
        .any(|c| matches!(c, '\u{064B}' | '\u{08F0}'));
    let tanween_alif =
        tanween_fath && next.is_some_and(|n| n.letter == '\u{0627}') && i + 2 == units.len();

    if tanween_alif {
        if yeh {
            return vec![Vowel::I.seat()];
        }
        if let Some(b @ (Vowel::I | Vowel::U)) = before {
            return vec![b.seat()];
        }
        if before.is_none() && !long_alif && !waw {
            return if is_non_joining(prev.letter) {
                Vec::new()
            } else {
                vec![Vowel::I.seat()]
            };
        }
        return Vec::new();
    }

    if next.is_none() {
        if before.is_none() || long_alif || yeh || waw {
            return Vec::new();
        }
        return before.map_or_else(Vec::new, |b| vec![b.seat()]);
    }

    if i == 1
        && matches!(prev.letter, '\u{0628}' | '\u{0644}')
        && before == Some(Vowel::I)
        && own == Some(Vowel::A)
        && alif_after
    {
        return Vec::new();
    }

    if long_alif || waw {
        return match own {
            Some(v @ (Vowel::I | Vowel::U)) => vec![v.seat()],
            _ => Vec::new(),
        };
    }

    if yeh {
        return if own == Some(Vowel::A) && prev.marks.contains('\u{0652}') {
            vec![Vowel::I.seat(), Vowel::A.seat()]
        } else {
            vec![Vowel::I.seat()]
        };
    }

    let strongest = if before == Some(Vowel::I) || own == Some(Vowel::I) {
        Some(Vowel::I)
    } else if before == Some(Vowel::U) || own == Some(Vowel::U) {
        Some(Vowel::U)
    } else if before == Some(Vowel::A) || own == Some(Vowel::A) {
        Some(Vowel::A)
    } else {
        None
    };

    let Some(strongest) = strongest else {
        return Vec::new();
    };
    if strongest == Vowel::A && alif_after {
        return Vec::new();
    }

    let seat = strongest.seat();
    if i == 1 && prev.letter == '\u{0623}' && before == Some(Vowel::A) {
        let first = if own == Some(Vowel::I) {
            '\u{0625}'
        } else {
            '\u{0623}'
        };
        if first == seat {
            return vec![seat];
        }
        return vec![seat, first];
    }
    vec![seat]
}

/// Returns `word` with each hamza drawn on the line or on a tatweel placed on its
/// everyday seat (`يَسْـَٔلُونَكَ -> يَسْأَلُونَكَ`), at most 4 spellings.
pub fn seated_hamzas(word: &str) -> Vec<String> {
    let units = units_of(word);
    let mut spellings: Vec<Vec<Unit>> = vec![units.clone()];

    for (i, unit) in units.iter().enumerate() {
        if !is_unseated_hamza(unit) {
            continue;
        }
        let seats = everyday_seats(&units, i);
        if seats.is_empty() {
            continue;
        }
        let marks: String = unit
            .marks
            .chars()
            .filter(|&c| !matches!(c, '\u{0654}' | '\u{0655}'))
            .collect();
        let mut next_spellings = Vec::new();
        for spelling in &spellings {
            for &seat in &seats {
                if next_spellings.len() >= 4 {
                    break;
                }
                let mut copy = spelling.clone();
                copy[i] = Unit {
                    letter: seat,
                    marks: marks.clone(),
                };
                next_spellings.push(copy);
            }
            if next_spellings.len() >= 4 {
                break;
            }
        }
        spellings = next_spellings;
    }

    let mut out = Vec::new();
    for spelling in spellings {
        let mut text = String::with_capacity(word.len());
        for u in spelling {
            text.push(u.letter);
            text.push_str(&u.marks);
        }
        if text != word && !out.contains(&text) {
            out.push(text);
        }
    }
    out
}
