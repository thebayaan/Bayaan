//! Exact Quranic Tajweed rule analyzer, QPC markup aligner, Bayaan color palette,
//! and Allah/Rabb name highlighting.
//!
//! Mirrors production Bayaan's `constants/tajweedColors.ts`,
//! `services/mushaf/TajweedAlignmentService.ts`, `utils/tajweedLoader.ts`, and
//! `services/mushaf/AllahNameHighlightService.ts`, while also providing a
//! zero-asset, pure-Rust algorithmic Tajweed analyzer so Tajweed coloring works
//! offline even when `QPC Hafs Tajweed 2.json` is not bundled.

use std::collections::HashMap;
use std::fs;
use std::path::Path;

use bayaan_models::{BayaanError, BayaanResult, MushafLine, MushafLineType, RewayahId, VerseKey};
use bayaan_quran::{
    dk_to_qpc_tajweed_positions, is_tajweed_allowed_for_rewayah, qul_to_dk_positions,
};
use serde::{Deserialize, Serialize};
use unicode_normalization::UnicodeNormalization;

/// Background tint applied to whole-word cross-rewayah diffs (`rgba(255, 107, 53, 0.3)`).
pub const REWAYAH_DIFF_BACKGROUND_CSS: &str = "rgba(255, 107, 53, 0.3)";

/// Packed `0xAARRGGBB` equivalent of [`REWAYAH_DIFF_BACKGROUND_CSS`].
pub const REWAYAH_DIFF_BACKGROUND_ARGB: u32 = 0x4DFF_6B35;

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

/// Customizable color palette for Tajweed spans (defaults to exact Bayaan hex values).
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct TajweedPalette {
    /// Optional per-rule hex overrides (`"#RRGGBB"`).
    pub overrides: HashMap<TajweedRule, String>,
}

impl TajweedPalette {
    /// Returns production Bayaan's exact light-theme Tajweed color palette.
    pub fn bayaan_default() -> Self {
        Self::default()
    }

    /// Returns production Bayaan's dark-theme Tajweed palette (`UI_DESIGN_SPEC.md` §1.4):
    /// adjusts each Tajweed rule's HSL color by `+30%` lightness and `+10%` saturation
    /// so markers stay vibrant and legible against dark/OLED backgrounds.
    pub fn bayaan_dark() -> Self {
        let mut overrides = HashMap::new();
        for rule in TajweedRule::ALL {
            let dark_argb = adjust_hsl_for_dark_mode(rule.default_color_argb(), 0.30, 0.10);
            overrides.insert(rule, format_argb_hex(dark_argb));
        }
        Self { overrides }
    }

    /// Returns the light or dark production Bayaan Tajweed palette.
    pub fn for_theme(is_dark_mode: bool) -> Self {
        if is_dark_mode {
            Self::bayaan_dark()
        } else {
            Self::bayaan_default()
        }
    }

    /// Resolves the hex color string (`"#RRGGBB"`) for `rule`.
    pub fn color_hex(&self, rule: TajweedRule) -> &str {
        self.overrides
            .get(&rule)
            .map(String::as_str)
            .unwrap_or_else(|| rule.default_color_hex())
    }

    /// Resolves the packed `0xAARRGGBB` color for `rule`.
    pub fn color_argb(&self, rule: TajweedRule) -> u32 {
        self.overrides
            .get(&rule)
            .and_then(|hex| parse_hex_argb(hex))
            .unwrap_or_else(|| rule.default_color_argb())
    }
}

/// Toggleable configuration controlling Tajweed analysis and coloring.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TajweedConfig {
    /// Master toggle: when `false`, all Tajweed analyzers return empty spans immediately.
    pub enabled: bool,
    /// Whether to apply heavy-letter Tafkhim (`خ ص ض غ ط ق ظ` and heavy `ر`), matching Bayaan.
    pub include_tafkhim: bool,
    /// Color palette (defaults to exact Bayaan `tajweedColors.ts` palette).
    pub palette: TajweedPalette,
    /// Optional list of rules explicitly muted by the user.
    pub disabled_rules: Vec<TajweedRule>,
}

impl Default for TajweedConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            include_tafkhim: true,
            palette: TajweedPalette::bayaan_default(),
            disabled_rules: Vec::new(),
        }
    }
}

impl TajweedConfig {
    /// Returns a disabled Tajweed config (zero spans emitted).
    pub fn disabled() -> Self {
        Self {
            enabled: false,
            ..Self::default()
        }
    }

    /// Returns an enabled Tajweed config calibrated for light or dark reading themes.
    pub fn for_theme(is_dark_mode: bool) -> Self {
        Self {
            palette: TajweedPalette::for_theme(is_dark_mode),
            ..Self::default()
        }
    }

    /// Returns true if `rule` should be emitted under this configuration.
    pub fn allows_rule(&self, rule: TajweedRule) -> bool {
        if !self.enabled {
            return false;
        }
        if rule == TajweedRule::Tafkhim && !self.include_tafkhim {
            return false;
        }
        !self.disabled_rules.contains(&rule)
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

/// One parsed segment from QPC `<rule class=...>` markup.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QpcTajweedSegment {
    pub text: String,
    pub rule: Option<TajweedRule>,
}

/// Pre-parsed QPC Tajweed word entry (matching `utils/tajweedLoader.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QpcTajweedWord {
    pub word_index: u32,
    pub location: String,
    pub position_in_verse: u16,
    pub segments: Vec<QpcTajweedSegment>,
}

#[derive(Debug, Deserialize)]
struct RawQpcTajweedWord {
    word_index: u32,
    location: String,
    text: String,
}

/// Parses QPC `<rule class=...>...</rule>` HTML-like markup into flat segments,
/// handling nested `<rule>` tags and extra attributes (e.g. `data-bs-...`).
pub fn parse_qpc_tajweed_markup(raw_word_text: &str) -> Vec<QpcTajweedSegment> {
    let mut segments = Vec::new();
    let mut rule_stack: Vec<Option<TajweedRule>> = Vec::new();
    let bytes = raw_word_text.as_bytes();
    let mut cursor = 0usize;

    while cursor < bytes.len() {
        let Some(rel_lt) = raw_word_text[cursor..].find('<') else {
            let tail = &raw_word_text[cursor..];
            if !tail.is_empty() {
                segments.push(QpcTajweedSegment {
                    text: tail.to_owned(),
                    rule: current_stack_rule(&rule_stack),
                });
            }
            break;
        };

        let tag_start = cursor + rel_lt;
        if tag_start > cursor {
            segments.push(QpcTajweedSegment {
                text: raw_word_text[cursor..tag_start].to_owned(),
                rule: current_stack_rule(&rule_stack),
            });
        }

        let Some(rel_gt) = raw_word_text[tag_start..].find('>') else {
            // Unclosed `<`, emit remaining literal text.
            segments.push(QpcTajweedSegment {
                text: raw_word_text[tag_start..].to_owned(),
                rule: current_stack_rule(&rule_stack),
            });
            break;
        };
        let tag_end = tag_start + rel_gt + 1;
        let tag_body = &raw_word_text[tag_start + 1..tag_end - 1];

        if tag_body.trim_start().starts_with("/rule") {
            let _ = rule_stack.pop();
        } else if let Some(after_rule) = tag_body.trim_start().strip_prefix("rule") {
            let parsed_rule = extract_rule_class(after_rule).and_then(TajweedRule::from_qpc_class);
            rule_stack.push(parsed_rule);
        }

        cursor = tag_end;
    }

    segments
}

fn current_stack_rule(stack: &[Option<TajweedRule>]) -> Option<TajweedRule> {
    stack.iter().rev().copied().flatten().next()
}

fn extract_rule_class(attrs: &str) -> Option<&str> {
    let idx = attrs.find("class=")?;
    let rest = &attrs[idx + "class=".len()..];
    if let Some(quoted) = rest.strip_prefix('"') {
        let end = quoted.find('"').unwrap_or(quoted.len());
        Some(&quoted[..end])
    } else if let Some(quoted) = rest.strip_prefix('\'') {
        let end = quoted.find('\'').unwrap_or(quoted.len());
        Some(&quoted[..end])
    } else {
        let end = rest
            .find(|c: char| c.is_whitespace() || c == '>' || c == '/')
            .unwrap_or(rest.len());
        Some(&rest[..end])
    }
}

/// Aligns QPC Tajweed segments onto Digital Khatt Unicode text (exact Rust port of
/// `Bayaan/services/mushaf/TajweedAlignmentService.ts`).
///
/// Handles all known Digital Khatt <-> QPC Unicode divergences:
/// - Sukun `U+0652 <-> U+06E1` and small high rounded zero `U+06DF <-> U+06E1`
/// - QPC-inserted Tatweel (`U+0640`) and ZWNJ (`U+200C`)
/// - DK-inserted Fatha (`U+064E`) before superscript alef (`U+0670`)
/// - Decomposed hamza (`ا + ٔ/ٕ` <-> `أ/إ`, `و + ٔ` <-> `ؤ`)
/// - Waqf mark exclusion (`U+06D6..=U+06DB`)
/// - Optional Tafkhim pass on heavy letters (`خ ص ض غ ط ق ظ` and non-kasra `ر`)
pub fn align_word_tajweed(
    dk_text: &str,
    segments: &[QpcTajweedSegment],
    config: &TajweedConfig,
) -> Vec<TajweedSpan> {
    if !config.enabled || dk_text.is_empty() {
        return Vec::new();
    }

    let dk_chars: Vec<char> = dk_text.chars().collect();
    let mut qpc_chars: Vec<(char, Option<TajweedRule>)> = Vec::new();
    for seg in segments {
        for ch in seg.text.chars() {
            qpc_chars.push((ch, seg.rule));
        }
    }

    let mut per_char: Vec<Option<TajweedRule>> = vec![None; dk_chars.len()];
    let mut di = 0usize;
    let mut qi = 0usize;

    while di < dk_chars.len() && qi < qpc_chars.len() {
        let dk_ch = dk_chars[di];
        let (qpc_ch, qpc_rule) = qpc_chars[qi];

        if is_waqf_mark(dk_ch) || (dk_ch.is_whitespace() && !qpc_ch.is_whitespace()) {
            di += 1;
            continue;
        }

        // WBW Uthmani text writes iqlab as tanween + small meem, QPC as short vowel + small meem.
        let iqlab_meem = match (dk_ch, qpc_ch) {
            ('\u{064B}', '\u{064E}') | ('\u{064C}', '\u{064F}') => Some('\u{06E2}'),
            ('\u{064D}', '\u{0650}') => Some('\u{06ED}'),
            _ => None,
        };
        let iqlab_tanween_equiv = iqlab_meem.is_some()
            && dk_chars.get(di + 1).copied() == iqlab_meem
            && qpc_chars.get(qi + 1).map(|&(c, _)| c) == iqlab_meem;

        if dk_ch == qpc_ch || is_dk_qpc_equiv(dk_ch, qpc_ch) || iqlab_tanween_equiv {
            per_char[di] = qpc_rule;
            di += 1;
            qi += 1;
            continue;
        }

        if matches!(qpc_ch, '\u{0640}' | '\u{200C}') || is_waqf_mark(qpc_ch) {
            qi += 1;
            continue;
        }

        // DK has extra fatha U+064E before superscript alef U+0670.
        if dk_ch == '\u{064E}' && dk_chars.get(di + 1) == Some(&'\u{0670}') {
            di += 1;
            continue;
        }

        // WBW Uthmani text encodes open tanween as `tanween + U+06ED/U+06E2` (absent in QPC)
        // and occasionally inserts tatweel `U+0640` (e.g. `ٱلْـَٔاخِرَةِ`) omitted in QPC.
        if matches!(dk_ch, '\u{06ED}' | '\u{06E2}') {
            if di > 0 {
                per_char[di] = per_char[di - 1];
            }
            di += 1;
            continue;
        }
        if dk_ch == '\u{0640}' {
            di += 1;
            continue;
        }

        // Decomposed hamza above/below/waw in DK vs precomposed in QPC.
        let decomposed_match = (dk_ch == '\u{0627}'
            && dk_chars.get(di + 1) == Some(&'\u{0654}')
            && qpc_ch == '\u{0623}')
            || (dk_ch == '\u{0627}'
                && dk_chars.get(di + 1) == Some(&'\u{0655}')
                && qpc_ch == '\u{0625}')
            || (dk_ch == '\u{0648}'
                && dk_chars.get(di + 1) == Some(&'\u{0654}')
                && qpc_ch == '\u{0624}');
        if decomposed_match {
            per_char[di] = qpc_rule;
            if di + 1 < per_char.len() {
                per_char[di + 1] = qpc_rule;
            }
            di += 2;
            qi += 1;
            continue;
        }

        // Unknown mismatch: advance both to stay synchronized.
        di += 1;
        qi += 1;
    }

    // Carry preceding tanween rule onto trailing WBW `U+06ED`/`U+06E2` marks omitted by QPC.
    while di < dk_chars.len() && matches!(dk_chars[di], '\u{06ED}' | '\u{06E2}') {
        if di > 0 {
            per_char[di] = per_char[di - 1];
        }
        di += 1;
    }

    if config.include_tafkhim {
        apply_tafkhim(&dk_chars, &mut per_char, true);
    }
    strip_waqf_and_markers(&dk_chars, &mut per_char);

    build_spans_from_char_rules(dk_text, &per_char, config)
}

