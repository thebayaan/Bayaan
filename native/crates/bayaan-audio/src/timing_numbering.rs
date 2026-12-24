//! Pure-Rust `TimingNumberingService`, contract-C3 `RewayahVerseMapService`,
//! `RewayahMemory` (`timing-set-rewayah`), O(log n) verse & word lookup, and
//! Basmala intro detection — 1:1 parity with `origin/develop`:
//! - `services/timestamps/TimingNumberingService.ts`
//! - `utils/timestampNumbering.ts`
//! - `utils/timestampUtils.ts`
//! - `services/mushaf/RewayahVerseMapService.ts`
//! - `services/rewayah/RewayahIdentity.ts`
//! - `hooks/useCurrentTrackRewayah.ts`

use std::collections::{BTreeMap, HashMap, HashSet};
use std::sync::{Arc, OnceLock};

use bayaan_models::{BayaanError, BayaanResult, RewayahId, SURAH_VERSE_COUNTS, TOTAL_SURAHS};
use serde::{Deserialize, Serialize};

// ── Constants (`TimingNumberingService.ts` & `utils/timestampNumbering.ts`) ──

/// Storage identifier used for persisted per-timing-set rewayah memory.
pub const REWAYAH_MEMORY_STORAGE_ID: &str = "timing-set-rewayah";

/// Discriminating surahs fetched for the set-level numbering vote.
pub const SET_CLASS_SAMPLE_SIZE: usize = 5;

/// Fewer successful observations than this leave a timing set unclassified.
pub const SET_CLASS_MIN_OBSERVATIONS: usize = 3;

/// Share of discriminating surahs that must agree for a conclusive verdict (`95%`).
pub const SET_CLASS_THRESHOLD: f64 = 0.95;

/// Longest wait before a set-level vote times out as `'unknown'` (`5_000 ms`).
pub const SET_CLASS_VOTE_TIMEOUT_MS: u64 = 5_000;

/// Retry cooldown after a failed or timed-out set-level vote (`5 min` = `300_000 ms`).
pub const SET_CLASS_RETRY_AFTER_MS: u64 = 5 * 60 * 1_000;

/// Contract-C3 verse map JSON schema version.
pub const VERSE_MAP_FORMAT: u32 = 1;

/// Label shown when verse tracking is unavailable for a surah.
pub const VERSE_TRACKING_UNAVAILABLE_LABEL: &str = "Verse tracking unavailable";

/// Separator used by `verse_key_list_id` / `parse_verse_key_list_id`.
const VERSE_KEY_LIST_SEPARATOR: char = '|';

// Embedded verbatim contract-C3 verse maps from `origin/develop` (`data/mushaf/digitalkhatt/`).
// Note: `qaloon` shares Madani numbering with `warsh`, `qumbul` shares Makki numbering
// with `bazzi`, and `soosi` shares Basri numbering with `doori` (verified byte-for-byte
// identical across all `verseCounts`, `r2h`, and `h2r` tables).
const WARSH_VERSEMAP_JSON: &str = include_str!("../data/warsh-versemap.json");
const BAZZI_VERSEMAP_JSON: &str = include_str!("../data/bazzi-versemap.json");
const DOORI_VERSEMAP_JSON: &str = include_str!("../data/doori-versemap.json");
const SHOUBA_VERSEMAP_JSON: &str = include_str!("../data/shouba-versemap.json");

// ── 20 Canonical Rewayah Slugs (`RewayahIdentity.ts` 1:1 Parity) ──────────────

/// All 20 canonical Quranic transmission slugs from `RewayahIdentity.ts`:
/// 8 bundled with Digital Khatt text/versemap data + 12 taxonomy-only (audio-only).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
pub enum CanonicalRewayah {
    // 8 with bundled Digital Khatt text & verse-map data
    Hafs,
    Shubah,
    AlBazzi,
    Qunbul,
    Warsh,
    Qalun,
    AlDuriAbiAmr,
    AlSusi,
    // 12 taxonomy-only (audio works, no bundled verse map / text)
    Hisham,
    IbnDhakwan,
    KhalafAnHamzah,
    Khallad,
    AlDuriAlKisai,
    AbuAlHarith,
    IbnJammaz,
    IbnWardan,
    Rawh,
    Ruwais,
    Idris,
    Ishaq,
}

impl CanonicalRewayah {
    /// Complete ordered list matching `ALL_REWAYAH_IDS` in `RewayahIdentity.ts`.
    pub const ALL: [Self; 20] = [
        Self::Hafs,
        Self::Shubah,
        Self::AlBazzi,
        Self::Qunbul,
        Self::Warsh,
        Self::Qalun,
        Self::AlDuriAbiAmr,
        Self::AlSusi,
        Self::Hisham,
        Self::IbnDhakwan,
        Self::KhalafAnHamzah,
        Self::Khallad,
        Self::AlDuriAlKisai,
        Self::AbuAlHarith,
        Self::IbnJammaz,
        Self::IbnWardan,
        Self::Rawh,
        Self::Ruwais,
        Self::Idris,
        Self::Ishaq,
    ];

    /// Canonical slug string matching `RewayahIdentity.ts`.
    pub const fn as_slug(self) -> &'static str {
        match self {
            Self::Hafs => "hafs",
            Self::Shubah => "shubah",
            Self::AlBazzi => "al-bazzi",
            Self::Qunbul => "qunbul",
            Self::Warsh => "warsh",
            Self::Qalun => "qalun",
            Self::AlDuriAbiAmr => "al-duri-abi-amr",
            Self::AlSusi => "al-susi",
            Self::Hisham => "hisham",
            Self::IbnDhakwan => "ibn-dhakwan",
            Self::KhalafAnHamzah => "khalaf-an-hamzah",
            Self::Khallad => "khallad",
            Self::AlDuriAlKisai => "al-duri-al-kisai",
            Self::AbuAlHarith => "abu-al-harith",
            Self::IbnJammaz => "ibn-jammaz",
            Self::IbnWardan => "ibn-wardan",
            Self::Rawh => "rawh",
            Self::Ruwais => "ruwais",
            Self::Idris => "idris",
            Self::Ishaq => "ishaq",
        }
    }

    /// Parses one of the 20 exact canonical slugs (used by `RewayahMemory` validation).
    pub fn from_canonical_slug(raw: &str) -> Option<Self> {
        match raw.trim() {
            "hafs" => Some(Self::Hafs),
            "shubah" => Some(Self::Shubah),
            "al-bazzi" => Some(Self::AlBazzi),
            "qunbul" => Some(Self::Qunbul),
            "warsh" => Some(Self::Warsh),
            "qalun" => Some(Self::Qalun),
            "al-duri-abi-amr" => Some(Self::AlDuriAbiAmr),
            "al-susi" => Some(Self::AlSusi),
            "hisham" => Some(Self::Hisham),
            "ibn-dhakwan" => Some(Self::IbnDhakwan),
            "khalaf-an-hamzah" => Some(Self::KhalafAnHamzah),
            "khallad" => Some(Self::Khallad),
            "al-duri-al-kisai" => Some(Self::AlDuriAlKisai),
            "abu-al-harith" => Some(Self::AbuAlHarith),
            "ibn-jammaz" => Some(Self::IbnJammaz),
            "ibn-wardan" => Some(Self::IbnWardan),
            "rawh" => Some(Self::Rawh),
            "ruwais" => Some(Self::Ruwais),
            "idris" => Some(Self::Idris),
            "ishaq" => Some(Self::Ishaq),
            _ => None,
        }
    }

    /// Migrates pre-canonical persisted slugs (`shouba`, `bazzi`, `qumbul`, `qaloon`,
    /// `doori`, `soosi`) or canonical slugs into a valid `CanonicalRewayah`, defaulting to `Hafs`.
    pub fn migrate_persisted_id(persisted: &str) -> Self {
        match persisted.trim() {
            "hafs" => Self::Hafs,
            "warsh" => Self::Warsh,
            "shouba" => Self::Shubah,
            "bazzi" => Self::AlBazzi,
            "qumbul" => Self::Qunbul,
            "qaloon" => Self::Qalun,
            "doori" => Self::AlDuriAbiAmr,
            "soosi" => Self::AlSusi,
            other => Self::from_canonical_slug(other).unwrap_or(Self::Hafs),
        }
    }

    /// Converts from one of the 8 bundled Mushaf [`RewayahId`] values.
    pub const fn from_rewayah_id(id: RewayahId) -> Self {
        match id {
            RewayahId::Hafs => Self::Hafs,
            RewayahId::Warsh => Self::Warsh,
            RewayahId::Qalun => Self::Qalun,
            RewayahId::Duri => Self::AlDuriAbiAmr,
            RewayahId::Susi => Self::AlSusi,
            RewayahId::Shubah => Self::Shubah,
            RewayahId::Qunbul => Self::Qunbul,
            RewayahId::Bazzi => Self::AlBazzi,
        }
    }

    /// Converts to one of the 8 bundled Mushaf [`RewayahId`] values (`None` for the 12 taxonomy-only slugs).
    pub const fn to_rewayah_id(self) -> Option<RewayahId> {
        match self {
            Self::Hafs => Some(RewayahId::Hafs),
            Self::Warsh => Some(RewayahId::Warsh),
            Self::Qalun => Some(RewayahId::Qalun),
            Self::AlDuriAbiAmr => Some(RewayahId::Duri),
            Self::AlSusi => Some(RewayahId::Susi),
            Self::Shubah => Some(RewayahId::Shubah),
            Self::Qunbul => Some(RewayahId::Qunbul),
            Self::AlBazzi => Some(RewayahId::Bazzi),
            _ => None,
        }
    }

    /// True iff Digital Khatt text data is bundled (`IDS_WITH_TEXT_DATA`).
    pub const fn has_text_data(self) -> bool {
        self.to_rewayah_id().is_some()
    }

    /// Bundled contract-C3 verse map file id, or `None` for Hafs (identity) and taxonomy-only slugs.
    pub const fn verse_map_file_id(self) -> Option<VerseMapFileId> {
        match self {
            Self::Warsh => Some(VerseMapFileId::Warsh),
            Self::Qalun => Some(VerseMapFileId::Qaloon),
            Self::AlBazzi => Some(VerseMapFileId::Bazzi),
            Self::Qunbul => Some(VerseMapFileId::Qumbul),
            Self::AlDuriAbiAmr => Some(VerseMapFileId::Doori),
            Self::AlSusi => Some(VerseMapFileId::Soosi),
            Self::Shubah => Some(VerseMapFileId::Shouba),
            _ => None,
        }
    }

    /// Short English display label matching `RewayahIdentity.ts`.
    pub const fn short_label_en(self) -> &'static str {
        match self {
            Self::Hafs => "Hafs",
            Self::Shubah => "Shu'bah",
            Self::AlBazzi => "Al-Bazzi",
            Self::Qunbul => "Qunbul",
            Self::Warsh => "Warsh",
            Self::Qalun => "Qalun",
            Self::AlDuriAbiAmr => "Al-Duri (Abu Amr)",
            Self::AlSusi => "Al-Susi",
            Self::Hisham => "Hisham",
            Self::IbnDhakwan => "Ibn Dhakwan",
            Self::KhalafAnHamzah => "Khalaf (Hamzah)",
            Self::Khallad => "Khallad",
            Self::AlDuriAlKisai => "Al-Duri (al-Kisa'i)",
            Self::AbuAlHarith => "Abu al-Harith",
            Self::IbnJammaz => "Ibn Jammaz",
            Self::IbnWardan => "Ibn Wardan",
            Self::Rawh => "Rawh",
            Self::Ruwais => "Ruwais",
            Self::Idris => "Idris",
            Self::Ishaq => "Ishaq",
        }
    }

    /// Resolves a Postgres/API `rewayat.name` (including all `"Men Tariq"` aliases from
    /// `data/rewayat.ts`, canonical registry kebab IDs, and canonical slugs) to a
    /// [`CanonicalRewayah`]. Also accepts the reciter catalog's slugs and English display
    /// names (`bayaan-content`), which clients hand back as a track's rewayah name.
    ///
    /// Returns `None` for unrecognized names AND for combined field recordings like
    /// `"Rowis and Rawh A'n Yakoob Al Hadrami"` (`rowis-rawh-an-yakoob`), matching
    /// `RewayahIdentity.ts::resolveRewayahFromName` 1:1.
    pub fn resolve_from_name(raw: &str) -> Option<Self> {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return None;
        }
        if let Some(exact) = Self::from_canonical_slug(trimmed) {
            return Some(exact);
        }

        // Exact API names, registry aliases, and kebab ids (normalized apostrophes + ASCII lowercase).
        let norm = trimmed
            .to_ascii_lowercase()
            .replace(['\u{2019}', '\u{2018}', '`'], "'");
        if let Some(exact) = Self::from_canonical_slug(&norm) {
            return Some(exact);
        }
        match norm.as_str() {
            // Hafs
            "hafs a'n assem" | "hafs an assem" | "hafs an asim" | "hafs-an-assem" => {
                Some(Self::Hafs)
            }
            // Shu'bah
            "shu'bah a'n assem" | "shubah a'n assem" | "shubah an assem" | "shubah an asim"
            | "shubah-an-assem" | "shouba" | "shu'bah" => Some(Self::Shubah),
            // Warsh
            "warsh a'n nafi'"
            | "warsh a'n nafi' men tariq alazraq"
            | "warsh a'n nafi' men tariq abi baker alasbahani"
            | "warsh an nafi"
            | "warsh-an-nafi"
            | "warsh-azraq"
            | "warsh-asbahani" => Some(Self::Warsh),
            // Qalun
            "qalon a'n nafi'"
            | "qalon a'n nafi' men tariq abi nasheet"
            | "qalun a'n nafi'"
            | "qalun an nafi"
            | "qalon-an-nafi"
            | "qalon-nasheet"
            | "qaloon"
            | "qalon" => Some(Self::Qalun),
            // Al-Bazzi
            "albizi a'n ibn katheer"
            | "albizi and qunbol a'n ibn katheer"
            | "al-bazzi a'n ibn kathir"
            | "albizi-an-ibn-katheer"
            | "bazzi" => Some(Self::AlBazzi),
            // Qunbul
            "qunbol a'n ibn katheer"
            | "qunbul a'n ibn kathir"
            | "qunbol-an-ibn-katheer"
            | "qumbul"
            | "qunbol" => Some(Self::Qunbul),
            // Al-Duri (Abi Amr)
            "aldori a'n abi amr"
            | "al-duri a'n abi amr"
            | "aldori-an-abi-amr"
            | "doori"
            | "duri"
            | "al-duri (abu amr)"
            | "al-duri-amr" => Some(Self::AlDuriAbiAmr),
            // Al-Susi
            "assosi a'n abi amr"
            | "al-susi a'n abi amr"
            | "assosi-an-abi-amr"
            | "soosi"
            | "susi" => Some(Self::AlSusi),
            // Ibn Dhakwan
            "ibn thakwan a'n ibn amer"
            | "ibn dhakwan a'n ibn amir"
            | "ibn-thakwan-an-ibn-amer"
            | "ibn dhakwan" => Some(Self::IbnDhakwan),
            // Hisham
            "hesham a'n ibn amer" | "hisham a'n ibn amir" | "hesham-an-ibn-amer" => {
                Some(Self::Hisham)
            }
            // Khalaf 'an Hamzah
            "khalaf a'n hamzah" | "khalaf an hamzah" | "khalaf (hamzah)" | "khalaf" => {
                Some(Self::KhalafAnHamzah)
            }
            // Khallad
            "khallad a'n hamzah" | "khallad-an-hamzah" => Some(Self::Khallad),
            // Al-Duri (Al-Kisa'i)
            "aldorai a'n al-kisa'ai"
            | "al-duri a'n al-kisa'i"
            | "aldorai-an-alkisaai"
            | "al-duri (al-kisa'i)"
            | "al-duri-kisai" => Some(Self::AlDuriAlKisai),
            // Abu Al-Harith
            "abu al-harith a'n al-kisa'i" | "abu-al-harith-an-alkisai" | "abu al-harith" => {
                Some(Self::AbuAlHarith)
            }
            // Ibn Jammaz
            "ibn jammaz a'n abi ja'far" | "ibn-jammaz-an-abi-jafar" | "ibn jammaz" => {
                Some(Self::IbnJammaz)
            }
            // Ibn Wardan
            "ibn wardan a'n abi ja'far" | "ibn-wardan-an-abi-jafar" | "ibn wardan" => {
                Some(Self::IbnWardan)
            }
            // Rawh
            "rawh a'n ya'qub" | "rawh-an-yaqub" => Some(Self::Rawh),
            // Ruwais
            "ruwais a'n ya'qub" | "ruwais-an-yaqub" => Some(Self::Ruwais),
            // Idris
            "idris a'n khalaf al-bazzar" | "idris-an-khalaf" => Some(Self::Idris),
            // Ishaq
            "ishaq a'n khalaf al-bazzar" | "ishaq-an-khalaf" => Some(Self::Ishaq),
            // The labels the apps show (`content:rewayat.entries.*.displayName`) that are not slugs.
            "shu'bah" | "شعبة" => Some(Self::Shubah),
            "حفص" => Some(Self::Hafs),
            "ورش" => Some(Self::Warsh),
            "قالون" => Some(Self::Qalun),
            "البزي" => Some(Self::AlBazzi),
            "قنبل" => Some(Self::Qunbul),
            "al-duri (abu amr)" | "الدوري (أبو عمرو)" => Some(Self::AlDuriAbiAmr),
            "السوسي" => Some(Self::AlSusi),
            "ibn dhakwan" | "ابن ذكوان" => Some(Self::IbnDhakwan),
            "هشام" => Some(Self::Hisham),
            "khalaf (hamzah)" | "خلف (حمزة)" => Some(Self::KhalafAnHamzah),
            "خلاد" => Some(Self::Khallad),
            "al-duri (al-kisa'i)" | "الدوري (الكسائي)" => Some(Self::AlDuriAlKisai),
            "abu al-harith" | "أبو الحارث" => Some(Self::AbuAlHarith),
            "ibn jammaz" | "ابن جماز" => Some(Self::IbnJammaz),
            "ibn wardan" | "ابن وردان" => Some(Self::IbnWardan),
            "روح" => Some(Self::Rawh),
            "رويس" => Some(Self::Ruwais),
            "إدريس" => Some(Self::Idris),
            "إسحاق" => Some(Self::Ishaq),
            // Combined recordings (`rowis-rawh-an-yakoob`) and unknown names intentionally return None
            _ => None,
        }
    }
}

