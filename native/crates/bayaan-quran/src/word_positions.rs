//! Coordinate conversion between Digital Khatt Mushaf slots (83,668 rows) and
//! QUL / WBW / I'rab word positions (77,429 content words).
//!
//! Digital Khatt and QUL agree everywhere across all 6,236 verses except three
//! verses where Digital Khatt splits `بَعْدَ مَا` into two word slots while QUL
//! counts it as a single word:
//! - `2:181`: Digital Khatt slots `3` & `4` -> QUL word `3`
//! - `8:6`: Digital Khatt slots `4` & `5` -> QUL word `4`
//! - `13:37`: Digital Khatt slots `8` & `9` -> QUL word `8`
//!
//! Additionally, QPC Tajweed data splits `إِلْ يَاسِينَ` in `37:130` into QPC
//! positions `[3, 4]` for Digital Khatt slot `3`, and omits slot `4`.

use bayaan_models::VerseKey;

/// Returns the Digital Khatt slot of the split-off `مَا` for the three verses
/// where Digital Khatt splits `بَعْدَ مَا` into two slots, or `None` elsewhere.
pub const fn dk_split_slot(verse: VerseKey) -> Option<u16> {
    match (verse.surah, verse.ayah) {
        (2, 181) => Some(4),
        (8, 6) => Some(5),
        (13, 37) => Some(9),
        _ => None,
    }
}

/// Maps a 1-based Digital Khatt word slot to its 1-based QUL / WBW / I'rab position.
///
/// Both slots of a split `بَعْدَ مَا` map to the same QUL word position.
pub const fn dk_to_qul_position(verse: VerseKey, dk_position: u16) -> u16 {
    match dk_split_slot(verse) {
        Some(split) if dk_position >= split => dk_position - 1,
        _ => dk_position,
    }
}

/// Maps a 1-based QUL / WBW / I'rab position to its Digital Khatt slot(s).
///
/// Returns two slots for `بَعْدَ مَا` in `2:181`, `8:6`, and `13:37`, and one
/// slot everywhere else.
pub fn qul_to_dk_positions(verse: VerseKey, qul_position: u16) -> Vec<u16> {
    match dk_split_slot(verse) {
        Some(split) if qul_position == split - 1 => vec![split - 1, split],
        Some(split) if qul_position >= split => vec![qul_position + 1],
        _ => vec![qul_position],
    }
}

/// Maps a 1-based Digital Khatt slot to its corresponding QPC Tajweed word position(s).
pub fn dk_to_qpc_tajweed_positions(verse: VerseKey, dk_position: u16) -> Vec<u16> {
    if verse.surah == 37 && verse.ayah == 130 {
        return match dk_position {
            3 => vec![3, 4],
            4 => Vec::new(),
            _ => vec![dk_position],
        };
    }
    vec![dk_position]
}
