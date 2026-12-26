//! Canonical 20 Hafs Tajweed rules + `silah` (21 total) and Rewayah diff color metadata.
//!
//! Strictly mirrors `origin/develop` (`constants/tajweedColors.ts`):
//! - 20 Hafs-only Tajweed rules (gated to [`RewayahId::Hafs`] — never applied to non-Hafs rewayat).
//! - 1 non-Hafs pronoun-lengthening rule (`silah`, `#8A4FFF`, `hafs_only: false`).
//! - Whole-word Rewayah difference background tint (`rgba(255, 107, 53, 0.3)` / `0x4DFF_6B35`).
//! - Explicitly excludes legacy removed diff categories (`tashil`, `madd`, `ibdal`, `taghliz`, `minor`).

use bayaan_models::{REWAYAH_DIFF_HIGHLIGHT_ARGB, REWAYAH_DIFF_HIGHLIGHT_HEX, RewayahId};
use serde::{Deserialize, Serialize};

/// Exact count of Hafs-only Tajweed rules in `constants/tajweedColors.ts`.
pub const HAFS_TAJWEED_RULE_COUNT: usize = 20;

/// Total count of rules in `TAJWEED_RULE_DEFINITIONS` (20 Hafs Tajweed + `silah`).
pub const TOTAL_TAJWEED_RULES: usize = 21;

/// CSS rgba tint applied to whole-word Rewayah content variants (`constants/tajweedColors.ts`).
pub const REWAYAH_DIFF_BACKGROUND_CSS: &str = "rgba(255, 107, 53, 0.3)";

/// Hex RGB tint applied to whole-word Rewayah content variants.
pub const REWAYAH_DIFF_BACKGROUND_HEX: &str = REWAYAH_DIFF_HIGHLIGHT_HEX;

/// Packed `0xAARRGGBB` tint for whole-word Rewayah content variants (`rgba(255, 107, 53, 0.3)`).
pub const REWAYAH_DIFF_BACKGROUND_ARGB: u32 = REWAYAH_DIFF_HIGHLIGHT_ARGB;

/// Color-family grouping of Tajweed / Rewayah highlight rules.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TajweedRuleGroup {
    /// Red (`#BF0100`) — Necessary Prolongation (Madd: 6).
    NecessaryProlongation,
    /// Pink (`#FF3EAE`) — Obligatory Prolongation (Madd: 4 or 5).
    ObligatoryProlongation,
    /// Orange (`#F47215`) — Permissible Prolongation (Madd: 2, 4, or 6).
    PermissibleProlongation,
    /// Gold/Yellow (`#C38A07`) — Normal Prolongation (Madd: 2).
    NormalProlongation,
    /// Green (`#0CBF71`) — Nasalization (Ghunnah).
    Ghunnah,
    /// Light Blue (`#57CFFF`) — Qalqalah (Echoing Sound).
    Qalqalah,
    /// Dark Blue (`#0088C7`) — Tafkhim & non-ghunnah Idgham.
    Tafkhim,
    /// Gray (`#AAAAAA`) — Silent / Unpronounced letters.
    Silent,
    /// Purple (`#8A4FFF`) — Silah (Bazzi / Qunbul pronoun lengthening).
    Silah,
}

/// Static metadata for a single Tajweed or Rewayah foreground highlight rule.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TajweedRuleMeta {
    /// Canonical rule key matching `constants/tajweedColors.ts` and Tajweed markup tags.
    pub key: &'static str,
    /// Canonical `#RRGGBB` foreground hex color.
    pub color_hex: &'static str,
    /// Packed `0xFFRRGGBB` ARGB color for native CoreText / Compose renderers.
    pub color_argb: u32,
    /// Logical color family group.
    pub group: TajweedRuleGroup,
    /// True for all 20 Hafs-only Tajweed rules; false for `silah` (non-Hafs rewayah highlight).
    pub hafs_only: bool,
    /// English rule display name.
    pub name_en: &'static str,
    /// Arabic rule display name.
    pub name_arabic: &'static str,
}

