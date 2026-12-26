//! Tajweed categories, rules and the colored span.

use serde::{Deserialize, Serialize};

/// High-level pedagogical category grouping Tajweed rules (for legend/filters).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TajweedCategory {
    Madd,
    Ghunnah,
    Qalqalah,
    Tafkhim,
    Silent,
    RewayahVariant,
}

/// Complete set of 26 Tajweed rules matching `Bayaan/constants/tajweedColors.ts`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TajweedRule {
    /// Necessary Prolongation (Madd Lazim, 6 harakat) — `#BF0100`.
    MaddNecessary,
    /// Obligatory Connected Prolongation (Madd Muttasil, 4–5 harakat) — `#FF3EAE`.
    MaddObligatoryMuttasil,
    /// Obligatory Separated Prolongation (Madd Munfasil, 4–5 harakat) — `#FF3EAE`.
    MaddObligatoryMunfasil,
    /// Permissible Prolongation (Madd 'Arid / Lin, 2/4/6 harakat) — `#F47215`.
    MaddPermissible,
    /// Normal Prolongation (Madd Tabi'i, 2 harakat) — `#C38A07`.
    MaddNormal,
    /// Custom Alef Maqsurah dagger-alef prolongation — `#C38A07`.
    CustomAlefMaksora,
    /// Nasalization on `نّ` / `مّ` — `#0CBF71`.
    Ghunnah,
    /// Assimilation with nasalization (`ي ن م و`) — `#0CBF71`.
    IdghamGhunnah,
    /// Labial assimilation (`م` + `م`) — `#0CBF71`.
    IdghamShafawi,
    /// Concealment of nun sakinah / tanween — `#0CBF71`.
    Ikhfa,
    /// Labial concealment (`م` + `ب`) — `#0CBF71`.
    IkhfaShafawi,
    /// Conversion of nun sakinah / tanween before `ب` — `#0CBF71`.
    Iqlab,
    /// Echoing / bouncing articulation (`ق ط ب ج د` with sukun) — `#57CFFF`.
    Qalqalah,
    /// Emphatic / heavy pronunciation (`خ ص ض غ ط ق ظ` and heavy `ر`) — `#0088C7`.
    Tafkhim,
    /// Assimilation of homorganic letters — `#0088C7`.
    IdghamMutajanisayn,
    /// Assimilation of close-articulation letters — `#0088C7`.
    IdghamMutaqaribayn,
    /// Assimilation without nasalization (`ل`, `ر`) — `#0088C7`.
    IdghamWithoutGhunnah,
    /// Silent / unpronounced letter (`۟` / `۠` / silent plural alef) — `#AAAAAA`.
    Silent,
    /// Connecting hamzah (`ٱ`) — `#AAAAAA`.
    HamzatWasl,
    /// Solar lam assimilated into following sun letter — `#AAAAAA`.
    LamShamsiyyah,
    /// Bazzi / Qunbul pronoun lengthening (Silah) — `#8A4FFF`.
    Silah,
    /// Minor cross-rewayah inflection variant — `#00A0A0`.
    MinorDiff,
    /// Warsh / Qalun Madd al-Badal / Madd al-Lin — `#0CBF71`.
    MaddWarsh,
    /// Warsh / Qalun Hamza tashil — `#29B6F6`.
    Tashil,
    /// Warsh Hamza ibdal — `#29B6F6`.
    Ibdal,
    /// Warsh Taghliz al-Lam — `#1A46D0`.
    Taghliz,
}

impl TajweedRule {
    /// Canonical 20 Hafs-only Tajweed rules (`origin/develop` `constants/tajweedColors.ts`).
    pub const HAFS_RULES: [Self; 20] = [
        Self::MaddNecessary,
        Self::MaddObligatoryMuttasil,
        Self::MaddObligatoryMunfasil,
        Self::MaddPermissible,
        Self::MaddNormal,
        Self::CustomAlefMaksora,
        Self::Ghunnah,
        Self::IdghamGhunnah,
        Self::IdghamShafawi,
        Self::Ikhfa,
        Self::IkhfaShafawi,
        Self::Iqlab,
        Self::Qalqalah,
        Self::Tafkhim,
        Self::IdghamMutajanisayn,
        Self::IdghamMutaqaribayn,
        Self::IdghamWithoutGhunnah,
        Self::Silent,
        Self::HamzatWasl,
        Self::LamShamsiyyah,
    ];

    /// Canonical 21 active rules in `origin/develop` (`20` Hafs-only Tajweed rules + `Silah` `#8A4FFF`).
    pub const CANONICAL_DEVELOP_RULES: [Self; 21] = [
        Self::MaddNecessary,
        Self::MaddObligatoryMuttasil,
        Self::MaddObligatoryMunfasil,
        Self::MaddPermissible,
        Self::MaddNormal,
        Self::CustomAlefMaksora,
        Self::Ghunnah,
        Self::IdghamGhunnah,
        Self::IdghamShafawi,
        Self::Ikhfa,
        Self::IkhfaShafawi,
        Self::Iqlab,
        Self::Qalqalah,
        Self::Tafkhim,
        Self::IdghamMutajanisayn,
        Self::IdghamMutaqaribayn,
        Self::IdghamWithoutGhunnah,
        Self::Silent,
        Self::HamzatWasl,
        Self::LamShamsiyyah,
        Self::Silah,
    ];

