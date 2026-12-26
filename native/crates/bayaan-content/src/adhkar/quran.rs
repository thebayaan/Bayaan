//! Quran passage references for dhikr rows: the mapped span table, passage
//! byte ranges and span text joining.

use super::*;

impl AdhkarEngine {
    /// Resolves Quran passage byte ranges & Digital Khatt spans for `dhikr_id` (`utils/adhkarQuran.ts`).
    pub fn quran_passages_for_dhikr(&self, dhikr_id: &str) -> Option<AdhkarQuranPassages> {
        let entry = self.dhikr(dhikr_id)?;
        resolve_adhkar_quran_passages(&entry.id, &entry.arabic)
    }
}

// ── Quran Passage Reference Resolution (`utils/adhkarQuran.ts`) ─────────────

const fn full_span(surah: u16, ayah_from: u16, ayah_to: u16) -> AdhkarQuranSpan {
    AdhkarQuranSpan {
        surah,
        ayah_from,
        ayah_to,
        word_from: None,
        word_to: None,
    }
}

const fn partial_span(
    surah: u16,
    ayah: u16,
    word_from: u16,
    word_to: Option<u16>,
) -> AdhkarQuranSpan {
    AdhkarQuranSpan {
        surah,
        ayah_from: ayah,
        ayah_to: ayah,
        word_from: Some(word_from),
        word_to,
    }
}

const AL_IKHLAS_SPAN: AdhkarQuranSpan = full_span(112, 1, 4);
const AL_FALAQ_SPAN: AdhkarQuranSpan = full_span(113, 1, 5);
const AN_NAS_SPAN: AdhkarQuranSpan = full_span(114, 1, 6);
const AYAT_AL_KURSI_SPAN: AdhkarQuranSpan = full_span(2, 255, 255);
const AZ_ZUKHRUF_13_14_SPAN: AdhkarQuranSpan = AdhkarQuranSpan {
    surah: 43,
    ayah_from: 13,
    ayah_to: 14,
    word_from: Some(12),
    word_to: None,
};
const THREE_QULS_SPANS: [AdhkarQuranSpan; 3] = [AL_IKHLAS_SPAN, AL_FALAQ_SPAN, AN_NAS_SPAN];

/// All 55 mapped Adhkar rows with Quran passages (`utils/adhkarQuran.ts` `ADHKAR_QURAN_SPANS`).
const ADHKAR_QURAN_SPAN_TABLE: [(&str, &[AdhkarQuranSpan]); ADHKAR_QURAN_MAPPED_ROW_COUNT] = [
    // Hisn al-Muslim rows with ﴿ ﴾ passages (15)
    ("4", &[full_span(3, 190, 200)]),
    ("50", &[partial_span(23, 14, 18, None)]),
    ("70", &THREE_QULS_SPANS),
    ("71", &[AYAT_AL_KURSI_SPAN]),
    ("74", &[partial_span(3, 159, 19, Some(26))]),
    ("75", &[AYAT_AL_KURSI_SPAN]),
    ("76", &THREE_QULS_SPANS),
    ("99", &THREE_QULS_SPANS),
    ("100", &[AYAT_AL_KURSI_SPAN]),
    ("101", &[full_span(2, 285, 286)]),
    ("135", &[full_span(57, 3, 3)]),
    ("206", &[AZ_ZUKHRUF_13_14_SPAN]),
    ("207", &[AZ_ZUKHRUF_13_14_SPAN]),
    ("235", &[partial_span(2, 201, 4, None)]),
    ("236", &[partial_span(2, 158, 1, Some(6))]),
    // Quranic duas: the whole row is the passage (40)
    ("quranic-1", &[partial_span(2, 127, 8, None)]),
    ("quranic-2", &[full_span(2, 128, 128)]),
    ("quranic-3", &[partial_span(2, 201, 4, None)]),
    ("quranic-4", &[partial_span(2, 250, 6, None)]),
    ("quranic-5", &[partial_span(2, 285, 22, None)]),
    ("quranic-6", &[partial_span(2, 286, 13, Some(19))]),
    ("quranic-7", &[partial_span(2, 286, 20, Some(30))]),
    ("quranic-8", &[partial_span(2, 286, 31, None)]),
    ("quranic-9", &[full_span(3, 8, 8)]),
    ("quranic-10", &[full_span(3, 9, 9)]),
    ("quranic-11", &[partial_span(3, 16, 3, None)]),
    ("quranic-12", &[full_span(3, 53, 53)]),
    ("quranic-13", &[partial_span(3, 147, 7, None)]),
    ("quranic-14", &[partial_span(3, 191, 13, None)]),
    ("quranic-15", &[full_span(3, 192, 192)]),
    ("quranic-16", &[full_span(3, 193, 193)]),
    ("quranic-17", &[full_span(3, 194, 194)]),
    ("quranic-18", &[partial_span(5, 83, 17, None)]),
    ("quranic-19", &[partial_span(5, 114, 5, None)]),
    ("quranic-20", &[partial_span(7, 23, 2, None)]),
    ("quranic-21", &[partial_span(7, 47, 8, None)]),
    ("quranic-22", &[partial_span(7, 89, 34, None)]),
    ("quranic-23", &[partial_span(7, 126, 11, None)]),
    (
        "quranic-24",
        &[AdhkarQuranSpan {
            surah: 10,
            ayah_from: 85,
            ayah_to: 86,
            word_from: Some(5),
            word_to: None,
        }],
    ),
    ("quranic-25", &[full_span(14, 38, 38)]),
    ("quranic-26", &[full_span(14, 40, 40)]),
    ("quranic-27", &[full_span(14, 41, 41)]),
    ("quranic-28", &[partial_span(18, 10, 7, None)]),
    ("quranic-29", &[partial_span(23, 109, 7, None)]),
    ("quranic-30", &[partial_span(23, 118, 2, None)]),
    (
        "quranic-31",
        &[AdhkarQuranSpan {
            surah: 25,
            ayah_from: 65,
            ayah_to: 66,
            word_from: Some(3),
            word_to: None,
        }],
    ),
    ("quranic-32", &[partial_span(25, 74, 3, None)]),
    ("quranic-33", &[partial_span(35, 34, 2, None)]),
    ("quranic-34", &[partial_span(40, 7, 14, None)]),
    ("quranic-35", &[full_span(40, 8, 9)]),
    ("quranic-36", &[partial_span(59, 10, 6, None)]),
    ("quranic-37", &[partial_span(60, 4, 46, None)]),
    ("quranic-38", &[full_span(60, 5, 5)]),
    ("quranic-39", &[partial_span(66, 8, 35, None)]),
    ("quranic-40", &[partial_span(66, 11, 10, None)]),
];

