//! Surah catalogue, reading themes, tajweed metadata, rewayat and navigation commands.

use std::cell::Cell;
use std::collections::{HashMap, HashSet};

use bayaan_models::{
    BayaanError, MushafScript, ReadingThemeDef, RewayahId, SurahMeta, VerseKey, all_reading_themes,
};
use bayaan_mushaf::ARABIC_END_OF_AYAH_CHAR;
use bayaan_quran::normalize::parse_navigation_command_with;
use bayaan_quran::{
    NavigationCommand, QuranAnchor, all_rewayat, all_surahs, hizb_anchor, juz_anchor, page_bounds,
    page_for_verse, parse_navigation_command, parse_navigation_command_for_script, rewayah_meta,
    surah,
};

use crate::engine::sort_surahs_into_sections;
use crate::types::{
    FfiNavigationCommand, FfiPageBounds, FfiRewayahMeta, FfiRewayahNavigationCommand,
    FfiSurahListSection, FfiSurahSortMode,
};
use crate::types::{
    FfiTajweedRuleMeta, FfiUnitKey, FfiVerseUnit, canonical_tajweed_rule_definitions,
};

use super::{BayaanEngine, read_lock, read_verse_words_with_script_fallback};

#[uniffi::export]
impl BayaanEngine {
    /// Returns all 114 surahs in canonical Quran order.
    pub fn surahs(&self) -> Vec<SurahMeta> {
        all_surahs().to_vec()
    }

    /// Returns metadata for a single surah (`1..=114`).
    pub fn surah(&self, number: u16) -> Result<SurahMeta, BayaanError> {
        surah(number).cloned()
    }

    /// Returns all 114 surahs grouped/sorted by `Asc` (Juz 1..30), `Desc` (Juz 30..1),
    /// or `Revelation` order.
    pub fn list_surahs_sorted(&self, mode: FfiSurahSortMode) -> Vec<FfiSurahListSection> {
        sort_surahs_into_sections(mode)
    }

    /// Returns metadata for all 8 natively supported Digital Khatt Rewayat.
    pub fn rewayat(&self) -> Vec<FfiRewayahMeta> {
        all_rewayat().iter().map(Into::into).collect()
    }

    /// Returns metadata for a specific [`RewayahId`].
    pub fn rewayah_meta(&self, id: RewayahId) -> FfiRewayahMeta {
        rewayah_meta(id).into()
    }

    /// Returns all 21 canonical Tajweed & Silah rule definitions (20 Hafs-only Tajweed rules +
    /// `silah` `#8A4FFF`, excluding the 5 removed legacy diff rules).
    pub fn tajweed_rule_definitions(&self) -> Vec<FfiTajweedRuleMeta> {
        canonical_tajweed_rule_definitions()
    }

    /// Returns the canonical 14 reading themes (7 light + 7 dark, shared across Reader & Settings).
    pub fn reading_theme_definitions(&self) -> Vec<ReadingThemeDef> {
        all_reading_themes()
    }

    /// Alias for [`Self::reading_theme_definitions`] returning all 14 canonical reading themes.
    pub fn get_reading_themes(&self) -> Vec<ReadingThemeDef> {
        all_reading_themes()
    }

    /// Derives all verse units belonging to `surah` (`1..=114`) in `rewayah`'s own numbering
    /// (including P10 unnumbered Fatiha Basmala handling for Warsh/Qalun/Duri/Susi).
    pub fn rewayah_verse_units_for_surah(
        &self,
        rewayah: RewayahId,
        surah: u16,
    ) -> Result<Vec<FfiVerseUnit>, BayaanError> {
        let index = self.get_or_build_rewayah_units(rewayah, surah)?;
        let units = index.units_of_surah(surah);
        let mut out = Vec::with_capacity(units.len());
        for unit in units {
            let anchor_key = index
                .hafs_anchor(unit)
                .map(|a| a.key.clone())
                .unwrap_or_else(|_| unit.key.clone());
            out.push(FfiVerseUnit::from_unit(unit, anchor_key));
        }
        Ok(out)
    }