// ---------------------------------------------------------------------------
// Pure-Rust Algorithmic Quranic Tajweed Analyzer (Zero-Asset)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone)]
struct BaseCluster {
    /// Index of the base letter in `chars`.
    base_idx: usize,
    /// Exclusive end index in `chars` including all combining tashkeel marks.
    end_idx: usize,
    base_char: char,
    /// 0-based word index within the text (incremented on spaces).
    word_idx: usize,
    has_shadda: bool,
    has_sukun: bool,
    has_fatha: bool,
    has_damma: bool,
    has_kasra: bool,
    has_tanween: bool,
    has_maddah: bool,
    has_superscript_alef: bool,
    has_rounded_zero: bool,
    has_small_meem: bool,
    has_hamza_mark: bool,
}

impl BaseCluster {
    fn has_short_vowel(&self) -> bool {
        self.has_fatha || self.has_damma || self.has_kasra || self.has_tanween
    }

    fn is_sakinah_candidate(&self) -> bool {
        !self.has_short_vowel() && !self.has_shadda && !self.has_rounded_zero
    }

    fn is_hamza_carrier(&self) -> bool {
        matches!(self.base_char, 'ء' | 'أ' | 'إ' | 'ؤ' | 'ئ') || self.has_hamza_mark
    }
}

/// Analyzes any Arabic Quranic text (single word, verse, or full Mushaf line)
/// using pure-Rust orthographic Tajweed rules and emits merged [`TajweedSpan`]s.
///
/// Honors `config.enabled == false` with an immediate O(1) empty return.
pub fn analyze_text_tajweed(text: &str, config: &TajweedConfig) -> Vec<TajweedSpan> {
    if !config.enabled || text.is_empty() {
        return Vec::new();
    }

    let chars: Vec<char> = text.chars().collect();
    let mut per_char: Vec<Option<TajweedRule>> = vec![None; chars.len()];
    let clusters = extract_base_clusters(&chars);

    let assign_cluster =
        |per_char: &mut [Option<TajweedRule>], cl: &BaseCluster, rule: TajweedRule| {
            for slot in &mut per_char[cl.base_idx..cl.end_idx] {
                if !is_waqf_mark(chars[cl.base_idx]) {
                    *slot = Some(rule);
                }
            }
        };

    // Pass 1: Silent / Hamzat Wasl / Lam Shamsiyyah
    for (ci, cl) in clusters.iter().enumerate() {
        if cl.base_char == 'ٱ' {
            assign_cluster(&mut per_char, cl, TajweedRule::HamzatWasl);
            continue;
        }

        // Lam Shamsiyyah: bare ل (no vowel/sukun/shadda) followed by sun letter with shadda in same word.
        if cl.base_char == 'ل'
            && !cl.has_short_vowel()
            && !cl.has_sukun
            && !cl.has_shadda
            && let Some(next) = clusters.get(ci + 1)
            && next.word_idx == cl.word_idx
            && next.has_shadda
            && is_sun_letter(next.base_char)
        {
            let preceded_by_def_article = ci
                .checked_sub(1)
                .and_then(|p| clusters.get(p))
                .is_some_and(|prev| {
                    prev.word_idx == cl.word_idx && matches!(prev.base_char, 'ٱ' | 'ا' | 'ل')
                });
            if preceded_by_def_article {
                assign_cluster(&mut per_char, cl, TajweedRule::LamShamsiyyah);
                continue;
            }
        }

        // Silent letter with small high rounded/upright zero (۟ / ۠), e.g., كَانُوا۟ / أُو۟لَٰٓئِكَ
        if cl.has_rounded_zero && matches!(cl.base_char, 'ا' | 'و' | 'ي' | 'ى') {
            assign_cluster(&mut per_char, cl, TajweedRule::Silent);
            continue;
        }
    }

    // Pass 2: Madd rules (Necessary, Obligatory Muttasil/Munfasil, Normal, Permissible)
    for (ci, cl) in clusters.iter().enumerate() {
        // Standalone small waw/yeh (ۥ / ۦ) -> MaddNormal
        if matches!(cl.base_char, '\u{06E5}' | '\u{06E6}') {
            assign_cluster(&mut per_char, cl, TajweedRule::MaddNormal);
            continue;
        }

        // Maddah (ٓ U+0653) distinguishes Necessary, Obligatory Muttasil, and Obligatory Munfasil.
        if cl.has_maddah {
            let next_real = find_next_pronounceable_cluster(&clusters, ci);
            let madd_rule = match next_real {
                Some(next) if next.word_idx == cl.word_idx && next.is_hamza_carrier() => {
                    TajweedRule::MaddObligatoryMuttasil
                }
                Some(next) if next.word_idx != cl.word_idx && next.is_hamza_carrier() => {
                    TajweedRule::MaddObligatoryMunfasil
                }
                Some(next)
                    if next.word_idx == cl.word_idx && (next.has_shadda || next.has_sukun) =>
                {
                    TajweedRule::MaddNecessary
                }
                _ => {
                    // Muqatta'at (الٓمٓ, قٓ, نٓ, صٓ, عٓسٓقٓ) or Madd Lazim harfi.
                    TajweedRule::MaddNecessary
                }
            };
            assign_cluster(&mut per_char, cl, madd_rule);
            continue;
        }

        // Superscript / dagger alef (ٰ U+0670) -> MaddNormal on the mark (and carrier if `ى`).
        if cl.has_superscript_alef {
            for idx in cl.base_idx..cl.end_idx {
                if chars[idx] == '\u{0670}' || (cl.base_char == 'ى' && idx == cl.base_idx) {
                    per_char[idx] = Some(TajweedRule::MaddNormal);
                }
            }
        }

        // Madd 'Arid lis-Sukun (Permissible 2/4/6) on a long vowel right before a verse-final letter.
        if matches!(cl.base_char, 'ا' | 'و' | 'ي' | 'ى')
            && !cl.has_short_vowel()
            && !cl.has_shadda
            && !cl.has_sukun
            && !cl.has_rounded_zero
            && is_before_verse_final_consonant(&clusters, &chars, ci)
        {
            assign_cluster(&mut per_char, cl, TajweedRule::MaddPermissible);
        }
    }

    // Pass 3: Qalqalah (`ق ط ب ج د` with sukun)
    for cl in &clusters {
        if is_qalqalah_letter(cl.base_char) && cl.has_sukun && !cl.has_shadda {
            assign_cluster(&mut per_char, cl, TajweedRule::Qalqalah);
        }
    }

    // Pass 4: Ghunnah (`نّ` and `مّ`)
    for cl in &clusters {
        if matches!(cl.base_char, 'ن' | 'م') && cl.has_shadda {
            assign_cluster(&mut per_char, cl, TajweedRule::Ghunnah);
        }
    }

    // Pass 5: Nun Sakinah / Tanween & Mim Sakinah rules (Iqlab, Idgham, Ikhfa)
    for (ci, cl) in clusters.iter().enumerate() {
        let is_nun_sakinah = cl.base_char == 'ن' && cl.is_sakinah_candidate();
        let is_tanween = cl.has_tanween;
        let is_iqlab_marked = cl.has_small_meem;

        if is_iqlab_marked {
            assign_cluster(&mut per_char, cl, TajweedRule::Iqlab);
            if let Some(next) = find_next_pronounceable_cluster(&clusters, ci)
                && next.base_char == 'ب'
            {
                assign_cluster(&mut per_char, next, TajweedRule::Iqlab);
            }
            continue;
        }

        if is_nun_sakinah || is_tanween {
            // Skip trailing silent alif / alif maqsurah carried by fathatan (e.g. هُدࣰى / نَفْسًا).
            let mut look_idx = ci;
            if is_tanween
                && let Some(after) = clusters.get(ci + 1)
                && after.word_idx == cl.word_idx
                && matches!(after.base_char, 'ا' | 'ى')
                && !after.has_short_vowel()
            {
                look_idx = ci + 1;
            }

            if let Some(next) = find_next_pronounceable_cluster(&clusters, look_idx) {
                let same_word = next.word_idx == cl.word_idx;
                let rule = if next.base_char == 'ب' {
                    Some(TajweedRule::Iqlab)
                } else if !same_word && is_idgham_ghunnah_letter(next.base_char) {
                    Some(TajweedRule::IdghamGhunnah)
                } else if !same_word && matches!(next.base_char, 'ل' | 'ر') {
                    Some(TajweedRule::IdghamWithoutGhunnah)
                } else if is_ikhfa_letter(next.base_char) && (!is_nun_sakinah || !cl.has_sukun) {
                    // In Digital Khatt / Uthmani script, Izhar nun carries sukun; Ikhfa nun is bare.
                    Some(TajweedRule::Ikhfa)
                } else if is_ikhfa_letter(next.base_char) && is_nun_sakinah && cl.has_sukun {
                    // Standard Arabic text (non-Uthmani) may write explicit sukun on nun before Ikhfa.
                    Some(TajweedRule::Ikhfa)
                } else {
                    None
                };

                if let Some(r) = rule {
                    assign_cluster(&mut per_char, cl, r);
                    if look_idx != ci
                        && let Some(carrier) = clusters.get(look_idx)
                    {
                        assign_cluster(&mut per_char, carrier, r);
                    }
                    // Color assimilated target letter across word boundary (matches QPC).
                    if matches!(
                        r,
                        TajweedRule::IdghamGhunnah | TajweedRule::IdghamWithoutGhunnah
                    ) && !same_word
                    {
                        assign_cluster(&mut per_char, next, r);
                    }
                }
            }
            continue;
        }

        // Mim Sakinah (`م` without vowel/shadda) -> Idgham Shafawi (`م`) or Ikhfa Shafawi (`ب`)
        if cl.base_char == 'م'
            && cl.is_sakinah_candidate()
            && let Some(next) = find_next_pronounceable_cluster(&clusters, ci)
        {
            if next.base_char == 'م' {
                assign_cluster(&mut per_char, cl, TajweedRule::IdghamShafawi);
                assign_cluster(&mut per_char, next, TajweedRule::IdghamShafawi);
            } else if next.base_char == 'ب' {
                assign_cluster(&mut per_char, cl, TajweedRule::IkhfaShafawi);
            }
        }
    }

    // Pass 6: Optional Tafkhim (preserves Qalqalah / higher-priority rules in algorithmic mode)
    if config.include_tafkhim {
        apply_tafkhim(&chars, &mut per_char, false);
    }

    // Safety net: strip any rule from waqf marks, ayah-end ornaments, rub', sajdah.
    strip_waqf_and_markers(&chars, &mut per_char);

    build_spans_from_char_rules(text, &per_char, config)
}

