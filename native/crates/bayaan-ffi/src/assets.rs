//! Unified asset directory discovery supporting both canonical `bayaan_data/`
//! (`databases/`, `fonts/`, `locales/`, `data/`) and legacy `assets-linked/`
//! (`mushaf/`, `db/`, `wbw/`, `locales/i18n-locales/`, `catalogs/`) layouts.

use std::collections::HashSet;
use std::fs::File;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use bayaan_content::{AdhkarEngine, ReciterCatalog, TafseerEngine, TranslationEngine};
use bayaan_db::WordStudyPaths;
use bayaan_models::{BayaanError, BayaanResult};
use bayaan_mushaf::{MemoryTier, MushafEngine, MushafFontRole};
use serde::Deserialize;
use serde_json::Value;

use crate::types::BayaanEngineConfig;

/// Resolved asset file and directory paths discovered from either `bayaan_data/`
/// or legacy `assets-linked/` layouts.
#[derive(Debug, Clone, Default)]
pub struct ResolvedAssetPaths {
    pub mushaf_dir: Option<PathBuf>,
    pub font_dirs: Vec<PathBuf>,
    pub qpc_tajweed_json: Option<PathBuf>,
    pub qcf_pages_json: Option<PathBuf>,
    pub locales_dir: Option<PathBuf>,
    pub search_db: Option<PathBuf>,
    pub search_text_db: Option<PathBuf>,
    pub irab_db: Option<PathBuf>,
    pub word_study_paths: Option<WordStudyPaths>,
    pub wbw_base_db: Option<PathBuf>,
    pub wbw_overlay_dir: Option<PathBuf>,
    pub timestamps_db: Option<PathBuf>,
    pub adhkar_json: Option<PathBuf>,
    pub adhkar_db: Option<PathBuf>,
    pub reciters_fallback_json: Option<PathBuf>,
    /// The list the last completed API sync saved. It lives next to the user database, because on
    /// iOS the asset root is the read-only app bundle. `None` without a user directory, and while
    /// the killswitch holds the app on the bundled list.
    pub reciters_cache_json: Option<PathBuf>,
    pub rewayat_slugs_json: Option<PathBuf>,
    pub transliteration_json: Option<PathBuf>,
    pub saheeh_json: Option<PathBuf>,
    pub clear_quran_json: Option<PathBuf>,
    pub ibn_kathir_json: Option<PathBuf>,
}