/// Resolved display rewayah for an audio track, matching `useCurrentTrackResolvedRewayah`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResolvedTrackRewayah {
    /// Bundled Mushaf rewayah to render (`Hafs` when falling back).
    pub rewayah: RewayahId,
    /// Underlying canonical rewayah slug when recognized (including taxonomy-only ones like `"hisham"`).
    pub canonical_slug: Option<String>,
    /// Short English label of the displayed rewayah (`"Hafs"`, `"Warsh"`, ...).
    pub short_label: String,
    /// True when the track declared an explicit rewayah that could not be displayed natively
    /// (unresolved name or taxonomy-only rewayah without text data) and coerced to Hafs.
    pub is_fallback: bool,
}

impl ResolvedTrackRewayah {
    /// Value-comparable dedupe key matching `usePlayingRewayahObserver.ts:36`:
    /// `"{id}|{fb|ok}"`.
    pub fn dedupe_key(&self) -> String {
        format!(
            "{}|{}",
            self.rewayah.canonical_slug(),
            if self.is_fallback { "fb" } else { "ok" }
        )
    }
}

/// Resolves the display rewayah and fallback flag for a playing track (`useCurrentTrackRewayah.ts`).
///
/// - `rewayat_name`: catalog rewayat display name or upload `rewayahName` tag.
/// - `raw_rewayah_id`: optional explicit `track.rewayah_id` when no catalog name was looked up.
/// - `had_explicit_rewayah`: true when the track carried explicit rewayah metadata (`rewayatId`+`reciterId`
///   or upload `rewayahName`); false when untagged (defaults silently to Hafs with `is_fallback = false`).
pub fn resolve_track_rewayah(
    rewayat_name: Option<&str>,
    raw_rewayah_id: Option<&str>,
    had_explicit_rewayah: bool,
) -> ResolvedTrackRewayah {
    let explicit = had_explicit_rewayah
        || rewayat_name.is_some_and(|s| !s.trim().is_empty())
        || raw_rewayah_id.is_some_and(|s| !s.trim().is_empty());

    let canonical = rewayat_name
        .and_then(CanonicalRewayah::resolve_from_name)
        .or_else(|| raw_rewayah_id.and_then(CanonicalRewayah::resolve_from_name));

    if let Some(c) = canonical
        && let Some(bundled) = c.to_rewayah_id()
    {
        return ResolvedTrackRewayah {
            rewayah: bundled,
            canonical_slug: Some(c.as_slug().to_owned()),
            short_label: c.short_label_en().to_owned(),
            is_fallback: false,
        };
    }

    ResolvedTrackRewayah {
        rewayah: RewayahId::Hafs,
        canonical_slug: canonical.map(|c| c.as_slug().to_owned()),
        short_label: CanonicalRewayah::Hafs.short_label_en().to_owned(),
        is_fallback: explicit,
    }
}

// ── Contract-C3 Verse Maps (`RewayahVerseMapService.ts` 1:1 Parity) ──────────

/// Bundled contract-C3 verse map file identifier (`<id>-versemap.json`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum VerseMapFileId {
    Warsh,
    Qaloon,
    Bazzi,
    Qumbul,
    Doori,
    Soosi,
    Shouba,
}

impl VerseMapFileId {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Warsh => "warsh",
            Self::Qaloon => "qaloon",
            Self::Bazzi => "bazzi",
            Self::Qumbul => "qumbul",
            Self::Doori => "doori",
            Self::Soosi => "soosi",
            Self::Shouba => "shouba",
        }
    }
}

/// Hafs verse count for `surah` (`1..=114`), or `0` for invalid surah numbers.
pub const fn hafs_verse_count(surah: u16) -> u16 {
    if surah >= 1 && surah <= TOTAL_SURAHS {
        SURAH_VERSE_COUNTS[(surah - 1) as usize]
    } else {
        0
    }
}

/// Parses `"s:a"` where `1 <= s <= 114` and `a >= 1` (without clamping `a` to Hafs count,
/// because Makki/Medinan splits like Bazzi `112:5` exceed the Hafs surah verse count).
pub fn parse_unbounded_verse_key(key: &str) -> Option<(u16, u16)> {
    let trimmed = key.trim();
    let (s_str, a_str) = trimmed.split_once(':')?;
    if s_str.is_empty()
        || a_str.is_empty()
        || s_str.len() > 3
        || a_str.len() > 3
        || !s_str.bytes().all(|b| b.is_ascii_digit())
        || !a_str.bytes().all(|b| b.is_ascii_digit())
    {
        return None;
    }
    let surah = s_str.parse::<u16>().ok()?;
    let ayah = a_str.parse::<u16>().ok()?;
    if !(1..=TOTAL_SURAHS).contains(&surah) || ayah == 0 {
        return None;
    }
    Some((surah, ayah))
}

#[derive(Debug, Deserialize)]
struct RawVerseMapDoc {
    #[serde(rename = "__format")]
    format: Option<u32>,
    rewayah: Option<String>,
    #[serde(rename = "verseCounts")]
    verse_counts: Option<HashMap<String, serde_json::Value>>,
    r2h: Option<HashMap<String, Vec<String>>>,
    h2r: Option<HashMap<String, Vec<String>>>,
}

/// Validated, indexed contract-C3 verse map for one rewayah numbering system.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedVerseMap {
    /// 1-indexed by surah (`verse_counts[0] == 0`, `verse_counts[1..=114] >= 1`).
    verse_counts: [u16; 115],
    r2h: HashMap<String, Vec<String>>,
    h2r: HashMap<String, Vec<String>>,
    non_identity_surahs: HashSet<u16>,
}