    /// Maps one or more Hafs [`VerseKey`] coordinates into the corresponding rewayah-numbered
    /// [`FfiUnitKey`] coordinates in reading order.
    pub fn map_hafs_to_rewayah_units(
        &self,
        rewayah: RewayahId,
        hafs_keys: Vec<VerseKey>,
    ) -> Result<Vec<FfiUnitKey>, BayaanError> {
        let mut by_surah: HashMap<u16, Vec<String>> = HashMap::new();
        let mut surah_order: Vec<u16> = Vec::new();
        for vk in &hafs_keys {
            vk.validate()?;
            if !by_surah.contains_key(&vk.surah) {
                surah_order.push(vk.surah);
            }
            by_surah
                .entry(vk.surah)
                .or_default()
                .push(vk.as_key_string());
        }

        let mut out = Vec::new();
        let mut seen = HashSet::new();
        for s in surah_order {
            let index = self.get_or_build_rewayah_units(rewayah, s)?;
            let keys = by_surah.get(&s).map(Vec::as_slice).unwrap_or(&[]);
            let refs: Vec<&str> = keys.iter().map(String::as_str).collect();
            for unit in index.units_for_hafs_keys(&refs) {
                if seen.insert((unit.surah, unit.ayah)) {
                    out.push(FfiUnitKey {
                        surah: unit.surah,
                        ayah: unit.ayah,
                    });
                }
            }
        }
        Ok(out)
    }

    /// Returns the joined Arabic verse text for `verse_key` in `rewayah`, without ayah markers
    /// ([`Self::get_verse_share_text`] keeps them).
    pub fn get_verse_arabic_text(
        &self,
        rewayah: RewayahId,
        verse_key: VerseKey,
    ) -> Result<String, BayaanError> {
        verse_key.validate()?;
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let words = read_verse_words_with_script_fallback(engine, rewayah, verse_key)?;
        let text = words
            .iter()
            .filter(|w| !w.is_ayah_end)
            // A rewayah's verse can end inside a Hafs verse. Its marker then shares the slot of the
            // word before it, as in Warsh 2:255 (`اُ۬ل۟قَيُّومُ ۝٢٥٣`).
            .filter_map(|w| w.text.split(ARABIC_END_OF_AYAH_CHAR).next())
            .map(str::trim)
            .filter(|text| !text.is_empty())
            .collect::<Vec<_>>()
            .join(" ");
        Ok(text)
    }

    /// Returns the joined Digital Khatt Arabic verse text for `verse_key` in `rewayah`
    /// INCLUDING its rewayah-accurate ayah-end marker token (`is_ayah_end`, e.g. `\u{06DD}٣` in
    /// Hafs or `\u{06DD}٢` in Warsh), for Share Card Studio rendering (`buildShareCardParagraphs.ts`).
    pub fn get_verse_share_text(
        &self,
        rewayah: RewayahId,
        verse_key: VerseKey,
    ) -> Result<String, BayaanError> {
        verse_key.validate()?;
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let words = read_verse_words_with_script_fallback(engine, rewayah, verse_key)?;
        let text = words
            .into_iter()
            .filter(|w| !w.text.trim().is_empty())
            .map(|w| w.text)
            .collect::<Vec<_>>()
            .join(" ");
        Ok(text)
    }

    /// Resolves the 1-based Mushaf page containing `verse_key` in `script`.
    ///
    /// Uses the O(log 604) static `MADANI_PAGE_BOUNDS` lookup directly (zero locks, zero SQLite
    /// queries, zero JSON scans) for all 604-page Madani and QCF editions — verified 100% exact
    /// across all 6,236 verses — falling back to `MushafReader` only for non-Madani scripts.
    pub fn page_for_verse(
        &self,
        script: MushafScript,
        verse_key: VerseKey,
    ) -> Result<u16, BayaanError> {
        verse_key.validate()?;
        if matches!(
            script,
            MushafScript::Madani1405
                | MushafScript::Madani1421
                | MushafScript::Madani1441
                | MushafScript::QcfV1
                | MushafScript::QcfV2
        ) {
            return page_for_verse(script, verse_key);
        }
        let _ = self.ensure_mushaf();
        if let Some(ref engine) = *read_lock(&self.mushaf, "mushaf")?
            && let Ok(page) = engine.page_for_verse(script, verse_key)
        {
            return Ok(page);
        }
        page_for_verse(script, verse_key)
    }