impl ResolvedAssetPaths {
    /// Discovers all available Bayaan assets under `root`, supporting both:
    /// - `bayaan_data/`: `databases/`, `fonts/`, `locales/`, `data/`
    /// - `assets-linked/`: `mushaf/`, `db/`, `wbw/`, `locales/i18n-locales/`, `catalogs/`
    pub fn discover(root: &Path) -> Self {
        let mut out = Self::default();
        if !root.is_dir() {
            return out;
        }

        // 1. Mushaf DB root
        out.mushaf_dir = first_existing_dir(&[
            root.join("databases").join("mushaf"),
            root.join("mushaf"),
            root.to_path_buf(),
        ])
        .filter(|p| {
            p != root
                || p.join("digitalkhatt").is_dir()
                || p.join("qcf").is_dir()
                || p.join("indopak").is_dir()
        });

        // 2. Font directories
        for candidate in [
            root.join("fonts"),
            root.join("mushaf"),
            root.join("databases").join("mushaf"),
            root.to_path_buf(),
        ] {
            if candidate.is_dir() && !out.font_dirs.contains(&candidate) {
                out.font_dirs.push(candidate);
            }
        }

        // 3. Locales root (`locales/i18n-locales` legacy vs `locales/` canonical)
        out.locales_dir = first_existing_dir(&[
            root.join("locales").join("i18n-locales"),
            root.join("locales"),
        ]);

        // 4. SQLite databases (`databases/` canonical vs `db/` legacy)
        let db_candidates = [root.join("databases"), root.join("db"), root.to_path_buf()];
        out.search_db = find_file_in_dirs(&db_candidates, &["quran-search-v1.db"]);
        out.search_text_db = discover_search_text_db(root, out.mushaf_dir.as_deref());
        out.irab_db = find_file_in_dirs(&db_candidates, &["irab-v2.db"]);
        out.timestamps_db = find_file_in_dirs(&db_candidates, &["timestamps.db"]);
        out.adhkar_db = find_file_in_dirs(&db_candidates, &["adhkar.db"]);

        let ws = WordStudyPaths {
            gharib: find_file_in_dirs(&db_candidates, &["gharib-v1.db"]),
            rasm: find_file_in_dirs(&db_candidates, &["rasm-v1.db"]),
            matching_ayah: find_file_in_dirs(&db_candidates, &["matching-ayah.db"]),
            mutashabihat: find_file_in_dirs(&db_candidates, &["mutashabihat.db"]),
            ayah_themes: find_file_in_dirs(&db_candidates, &["ayah-themes.db"]),
        };
        if ws.gharib.is_some()
            || ws.rasm.is_some()
            || ws.matching_ayah.is_some()
            || ws.mutashabihat.is_some()
            || ws.ayah_themes.is_some()
        {
            out.word_study_paths = Some(ws);
        }

        // 5. WBW base DB (`databases/wbw/wbw-en.db` vs `wbw/wbw-en.db`)
        out.wbw_base_db = first_existing_file(&[
            root.join("databases").join("wbw").join("wbw-en.db"),
            root.join("wbw").join("wbw-en.db"),
            root.join("databases").join("wbw-en.db"),
            root.join("db").join("wbw-en.db"),
        ]);
        out.wbw_overlay_dir = first_existing_dir(&[
            root.join("wbw_overlays"),
            root.join("databases").join("wbw"),
            root.join("wbw"),
        ]);

        // 6. Data & JSON catalogs (`data/` canonical vs `catalogs/` legacy)
        let data_candidates = [
            root.join("data"),
            root.join("catalogs"),
            root.join("mushaf").join("legacy"),
            root.to_path_buf(),
        ];
        out.adhkar_json = find_file_in_dirs(&data_candidates, &["adhkar.json"]);
        out.reciters_fallback_json =
            find_file_in_dirs(&data_candidates, &["reciters-fallback.json"]);
        // Android saves its downloaded list here.
        out.reciters_cache_json = find_file_in_dirs(&data_candidates, &["reciters_cache.json"]);
        out.rewayat_slugs_json = find_file_in_dirs(&data_candidates, &["rewayat-slugs.json"]);
        out.transliteration_json = find_file_in_dirs(&data_candidates, &["transliteration.json"]);
        out.saheeh_json = find_file_in_dirs(
            &data_candidates,
            &[
                "SaheehInternational.translation-with-footnote-tags.json",
                "saheeh.json",
            ],
        );
        out.clear_quran_json = find_file_in_dirs(
            &data_candidates,
            &["clear-quran-translation.json", "clear-quran.json"],
        );
        out.ibn_kathir_json =
            find_file_in_dirs(&data_candidates, &["ibn-kathir-tafseer-compact.json"]);
        out.qpc_tajweed_json = find_file_in_dirs(
            &data_candidates,
            &[
                "qpc-hafs-tajweed.json",
                "QPC Hafs Tajweed 2.json",
                "qpc-tajweed.json",
            ],
        );
        out.qcf_pages_json = first_existing_file(&[
            root.join("databases")
                .join("mushaf")
                .join("qcf")
                .join("qcf-pages.json"),
            root.join("mushaf").join("qcf").join("qcf-pages.json"),
            root.join("qcf").join("qcf-pages.json"),
            root.join("data").join("qcf-pages.json"),
            root.join("qcf-pages.json"),
        ]);

        out
    }

