//! Saved verses and shared text in a rewayah's own verse numbering.

use std::collections::BTreeMap;

use bayaan_models::{BayaanError, RewayahId};
use bayaan_quran::verse_units::{format_unit_range_label, parse_anchor_key, parse_unit_key};

use super::BayaanEngine;

/// How a saved bookmark, highlight or note reads in the rewayah it was saved in.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSavedVerse {
    /// Its verses in that rewayah's own numbering (`"2:5"`), in reading order. Empty when no
    /// verse of the rewayah names it, as for the unnumbered basmala of al-Fatiha.
    pub unit_keys: Vec<String>,
    /// `"2:5"`, `"2:5-7"` or `"2:286 - 3:2"`. A Hafs reference (`"Hafs 1:1"`) when `unit_keys`
    /// is empty.
    pub label: String,
    /// The verses' own text, each ending with its verse marker. Empty when `unit_keys` is empty.
    pub text: String,
}

#[uniffi::export]
impl BayaanEngine {
    /// Arabic text of each verse in `unit_keys` (`"S:A"` in `rewayah`'s own numbering): exactly
    /// that verse's words, ending with its own verse marker.
    pub fn get_verse_unit_texts(
        &self,
        rewayah: RewayahId,
        unit_keys: Vec<String>,
    ) -> Result<Vec<String>, BayaanError> {
        unit_keys
            .into_iter()
            .map(|key| {
                let parsed = parse_unit_key(&key).ok_or_else(|| BayaanError::InvalidArgument {
                    message: format!("invalid verse unit key: {key}"),
                })?;
                let units = self.get_or_build_rewayah_units(rewayah, parsed.surah)?;
                let unit = units
                    .unit_by_key(&key)
                    .ok_or_else(|| BayaanError::NotFound {
                        entity: "VerseUnit".to_owned(),
                        key: key.clone(),
                    })?;
                units.unit_text(unit)
            })
            .collect()
    }

    /// Describes a saved row in the rewayah it was saved in. `verse_keys` are the row's storage
    /// anchors (`"S:A"` or `"S:A:W"`, Hafs numbering): one for a bookmark or highlight, several
    /// for a note.
    pub fn describe_saved_verse(
        &self,
        rewayah: RewayahId,
        verse_keys: Vec<String>,
    ) -> Result<FfiSavedVerse, BayaanError> {
        let anchors: Vec<_> = verse_keys
            .iter()
            .filter_map(|key| parse_anchor_key(key).map(|anchor| (key, anchor)))
            .collect();

        let mut verses = BTreeMap::new();
        for (key, anchor) in &anchors {
            let units = self.get_or_build_rewayah_units(rewayah, anchor.surah)?;
            for unit in units.units_for_stored_key(key) {
                verses.insert((unit.surah, unit.ayah), units.unit_text(unit)?);
            }
        }

        if let (Some((&first, _)), Some((&last, _))) =
            (verses.first_key_value(), verses.last_key_value())
        {
            return Ok(FfiSavedVerse {
                unit_keys: verses.keys().map(|(s, a)| format!("{s}:{a}")).collect(),
                label: format_unit_range_label(first.0, first.1, last.0, last.1),
                text: verses.into_values().collect::<Vec<_>>().join(" "),
            });
        }

        let label = match (anchors.first(), anchors.last()) {
            (Some((_, first)), Some((_, last))) => {
                let range = format_unit_range_label(first.surah, first.ayah, last.surah, last.ayah);
                format!("Hafs {range}")
            }
            _ => String::new(),
        };
        Ok(FfiSavedVerse {
            unit_keys: Vec::new(),
            label,
            text: String::new(),
        })
    }
}
