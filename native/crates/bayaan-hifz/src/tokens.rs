//! The Tilawa `tilawa-atomic-v3` phoneme inventory (38 symbols: CTC blank + 37 compact tokens).

use std::sync::LazyLock;

/// Compact token string of `ref-v3.json`'s inventory; token `i` has model id `i + 1`.
pub const COMPACT_TOKENS: &str = "|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~";

/// Number of model output classes (blank + 37 tokens).
pub const VOCAB_SIZE: usize = 38;
/// CTC blank id.
pub const BLANK: u8 = 0;
/// Explicit word-boundary token id (`|`).
pub const WORD_BOUNDARY: u8 = 1;

/// First id of the short/long vowel tokens (`a i u A I U`).
const FIRST_VOWEL: u8 = 31;
const LAST_VOWEL: u8 = 36;
/// Ghunnah / nasalization modifier token (`~`).
pub const GHUNNAH: u8 = 37;

/// Maps a compact-token char to its model id.
#[must_use]
pub fn id_of(c: char) -> Option<u8> {
    COMPACT_TOKENS
        .chars()
        .position(|t| t == c)
        .and_then(|i| u8::try_from(i + 1).ok())
}

/// Maps a model id back to its compact-token char (`None` for blank / out of range).
#[must_use]
pub fn char_of(id: u8) -> Option<char> {
    if id == BLANK {
        return None;
    }
    COMPACT_TOKENS.chars().nth(usize::from(id) - 1)
}

/// Whether the id is one of the six vowel tokens (`a i u A I U`).
#[must_use]
pub fn is_vowel(id: u8) -> bool {
    (FIRST_VOWEL..=LAST_VOWEL).contains(&id)
}

/// Whether the id is a vowel or soft tajweed modifier (`a i u A I U ~`) that carries
/// lower alignment deletion cost and never triggers a hard consonant-substitution defect.
#[must_use]
pub fn is_soft_token(id: u8) -> bool {
    is_vowel(id) || id == GHUNNAH
}

/// Whether the id is a long vowel (`A I U`).
#[must_use]
pub fn is_long_vowel(id: u8) -> bool {
    (FIRST_VOWEL + 3..=LAST_VOWEL).contains(&id)
}

/// Short counterpart of a long vowel id, if any.
#[must_use]
pub fn short_of_long(id: u8) -> Option<u8> {
    is_long_vowel(id).then(|| id - 3)
}

/// Substitution cost class between two *different* tokens: `Some(true)` when phonetically
/// confusable (the ASR frequently swaps them), `Some(false)` otherwise.
#[must_use]
pub fn confusable(a: u8, b: u8) -> bool {
    // Read once per alignment cell, so the pairs are resolved to ids only once.
    static TABLE: LazyLock<[[bool; VOCAB_SIZE]; VOCAB_SIZE]> = LazyLock::new(|| {
        std::array::from_fn(|a| std::array::from_fn(|b| confusable_pair(a as u8, b as u8)))
    });
    TABLE
        .get(usize::from(a))
        .and_then(|row| row.get(usize::from(b)))
        .copied()
        .unwrap_or(false)
}

fn confusable_pair(a: u8, b: u8) -> bool {
    let (x, y) = (a.min(b), a.max(b));
    // Vowel quality/length confusions.
    if is_vowel(x) && is_vowel(y) {
        return short_of_long(y) == Some(x) || short_of_long(x) == Some(y) || (x == 31 && y == 32);
    }
    const PAIRS: &[(char, char)] = &[
        ('ء', 'ع'),
        ('ث', 'س'),
        ('ث', 'ت'),
        ('ذ', 'ز'),
        ('ذ', 'د'),
        ('ص', 'س'),
        ('ض', 'د'),
        ('ط', 'ت'),
        ('ظ', 'ز'),
        ('ظ', 'ذ'),
        ('ح', 'ه'),
        ('خ', 'ه'),
        ('غ', 'ق'),
        ('ك', 'ق'),
        ('ش', 'س'),
        ('ں', 'ن'),
        ('ں', 'م'),
        ('ض', 'ظ'),
    ];
    PAIRS.iter().any(|&(p, q)| {
        matches!((id_of(p), id_of(q)), (Some(i), Some(j)) if (i.min(j), i.max(j)) == (x, y))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ids_round_trip() {
        for id in 1..=37u8 {
            let c = char_of(id).expect("valid id");
            assert_eq!(id_of(c), Some(id));
        }
        assert_eq!(char_of(BLANK), None);
        assert_eq!(id_of('|'), Some(WORD_BOUNDARY));
        assert_eq!(COMPACT_TOKENS.chars().count() + 1, VOCAB_SIZE);
    }

    #[test]
    fn vowels_and_confusions() {
        let a = id_of('a').expect("a");
        let long_a = id_of('A').expect("A");
        assert!(is_vowel(a) && !is_long_vowel(a));
        assert!(is_long_vowel(long_a));
        assert_eq!(short_of_long(long_a), Some(a));
        assert!(confusable(a, long_a));
        let hamza = id_of('ء').expect("hamza");
        let ain = id_of('ع').expect("ain");
        assert!(confusable(hamza, ain) && confusable(ain, hamza));
        let ba = id_of('ب').expect("ba");
        assert!(!confusable(ba, ain));
    }
}