    /// Merges explicit overrides from [`BayaanEngineConfig`] with auto-discovered
    /// sibling assets from `mushaf_dir` / `word_study_dir` / `locales_dir` parents.
    pub fn from_config(config: &BayaanEngineConfig) -> Self {
        let mut inferred_roots: Vec<PathBuf> = Vec::new();
        if let Some(p) = config.mushaf_dir.as_deref().map(Path::new)
            && let Some(parent) = p.parent()
        {
            inferred_roots.push(parent.to_path_buf());
            // Handle canonical `<root>/databases/mushaf`
            if parent.file_name().is_some_and(|n| n == "databases")
                && let Some(grandparent) = parent.parent()
            {
                inferred_roots.push(grandparent.to_path_buf());
            }
        }
        if let Some(p) = config.word_study_dir.as_deref().map(Path::new)
            && let Some(parent) = p.parent()
        {
            inferred_roots.push(parent.to_path_buf());
        }
        if let Some(p) = config.locales_dir.as_deref().map(Path::new)
            && let Some(parent) = p.parent()
        {
            inferred_roots.push(parent.to_path_buf());
        }

        let mut merged = inferred_roots
            .into_iter()
            .find(|r| r.is_dir())
            .map(|r| Self::discover(&r))
            .unwrap_or_default();

        // Explicit config paths always take precedence over discovered paths.
        if let Some(dir) = &config.mushaf_dir {
            let p = PathBuf::from(dir);
            if let Some(text_db) = find_search_text_db_in_mushaf_dir(&p) {
                merged.search_text_db = Some(text_db);
            }
            merged.mushaf_dir = Some(p.clone());
            if !merged.font_dirs.contains(&p) {
                merged.font_dirs.insert(0, p);
            }
        }
        if let Some(dir) = &config.locales_dir {
            merged.locales_dir = Some(PathBuf::from(dir));
        }
        if let Some(path) = &config.search_db_path {
            merged.search_db = Some(PathBuf::from(path));
        }
        if let Some(path) = &config.search_text_db_path {
            merged.search_text_db = Some(PathBuf::from(path));
        } else if merged.search_text_db.is_none()
            && let Some(search_db) = &merged.search_db
            && let Some(parent) = search_db.parent()
        {
            merged.search_text_db = discover_search_text_db_near_search_db(parent);
        }
        if let Some(path) = &config.irab_db_path {
            merged.irab_db = Some(PathBuf::from(path));
        }
        if let Some(ws) = config.resolved_word_study_paths() {
            merged.word_study_paths = Some(ws);
        }
        if let Some(path) = &config.wbw_base_db_path {
            merged.wbw_base_db = Some(PathBuf::from(path));
        }
        if let Some(dir) = &config.wbw_overlay_dir {
            merged.wbw_overlay_dir = Some(PathBuf::from(dir));
        }
        if let Some(path) = &config.timestamps_db_path {
            merged.timestamps_db = Some(PathBuf::from(path));
        }

        merged
    }
}

/// Loads all recognized OpenType/TrueType Mushaf fonts from `dir` (supporting both
/// nested `digitalkhatt/`, `indopak/`, `legacy/` layouts and flat `fonts/` staging).
pub(crate) fn load_mushaf_fonts_from_dir(engine: &mut MushafEngine, dir: &Path) -> usize {
    if !dir.is_dir() {
        return 0;
    }
    let before = engine.fonts().len();
    let _ = engine.load_fonts_from_assets_dir(dir);

    let flat_fallbacks: &[(MushafFontRole, &[&str])] = &[
        (
            MushafFontRole::DigitalKhattV2,
            &["DigitalKhattFont.otf", "DigitalKhattV2.otf"],
        ),
        (
            MushafFontRole::DigitalKhattV1,
            &["DigitalKhattQuranicV1.otf"],
        ),
        (MushafFontRole::IndoPak, &["DigitalKhattIndoPak.otf"]),
        (MushafFontRole::QuranCommon, &["quran-common.ttf"]),
        (MushafFontRole::SurahNameQcf, &["surah-name-qcf.ttf"]),
        (MushafFontRole::SurahNameV4, &["surah-name-v4.ttf"]),
    ];

    for &(role, files) in flat_fallbacks {
        if engine.fonts().get(role).is_some() {
            continue;
        }
        for file in files {
            let candidate = dir.join(file);
            if candidate.is_file() && engine.load_font_file(role, &candidate).is_ok() {
                break;
            }
        }
    }

    engine.fonts().len().saturating_sub(before)
}

