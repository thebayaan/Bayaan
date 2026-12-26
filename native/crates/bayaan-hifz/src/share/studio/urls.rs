//! Share URL builders and Share-as-Text formatters (`shareUtils.ts`).

use serde::{Deserialize, Serialize};

use super::verse_text::is_arabic_indic_digit;
use super::*;

// ── App-Wide URL Sharing & Share-as-Text Builders (`shareUtils.ts`) ─────────

/// Analytics content category inferred from a Bayaan share URL (`inferShareContentType`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum ShareUrlContentType {
    Verse,
    Surah,
    Mushaf,
    Reciter,
    Adhkar,
}

/// `https://app.thebayaan.com/reciter/{slug}`
pub fn reciter_share_url(slug: &str) -> String {
    format!("{SHARE_BASE_URL}/reciter/{}", slug.trim())
}

/// `https://app.thebayaan.com/reciter/{slug}/{surahNum}[?rewayah={id}][&t={sec}]`
pub fn recitation_share_url(
    reciter_slug: &str,
    surah_num: u16,
    rewayah_id: Option<&str>,
    timestamp_sec: Option<u64>,
) -> String {
    let mut params: Vec<String> = Vec::new();
    if let Some(rw) = rewayah_id.map(str::trim).filter(|s| !s.is_empty()) {
        params.push(format!("rewayah={rw}"));
    }
    if let Some(t) = timestamp_sec.filter(|&secs| secs > 0) {
        params.push(format!("t={t}"));
    }
    let slug = reciter_slug.trim();
    if params.is_empty() {
        format!("{SHARE_BASE_URL}/reciter/{slug}/{surah_num}")
    } else {
        format!(
            "{SHARE_BASE_URL}/reciter/{slug}/{surah_num}?{}",
            params.join("&")
        )
    }
}

/// `https://app.thebayaan.com/quran/{surah}[?v={ayah}]`
pub fn surah_share_url(surah: u16, ayah: Option<u16>) -> String {
    match ayah.filter(|&a| a > 0) {
        Some(a) => format!("{SHARE_BASE_URL}/quran/{surah}?v={a}"),
        None => format!("{SHARE_BASE_URL}/quran/{surah}"),
    }
}

/// `https://app.thebayaan.com/quran/{surah}/{ayah}[?theme=light][&rewayah={nonHafs}]`
pub fn verse_share_url(
    surah: u16,
    ayah: u16,
    is_light_theme: bool,
    rewayah: Option<&str>,
) -> String {
    let mut params: Vec<String> = Vec::new();
    if is_light_theme {
        params.push("theme=light".to_owned());
    }
    if let Some(rw) = rewayah
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("hafs"))
    {
        params.push(format!("rewayah={rw}"));
    }
    if params.is_empty() {
        format!("{SHARE_BASE_URL}/quran/{surah}/{ayah}")
    } else {
        format!("{SHARE_BASE_URL}/quran/{surah}/{ayah}?{}", params.join("&"))
    }
}

/// Parses a Hafs storage anchor `"S:A"` or `"S:A:W"` and builds the canonical verse share URL,
/// appending `&word=W` ONLY when `W > 1` and `rewayah` is non-Hafs (`shareUtils.ts:77-87`).
pub fn anchor_share_url(
    anchor_key: &str,
    is_light_theme: bool,
    rewayah: Option<&str>,
) -> Option<String> {
    let parts: Vec<&str> = anchor_key.trim().split(':').collect();
    if parts.len() != 2 && parts.len() != 3 {
        return None;
    }
    let surah: u16 = parts[0].parse().ok()?;
    let ayah: u16 = parts[1].parse().ok()?;
    let word: u16 = if parts.len() == 3 {
        parts[2].parse().ok()?
    } else {
        1
    };
    if surah == 0 || surah > 114 || ayah == 0 || word == 0 {
        return None;
    }
    let url = verse_share_url(surah, ayah, is_light_theme, rewayah);
    let is_non_hafs = rewayah
        .map(str::trim)
        .is_some_and(|r| !r.is_empty() && !r.eq_ignore_ascii_case("hafs"));
    if word == 1 || !is_non_hafs {
        return Some(url);
    }
    let sep = if url.contains('?') { '&' } else { '?' };
    Some(format!("{url}{sep}word={word}"))
}

/// `https://app.thebayaan.com/mushaf/{page}[?theme=light]`
pub fn mushaf_share_url(page: u16, is_light_theme: bool) -> String {
    if is_light_theme {
        format!("{SHARE_BASE_URL}/mushaf/{page}?theme=light")
    } else {
        format!("{SHARE_BASE_URL}/mushaf/{page}")
    }
}