impl ParsedVerseMap {
    /// Validates and indexes a contract-C3 `<file_id>-versemap.json` document.
    pub fn parse_json(raw_json: &str, expected_file_id: VerseMapFileId) -> BayaanResult<Self> {
        let doc: RawVerseMapDoc =
            serde_json::from_str(raw_json).map_err(|e| BayaanError::SerializationError {
                message: format!("{}: invalid verse map JSON: {e}", expected_file_id.as_str()),
            })?;
        let file_id = expected_file_id.as_str();

        if doc.format != Some(VERSE_MAP_FORMAT) {
            return Err(BayaanError::SerializationError {
                message: format!("{file_id}: unsupported verse map format {:?}", doc.format),
            });
        }
        if doc.rewayah.as_deref() != Some(file_id) {
            return Err(BayaanError::SerializationError {
                message: format!("{file_id}: verse map declares rewayah {:?}", doc.rewayah),
            });
        }
        let counts_obj = doc
            .verse_counts
            .ok_or_else(|| BayaanError::SerializationError {
                message: format!("{file_id}: verseCounts missing"),
            })?;

        let mut verse_counts = [0u16; 115];
        for s in 1..=TOTAL_SURAHS {
            let n = counts_obj
                .get(&s.to_string())
                .and_then(|v| v.as_u64())
                .and_then(|v| u16::try_from(v).ok())
                .filter(|&v| v >= 1)
                .ok_or_else(|| BayaanError::SerializationError {
                    message: format!("{file_id}: verseCounts[{s}] is invalid"),
                })?;
            verse_counts[usize::from(s)] = n;
        }

        let mut non_identity_surahs = HashSet::new();

        let raw_r2h = doc.r2h.ok_or_else(|| BayaanError::SerializationError {
            message: format!("{file_id}: r2h missing"),
        })?;
        let mut r2h = HashMap::with_capacity(raw_r2h.len());
        for (key, value) in raw_r2h {
            let (surah, ayah) =
                parse_unbounded_verse_key(&key).ok_or_else(|| BayaanError::SerializationError {
                    message: format!("{file_id}: r2h has invalid key \"{key}\""),
                })?;
            if ayah > verse_counts[usize::from(surah)] {
                return Err(BayaanError::SerializationError {
                    message: format!("{file_id}: r2h key \"{key}\" exceeds surah count"),
                });
            }
            if value.is_empty() {
                return Err(BayaanError::SerializationError {
                    message: format!("{file_id}: r2h[\"{key}\"] is empty"),
                });
            }
            for v in &value {
                let (vs, va) = parse_unbounded_verse_key(v).ok_or_else(|| {
                    BayaanError::SerializationError {
                        message: format!("{file_id}: r2h[\"{key}\"] has invalid target \"{v}\""),
                    }
                })?;
                if vs != surah || va > hafs_verse_count(vs) {
                    return Err(BayaanError::SerializationError {
                        message: format!(
                            "{file_id}: r2h[\"{key}\"] points outside its surah (\"{v}\")"
                        ),
                    });
                }
            }
            if value.len() != 1 || value[0] != key {
                non_identity_surahs.insert(surah);
            }
            r2h.insert(key, value);
        }

        let raw_h2r = doc.h2r.ok_or_else(|| BayaanError::SerializationError {
            message: format!("{file_id}: h2r missing"),
        })?;
        let mut h2r = HashMap::with_capacity(raw_h2r.len());
        for (key, value) in raw_h2r {
            let (surah, ayah) =
                parse_unbounded_verse_key(&key).ok_or_else(|| BayaanError::SerializationError {
                    message: format!("{file_id}: h2r has invalid key \"{key}\""),
                })?;
            if ayah > hafs_verse_count(surah) {
                return Err(BayaanError::SerializationError {
                    message: format!("{file_id}: h2r key \"{key}\" exceeds Hafs count"),
                });
            }
            for v in &value {
                let (vs, va) = parse_unbounded_verse_key(v).ok_or_else(|| {
                    BayaanError::SerializationError {
                        message: format!("{file_id}: h2r[\"{key}\"] has invalid target \"{v}\""),
                    }
                })?;
                if vs != surah || va > verse_counts[usize::from(vs)] {
                    return Err(BayaanError::SerializationError {
                        message: format!(
                            "{file_id}: h2r[\"{key}\"] points outside its surah (\"{v}\")"
                        ),
                    });
                }
            }
            if value.len() != 1 || value[0] != key {
                non_identity_surahs.insert(surah);
            }
            h2r.insert(key, value);
        }

        for s in 1..=TOTAL_SURAHS {
            if verse_counts[usize::from(s)] != hafs_verse_count(s) {
                non_identity_surahs.insert(s);
            }
        }

        Ok(Self {
            verse_counts,
            r2h,
            h2r,
            non_identity_surahs,
        })
    }

    /// Returns the rewayah's verse count for `surah` (`1..=114`).
    pub fn verse_count(&self, surah: u16) -> Option<u16> {
        if (1..=TOTAL_SURAHS).contains(&surah) {
            Some(self.verse_counts[usize::from(surah)])
        } else {
            None
        }
    }

    /// True iff `surah` is numbered identically to Hafs in this map.
    pub fn is_identity_surah(&self, surah: u16) -> bool {
        !self.non_identity_surahs.contains(&surah)
    }
}

fn default_warsh_map() -> Option<Arc<ParsedVerseMap>> {
    static MAP: OnceLock<Option<Arc<ParsedVerseMap>>> = OnceLock::new();
    MAP.get_or_init(|| {
        ParsedVerseMap::parse_json(WARSH_VERSEMAP_JSON, VerseMapFileId::Warsh)
            .ok()
            .map(Arc::new)
    })
    .clone()
}

fn default_bazzi_map() -> Option<Arc<ParsedVerseMap>> {
    static MAP: OnceLock<Option<Arc<ParsedVerseMap>>> = OnceLock::new();
    MAP.get_or_init(|| {
        ParsedVerseMap::parse_json(BAZZI_VERSEMAP_JSON, VerseMapFileId::Bazzi)
            .ok()
            .map(Arc::new)
    })
    .clone()
}

fn default_doori_map() -> Option<Arc<ParsedVerseMap>> {
    static MAP: OnceLock<Option<Arc<ParsedVerseMap>>> = OnceLock::new();
    MAP.get_or_init(|| {
        ParsedVerseMap::parse_json(DOORI_VERSEMAP_JSON, VerseMapFileId::Doori)
            .ok()
            .map(Arc::new)
    })
    .clone()
}

fn default_shouba_map() -> Option<Arc<ParsedVerseMap>> {
    static MAP: OnceLock<Option<Arc<ParsedVerseMap>>> = OnceLock::new();
    MAP.get_or_init(|| {
        ParsedVerseMap::parse_json(SHOUBA_VERSEMAP_JSON, VerseMapFileId::Shouba)
            .ok()
            .map(Arc::new)
    })
    .clone()
}

/// Pure-Rust `RewayahVerseMapService` backed by the bundled contract-C3 verse maps
/// (with optional per-rewayah overrides for tests or custom asset loading).
#[derive(Debug, Clone, Default)]
pub struct RewayahVerseMapService {
    overrides: HashMap<VerseMapFileId, Option<Arc<ParsedVerseMap>>>,
}

impl RewayahVerseMapService {
    /// Creates the default service backed by all 7 embedded contract-C3 verse maps.
    pub fn new() -> Self {
        Self::default()
    }

    /// Creates a service with explicit per-file overrides (`Some(None)` simulates an unavailable/corrupt map).
    pub fn with_overrides(overrides: HashMap<VerseMapFileId, Option<Arc<ParsedVerseMap>>>) -> Self {
        Self { overrides }
    }

    /// True when the rewayah should have numbering info (Hafs or one of the 7 bundled verse maps).
    pub const fn expects_verse_map(&self, rewayah: CanonicalRewayah) -> bool {
        matches!(rewayah, CanonicalRewayah::Hafs) || rewayah.verse_map_file_id().is_some()
    }

    /// True when valid numbering information is currently available for `rewayah`.
    pub fn has_verse_map(&self, rewayah: CanonicalRewayah) -> bool {
        if rewayah == CanonicalRewayah::Hafs {
            return true;
        }
        self.load(rewayah).is_some()
    }

    /// Returns the rewayah's verse count for `surah`, or `None` when unknown/unavailable.
    pub fn verse_count(&self, rewayah: CanonicalRewayah, surah: u16) -> Option<u16> {
        if !(1..=TOTAL_SURAHS).contains(&surah) {
            return None;
        }
        if rewayah == CanonicalRewayah::Hafs {
            return Some(hafs_verse_count(surah));
        }
        self.load(rewayah)?.verse_count(surah)
    }

    /// True when `rewayah` numbers `surah` identically to Hafs. `None` when unknown.
    pub fn is_identity_surah(&self, rewayah: CanonicalRewayah, surah: u16) -> Option<bool> {
        if !(1..=TOTAL_SURAHS).contains(&surah) {
            return None;
        }
        if rewayah == CanonicalRewayah::Hafs {
            return Some(true);
        }
        Some(self.load(rewayah)?.is_identity_surah(surah))
    }

    /// Hafs verse keys covered by `riwayah_key` in reading order.
    pub fn to_hafs_keys(&self, rewayah: CanonicalRewayah, riwayah_key: &str) -> Vec<String> {
        let Some((surah, ayah)) = parse_unbounded_verse_key(riwayah_key) else {
            return Vec::new();
        };
        if rewayah == CanonicalRewayah::Hafs {
            return if ayah <= hafs_verse_count(surah) {
                vec![riwayah_key.to_owned()]
            } else {
                Vec::new()
            };
        }
        let Some(map) = self.load(rewayah) else {
            return Vec::new();
        };
        let Some(count) = map.verse_count(surah) else {
            return Vec::new();
        };
        if ayah > count {
            return Vec::new();
        }
        if let Some(mapped) = map.r2h.get(riwayah_key) {
            mapped.clone()
        } else {
            vec![riwayah_key.to_owned()]
        }
    }

    /// Rewayah verse keys covering `hafs_key` in reading order.
    ///
    /// Empty when `hafs_key` belongs to no rewayah verse (e.g. Fatiha basmala `1:1`
    /// in Madani/Basri counts), invalid, or no map is available.
    pub fn to_riwayah_keys(&self, rewayah: CanonicalRewayah, hafs_key: &str) -> Vec<String> {
        let Some((surah, ayah)) = parse_unbounded_verse_key(hafs_key) else {
            return Vec::new();
        };
        if ayah > hafs_verse_count(surah) {
            return Vec::new();
        }
        if rewayah == CanonicalRewayah::Hafs {
            return vec![hafs_key.to_owned()];
        }
        let Some(map) = self.load(rewayah) else {
            return Vec::new();
        };
        if let Some(mapped) = map.h2r.get(hafs_key) {
            mapped.clone()
        } else {
            vec![hafs_key.to_owned()]
        }
    }

    fn load(&self, rewayah: CanonicalRewayah) -> Option<Arc<ParsedVerseMap>> {
        let file_id = rewayah.verse_map_file_id()?;
        if let Some(overridden) = self.overrides.get(&file_id) {
            return overridden.clone();
        }
        match file_id {
            VerseMapFileId::Warsh | VerseMapFileId::Qaloon => default_warsh_map(),
            VerseMapFileId::Bazzi | VerseMapFileId::Qumbul => default_bazzi_map(),
            VerseMapFileId::Doori | VerseMapFileId::Soosi => default_doori_map(),
            VerseMapFileId::Shouba => default_shouba_map(),
        }
    }
}

// ── Raw Timing Entries, Basmala Intro & O(log n) Verse/Word Lookup ───────────

