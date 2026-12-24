// @ai-generated
//! Regression tests for translation and tafseer editions: captions, install state of partial
//! downloads, inline spacing, search tokens, bundled refresh and damaged databases.

use std::collections::BTreeMap;
use std::path::PathBuf;

use bayaan_content::{
    EditionInstallState, TafseerEditionMeta, TafseerEngine, TafseerSectionNode, TafseerSpanKind,
    TafseerVerseInput, TranslationEditionMeta, TranslationEngine, TranslationVerseInput,
    sanitize_tafseer_html,
};
use bayaan_models::{TextDirection, VerseKey};

fn key(surah: u16, ayah: u16) -> VerseKey {
    VerseKey::new(surah, ayah).expect("verse key")
}

fn temp_dir(name: &str) -> PathBuf {
    let dir = PathBuf::from(env!("CARGO_TARGET_TMPDIR")).join(format!("fix_editions_{name}"));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).expect("temp dir");
    dir
}

fn save_translation(engine: &TranslationEngine, id: &str, names: [&str; 2], verses: &[&str]) {
    let meta = TranslationEditionMeta {
        identifier: id.to_owned(),
        name: names[0].to_owned(),
        english_name: names[1].to_owned(),
        language: "bn".to_owned(),
        direction: TextDirection::Ltr,
    };
    let verses: Vec<TranslationVerseInput> = (1u16..)
        .zip(verses)
        .map(|(ayah, text)| TranslationVerseInput {
            verse_key: key(1, ayah),
            text: (*text).to_owned(),
            footnotes: BTreeMap::new(),
        })
        .collect();
    engine
        .save_translation_verses(&meta, &verses, 1)
        .expect("save translation");
}

// ── Partial tafseer downloads (c11-2) ───────────────────────────────────────

fn tafseer_meta(id: &str) -> TafseerEditionMeta {
    TafseerEditionMeta {
        identifier: id.to_owned(),
        name: "T".to_owned(),
        english_name: "T".to_owned(),
        author_name: None,
        language: "Arabic".to_owned(),
        direction: TextDirection::Rtl,
    }
}

fn import_surah(engine: &TafseerEngine, id: &str, surah: u16, text: &str) -> usize {
    let json = format!(r#"{{"tafsirs":[{{"verse_key":"{surah}:1","text":"{text}"}}]}}"#);
    engine
        .import_quran_com_chapter_json(&tafseer_meta(id), surah, &json, 1)
        .expect("import surah")
}

fn assert_state(engine: &TafseerEngine, id: &str, state: EditionInstallState) {
    let catalog = engine.catalog(None).expect("catalog");
    let entry = catalog.iter().find(|e| e.identifier == id).expect("entry");
    let installed = state != EditionInstallState::Available;
    assert_eq!(entry.install_state, state);
    assert_eq!(entry.downloaded_at_ms.is_some(), installed);
    assert_eq!(engine.is_installed(id).expect("is_installed"), installed);
    let ids = engine.installed_edition_ids().expect("ids");
    assert_eq!(ids.contains(id), installed);
}

#[test]
fn tafseer_is_installed_only_after_all_114_surahs() {
    let engine = TafseerEngine::open_in_memory().expect("engine");
    // One edition of the static catalogue and one outside it.
    for id in ["16", "9999"] {
        for surah in 1..=113 {
            assert_eq!(import_surah(&engine, id, surah, "text"), 1);
        }
        // A retry of a saved surah is not a new one.
        import_surah(&engine, id, 1, "text");
        assert_state(&engine, id, EditionInstallState::Available);
        assert!(
            engine
                .get_verse_tafseer(key(1, 1), id)
                .expect("query")
                .is_some()
        );

        // Edition 157 has no text at all for surah 114.
        assert_eq!(import_surah(&engine, id, 114, ""), 0);
        assert_state(&engine, id, EditionInstallState::Installed);
        import_surah(&engine, id, 1, "again");
        assert_state(&engine, id, EditionInstallState::Installed);

        assert!(engine.delete_tafseer(id).expect("delete"));
        import_surah(&engine, id, 1, "text");
        assert_state(&engine, id, EditionInstallState::Available);

        // A whole edition saved at once (bundled file, RN migration) is complete.
        let verse = TafseerVerseInput {
            verse_key: key(1, 1),
            text_html: "text".to_owned(),
            group_verse_key: None,
            from_ayah: None,
            to_ayah: None,
        };
        engine
            .save_tafseer_verses(&tafseer_meta(id), &[verse], 1)
            .expect("save");
        assert_state(&engine, id, EditionInstallState::Installed);
    }
}

#[test]
fn tafseer_saved_before_the_completeness_column_stays_installed() {
    let conn = rusqlite::Connection::open_in_memory().expect("conn");
    conn.execute_batch(
        "CREATE TABLE tafseer_metadata (
            identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL,
            language TEXT NOT NULL, direction TEXT NOT NULL DEFAULT 'rtl',
            downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL DEFAULT 0
         );
         INSERT INTO tafseer_metadata VALUES ('16', 'T', 'T', 'Arabic', 'rtl', 1, 1);",
    )
    .expect("legacy schema");
    let engine = TafseerEngine::from_connection(conn).expect("engine");
    assert_state(&engine, "16", EditionInstallState::Installed);
}
