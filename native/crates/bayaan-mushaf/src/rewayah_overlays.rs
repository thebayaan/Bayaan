//! Rewayah identity taxonomy (20 canonical slugs: 8 bundled + 12 taxonomy-only),
//! 4-renderer gating (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`), Rewayah diff & Silah
//! overlays (`<prefix>-diff.json`), Rewayah Basmala overlays (`<prefix>-basmala.json`),
//! and Rewayah verse-unit drag-selection (`verseUnitDragSelect.ts` 1:1 parity).

use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::Path;

use bayaan_models::{
    BayaanError, BayaanResult, MushafLineType, MushafRenderer, MushafScript, PageLayout, RewayahId,
    VerseKey,
};
use bayaan_quran::{
    RewayahVerseUnits, VerseUnit, format_unit_range_label, hafs_keys_of_units,
    is_tajweed_allowed_for_rewayah, rewayah_counts_fatihah_basmala,
};
use serde::{Deserialize, Serialize};
use serde_json::Value as JsonValue;

use crate::justify::{PageGeometry, Rect};
use crate::shaper::BASMALLAH_TEXT;
use crate::tajweed::{REWAYAH_DIFF_BACKGROUND_ARGB, TajweedRule};

// ============================================================================
// 1. Canonical 20-Rewayah Taxonomy (`RewayahIdentity.ts` 1:1 Parity)
// ============================================================================

/// Metadata entry for one of the 20 canonical Quranic transmissions (`RewayahIdentity.ts`):
/// 8 with bundled Digital Khatt text/diff overlays + 12 taxonomy-only (audio-only today).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RewayahTaxonomyEntry {
    /// Canonical slug (`"hafs"`, `"warsh"`, `"hisham"`, ..., `"ishaq"`).
    pub slug: &'static str,
    /// Bundled [`RewayahId`] when text data is bundled (`Some` for the first 8, `None` for the 12 taxonomy-only).
    pub bundled_id: Option<RewayahId>,
    /// Qari (Imam) identifier matching `RewayahIdentity.ts::QARI_OF`.
    pub qari_id: &'static str,
    /// True iff Digital Khatt word data is bundled (`hasTextData`).
    pub has_text_data: bool,
    /// True iff `<prefix>-diff.json` is bundled (`hasDiffData` — the 7 non-Hafs bundled rewayat).
    pub has_diff_data: bool,
    /// Short English label.
    pub short_name_en: &'static str,
    /// Full "Student 'an Teacher" English label.
    pub long_name_en: &'static str,
    /// Short Arabic label.
    pub short_name_arabic: &'static str,
    /// Full Arabic label.
    pub long_name_arabic: &'static str,
}