/// Raw ayah timing entry preserving upstream numbering (`ayah_number == 0` pre-roll
/// and rewayah-specific ayah counts exceeding Hafs, e.g. Al-Bazzi `112:5`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct RawAyahTimestamp {
    #[serde(alias = "surahNumber", default)]
    pub surah_number: u16,
    #[serde(alias = "ayahNumber", alias = "ayah", alias = "verse_number")]
    pub ayah_number: u16,
    #[serde(
        alias = "timestampFrom",
        alias = "timestamp_from",
        alias = "start_ms",
        alias = "from"
    )]
    pub timestamp_from_ms: u64,
    #[serde(
        alias = "timestampTo",
        alias = "timestamp_to",
        alias = "end_ms",
        alias = "to"
    )]
    pub timestamp_to_ms: u64,
    #[serde(alias = "durationMs", default)]
    pub duration_ms: u64,
}

/// Word-level timing segment inside an ayah (1-based word position, sorted by `timestamp_from_ms`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct WordTimingSegment {
    pub word_position: u16,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
}

/// Parses CDN/fixture timestamp JSON (bare array, `{"ayahs":[...]}`, `{"verses":[...]}`,
/// or `{"timestamps":[...]}`) while preserving `ayahNumber == 0` pre-roll entries and
/// rewayah verse numbers > Hafs count (e.g. Al-Bazzi `112:5`).
pub fn parse_raw_timestamps_json(json: &str) -> BayaanResult<Vec<RawAyahTimestamp>> {
    let val: serde_json::Value =
        serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
            message: format!("invalid timestamps json: {e}"),
        })?;

    let items: &[serde_json::Value] = if let Some(arr) = val.as_array() {
        arr.as_slice()
    } else if let Some(arr) = val.get("ayahs").and_then(|v| v.as_array()) {
        arr.as_slice()
    } else if let Some(arr) = val.get("verses").and_then(|v| v.as_array()) {
        arr.as_slice()
    } else if let Some(arr) = val.get("timestamps").and_then(|v| v.as_array()) {
        arr.as_slice()
    } else {
        return Err(BayaanError::SerializationError {
            message:
                "timestamps JSON must be an array or object containing ayahs/verses/timestamps"
                    .to_owned(),
        });
    };

    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let surah_number = item
            .get("surahNumber")
            .or_else(|| item.get("surah_number"))
            .or_else(|| item.get("surah"))
            .and_then(|v| v.as_u64())
            .and_then(|n| u16::try_from(n).ok())
            .or_else(|| {
                item.get("verse_key")
                    .or_else(|| item.get("verseKey"))
                    .and_then(|v| v.as_str())
                    .and_then(|vk| vk.split(':').next())
                    .and_then(|s| s.parse::<u16>().ok())
            })
            .unwrap_or(0);

        let ayah_opt = item
            .get("ayahNumber")
            .or_else(|| item.get("ayah_number"))
            .or_else(|| item.get("ayah"))
            .or_else(|| item.get("verse_number"))
            .and_then(|v| v.as_u64())
            .and_then(|n| u16::try_from(n).ok())
            .or_else(|| {
                item.get("verse_key")
                    .or_else(|| item.get("verseKey"))
                    .and_then(|v| v.as_str())
                    .and_then(|vk| vk.rsplit(':').next())
                    .and_then(|a| a.parse::<u16>().ok())
            });

        let Some(ayah_number) = ayah_opt else {
            continue;
        };

        let timestamp_from_ms = item
            .get("timestampFrom")
            .or_else(|| item.get("timestamp_from"))
            .or_else(|| item.get("start_ms"))
            .or_else(|| item.get("from"))
            .and_then(|v| v.as_u64())
            .unwrap_or(0);
        let timestamp_to_ms = item
            .get("timestampTo")
            .or_else(|| item.get("timestamp_to"))
            .or_else(|| item.get("end_ms"))
            .or_else(|| item.get("to"))
            .and_then(|v| v.as_u64())
            .unwrap_or(timestamp_from_ms)
            .max(timestamp_from_ms);
        let duration_ms = item
            .get("durationMs")
            .or_else(|| item.get("duration_ms"))
            .and_then(|v| v.as_u64())
            .unwrap_or_else(|| timestamp_to_ms.saturating_sub(timestamp_from_ms));

        out.push(RawAyahTimestamp {
            surah_number,
            ayah_number,
            timestamp_from_ms,
            timestamp_to_ms,
            duration_ms,
        });
    }

    Ok(out)
}

/// O(log n) binary search for the ayah entry containing `position_ms` (`binarySearchAyah`).
///
/// Expects `entries` sorted ascending by `timestamp_from_ms`. Returns `None` when empty
/// or when `position_ms < entries[0].timestamp_from_ms`.
pub fn binary_search_ayah(
    entries: &[RawAyahTimestamp],
    position_ms: u64,
) -> Option<&RawAyahTimestamp> {
    let first = entries.first()?;
    if position_ms < first.timestamp_from_ms {
        return None;
    }
    let idx = entries.partition_point(|e| e.timestamp_from_ms <= position_ms);
    entries.get(idx.saturating_sub(1))
}

/// O(log n) binary search for the active word segment containing `position_ms`.
///
/// Expects `segments` sorted ascending by `timestamp_from_ms`. Returns `None` when empty,
/// before the first word's `timestamp_from_ms`, or after the matched word's `timestamp_to_ms`.
pub fn binary_search_word(
    segments: &[WordTimingSegment],
    position_ms: u64,
) -> Option<&WordTimingSegment> {
    let first = segments.first()?;
    if position_ms < first.timestamp_from_ms {
        return None;
    }
    let idx = segments.partition_point(|w| w.timestamp_from_ms <= position_ms);
    let candidate = segments.get(idx.saturating_sub(1))?;
    if candidate.timestamp_to_ms > candidate.timestamp_from_ms
        && position_ms >= candidate.timestamp_to_ms
    {
        return None;
    }
    Some(candidate)
}

/// True when `surah` opens with a displayed Basmala separate from verse 1:
/// surahs `2..=114` excluding At-Tawbah (`9`) and Al-Fatihah (`1`).
pub const fn surah_has_basmala_intro(surah: u16) -> bool {
    surah >= 2 && surah <= TOTAL_SURAHS && surah != 9
}

/// True while `position_ms` is in the intro before verse 1 (`isInBasmalaIntro`).
///
/// Skips leading `ayah_number == 0` pre-roll entries so sets with a pre-roll still
/// highlight the Basmala intro until verse 1's `timestamp_from_ms`.
pub fn is_in_basmala_intro(entries: &[RawAyahTimestamp], position_ms: u64, surah: u16) -> bool {
    if entries.is_empty() || !surah_has_basmala_intro(surah) {
        return false;
    }
    let Some(first_real) = entries.iter().find(|e| e.ayah_number != 0) else {
        return false;
    };
    position_ms < first_real.timestamp_from_ms
}

// ── Per-Surah & Set-Level Classification (`timestampNumbering.ts`) ───────────

/// Resolved numbering mode for one `(timing set, surah)`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum TimingNumberingMode {
    /// Timing entries are Hafs verse numbers (identity).
    #[default]
    Hafs,
    /// Timing entries are the reciter's rewayah verse numbers (translate via verse map).
    Riwayah,
    /// Numbering could not be established; verse tracking & seeking are disabled.
    Disabled,
}

/// Set-level classification voted over discriminating surahs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TimingSetClass {
    Hafs,
    Riwayah,
    Unknown,
}

/// Structural stats of one surah's timing entries (ignoring a leading ayah-0 pre-roll).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct TimingEntryStats {
    pub count: u16,
    pub contiguous: bool,
}

/// Computes entry count & contiguity matching `getTimingEntryStats`.
pub fn get_timing_entry_stats(entries: &[RawAyahTimestamp]) -> TimingEntryStats {
    let mut count: u16 = 0;
    let mut contiguous = true;
    for e in entries {
        if e.ayah_number == 0 && count == 0 {
            continue; // pre-roll (basmala)
        }
        count = count.saturating_add(1);
        if e.ayah_number != count {
            contiguous = false;
        }
    }
    TimingEntryStats {
        count,
        contiguous: contiguous && count > 0,
    }
}

/// True when entries (after optional leading ayah-0 pre-roll) run through `1..=verse_count`
/// in order with each verse appearing at least once (consecutive duplicates allowed, no skips
/// or step-backs). Used for Shu'bah's Kufi-identity exception.
pub fn runs_through_every_verse(entries: &[RawAyahTimestamp], verse_count: u16) -> bool {
    let mut started = false;
    let mut last: u16 = 0;
    for e in entries {
        if !started && e.ayah_number == 0 {
            continue;
        }
        started = true;
        if e.ayah_number != last && e.ayah_number != last.saturating_add(1) {
            return false;
        }
        last = e.ayah_number;
    }
    last == verse_count && verse_count > 0
}

/// True when `rewayah` numbers all 114 surahs identically to Hafs (Hafs, Shu'bah).
pub fn numbers_every_surah_like_hafs(
    rewayah: CanonicalRewayah,
    verse_map: &RewayahVerseMapService,
) -> bool {
    for s in 1..=TOTAL_SURAHS {
        if verse_map.is_identity_surah(rewayah, s) != Some(true) {
            return false;
        }
    }
    true
}

/// Input to [`decide_surah_numbering`].
#[derive(Debug, Clone, Copy)]
pub struct SurahNumberingInput<'a> {
    pub reciter_rewayah: Option<CanonicalRewayah>,
    pub surah: u16,
    pub entries: &'a [RawAyahTimestamp],
    pub set_class: Option<TimingSetClass>,
}

/// Decision returned by [`decide_surah_numbering`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SurahNumberingDecision {
    pub mode: TimingNumberingMode,
    pub needs_set_class: bool,
    pub reason: String,
}

/// Pure per-surah numbering decision matching `utils/timestampNumbering.ts::decideSurahNumbering`.
pub fn decide_surah_numbering(
    input: SurahNumberingInput<'_>,
    verse_map: &RewayahVerseMapService,
) -> SurahNumberingDecision {
    let decide =
        |mode: TimingNumberingMode, reason: String, needs_set_class: bool| SurahNumberingDecision {
            mode,
            needs_set_class,
            reason,
        };

    if input.reciter_rewayah == Some(CanonicalRewayah::Hafs) {
        return decide(
            TimingNumberingMode::Hafs,
            "Hafs recitation".to_owned(),
            false,
        );
    }

    let hafs_count = hafs_verse_count(input.surah);
    if hafs_count == 0 {
        return decide(
            TimingNumberingMode::Disabled,
            "invalid surah".to_owned(),
            false,
        );
    }

    let stats = get_timing_entry_stats(input.entries);
    if !stats.contiguous {
        if let Some(rw) = input.reciter_rewayah
            && verse_map.has_verse_map(rw)
            && numbers_every_surah_like_hafs(rw, verse_map)
            && runs_through_every_verse(input.entries, hafs_count)
        {
            return decide(
                TimingNumberingMode::Hafs,
                "every verse in order, a verse recited more than once in a row; the rewayah numbers every surah like Hafs".to_owned(),
                false,
            );
        }
        return decide(
            TimingNumberingMode::Disabled,
            "entries are not numbered 1..n".to_owned(),
            false,
        );
    }

    if let Some(rw) = input.reciter_rewayah
        && verse_map.has_verse_map(rw)
        && let Some(riwayah_count) = verse_map.verse_count(rw, input.surah)
    {
        if stats.count == hafs_count && stats.count != riwayah_count {
            if input.set_class == Some(TimingSetClass::Riwayah) {
                return decide(
                    TimingNumberingMode::Disabled,
                    "entry count matches the Hafs count but the set is rewayah-numbered".to_owned(),
                    false,
                );
            }
            return decide(
                TimingNumberingMode::Hafs,
                "entry count matches the Hafs count".to_owned(),
                false,
            );
        }

        if stats.count == riwayah_count && stats.count != hafs_count {
            if input.set_class == Some(TimingSetClass::Hafs) {
                return decide(
                    TimingNumberingMode::Disabled,
                    "entry count matches the rewayah count but the set is Hafs-numbered".to_owned(),
                    false,
                );
            }
            return decide(
                TimingNumberingMode::Riwayah,
                "entry count matches the rewayah count".to_owned(),
                false,
            );
        }

        if stats.count == hafs_count && stats.count == riwayah_count {
            if verse_map.is_identity_surah(rw, input.surah) == Some(true) {
                return decide(
                    TimingNumberingMode::Hafs,
                    "surah is numbered identically in both counts".to_owned(),
                    false,
                );
            }
            return match input.set_class {
                Some(TimingSetClass::Hafs) => decide(
                    TimingNumberingMode::Hafs,
                    "equal counts; set is Hafs-numbered".to_owned(),
                    false,
                ),
                Some(TimingSetClass::Riwayah) => decide(
                    TimingNumberingMode::Riwayah,
                    "equal counts; set is rewayah-numbered".to_owned(),
                    false,
                ),
                Some(TimingSetClass::Unknown) => decide(
                    TimingNumberingMode::Disabled,
                    "equal counts with different boundaries; set numbering unknown".to_owned(),
                    false,
                ),
                None => decide(
                    TimingNumberingMode::Disabled,
                    "equal counts with different boundaries; set numbering not resolved".to_owned(),
                    true,
                ),
            };
        }

        return decide(
            TimingNumberingMode::Disabled,
            format!(
                "entry count {} matches neither Hafs ({hafs_count}) nor the rewayah ({riwayah_count})",
                stats.count
            ),
            false,
        );
    }

    if let Some(rw) = input.reciter_rewayah
        && verse_map.expects_verse_map(rw)
    {
        return decide(
            TimingNumberingMode::Disabled,
            "verse map unavailable".to_owned(),
            false,
        );
    }

    if stats.count == hafs_count {
        return decide(
            TimingNumberingMode::Hafs,
            "unknown rewayah; entry count matches Hafs".to_owned(),
            false,
        );
    }

    decide(
        TimingNumberingMode::Disabled,
        "unknown rewayah numbering and the entry count differs from Hafs".to_owned(),
        false,
    )
}

