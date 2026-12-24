//! Which layout and words database a script and rewayah read from.

use bayaan_models::{BayaanError, BayaanResult, MushafScript, RewayahId};
use std::path::{Path, PathBuf};

/// Mushaf 1440 (`QcfV2`) is drawn from `qcf-pages.json`, the 1441H print. The layout databases
/// hold the 1421H print, which breaks 375 pages differently and puts 18 surah titles on another
/// page, so callers use them only when the JSON is not staged.
pub(super) fn uses_qcf_json_layout(script: MushafScript) -> bool {
    matches!(script, MushafScript::Madani1441 | MushafScript::QcfV2)
}

pub(super) fn resolve_layout_db_path(root: &Path, script: MushafScript) -> BayaanResult<PathBuf> {
    let candidates: Vec<PathBuf> = match script {
        MushafScript::Madani1405
        | MushafScript::Madani1421
        | MushafScript::Madani1441
        | MushafScript::IndoPak => vec![
            root.join("digitalkhatt").join("digital-khatt-15-lines.db"),
            root.join("legacy").join("mushaf_layout.db"),
        ],
        MushafScript::QcfV1 | MushafScript::QcfV2 => vec![
            root.join("qcf").join("qpc-mushaf-layout.db"),
            root.join("legacy").join("mushaf_layout.db"),
        ],
    };

    candidates
        .into_iter()
        .find(|p| p.is_file())
        .ok_or_else(|| BayaanError::NotFound {
            entity: format!("layout database for {script:?}"),
            key: root.display().to_string(),
        })
}

pub(super) fn resolve_words_db_path(
    root: &Path,
    script: MushafScript,
    rewayah: RewayahId,
) -> BayaanResult<PathBuf> {
    // Every script reads the Digital Khatt words, which share word ids with the QCF layouts.
    // `qpc-quran-script.db` holds page-font glyph codes, not Arabic text, so it must never
    // supply `MushafWord::text`. QCF glyphs are drawn from `QcfPagesIndex` instead.
    let path = root.join("digitalkhatt").join(rewayah.words_db_filename());
    if path.is_file() {
        Ok(path)
    } else {
        Err(BayaanError::NotFound {
            entity: format!("words database for {script:?}/{rewayah:?}"),
            key: root.display().to_string(),
        })
    }
}