/// Opens a [`MushafEngine`] from `paths` and loads discovered HarfBuzz fonts & QPC Tajweed JSON.
/// Returns `(engine, fonts_loaded_count, qpc_tajweed_loaded)`.
pub(crate) fn open_mushaf_from_paths(
    paths: &ResolvedAssetPaths,
    memory_tier: MemoryTier,
) -> bayaan_models::BayaanResult<(Option<MushafEngine>, u32, bool)> {
    let mut mushaf = match &paths.mushaf_dir {
        Some(dir) if dir.is_dir() => Some(MushafEngine::open_assets_dir_with_qcf_pages(
            dir,
            paths.qcf_pages_json.as_deref(),
            memory_tier,
        )?),
        _ => None,
    };
    let mut fonts_loaded = 0u32;
    let mut qpc_loaded = false;
    if let Some(ref mut m) = mushaf {
        for font_dir in &paths.font_dirs {
            fonts_loaded =
                fonts_loaded.saturating_add(load_mushaf_fonts_from_dir(m, font_dir) as u32);
        }
        if let Some(ref qpc_path) = paths.qpc_tajweed_json
            && qpc_path.is_file()
            && m.load_qpc_tajweed_file(qpc_path).is_ok()
        {
            qpc_loaded = true;
        }
    }
    Ok((mushaf, fonts_loaded, qpc_loaded))
}

/// Loads Adhkar from `adhkar.json` first (verifying v9 SHA-256 when matching production
/// `ADHKAR_DATA_SHA256_V9`, falling back to unverified parse for synthetic fixtures),
/// then falling back to `adhkar.db`.
pub(crate) fn load_adhkar_from_paths(paths: &ResolvedAssetPaths) -> Option<AdhkarEngine> {
    if let Some(ref json_path) = paths.adhkar_json
        && json_path.is_file()
    {
        if let Ok(engine) = AdhkarEngine::from_json_file_verified_v9(json_path) {
            return Some(engine);
        }
        if let Ok(engine) = AdhkarEngine::from_json_file(json_path) {
            return Some(engine);
        }
    }
    if let Some(ref db_path) = paths.adhkar_db
        && db_path.is_file()
        && let Ok(engine) = AdhkarEngine::from_sqlite(db_path)
    {
        return Some(engine);
    }
    None
}

/// Where a completed API sync saves its reciter list.
pub(crate) fn reciters_cache_path(content_db_dir: Option<&Path>) -> Option<PathBuf> {
    content_db_dir.map(|dir| dir.join("reciters_cache.json"))
}

/// The saved reciter list to start from: the one of [`reciters_cache_path`], else `beside_assets`,
/// which Android writes itself.
pub(crate) fn saved_reciters_cache(
    content_db_dir: Option<&Path>,
    beside_assets: Option<PathBuf>,
) -> Option<PathBuf> {
    reciters_cache_path(content_db_dir)
        .filter(|own| own.is_file())
        .or(beside_assets)
}

/// Loads the list the last completed API sync saved, else the bundled `reciters-fallback.json`
/// (`services/dataService.ts` `loadReciters`).
///
/// The saved list stands on its own. Merged over the bundled one, a reciter that the backend
/// withdrew would come back at every launch.
pub(crate) fn load_reciters_from_paths(paths: &ResolvedAssetPaths) -> Option<ReciterCatalog> {
    paths
        .reciters_cache_json
        .as_deref()
        .and_then(|cache| read_saved_reciters(cache, paths))
        .or_else(|| load_bundled_fallback_reciters_from_paths(paths))
}