/// Tally of per-surah observations collected during a set-level vote.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct TimingSetVotes {
    pub hafs: usize,
    pub riwayah: usize,
    pub neither: usize,
}

/// Classifies a timing set from discriminating surah votes (`classifyTimingSet`).
///
/// Returns `None` when `total < min_observations`; otherwise `Some(Hafs)` or `Some(Riwayah)`
/// when at least `SET_CLASS_THRESHOLD` (`95%`) agree, else `Some(Unknown)`.
pub fn classify_timing_set(
    votes: TimingSetVotes,
    min_observations: usize,
) -> Option<TimingSetClass> {
    let total = votes.hafs + votes.riwayah + votes.neither;
    if total < min_observations {
        return None;
    }
    let total_f = total as f64;
    if (votes.hafs as f64) / total_f >= SET_CLASS_THRESHOLD {
        Some(TimingSetClass::Hafs)
    } else if (votes.riwayah as f64) / total_f >= SET_CLASS_THRESHOLD {
        Some(TimingSetClass::Riwayah)
    } else {
        Some(TimingSetClass::Unknown)
    }
}

// ── Rewayah Verse Units & Per-Surah TimingNumbering ──────────────────────────

/// Inclusive range of timing-entry ayah numbers (`start..=end`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct EntryAyahRange {
    pub start: u16,
    pub end: u16,
}

/// Plain-data audio target for a verse unit in a shown rewayah (`AudioUnitTarget`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AudioUnitTarget {
    pub rewayah: CanonicalRewayah,
    pub surah: u16,
    pub ayah: u16,
    pub key: String,
    pub hafs_first_ayah: u16,
    pub hafs_last_ayah: u16,
}

impl AudioUnitTarget {
    pub fn new(
        rewayah: CanonicalRewayah,
        surah: u16,
        ayah: u16,
        hafs_first_ayah: u16,
        hafs_last_ayah: u16,
    ) -> Self {
        Self {
            rewayah,
            surah,
            ayah,
            key: format!("{surah}:{ayah}"),
            hafs_first_ayah,
            hafs_last_ayah,
        }
    }
}

/// Consecutive verse units `first..=last` of one rewayah, selected as a range.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AudioUnitRange {
    pub first: AudioUnitTarget,
    pub last: AudioUnitTarget,
}

/// Maps Hafs verse keys into `rewayah`'s own verse-unit keys, deduplicated in order.
pub fn hafs_keys_to_unit_keys(
    hafs_keys: &[String],
    rewayah: CanonicalRewayah,
    verse_map: &RewayahVerseMapService,
) -> Vec<String> {
    if rewayah == CanonicalRewayah::Hafs {
        return hafs_keys.to_vec();
    }
    if !verse_map.has_verse_map(rewayah) {
        return Vec::new();
    }
    let mut out = Vec::new();
    for hafs_key in hafs_keys {
        for key in verse_map.to_riwayah_keys(rewayah, hafs_key) {
            if !out.contains(&key) {
                out.push(key);
            }
        }
    }
    out
}

/// Result of resolving an audio playback position through a [`TimingNumbering`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrackedAyahMatch {
    pub surah: u16,
    pub entry_ayah: u16,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
    pub duration_ms: u64,
    pub reciter_verse_key: String,
    pub primary_hafs_ayah: u16,
    pub primary_hafs_key: String,
    pub hafs_keys: Vec<String>,
    pub unit_keys: Vec<String>,
    pub display_label: Option<String>,
}

#[derive(Debug, Clone)]
struct OrderedEntryCoverage {
    entry: RawAyahTimestamp,
    first_hafs_ayah: Option<u16>,
    last_hafs_ayah: Option<u16>,
}

/// Resolved per-surah translator between upstream timing entries and Hafs/Rewayah verse keys.
#[derive(Debug, Clone)]
pub struct TimingNumbering {
    surah: u16,
    mode: TimingNumberingMode,
    reciter_rewayah: Option<CanonicalRewayah>,
    reason: String,
    entries_sorted: Vec<RawAyahTimestamp>,
    by_ayah: HashMap<u16, RawAyahTimestamp>,
    ordered_coverage: Vec<OrderedEntryCoverage>,
    verse_map: RewayahVerseMapService,
}

impl TimingNumbering {
    /// Builds a [`TimingNumbering`] matching `utils/timestampNumbering.ts::createTimingNumbering`.
    pub fn create(
        surah: u16,
        mode: TimingNumberingMode,
        reciter_rewayah: Option<CanonicalRewayah>,
        reason: impl Into<String>,
        entries: &[RawAyahTimestamp],
        verse_map: &RewayahVerseMapService,
    ) -> Self {
        let mut by_ayah = HashMap::with_capacity(entries.len());
        for &e in entries {
            by_ayah.entry(e.ayah_number).or_insert(e);
        }

        let mut entries_sorted = entries.to_vec();
        entries_sorted.sort_by_key(|e| (e.timestamp_from_ms, e.ayah_number));

        let (effective_mode, effective_reason) = if mode == TimingNumberingMode::Disabled
            || (mode == TimingNumberingMode::Riwayah && reciter_rewayah.is_none())
        {
            let r = if mode == TimingNumberingMode::Disabled {
                reason.into()
            } else {
                "rewayah unknown".to_owned()
            };
            (TimingNumberingMode::Disabled, r)
        } else {
            (mode, reason.into())
        };

        let mut ordered_coverage = Vec::new();
        if effective_mode == TimingNumberingMode::Riwayah
            && let Some(rw) = reciter_rewayah
        {
            for &e in entries {
                if e.ayah_number < 1 {
                    continue;
                }
                let ayahs: Vec<u16> = verse_map
                    .to_hafs_keys(rw, &format!("{surah}:{}", e.ayah_number))
                    .iter()
                    .filter_map(|k| parse_unbounded_verse_key(k).map(|(_, a)| a))
                    .collect();
                ordered_coverage.push(OrderedEntryCoverage {
                    entry: e,
                    first_hafs_ayah: ayahs.first().copied(),
                    last_hafs_ayah: ayahs.last().copied(),
                });
            }
        }

        Self {
            surah,
            mode: effective_mode,
            reciter_rewayah,
            reason: effective_reason,
            entries_sorted,
            by_ayah,
            ordered_coverage,
            verse_map: verse_map.clone(),
        }
    }

    pub const fn surah(&self) -> u16 {
        self.surah
    }

    pub const fn mode(&self) -> TimingNumberingMode {
        self.mode
    }

    pub const fn reciter_rewayah(&self) -> Option<CanonicalRewayah> {
        self.reciter_rewayah
    }

    pub fn reason(&self) -> &str {
        &self.reason
    }

    pub fn entries(&self) -> &[RawAyahTimestamp] {
        &self.entries_sorted
    }

    /// Maximum real timing-entry ayah number present in this surah (`0` if empty).
    pub fn max_entry_ayah(&self) -> u16 {
        self.entries_sorted
            .iter()
            .map(|e| e.ayah_number)
            .max()
            .unwrap_or(0)
    }

    /// Looks up the timing entry for an upstream `entry_ayah` directly.
    pub fn entry_by_ayah(&self, entry_ayah: u16) -> Option<RawAyahTimestamp> {
        self.by_ayah.get(&entry_ayah).copied()
    }

    /// O(log n) lookup of the raw timing entry at `position_ms`.
    pub fn entry_at_position_ms(&self, position_ms: u64) -> Option<RawAyahTimestamp> {
        binary_search_ayah(&self.entries_sorted, position_ms).copied()
    }

    /// Last of the consecutive entries with the ayah number of the one at `position_ms`: a verse
    /// recited twice in a row has two entries with its number, and it ends with the second.
    pub(crate) fn verse_end_entry_at_position_ms(
        &self,
        position_ms: u64,
    ) -> Option<RawAyahTimestamp> {
        let ayah = self.entry_at_position_ms(position_ms)?.ayah_number;
        let idx = self
            .entries_sorted
            .partition_point(|e| e.timestamp_from_ms <= position_ms);
        self.entries_sorted[idx.saturating_sub(1)..]
            .iter()
            .take_while(|e| e.ayah_number == ayah)
            .last()
            .copied()
    }

    /// True while `position_ms` is in the surah's Basmala intro before verse 1.
    pub fn is_in_basmala_intro(&self, position_ms: u64) -> bool {
        is_in_basmala_intro(&self.entries_sorted, position_ms, self.surah)
    }

    /// Hafs verse keys recited by `entry_ayah`, in order. Empty when disabled/unknown.
    pub fn hafs_keys_for_entry(&self, entry_ayah: u16) -> Vec<String> {
        match self.mode {
            TimingNumberingMode::Disabled => Vec::new(),
            TimingNumberingMode::Hafs => vec![format!("{}:{entry_ayah}", self.surah)],
            TimingNumberingMode::Riwayah => match self.reciter_rewayah {
                Some(rw) => self
                    .verse_map
                    .to_hafs_keys(rw, &format!("{}:{entry_ayah}", self.surah)),
                None => Vec::new(),
            },
        }
    }

    /// Upstream timing-entry ayah numbers whose recitation contains `hafs_ayah`, in order.
    pub fn entry_ayahs_for_hafs_ayah(&self, hafs_ayah: u16) -> Vec<u16> {
        match self.mode {
            TimingNumberingMode::Disabled => Vec::new(),
            TimingNumberingMode::Hafs => {
                if self.by_ayah.contains_key(&hafs_ayah) {
                    vec![hafs_ayah]
                } else {
                    Vec::new()
                }
            }
            TimingNumberingMode::Riwayah => match self.reciter_rewayah {
                Some(rw) => self
                    .verse_map
                    .to_riwayah_keys(rw, &format!("{}:{hafs_ayah}", self.surah))
                    .iter()
                    .filter_map(|k| parse_unbounded_verse_key(k).map(|(_, a)| a))
                    .filter(|a| self.by_ayah.contains_key(a))
                    .collect(),
                None => Vec::new(),
            },
        }
    }