/// Complete 20-rewayah taxonomy table matching `develop-ref/services/rewayah/RewayahIdentity.ts` order.
pub const REWAYAH_TAXONOMY: [RewayahTaxonomyEntry; 20] = [
    // ── 8 bundled with Digital Khatt text data ───────────────────────────────
    RewayahTaxonomyEntry {
        slug: "hafs",
        bundled_id: Some(RewayahId::Hafs),
        qari_id: "asim",
        has_text_data: true,
        has_diff_data: false,
        short_name_en: "Hafs",
        long_name_en: "Hafs 'an 'Asim",
        short_name_arabic: "حفص",
        long_name_arabic: "حفص عن عاصم",
    },
    RewayahTaxonomyEntry {
        slug: "shubah",
        bundled_id: Some(RewayahId::Shubah),
        qari_id: "asim",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Shu'bah",
        long_name_en: "Shu'bah 'an 'Asim",
        short_name_arabic: "شعبة",
        long_name_arabic: "شعبة عن عاصم",
    },
    RewayahTaxonomyEntry {
        slug: "al-bazzi",
        bundled_id: Some(RewayahId::Bazzi),
        qari_id: "ibnKathir",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Al-Bazzi",
        long_name_en: "Al-Bazzi 'an Ibn Kathir",
        short_name_arabic: "البزي",
        long_name_arabic: "البزي عن ابن كثير",
    },
    RewayahTaxonomyEntry {
        slug: "qunbul",
        bundled_id: Some(RewayahId::Qunbul),
        qari_id: "ibnKathir",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Qunbul",
        long_name_en: "Qunbul 'an Ibn Kathir",
        short_name_arabic: "قنبل",
        long_name_arabic: "قنبل عن ابن كثير",
    },
    RewayahTaxonomyEntry {
        slug: "warsh",
        bundled_id: Some(RewayahId::Warsh),
        qari_id: "nafi",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Warsh",
        long_name_en: "Warsh 'an Nafi'",
        short_name_arabic: "ورش",
        long_name_arabic: "ورش عن نافع",
    },
    RewayahTaxonomyEntry {
        slug: "qalun",
        bundled_id: Some(RewayahId::Qalun),
        qari_id: "nafi",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Qalun",
        long_name_en: "Qalun 'an Nafi'",
        short_name_arabic: "قالون",
        long_name_arabic: "قالون عن نافع",
    },
    RewayahTaxonomyEntry {
        slug: "al-duri-abi-amr",
        bundled_id: Some(RewayahId::Duri),
        qari_id: "abuAmr",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Al-Duri (Abu Amr)",
        long_name_en: "Al-Duri 'an Abi 'Amr",
        short_name_arabic: "الدوري (أبو عمرو)",
        long_name_arabic: "الدوري عن أبي عمرو",
    },
    RewayahTaxonomyEntry {
        slug: "al-susi",
        bundled_id: Some(RewayahId::Susi),
        qari_id: "abuAmr",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Al-Susi",
        long_name_en: "Al-Susi 'an Abi 'Amr",
        short_name_arabic: "السوسي",
        long_name_arabic: "السوسي عن أبي عمرو",
    },
    // ── 12 taxonomy-only rewayat (audio works, text preview unavailable) ─────
    RewayahTaxonomyEntry {
        slug: "hisham",
        bundled_id: None,
        qari_id: "ibnAmir",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Hisham",
        long_name_en: "Hisham 'an Ibn 'Amir",
        short_name_arabic: "هشام",
        long_name_arabic: "هشام عن ابن عامر",
    },
    RewayahTaxonomyEntry {
        slug: "ibn-dhakwan",
        bundled_id: None,
        qari_id: "ibnAmir",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Ibn Dhakwan",
        long_name_en: "Ibn Dhakwan 'an Ibn 'Amir",
        short_name_arabic: "ابن ذكوان",
        long_name_arabic: "ابن ذكوان عن ابن عامر",
    },
    RewayahTaxonomyEntry {
        slug: "khalaf-an-hamzah",
        bundled_id: None,
        qari_id: "hamzah",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Khalaf (Hamzah)",
        long_name_en: "Khalaf 'an Hamzah",
        short_name_arabic: "خلف (حمزة)",
        long_name_arabic: "خلف عن حمزة",
    },
    RewayahTaxonomyEntry {
        slug: "khallad",
        bundled_id: None,
        qari_id: "hamzah",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Khallad",
        long_name_en: "Khallad 'an Hamzah",
        short_name_arabic: "خلاد",
        long_name_arabic: "خلاد عن حمزة",
    },
    RewayahTaxonomyEntry {
        slug: "al-duri-al-kisai",
        bundled_id: None,
        qari_id: "kisai",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Al-Duri (al-Kisa'i)",
        long_name_en: "Al-Duri 'an Al-Kisa'i",
        short_name_arabic: "الدوري (الكسائي)",
        long_name_arabic: "الدوري عن الكسائي",
    },
    RewayahTaxonomyEntry {
        slug: "abu-al-harith",
        bundled_id: None,
        qari_id: "kisai",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Abu al-Harith",
        long_name_en: "Abu Al-Harith 'an Al-Kisa'i",
        short_name_arabic: "أبو الحارث",
        long_name_arabic: "أبو الحارث عن الكسائي",
    },
    RewayahTaxonomyEntry {
        slug: "ibn-jammaz",
        bundled_id: None,
        qari_id: "abuJafar",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Ibn Jammaz",
        long_name_en: "Ibn Jammaz 'an Abi Ja'far",
        short_name_arabic: "ابن جماز",
        long_name_arabic: "ابن جماز عن أبي جعفر",
    },
    RewayahTaxonomyEntry {
        slug: "ibn-wardan",
        bundled_id: None,
        qari_id: "abuJafar",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Ibn Wardan",
        long_name_en: "Ibn Wardan 'an Abi Ja'far",
        short_name_arabic: "ابن وردان",
        long_name_arabic: "ابن وردان عن أبي جعفر",
    },
    RewayahTaxonomyEntry {
        slug: "rawh",
        bundled_id: None,
        qari_id: "yaqub",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Rawh",
        long_name_en: "Rawh 'an Ya'qub",
        short_name_arabic: "روح",
        long_name_arabic: "روح عن يعقوب",
    },
    RewayahTaxonomyEntry {
        slug: "ruwais",
        bundled_id: None,
        qari_id: "yaqub",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Ruwais",
        long_name_en: "Ruwais 'an Ya'qub",
        short_name_arabic: "رويس",
        long_name_arabic: "رويس عن يعقوب",
    },
    RewayahTaxonomyEntry {
        slug: "idris",
        bundled_id: None,
        qari_id: "khalafAlBazzar",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Idris",
        long_name_en: "Idris 'an Khalaf",
        short_name_arabic: "إدريس",
        long_name_arabic: "إدريس عن خلف",
    },
    RewayahTaxonomyEntry {
        slug: "ishaq",
        bundled_id: None,
        qari_id: "khalafAlBazzar",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Ishaq",
        long_name_en: "Ishaq 'an Khalaf",
        short_name_arabic: "إسحاق",
        long_name_arabic: "إسحاق عن خلف",
    },
];

/// Returns all 20 canonical rewayah taxonomy entries (8 bundled + 12 taxonomy-only).
pub const fn all_rewayah_taxonomy() -> &'static [RewayahTaxonomyEntry; 20] {
    &REWAYAH_TAXONOMY
}