fn extract_base_clusters(chars: &[char]) -> Vec<BaseCluster> {
    let mut clusters = Vec::new();
    let mut word_idx = 0usize;
    let mut i = 0usize;

    while i < chars.len() {
        let ch = chars[i];
        if ch.is_whitespace() {
            word_idx += 1;
            i += 1;
            continue;
        }
        // Skip ayah-end ornaments, digits, waqf, rub', sajdah, tatweel.
        if is_non_letter_marker(ch) || is_tashkeel(ch) {
            i += 1;
            continue;
        }

        let start = i;
        i += 1;
        let mut has_shadda = false;
        let mut has_sukun = false;
        let mut has_fatha = false;
        let mut has_damma = false;
        let mut has_kasra = false;
        let mut has_tanween = false;
        let mut has_maddah = false;
        let mut has_superscript_alef = false;
        let mut has_rounded_zero = false;
        let mut has_small_meem = false;
        let mut has_hamza_mark = false;

        while i < chars.len() && is_tashkeel(chars[i]) {
            match chars[i] {
                '\u{0651}' => has_shadda = true,
                '\u{0652}' | '\u{06E1}' => has_sukun = true,
                '\u{064E}' => has_fatha = true,
                '\u{064F}' => has_damma = true,
                '\u{0650}' => has_kasra = true,
                '\u{064B}' | '\u{064C}' | '\u{064D}' | '\u{08F0}' | '\u{08F1}' | '\u{08F2}' => {
                    has_tanween = true
                }
                '\u{0653}' => has_maddah = true,
                '\u{0670}' => has_superscript_alef = true,
                '\u{06DF}' | '\u{06E0}' => has_rounded_zero = true,
                mark @ ('\u{06E2}' | '\u{06ED}') if !is_open_tanween_mark(chars[i - 1], mark) => {
                    has_small_meem = true
                }
                '\u{0654}' | '\u{0655}' => has_hamza_mark = true,
                _ => {}
            }
            i += 1;
        }

        clusters.push(BaseCluster {
            base_idx: start,
            end_idx: i,
            base_char: ch,
            word_idx,
            has_shadda,
            has_sukun,
            has_fatha,
            has_damma,
            has_kasra,
            has_tanween,
            has_maddah,
            has_superscript_alef,
            has_rounded_zero,
            has_small_meem,
            has_hamza_mark,
        });
    }

    clusters
}

fn find_next_pronounceable_cluster(
    clusters: &[BaseCluster],
    after_idx: usize,
) -> Option<&BaseCluster> {
    clusters[after_idx + 1..]
        .iter()
        .find(|cl| !cl.has_rounded_zero && cl.base_char != 'ٱ')
}

fn is_before_verse_final_consonant(clusters: &[BaseCluster], chars: &[char], ci: usize) -> bool {
    let Some(curr) = clusters.get(ci) else {
        return false;
    };
    let Some(next) = clusters.get(ci + 1) else {
        return false;
    };
    if next.word_idx != curr.word_idx {
        return false;
    }
    // `next` must be the last cluster of its word.
    let is_last_in_word = clusters
        .get(ci + 2)
        .is_none_or(|after| after.word_idx != next.word_idx);
    if !is_last_in_word {
        return false;
    }
    // Check if the word is followed by end-of-text or an ayah-end marker `۝` (`U+06DD`).
    let mut scan = next.end_idx;
    while scan < chars.len() && (chars[scan].is_whitespace() || is_waqf_mark(chars[scan])) {
        scan += 1;
    }
    scan >= chars.len() || chars[scan] == '\u{06DD}'
}

fn apply_tafkhim(chars: &[char], per_char: &mut [Option<TajweedRule>], override_existing: bool) {
    for i in 0..chars.len() {
        let ch = chars[i];
        if is_waqf_mark(ch) {
            per_char[i] = None;
            continue;
        }
        if !is_tafkhim_letter(ch) {
            continue;
        }
        let mut tashkeel_end = i + 1;
        while tashkeel_end < chars.len() && is_tashkeel(chars[tashkeel_end]) {
            tashkeel_end += 1;
        }
        // Ra with kasra / kasratan is light (tarqeeq), not heavy.
        if ch == 'ر'
            && chars[i + 1..tashkeel_end]
                .iter()
                .any(|&c| matches!(c, '\u{0650}' | '\u{064D}' | '\u{08F2}'))
        {
            continue;
        }
        if !override_existing && per_char[i].is_some() {
            continue;
        }
        per_char[i] = Some(TajweedRule::Tafkhim);
        for j in (i + 1)..tashkeel_end {
            if is_waqf_mark(chars[j]) {
                per_char[j] = None;
            } else if matches!(chars[j], '\u{06E2}' | '\u{06ED}')
                && !is_open_tanween_mark(chars[j - 1], chars[j])
            {
                // An iqlab meem keeps its aligned rule, as in `TajweedAlignmentService.ts`.
                continue;
            } else if override_existing || per_char[j].is_none() {
                per_char[j] = Some(TajweedRule::Tafkhim);
            }
        }
    }
}

fn strip_waqf_and_markers(chars: &[char], per_char: &mut [Option<TajweedRule>]) {
    let mut in_ayah_end = false;
    for (i, &ch) in chars.iter().enumerate() {
        if ch == '\u{06DD}' {
            in_ayah_end = true;
            per_char[i] = None;
        } else if in_ayah_end {
            if ('\u{0660}'..='\u{0669}').contains(&ch)
                || ('\u{06F0}'..='\u{06F9}').contains(&ch)
                || ch.is_ascii_digit()
            {
                per_char[i] = None;
            } else {
                in_ayah_end = false;
            }
        }
        if is_waqf_mark(ch) || matches!(ch, '\u{06DE}' | '\u{06E9}') {
            per_char[i] = None;
        }
    }
}

fn build_spans_from_char_rules(
    text: &str,
    per_char: &[Option<TajweedRule>],
    config: &TajweedConfig,
) -> Vec<TajweedSpan> {
    let char_byte_offsets: Vec<(usize, usize)> = text
        .char_indices()
        .map(|(b, ch)| (b, b + ch.len_utf8()))
        .collect();

    let mut spans: Vec<TajweedSpan> = Vec::new();
    for (char_idx, &maybe_rule) in per_char.iter().enumerate() {
        let Some(rule) = maybe_rule.filter(|&r| config.allows_rule(r)) else {
            continue;
        };
        let Some(&(start_b, end_b)) = char_byte_offsets.get(char_idx) else {
            continue;
        };
        if let Some(last) = spans.last_mut()
            && last.rule == rule
            && last.end_char == char_idx
        {
            last.end_char = char_idx + 1;
            last.end_byte = end_b;
            continue;
        }
        spans.push(TajweedSpan {
            rule,
            rule_key: rule.qpc_class().to_owned(),
            color_hex: config.palette.color_hex(rule).to_owned(),
            color_argb: config.palette.color_argb(rule),
            start_byte: start_b,
            end_byte: end_b,
            start_char: char_idx,
            end_char: char_idx + 1,
        });
    }
    spans
}

// ---------------------------------------------------------------------------
// High-Level TajweedEngine (QPC-aligned when loaded, pure-Rust algorithmic fallback)
// ---------------------------------------------------------------------------

/// Stateful Tajweed engine supporting both exact QPC JSON alignment (production
/// Bayaan Hafs parity) and zero-asset pure-Rust algorithmic fallback.
#[derive(Debug, Clone, Default)]
pub struct TajweedEngine {
    /// Verse-indexed QPC Tajweed words (`VerseKey -> Vec<QpcTajweedWord>`).
    qpc_by_verse: HashMap<VerseKey, Vec<QpcTajweedWord>>,
}

impl TajweedEngine {
    /// Creates an algorithmic-only engine (zero external assets required).
    pub fn new_algorithmic() -> Self {
        Self::default()
    }

    /// Parses a Bayaan `QPC Hafs Tajweed 2.json` payload into an indexed engine.
    pub fn from_qpc_json_str(json: &str) -> BayaanResult<Self> {
        let raw_map: HashMap<String, RawQpcTajweedWord> =
            serde_json::from_str(json).map_err(|err| BayaanError::SerializationError {
                message: format!("failed to parse QPC tajweed JSON: {err}"),
            })?;

        let mut qpc_by_verse: HashMap<VerseKey, Vec<QpcTajweedWord>> = HashMap::new();
        for raw in raw_map.into_values() {
            let mut parts = raw.location.split(':');
            let (Some(s_str), Some(a_str), Some(p_str)) =
                (parts.next(), parts.next(), parts.next())
            else {
                continue;
            };
            let (Ok(surah), Ok(ayah), Ok(pos)) = (
                s_str.parse::<u16>(),
                a_str.parse::<u16>(),
                p_str.parse::<u16>(),
            ) else {
                continue;
            };
            let Ok(verse_key) = VerseKey::new(surah, ayah) else {
                continue;
            };
            let segments = parse_qpc_tajweed_markup(&raw.text);
            qpc_by_verse
                .entry(verse_key)
                .or_default()
                .push(QpcTajweedWord {
                    word_index: raw.word_index,
                    location: raw.location,
                    position_in_verse: pos,
                    segments,
                });
        }

        for words in qpc_by_verse.values_mut() {
            words.sort_by_key(|w| w.word_index);
        }

        Ok(Self { qpc_by_verse })
    }

    /// Loads `QPC Hafs Tajweed 2.json` from disk.
    pub fn from_qpc_json_file(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let path_ref = path.as_ref();
        let text = fs::read_to_string(path_ref).map_err(|err| BayaanError::IoError {
            message: format!(
                "failed to read QPC tajweed file '{}': {err}",
                path_ref.display()
            ),
        })?;
        Self::from_qpc_json_str(&text)
    }

    /// Returns true if QPC Tajweed data has been loaded.
    pub fn has_qpc_data(&self) -> bool {
        !self.qpc_by_verse.is_empty()
    }

    /// Returns the number of verses loaded from QPC Tajweed JSON.
    pub fn loaded_verse_count(&self) -> usize {
        self.qpc_by_verse.len()
    }

    /// Analyzes a single word with optional verse coordinate context.
    ///
    /// Uses exact QPC alignment when QPC data is loaded for `(verse_key, dk_position)`,
    /// otherwise falls back seamlessly to [`analyze_text_tajweed`].
    pub fn analyze_word(
        &self,
        verse_key: VerseKey,
        dk_position: u16,
        word_text: &str,
        config: &TajweedConfig,
    ) -> Vec<TajweedSpan> {
        self.analyze_word_positions(verse_key, &[dk_position], word_text, config)
    }

    /// Analyzes a single word text spanning one or more 1-based Digital Khatt slots (for example,
    /// compound WBW words `بَعْدَ مَا` in `2:181`, `8:6`, and `13:37` mapped via
    /// [`bayaan_quran::qul_to_dk_positions`]).
    ///
    /// Uses exact QPC alignment when QPC data is loaded for `verse_key`, otherwise falls back
    /// seamlessly to [`analyze_text_tajweed`].
    pub fn analyze_word_positions(
        &self,
        verse_key: VerseKey,
        dk_positions: &[u16],
        word_text: &str,
        config: &TajweedConfig,
    ) -> Vec<TajweedSpan> {
        if !config.enabled || word_text.is_empty() {
            return Vec::new();
        }

        if let Some(verse_words) = self.qpc_by_verse.get(&verse_key) {
            let mut merged_segments = Vec::new();
            for &dk_position in dk_positions {
                for qpc_pos in dk_to_qpc_tajweed_positions(verse_key, dk_position) {
                    if let Some(tw) = verse_words.iter().find(|w| w.position_in_verse == qpc_pos) {
                        merged_segments.extend(tw.segments.iter().cloned());
                    }
                }
            }
            if !merged_segments.is_empty() {
                return align_word_tajweed(word_text, &merged_segments, config);
            }
        }

        analyze_text_tajweed(word_text, config)
    }