    /// Timing entry where playback of `hafs_ayah` starts.
    ///
    /// For rewayah-numbered sets where no entry contains `hafs_ayah` (e.g. Fatiha basmala `1:1`
    /// in Madani/Basri counts), resolves to the nearest real reciter verse (`next ?? previous`).
    pub fn start_entry_for_hafs_ayah(&self, hafs_ayah: u16) -> Option<RawAyahTimestamp> {
        match self.mode {
            TimingNumberingMode::Disabled => None,
            TimingNumberingMode::Hafs => self.by_ayah.get(&hafs_ayah).copied(),
            TimingNumberingMode::Riwayah => {
                let containing = self.entry_ayahs_for_hafs_ayah(hafs_ayah);
                if let Some(&first) = containing.first() {
                    return self.by_ayah.get(&first).copied();
                }
                self.next_entry_after_hafs(hafs_ayah)
                    .or_else(|| self.previous_entry_before_hafs(hafs_ayah))
            }
        }
    }

    /// Last timing-entry ayah of a range ending at `hafs_ayah`.
    ///
    /// Falls back to `previous ?? next` when no entry contains `hafs_ayah` (so a range ending
    /// at Fatiha basmala `1:1` still plays the reciter's verse 1 rather than ending before it starts).
    pub fn end_entry_ayah_for_hafs_ayah(&self, hafs_ayah: u16) -> Option<u16> {
        match self.mode {
            TimingNumberingMode::Disabled => None,
            TimingNumberingMode::Hafs => Some(hafs_ayah),
            TimingNumberingMode::Riwayah => {
                let containing = self.entry_ayahs_for_hafs_ayah(hafs_ayah);
                if let Some(&last) = containing.last() {
                    return Some(last);
                }
                self.previous_entry_before_hafs(hafs_ayah)
                    .or_else(|| self.next_entry_after_hafs(hafs_ayah))
                    .map(|e| e.ayah_number)
            }
        }
    }

    /// Inclusive entry-ayah range that plays all of `hafs_ayah` (spanning split entries when
    /// the rewayah splits a Hafs verse, e.g. Warsh `2:255` -> `253..=254`, Bazzi `112:3` -> `3..=4`).
    pub fn entry_range_for_hafs_ayah(&self, hafs_ayah: u16) -> Option<EntryAyahRange> {
        match self.mode {
            TimingNumberingMode::Disabled => None,
            TimingNumberingMode::Hafs => {
                self.by_ayah
                    .contains_key(&hafs_ayah)
                    .then_some(EntryAyahRange {
                        start: hafs_ayah,
                        end: hafs_ayah,
                    })
            }
            TimingNumberingMode::Riwayah => {
                let containing = self.entry_ayahs_for_hafs_ayah(hafs_ayah);
                if let (Some(&first), Some(&last)) = (containing.first(), containing.last()) {
                    return Some(EntryAyahRange {
                        start: first,
                        end: last,
                    });
                }
                let nearest = self
                    .next_entry_after_hafs(hafs_ayah)
                    .or_else(|| self.previous_entry_before_hafs(hafs_ayah))?;
                Some(EntryAyahRange {
                    start: nearest.ayah_number,
                    end: nearest.ayah_number,
                })
            }
        }
    }

    /// Inclusive `(start_entry, end_entry)` span verse repeat plays as one unit around `entry_ayah`.
    ///
    /// Entries that are the `displayed` mushaf's own verses repeat one by one. Otherwise a Hafs
    /// verse the reciter splits repeats whole (Warsh `2:255`), and an entry holding parts of
    /// several Hafs verses belongs to the first of them only: each entry must be in exactly one
    /// unit, or a repeat falls back into a unit whose passes are already played.
    ///
    /// `range_from` / `range_to` are the Hafs bounds of the selected range that lie in this surah.
    /// One selected Hafs verse repeats all entries holding its words (`mushafPlayerStore.ts`
    /// `verseLoopUnit`), and inside a longer range a unit never reaches beyond it.
    pub(crate) fn verse_repeat_span(
        &self,
        displayed: CanonicalRewayah,
        entry_ayah: u16,
        range_from: Option<u16>,
        range_to: Option<u16>,
    ) -> (u16, u16) {
        let single = (entry_ayah, entry_ayah);
        if self.mode != TimingNumberingMode::Riwayah || self.numbers_verses_of(displayed) {
            return single;
        }
        if let Some(from) = range_from
            && range_from == range_to
            && let Some(span) = self.entry_range_for_hafs_ayah(from)
            && (span.start..=span.end).contains(&entry_ayah)
        {
            return (span.start, span.end);
        }
        let first_hafs_ayah = |entry: u16| {
            self.hafs_keys_for_entry(entry)
                .first()
                .and_then(|key| parse_unbounded_verse_key(key))
                .map(|(_, ayah)| ayah)
        };
        let Some(hafs_ayah) = first_hafs_ayah(entry_ayah) else {
            return single;
        };
        let mut unit = self.entry_ayahs_for_hafs_ayah(hafs_ayah);
        unit.retain(|&entry| first_hafs_ayah(entry) == Some(hafs_ayah));
        let (Some(&start), Some(&end)) = (unit.first(), unit.last()) else {
            return single;
        };
        let range_start = range_from
            .and_then(|a| self.start_entry_for_hafs_ayah(a))
            .map_or(0, |e| e.ayah_number);
        let range_end = range_to
            .and_then(|a| self.end_entry_ayah_for_hafs_ayah(a))
            .unwrap_or(u16::MAX);
        if (range_start..=range_end).contains(&entry_ayah) {
            (start.max(range_start), end.min(range_end))
        } else {
            (start, end)
        }
    }

    // ── Rewayah Verse Unit Methods (Contract 4.2) ────────────────────────────

    /// [`Self::verse_repeat_span`] for a range given as verse units (`mushafPlayerStore.ts`
    /// `verseLoopUnit`): one selected unit repeats all of itself, and in a longer range each
    /// entry repeats alone.
    pub(crate) fn unit_repeat_span(&self, range: &AudioUnitRange, entry_ayah: u16) -> (u16, u16) {
        if (range.first.surah, range.first.ayah) == (range.last.surah, range.last.ayah)
            && let Some(span) = self.entry_range_for_unit(&range.first)
            && (span.start..=span.end).contains(&entry_ayah)
        {
            return (span.start, span.end);
        }
        (entry_ayah, entry_ayah)
    }

    /// True iff timing entries are exact 1:1 verses of `rewayah` (`mode == Riwayah` and same rewayah).
    pub fn numbers_verses_of(&self, rewayah: CanonicalRewayah) -> bool {
        self.mode == TimingNumberingMode::Riwayah && self.reciter_rewayah == Some(rewayah)
    }

    /// Entry where playback of `unit` starts.
    pub fn start_entry_for_unit(&self, unit: &AudioUnitTarget) -> Option<RawAyahTimestamp> {
        if self.mode == TimingNumberingMode::Disabled || unit.surah != self.surah {
            return None;
        }
        if self.numbers_verses_of(unit.rewayah)
            && let Some(&own) = self.by_ayah.get(&unit.ayah)
        {
            return Some(own);
        }
        self.start_entry_for_hafs_ayah(unit.hafs_first_ayah)
    }

    /// Last entry ayah of a range ending at `unit`.
    pub fn end_entry_ayah_for_unit(&self, unit: &AudioUnitTarget) -> Option<u16> {
        if self.mode == TimingNumberingMode::Disabled || unit.surah != self.surah {
            return None;
        }
        if self.numbers_verses_of(unit.rewayah)
            && let Some(own) = self.by_ayah.get(&unit.ayah)
        {
            return Some(own.ayah_number);
        }
        self.end_entry_ayah_for_hafs_ayah(unit.hafs_last_ayah)
    }

    /// Entry ayah range playing all of `unit` (used by single-verse Repeat).
    pub fn entry_range_for_unit(&self, unit: &AudioUnitTarget) -> Option<EntryAyahRange> {
        if self.mode == TimingNumberingMode::Disabled || unit.surah != self.surah {
            return None;
        }
        if self.numbers_verses_of(unit.rewayah)
            && let Some(own) = self.by_ayah.get(&unit.ayah)
        {
            return Some(EntryAyahRange {
                start: own.ayah_number,
                end: own.ayah_number,
            });
        }
        let start = self.start_entry_for_hafs_ayah(unit.hafs_first_ayah)?;
        let end = self.end_entry_ayah_for_hafs_ayah(unit.hafs_last_ayah);
        Some(EntryAyahRange {
            start: start.ayah_number,
            end: end.map_or(start.ayah_number, |e| e.max(start.ayah_number)),
        })
    }

    /// Follow-along unit keys in `rewayah`'s own numbering while `entry_ayah` plays.
    pub fn unit_keys_for_entry(&self, entry_ayah: u16, rewayah: CanonicalRewayah) -> Vec<String> {
        if self.mode == TimingNumberingMode::Disabled {
            return Vec::new();
        }
        if rewayah == CanonicalRewayah::Hafs {
            return self.hafs_keys_for_entry(entry_ayah);
        }
        if self.numbers_verses_of(rewayah) {
            let count = self.verse_map.verse_count(rewayah, self.surah).unwrap_or(0);
            return if entry_ayah >= 1 && entry_ayah <= count {
                vec![format!("{}:{entry_ayah}", self.surah)]
            } else {
                Vec::new()
            };
        }
        hafs_keys_to_unit_keys(
            &self.hafs_keys_for_entry(entry_ayah),
            rewayah,
            &self.verse_map,
        )
    }

    /// Full O(log n) position resolution combining binary search, Hafs/unit mapping, and
    /// display label formatting for `mushaf_rewayah`.
    pub fn track_position_ms(
        &self,
        position_ms: u64,
        mushaf_rewayah: CanonicalRewayah,
    ) -> Option<TrackedAyahMatch> {
        if self.mode == TimingNumberingMode::Disabled {
            return None;
        }
        let entry = self.entry_at_position_ms(position_ms)?;
        // Leading `ayah_number == 0` entries represent Basmala pre-roll, never a numbered verse.
        if entry.ayah_number == 0 {
            return None;
        }
        let reciter_verse_key = format!("{}:{}", self.surah, entry.ayah_number);
        let hafs_keys = self.hafs_keys_for_entry(entry.ayah_number);
        let primary_hafs_key = hafs_keys
            .first()
            .cloned()
            .unwrap_or_else(|| reciter_verse_key.clone());
        let primary_hafs_ayah = parse_unbounded_verse_key(&primary_hafs_key)
            .map(|(_, a)| a)
            .unwrap_or(entry.ayah_number);
        let unit_keys = self.unit_keys_for_entry(entry.ayah_number, mushaf_rewayah);
        let display_label = format_playback_verse_label(
            &hafs_keys,
            Some(&reciter_verse_key),
            Some(self.mode),
            self.reciter_rewayah,
            mushaf_rewayah,
            &self.verse_map,
        );

        Some(TrackedAyahMatch {
            surah: self.surah,
            entry_ayah: entry.ayah_number,
            timestamp_from_ms: entry.timestamp_from_ms,
            timestamp_to_ms: entry.timestamp_to_ms,
            duration_ms: entry.duration_ms,
            reciter_verse_key,
            primary_hafs_ayah,
            primary_hafs_key,
            hafs_keys,
            unit_keys,
            display_label,
        })
    }

    fn next_entry_after_hafs(&self, hafs_ayah: u16) -> Option<RawAyahTimestamp> {
        self.ordered_coverage
            .iter()
            .find(|o| o.first_hafs_ayah.is_some_and(|first| first > hafs_ayah))
            .map(|o| o.entry)
    }

    fn previous_entry_before_hafs(&self, hafs_ayah: u16) -> Option<RawAyahTimestamp> {
        let mut prev = None;
        for o in &self.ordered_coverage {
            if o.last_hafs_ayah.is_some_and(|last| last < hafs_ayah) {
                prev = Some(o.entry);
            }
        }
        prev
    }
}

// ── Labels & Selector Key IDs (`timestampNumbering.ts:701-834`) ──────────────

/// Value-comparable id of a verse-key list (`""` for empty, `"2:5"` for single, `"2:1|2:2"` for multiple).
pub fn verse_key_list_id(keys: &[String]) -> String {
    keys.join(&VERSE_KEY_LIST_SEPARATOR.to_string())
}