/// The list saved at `cache`, unless it is missing, damaged or empty.
fn read_saved_reciters(cache: &Path, paths: &ResolvedAssetPaths) -> Option<ReciterCatalog> {
    let json = std::fs::read_to_string(cache).ok()?;
    // `save_reciters_cache` writes a bare list. A saved API response has an envelope.
    reciters_from_api_list(&json, paths)
        .or_else(|_| {
            let list = join_reciters_api_pages(&[json])?;
            reciters_from_api_list(&list, paths)
        })
        .ok()
        .filter(|catalog| !catalog.is_empty())
}

/// Whether a downloaded list is on disk for a later launch to start from.
pub(crate) fn has_saved_reciters(
    content_db_dir: Option<&Path>,
    paths: &ResolvedAssetPaths,
) -> bool {
    [
        reciters_cache_path(content_db_dir),
        paths.reciters_cache_json.clone(),
        // Android can write its copy after the engine has looked for one.
        paths
            .reciters_fallback_json
            .as_ref()
            .map(|bundled| bundled.with_file_name("reciters_cache.json")),
    ]
    .into_iter()
    .flatten()
    .any(|cache| read_saved_reciters(&cache, paths).is_some())
}

/// One page of `/v1/reciters`, or a versioned catalogue file, which is a bare list.
#[derive(Deserialize)]
#[serde(untagged)]
enum RecitersPage {
    List(Vec<Value>),
    Envelope { data: Vec<Value> },
}

/// Joins the pages of one API sync into a single JSON list. A reciter that moved to the next page
/// while the pages were being fetched appears on both, and is kept once.
pub(crate) fn join_reciters_api_pages(pages: &[String]) -> BayaanResult<String> {
    let invalid = |e: serde_json::Error| BayaanError::SerializationError {
        message: format!("failed to parse reciters page: {e}"),
    };
    let mut seen = HashSet::new();
    let mut reciters = Vec::new();
    for page in pages {
        let (RecitersPage::List(rows) | RecitersPage::Envelope { data: rows }) =
            serde_json::from_str(page).map_err(invalid)?;
        reciters.extend(rows.into_iter().filter(|row| {
            let id = row.get("id").and_then(Value::as_str);
            id.is_none_or(|id| seen.insert(id.to_owned()))
        }));
    }
    serde_json::to_string(&reciters).map_err(invalid)
}

/// Builds the catalogue from a list made by [`join_reciters_api_pages`].
pub(crate) fn reciters_from_api_list(
    list: &str,
    paths: &ResolvedAssetPaths,
) -> BayaanResult<ReciterCatalog> {
    let slugs = paths
        .rewayat_slugs_json
        .as_ref()
        .and_then(|path| std::fs::read_to_string(path).ok());
    ReciterCatalog::from_json_str(list, slugs.as_deref())
}

/// Saves a synced list at `path`. The previous one stays in place until the new one is complete on
/// disk, so an app killed half-way through still starts from a whole catalogue.
pub(crate) fn save_reciters_cache(path: &Path, list: &str) -> BayaanResult<()> {
    // Two saves must not write the same temporary file at once.
    static SAVING: Mutex<()> = Mutex::new(());
    let _saving = SAVING.lock();

    // Not `.part`: on Android this directory is swept for abandoned downloads.
    let staged = path.with_extension("json.tmp");
    File::create(&staged)
        .and_then(|mut file| {
            file.write_all(list.as_bytes())?;
            file.sync_all()
        })
        .and_then(|()| std::fs::rename(&staged, path))
        .map_err(|e| BayaanError::IoError {
            message: format!("failed to save reciters '{}': {e}", path.display()),
        })
}

/// Loads strictly the bundled `reciters-fallback.json` (+ optional `rewayat-slugs.json`), whatever
/// `reciters_cache.json` holds: the catalogue before the first API sync, and while the remote
/// killswitch (`{"useBackendApi": false}`) is active (`F-CT-01`).
pub(crate) fn load_bundled_fallback_reciters_from_paths(
    paths: &ResolvedAssetPaths,
) -> Option<ReciterCatalog> {
    let fallback = paths.reciters_fallback_json.as_ref()?;
    if !fallback.is_file() {
        return None;
    }
    ReciterCatalog::from_json_files(fallback, paths.rewayat_slugs_json.as_deref()).ok()
}