    /// Analyzes a single verse string using exact QPC word-position alignment when QPC data is
    /// loaded for `verse_key`, preserving exact byte and Unicode scalar (`char`) offsets across
    /// arbitrary whitespace and skipping standalone waqf / Rub el-Hizb / ayah-number marker
    /// tokens so they do not shift QPC word positions.
    ///
    /// Handles both 4-token (`سَلَٰمٌ عَلَىٰٓ إِلْ يَاسِينَ`) and unsplit 3-token
    /// (`سَلَٰمٌ عَلَىٰٓ إِلْيَاسِينَ`) forms of `37:130` via [`dk_to_qpc_tajweed_positions`],
    /// as well as spaced and unsplit forms of `2:181`, `8:6`, and `13:37`.
    ///
    /// Falls back to full-text [`analyze_text_tajweed`] when QPC data is unavailable for
    /// `verse_key`.
    pub fn analyze_verse_text(
        &self,
        verse_key: VerseKey,
        text: &str,
        config: &TajweedConfig,
    ) -> Vec<TajweedSpan> {
        if !config.enabled || text.is_empty() {
            return Vec::new();
        }
        let Some(verse_words) = self.qpc_by_verse.get(&verse_key) else {
            return analyze_text_tajweed(text, config);
        };

        let word_tokens: Vec<(usize, usize, &str)> = split_whitespace_with_offsets(text)
            .into_iter()
            .filter(|&(_, _, token)| !is_standalone_non_word_marker(token))
            .collect();
        let max_qpc_content_pos = verse_words
            .iter()
            .filter(|w| {
                !w.segments
                    .iter()
                    .all(|seg| is_standalone_non_word_marker(&seg.text))
            })
            .map(|w| w.position_in_verse)
            .max()
            .unwrap_or(0);
        // When whitespace-delimited tokens equal QPC's split word count (e.g. 4-token `37:130`
        // `سَلَٰمٌ عَلَىٰٓ إِلْ يَاسِينَ` or `2:181`/`8:6`/`13:37` with spaced `بَعْدَ مَا`), look
        // up each QPC word 1:1. When a single compound word arrives unsplit (one fewer token than
        // QPC's content count, e.g. 3-token `37:130` `سَلَٰمٌ عَلَىٰٓ إِلْيَاسِينَ`), map through
        // `qul_to_dk_positions` + `dk_to_qpc_tajweed_positions` so QPC segments stay aligned.
        let use_position_map = word_tokens.len() + 1 == usize::from(max_qpc_content_pos);

        let mut combined = Vec::new();
        for (idx, (token_start_byte, token_start_char, token)) in
            word_tokens.into_iter().enumerate()
        {
            let word_position = (idx as u16).saturating_add(1);
            let mut merged_segments = Vec::new();
            if use_position_map {
                for dk_pos in qul_to_dk_positions(verse_key, word_position) {
                    for qpc_pos in dk_to_qpc_tajweed_positions(verse_key, dk_pos) {
                        if let Some(tw) =
                            verse_words.iter().find(|w| w.position_in_verse == qpc_pos)
                        {
                            merged_segments.extend(tw.segments.iter().cloned());
                        }
                    }
                }
            } else if let Some(tw) = verse_words
                .iter()
                .find(|w| w.position_in_verse == word_position)
            {
                merged_segments.extend(tw.segments.iter().cloned());
            }
            let spans = if !merged_segments.is_empty() {
                align_word_tajweed(token, &merged_segments, config)
            } else {
                analyze_text_tajweed(token, config)
            };
            for mut sp in spans {
                sp.start_byte += token_start_byte;
                sp.end_byte += token_start_byte;
                sp.start_char += token_start_char;
                sp.end_char += token_start_char;
                combined.push(sp);
            }
        }
        combined
    }

    /// Computes Tajweed spans for a complete [`MushafLine`] strictly enforcing `origin/develop`'s
    /// **Hafs-only Tajweed gating** (`RewayahId::Hafs` required; returns empty for all non-Hafs rewayat).
    pub fn analyze_line_for_rewayah(
        &self,
        line: &MushafLine,
        rewayah: RewayahId,
        config: &TajweedConfig,
    ) -> Vec<TajweedSpan> {
        if !config.enabled || !is_tajweed_allowed_for_rewayah(rewayah) {
            return Vec::new();
        }
        self.analyze_line(line, config)
    }

    /// Computes Tajweed spans for a complete [`MushafLine`] (character/byte offsets
    /// match the space-joined line text from `shaper::shape_mushaf_line`).
    pub fn analyze_line(&self, line: &MushafLine, config: &TajweedConfig) -> Vec<TajweedSpan> {
        if !config.enabled {
            return Vec::new();
        }
        match line.line_type {
            // Only ayah lines carry word slots (`getLineWordSpans`), so a page's surah-opening
            // basmala stays in the text colour.
            MushafLineType::SurahName | MushafLineType::Basmallah => Vec::new(),
            MushafLineType::Ayah => {
                if self.has_qpc_data() {
                    let mut out = Vec::new();
                    let mut byte_off = 0usize;
                    let mut char_off = 0usize;
                    for word in &line.words {
                        if !word.is_ayah_end {
                            let spans = self.analyze_word(
                                word.verse_key,
                                word.position,
                                &word.text,
                                config,
                            );
                            for mut sp in spans {
                                sp.start_byte += byte_off;
                                sp.end_byte += byte_off;
                                sp.start_char += char_off;
                                sp.end_char += char_off;
                                out.push(sp);
                            }
                        }
                        byte_off += word.text.len() + 1;
                        char_off += word.text.chars().count() + 1;
                    }
                    out
                } else {
                    let mut line_text = String::new();
                    for (idx, word) in line.words.iter().enumerate() {
                        if idx > 0 {
                            line_text.push(' ');
                        }
                        line_text.push_str(&word.text);
                    }
                    analyze_text_tajweed(&line_text, config)
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Allah & Rabb Name Highlighting (exact port of AllahNameHighlightService.ts)
// ---------------------------------------------------------------------------

/// Selectable accent preset for Allah/Rabb name highlighting (`constants/mushafAllahHighlight.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AllahNameColor {
    Gold,
    Emerald,
    Blue,
    Rose,
}

/// Exact light & dark theme hex values for an [`AllahNameColor`] preset.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AllahNameHighlightOption {
    pub id: AllahNameColor,
    pub label: &'static str,
    pub light_hex: &'static str,
    pub dark_hex: &'static str,
    pub light_argb: u32,
    pub dark_argb: u32,
}

/// Production Bayaan Allah-name highlight presets (`mushafAllahHighlight.ts`).
pub const ALLAH_NAME_HIGHLIGHT_OPTIONS: [AllahNameHighlightOption; 4] = [
    AllahNameHighlightOption {
        id: AllahNameColor::Gold,
        label: "Gold",
        light_hex: "#A86A00",
        dark_hex: "#F6C453",
        light_argb: 0xFFA8_6A00,
        dark_argb: 0xFFF6_C453,
    },
    AllahNameHighlightOption {
        id: AllahNameColor::Emerald,
        label: "Emerald",
        light_hex: "#1F7A52",
        dark_hex: "#68D391",
        light_argb: 0xFF1F_7A52,
        dark_argb: 0xFF68_D391,
    },
    AllahNameHighlightOption {
        id: AllahNameColor::Blue,
        label: "Blue",
        light_hex: "#2B6CB0",
        dark_hex: "#63B3ED",
        light_argb: 0xFF2B_6CB0,
        dark_argb: 0xFF63_B3ED,
    },
    AllahNameHighlightOption {
        id: AllahNameColor::Rose,
        label: "Rose",
        light_hex: "#C05669",
        dark_hex: "#FC8181",
        light_argb: 0xFFC0_5669,
        dark_argb: 0xFFFC_8181,
    },
];

/// Returns the exact hex color for an [`AllahNameColor`] in light or dark mode.
pub const fn allah_name_color_hex(color: AllahNameColor, is_dark_mode: bool) -> &'static str {
    let idx = match color {
        AllahNameColor::Gold => 0,
        AllahNameColor::Emerald => 1,
        AllahNameColor::Blue => 2,
        AllahNameColor::Rose => 3,
    };
    if is_dark_mode {
        ALLAH_NAME_HIGHLIGHT_OPTIONS[idx].dark_hex
    } else {
        ALLAH_NAME_HIGHLIGHT_OPTIONS[idx].light_hex
    }
}

/// Highlight span identifying an occurrence of Allah (`الله`/`اللهم`/`لله`) or Rabb (`رب*`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AllahNameSpan {
    pub start_byte: usize,
    pub end_byte: usize,
    pub start_char: usize,
    pub end_char: usize,
    pub matched_text: String,
}

const ALLAH_MATCHES: [&str; 4] = ["اللهم", "للهم", "الله", "لله"];
const RABB_FORMS: [&str; 12] = [
    "رب",
    "ربي",
    "ربك",
    "ربكم",
    "ربكما",
    "ربكن",
    "ربنا",
    "ربه",
    "ربها",
    "ربهما",
    "ربهم",
    "ربهن",
];
const RABB_PREFIXES: [&str; 5] = ["", "و", "ف", "ب", "ل"];

/// Returns true if `word` contains an Allah or Rabb title form.
pub fn word_contains_allah_name(word: &str) -> bool {
    let (norm, _) = normalize_for_allah(word);
    if ALLAH_MATCHES.iter().any(|form| norm.contains(form)) {
        return true;
    }
    RABB_FORMS.iter().any(|form| {
        RABB_PREFIXES.iter().any(|prefix| {
            norm.len() == prefix.len() + form.len()
                && norm.starts_with(prefix)
                && norm.ends_with(form)
        })
    })
}

/// Finds all Allah / Rabb highlight spans within `text` (handles multi-word lines and verses).
pub fn find_allah_name_spans(text: &str) -> Vec<AllahNameSpan> {
    if text.is_empty() {
        return Vec::new();
    }
    let mut out = Vec::new();
    let mut byte_offset = 0usize;
    let mut char_offset = 0usize;

    for word in text.split(' ') {
        if !word.is_empty() {
            let word_spans = find_allah_name_spans_in_word(word);
            for mut sp in word_spans {
                sp.start_byte += byte_offset;
                sp.end_byte += byte_offset;
                sp.start_char += char_offset;
                sp.end_char += char_offset;
                out.push(sp);
            }
        }
        byte_offset += word.len() + 1;
        char_offset += word.chars().count() + 1;
    }
    out
}

fn find_allah_name_spans_in_word(word: &str) -> Vec<AllahNameSpan> {
    let (normalized, norm_to_orig_char) = normalize_for_allah(word);
    if normalized.is_empty() {
        return Vec::new();
    }
    let orig_chars: Vec<(usize, char)> = word.char_indices().collect();
    let norm_chars: Vec<char> = normalized.chars().collect();
    let mut ranges: Vec<(usize, usize)> = Vec::new();

    // 1. Allah forms (`اللهم`, `للهم`, `الله`, `لله`)
    let mut search_idx = 0usize;
    while search_idx < norm_chars.len() {
        let mut found: Option<(usize, &str, usize)> = None;
        for i in search_idx..norm_chars.len() {
            let slice_str: String = norm_chars[i..].iter().collect();
            if let Some(&form) = ALLAH_MATCHES.iter().find(|&&f| slice_str.starts_with(f)) {
                found = Some((i, form, form.chars().count()));
                break;
            }
        }
        let Some((match_idx, form, form_len)) = found else {
            break;
        };
        let dropped_alif = matches!(form, "للهم" | "لله");
        let norm_start = match_idx + usize::from(dropped_alif);
        let norm_end = match_idx + form_len - 1;
        if let (Some(&orig_start), Some(&orig_end_base)) = (
            norm_to_orig_char.get(norm_start),
            norm_to_orig_char.get(norm_end),
        ) {
            let orig_end = extend_over_marks(&orig_chars, orig_end_base);
            ranges.push((orig_start, orig_end));
        }
        search_idx = match_idx + form_len;
    }

    // 2. Rabb forms (`رب`, `ربك`, `ربنا`, ... with optional `و/ف/ب/ل` prefix)
    'rabb: for form in RABB_FORMS {
        for prefix in RABB_PREFIXES {
            let candidate = format!("{prefix}{form}");
            if normalized == candidate {
                let prefix_chars = prefix.chars().count();
                let cand_chars = candidate.chars().count();
                if let (Some(&orig_start), Some(&orig_end_base)) = (
                    norm_to_orig_char.get(prefix_chars),
                    norm_to_orig_char.get(cand_chars - 1),
                ) {
                    let orig_end = extend_over_marks(&orig_chars, orig_end_base);
                    ranges.push((orig_start, orig_end));
                }
                break 'rabb;
            }
        }
    }

    ranges
        .into_iter()
        .filter_map(|(start_c, end_c)| {
            let &(start_b, _) = orig_chars.get(start_c)?;
            let &(end_b_start, end_ch) = orig_chars.get(end_c)?;
            let end_b = end_b_start + end_ch.len_utf8();
            Some(AllahNameSpan {
                start_byte: start_b,
                end_byte: end_b,
                start_char: start_c,
                end_char: end_c + 1,
                matched_text: word[start_b..end_b].to_owned(),
            })
        })
        .collect()
}