/// Inverse of [`verse_key_list_id`].
pub fn parse_verse_key_list_id(id: &str) -> Vec<String> {
    if id.is_empty() {
        Vec::new()
    } else {
        id.split(VERSE_KEY_LIST_SEPARATOR)
            .map(str::to_owned)
            .collect()
    }
}

/// Formats a slice of verse keys as a compact range (`["2:1","2:2"] -> "2:1-2"`,
/// `["2:286","3:1"] -> "2:286-3:1"`, `["2:5"] -> "2:5"`).
pub fn format_verse_key_range(keys: &[String]) -> Option<String> {
    let first = keys.first()?;
    let last = keys.last()?;
    if first == last {
        return Some(first.clone());
    }
    if let (Some((sa, _)), Some((sb, ab))) = (
        parse_unbounded_verse_key(first),
        parse_unbounded_verse_key(last),
    ) && sa == sb
    {
        return Some(format!("{first}-{ab}"));
    }
    Some(format!("{first}-{last}"))
}

/// Formats the verse label shown in the player bar & lock screen in the numbering of
/// `mushaf_rewayah` (`formatPlaybackVerseLabel` 1:1 parity).
///
/// Returns `None` when `hafs_keys` is empty OR when what is recited has no verse number in
/// `mushaf_rewayah` (e.g. Hafs `1:1` Fatiha basmala in a Warsh/Qalun/Duri/Susi mushaf).
pub fn format_playback_verse_label(
    hafs_keys: &[String],
    reciter_verse_key: Option<&str>,
    mode: Option<TimingNumberingMode>,
    reciter_rewayah: Option<CanonicalRewayah>,
    mushaf_rewayah: CanonicalRewayah,
    verse_map: &RewayahVerseMapService,
) -> Option<String> {
    if hafs_keys.is_empty() {
        return None;
    }
    if mode == Some(TimingNumberingMode::Riwayah)
        && let Some(rvk) = reciter_verse_key
        && reciter_rewayah == Some(mushaf_rewayah)
    {
        return Some(rvk.to_owned());
    }
    if mushaf_rewayah == CanonicalRewayah::Hafs || !verse_map.has_verse_map(mushaf_rewayah) {
        return format_verse_key_range(hafs_keys);
    }
    let mapped = hafs_keys_to_unit_keys(hafs_keys, mushaf_rewayah, verse_map);
    format_verse_key_range(&mapped)
}

// ── RewayahMemory (`timing-set-rewayah`) & TimingNumberingService ────────────

/// Persisted mapping of `rewayatId -> CanonicalRewayah` remembered across app launches
/// (`REWAYAH_MEMORY_STORAGE_ID = "timing-set-rewayah"`).
#[derive(Debug, Clone, Default)]
pub struct RewayahMemory {
    known: BTreeMap<String, CanonicalRewayah>,
}

impl RewayahMemory {
    pub fn new() -> Self {
        Self::default()
    }

    /// Loads remembered entries from a string map (e.g. MMKV or `UserDb` JSON), ignoring
    /// any invalid values not in the 20 canonical rewayah slugs.
    pub fn from_string_map(raw: &BTreeMap<String, String>) -> Self {
        let mut known = BTreeMap::new();
        for (k, v) in raw {
            if let Some(rw) = CanonicalRewayah::from_canonical_slug(v) {
                known.insert(k.clone(), rw);
            }
        }
        Self { known }
    }

    /// Exports remembered entries as canonical slug strings for persistence.
    pub fn to_string_map(&self) -> BTreeMap<String, String> {
        self.known
            .iter()
            .map(|(k, v)| (k.clone(), v.as_slug().to_owned()))
            .collect()
    }

    pub fn get(&self, rewayat_id: &str) -> Option<CanonicalRewayah> {
        self.known.get(rewayat_id).copied()
    }

    /// Updates memory for `rewayat_id`: `Some(rw)` remembers `rw`, `None` removes any stored entry.
    /// Returns `true` if the stored state actually changed (for dirty-write persistence).
    pub fn set(&mut self, rewayat_id: &str, rewayah: Option<CanonicalRewayah>) -> bool {
        let current = self.known.get(rewayat_id).copied();
        if current == rewayah {
            return false;
        }
        match rewayah {
            Some(rw) => {
                self.known.insert(rewayat_id.to_owned(), rw);
            }
            None => {
                self.known.remove(rewayat_id);
            }
        }
        true
    }

    pub fn clear(&mut self) {
        self.known.clear();
    }
}

/// Maximum number of resolved per-surah [`TimingNumbering`] tables retained in memory
/// inside [`TimingNumberingService`] for O(log n) zero-allocation 20 Hz Follow-Along ticks.
const SURAH_NUMBERING_CACHE_CAP: usize = 16;

/// Composite cache key uniquely identifying a resolved per-surah [`TimingNumbering`].
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct SurahNumberingCacheKey {
    pub rewayat_id: String,
    pub surah: u16,
    pub reciter_rewayah: Option<CanonicalRewayah>,
    pub set_class: Option<TimingSetClass>,
    pub data_version: u64,
}

/// Complete pure-Rust `TimingNumberingService` (`services/timestamps/TimingNumberingService.ts`).
#[derive(Debug, Clone)]
pub struct TimingNumberingService {
    verse_map: RewayahVerseMapService,
    set_class_cache: HashMap<(String, CanonicalRewayah), TimingSetClass>,
    retry_vote_at_ms: HashMap<(String, CanonicalRewayah), u64>,
    rewayah_memory: RewayahMemory,
    resolved_rewayah_cache: HashMap<String, (u64, Option<CanonicalRewayah>)>,
    numbering_cache: Vec<(SurahNumberingCacheKey, Arc<TimingNumbering>)>,
    generation: u64,
}

impl Default for TimingNumberingService {
    fn default() -> Self {
        Self::new()
    }
}

impl TimingNumberingService {
    pub fn new() -> Self {
        Self {
            verse_map: RewayahVerseMapService::new(),
            set_class_cache: HashMap::new(),
            retry_vote_at_ms: HashMap::new(),
            rewayah_memory: RewayahMemory::new(),
            resolved_rewayah_cache: HashMap::new(),
            numbering_cache: Vec::new(),
            generation: 0,
        }
    }

    pub fn with_verse_map(verse_map: RewayahVerseMapService) -> Self {
        Self {
            verse_map,
            ..Self::new()
        }
    }

    pub fn verse_map(&self) -> &RewayahVerseMapService {
        &self.verse_map
    }

    pub fn rewayah_memory(&self) -> &RewayahMemory {
        &self.rewayah_memory
    }

    pub fn rewayah_memory_mut(&mut self) -> &mut RewayahMemory {
        &mut self.rewayah_memory
    }

    /// Monotonic generation bumped by [`Self::reset`] so stale async votes record nothing.
    pub const fn generation(&self) -> u64 {
        self.generation
    }

    /// Looks up a previously built [`TimingNumbering`] in the bounded MRU cache, promoting
    /// hits to the front for O(1) active-surah access during 20 Hz playback ticks.
    pub fn get_cached_numbering(
        &mut self,
        key: &SurahNumberingCacheKey,
    ) -> Option<Arc<TimingNumbering>> {
        let pos = self.numbering_cache.iter().position(|(k, _)| k == key)?;
        if pos > 0 {
            let entry = self.numbering_cache.remove(pos);
            self.numbering_cache.insert(0, entry);
        }
        self.numbering_cache.first().map(|(_, v)| Arc::clone(v))
    }

    /// Inserts or replaces a resolved [`TimingNumbering`] in the bounded MRU cache.
    pub fn cache_numbering(
        &mut self,
        key: SurahNumberingCacheKey,
        numbering: Arc<TimingNumbering>,
    ) {
        if let Some(pos) = self.numbering_cache.iter().position(|(k, _)| k == &key) {
            self.numbering_cache.remove(pos);
        }
        self.numbering_cache.insert(0, (key, numbering));
        if self.numbering_cache.len() > SURAH_NUMBERING_CACHE_CAP {
            self.numbering_cache.truncate(SURAH_NUMBERING_CACHE_CAP);
        }
    }

    /// Evicts any cached [`TimingNumbering`] entries for `(rewayat_id, surah)`.
    pub fn invalidate_surah(&mut self, rewayat_id: &str, surah: u16) {
        self.numbering_cache
            .retain(|(k, _)| !(k.rewayat_id == rewayat_id && k.surah == surah));
    }

    /// Evicts any cached [`TimingNumbering`] entries for `rewayat_id`.
    pub fn invalidate_rewayat(&mut self, rewayat_id: &str) {
        self.numbering_cache
            .retain(|(k, _)| k.rewayat_id != rewayat_id);
    }

    /// Clears all cached [`TimingNumbering`] tables (e.g. on memory pressure or cache reload).
    pub fn clear_numbering_cache(&mut self) {
        self.numbering_cache.clear();
    }

    /// O(1) lookup of a cached catalog/memory-resolved rewayah for `rewayat_id` at `catalog_epoch`,
    /// avoiding `reciters` RwLock acquisition and catalog scans on 20 Hz Follow-Along ticks.
    pub fn get_cached_resolved_rewayah(
        &self,
        rewayat_id: &str,
        catalog_epoch: u64,
    ) -> Option<Option<CanonicalRewayah>> {
        let &(epoch, resolved) = self.resolved_rewayah_cache.get(rewayat_id)?;
        if epoch == catalog_epoch {
            Some(resolved)
        } else {
            None
        }
    }

    /// Caches the resolved canonical rewayah for `rewayat_id` at `catalog_epoch`.
    pub fn cache_resolved_rewayah(
        &mut self,
        rewayat_id: &str,
        catalog_epoch: u64,
        resolved: Option<CanonicalRewayah>,
    ) {
        self.resolved_rewayah_cache
            .insert(rewayat_id.to_owned(), (catalog_epoch, resolved));
    }

    /// Evicts any cached resolved rewayah entry for `rewayat_id`.
    pub fn invalidate_resolved_rewayah(&mut self, rewayat_id: &str) {
        self.resolved_rewayah_cache.remove(rewayat_id);
    }

    /// Resolves the canonical rewayah of a timing set (`TimingNumberingService.resolveReciterRewayah`):
    ///
    /// 1. When `catalog_name` is `Some(name)`: resolves via [`CanonicalRewayah::resolve_from_name`],
    ///    persists into [`RewayahMemory`] (removing if `None`), and returns it.
    /// 2. When `catalog_name` is `None` (not listed in catalog): returns `rewayah_memory.get(rewayat_id)`
    ///    ONLY when `catalog_loaded == true`; before catalog load returns `None` (never guesses).
    pub fn resolve_reciter_rewayah(
        &mut self,
        rewayat_id: &str,
        catalog_name: Option<&str>,
        catalog_loaded: bool,
    ) -> Option<CanonicalRewayah> {
        if let Some(name) = catalog_name {
            let resolved = CanonicalRewayah::resolve_from_name(name);
            self.rewayah_memory.set(rewayat_id, resolved);
            return resolved;
        }
        if catalog_loaded {
            self.rewayah_memory.get(rewayat_id)
        } else {
            None
        }
    }

    /// Selects up to [`SET_CLASS_SAMPLE_SIZE`] (5) smallest discriminating surahs for `rewayah`
    /// where `verse_count(rewayah, s) != hafs_verse_count(s)`, filtered by `has_surah(s)`.
    ///
    /// For Warsh/Qalun with full coverage, returns `[96, 99, 101, 106, 107]` (sorted by
    /// `(hafs_verse_count(s), s)` ascending — exact `TimingNumberingService.ts:402-410` parity).
    pub fn discriminating_sample_surahs<F>(
        &self,
        rewayah: CanonicalRewayah,
        mut has_surah: F,
    ) -> Vec<u16>
    where
        F: FnMut(u16) -> bool,
    {
        let mut candidates: Vec<u16> = Vec::new();
        for s in 1..=TOTAL_SURAHS {
            if let Some(r) = self.verse_map.verse_count(rewayah, s)
                && r != hafs_verse_count(s)
            {
                candidates.push(s);
            }
        }
        candidates.sort_by_key(|&s| (hafs_verse_count(s), s));

        let mut sample = Vec::with_capacity(SET_CLASS_SAMPLE_SIZE);
        for s in candidates {
            if sample.len() >= SET_CLASS_SAMPLE_SIZE {
                break;
            }
            if has_surah(s) {
                sample.push(s);
            }
        }
        sample
    }

