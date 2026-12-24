//! Verse transliteration, from the catalogue the RN app shows (`data/transliteration.json`).

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use bayaan_models::{BayaanError, VerseKey};
use serde::Deserialize;

use super::{BayaanEngine, lock_state, read_lock};

#[derive(Deserialize)]
struct Entry {
    #[serde(default)]
    t: String,
}

type Catalog = HashMap<String, Entry>;

/// The parsed catalogue and the file it came from. Parsed on first use, because it holds all 6,236
/// verses and most sessions never show it.
static CATALOG: Mutex<Option<(PathBuf, Arc<Catalog>)>> = Mutex::new(None);

fn catalog(path: &Path) -> Result<Arc<Catalog>, BayaanError> {
    let mut cached = lock_state(&CATALOG, "transliteration")?;
    if let Some((from, catalog)) = cached.as_ref()
        && from == path
    {
        return Ok(Arc::clone(catalog));
    }
    let json = std::fs::read(path).map_err(|e| BayaanError::IoError {
        message: format!("failed to read '{}': {e}", path.display()),
    })?;
    let parsed: Arc<Catalog> =
        Arc::new(
            serde_json::from_slice(&json).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse '{}': {e}", path.display()),
            })?,
        );
    *cached = Some((path.to_owned(), Arc::clone(&parsed)));
    Ok(parsed)
}

fn without_tags(markup: &str) -> String {
    let mut in_tag = false;
    markup
        .chars()
        .filter(|&c| {
            let keep = !in_tag && c != '<';
            in_tag = if in_tag { c != '>' } else { c == '<' };
            keep
        })
        .collect()
}

#[uniffi::export]
impl BayaanEngine {
    /// The Latin transliteration of `verse_key` as plain text, for copying and for text that cannot
    /// be styled.
    pub fn get_verse_transliteration(&self, verse_key: VerseKey) -> Result<String, BayaanError> {
        Ok(without_tags(
            &self.get_verse_transliteration_markup(verse_key)?,
        ))
    }

    /// The transliteration with the marks the RN app draws (`FormattedTextRenderer`): `<u>` under
    /// long vowels and emphatic letters, `<b>` or `<strong>` on letters that are not read, `<i>`.
    /// Built from the word-by-word database, without marks, where the catalogue is not bundled.
    pub fn get_verse_transliteration_markup(
        &self,
        verse_key: VerseKey,
    ) -> Result<String, BayaanError> {
        verse_key.validate()?;
        let path = self
            .snapshot_asset_paths()?
            .and_then(|paths| paths.transliteration_json);
        if let Some(path) = path
            && let Some(entry) = catalog(&path)?.get(&verse_key.as_key_string())
            && !entry.t.trim().is_empty()
        {
            return Ok(entry.t.trim().to_owned());
        }
        self.ensure_wbw()?;
        let guard = read_lock(&self.wbw, "wbw")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "wbw-en.db".to_owned(),
        })?;
        db.verse_transliteration(verse_key)
    }
}