/// Resolves a canonical slug, legacy/registry alias, reciter-catalog slug, or catalog name
/// (`"Al-Duri (Abu Amr)"`, `"Shu'bah A'n Assem"`) into one of the 20 [`RewayahTaxonomyEntry`] records.
pub fn resolve_rewayah_taxonomy(input: &str) -> Option<&'static RewayahTaxonomyEntry> {
    let norm = input
        .to_ascii_lowercase()
        .replace(['\'', '(', ')'], "")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join("-");
    let canonical = match norm.as_str() {
        "hafs" | "hafs-an-assem" => "hafs",
        "shubah" | "shouba" | "shubah-an-assem" => "shubah",
        "al-bazzi"
        | "bazzi"
        | "albizi-an-ibn-katheer"
        | "al-bazzi-qunbul"
        | "albizi-and-qunbol-an-ibn-katheer" => "al-bazzi",
        "qunbul" | "qumbul" | "qunbol" | "qunbol-an-ibn-katheer" => "qunbul",
        "warsh"
        | "warsh-an-nafi"
        | "warsh-azraq"
        | "warsh-asbahani"
        | "warsh-an-nafi-men-tariq-alazraq"
        | "warsh-an-nafi-men-tariq-abi-baker-alasbahani" => "warsh",
        "qalun"
        | "qalon"
        | "qaloon"
        | "qalon-an-nafi"
        | "qalon-nasheet"
        | "qalon-an-nafi-men-tariq-abi-nasheet" => "qalun",
        "al-duri-abi-amr" | "duri" | "doori" | "al-duri" | "aldori-an-abi-amr" | "al-duri-amr"
        | "al-duri-abu-amr" => "al-duri-abi-amr",
        "al-susi" | "susi" | "soosi" | "assosi-an-abi-amr" => "al-susi",
        "hisham" | "hesham-an-ibn-amer" => "hisham",
        "ibn-dhakwan" | "ibn-thakwan-an-ibn-amer" => "ibn-dhakwan",
        "khalaf-an-hamzah" | "khalaf" | "khalaf-hamzah" => "khalaf-an-hamzah",
        "khallad" | "khallad-an-hamzah" => "khallad",
        "al-duri-al-kisai" | "aldorai-an-alkisaai" | "al-duri-kisai" | "aldorai-an-al-kisaai" => {
            "al-duri-al-kisai"
        }
        "abu-al-harith" | "abu-al-harith-an-alkisai" | "abu-al-harith-an-al-kisai" => {
            "abu-al-harith"
        }
        "ibn-jammaz" | "ibn-jammaz-an-abi-jafar" => "ibn-jammaz",
        "ibn-wardan" | "ibn-wardan-an-abi-jafar" => "ibn-wardan",
        "rawh" | "rawh-an-yaqub" => "rawh",
        "ruwais" | "ruways" | "ruwais-an-yaqub" => "ruwais",
        "idris" | "idris-an-khalaf" | "idris-an-khalaf-al-bazzar" => "idris",
        "ishaq" | "ishaq-an-khalaf" | "ishaq-an-khalaf-al-bazzar" => "ishaq",
        _ => return None,
    };
    REWAYAH_TAXONOMY.iter().find(|e| e.slug == canonical)
}

// ============================================================================
// 2. 4-Renderer Gating Resolver (`mushafSettingsStore.ts` 1:1 Parity)
// ============================================================================

/// Complete gating & rendering resolution for a `(MushafRenderer, RewayahId)` pair.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RendererResolution {
    pub requested_renderer: MushafRenderer,
    pub effective_renderer: MushafRenderer,
    pub rewayah: RewayahId,
    /// Always `604` across all 4 `origin/develop` renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`).
    pub total_pages: u16,
    /// False only for `(DkIndopak, non-Hafs)`.
    pub is_compatible: bool,
    /// True when `dk_indopak` was requested for a non-Hafs rewayah and auto-gated to `dk_v2`.
    pub hafs_only_gated: bool,
    /// True iff QCF 1440 `COLR`/`CPAL` glyphs are drawn (`QcfV2` + `Hafs`).
    pub uses_qcf_glyphs: bool,
    /// True iff `qcf_v2` automatically draws Digital Khatt Madani fallback for a non-Hafs rewayah.
    pub uses_dk_fallback: bool,
    /// Active Digital Khatt font family (`"DigitalKhattV1"` | `"DigitalKhattV2"` | `"DigitalKhattIndoPak"`).
    pub dk_font_family: String,
    /// Effective 604-page [`MushafScript`] for layout & words queries.
    pub layout_script: MushafScript,
    /// True iff 20-rule Tajweed coloring is permitted (strictly Hafs-only).
    pub tajweed_allowed: bool,
    /// True iff the rewayah counts al-Fatihah's Basmala (`1:1`) as a numbered verse.
    pub counts_fatihah_basmala: bool,
    /// Machine-readable reason when gated/fallback applies (`"dk_indopak_hafs_only"`, `"qcf_non_hafs_dk_fallback"`).
    pub fallback_reason: Option<String>,
}

