//! Packed posting codes (bit layout, base-36 delta strings, scoring) and strict mushaf verse
//! addressing.

use super::{
    EXACT_SCORE, FLAG_HAS_HAMZA, FLAG_RASM_ONLY, FLAG_TIER_MASK, PREFIX_SCORE, QURAN_FLAG_RANGE,
    QURAN_SLOT_STRIDE, QuranPosting, RASM_PENALTY, TIER_SCORE,
};
use bayaan_models::{BayaanError, BayaanResult, SearchHit, TOTAL_VERSES, VerseKey};

/// Strict mushaf verse index lookup (`utils/search/quranIndexFormat.ts` `verseIndexOf`).
///
/// Rejects leading zeros (`"02:255"`), out-of-range surahs/ayahs, and malformed strings.
pub fn verse_index_of(verse_key: &str) -> Option<u16> {
    let (s_str, a_str) = verse_key.split_once(':')?;
    if a_str.contains(':')
        || s_str.is_empty()
        || a_str.is_empty()
        || s_str.len() > 3
        || a_str.len() > 3
        || s_str.starts_with('0')
        || a_str.starts_with('0')
        || !s_str.bytes().all(|b| b.is_ascii_digit())
        || !a_str.bytes().all(|b| b.is_ascii_digit())
    {
        return None;
    }
    let surah = s_str.parse::<u16>().ok()?;
    let ayah = a_str.parse::<u16>().ok()?;
    let key = VerseKey::new(surah, ayah).ok()?;
    key.to_verse_index().ok()
}

/// Formats a 0-based mushaf `verse_index` (`0..6236`) as `"S:A"`
/// (`utils/search/quranIndexFormat.ts` `verseKeyAt`).
pub fn verse_key_at(verse_index: u16) -> BayaanResult<String> {
    Ok(VerseKey::from_verse_index(verse_index)?.as_key_string())
}

/// Returns every matched 1-based DK word slot of `hit`, sorted ascending and deduplicated
/// (`utils/search/quranSearch.ts` `matchedPositions`).
pub fn matched_positions(hit: &SearchHit) -> Vec<u16> {
    let mut positions = Vec::new();
    for m in &hit.matches {
        for offset in 0..m.length {
            positions.push(m.position.saturating_add(offset));
        }
    }
    positions.sort_unstable();
    positions.dedup();
    positions
}

/// Packs a [`QuranPosting`] into its 26-bit unsigned integer code.
pub fn pack_posting(posting: QuranPosting) -> BayaanResult<u32> {
    if posting.verse_index >= TOTAL_VERSES {
        return Err(BayaanError::InvalidVerseIndex {
            index: posting.verse_index,
        });
    }
    if posting.position == 0 || u32::from(posting.position) >= QURAN_SLOT_STRIDE {
        return Err(BayaanError::InvalidArgument {
            message: format!("word position out of range: {}", posting.position),
        });
    }
    if !(1..=3).contains(&posting.tier) {
        return Err(BayaanError::InvalidArgument {
            message: format!("posting tier out of range: {}", posting.tier),
        });
    }
    let flags = u32::from(posting.tier)
        | if posting.has_hamza { FLAG_HAS_HAMZA } else { 0 }
        | if posting.rasm_only { FLAG_RASM_ONLY } else { 0 };
    let slot = u32::from(posting.verse_index) * QURAN_SLOT_STRIDE + u32::from(posting.position);
    Ok(slot * QURAN_FLAG_RANGE + flags)
}