/// Complete canonical table of the 20 Hafs Tajweed rules followed by `silah` (21 entries).
///
/// Exact order and hex codes match `origin/develop` `constants/tajweedColors.ts`.
pub const TAJWEED_RULE_DEFINITIONS: [TajweedRuleMeta; TOTAL_TAJWEED_RULES] = [
    // 1. Red — Necessary Prolongation (Madd: 6)
    TajweedRuleMeta {
        key: "madda_necessary",
        color_hex: "#BF0100",
        color_argb: 0xFFBF_0100,
        group: TajweedRuleGroup::NecessaryProlongation,
        hafs_only: true,
        name_en: "Necessary Prolongation (Madd Lazim)",
        name_arabic: "مد لازم",
    },
    // 2–3. Pink — Obligatory Prolongation (Madd: 4 or 5)
    TajweedRuleMeta {
        key: "madda_obligatory_mottasel",
        color_hex: "#FF3EAE",
        color_argb: 0xFFFF_3EAE,
        group: TajweedRuleGroup::ObligatoryProlongation,
        hafs_only: true,
        name_en: "Connected Obligatory Prolongation (Madd Muttasil)",
        name_arabic: "مد واجب متصل",
    },
    TajweedRuleMeta {
        key: "madda_obligatory_monfasel",
        color_hex: "#FF3EAE",
        color_argb: 0xFFFF_3EAE,
        group: TajweedRuleGroup::ObligatoryProlongation,
        hafs_only: true,
        name_en: "Separated Obligatory Prolongation (Madd Munfasil)",
        name_arabic: "مد جائز منفصل",
    },
    // 4. Orange — Permissible Prolongation (Madd: 2, 4, or 6)
    TajweedRuleMeta {
        key: "madda_permissible",
        color_hex: "#F47215",
        color_argb: 0xFFF4_7215,
        group: TajweedRuleGroup::PermissibleProlongation,
        hafs_only: true,
        name_en: "Permissible Prolongation (Madd Ja'iz)",
        name_arabic: "مد جائز",
    },
    // 5–6. Gold/Yellow — Normal Prolongation (Madd: 2)
    TajweedRuleMeta {
        key: "madda_normal",
        color_hex: "#C38A07",
        color_argb: 0xFFC3_8A07,
        group: TajweedRuleGroup::NormalProlongation,
        hafs_only: true,
        name_en: "Normal Prolongation (Madd Tabi'i)",
        name_arabic: "مد طبيعي",
    },
    TajweedRuleMeta {
        key: "custom-alef-maksora",
        color_hex: "#C38A07",
        color_argb: 0xFFC3_8A07,
        group: TajweedRuleGroup::NormalProlongation,
        hafs_only: true,
        name_en: "Alif Maqsurah Prolongation",
        name_arabic: "ألف مقصورة",
    },
    // 7–12. Green — Nasalization (Ghunnah)
    TajweedRuleMeta {
        key: "ghunnah",
        color_hex: "#0CBF71",
        color_argb: 0xFF0C_BF71,
        group: TajweedRuleGroup::Ghunnah,
        hafs_only: true,
        name_en: "Ghunnah (Nasalization)",
        name_arabic: "غنة",
    },
    TajweedRuleMeta {
        key: "idgham_ghunnah",
        color_hex: "#0CBF71",
        color_argb: 0xFF0C_BF71,
        group: TajweedRuleGroup::Ghunnah,
        hafs_only: true,
        name_en: "Idgham with Ghunnah",
        name_arabic: "إدغام بغنة",
    },
    TajweedRuleMeta {
        key: "idgham_shafawi",
        color_hex: "#0CBF71",
        color_argb: 0xFF0C_BF71,
        group: TajweedRuleGroup::Ghunnah,
        hafs_only: true,
        name_en: "Labial Merging (Idgham Shafawi)",
        name_arabic: "إدغام شفوي",
    },
    TajweedRuleMeta {
        key: "ikhafa",
        color_hex: "#0CBF71",
        color_argb: 0xFF0C_BF71,
        group: TajweedRuleGroup::Ghunnah,
        hafs_only: true,
        name_en: "Ikhfa (Concealment)",
        name_arabic: "إخفاء",
    },
    TajweedRuleMeta {
        key: "ikhafa_shafawi",
        color_hex: "#0CBF71",
        color_argb: 0xFF0C_BF71,
        group: TajweedRuleGroup::Ghunnah,
        hafs_only: true,
        name_en: "Labial Concealment (Ikhfa Shafawi)",
        name_arabic: "إخفاء شفوي",
    },
    TajweedRuleMeta {
        key: "iqlab",
        color_hex: "#0CBF71",
        color_argb: 0xFF0C_BF71,
        group: TajweedRuleGroup::Ghunnah,
        hafs_only: true,
        name_en: "Iqlab (Conversion)",
        name_arabic: "إقلاب",
    },
    // 13. Light Blue — Qalqalah (Echoing Sound)
    TajweedRuleMeta {
        key: "qalaqah",
        color_hex: "#57CFFF",
        color_argb: 0xFF57_CFFF,
        group: TajweedRuleGroup::Qalqalah,
        hafs_only: true,
        name_en: "Qalqalah (Echoing Sound)",
        name_arabic: "قلقلة",
    },
    // 14–17. Dark Blue — Tafkhim & non-ghunnah Idgham
    TajweedRuleMeta {
        key: "tafkhim",
        color_hex: "#0088C7",
        color_argb: 0xFF00_88C7,
        group: TajweedRuleGroup::Tafkhim,
        hafs_only: true,
        name_en: "Tafkhim (Heavy Pronunciation)",
        name_arabic: "تفخيم",
    },
    TajweedRuleMeta {
        key: "idgham_mutajanisayn",
        color_hex: "#0088C7",
        color_argb: 0xFF00_88C7,
        group: TajweedRuleGroup::Tafkhim,
        hafs_only: true,
        name_en: "Idgham Mutajanisayn",
        name_arabic: "إدغام متجانسين",
    },
    TajweedRuleMeta {
        key: "idgham_mutaqaribayn",
        color_hex: "#0088C7",
        color_argb: 0xFF00_88C7,
        group: TajweedRuleGroup::Tafkhim,
        hafs_only: true,
        name_en: "Idgham Mutaqaribayn",
        name_arabic: "إدغام متقاربين",
    },
    TajweedRuleMeta {
        key: "idgham_wo_ghunnah",
        color_hex: "#0088C7",
        color_argb: 0xFF00_88C7,
        group: TajweedRuleGroup::Tafkhim,
        hafs_only: true,
        name_en: "Idgham without Ghunnah",
        name_arabic: "إدغام بلا غنة",
    },
    // 18–20. Gray — Silent (Unannounced Pronunciation)
    TajweedRuleMeta {
        key: "slnt",
        color_hex: "#AAAAAA",
        color_argb: 0xFFAA_AAAA,
        group: TajweedRuleGroup::Silent,
        hafs_only: true,
        name_en: "Silent Letter",
        name_arabic: "حرف صامت",
    },
    TajweedRuleMeta {
        key: "ham_wasl",
        color_hex: "#AAAAAA",
        color_argb: 0xFFAA_AAAA,
        group: TajweedRuleGroup::Silent,
        hafs_only: true,
        name_en: "Hamzat al-Wasl",
        name_arabic: "همزة الوصل",
    },
    TajweedRuleMeta {
        key: "laam_shamsiyah",
        color_hex: "#AAAAAA",
        color_argb: 0xFFAA_AAAA,
        group: TajweedRuleGroup::Silent,
        hafs_only: true,
        name_en: "Lam Shamsiyyah",
        name_arabic: "لام شمسية",
    },
    // 21. Purple — Silah (Bazzi / Qunbul pronoun lengthening; non-Hafs highlight channel)
    TajweedRuleMeta {
        key: "silah",
        color_hex: "#8A4FFF",
        color_argb: 0xFF8A_4FFF,
        group: TajweedRuleGroup::Silah,
        hafs_only: false,
        name_en: "Silah (Pronoun Lengthening)",
        name_arabic: "صلة",
    },
];