/// Resolves exact rendering, font family, page count (`604`), and Hafs-only gating metadata
/// for `(renderer, rewayah)` matching `origin/develop` `store/mushafSettingsStore.ts:42-90`.
pub fn resolve_renderer_for_rewayah(
    renderer: MushafRenderer,
    rewayah: RewayahId,
) -> RendererResolution {
    let is_compatible = renderer.is_compatible_with_rewayah(rewayah);
    let effective_renderer = renderer.effective_for_rewayah(rewayah);
    let hafs_only_gated = !is_compatible;
    let uses_qcf_glyphs = effective_renderer.uses_qcf_glyphs(rewayah);
    let uses_dk_fallback = effective_renderer.uses_dk_fallback(rewayah);
    let dk_font_family = effective_renderer.dk_font_family(rewayah).to_owned();
    let layout_script = effective_renderer.layout_script(rewayah);
    let tajweed_allowed = is_tajweed_allowed_for_rewayah(rewayah);
    let counts_fatihah_basmala = rewayah_counts_fatihah_basmala(rewayah);
    let fallback_reason = if hafs_only_gated {
        Some("dk_indopak_hafs_only".to_owned())
    } else if uses_dk_fallback {
        Some("qcf_non_hafs_dk_fallback".to_owned())
    } else {
        None
    };

    RendererResolution {
        requested_renderer: renderer,
        effective_renderer,
        rewayah,
        total_pages: MushafRenderer::TOTAL_PAGES,
        is_compatible,
        hafs_only_gated,
        uses_qcf_glyphs,
        uses_dk_fallback,
        dk_font_family,
        layout_script,
        tajweed_allowed,
        counts_fatihah_basmala,
        fallback_reason,
    }
}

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

// ============================================================================
// 4. Rewayah Diff & Silah Overlay (`<prefix>-diff.json`, Format 2 + Legacy)
// ============================================================================

/// Whole-word background diff highlight (`REWAYAH_DIFF_BACKGROUND = rgba(255, 107, 53, 0.3)`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RewayahWordDiffSpan {
    pub line_number: u8,
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    /// Inclusive Unicode char offset inside the line's space-joined text.
    pub start_char: u32,
    /// Exclusive Unicode char offset inside the line's space-joined text (never covers trailing `۝N`).
    pub end_char: u32,
    /// Packed `0xAARRGGBB` (`0x4DFF_6B35` = `rgba(255, 107, 53, 0.3)`).
    pub color_argb: u32,
}

/// Foreground Silah (`#8A4FFF`) character highlight span on a Mushaf line.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RewayahSilahSpan {
    pub line_number: u8,
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    /// Inclusive Unicode char offset inside the line's space-joined text.
    pub start_char: u32,
    /// Exclusive Unicode char offset inside the line's space-joined text.
    pub end_char: u32,
    /// Packed `0xFF8A_4FFF` (`#8A4FFF`).
    pub color_argb: u32,
}

/// Complete page-level Rewayah diff & Silah highlight bundle (`FFI_SPEC.md` §3.3).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PageRewayahDiffs {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub diff_background_argb: u32,
    pub silah_color_argb: u32,
    pub word_diffs: Vec<RewayahWordDiffSpan>,
    pub silah_spans: Vec<RewayahSilahSpan>,
}

/// Parsed `<prefix>-diff.json` overlay for one non-Hafs rewayah (`RewayahDiffService.ts` 1:1).
///
/// Only paints whole-word content variants (`major` / `mukhtalif`) as background tints and
/// `silah` (`#8A4FFF`) as foreground spans, matching `constants/tajweedColors.ts:34-48`.
#[derive(Debug, Clone, Default)]
pub struct RewayahDiffOverlay {
    pub rewayah: Option<RewayahId>,
    pub format: Option<u32>,
    /// Hafs verse key -> set of 1-based word positions flagged as `major` or `mukhtalif`.
    whole_word_diffs: HashMap<String, HashSet<u16>>,
    /// Hafs verse key -> (word position -> char indices within the word; empty = whole word).
    silah_entries: HashMap<String, HashMap<u16, Vec<u16>>>,
}

impl RewayahDiffOverlay {
    /// Empty overlay (used for Hafs baseline, which has zero diffs).
    pub fn empty(rewayah: RewayahId) -> Self {
        Self {
            rewayah: Some(rewayah),
            format: Some(2),
            whole_word_diffs: HashMap::new(),
            silah_entries: HashMap::new(),
        }
    }