    /// Resolves the starting Mushaf page for `juz` (`1..=30`) in `script`.
    pub fn page_for_juz(&self, juz: u8, script: MushafScript) -> Result<u16, BayaanError> {
        self.page_for_anchor(juz_anchor(juz)?, script)
    }

    /// Resolves the starting Mushaf page for `hizb` (`1..=60`) in `script`.
    pub fn page_for_hizb(&self, hizb: u8, script: MushafScript) -> Result<u16, BayaanError> {
        self.page_for_anchor(hizb_anchor(hizb)?, script)
    }

    /// Returns the first and last verse appearing on `page` for `script`.
    pub fn page_bounds(
        &self,
        script: MushafScript,
        page: u16,
    ) -> Result<FfiPageBounds, BayaanError> {
        page_bounds(script, page).map(Into::into)
    }

    /// Parses free-form multi-language Mushaf navigation input.
    pub fn parse_navigation_command(
        &self,
        input: String,
        script: Option<MushafScript>,
    ) -> Option<FfiNavigationCommand> {
        let parsed = match script {
            Some(s) => parse_navigation_command_for_script(&input, s),
            None => parse_navigation_command(&input),
        };
        parsed.map(Into::into)
    }

    /// [`Self::parse_navigation_command`] for a reader showing `rewayah`: a typed surah and ayah
    /// name that rewayah's own verse, and there is no result for a verse it does not have (or,
    /// outside Hafs, while its verses cannot be read).
    ///
    /// `AyahInCurrentSurah` carries the number as typed. To resolve it outside Hafs, pass
    /// `"surah:ayah"` back here.
    pub fn parse_navigation_command_for_rewayah(
        &self,
        input: String,
        script: Option<MushafScript>,
        rewayah: RewayahId,
    ) -> Option<FfiRewayahNavigationCommand> {
        if rewayah == RewayahId::Hafs {
            let command = self.parse_navigation_command(input, script)?;
            let rewayah_verse = match command {
                FfiNavigationCommand::Verse { verse_key } => Some(FfiUnitKey {
                    surah: verse_key.surah,
                    ayah: verse_key.ayah,
                }),
                _ => None,
            };
            return Some(FfiRewayahNavigationCommand {
                command,
                rewayah_verse,
            });
        }

        let typed = Cell::new(None);
        let verse_at = |surah: u16, ayah: u16| {
            let index = self.get_or_build_rewayah_units(rewayah, surah).ok()?;
            let unit = index.unit_by_ref(surah, ayah)?;
            let anchor = index.hafs_anchor(unit).ok()?;
            let key = VerseKey::new(anchor.surah, anchor.ayah).ok()?;
            typed.set(Some(FfiUnitKey { surah, ayah }));
            Some(key)
        };
        let command = parse_navigation_command_with(&input, script, &verse_at)?;
        // A verse nickname is a Hafs key that no typed number went into.
        let rewayah_verse = typed.get().or_else(|| {
            let NavigationCommand::Verse(key) = command else {
                return None;
            };
            let index = self.get_or_build_rewayah_units(rewayah, key.surah).ok()?;
            let unit = index.unit_for_anchor(&key.as_key_string())?;
            Some(FfiUnitKey {
                surah: unit.surah,
                ayah: unit.ayah,
            })
        });
        Some(FfiRewayahNavigationCommand {
            command: command.into(),
            rewayah_verse,
        })
    }
}

impl BayaanEngine {
    fn page_for_anchor(
        &self,
        anchor: QuranAnchor,
        script: MushafScript,
    ) -> Result<u16, BayaanError> {
        if matches!(
            script,
            MushafScript::Madani1405
                | MushafScript::Madani1421
                | MushafScript::Madani1441
                | MushafScript::QcfV1
                | MushafScript::QcfV2
        ) {
            return Ok(anchor.madani_page);
        }
        self.page_for_verse(script, anchor.verse)
    }
}
