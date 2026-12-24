//! `FontRegistry`: loaded fonts by role.

use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;

use bayaan_models::{BayaanResult, MushafScript};

use super::{MushafFont, MushafFontRole};

/// Registry holding optional loaded Mushaf fonts for pure-Rust shaping.
///
/// Missing fonts are tolerated gracefully so the Mushaf engine can render
/// unshaped text runs before on-demand font packs finish downloading.
#[derive(Debug, Clone, Default)]
pub struct FontRegistry {
    fonts: HashMap<MushafFontRole, Arc<MushafFont>>,
}

impl FontRegistry {
    /// Creates an empty font registry (all shaping calls gracefully fall back to unshaped runs).
    pub fn new() -> Self {
        Self::default()
    }

    /// Loads all recognized Mushaf fonts found under `mushaf_dir` (e.g. `assets-linked/mushaf`).
    ///
    /// Missing files are silently skipped; corrupt files return an error only if
    /// loaded directly via [`Self::load_role_from_file`]. Returns the count of loaded fonts.
    pub fn load_from_assets_dir(&mut self, mushaf_dir: impl AsRef<Path>) -> usize {
        let dir = mushaf_dir.as_ref();
        let candidates: &[(MushafFontRole, &[&str])] = &[
            (
                MushafFontRole::DigitalKhattV2,
                &[
                    "digitalkhatt/DigitalKhattFont.otf",
                    "digitalkhatt/DigitalKhattV2.otf",
                    "DigitalKhattFont.otf",
                ],
            ),
            (
                MushafFontRole::DigitalKhattV1,
                &[
                    "legacy/DigitalKhattQuranicV1.otf",
                    "digitalkhatt/DigitalKhattQuranicV1.otf",
                ],
            ),
            (
                MushafFontRole::IndoPak,
                &["indopak/DigitalKhattIndoPak.otf", "DigitalKhattIndoPak.otf"],
            ),
            (MushafFontRole::QuranCommon, &["quran-common.ttf"]),
            (MushafFontRole::SurahNameQcf, &["surah-name-qcf.ttf"]),
            (MushafFontRole::SurahNameV4, &["surah-name-v4.ttf"]),
        ];

        let mut loaded = 0usize;
        for &(role, rel_paths) in candidates {
            for rel in rel_paths {
                let candidate = dir.join(rel);
                if candidate.is_file()
                    && let Ok(font) = MushafFont::from_file(&candidate)
                {
                    self.fonts.insert(role, Arc::new(font));
                    loaded += 1;
                    break;
                }
            }
        }
        loaded
    }

    /// Registers an already-parsed [`MushafFont`] for `role`.
    pub fn insert(&mut self, role: MushafFontRole, font: Arc<MushafFont>) {
        self.fonts.insert(role, font);
    }

    /// Loads a font from `path` and registers it under `role`.
    pub fn load_role_from_file(
        &mut self,
        role: MushafFontRole,
        path: impl AsRef<Path>,
    ) -> BayaanResult<Arc<MushafFont>> {
        let font = Arc::new(MushafFont::from_file(path)?);
        self.fonts.insert(role, Arc::clone(&font));
        Ok(font)
    }

    /// Retrieves the loaded font for `role`, if present.
    pub fn get(&self, role: MushafFontRole) -> Option<&Arc<MushafFont>> {
        self.fonts.get(&role)
    }

    /// Resolves the best available shaping font for `role`, falling back from
    /// `DigitalKhattV1` / `IndoPak` to `DigitalKhattV2` when only the primary font is bundled.
    pub fn font_for_role_with_fallback(&self, role: MushafFontRole) -> Option<&Arc<MushafFont>> {
        if let Some(font) = self.fonts.get(&role) {
            return Some(font);
        }
        if matches!(
            role,
            MushafFontRole::DigitalKhattV1 | MushafFontRole::IndoPak
        ) {
            return self.fonts.get(&MushafFontRole::DigitalKhattV2);
        }
        None
    }

    /// Resolves the best available shaping font for `script_variant`.
    ///
    /// Falls back from `DigitalKhattV1` -> `DigitalKhattV2` when only the primary
    /// Digital Khatt font is bundled.
    pub fn font_for_script(&self, script_variant: MushafScript) -> Option<&Arc<MushafFont>> {
        let preferred = MushafFontRole::for_script(script_variant);
        if let Some(font) = self.fonts.get(&preferred) {
            return Some(font);
        }
        if preferred == MushafFontRole::DigitalKhattV1 {
            return self.fonts.get(&MushafFontRole::DigitalKhattV2);
        }
        None
    }

    /// Returns the number of loaded fonts.
    pub fn len(&self) -> usize {
        self.fonts.len()
    }

    /// Returns true if no fonts have been loaded yet.
    pub fn is_empty(&self) -> bool {
        self.fonts.is_empty()
    }
}
