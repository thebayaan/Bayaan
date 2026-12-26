//! Regression tests for RC-09: Quran search hits must carry real Arabic verse snippets
//! instead of `snippet: None` (which caused iOS to fall back to displaying raw `"2:255"`).

#![deny(clippy::unwrap_used)]

use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use bayaan_db::{QuranPosting, encode_postings, pack_posting};
use bayaan_ffi::assets::ResolvedAssetPaths;
use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiMemoryTier, FfiQuranSearchOutcome, default_engine_config,
};
use bayaan_models::{LanguageCode, SearchQuery, SearchQueryKind, VerseKey};
use rusqlite::Connection;

struct TempDirGuard {
    path: PathBuf,
}

impl TempDirGuard {
    fn new(label: &str) -> Self {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = std::env::temp_dir().join(format!(
            "bayaan_rc09_{label}_{}_{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).expect("create temp test directory");
        Self { path: dir }
    }

    fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

fn workspace_root() -> PathBuf {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    manifest
        .parent()
        .and_then(Path::parent)
        .expect("workspace root")
        .to_path_buf()
}

fn create_synthetic_search_db(path: &Path) {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).expect("mkdir search db parent");
    }
    let conn = Connection::open(path).expect("create synthetic quran-search-v1.db");
    conn.execute_batch(
        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
         CREATE TABLE forms (form TEXT PRIMARY KEY, postings TEXT NOT NULL, whole INTEGER NOT NULL) WITHOUT ROWID;
         CREATE TABLE roots (id INTEGER PRIMARY KEY, root TEXT NOT NULL UNIQUE, words INTEGER NOT NULL, ayahs INTEGER NOT NULL);
         CREATE TABLE lemmas (id INTEGER PRIMARY KEY, root_id INTEGER NOT NULL, lemma TEXT, words INTEGER NOT NULL, ayahs INTEGER NOT NULL, postings TEXT NOT NULL);
         INSERT INTO meta VALUES ('format','2'),('normalizer','3'),('complete','1'),('verses','6236'),('words','7'),('forms','7'),('roots','0'),('lemmas','0');",
    )
    .expect("create search schema");

    let verse_index = VerseKey {
        surah: 2,
        ayah: 255,
    }
    .to_verse_index()
    .expect("2:255 verse index");

    let tokens = ["الله", "لا", "اله", "الا", "هو", "الحي", "القيوم"];
    for (idx, token) in tokens.iter().enumerate() {
        let posting = pack_posting(QuranPosting {
            verse_index,
            position: u16::try_from(idx + 1).expect("position fits u16"),
            tier: 3,
            has_hamza: false,
            rasm_only: false,
        })
        .expect("pack posting");
        conn.execute(
            "INSERT INTO forms VALUES (?1, ?2, 0)",
            (
                *token,
                encode_postings(&[posting]).expect("encode postings"),
            ),
        )
        .expect("insert form");
    }
}

fn create_synthetic_words_db(path: &Path) {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).expect("mkdir words db parent");
    }
    let conn = Connection::open(path).expect("create synthetic digital-khatt-v2.db");
    conn.execute_batch(
        "CREATE TABLE words (
            id INTEGER PRIMARY KEY,
            location TEXT,
            surah INTEGER,
            ayah INTEGER,
            word INTEGER,
            text TEXT
         );",
    )
    .expect("create words schema");

    let words = [
        (1, "2:255:1", "ٱللَّهُ"),
        (2, "2:255:2", "لَآ"),
        (3, "2:255:3", "إِلَٰهَ"),
        (4, "2:255:4", "إِلَّا"),
        (5, "2:255:5", "هُوَ"),
        (6, "2:255:6", "ٱلْحَيُّ"),
        (7, "2:255:7", "ٱلْقَيُّومُۚ"),
        (8, "2:255:8", "\u{06DD}٢٥٥"),
    ];
    for (word_idx, loc, text) in words {
        conn.execute(
            "INSERT INTO words VALUES (?1, ?2, 2, 255, ?1, ?3)",
            (word_idx, loc, text),
        )
        .expect("insert word");
    }
}

