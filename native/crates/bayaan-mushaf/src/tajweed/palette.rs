//! Tajweed palette, configuration and ARGB color helpers.

use std::collections::HashMap;

use serde::{Deserialize, Serialize};

use super::TajweedRule;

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

    /// Returns the enabled Tajweed config for painted Quran text.
    ///
    /// The colours are the same in light and dark reading themes: the lightened
    /// [`TajweedPalette::bayaan_dark`] is for the settings sample only
    /// (`MushafSettingsContent.tsx::getThemedTajweedColors`).
    pub fn for_theme(_is_dark_mode: bool) -> Self {
        Self::default()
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