    /// Returns a cached set-level verdict, or `Some(Unknown)` while a failed/timed-out vote
    /// is inside its `SET_CLASS_RETRY_AFTER_MS` cooldown window. Returns `None` when a vote is needed.
    pub fn known_set_class(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        now_ms: u64,
    ) -> Option<TimingSetClass> {
        let key = (rewayat_id.to_owned(), rewayah);
        if let Some(&verdict) = self.set_class_cache.get(&key) {
            return Some(verdict);
        }
        if let Some(&retry_at) = self.retry_vote_at_ms.get(&key) {
            if now_ms < retry_at {
                return Some(TimingSetClass::Unknown);
            }
            self.retry_vote_at_ms.remove(&key);
        }
        None
    }

    /// Resolves surah numbering synchronously without fetching additional surahs.
    ///
    /// Returns `None` ONLY when `decide_surah_numbering` requires a set-level vote that
    /// has neither a cached verdict nor an active retry cooldown.
    pub fn resolve_sync(
        &mut self,
        rewayat_id: &str,
        surah: u16,
        entries: &[RawAyahTimestamp],
        reciter_rewayah: Option<CanonicalRewayah>,
        now_ms: u64,
    ) -> Option<TimingNumbering> {
        let set_class = reciter_rewayah.and_then(|rw| self.known_set_class(rewayat_id, rw, now_ms));
        let decision = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah,
                surah,
                entries,
                set_class,
            },
            &self.verse_map,
        );
        if decision.needs_set_class {
            return None;
        }
        Some(TimingNumbering::create(
            surah,
            decision.mode,
            reciter_rewayah,
            decision.reason,
            entries,
            &self.verse_map,
        ))
    }

    /// Attempts a set-level vote strictly from locally available sample surahs WITHOUT
    /// stamping the 5-minute retry cooldown when fewer than [`SET_CLASS_MIN_OBSERVATIONS`]
    /// local surahs exist (so online callers can still fetch missing discriminating surahs
    /// from CDN and finalize the vote cleanly).
    pub fn try_local_set_class_with_loader<H, L>(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        has_surah: H,
        mut load_surah: L,
        now_ms: u64,
    ) -> Option<TimingSetClass>
    where
        H: FnMut(u16) -> bool,
        L: FnMut(&str, u16) -> Option<Vec<RawAyahTimestamp>>,
    {
        if let Some(known) = self.known_set_class(rewayat_id, rewayah, now_ms) {
            return Some(known);
        }
        let generation = self.generation;
        let sample = self.discriminating_sample_surahs(rewayah, has_surah);
        let mut results: Vec<(u16, Vec<RawAyahTimestamp>)> = Vec::with_capacity(sample.len());
        for s in sample {
            if let Some(entries) = load_surah(rewayat_id, s)
                && !entries.is_empty()
            {
                results.push((s, entries));
            }
        }
        let votes = self.tally_vote_samples(rewayah, &results);
        let verdict = classify_timing_set(votes, SET_CLASS_MIN_OBSERVATIONS)?;
        let key = (rewayat_id.to_owned(), rewayah);
        if generation == self.generation {
            self.retry_vote_at_ms.remove(&key);
            self.set_class_cache.insert(key, verdict);
            self.invalidate_rewayat(rewayat_id);
        }
        Some(verdict)
    }

    /// Returns discriminating sample surahs for `(rewayat_id, rewayah)` that are NOT yet
    /// present locally, consulting `catalog_has_surah` for partial reciters (`MAJOR-4`), or an
    /// empty vector if the set class is already known or inside an active retry cooldown.
    pub fn missing_discriminating_sample_surahs<C, H>(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        catalog_has_surah: C,
        mut has_local_surah: H,
        now_ms: u64,
    ) -> Vec<u16>
    where
        C: FnMut(u16) -> bool,
        H: FnMut(u16) -> bool,
    {
        if self.known_set_class(rewayat_id, rewayah, now_ms).is_some() {
            return Vec::new();
        }
        self.discriminating_sample_surahs(rewayah, catalog_has_surah)
            .into_iter()
            .filter(|&s| !has_local_surah(s))
            .collect()
    }

    /// Runs the set-level vote using a synchronous/local surah loader (e.g. local SQLite or
    /// fixture map) and caches the verdict (or retry cooldown on failure).
    pub fn get_set_class_with_loader<H, L>(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        has_surah: H,
        mut load_surah: L,
        now_ms: u64,
    ) -> TimingSetClass
    where
        H: FnMut(u16) -> bool,
        L: FnMut(&str, u16) -> Option<Vec<RawAyahTimestamp>>,
    {
        if let Some(known) = self.known_set_class(rewayat_id, rewayah, now_ms) {
            return known;
        }
        let generation = self.generation;
        let sample = self.discriminating_sample_surahs(rewayah, has_surah);
        let mut results: Vec<(u16, Vec<RawAyahTimestamp>)> = Vec::with_capacity(sample.len());
        for s in sample {
            if let Some(entries) = load_surah(rewayat_id, s)
                && !entries.is_empty()
            {
                results.push((s, entries));
            }
        }
        self.record_vote_samples(rewayat_id, rewayah, &results, generation, now_ms)
    }

    /// Finalizes an in-flight or background set-level vote using locally cached sample surahs.
    ///
    /// Unlike [`Self::get_set_class_with_loader`], this method short-circuits ONLY when
    /// `set_class_cache` already holds a conclusive session verdict — NEVER on an active
    /// `retry_vote_at_ms` cooldown (`MAJOR-1`, matching `origin/develop`
    /// `TimingNumberingService.ts:360-391, 430-439`):
    /// - When `timed_out` is `true`, stamps the 5-minute retry cooldown (`retry_vote_at_ms`)
    ///   without prematurely tallying incomplete downloads, so concurrent/subsequent loads see
    ///   `known_set_class == Some(TimingSetClass::Unknown)` and do not launch duplicate network
    ///   votes.
    /// - When the background downloads finish (`timed_out == false`), reads the newly cached
    ///   discriminating sample surahs and calls [`Self::record_vote_samples`]:
    ///   - If `>= SET_CLASS_MIN_OBSERVATIONS` agree, clears `retry_vote_at_ms`, caches the
    ///     conclusive verdict in `set_class_cache`, and invalidates cached per-surah numberings.
    ///   - If `< SET_CLASS_MIN_OBSERVATIONS` are available (e.g. offline/network failure),
    ///     stamps/retains `retry_vote_at_ms` so repeated failures remain throttled for 5 minutes.
    pub fn complete_vote_with_loader<H, L>(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        has_surah: H,
        mut load_surah: L,
        timed_out: bool,
        now_ms: u64,
    ) -> TimingSetClass
    where
        H: FnMut(u16) -> bool,
        L: FnMut(&str, u16) -> Option<Vec<RawAyahTimestamp>>,
    {
        let key = (rewayat_id.to_owned(), rewayah);
        if let Some(&verdict) = self.set_class_cache.get(&key) {
            return verdict;
        }
        let generation = self.generation;
        if timed_out {
            self.remember_failed_vote(key, generation, now_ms);
            return TimingSetClass::Unknown;
        }
        let sample = self.discriminating_sample_surahs(rewayah, has_surah);
        let mut results: Vec<(u16, Vec<RawAyahTimestamp>)> = Vec::with_capacity(sample.len());
        for s in sample {
            if let Some(entries) = load_surah(rewayat_id, s)
                && !entries.is_empty()
            {
                results.push((s, entries));
            }
        }
        self.record_vote_samples(rewayat_id, rewayah, &results, generation, now_ms)
    }

    fn tally_vote_samples(
        &self,
        rewayah: CanonicalRewayah,
        samples: &[(u16, Vec<RawAyahTimestamp>)],
    ) -> TimingSetVotes {
        let mut votes = TimingSetVotes::default();
        for (surah, entries) in samples {
            if entries.is_empty() {
                continue;
            }
            let stats = get_timing_entry_stats(entries);
            if stats.contiguous && stats.count == hafs_verse_count(*surah) {
                votes.hafs += 1;
            } else if stats.contiguous
                && self.verse_map.verse_count(rewayah, *surah) == Some(stats.count)
            {
                votes.riwayah += 1;
            } else {
                votes.neither += 1;
            }
        }
        votes
    }

    /// Evaluates sampled discriminating surahs, tallies votes, and records either a session
    /// verdict or a retry cooldown (ignoring stale votes started before [`Self::reset`]).
    pub fn record_vote_samples(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        samples: &[(u16, Vec<RawAyahTimestamp>)],
        generation: u64,
        now_ms: u64,
    ) -> TimingSetClass {
        let votes = self.tally_vote_samples(rewayah, samples);

        let key = (rewayat_id.to_owned(), rewayah);
        match classify_timing_set(votes, SET_CLASS_MIN_OBSERVATIONS) {
            None => {
                self.remember_failed_vote(key, generation, now_ms);
                TimingSetClass::Unknown
            }
            Some(verdict) => {
                if generation == self.generation {
                    self.retry_vote_at_ms.remove(&key);
                    self.set_class_cache.insert(key, verdict);
                    self.invalidate_rewayat(rewayat_id);
                }
                verdict
            }
        }
    }

    /// Records a timed-out vote so callers immediately get `Unknown` for `SET_CLASS_RETRY_AFTER_MS`
    /// while a background vote can still later record a conclusive verdict via [`Self::record_vote_samples`].
    pub fn record_vote_timeout(
        &mut self,
        rewayat_id: &str,
        rewayah: CanonicalRewayah,
        generation: u64,
        now_ms: u64,
    ) {
        self.remember_failed_vote((rewayat_id.to_owned(), rewayah), generation, now_ms);
    }

    /// Full resolution including the set-level vote when needed (`TimingNumberingService.resolve`).
    #[allow(clippy::too_many_arguments)]
    pub fn resolve_with_loader<H, L>(
        &mut self,
        rewayat_id: &str,
        surah: u16,
        entries: &[RawAyahTimestamp],
        reciter_rewayah: Option<CanonicalRewayah>,
        has_surah: H,
        load_surah: L,
        now_ms: u64,
    ) -> TimingNumbering
    where
        H: FnMut(u16) -> bool,
        L: FnMut(&str, u16) -> Option<Vec<RawAyahTimestamp>>,
    {
        if let Some(sync) = self.resolve_sync(rewayat_id, surah, entries, reciter_rewayah, now_ms) {
            return sync;
        }
        let set_class = match reciter_rewayah {
            Some(rw) => {
                self.get_set_class_with_loader(rewayat_id, rw, has_surah, load_surah, now_ms)
            }
            None => TimingSetClass::Unknown,
        };
        let decision = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah,
                surah,
                entries,
                set_class: Some(set_class),
            },
            &self.verse_map,
        );
        TimingNumbering::create(
            surah,
            decision.mode,
            reciter_rewayah,
            decision.reason,
            entries,
            &self.verse_map,
        )
    }

    /// Forgets all cached verdicts, retry windows, cached numberings, and remembered rewayat; bumps generation.
    pub fn reset(&mut self) {
        self.set_class_cache.clear();
        self.retry_vote_at_ms.clear();
        self.resolved_rewayah_cache.clear();
        self.numbering_cache.clear();
        self.generation = self.generation.wrapping_add(1);
        self.rewayah_memory.clear();
    }

    fn remember_failed_vote(
        &mut self,
        key: (String, CanonicalRewayah),
        generation: u64,
        now_ms: u64,
    ) {
        if generation != self.generation || self.set_class_cache.contains_key(&key) {
            return;
        }
        self.retry_vote_at_ms
            .insert(key, now_ms.saturating_add(SET_CLASS_RETRY_AFTER_MS));
    }
}