/// `https://app.thebayaan.com/adhkar/{superId}`
pub fn adhkar_share_url(super_id: &str) -> String {
    format!("{SHARE_BASE_URL}/adhkar/{}", super_id.trim())
}

/// `https://app.thebayaan.com/adhkar/{superId}/{dhikrId}`
pub fn dhikr_share_url(super_id: &str, dhikr_id: &str) -> String {
    format!(
        "{SHARE_BASE_URL}/adhkar/{}/{}",
        super_id.trim(),
        dhikr_id.trim()
    )
}

/// Infers analytics content type from a share URL (`shareUtils.ts:104-112`).
pub fn infer_share_content_type(url: &str) -> ShareUrlContentType {
    let path = url.split('?').next().unwrap_or(url);
    if let Some(rest) = path.split("/quran/").nth(1) {
        let mut segs = rest.split('/').filter(|s| !s.is_empty());
        if let Some(s) = segs.next()
            && s.chars().all(|c| c.is_ascii_digit())
        {
            if let Some(a) = segs.next()
                && a.chars().all(|c| c.is_ascii_digit())
            {
                return ShareUrlContentType::Verse;
            }
            return ShareUrlContentType::Surah;
        }
    }
    if path.contains("/mushaf/") {
        return ShareUrlContentType::Mushaf;
    }
    if path.contains("/adhkar/") {
        return ShareUrlContentType::Adhkar;
    }
    ShareUrlContentType::Reciter
}

/// Extracts surah number from `/quran/{surah}` or `/reciter/{slug}/{surah}` (`shareUtils.ts:114-118`).
pub fn extract_surah_id_from_url(url: &str) -> Option<u16> {
    let path = url.split('?').next().unwrap_or(url);
    if let Some(rest) = path.split("/quran/").nth(1)
        && let Some(seg) = rest.split('/').next()
        && let Ok(n) = seg.parse::<u16>()
        && (1..=114).contains(&n)
    {
        return Some(n);
    }
    if let Some(rest) = path.split("/reciter/").nth(1) {
        let mut segs = rest.split('/').filter(|s| !s.is_empty());
        let _slug = segs.next()?;
        if let Some(seg) = segs.next()
            && let Ok(n) = seg.parse::<u16>()
            && (1..=114).contains(&n)
        {
            return Some(n);
        }
    }
    None
}

/// Formats `"Quran {ref}"` (Hafs) or `"Quran {ref} · {rewayah}"` (non-Hafs) matching
/// `ShareContent.tsx:219-273` (`sheets:share.reference` / `referenceWithRewayah`).
pub fn format_quran_text_citation(
    verse_ref: &str,
    rewayah_slug: Option<&str>,
    rewayah_short_label: Option<&str>,
) -> String {
    let trimmed_ref = verse_ref.trim();
    let is_non_hafs = rewayah_slug
        .map(str::trim)
        .is_some_and(|s| !s.is_empty() && !s.eq_ignore_ascii_case("hafs"));
    if is_non_hafs {
        let label = rewayah_short_label
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .or_else(|| rewayah_slug.map(str::trim).filter(|s| !s.is_empty()))
            .unwrap_or("Hafs");
        format!("Quran {trimmed_ref} \u{00B7} {label}")
    } else {
        format!("Quran {trimmed_ref}")
    }
}

/// Joins consecutive verse texts (`rewayahVerseText.ts` `joinVerseTexts`). A line break follows a
/// verse that ends with its number. Without one, the rewayah reads on into the next Hafs verse, so
/// the text continues on the same line.
pub fn join_verse_texts(verse_texts: &[String]) -> String {
    let mut out = String::new();
    for text in verse_texts.iter().map(|t| t.trim()) {
        if text.is_empty() {
            continue;
        }
        if let Some(last) = out.chars().next_back() {
            out.push(if is_arabic_indic_digit(last) {
                '\n'
            } else {
                ' '
            });
        }
        out.push_str(text);
    }
    out
}

/// Formats the complete Share-as-Text payload (`ShareContent.tsx:219-273`):
/// `[joined_verses, translation?, "-- " + citation].join("\n\n")`.
pub fn format_share_as_text_message(
    verse_texts: &[String],
    translation: Option<&str>,
    verse_ref: &str,
    rewayah_slug: Option<&str>,
    rewayah_short_label: Option<&str>,
) -> String {
    let mut parts: Vec<String> = Vec::with_capacity(3);
    let joined_verses = join_verse_texts(verse_texts);
    if !joined_verses.is_empty() {
        parts.push(joined_verses);
    }
    if let Some(tr) = translation.map(str::trim).filter(|s| !s.is_empty()) {
        parts.push(tr.to_owned());
    }
    let citation = format_quran_text_citation(verse_ref, rewayah_slug, rewayah_short_label);
    parts.push(format!("-- {citation}"));
    parts.join("\n\n")
}