    /// Loads and parses `<prefix>-diff.json` from disk.
    pub fn from_file(rewayah: RewayahId, path: impl AsRef<Path>) -> BayaanResult<Self> {
        let content = fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!("failed to read rewayah diff overlay: {e}"),
        })?;
        Self::from_json(rewayah, &content)
    }

    /// Parses format-2 (`"__format": 2`) or legacy diff JSON.
    pub fn from_json(rewayah: RewayahId, json: &str) -> BayaanResult<Self> {
        if rewayah == RewayahId::Hafs {
            return Ok(Self::empty(rewayah));
        }
        let root: JsonValue =
            serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
                message: format!("invalid rewayah diff JSON: {e}"),
            })?;
        let Some(obj) = root.as_object() else {
            return Err(BayaanError::SerializationError {
                message: "rewayah diff JSON root must be an object".to_owned(),
            });
        };

        let format = obj
            .get("__format")
            .and_then(JsonValue::as_u64)
            .and_then(|v| u32::try_from(v).ok());

        let mut whole_word_diffs: HashMap<String, HashSet<u16>> = HashMap::new();
        let mut silah_entries: HashMap<String, HashMap<u16, Vec<u16>>> = HashMap::new();

        for (key, value) in obj {
            if key.starts_with("__") {
                continue;
            }
            if let Some(arr) = value.as_array() {
                // Legacy flat array (Shu'bah): whole-word 'major'
                let entry = whole_word_diffs.entry(key.clone()).or_default();
                for item in arr {
                    if let Some(pos) = item.as_u64().and_then(|v| u16::try_from(v).ok()) {
                        entry.insert(pos);
                    }
                }
                continue;
            }
            let Some(cat_map) = value.as_object() else {
                continue;
            };
            for (cat, entries_val) in cat_map {
                let Some(entries) = entries_val.as_array() else {
                    continue;
                };
                match cat.as_str() {
                    "major" | "mukhtalif" => {
                        let set = whole_word_diffs.entry(key.clone()).or_default();
                        for entry in entries {
                            if let Some(pos) = entry.as_u64().and_then(|v| u16::try_from(v).ok()) {
                                set.insert(pos);
                            } else if let Some(pair) = entry.as_array()
                                && let Some(pos) = pair
                                    .first()
                                    .and_then(JsonValue::as_u64)
                                    .and_then(|v| u16::try_from(v).ok())
                            {
                                set.insert(pos);
                            }
                        }
                    }
                    "silah" => {
                        let map = silah_entries.entry(key.clone()).or_default();
                        for entry in entries {
                            if let Some(pos) = entry.as_u64().and_then(|v| u16::try_from(v).ok()) {
                                map.insert(pos, Vec::new());
                            } else if let Some(pair) = entry.as_array()
                                && let Some(pos) = pair
                                    .first()
                                    .and_then(JsonValue::as_u64)
                                    .and_then(|v| u16::try_from(v).ok())
                            {
                                let char_indices = pair
                                    .get(1)
                                    .and_then(JsonValue::as_array)
                                    .map(|arr| {
                                        arr.iter()
                                            .filter_map(|v| {
                                                v.as_u64().and_then(|n| u16::try_from(n).ok())
                                            })
                                            .collect::<Vec<_>>()
                                    })
                                    .unwrap_or_default();
                                map.insert(pos, char_indices);
                            }
                        }
                    }
                    // Legacy removed categories (`tashil`, `madd`, `ibdal`, `taghliz`, `minor`)
                    // intentionally excluded per `constants/tajweedColors.ts:34-39`.
                    _ => {}
                }
            }
        }

        Ok(Self {
            rewayah: Some(rewayah),
            format,
            whole_word_diffs,
            silah_entries,
        })
    }

    pub fn has_diffs(&self) -> bool {
        !self.whole_word_diffs.is_empty()
    }

    pub fn has_silah(&self) -> bool {
        !self.silah_entries.is_empty()
    }

    /// Computes page-level whole-word diff background spans (`#FF6B35` @ 30%) and foreground
    /// Silah (`#8A4FFF`) spans indexed over each line's space-joined text.
    pub fn compute_page_diffs(&self, layout: &PageLayout) -> PageRewayahDiffs {
        let silah_argb = TajweedRule::Silah.default_color_argb();
        if layout.rewayah == RewayahId::Hafs {
            return PageRewayahDiffs {
                page_number: layout.page_number,
                script: layout.script,
                rewayah: layout.rewayah,
                diff_background_argb: REWAYAH_DIFF_BACKGROUND_ARGB,
                silah_color_argb: silah_argb,
                word_diffs: Vec::new(),
                silah_spans: Vec::new(),
            };
        }

        let mut word_diffs = Vec::new();
        let mut silah_spans = Vec::new();
        let legacy_silah_scan = self.format.is_none()
            && matches!(
                layout.rewayah,
                RewayahId::Bazzi | RewayahId::Qunbul | RewayahId::Warsh | RewayahId::Qalun
            );

        for line in &layout.lines {
            if line.line_type != MushafLineType::Ayah {
                continue;
            }
            let mut char_cursor: u32 = 0;
            for (word_idx, word) in line.words.iter().enumerate() {
                if word_idx > 0 {
                    char_cursor = char_cursor.saturating_add(1);
                }
                let word_start = char_cursor;
                let total_chars = word.text.chars().count() as u32;
                let whole_word_len = whole_word_char_len_excluding_marker(&word.text);
                char_cursor = char_cursor.saturating_add(total_chars);

                if whole_word_len == 0 {
                    continue;
                }

                let vk_str = word.verse_key.as_key_string();

                // 1. Whole-word content diff (`major` / `mukhtalif`)
                if self
                    .whole_word_diffs
                    .get(&vk_str)
                    .is_some_and(|set| set.contains(&word.position))
                {
                    word_diffs.push(RewayahWordDiffSpan {
                        line_number: line.line_number,
                        word_id: word.id,
                        verse_key: word.verse_key,
                        position: word.position,
                        start_char: word_start,
                        end_char: word_start.saturating_add(whole_word_len),
                        color_argb: REWAYAH_DIFF_BACKGROUND_ARGB,
                    });
                }

                // 2. Silah foreground spans (`#8A4FFF`)
                if let Some(indices) = self
                    .silah_entries
                    .get(&vk_str)
                    .and_then(|m| m.get(&word.position))
                {
                    if indices.is_empty() {
                        silah_spans.push(RewayahSilahSpan {
                            line_number: line.line_number,
                            word_id: word.id,
                            verse_key: word.verse_key,
                            position: word.position,
                            start_char: word_start,
                            end_char: word_start.saturating_add(whole_word_len),
                            color_argb: silah_argb,
                        });
                    } else {
                        let mut valid: Vec<u32> = indices
                            .iter()
                            .copied()
                            .map(u32::from)
                            .filter(|&c| c < whole_word_len)
                            .collect();
                        valid.sort_unstable();
                        valid.dedup();
                        for (run_start, run_end) in coalesce_char_runs(&valid) {
                            silah_spans.push(RewayahSilahSpan {
                                line_number: line.line_number,
                                word_id: word.id,
                                verse_key: word.verse_key,
                                position: word.position,
                                start_char: word_start.saturating_add(run_start),
                                end_char: word_start.saturating_add(run_end),
                                color_argb: silah_argb,
                            });
                        }
                    }
                } else if legacy_silah_scan {
                    let chars: Vec<char> =
                        word.text.chars().take(whole_word_len as usize).collect();
                    let mut scanned = Vec::new();
                    for (ci, &ch) in chars.iter().enumerate() {
                        if matches!(ch, '\u{06E5}' | '\u{06E6}') {
                            if ci > 0 && matches!(chars[ci - 1], '\u{064F}' | '\u{0650}') {
                                scanned.push((ci - 1) as u32);
                            }
                            scanned.push(ci as u32);
                        }
                    }
                    scanned.sort_unstable();
                    scanned.dedup();
                    for (run_start, run_end) in coalesce_char_runs(&scanned) {
                        silah_spans.push(RewayahSilahSpan {
                            line_number: line.line_number,
                            word_id: word.id,
                            verse_key: word.verse_key,
                            position: word.position,
                            start_char: word_start.saturating_add(run_start),
                            end_char: word_start.saturating_add(run_end),
                            color_argb: silah_argb,
                        });
                    }
                }
            }
        }

        PageRewayahDiffs {
            page_number: layout.page_number,
            script: layout.script,
            rewayah: layout.rewayah,
            diff_background_argb: REWAYAH_DIFF_BACKGROUND_ARGB,
            silah_color_argb: silah_argb,
            word_diffs,
            silah_spans,
        }
    }
}