    /// True iff this rule is one of the 20 Hafs-only Tajweed rules.
    pub const fn is_hafs_tajweed(self) -> bool {
        !matches!(
            self,
            Self::Silah
                | Self::MinorDiff
                | Self::MaddWarsh
                | Self::Tashil
                | Self::Ibdal
                | Self::Taghliz
        )
    }

    /// True iff this rule is part of the canonical `origin/develop` 20 Tajweed + Silah set.
    pub const fn is_canonical_develop_rule(self) -> bool {
        self.is_hafs_tajweed() || matches!(self, Self::Silah)
    }

    /// All 26 Tajweed rules supported by Bayaan's palette (20 Hafs + Silah + 5 legacy aliases).
    pub const ALL: [Self; 26] = [
        Self::MaddNecessary,
        Self::MaddObligatoryMuttasil,
        Self::MaddObligatoryMunfasil,
        Self::MaddPermissible,
        Self::MaddNormal,
        Self::CustomAlefMaksora,
        Self::Ghunnah,
        Self::IdghamGhunnah,
        Self::IdghamShafawi,
        Self::Ikhfa,
        Self::IkhfaShafawi,
        Self::Iqlab,
        Self::Qalqalah,
        Self::Tafkhim,
        Self::IdghamMutajanisayn,
        Self::IdghamMutaqaribayn,
        Self::IdghamWithoutGhunnah,
        Self::Silent,
        Self::HamzatWasl,
        Self::LamShamsiyyah,
        Self::Silah,
        Self::MinorDiff,
        Self::MaddWarsh,
        Self::Tashil,
        Self::Ibdal,
        Self::Taghliz,
    ];