/// Auto-imports bundled English translations (`saheeh`, `clear-quran`) if present on disk
/// and not installed in `engine` from the same file yet. Returns the count of imported editions.
pub(crate) fn import_bundled_translations(
    engine: &TranslationEngine,
    paths: &ResolvedAssetPaths,
    now_ms: i64,
) -> u32 {
    let mut imported = 0u32;
    if let Some(ref p) = paths.saheeh_json
        && p.is_file()
        && engine.import_saheeh_if_changed(p, now_ms).unwrap_or(false)
    {
        imported += 1;
    }
    if let Some(ref p) = paths.clear_quran_json
        && p.is_file()
        && engine
            .import_clear_quran_if_changed(p, now_ms)
            .unwrap_or(false)
    {
        imported += 1;
    }
    imported
}

/// Auto-imports bundled Ibn Kathir Abridged (`"169"`) if present on disk and not
/// installed in `engine` from the same file yet. Returns the count of imported editions.
pub(crate) fn import_bundled_tafaseer(
    engine: &TafseerEngine,
    paths: &ResolvedAssetPaths,
    now_ms: i64,
) -> u32 {
    if let Some(ref p) = paths.ibn_kathir_json
        && p.is_file()
        && engine
            .import_bundled_ibn_kathir_if_changed(p, now_ms)
            .unwrap_or(false)
    {
        return 1;
    }
    0
}

fn discover_search_text_db(root: &Path, mushaf_dir: Option<&Path>) -> Option<PathBuf> {
    if let Some(dir) = mushaf_dir
        && let Some(found) = find_search_text_db_in_mushaf_dir(dir)
    {
        return Some(found);
    }
    first_non_empty_file(&[
        root.join("databases")
            .join("mushaf")
            .join("digitalkhatt")
            .join("digital-khatt-v2.db"),
        root.join("mushaf")
            .join("digitalkhatt")
            .join("digital-khatt-v2.db"),
        root.join("digitalkhatt").join("digital-khatt-v2.db"),
        root.join("databases").join("digital-khatt-v2.db"),
        root.join("db").join("digital-khatt-v2.db"),
        root.join("digital-khatt-v2.db"),
    ])
}

fn find_search_text_db_in_mushaf_dir(mushaf_dir: &Path) -> Option<PathBuf> {
    first_non_empty_file(&[
        mushaf_dir.join("digitalkhatt").join("digital-khatt-v2.db"),
        mushaf_dir.join("digital-khatt-v2.db"),
    ])
}

fn discover_search_text_db_near_search_db(search_db_parent: &Path) -> Option<PathBuf> {
    if let Some(found) = discover_search_text_db(search_db_parent, None) {
        return Some(found);
    }
    if search_db_parent
        .file_name()
        .is_some_and(|n| n == "databases" || n == "db")
        && let Some(grandparent) = search_db_parent.parent()
    {
        return discover_search_text_db(grandparent, None);
    }
    None
}

fn first_existing_dir(candidates: &[PathBuf]) -> Option<PathBuf> {
    candidates.iter().find(|p| p.is_dir()).cloned()
}

fn first_existing_file(candidates: &[PathBuf]) -> Option<PathBuf> {
    candidates.iter().find(|p| p.is_file()).cloned()
}

fn first_non_empty_file(candidates: &[PathBuf]) -> Option<PathBuf> {
    candidates
        .iter()
        .find(|p| p.is_file() && std::fs::metadata(p).is_ok_and(|m| m.len() > 0))
        .cloned()
}

fn find_file_in_dirs(dirs: &[PathBuf], names: &[&str]) -> Option<PathBuf> {
    for dir in dirs {
        if !dir.is_dir() {
            continue;
        }
        for name in names {
            let candidate = dir.join(name);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }
    None
}