fn assert_valid_ayat_al_kursi_snippet(snippet: &str) {
    assert!(
        !snippet.is_empty(),
        "Ayat al-Kursi snippet must not be empty"
    );
    assert_ne!(
        snippet.trim(),
        "2:255",
        "snippet must contain Arabic verse text, not raw verse key"
    );
    assert!(
        snippet.contains("هُوَ"),
        "snippet must contain Arabic words from Ayat al-Kursi, got: {snippet:?}"
    );
    assert!(
        snippet.contains("ٱلْحَيُّ") && snippet.contains("ٱلْقَيُّومُ"),
        "snippet must contain al-Hayy al-Qayyum, got: {snippet:?}"
    );
    assert!(
        !snippet.contains('\u{06DD}'),
        "end-of-ayah marker U+06DD must be stripped from snippet"
    );
    assert!(
        !snippet
            .chars()
            .any(|c| matches!(c, '\u{E000}'..='\u{F8FF}' | '\u{FB50}'..='\u{FDFF}')),
        "snippet must be plain Unicode Arabic, not QCF PUA/presentation glyphs: {snippet:?}"
    );
}

#[test]
fn discover_populates_search_text_db_across_bundled_linked_flat_and_config_layouts() {
    // 1. Canonical bayaan_data/ layout
    let canonical = TempDirGuard::new("canonical");
    let canonical_words = canonical
        .path()
        .join("databases/mushaf/digitalkhatt/digital-khatt-v2.db");
    create_synthetic_search_db(&canonical.path().join("databases/quran-search-v1.db"));
    create_synthetic_words_db(&canonical_words);

    let discovered = ResolvedAssetPaths::discover(canonical.path());
    assert_eq!(
        discovered.search_text_db.as_deref(),
        Some(canonical_words.as_path())
    );

    // Verify open_fast + search_quran attaches real Arabic snippet end-to-end (CI-safe)
    let engine = BayaanEngine::open_fast(
        canonical.path().to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_fast canonical");
    let hits = engine
        .search_quran(
            SearchQuery {
                raw: "الله لا اله الا هو الحي القيوم".into(),
                normalized: "الله لا اله الا هو الحي القيوم".into(),
                kind: SearchQueryKind::Text,
                limit: 10,
                offset: 0,
            },
            None,
        )
        .expect("search_quran canonical");
    assert_eq!(hits.len(), 1);
    assert_eq!(
        hits[0].verse_key,
        VerseKey {
            surah: 2,
            ayah: 255
        }
    );
    let snippet = hits[0]
        .snippet
        .as_deref()
        .expect("RC-09: synthetic canonical bundle must attach Arabic snippet");
    assert_valid_ayat_al_kursi_snippet(snippet);

    // 2. Legacy assets-linked/ layout
    let linked = TempDirGuard::new("linked");
    let linked_words = linked
        .path()
        .join("mushaf/digitalkhatt/digital-khatt-v2.db");
    create_synthetic_search_db(&linked.path().join("db/quran-search-v1.db"));
    create_synthetic_words_db(&linked_words);

    let discovered_linked = ResolvedAssetPaths::discover(linked.path());
    assert_eq!(
        discovered_linked.search_text_db.as_deref(),
        Some(linked_words.as_path())
    );

    // 3. Flat databases/ layout + skipping 0-byte placeholder in mushaf/digitalkhatt
    let flat = TempDirGuard::new("flat");
    let zero_byte_placeholder = flat
        .path()
        .join("databases/mushaf/digitalkhatt/digital-khatt-v2.db");
    fs::create_dir_all(zero_byte_placeholder.parent().expect("placeholder parent"))
        .expect("mkdir placeholder parent");
    fs::write(&zero_byte_placeholder, b"").expect("write 0-byte placeholder");
    let flat_words = flat.path().join("databases/digital-khatt-v2.db");
    create_synthetic_words_db(&flat_words);

    let discovered_flat = ResolvedAssetPaths::discover(flat.path());
    assert_eq!(
        discovered_flat.search_text_db.as_deref(),
        Some(flat_words.as_path()),
        "0-byte placeholder must be skipped in favor of non-empty digital-khatt-v2.db"
    );

    // 4. BayaanEngineConfig::from_config resolves sibling text DB from search_db_path alone,
    //    custom mushaf_dir, and honors explicit search_text_db_path override.
    let from_search_only = ResolvedAssetPaths::from_config(&BayaanEngineConfig {
        search_db_path: Some(
            canonical
                .path()
                .join("databases/quran-search-v1.db")
                .to_string_lossy()
                .into_owned(),
        ),
        ..default_engine_config()
    });
    assert_eq!(
        from_search_only.search_text_db.as_deref(),
        Some(canonical_words.as_path())
    );

    let explicit_override = flat.path().join("custom-words.db");
    create_synthetic_words_db(&explicit_override);
    let from_explicit = ResolvedAssetPaths::from_config(&BayaanEngineConfig {
        mushaf_dir: Some(
            canonical
                .path()
                .join("databases/mushaf")
                .to_string_lossy()
                .into_owned(),
        ),
        search_db_path: Some(
            canonical
                .path()
                .join("databases/quran-search-v1.db")
                .to_string_lossy()
                .into_owned(),
        ),
        search_text_db_path: Some(explicit_override.to_string_lossy().into_owned()),
        ..default_engine_config()
    });
    assert_eq!(
        from_explicit.search_text_db.as_deref(),
        Some(explicit_override.as_path())
    );
}

#[test]
fn real_assets_discover_and_search_quran_return_arabic_snippet_for_ayat_al_kursi() {
    let root = workspace_root();
    let asset_roots = [
        ("assets-linked", root.join("assets-linked")),
        (
            "ios/BayaanApp/Resources/bayaan_data",
            root.join("ios/BayaanApp/Resources/bayaan_data"),
        ),
    ];

    let mut tested_any = false;
    for (label, assets_dir) in asset_roots {
        if !assets_dir.is_dir() {
            continue;
        }
        let discovered = ResolvedAssetPaths::discover(&assets_dir);
        if discovered.search_db.is_none() {
            continue;
        }
        tested_any = true;

        assert!(
            discovered.search_text_db.is_some(),
            "RC-09: ResolvedAssetPaths::discover({label}) must populate search_text_db"
        );
        let text_db = discovered
            .search_text_db
            .as_ref()
            .expect("search_text_db present");
        assert!(
            text_db.is_file(),
            "discovered search_text_db must exist on disk for {label}: {}",
            text_db.display()
        );

        let engine = BayaanEngine::open_fast(
            assets_dir.to_string_lossy().into_owned(),
            None,
            LanguageCode::En,
            FfiMemoryTier::Standard4Gb,
        )
        .expect("open_fast real assets");

        let query_str = "الله لا اله الا هو الحي القيوم";
        let hits = engine
            .search_quran(
                SearchQuery {
                    raw: query_str.into(),
                    normalized: query_str.into(),
                    kind: SearchQueryKind::Text,
                    limit: 10,
                    offset: 0,
                },
                None,
            )
            .expect("search_quran Ayat al-Kursi");

        let kursi = hits
            .iter()
            .find(|h| {
                h.verse_key
                    == VerseKey {
                        surah: 2,
                        ayah: 255,
                    }
            })
            .expect("search_quran must return Ayat al-Kursi (2:255)");
        let snippet = kursi.snippet.as_deref().expect(
            "RC-09: Ayat al-Kursi hit must have non-None Arabic snippet instead of falling back to 2:255",
        );
        assert_valid_ayat_al_kursi_snippet(snippet);

        // Also verify the production iOS search_quran_outcome path returns Arabic snippets.
        let outcome = engine
            .search_quran_outcome(query_str.into(), None)
            .expect("search_quran_outcome Ayat al-Kursi");
        match outcome {
            FfiQuranSearchOutcome::Text { result, .. } => {
                let outcome_kursi = result
                    .hits
                    .iter()
                    .find(|h| {
                        h.verse_key
                            == VerseKey {
                                surah: 2,
                                ayah: 255,
                            }
                    })
                    .expect("search_quran_outcome must include Ayat al-Kursi (2:255)");
                let outcome_snippet = outcome_kursi
                    .snippet
                    .as_deref()
                    .expect("RC-09: search_quran_outcome hit must attach Arabic snippet");
                assert_valid_ayat_al_kursi_snippet(outcome_snippet);
            }
            other => panic!("expected Text search outcome for {label}, got {other:?}"),
        }
    }

    if !tested_any {
        eprintln!("skipping real_assets_discover_and_search_quran: bundled/linked assets absent");
    }
}
