//! Rewayah Basmala overlay (`<prefix>-basmala.json`).

use crate::shaper::BASMALLAH_TEXT;
use bayaan_models::{BayaanError, BayaanResult, RewayahId};
use bayaan_quran::rewayah_counts_fatihah_basmala;
use serde::Deserialize;
use std::collections::HashMap;
use std::fs;
use std::path::Path;

// ============================================================================
// 3. Rewayah Basmala Overlay (`<prefix>-basmala.json`, Contract C6)
// ============================================================================

const BASMALA_SKELETON: &str = "بسم الله الرحمن الرحيم";

/// Validated surah-opening Basmala text table for one rewayah (`RewayahBasmalaService.ts` 1:1).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RewayahBasmalaOverlay {
    pub rewayah: RewayahId,
    pub official: String,
    pub dk: String,
    pub by_surah_dk: HashMap<u16, String>,
}

#[derive(Debug, Deserialize)]
struct RawBasmalaSpelling {
    official: String,
    dk: String,
}

#[derive(Debug, Deserialize)]
struct RawBasmalaSource {
    file: String,
    sha256: String,
}

#[derive(Debug, Deserialize)]
struct RawRewayahBasmalaFile {
    #[serde(rename = "__format")]
    format: u32,
    rewayah: String,
    official: String,
    dk: String,
    #[serde(default, rename = "bySurah")]
    by_surah: HashMap<String, RawBasmalaSpelling>,
    source: RawBasmalaSource,
}

impl RewayahBasmalaOverlay {
    /// Built-in Hafs Basmala overlay (no external JSON required).
    pub fn hafs_builtin() -> Self {
        Self {
            rewayah: RewayahId::Hafs,
            official: BASMALLAH_TEXT.to_owned(),
            dk: BASMALLAH_TEXT.to_owned(),
            by_surah_dk: HashMap::new(),
        }
    }

    /// Parses and validates a contract-C6 `<prefix>-basmala.json` file from disk.
    pub fn from_file(expected_rewayah: RewayahId, path: impl AsRef<Path>) -> BayaanResult<Self> {
        let content = fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!("failed to read basmala overlay: {e}"),
        })?;
        Self::from_json(expected_rewayah, &content)
    }

    /// Parses and validates a contract-C6 `<prefix>-basmala.json` string.
    pub fn from_json(expected_rewayah: RewayahId, json: &str) -> BayaanResult<Self> {
        let raw: RawRewayahBasmalaFile =
            serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
                message: format!("invalid basmala overlay JSON: {e}"),
            })?;
        if raw.format != 1 {
            return Err(BayaanError::SerializationError {
                message: format!("unsupported basmala overlay __format {}", raw.format),
            });
        }
        if raw.rewayah != expected_rewayah.canonical_slug() {
            return Err(BayaanError::SerializationError {
                message: format!(
                    "basmala overlay declares rewayah '{}', expected '{}'",
                    raw.rewayah,
                    expected_rewayah.canonical_slug()
                ),
            });
        }
        if !is_valid_basmala_text(&raw.official) || !is_valid_basmala_text(&raw.dk) {
            return Err(BayaanError::SerializationError {
                message: format!("invalid basmala skeleton for {:?}", expected_rewayah),
            });
        }
        if raw.source.file.is_empty()
            || raw.source.sha256.len() != 64
            || !raw
                .source
                .sha256
                .bytes()
                .all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
        {
            return Err(BayaanError::SerializationError {
                message: "basmala overlay missing valid source file/sha256".to_owned(),
            });
        }

        let mut by_surah_dk = HashMap::new();
        for (surah_str, spelling) in raw.by_surah {
            let surah = surah_str
                .parse::<u16>()
                .map_err(|_| BayaanError::SerializationError {
                    message: format!("invalid surah key '{surah_str}' in basmala overlay"),
                })?;
            if !(1..=114).contains(&surah) || surah.to_string() != surah_str {
                return Err(BayaanError::SerializationError {
                    message: format!("out-of-range surah key '{surah_str}' in basmala overlay"),
                });
            }
            if !is_valid_basmala_text(&spelling.official) || !is_valid_basmala_text(&spelling.dk) {
                return Err(BayaanError::SerializationError {
                    message: format!("invalid bySurah[{surah}] basmala text"),
                });
            }
            if spelling.dk != raw.dk {
                by_surah_dk.insert(surah, spelling.dk);
            }
        }

        Ok(Self {
            rewayah: expected_rewayah,
            official: raw.official,
            dk: raw.dk,
            by_surah_dk,
        })
    }

    /// Returns the Digital Khatt Basmala text drawn for `surah` (or default `dk` when `surah` is `None` or has no override).
    pub fn text_for_surah(&self, surah: Option<u16>) -> &str {
        if let Some(s) = surah
            && let Some(custom) = self.by_surah_dk.get(&s)
        {
            return custom.as_str();
        }
        self.dk.as_str()
    }
}

/// Returns true iff `rewayah` treats al-Fatihah's opening Basmala as unnumbered (`1:0`:
/// Madani/Basri counts — Warsh, Qalun, Duri, Susi).
pub const fn is_unnumbered_fatiha_basmala(rewayah: RewayahId, surah: u16, ayah: u16) -> bool {
    surah == 1 && ayah == 1 && !rewayah_counts_fatihah_basmala(rewayah)
}

/// Validates that `text` consists of 4 single-space-separated words whose Arabic letter
/// skeleton matches `"بسم الله الرحمن الرحيم"` (`RewayahBasmalaService.ts::isBasmalaText`).
pub fn is_valid_basmala_text(text: &str) -> bool {
    let words: Vec<&str> = text.split(' ').collect();
    if words.len() != 4
        || words
            .iter()
            .any(|w| w.is_empty() || w.chars().any(char::is_whitespace))
    {
        return false;
    }
    let skeleton: String = text
        .chars()
        .filter(|&c| c != '\u{0640}' && !is_arabic_combining_mark_for_basmala(c))
        .map(|c| if c == '\u{0671}' { '\u{0627}' } else { c })
        .collect();
    skeleton == BASMALA_SKELETON
}

fn is_arabic_combining_mark_for_basmala(ch: char) -> bool {
    let cp = ch as u32;
    matches!(
        cp,
        0x0610..=0x061A
            | 0x064B..=0x065F
            | 0x0670
            | 0x06D6..=0x06DC
            | 0x06DF..=0x06E4
            | 0x06E7..=0x06E8
            | 0x06EA..=0x06ED
            | 0x08D3..=0x08FF
    )
}