/// Returns the character length of `word_text` excluding any trailing inline verse-end marker
/// (`" ۝N"` or standalone `"۝N"`), matching `lineWordSpans.ts::wordEnd`.
fn whole_word_char_len_excluding_marker(word_text: &str) -> u32 {
    if let Some(marker_byte) = word_text.find('\u{06DD}') {
        let prefix = word_text[..marker_byte].trim_end();
        prefix.chars().count() as u32
    } else {
        word_text.chars().count() as u32
    }
}

fn coalesce_char_runs(sorted_indices: &[u32]) -> Vec<(u32, u32)> {
    let mut runs = Vec::new();
    let mut iter = sorted_indices.iter().copied();
    let Some(mut start) = iter.next() else {
        return runs;
    };
    let mut end = start.saturating_add(1);
    for idx in iter {
        if idx == end {
            end = end.saturating_add(1);
        } else {
            runs.push((start, end));
            start = idx;
            end = idx.saturating_add(1);
        }
    }
    runs.push((start, end));
    runs
}

// ============================================================================
// 5. Detailed Tap Hit & Rewayah Verse-Unit Drag Selection
// ============================================================================

/// Detailed hit-test result returning BOTH exact word/character offset AND rewayah verse-unit
/// identity (with `unit_key = None` and `is_unnumbered_fatiha_basmala = true` on `1:0`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MushafTapHit {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub line_index: u32,
    pub line_number: u8,
    pub word_index_in_line: u32,
    pub char_start: u32,
    pub char_end: u32,
    pub char_index: u32,
    pub is_ayah_end: bool,
    pub is_unnumbered_fatiha_basmala: bool,
    /// Rewayah-native `"S:A"` unit key, or `None` on unnumbered Fatiha Basmala (`1:0`).
    pub unit_key: Option<String>,
    pub rect: Rect,
}