/// Returns all 21 canonical rules (20 Hafs Tajweed rules + `silah`).
pub const fn all_tajweed_rules() -> &'static [TajweedRuleMeta; TOTAL_TAJWEED_RULES] {
    &TAJWEED_RULE_DEFINITIONS
}

/// Returns strictly the 20 Hafs-only Tajweed rules (excluding `silah`).
pub fn hafs_tajweed_rules() -> &'static [TajweedRuleMeta] {
    &TAJWEED_RULE_DEFINITIONS[..HAFS_TAJWEED_RULE_COUNT]
}

/// Returns the non-Hafs `silah` rule metadata (`#8A4FFF`).
pub const fn silah_rule() -> &'static TajweedRuleMeta {
    &TAJWEED_RULE_DEFINITIONS[HAFS_TAJWEED_RULE_COUNT]
}

/// Looks up a rule by its canonical key (`constants/tajweedColors.ts`).
///
/// Legacy removed diff categories (`tashil`, `madd`, `ibdal`, `taghliz`, `minor`)
/// intentionally return `None` so they are never colored.
pub fn tajweed_rule_by_key(key: &str) -> Option<&'static TajweedRuleMeta> {
    TAJWEED_RULE_DEFINITIONS.iter().find(|r| r.key == key)
}

/// Looks up the canonical `#RRGGBB` foreground hex color for `key`.
pub fn tajweed_color_hex(key: &str) -> Option<&'static str> {
    tajweed_rule_by_key(key).map(|r| r.color_hex)
}

/// Looks up the packed `0xFFRRGGBB` ARGB foreground color for `key`.
pub fn tajweed_color_argb(key: &str) -> Option<u32> {
    tajweed_rule_by_key(key).map(|r| r.color_argb)
}

/// True iff Tajweed coloring is permitted for `rewayah`.
///
/// Matches `origin/develop`: Tajweed coloring is strictly Hafs-only.
pub const fn is_tajweed_allowed_for_rewayah(rewayah: RewayahId) -> bool {
    matches!(rewayah, RewayahId::Hafs)
}

/// True for Makki rewayat (`Bazzi`, `Qunbul`) whose diff overlays carry `silah` spans.
pub const fn is_silah_rewayah(rewayah: RewayahId) -> bool {
    matches!(rewayah, RewayahId::Bazzi | RewayahId::Qunbul)
}

/// Evaluates whether a given rule key should be rendered for `rewayah` given
/// the reader's `tajweed_enabled` and `rewayah_highlights_enabled` settings.
pub fn is_tajweed_rule_active(
    key: &str,
    rewayah: RewayahId,
    tajweed_enabled: bool,
    rewayah_highlights_enabled: bool,
) -> bool {
    let Some(rule) = tajweed_rule_by_key(key) else {
        return false;
    };
    if rule.hafs_only {
        tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah)
    } else {
        // `silah` belongs to the non-Hafs rewayah highlight channel.
        rewayah_highlights_enabled && rewayah != RewayahId::Hafs
    }
}
