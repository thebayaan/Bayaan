//! Canonical rewayah slugs, name resolution and a track's display rewayah.

use super::VerseMapFileId;
use bayaan_models::RewayahId;
use serde::{Deserialize, Serialize};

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
            // The labels the apps show (`content:rewayat.entries.*.displayName`) in Arabic.
            "شعبة" => Some(Self::Shubah),
            "حفص" => Some(Self::Hafs),
            "ورش" => Some(Self::Warsh),
            "قالون" => Some(Self::Qalun),
            "البزي" => Some(Self::AlBazzi),
            "قنبل" => Some(Self::Qunbul),
            "الدوري (أبو عمرو)" => Some(Self::AlDuriAbiAmr),
            "السوسي" => Some(Self::AlSusi),
            "ابن ذكوان" => Some(Self::IbnDhakwan),
            "هشام" => Some(Self::Hisham),
            "خلف (حمزة)" => Some(Self::KhalafAnHamzah),
            "خلاد" => Some(Self::Khallad),
            "الدوري (الكسائي)" => Some(Self::AlDuriAlKisai),
            "أبو الحارث" => Some(Self::AbuAlHarith),
            "ابن جماز" => Some(Self::IbnJammaz),
            "ابن وردان" => Some(Self::IbnWardan),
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