fn normalize_for_allah(word: &str) -> (String, Vec<usize>) {
    let mut normalized = String::new();
    let mut norm_to_orig = Vec::new();
    for (orig_idx, ch) in word.chars().enumerate() {
        for decomp in ch.nfkd() {
            if is_combining_mark_or_tatweel(decomp) {
                continue;
            }
            let folded = match decomp {
                'ٱ' | 'أ' | 'إ' | 'آ' => 'ا',
                other => other,
            };
            normalized.push(folded);
            norm_to_orig.push(orig_idx);
        }
    }
    (normalized, norm_to_orig)
}

fn extend_over_marks(orig_chars: &[(usize, char)], mut end_c: usize) -> usize {
    while let Some(&(_, next_ch)) = orig_chars.get(end_c + 1) {
        if is_combining_mark_or_tatweel(next_ch) {
            end_c += 1;
        } else {
            break;
        }
    }
    end_c
}

fn is_combining_mark_or_tatweel(ch: char) -> bool {
    ch == '\u{0640}' || is_tashkeel(ch) || is_waqf_mark(ch)
}

// ---------------------------------------------------------------------------
// Character Classification Helpers
// ---------------------------------------------------------------------------

fn is_dk_qpc_equiv(dk_ch: char, qpc_ch: char) -> bool {
    matches!(
        (dk_ch, qpc_ch),
        ('\u{0652}', '\u{06E1}')
            | ('\u{06DF}', '\u{06E1}')
            | ('\u{08F0}', '\u{064B}')
            | ('\u{08F1}', '\u{064C}')
            | ('\u{08F2}', '\u{064D}')
            | ('\u{064A}', '\u{0649}')
            | ('\u{0649}', '\u{064A}')
    )
}

fn split_whitespace_with_offsets(text: &str) -> Vec<(usize, usize, &str)> {
    let mut tokens = Vec::new();
    let mut in_token = false;
    let mut start_byte = 0usize;
    let mut start_char = 0usize;
    for (char_idx, (byte_idx, ch)) in text.char_indices().enumerate() {
        if ch.is_whitespace() {
            if in_token {
                tokens.push((start_byte, start_char, &text[start_byte..byte_idx]));
                in_token = false;
            }
        } else if !in_token {
            start_byte = byte_idx;
            start_char = char_idx;
            in_token = true;
        }
    }
    if in_token {
        tokens.push((start_byte, start_char, &text[start_byte..]));
    }
    tokens
}

fn is_standalone_non_word_marker(token: &str) -> bool {
    !token.is_empty()
        && token.chars().all(|ch| {
            is_non_letter_marker(ch)
                || matches!(ch, '\u{06DC}' | '\u{FD3E}' | '\u{FD3F}' | '(' | ')')
        })
}

fn is_waqf_mark(ch: char) -> bool {
    matches!(
        ch,
        '\u{06D6}' | '\u{06D7}' | '\u{06D8}' | '\u{06D9}' | '\u{06DA}' | '\u{06DB}'
    )
}

fn is_non_letter_marker(ch: char) -> bool {
    is_waqf_mark(ch)
        || matches!(
            ch,
            '\u{0640}' | '\u{06DD}' | '\u{06DE}' | '\u{06E9}' | '\u{200C}' | '\u{200D}'
        )
        || ('\u{0660}'..='\u{0669}').contains(&ch)
        || ('\u{06F0}'..='\u{06F9}').contains(&ch)
        || ch.is_ascii_digit()
}

fn is_tashkeel(ch: char) -> bool {
    matches!(
        ch,
        '\u{064B}'..='\u{065F}'
            | '\u{0670}'
            | '\u{06DC}'
            | '\u{06DF}'..='\u{06E4}'
            | '\u{06E7}'
            | '\u{06E8}'
            | '\u{06EA}'..='\u{06ED}'
            | '\u{08F0}'..='\u{08F2}'
    )
}

/// Word-by-word Uthmani text writes open tanween as fathatan/dammatan + `U+06ED` or
/// kasratan + `U+06E2`; every other use of these two marks is an iqlab meem.
fn is_open_tanween_mark(prev: char, mark: char) -> bool {
    matches!(
        (prev, mark),
        ('\u{064B}' | '\u{064C}', '\u{06ED}') | ('\u{064D}', '\u{06E2}')
    )
}

fn is_tafkhim_letter(ch: char) -> bool {
    matches!(ch, 'خ' | 'ص' | 'ض' | 'غ' | 'ط' | 'ق' | 'ظ' | 'ر')
}

fn is_qalqalah_letter(ch: char) -> bool {
    matches!(ch, 'ق' | 'ط' | 'ب' | 'ج' | 'د')
}

fn is_sun_letter(ch: char) -> bool {
    matches!(
        ch,
        'ت' | 'ث' | 'د' | 'ذ' | 'ر' | 'ز' | 'س' | 'ش' | 'ص' | 'ض' | 'ط' | 'ظ' | 'ل' | 'ن'
    )
}

fn is_idgham_ghunnah_letter(ch: char) -> bool {
    matches!(ch, 'ي' | 'ن' | 'م' | 'و')
}

fn is_ikhfa_letter(ch: char) -> bool {
    matches!(
        ch,
        'ت' | 'ث' | 'ج' | 'د' | 'ذ' | 'ز' | 'س' | 'ش' | 'ص' | 'ض' | 'ط' | 'ظ' | 'ف' | 'ق' | 'ك'
    )
}

fn parse_hex_argb(hex: &str) -> Option<u32> {
    let raw = hex.trim().strip_prefix('#').unwrap_or(hex.trim());
    if raw.len() == 6 {
        let rgb = u32::from_str_radix(raw, 16).ok()?;
        Some(0xFF00_0000 | rgb)
    } else if raw.len() == 8 {
        u32::from_str_radix(raw, 16).ok()
    } else {
        None
    }
}

fn format_argb_hex(argb: u32) -> String {
    format!("#{:06X}", argb & 0x00FF_FFFF)
}