/// Looks up the mapped Hafs Digital Khatt Quran spans for `dhikr_id` (`utils/adhkarQuran.ts`).
pub fn adhkar_quran_spans(dhikr_id: &str) -> Option<&'static [AdhkarQuranSpan]> {
    ADHKAR_QURAN_SPAN_TABLE
        .iter()
        .find_map(|&(id, spans)| (id == dhikr_id).then_some(spans))
}

/// Returns all 55 dhikr IDs mapped to Quran passages (`utils/adhkarQuran.ts`).
pub fn all_quran_mapped_dhikr_ids() -> Vec<&'static str> {
    ADHKAR_QURAN_SPAN_TABLE.iter().map(|&(id, _)| id).collect()
}

/// Finds UTF-8 byte ranges of `﴿ ... ﴾` blocks inside `arabic`, or `[0..arabic.len()]`
/// when `arabic` contains no `﴿` (`utils/adhkarQuran.ts` `findQuranPassages`).
pub fn find_quran_passage_ranges(arabic: &str) -> Vec<AdhkarTextRange> {
    const OPEN: char = '﴿';
    const CLOSE: char = '﴾';

    if !arabic.contains(OPEN) {
        return vec![AdhkarTextRange {
            start: 0,
            end: arabic.len(),
        }];
    }

    let mut ranges = Vec::new();
    let mut from = 0usize;
    while from < arabic.len() {
        let Some(rel_start) = arabic[from..].find(OPEN) else {
            break;
        };
        let start = from + rel_start;
        let close = arabic[start..].find(CLOSE).map(|off| start + off);
        let marks = arabic[start..].find("))").map(|off| start + off);
        let end = match (close, marks) {
            (Some(c), None) => c + CLOSE.len_utf8(),
            (Some(c), Some(m)) if c < m => c + CLOSE.len_utf8(),
            (_, Some(m)) => m,
            (None, None) => arabic.len(),
        };
        ranges.push(AdhkarTextRange { start, end });
        from = end.max(start + OPEN.len_utf8());
    }
    ranges
}

/// Resolves a mapped dhikr row's Quran passage byte ranges and spans (`getAdhkarQuranPassages`).
/// Returns `None` if `dhikr_id` is unmapped or if `ranges.len() != spans.len()`.
pub fn resolve_adhkar_quran_passages(dhikr_id: &str, arabic: &str) -> Option<AdhkarQuranPassages> {
    let spans = adhkar_quran_spans(dhikr_id)?;
    let ranges = find_quran_passage_ranges(arabic);
    if ranges.len() != spans.len() {
        return None;
    }
    Some(AdhkarQuranPassages {
        dhikr_id: dhikr_id.to_owned(),
        ranges,
        spans: spans.to_vec(),
    })
}

/// Joins Hafs Digital Khatt words for `span` separated by single spaces (`joinSpanText`).
/// Returns `""` if any covered verse returns an empty word slice so callers fall back cleanly.
pub fn join_quran_span_text<F>(span: &AdhkarQuranSpan, mut get_verse_words: F) -> String
where
    F: FnMut(&str) -> Vec<(u16, String)>,
{
    let mut parts = Vec::new();
    for ayah in span.ayah_from..=span.ayah_to {
        let key = format!("{}:{ayah}", span.surah);
        let words = get_verse_words(&key);
        if words.is_empty() {
            return String::new();
        }
        let from = if ayah == span.ayah_from {
            span.word_from.unwrap_or(1)
        } else {
            1
        };
        let to = if ayah == span.ayah_to {
            span.word_to.unwrap_or(u16::MAX)
        } else {
            u16::MAX
        };
        for (pos, text) in words {
            if pos >= from && pos <= to {
                parts.push(text);
            }
        }
    }
    parts.join(" ")
}