/// Unpacks a 26-bit posting code into a [`QuranPosting`].
pub fn unpack_posting(code: u32) -> BayaanResult<QuranPosting> {
    let flags = code & (QURAN_FLAG_RANGE - 1);
    let tier = (flags & FLAG_TIER_MASK) as u8;
    if tier == 0 {
        return Err(BayaanError::SerializationError {
            message: format!("posting code {code} has invalid tier 0"),
        });
    }
    let slot = code >> 5;
    let verse_index_u32 = slot / QURAN_SLOT_STRIDE;
    let position_u32 = slot % QURAN_SLOT_STRIDE;
    if verse_index_u32 >= u32::from(TOTAL_VERSES) || position_u32 == 0 {
        return Err(BayaanError::SerializationError {
            message: format!(
                "posting code {code} out of range (verse_index={verse_index_u32}, pos={position_u32})"
            ),
        });
    }
    Ok(QuranPosting {
        verse_index: verse_index_u32 as u16,
        position: position_u32 as u16,
        tier,
        has_hamza: (flags & FLAG_HAS_HAMZA) != 0,
        rasm_only: (flags & FLAG_RASM_ONLY) != 0,
    })
}

/// Encodes strictly ascending posting codes as comma-separated base-36 deltas.
pub fn encode_postings(codes: &[u32]) -> BayaanResult<String> {
    if codes.is_empty() {
        return Ok(String::new());
    }
    let mut parts = Vec::with_capacity(codes.len());
    let mut prev = 0u32;
    for (idx, &code) in codes.iter().enumerate() {
        if idx > 0 && code <= prev {
            return Err(BayaanError::InvalidArgument {
                message: "posting codes must be strictly ascending".to_owned(),
            });
        }
        let delta = if idx == 0 { code } else { code - prev };
        parts.push(to_base36(delta));
        prev = code;
    }
    Ok(parts.join(","))
}

/// Decodes a comma-separated base-36 delta postings string into ascending `u32` codes.
pub fn decode_postings(encoded: &str) -> BayaanResult<Vec<u32>> {
    if encoded.is_empty() {
        return Ok(Vec::new());
    }
    let mut out = Vec::new();
    let mut acc = 0u32;
    for part in encoded.split(',') {
        let delta = parse_base36(part)?;
        acc = acc
            .checked_add(delta)
            .ok_or_else(|| BayaanError::SerializationError {
                message: format!("overflow decoding postings delta '{part}'"),
            })?;
        out.push(acc);
    }
    Ok(out)
}

fn to_base36(mut value: u32) -> String {
    const DIGITS: &[u8; 36] = b"0123456789abcdefghijklmnopqrstuvwxyz";
    if value == 0 {
        return "0".to_owned();
    }
    let mut buf = [0u8; 8];
    let mut idx = buf.len();
    while value > 0 {
        idx -= 1;
        buf[idx] = DIGITS[(value % 36) as usize];
        value /= 36;
    }
    String::from_utf8_lossy(&buf[idx..]).into_owned()
}

fn parse_base36(token: &str) -> BayaanResult<u32> {
    if token.is_empty() {
        return Err(BayaanError::SerializationError {
            message: "empty base-36 posting delta".to_owned(),
        });
    }
    let mut val = 0u32;
    for b in token.bytes() {
        let digit = match b {
            b'0'..=b'9' => u32::from(b - b'0'),
            b'a'..=b'z' => u32::from(b - b'a' + 10),
            _ => {
                return Err(BayaanError::SerializationError {
                    message: format!("invalid base-36 character in posting '{token}'"),
                });
            }
        };
        val = val
            .checked_mul(36)
            .and_then(|v| v.checked_add(digit))
            .ok_or_else(|| BayaanError::SerializationError {
                message: format!("base-36 integer overflow in '{token}'"),
            })?;
    }
    Ok(val)
}

#[inline]
pub(super) fn slot_of(code: u32) -> u32 {
    code >> 5
}

#[inline]
pub(super) fn flags_of(code: u32) -> u32 {
    code & (QURAN_FLAG_RANGE - 1)
}

#[inline]
pub(super) fn posting_score(code: u32, exact: bool) -> u32 {
    let flags = flags_of(code);
    let base = if exact { EXACT_SCORE } else { PREFIX_SCORE };
    let tier_bonus = (flags & FLAG_TIER_MASK) * TIER_SCORE;
    let penalty = if (flags & FLAG_RASM_ONLY) != 0 {
        RASM_PENALTY
    } else {
        0
    };
    (base + tier_bonus).saturating_sub(penalty)
}