/// Adjusts an opaque RGB color in HSL space by relative `(lightness_boost, saturation_boost)`
/// matching `Color(hex).lighten(0.30).saturate(0.10)` used by Bayaan's dark theme.
fn adjust_hsl_for_dark_mode(argb: u32, lighten_ratio: f32, saturate_ratio: f32) -> u32 {
    let r = ((argb >> 16) & 0xFF) as f32 / 255.0;
    let g = ((argb >> 8) & 0xFF) as f32 / 255.0;
    let b = (argb & 0xFF) as f32 / 255.0;

    let max = r.max(g).max(b);
    let min = r.min(g).min(b);
    let delta = max - min;
    let l = (max + min) * 0.5;

    let s = if delta.abs() < 1e-6 {
        0.0
    } else {
        delta / (1.0 - (2.0 * l - 1.0).abs())
    };

    let h = if delta.abs() < 1e-6 {
        0.0
    } else if (max - r).abs() < 1e-6 {
        ((g - b) / delta).rem_euclid(6.0) / 6.0
    } else if (max - g).abs() < 1e-6 {
        (((b - r) / delta) + 2.0) / 6.0
    } else {
        (((r - g) / delta) + 4.0) / 6.0
    };

    let l_new = (l + l * lighten_ratio).clamp(0.0, 0.92);
    let s_new = (s + s * saturate_ratio).clamp(0.0, 1.0);

    let c = (1.0 - (2.0 * l_new - 1.0).abs()) * s_new;
    let h6 = h * 6.0;
    let x = c * (1.0 - (h6.rem_euclid(2.0) - 1.0).abs());
    let m = l_new - c * 0.5;

    let (r1, g1, b1) = if h6 < 1.0 {
        (c, x, 0.0)
    } else if h6 < 2.0 {
        (x, c, 0.0)
    } else if h6 < 3.0 {
        (0.0, c, x)
    } else if h6 < 4.0 {
        (0.0, x, c)
    } else if h6 < 5.0 {
        (x, 0.0, c)
    } else {
        (c, 0.0, x)
    };

    let ro = ((r1 + m).clamp(0.0, 1.0) * 255.0).round() as u32;
    let go = ((g1 + m).clamp(0.0, 1.0) * 255.0).round() as u32;
    let bo = ((b1 + m).clamp(0.0, 1.0) * 255.0).round() as u32;
    (argb & 0xFF00_0000) | (ro << 16) | (go << 8) | bo
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use bayaan_models::{MushafScript, RewayahId};

    use super::*;
    use crate::reader::MushafReader;

    #[test]
    fn palette_matches_production_bayaan_tajweed_colors_hex_for_hex() {
        let palette = TajweedPalette::bayaan_default();
        assert_eq!(palette.color_hex(TajweedRule::MaddNecessary), "#BF0100");
        assert_eq!(
            palette.color_hex(TajweedRule::MaddObligatoryMuttasil),
            "#FF3EAE"
        );
        assert_eq!(
            palette.color_hex(TajweedRule::MaddObligatoryMunfasil),
            "#FF3EAE"
        );
        assert_eq!(palette.color_hex(TajweedRule::MaddPermissible), "#F47215");
        assert_eq!(palette.color_hex(TajweedRule::MaddNormal), "#C38A07");
        assert_eq!(palette.color_hex(TajweedRule::Ghunnah), "#0CBF71");
        assert_eq!(palette.color_hex(TajweedRule::IdghamGhunnah), "#0CBF71");
        assert_eq!(palette.color_hex(TajweedRule::IdghamShafawi), "#0CBF71");
        assert_eq!(palette.color_hex(TajweedRule::Ikhfa), "#0CBF71");
        assert_eq!(palette.color_hex(TajweedRule::IkhfaShafawi), "#0CBF71");
        assert_eq!(palette.color_hex(TajweedRule::Iqlab), "#0CBF71");
        assert_eq!(palette.color_hex(TajweedRule::Qalqalah), "#57CFFF");
        assert_eq!(palette.color_hex(TajweedRule::Tafkhim), "#0088C7");
        assert_eq!(
            palette.color_hex(TajweedRule::IdghamWithoutGhunnah),
            "#0088C7"
        );
        assert_eq!(palette.color_hex(TajweedRule::Silent), "#AAAAAA");
        assert_eq!(palette.color_hex(TajweedRule::HamzatWasl), "#AAAAAA");
        assert_eq!(palette.color_hex(TajweedRule::LamShamsiyyah), "#AAAAAA");
        assert_eq!(palette.color_hex(TajweedRule::Silah), "#8A4FFF");
        assert_eq!(palette.color_hex(TajweedRule::Taghliz), "#1A46D0");
        assert_eq!(palette.color_argb(TajweedRule::MaddNecessary), 0xFFBF_0100);

        // Dark-mode palette lightens every rule for dark/OLED readability.
        let dark = TajweedPalette::bayaan_dark();
        for rule in TajweedRule::ALL {
            let light_hex = palette.color_hex(rule);
            let dark_hex = dark.color_hex(rule);
            assert!(dark_hex.starts_with('#') && dark_hex.len() == 7);
            assert_ne!(light_hex, dark_hex, "dark palette should lighten {rule:?}");
            let light_argb = palette.color_argb(rule);
            let dark_argb = dark.color_argb(rule);
            let light_sum =
                ((light_argb >> 16) & 0xFF) + ((light_argb >> 8) & 0xFF) + (light_argb & 0xFF);
            let dark_sum =
                ((dark_argb >> 16) & 0xFF) + ((dark_argb >> 8) & 0xFF) + (dark_argb & 0xFF);
            assert!(
                dark_sum > light_sum,
                "dark color for {rule:?} ({dark_hex}) should be brighter than light ({light_hex})"
            );
        }
    }

    #[test]
    fn toggle_off_emits_zero_spans() {
        let off = TajweedConfig::disabled();
        let spans = analyze_text_tajweed("ٱلضَّآلِّينَ وَمِمَّا لَيُنۢبَذَنَّ", &off);
        assert!(spans.is_empty());
    }

    #[test]
    fn algorithmic_analyzer_detects_all_core_tajweed_rules() {
        let cfg = TajweedConfig::default();

        // 1. Hamzat Wasl + Lam Shamsiyyah + Madd Necessary + Madd Permissible (1:7 ٱلضَّآلِّينَ)
        let fatiha_end = analyze_text_tajweed("ٱلضَّآلِّينَ ۝٧", &cfg);
        assert!(fatiha_end.iter().any(|s| s.rule == TajweedRule::HamzatWasl));
        assert!(
            fatiha_end
                .iter()
                .any(|s| s.rule == TajweedRule::LamShamsiyyah)
        );
        assert!(
            fatiha_end
                .iter()
                .any(|s| s.rule == TajweedRule::MaddNecessary)
        );
        assert!(
            fatiha_end
                .iter()
                .any(|s| s.rule == TajweedRule::MaddPermissible)
        );

        // 2. Ghunnah (إِنَّ / وَمِمَّا)
        let ghunnah = analyze_text_tajweed("وَمِمَّا", &cfg);
        assert!(ghunnah.iter().any(|s| s.rule == TajweedRule::Ghunnah));

        // 3. Idgham with Ghunnah (مِن نَّفْسٍ وَاحِدَةٍ)
        let idgham_g = analyze_text_tajweed("مِن نَّفْسٍ", &cfg);
        assert!(
            idgham_g
                .iter()
                .any(|s| s.rule == TajweedRule::IdghamGhunnah)
        );

        // 4. Idgham without Ghunnah (هُدࣰى لِّلْمُتَّقِينَ from real DK 2:2)
        let idgham_wo = analyze_text_tajweed("هُدࣰى لِّلْمُتَّقِينَ", &cfg);
        assert!(
            idgham_wo
                .iter()
                .any(|s| s.rule == TajweedRule::IdghamWithoutGhunnah)
        );

        // 5. Idgham Shafawi (قُلُوبِهِم مَّرَضࣱ from real DK 2:10)
        let shafawi = analyze_text_tajweed("قُلُوبِهِم مَّرَضࣱ", &cfg);
        assert!(shafawi.iter().any(|s| s.rule == TajweedRule::IdghamShafawi));

        // 6. Ikhfa (مِن قَبْلِكَ & يُنفِقُونَ from real DK 2:3-4)
        let ikhfa = analyze_text_tajweed("مِن قَبْلِكَ يُنفِقُونَ", &cfg);
        assert!(ikhfa.iter().any(|s| s.rule == TajweedRule::Ikhfa));
        // Qalqalah on بْ in قَبْلِكَ
        assert!(ikhfa.iter().any(|s| s.rule == TajweedRule::Qalqalah));

        // 7. Ikhfa Shafawi (تَرْمِيهِم بِحِجَارَةٍ)
        let ikhfa_shaf = analyze_text_tajweed("تَرْمِيهِم بِحِجَارَةٍ", &cfg);
        assert!(
            ikhfa_shaf
                .iter()
                .any(|s| s.rule == TajweedRule::IkhfaShafawi)
        );

        // 8. Iqlab (لَيُنۢبَذَنَّ & أَلِيمُۢ بِمَا from real DK 104:4 & 2:10)
        let iqlab = analyze_text_tajweed("لَيُنۢبَذَنَّ أَلِيمُۢ بِمَا", &cfg);
        assert!(iqlab.iter().any(|s| s.rule == TajweedRule::Iqlab));

        // 9. Madd Obligatory Muttasil (جَآءَ) and Munfasil (بِمَآ أُنزِلَ)
        let muttasil = analyze_text_tajweed("جَآءَ", &cfg);
        assert!(
            muttasil
                .iter()
                .any(|s| s.rule == TajweedRule::MaddObligatoryMuttasil)
        );
        let munfasil = analyze_text_tajweed("بِمَآ أُنزِلَ", &cfg);
        assert!(
            munfasil
                .iter()
                .any(|s| s.rule == TajweedRule::MaddObligatoryMunfasil)
        );

        // 10. Silent alif (كَانُوا۟) & Madd Normal (ذَٰلِكَ)
        let silent_madd = analyze_text_tajweed("كَانُوا۟ ذَٰلِكَ", &cfg);
        assert!(silent_madd.iter().any(|s| s.rule == TajweedRule::Silent));
        assert!(
            silent_madd
                .iter()
                .any(|s| s.rule == TajweedRule::MaddNormal)
        );

        // 11. Waqf marks must NEVER be colored (مَرَضࣰاۖ)
        let with_waqf = "مَرَضࣰاۖ";
        let waqf_byte = with_waqf.find('\u{06D6}').expect("waqf mark");
        let spans = analyze_text_tajweed(with_waqf, &cfg);
        assert!(
            spans
                .iter()
                .all(|s| !(s.start_byte <= waqf_byte && waqf_byte < s.end_byte)),
            "waqf mark U+06D6 must never be colored"
        );
    }

    #[test]
    fn qpc_markup_parser_and_dk_aligner_handle_nested_and_divergent_codepoints() {
        let raw = r#"<rule class=ham_wasl>ٱ</rule><rule class=laam_shamsiyah>ل</rule>رَّحۡمَ<rule class=madda_normal><rule class="custom-alef-maksora" data-x="1">ـٰ</rule></rule>نِ"#;
        let segs = parse_qpc_tajweed_markup(raw);
        assert!(segs.iter().any(|s| s.rule == Some(TajweedRule::HamzatWasl)));
        assert!(
            segs.iter()
                .any(|s| s.rule == Some(TajweedRule::LamShamsiyyah))
        );
        assert!(
            segs.iter()
                .any(|s| s.rule == Some(TajweedRule::CustomAlefMaksora))
        );

        // Align onto Digital Khatt text (which uses U+0652 sukun and inserts fatha before U+0670)
        let dk_word = "ٱلرَّحْمَٰنِ";
        let spans = align_word_tajweed(dk_word, &segs, &TajweedConfig::default());
        assert!(spans.iter().any(|s| s.rule == TajweedRule::HamzatWasl));
        assert!(spans.iter().any(|s| s.rule == TajweedRule::LamShamsiyyah));
        assert!(
            spans
                .iter()
                .any(|s| s.rule == TajweedRule::CustomAlefMaksora)
        );
        // Valid UTF-8 char boundaries for every emitted span
        for sp in &spans {
            assert!(dk_word.is_char_boundary(sp.start_byte));
            assert!(dk_word.is_char_boundary(sp.end_byte));
            assert!(sp.start_byte < sp.end_byte);
        }
    }

    #[test]
    fn allah_name_highlighter_matches_bayaan_test_suite() {
        assert!(word_contains_allah_name("اللّٰهِ"));
        assert!(word_contains_allah_name("بِاللّٰهِ"));
        assert!(word_contains_allah_name("تَاللّٰهِ"));
        assert!(word_contains_allah_name("اللَّهُمَّ"));
        assert!(word_contains_allah_name("رَبِّ"));
        assert!(word_contains_allah_name("وَرَبِّكَ"));

        let spans_bi = find_allah_name_spans("بِاللّٰهِ");
        assert_eq!(spans_bi.len(), 1);
        assert_eq!(spans_bi[0].matched_text, "اللّٰهِ");

        let spans_li = find_allah_name_spans("لِلّٰهِ");
        assert_eq!(spans_li.len(), 1);
        assert_eq!(spans_li[0].matched_text, "لّٰهِ");

        let spans_rabb = find_allah_name_spans("وَرَبِّكَ");
        assert_eq!(spans_rabb.len(), 1);
        assert_eq!(spans_rabb[0].matched_text, "رَبِّكَ");
    }

    #[test]
    fn real_mushaf_page_tajweed_analysis_and_optional_qpc_json_parity() {
        let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("assets-linked")
            .join("mushaf");
        if !dir.is_dir() {
            return;
        }
        let reader = MushafReader::open_assets_dir(&dir).expect("open reader");
        let page1 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
            .expect("load p.1");
        let engine = TajweedEngine::new_algorithmic();
        let cfg = TajweedConfig::default();

        let total_spans: usize = page1
            .lines
            .iter()
            .map(|line| engine.analyze_line(line, &cfg).len())
            .sum();
        assert!(
            total_spans > 10,
            "expected rich tajweed spans on Al-Fatihah"
        );

        // Verify toggle off returns 0 spans on the exact same page.
        let total_off: usize = page1
            .lines
            .iter()
            .map(|line| engine.analyze_line(line, &TajweedConfig::disabled()).len())
            .sum();
        assert_eq!(total_off, 0);

        // If sibling Bayaan QPC Tajweed JSON exists locally, verify full parse + DK alignment!
        let qpc_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("..")
            .join("Bayaan")
            .join("data")
            .join("QPC Hafs Tajweed 2.json");
        if qpc_path.is_file() {
            let qpc_engine =
                TajweedEngine::from_qpc_json_file(&qpc_path).expect("parse real QPC Tajweed JSON");
            assert!(qpc_engine.has_qpc_data());
            assert_eq!(qpc_engine.loaded_verse_count(), 6236);
            let qpc_spans: usize = page1
                .lines
                .iter()
                .map(|line| qpc_engine.analyze_line(line, &cfg).len())
                .sum();
            assert!(qpc_spans > 15);
        }
    }

    #[test]
    fn qpc_word_and_verse_text_alignment_skips_waqf_and_preserves_exact_offsets() {
        let qpc_json = r#"{
            "1:1:1": {"word_index": 1, "location": "1:1:1", "text": "بِسۡمِ"},
            "1:1:2": {"word_index": 2, "location": "1:1:2", "text": "<rule class=ham_wasl>ٱ</rule>للَّهِ"},
            "1:1:3": {"word_index": 3, "location": "1:1:3", "text": "<rule class=ham_wasl>ٱ</rule><rule class=laam_shamsiyah>ل</rule>رَّحۡمَ<rule class=madda_normal>ـٰ</rule>نِ"},
            "1:1:4": {"word_index": 4, "location": "1:1:4", "text": "<rule class=ham_wasl>ٱ</rule><rule class=laam_shamsiyah>ل</rule>رَّح<rule class=madda_permissible>ِي</rule>مِ"},
            "2:2:1": {"word_index": 38, "location": "2:2:1", "text": "ذ<rule class=madda_normal><rule class=custom-alef-maksora>ٰ</rule></rule>لِكَ"},
            "2:2:2": {"word_index": 39, "location": "2:2:2", "text": "<rule class=ham_wasl>ٱ</rule>لۡكِتَ<rule class=madda_normal>ـٰ</rule>بُ"},
            "2:2:3": {"word_index": 40, "location": "2:2:3", "text": "لَا"},
            "2:2:4": {"word_index": 41, "location": "2:2:4", "text": "رَيۡبَ\u200cۛ"},
            "2:2:5": {"word_index": 42, "location": "2:2:5", "text": "فِيهِ\u200cۛ"},
            "2:2:6": {"word_index": 43, "location": "2:2:6", "text": "هُ<rule class=idgham_wo_ghunnah>دًى</rule>"},
            "2:2:7": {"word_index": 44, "location": "2:2:7", "text": "<rule class=idgham_wo_ghunnah>ل</rule>ِّلۡمُتَّق<rule class=madda_permissible>ِي</rule>نَ"},
            "37:130:3": {"word_index": 60000, "location": "37:130:3", "text": "إِلۡ"},
            "37:130:4": {"word_index": 60001, "location": "37:130:4", "text": "يَاس<rule class=madda_permissible>ِي</rule>نَ"}
        }"#;
        let engine = TajweedEngine::from_qpc_json_str(qpc_json).expect("parse QPC sample");
        let cfg = TajweedConfig::for_theme(false);

        let v1_1 = VerseKey { surah: 1, ayah: 1 };
        assert!(engine.analyze_word(v1_1, 1, "بِسْمِ", &cfg).is_empty());
        let w1_2 = engine.analyze_word(v1_1, 2, "ٱللَّهِ", &cfg);
        assert!(w1_2.iter().any(|s| s.rule == TajweedRule::HamzatWasl));
        let w1_3 = engine.analyze_word(v1_1, 3, "ٱلرَّحْمَـٰنِ", &cfg);
        assert!(w1_3.iter().any(|s| s.rule == TajweedRule::HamzatWasl));
        assert!(w1_3.iter().any(|s| s.rule == TajweedRule::LamShamsiyyah));
        assert!(w1_3.iter().any(|s| s.rule == TajweedRule::MaddNormal));
        let w1_4 = engine.analyze_word(v1_1, 4, "ٱلرَّحِيمِ", &cfg);
        assert!(w1_4.iter().any(|s| s.rule == TajweedRule::HamzatWasl));
        assert!(w1_4.iter().any(|s| s.rule == TajweedRule::LamShamsiyyah));
        assert!(w1_4.iter().any(|s| s.rule == TajweedRule::MaddPermissible));

        let v2_2 = VerseKey { surah: 2, ayah: 2 };
        // Word 3 (`لَا`) MUST emit zero spans (no bogus madda_normal from pos 1).
        assert!(engine.analyze_word(v2_2, 3, "لَا", &cfg).is_empty());
        // Word 6 (`هُدًۭى` with WBW U+06ED and `هُدࣰى` with DK U+08F0) must color entire `د..ى`.
        let w2_6_wbw = engine.analyze_word(v2_2, 6, "هُدًۭى", &cfg);
        assert_eq!(w2_6_wbw.len(), 1);
        assert_eq!(w2_6_wbw[0].rule, TajweedRule::IdghamWithoutGhunnah);
        assert_eq!((w2_6_wbw[0].start_char, w2_6_wbw[0].end_char), (2, 6));
        let w2_6_dk = engine.analyze_word(v2_2, 6, "هُدࣰى", &cfg);
        assert_eq!(w2_6_dk.len(), 1);
        assert_eq!(w2_6_dk[0].rule, TajweedRule::IdghamWithoutGhunnah);
        assert_eq!((w2_6_dk[0].start_char, w2_6_dk[0].end_char), (2, 5));

        // Full verse text with standalone waqf tokens (`ۛ`), leading Rub el-Hizb (`۞`), and NBSP
        // (`\u{00A0}`) must not shift QPC word positions and must preserve exact char/byte slices.
        let verse_2_2 = "۞  ذَٰلِكَ ٱلْكِتَـٰبُ لَا رَيْبَ ۛ فِيهِ ۛ هُدًۭى لِّلْمُتَّقِينَ\u{00A0}٢";
        let verse_spans = engine.analyze_verse_text(v2_2, verse_2_2, &cfg);
        let chars: Vec<char> = verse_2_2.chars().collect();
        for sp in &verse_spans {
            assert!(verse_2_2.is_char_boundary(sp.start_byte));
            assert!(verse_2_2.is_char_boundary(sp.end_byte));
            let slice_by_char: String = chars[sp.start_char..sp.end_char].iter().collect();
            assert_eq!(&verse_2_2[sp.start_byte..sp.end_byte], slice_by_char);
        }
        let huda_spans: Vec<&TajweedSpan> = verse_spans
            .iter()
            .filter(|s| {
                s.rule == TajweedRule::IdghamWithoutGhunnah
                    && &verse_2_2[s.start_byte..s.end_byte] == "دًۭى"
            })
            .collect();
        assert_eq!(
            huda_spans.len(),
            1,
            "standalone waqf marks must not shift word 6 (هُدًۭى) QPC alignment"
        );
        assert!(
            verse_spans
                .iter()
                .any(|s| s.rule == TajweedRule::MaddPermissible
                    && &verse_2_2[s.start_byte..s.end_byte] == "ي"),
            "word 7 (لِّلْمُتَّقِينَ) must retain madda_permissible after waqf marks"
        );

        // Multi-token DK slot (`37:130:3` = `إِلْ يَاسِينَ`) spans both QPC positions [3, 4].
        let v37_130 = VerseKey {
            surah: 37,
            ayah: 130,
        };
        let ilyasin = engine.analyze_word(v37_130, 3, "إِلْ يَاسِينَ", &cfg);
        assert!(
            ilyasin
                .iter()
                .any(|s| s.rule == TajweedRule::MaddPermissible),
            "space inside 37:130 slot 3 must not desync QPC alignment for يَاسِينَ"
        );
    }

    #[test]
    fn compound_word_verses_and_37_130_qpc_alignment() {
        let qpc_json = r#"{
            "2:181:1": {"word_index": 3474, "location": "2:181:1", "text": "فَم<rule class=iqlab>َنۢ</rule>"},
            "2:181:2": {"word_index": 3475, "location": "2:181:2", "text": "<rule class=iqlab>ب</rule>َدَّلَهُ<rule class=madda_normal>ۥ</rule>"},
            "2:181:3": {"word_index": 3476, "location": "2:181:3", "text": "بَعۡدَ"},
            "2:181:4": {"word_index": 3477, "location": "2:181:4", "text": "مَا"},
            "2:181:5": {"word_index": 3478, "location": "2:181:5", "text": "سَمِعَهُ<rule class=madda_normal>ۥ</rule>"},
            "2:181:6": {"word_index": 3479, "location": "2:181:6", "text": "فَإِ<rule class=ghunnah>نّ</rule>َم<rule class=madda_obligatory_monfasel>َآ</rule>"},
            "2:181:7": {"word_index": 3480, "location": "2:181:7", "text": "إِثۡمُهُ<rule class=madda_normal>ۥ</rule>"},
            "2:181:8": {"word_index": 3481, "location": "2:181:8", "text": "عَلَى"},
            "2:181:9": {"word_index": 3482, "location": "2:181:9", "text": "<rule class=ham_wasl>ٱ</rule>لَّذِينَ"},
            "2:181:10": {"word_index": 3483, "location": "2:181:10", "text": "يُبَدِّلُونَهُ<rule class=madda_obligatory_monfasel>ۥٓ\u200cۚ</rule>"},
            "2:181:11": {"word_index": 3484, "location": "2:181:11", "text": "إِ<rule class=ghunnah>نّ</rule>َ"},
            "2:181:12": {"word_index": 3485, "location": "2:181:12", "text": "<rule class=ham_wasl>ٱ</rule>للَّهَ"},
            "2:181:13": {"word_index": 3486, "location": "2:181:13", "text": "سَمِيعٌ"},
            "2:181:14": {"word_index": 3487, "location": "2:181:14", "text": "عَل<rule class=madda_permissible>ِي</rule>مٌ"},
            "2:181:15": {"word_index": 3488, "location": "2:181:15", "text": "١٨١"},

            "8:6:1": {"word_index": 23777, "location": "8:6:1", "text": "يُجَ<rule class=madda_normal>ـٰ</rule>دِلُونَكَ"},
            "8:6:2": {"word_index": 23778, "location": "8:6:2", "text": "فِى"},
            "8:6:3": {"word_index": 23779, "location": "8:6:3", "text": "<rule class=ham_wasl>ٱ</rule>لۡحَقِّ"},
            "8:6:4": {"word_index": 23780, "location": "8:6:4", "text": "بَعۡدَ"},
            "8:6:5": {"word_index": 23781, "location": "8:6:5", "text": "مَا"},
            "8:6:6": {"word_index": 23782, "location": "8:6:6", "text": "تَبَيَّنَ"},
            "8:6:7": {"word_index": 23783, "location": "8:6:7", "text": "كَأَ<rule class=ghunnah>نّ</rule>َمَا"},
            "8:6:8": {"word_index": 23784, "location": "8:6:8", "text": "يُسَاقُونَ"},
            "8:6:9": {"word_index": 23785, "location": "8:6:9", "text": "إِلَى"},
            "8:6:10": {"word_index": 23786, "location": "8:6:10", "text": "<rule class=ham_wasl>ٱ</rule>لۡمَوۡتِ"},
            "8:6:11": {"word_index": 23787, "location": "8:6:11", "text": "وَهُمۡ"},
            "8:6:12": {"word_index": 23788, "location": "8:6:12", "text": "يَ<rule class=ikhafa>نظ</rule>ُر<rule class=madda_permissible>ُو</rule>نَ"},
            "8:6:13": {"word_index": 23789, "location": "8:6:13", "text": "٦"},

            "13:37:1": {"word_index": 34294, "location": "13:37:1", "text": "وَكَذ<rule class=madda_normal><rule class=custom-alef-maksora>ٰ</rule></rule>لِكَ"},
            "13:37:2": {"word_index": 34295, "location": "13:37:2", "text": "أَ<rule class=ikhafa>نز</rule>َلۡنَ<rule class=madda_normal>ـٰ</rule>هُ"},
            "13:37:3": {"word_index": 34296, "location": "13:37:3", "text": "حُكۡمًا"},
            "13:37:4": {"word_index": 34297, "location": "13:37:4", "text": "عَرَبِي<rule class=idgham_ghunnah>ًّا\u200cۚ</rule>"},
            "13:37:5": {"word_index": 34298, "location": "13:37:5", "text": "<rule class=idgham_ghunnah>و</rule>َلَئِنِ"},
            "13:37:6": {"word_index": 34299, "location": "13:37:6", "text": "<rule class=ham_wasl>ٱ</rule>تَّبَعۡتَ"},
            "13:37:7": {"word_index": 34300, "location": "13:37:7", "text": "أَهۡو<rule class=madda_obligatory_mottasel>َا</rule>ٓءَه<rule class=ikhafa_shafawi>ُم</rule>"},
            "13:37:8": {"word_index": 34301, "location": "13:37:8", "text": "<rule class=\"ikhafa_shafawi\" data-bs-original-title=\"\" title=\"\">ب</rule>َعۡدَ"},
            "13:37:9": {"word_index": 34302, "location": "13:37:9", "text": "مَا"},
            "13:37:10": {"word_index": 34303, "location": "13:37:10", "text": "ج<rule class=madda_obligatory_mottasel>َا</rule>ٓءَكَ"},
            "13:37:11": {"word_index": 34304, "location": "13:37:11", "text": "مِنَ"},
            "13:37:12": {"word_index": 34305, "location": "13:37:12", "text": "<rule class=ham_wasl>ٱ</rule>لۡعِلۡمِ"},
            "13:37:13": {"word_index": 34306, "location": "13:37:13", "text": "مَا"},
            "13:37:14": {"word_index": 34307, "location": "13:37:14", "text": "لَكَ"},
            "13:37:15": {"word_index": 34308, "location": "13:37:15", "text": "مِنَ"},
            "13:37:16": {"word_index": 34309, "location": "13:37:16", "text": "<rule class=ham_wasl>ٱ</rule>للَّهِ"},
            "13:37:17": {"word_index": 34310, "location": "13:37:17", "text": "م<rule class=idgham_ghunnah>ِن</rule>"},
            "13:37:18": {"word_index": 34311, "location": "13:37:18", "text": "<rule class=idgham_ghunnah>و</rule>َلِ<rule class=idgham_ghunnah>ىٍّ</rule>"},
            "13:37:19": {"word_index": 34312, "location": "13:37:19", "text": "<rule class=idgham_ghunnah>و</rule>َلَا"},
            "13:37:20": {"word_index": 34313, "location": "13:37:20", "text": "و<rule class=madda_permissible>َا</rule><rule class=qalaqah>ق</rule>ٍ"},
            "13:37:21": {"word_index": 34314, "location": "13:37:21", "text": "٣٧"},

            "37:130:1": {"word_index": 61956, "location": "37:130:1", "text": "سَلَ<rule class=madda_normal>ـٰ</rule>مٌ"},
            "37:130:2": {"word_index": 61957, "location": "37:130:2", "text": "عَلَ<rule class=madda_obligatory_monfasel>ىٰٓ</rule>"},
            "37:130:3": {"word_index": 61958, "location": "37:130:3", "text": "إِلۡ"},
            "37:130:4": {"word_index": 61959, "location": "37:130:4", "text": "يَاس<rule class=madda_permissible>ِي</rule>نَ"}
        }"#;
        let engine = TajweedEngine::from_qpc_json_str(qpc_json).expect("parse QPC sample");
        let cfg = TajweedConfig::for_theme(false);
        let assert_valid_slices = |text: &str, spans: &[TajweedSpan]| {
            let chars: Vec<char> = text.chars().collect();
            for sp in spans {
                assert!(text.is_char_boundary(sp.start_byte));
                assert!(text.is_char_boundary(sp.end_byte));
                let slice_by_char: String = chars[sp.start_char..sp.end_char].iter().collect();
                assert_eq!(&text[sp.start_byte..sp.end_byte], slice_by_char);
            }
        };

        // 1. 2:181 — WBW compound pos 3 (`بَعْدَ مَا` -> DK [3, 4]) and shifted pos 4..13 -> DK 5..14
        let v2_181 = VerseKey {
            surah: 2,
            ayah: 181,
        };
        let w2_181_3 =
            engine.analyze_word_positions(v2_181, &qul_to_dk_positions(v2_181, 3), "بَعْدَ مَا", &cfg);
        assert!(
            w2_181_3.is_empty(),
            "2:181 QUL pos 3 بَعْدَ مَا has 0 QPC Tajweed rules"
        );
        let w2_181_4 =
            engine.analyze_word_positions(v2_181, &qul_to_dk_positions(v2_181, 4), "سَمِعَهُۥ", &cfg);
        assert!(
            w2_181_4.iter().any(|s| s.rule == TajweedRule::MaddNormal),
            "2:181 QUL pos 4 سَمِعَهُۥ (DK 5) must emit MaddNormal, got {w2_181_4:?}"
        );
        let w2_181_5 =
            engine.analyze_word_positions(v2_181, &qul_to_dk_positions(v2_181, 5), "فَإِنَّمَآ", &cfg);
        assert!(w2_181_5.iter().any(|s| s.rule == TajweedRule::Ghunnah));
        assert!(
            w2_181_5
                .iter()
                .any(|s| s.rule == TajweedRule::MaddObligatoryMunfasil)
        );
        let w2_181_13 =
            engine.analyze_word_positions(v2_181, &qul_to_dk_positions(v2_181, 13), "عَلِيمٌۭ", &cfg);
        assert!(
            w2_181_13
                .iter()
                .any(|s| s.rule == TajweedRule::MaddPermissible),
            "2:181 QUL pos 13 عَلِيمٌۭ (DK 14) must emit MaddPermissible, got {w2_181_13:?}"
        );

        // 2. 8:6 — WBW compound pos 4 (`بَعْدَ مَا` -> DK [4, 5]) and shifted pos 5..11 -> DK 6..12
        let v8_6 = VerseKey { surah: 8, ayah: 6 };
        assert!(
            engine
                .analyze_word_positions(v8_6, &qul_to_dk_positions(v8_6, 4), "بَعْدَ مَا", &cfg)
                .is_empty()
        );
        let w8_6_6 =
            engine.analyze_word_positions(v8_6, &qul_to_dk_positions(v8_6, 6), "كَأَنَّمَا", &cfg);
        assert!(
            w8_6_6.iter().any(|s| s.rule == TajweedRule::Ghunnah),
            "8:6 QUL pos 6 كَأَنَّمَا (DK 7) must emit Ghunnah, got {w8_6_6:?}"
        );
        let w8_6_11 =
            engine.analyze_word_positions(v8_6, &qul_to_dk_positions(v8_6, 11), "يَنظُرُونَ", &cfg);
        assert!(
            w8_6_11.iter().any(|s| s.rule == TajweedRule::Ikhfa),
            "8:6 QUL pos 11 يَنظُرُونَ (DK 12) must emit Ikhfa, got {w8_6_11:?}"
        );
        assert!(
            w8_6_11
                .iter()
                .any(|s| s.rule == TajweedRule::MaddPermissible),
            "8:6 QUL pos 11 يَنظُرُونَ (DK 12) must emit MaddPermissible, got {w8_6_11:?}"
        );

        // 3. 13:37 — WBW compound pos 8 (`بَعْدَ مَا` -> DK [8, 9]) carries IkhfaShafawi on `ب`,
        //    and shifted pos 9..19 -> DK 10..20.
        let v13_37 = VerseKey {
            surah: 13,
            ayah: 37,
        };
        let w13_37_8_text = "بَعْدَ مَا";
        let w13_37_8 = engine.analyze_word_positions(
            v13_37,
            &qul_to_dk_positions(v13_37, 8),
            w13_37_8_text,
            &cfg,
        );
        assert_valid_slices(w13_37_8_text, &w13_37_8);
        assert!(
            w13_37_8.iter().any(|s| {
                s.rule == TajweedRule::IkhfaShafawi
                    && &w13_37_8_text[s.start_byte..s.end_byte] == "ب"
            }),
            "13:37 QUL pos 8 بَعْدَ مَا (DK [8,9]) must emit IkhfaShafawi on ب, got {w13_37_8:?}"
        );
        let w13_37_9 =
            engine.analyze_word_positions(v13_37, &qul_to_dk_positions(v13_37, 9), "جَآءَكَ", &cfg);
        assert!(
            w13_37_9
                .iter()
                .any(|s| s.rule == TajweedRule::MaddObligatoryMuttasil),
            "13:37 QUL pos 9 جَآءَكَ (DK 10) must emit MaddObligatoryMuttasil, got {w13_37_9:?}"
        );
        let w13_37_19 =
            engine.analyze_word_positions(v13_37, &qul_to_dk_positions(v13_37, 19), "وَاقٍۢ", &cfg);
        assert!(
            w13_37_19
                .iter()
                .any(|s| s.rule == TajweedRule::MaddPermissible),
            "13:37 QUL pos 19 وَاقٍۢ (DK 20) must emit MaddPermissible, got {w13_37_19:?}"
        );

        // 4. 37:130 `analyze_verse_text` — BOTH 4-token (`إِلْ يَاسِينَ`) and unsplit 3-token
        //    (`إِلْيَاسِينَ`) forms must align via QPC (`ِي` MaddPermissible, NOT algorithmic `ي`).
        let v37_130 = VerseKey {
            surah: 37,
            ayah: 130,
        };
        let verse_37_130_spaced = "سَلَٰمٌ عَلَىٰٓ إِلْ يَاسِينَ ۝١٣٠";
        let spans_spaced = engine.analyze_verse_text(v37_130, verse_37_130_spaced, &cfg);
        assert_valid_slices(verse_37_130_spaced, &spans_spaced);
        assert!(
            spans_spaced
                .iter()
                .any(|s| s.rule == TajweedRule::MaddNormal),
            "37:130 spaced must emit MaddNormal on سَلَٰمٌ"
        );
        assert!(
            spans_spaced
                .iter()
                .any(|s| s.rule == TajweedRule::MaddObligatoryMunfasil),
            "37:130 spaced must emit MaddObligatoryMunfasil on عَلَىٰٓ"
        );
        assert!(
            spans_spaced.iter().any(|s| {
                s.rule == TajweedRule::MaddPermissible
                    && &verse_37_130_spaced[s.start_byte..s.end_byte] == "ِي"
            }),
            "37:130 spaced must QPC-align يَاسِينَ as ِي (not algorithmic fallback), got {spans_spaced:?}"
        );

        let verse_37_130_unsplit = "سَلَٰمٌ عَلَىٰٓ إِلْيَاسِينَ ۝١٣٠";
        let spans_unsplit = engine.analyze_verse_text(v37_130, verse_37_130_unsplit, &cfg);
        assert_valid_slices(verse_37_130_unsplit, &spans_unsplit);
        assert!(
            spans_unsplit
                .iter()
                .any(|s| s.rule == TajweedRule::MaddNormal),
            "37:130 unsplit must emit MaddNormal on سَلَٰمٌ"
        );
        assert!(
            spans_unsplit
                .iter()
                .any(|s| s.rule == TajweedRule::MaddObligatoryMunfasil),
            "37:130 unsplit must emit MaddObligatoryMunfasil on عَلَىٰٓ"
        );
        assert!(
            spans_unsplit.iter().any(|s| {
                s.rule == TajweedRule::MaddPermissible
                    && &verse_37_130_unsplit[s.start_byte..s.end_byte] == "ِي"
            }),
            "37:130 unsplit must map token 3 via dk_to_qpc_tajweed_positions [3,4] to emit ِي, got {spans_unsplit:?}"
        );
    }

    // @ai-start
    fn rules_by_char(text: &str, spans: &[TajweedSpan]) -> Vec<Option<TajweedRule>> {
        let mut rules = vec![None; text.chars().count()];
        for span in spans {
            rules[span.start_char..span.end_char].fill(Some(span.rule));
        }
        rules
    }

    #[test]
    fn iqlab_meem_after_heavy_letter_keeps_its_color() {
        let cfg = TajweedConfig::default();

        // 2:19:18, 2:176:13 (short vowel + small meem)
        for (vowel, meem) in [('\u{064F}', '\u{06E2}'), ('\u{0650}', '\u{06ED}')] {
            let text = format!("\u{0642}{vowel}{meem}");
            let segments = parse_qpc_tajweed_markup(&format!("<rule class=iqlab>{text}</rule>"));
            assert_eq!(
                rules_by_char(&text, &align_word_tajweed(&text, &segments, &cfg)),
                [
                    Some(TajweedRule::Tafkhim),
                    Some(TajweedRule::Tafkhim),
                    Some(TajweedRule::Iqlab)
                ],
            );
        }

        // The open-tanween mark of the word-by-word text keeps the letter's colour.
        let open = "\u{0642}\u{064C}\u{06ED}";
        let segments = parse_qpc_tajweed_markup("\u{0642}\u{064C}");
        assert_eq!(
            rules_by_char(open, &align_word_tajweed(open, &segments, &cfg)),
            [Some(TajweedRule::Tafkhim); 3],
        );
    }

    #[test]
    fn iqlab_tanween_of_word_by_word_text_aligns_with_qpc_short_vowel() {
        let cfg = TajweedConfig::default();
        for (tanween, vowel, meem) in [
            ('\u{064B}', '\u{064E}', '\u{06E2}'),
            ('\u{064C}', '\u{064F}', '\u{06E2}'),
            ('\u{064D}', '\u{0650}', '\u{06ED}'),
        ] {
            let text = format!("\u{0645}{tanween}{meem}");
            let segments = parse_qpc_tajweed_markup(&format!(
                "<rule class=iqlab>\u{0645}{vowel}{meem}</rule>"
            ));
            assert_eq!(
                rules_by_char(&text, &align_word_tajweed(&text, &segments, &cfg)),
                [Some(TajweedRule::Iqlab); 3],
                "{text}"
            );
        }
    }

    #[test]
    fn analyzer_separates_open_tanween_from_iqlab_meem() {
        let cfg = TajweedConfig::default();

        // 2:2:6-7: fathatan + U+06ED before lam is idgham without ghunnah.
        let open = "\u{0647}\u{064F}\u{062F}\u{064B}\u{06ED}\u{0649} \u{0644}\u{0651}\u{0650}\u{0644}\u{0652}\u{0645}\u{064F}\u{062A}\u{0651}\u{064E}\u{0642}\u{0650}\u{064A}\u{0646}\u{064E}";
        let rules = rules_by_char(open, &analyze_text_tajweed(open, &cfg));
        assert_eq!(rules[2..6], [Some(TajweedRule::IdghamWithoutGhunnah); 4]);
        assert!(!rules.contains(&Some(TajweedRule::Iqlab)));

        // Kasratan + U+06E2 with nothing after it carries no nun rule.
        let final_open = "\u{0644}\u{064D}\u{06E2}";
        assert!(analyze_text_tajweed(final_open, &cfg).is_empty());

        // The opposite pairings, and short vowel + meem, remain iqlab.
        for marks in [
            "\u{064D}\u{06ED}",
            "\u{064B}\u{06E2}",
            "\u{064C}\u{06E2}",
            "\u{064F}\u{06E2}",
        ] {
            let text = format!("\u{0629}{marks} \u{0628}\u{0650}");
            let rules = rules_by_char(&text, &analyze_text_tajweed(&text, &cfg));
            assert_eq!(rules[..3], [Some(TajweedRule::Iqlab); 3], "{text}");
        }
    }

    #[test]
    fn page_basmala_line_has_no_tajweed_spans() {
        let line = MushafLine {
            page_number: 50,
            line_number: 1,
            line_type: MushafLineType::Basmallah,
            is_centered: true,
            surah_number: Some(3),
            first_word_id: None,
            last_word_id: None,
            words: Vec::new(),
        };
        let cfg = TajweedConfig::default();
        let qpc = TajweedEngine::from_qpc_json_str(
            r#"{"1:1:1": {"word_index": 1, "location": "1:1:1", "text": "<rule class=ham_wasl>ٱ</rule>للَّهِ"}}"#,
        )
        .expect("parse QPC JSON");
        assert!(qpc.analyze_line(&line, &cfg).is_empty());
        assert!(
            TajweedEngine::new_algorithmic()
                .analyze_line(&line, &cfg)
                .is_empty()
        );
    }
    // @ai-end
}