/// Result of selecting a rewayah verse-unit range (`verseUnitDragSelect.ts` 1:1 parity).
///
/// Explicitly returns empty `units` and `is_unnumbered_fatiha_basmala = true` when the start
/// word falls on the unnumbered Fatiha Basmala (`1:0`) in Warsh/Qalun/Duri/Susi.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct VerseUnitSelection {
    pub rewayah: RewayahId,
    pub page_number: u16,
    pub units: Vec<(VerseUnit, String)>,
    pub hafs_keys: Vec<String>,
    pub range_label: String,
    pub is_unnumbered_fatiha_basmala: bool,
    pub ordered_page_unit_keys: Vec<String>,
}

/// Computes a detailed [`MushafTapHit`] (word + line char offset + rewayah unit key) from a
/// cached [`PageLayout`] and [`PageGeometry`] at viewport pixel `(x, y)`.
pub fn hit_test_detailed(
    layout: &PageLayout,
    geometry: &PageGeometry,
    units_index: Option<&RewayahVerseUnits>,
    x: f32,
    y: f32,
) -> Option<MushafTapHit> {
    let hit = crate::justify::hit_test(geometry, x, y)?;
    let (line_idx, line) = layout
        .lines
        .iter()
        .enumerate()
        .find(|(_, l)| l.line_number == hit.line_number)?;

    let mut char_cursor: u32 = 0;
    let mut found_word_idx: Option<usize> = None;
    let mut found_char_start: u32 = 0;
    let mut found_char_end: u32 = 0;

    for (w_idx, w) in line.words.iter().enumerate() {
        if w_idx > 0 {
            char_cursor = char_cursor.saturating_add(1);
        }
        let len = w.text.chars().count() as u32;
        if w.id == hit.word_id {
            found_word_idx = Some(w_idx);
            found_char_start = char_cursor;
            found_char_end = char_cursor.saturating_add(len);
            break;
        }
        char_cursor = char_cursor.saturating_add(len);
    }

    let word_index_in_line = found_word_idx.unwrap_or(0) as u32;
    let char_len = found_char_end.saturating_sub(found_char_start);
    let char_index = if char_len <= 1 || hit.rect.width <= 0.0 {
        found_char_start
    } else {
        // RTL: right edge of word box corresponds to char_start, left edge to char_end - 1.
        let frac_from_right = ((hit.rect.right() - x) / hit.rect.width).clamp(0.0, 0.9999);
        let offset = (frac_from_right * (char_len as f32)).floor() as u32;
        found_char_start.saturating_add(offset.min(char_len.saturating_sub(1)))
    };

    let unnumbered_basmala =
        is_unnumbered_fatiha_basmala(layout.rewayah, hit.verse_key.surah, hit.verse_key.ayah);
    let unit_key = if unnumbered_basmala {
        None
    } else if layout.rewayah == RewayahId::Hafs {
        Some(hit.verse_key.as_key_string())
    } else {
        units_index
            .and_then(|idx| idx.unit_for_word_id(hit.word_id))
            .map(|u| u.key.clone())
    };

    Some(MushafTapHit {
        word_id: hit.word_id,
        verse_key: hit.verse_key,
        position: hit.position,
        line_index: line_idx as u32,
        line_number: hit.line_number,
        word_index_in_line,
        char_start: found_char_start,
        char_end: found_char_end,
        char_index,
        is_ayah_end: hit.is_ayah_end,
        is_unnumbered_fatiha_basmala: unnumbered_basmala,
        unit_key,
        rect: hit.rect,
    })
}

