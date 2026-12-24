//! Contract-C3 verse maps and `RewayahVerseMapService`.

use super::{CanonicalRewayah, VERSE_MAP_FORMAT};
use bayaan_models::{BayaanError, BayaanResult, SURAH_VERSE_COUNTS, TOTAL_SURAHS};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::sync::{Arc, OnceLock};

// Embedded verbatim contract-C3 verse maps from `origin/develop` (`data/mushaf/digitalkhatt/`).
// Note: `qaloon` shares Madani numbering with `warsh`, `qumbul` shares Makki numbering
// with `bazzi`, and `soosi` shares Basri numbering with `doori` (verified byte-for-byte
// identical across all `verseCounts`, `r2h`, and `h2r` tables).
const WARSH_VERSEMAP_JSON: &str = include_str!("../../data/warsh-versemap.json");
const BAZZI_VERSEMAP_JSON: &str = include_str!("../../data/bazzi-versemap.json");
const DOORI_VERSEMAP_JSON: &str = include_str!("../../data/doori-versemap.json");
const SHOUBA_VERSEMAP_JSON: &str = include_str!("../../data/shouba-versemap.json");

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