    /// Canonical QPC / `tajweedColors.ts` key name for this rule.
    pub const fn qpc_class(self) -> &'static str {
        match self {
            Self::MaddNecessary => "madda_necessary",
            Self::MaddObligatoryMuttasil => "madda_obligatory_mottasel",
            Self::MaddObligatoryMunfasil => "madda_obligatory_monfasel",
            Self::MaddPermissible => "madda_permissible",
            Self::MaddNormal => "madda_normal",
            Self::CustomAlefMaksora => "custom-alef-maksora",
            Self::Ghunnah => "ghunnah",
            Self::IdghamGhunnah => "idgham_ghunnah",
            Self::IdghamShafawi => "idgham_shafawi",
            Self::Ikhfa => "ikhafa",
            Self::IkhfaShafawi => "ikhafa_shafawi",
            Self::Iqlab => "iqlab",
            Self::Qalqalah => "qalaqah",
            Self::Tafkhim => "tafkhim",
            Self::IdghamMutajanisayn => "idgham_mutajanisayn",
            Self::IdghamMutaqaribayn => "idgham_mutaqaribayn",
            Self::IdghamWithoutGhunnah => "idgham_wo_ghunnah",
            Self::Silent => "slnt",
            Self::HamzatWasl => "ham_wasl",
            Self::LamShamsiyyah => "laam_shamsiyah",
            Self::Silah => "silah",
            Self::MinorDiff => "minor",
            Self::MaddWarsh => "madd",
            Self::Tashil => "tashil",
            Self::Ibdal => "ibdal",
            Self::Taghliz => "taghliz",
        }
    }

    /// Parses a QPC `<rule class=...>` or `tajweedColors.ts` rule name.
    pub fn from_qpc_class(name: &str) -> Option<Self> {
        match name.trim() {
            "madda_necessary" => Some(Self::MaddNecessary),
            "madda_obligatory_mottasel" => Some(Self::MaddObligatoryMuttasil),
            "madda_obligatory_monfasel" => Some(Self::MaddObligatoryMunfasil),
            "madda_permissible" => Some(Self::MaddPermissible),
            "madda_normal" => Some(Self::MaddNormal),
            "custom-alef-maksora" => Some(Self::CustomAlefMaksora),
            "ghunnah" => Some(Self::Ghunnah),
            "idgham_ghunnah" => Some(Self::IdghamGhunnah),
            "idgham_shafawi" => Some(Self::IdghamShafawi),
            "ikhafa" | "ikhfa" => Some(Self::Ikhfa),
            "ikhafa_shafawi" | "ikhfa_shafawi" => Some(Self::IkhfaShafawi),
            "iqlab" => Some(Self::Iqlab),
            "qalaqah" | "qalqalah" => Some(Self::Qalqalah),
            "tafkhim" => Some(Self::Tafkhim),
            "idgham_mutajanisayn" => Some(Self::IdghamMutajanisayn),
            "idgham_mutaqaribayn" => Some(Self::IdghamMutaqaribayn),
            "idgham_wo_ghunnah" => Some(Self::IdghamWithoutGhunnah),
            "slnt" | "silent" => Some(Self::Silent),
            "ham_wasl" => Some(Self::HamzatWasl),
            "laam_shamsiyah" => Some(Self::LamShamsiyyah),
            "silah" => Some(Self::Silah),
            "minor" => Some(Self::MinorDiff),
            "madd" => Some(Self::MaddWarsh),
            "tashil" => Some(Self::Tashil),
            "ibdal" => Some(Self::Ibdal),
            "taghliz" => Some(Self::Taghliz),
            _ => None,
        }
    }

    /// Exact production Bayaan hex color from `constants/tajweedColors.ts`.
    pub const fn default_color_hex(self) -> &'static str {
        match self {
            Self::MaddNecessary => "#BF0100",
            Self::MaddObligatoryMuttasil | Self::MaddObligatoryMunfasil => "#FF3EAE",
            Self::MaddPermissible => "#F47215",
            Self::MaddNormal | Self::CustomAlefMaksora => "#C38A07",
            Self::Ghunnah
            | Self::IdghamGhunnah
            | Self::IdghamShafawi
            | Self::Ikhfa
            | Self::IkhfaShafawi
            | Self::Iqlab
            | Self::MaddWarsh => "#0CBF71",
            Self::Qalqalah => "#57CFFF",
            Self::Tafkhim
            | Self::IdghamMutajanisayn
            | Self::IdghamMutaqaribayn
            | Self::IdghamWithoutGhunnah => "#0088C7",
            Self::Silent | Self::HamzatWasl | Self::LamShamsiyyah => "#AAAAAA",
            Self::Silah => "#8A4FFF",
            Self::MinorDiff => "#00A0A0",
            Self::Tashil | Self::Ibdal => "#29B6F6",
            Self::Taghliz => "#1A46D0",
        }
    }

    /// Exact production Bayaan color as packed `0xAARRGGBB` (`u32`) for Android Compose / CoreGraphics.
    pub const fn default_color_argb(self) -> u32 {
        match self {
            Self::MaddNecessary => 0xFFBF_0100,
            Self::MaddObligatoryMuttasil | Self::MaddObligatoryMunfasil => 0xFFFF_3EAE,
            Self::MaddPermissible => 0xFFF4_7215,
            Self::MaddNormal | Self::CustomAlefMaksora => 0xFFC3_8A07,
            Self::Ghunnah
            | Self::IdghamGhunnah
            | Self::IdghamShafawi
            | Self::Ikhfa
            | Self::IkhfaShafawi
            | Self::Iqlab
            | Self::MaddWarsh => 0xFF0C_BF71,
            Self::Qalqalah => 0xFF57_CFFF,
            Self::Tafkhim
            | Self::IdghamMutajanisayn
            | Self::IdghamMutaqaribayn
            | Self::IdghamWithoutGhunnah => 0xFF00_88C7,
            Self::Silent | Self::HamzatWasl | Self::LamShamsiyyah => 0xFFAA_AAAA,
            Self::Silah => 0xFF8A_4FFF,
            Self::MinorDiff => 0xFF00_A0A0,
            Self::Tashil | Self::Ibdal => 0xFF29_B6F6,
            Self::Taghliz => 0xFF1A_46D0,
        }
    }

    /// Pedagogical category for this rule.
    pub const fn category(self) -> TajweedCategory {
        match self {
            Self::MaddNecessary
            | Self::MaddObligatoryMuttasil
            | Self::MaddObligatoryMunfasil
            | Self::MaddPermissible
            | Self::MaddNormal
            | Self::CustomAlefMaksora => TajweedCategory::Madd,
            Self::Ghunnah
            | Self::IdghamGhunnah
            | Self::IdghamShafawi
            | Self::Ikhfa
            | Self::IkhfaShafawi
            | Self::Iqlab => TajweedCategory::Ghunnah,
            Self::Qalqalah => TajweedCategory::Qalqalah,
            Self::Tafkhim
            | Self::IdghamMutajanisayn
            | Self::IdghamMutaqaribayn
            | Self::IdghamWithoutGhunnah => TajweedCategory::Tafkhim,
            Self::Silent | Self::HamzatWasl | Self::LamShamsiyyah => TajweedCategory::Silent,
            Self::Silah
            | Self::MinorDiff
            | Self::MaddWarsh
            | Self::Tashil
            | Self::Ibdal
            | Self::Taghliz => TajweedCategory::RewayahVariant,
        }
    }
}

/// Contiguous colored Tajweed span over a UTF-8 Arabic string.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TajweedSpan {
    pub rule: TajweedRule,
    pub rule_key: String,
    pub color_hex: String,
    pub color_argb: u32,
    /// Inclusive UTF-8 byte offset in the analyzed string.
    pub start_byte: usize,
    /// Exclusive UTF-8 byte offset in the analyzed string.
    pub end_byte: usize,
    /// Inclusive Unicode scalar (`char`) index in the analyzed string.
    pub start_char: usize,
    /// Exclusive Unicode scalar (`char`) index in the analyzed string.
    pub end_char: usize,
}

// ---------------------------------------------------------------------------
// QPC Markup Parser & Digital Khatt Aligner
// ---------------------------------------------------------------------------