/// Computes forward-only rewayah verse-unit drag selection across a Mushaf page
/// (`develop-ref/components/mushaf/skia/verseUnitDragSelect.ts` 1:1 parity):
/// - Start word on unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Duri/Susi) explicitly returns
///   an EMPTY selection (`units = []`, `is_unnumbered_fatiha_basmala = true`).
/// - Forward drag (`current_idx >= start_idx`) selects consecutive units `ordered[start..=current]`.
/// - Backward drag (`current_idx < start_idx`) clamps to `[start_unit]` (never extends backwards).
pub fn select_verse_units_in_range(
    layout: &PageLayout,
    units_index: Option<&RewayahVerseUnits>,
    start_word_id: u32,
    current_word_id: Option<u32>,
) -> VerseUnitSelection {
    let rewayah = layout.rewayah;

    // Collect ordered selectable units on this page in reading order.
    let mut ordered_units: Vec<(VerseUnit, String)> = Vec::new();
    let mut seen_keys: HashSet<String> = HashSet::new();
    let mut word_to_unit_key: HashMap<u32, String> = HashMap::new();
    let mut start_word_vk: Option<VerseKey> = None;

    for line in &layout.lines {
        if line.line_type != MushafLineType::Ayah {
            continue;
        }
        for word in &line.words {
            if word.id == start_word_id {
                start_word_vk = Some(word.verse_key);
            }
            if is_unnumbered_fatiha_basmala(rewayah, word.verse_key.surah, word.verse_key.ayah) {
                continue;
            }
            if rewayah == RewayahId::Hafs {
                let key = word.verse_key.as_key_string();
                word_to_unit_key.insert(word.id, key.clone());
                if seen_keys.insert(key.clone()) {
                    // Build synthetic Hafs identity unit covering this verse's word IDs on the page.
                    let (first_id, last_id) = page_word_id_bounds_for_verse(layout, word.verse_key);
                    let unit = VerseUnit {
                        rewayah: RewayahId::Hafs,
                        surah: word.verse_key.surah,
                        ayah: word.verse_key.ayah,
                        key: key.clone(),
                        index: ordered_units.len(),
                        first_word_id: first_id,
                        last_word_id: last_id,
                        hafs_keys: vec![key.clone()],
                    };
                    ordered_units.push((unit, key));
                }
            } else if let Some(idx) = units_index
                && let Some(unit) = idx.unit_for_word_id(word.id)
            {
                word_to_unit_key.insert(word.id, unit.key.clone());
                if seen_keys.insert(unit.key.clone()) {
                    let anchor = idx
                        .hafs_anchor(unit)
                        .map(|a| a.key.clone())
                        .unwrap_or_else(|_| unit.key.clone());
                    ordered_units.push((unit.clone(), anchor));
                }
            }
        }
    }

    let ordered_page_unit_keys: Vec<String> =
        ordered_units.iter().map(|(u, _)| u.key.clone()).collect();

    // Check unnumbered Fatiha Basmala (`1:0`) explicitly!
    let start_is_unnumbered_basmala =
        start_word_vk.is_some_and(|vk| is_unnumbered_fatiha_basmala(rewayah, vk.surah, vk.ayah));
    if start_is_unnumbered_basmala {
        return VerseUnitSelection {
            rewayah,
            page_number: layout.page_number,
            units: Vec::new(),
            hafs_keys: Vec::new(),
            range_label: String::new(),
            is_unnumbered_fatiha_basmala: true,
            ordered_page_unit_keys,
        };
    }

    let Some(start_key) = word_to_unit_key.get(&start_word_id) else {
        return VerseUnitSelection {
            rewayah,
            page_number: layout.page_number,
            units: Vec::new(),
            hafs_keys: Vec::new(),
            range_label: String::new(),
            is_unnumbered_fatiha_basmala: false,
            ordered_page_unit_keys,
        };
    };

    let Some(start_idx) = ordered_page_unit_keys.iter().position(|k| k == start_key) else {
        return VerseUnitSelection {
            rewayah,
            page_number: layout.page_number,
            units: Vec::new(),
            hafs_keys: Vec::new(),
            range_label: String::new(),
            is_unnumbered_fatiha_basmala: false,
            ordered_page_unit_keys,
        };
    };

    let end_idx = current_word_id
        .and_then(|wid| word_to_unit_key.get(&wid))
        .and_then(|cur_key| ordered_page_unit_keys.iter().position(|k| k == cur_key))
        .map_or(start_idx, |cur_idx| {
            // Forward-only drag: backward past start clamps cleanly to start_idx.
            if cur_idx < start_idx {
                start_idx
            } else {
                cur_idx
            }
        });

    let selected: Vec<(VerseUnit, String)> = ordered_units[start_idx..=end_idx].to_vec();
    let unit_refs: Vec<VerseUnit> = selected.iter().map(|(u, _)| u.clone()).collect();
    let hafs_keys = hafs_keys_of_units(&unit_refs);
    let range_label = match (unit_refs.first(), unit_refs.last()) {
        (Some(first), Some(last)) => {
            format_unit_range_label(first.surah, first.ayah, last.surah, last.ayah)
        }
        _ => String::new(),
    };

    VerseUnitSelection {
        rewayah,
        page_number: layout.page_number,
        units: selected,
        hafs_keys,
        range_label,
        is_unnumbered_fatiha_basmala: false,
        ordered_page_unit_keys,
    }
}

fn page_word_id_bounds_for_verse(layout: &PageLayout, verse_key: VerseKey) -> (u32, u32) {
    let mut first = u32::MAX;
    let mut last = 0u32;
    for line in &layout.lines {
        for w in &line.words {
            if w.verse_key == verse_key {
                first = first.min(w.id);
                last = last.max(w.id);
            }
        }
    }
    if first == u32::MAX {
        (0, 0)
    } else {
        (first, last)
    }
}
