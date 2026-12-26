// @ai-generated
//! Regression tests for translation and tafseer editions: captions, install state of partial
//! downloads, inline spacing, search tokens, bundled refresh and damaged databases.

use std::collections::BTreeMap;
use std::path::PathBuf;

use bayaan_content::{
    EditionInstallState, TafseerEditionMeta, TafseerEngine, TafseerSectionNode, TafseerSpanKind,
    TafseerVerseInput, TranslationEditionMeta, TranslationEngine, TranslationVerseInput,
    plan_tafseer_chapter_download, quran_com_chapter_tafseer_url,
    resolve_tafseer_fallback_after_delete, sanitize_tafseer_html,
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

// ── Translation captions (c12-1, f09-8) ─────────────────────────────────────

#[test]
fn downloaded_translation_is_captioned_with_its_english_name() {
    let engine = TranslationEngine::open_in_memory().expect("engine");
    let named = "bn.bengali";
    let unnamed = "xx.custom";
    save_translation(
        &engine,
        named,
        ["মুহিউদ্দীন খান", "Muhiuddin Khan"],
        &["alpha"],
    );
    save_translation(&engine, unnamed, ["X", "  "], &["beta"]);

    for (id, word, caption) in [(named, "alpha", "Muhiuddin Khan"), (unnamed, "beta", "X")] {
        let verse = engine
            .get_verse_translations(key(1, 1), &[id])
            .expect("verse");
        assert_eq!(verse[0].edition_name, caption);
        let surah = engine.get_surah_translations(1, &[id]).expect("surah");
        assert_eq!(surah[0].translations[0].edition_name, caption);
        let hits = engine
            .search(word, Some(&[id]), None, 10, 0)
            .expect("search");
        assert_eq!(hits[0].edition_name, caption);
    }
}

// ── Clear Quran footnote markers (f09-7, c12-2) ─────────────────────────────

#[test]
fn clear_quran_raw_text_has_no_dead_footnote_markers() {
    let engine = TranslationEngine::open_in_memory().expect("engine");
    engine
        .import_clear_quran_json_str(
            r#"{"translations":[{"text":"Alif-Lam-Mim.<sup foot_note=76375>1</sup>"}]}"#,
            1,
        )
        .expect("clear quran");
    engine
        .import_saheeh_json_str(
            r#"{"1:1":{"t":"Name<sup foot_note=\"9\">1</sup>","f":{"9":"Note"}}}"#,
            1,
        )
        .expect("saheeh");

    let ids = ["clear-quran", "saheeh"];
    let verse = engine
        .get_verse_translations(key(1, 1), &ids)
        .expect("verse");
    let surah = engine.get_surah_translations(1, &ids).expect("surah");
    for rows in [&verse, &surah[0].translations] {
        assert_eq!(rows[0].raw_text, "Alif-Lam-Mim.");
        assert_eq!(rows[0].text, "Alif-Lam-Mim.");
        assert!(rows[1].raw_text.contains("<sup"));
        assert_eq!(rows[1].footnotes.len(), 1);
    }
}

// ── Search tokens (c12-3) ───────────────────────────────────────────────────

#[test]
fn search_splits_the_query_like_the_index() {
    let engine = TranslationEngine::open_in_memory().expect("engine");
    save_translation(
        &engine,
        "t.x",
        ["T", "T"],
        &["Allah’s mercy, compassion", "अल्लाह के नाम"],
    );
    let ayahs = |query: &str| -> Vec<u16> {
        engine
            .search(query, None, None, 10, 0)
            .unwrap_or_else(|e| panic!("search {query:?}: {e}"))
            .iter()
            .map(|h| h.verse_key.ayah)
            .collect()
    };
    for query in [
        "Allah’s",
        "Allah's",
        "mercy,compassion",
        "(mercy)",
        "mercy —",
        "merc",
        "mercy\0",
    ] {
        assert_eq!(ayahs(query), [1], "{query:?}");
    }
    assert_eq!(ayahs("अल्लाह"), [2]);
    for query in ["—", "\"", "\0", "\"mercy OR *", "mercy NOT compassion"] {
        assert!(ayahs(query).is_empty(), "{query:?}");
    }
}

// ── Bundled text refresh (f09-5) ────────────────────────────────────────────

#[test]
fn bundled_translation_is_reimported_only_when_its_file_changes() {
    let dir = temp_dir("refresh");
    let engine = TranslationEngine::open(dir.join("translations.db")).expect("engine");
    let text = || {
        engine
            .get_verse_translations(key(1, 1), &["saheeh"])
            .expect("verse")[0]
            .text
            .clone()
    };

    let json = dir.join("saheeh.json");
    std::fs::write(&json, r#"{"1:1":{"t":"old"}}"#).expect("write");
    // An install from before the file was recorded.
    engine
        .import_saheeh_json_file(&json, 1)
        .expect("legacy import");
    assert!(
        engine
            .import_saheeh_if_changed(&json, 2)
            .expect("records the file")
    );
    assert!(
        !engine
            .import_saheeh_if_changed(&json, 3)
            .expect("unchanged")
    );

    std::fs::write(&json, r#"{"1:1":{"t":"new"}}"#).expect("write");
    assert!(engine.import_saheeh_if_changed(&json, 4).expect("changed"));
    assert_eq!(text(), "new");
    assert!(
        engine
            .search("old", None, None, 10, 0)
            .expect("search")
            .is_empty()
    );

    std::fs::write(&json, "{").expect("write");
    assert!(engine.import_saheeh_if_changed(&json, 5).is_err());
    assert_eq!(text(), "new");

    // Rows that did not come from the bundled file are replaced by it.
    std::fs::write(&json, r#"{"1:1":{"t":"new"}}"#).expect("write");
    engine
        .import_saheeh_json_str(r#"{"1:1":{"t":"other"}}"#, 6)
        .expect("other source");
    assert!(
        engine
            .import_saheeh_if_changed(&json, 7)
            .expect("other source")
    );
    assert_eq!(text(), "new");

    let clear = dir.join("clear.json");
    std::fs::write(&clear, r#"{"translations":[{"text":"clear"}]}"#).expect("write");
    assert!(
        engine
            .import_clear_quran_if_changed(&clear, 1)
            .expect("first")
    );
    assert!(
        !engine
            .import_clear_quran_if_changed(&clear, 2)
            .expect("unchanged")
    );
}

#[test]
fn bundled_ibn_kathir_is_reimported_only_when_its_file_changes() {
    let dir = temp_dir("refresh_tafseer");
    let engine = TafseerEngine::open(dir.join("tafaseer.db")).expect("engine");
    let json = dir.join("ibn-kathir.json");
    std::fs::write(&json, r#"[{"s":1,"f":1,"t":1,"text":"old"}]"#).expect("write");
    assert!(
        engine
            .import_bundled_ibn_kathir_if_changed(&json, 1)
            .expect("first")
    );
    assert!(
        !engine
            .import_bundled_ibn_kathir_if_changed(&json, 2)
            .expect("unchanged")
    );
    std::fs::write(&json, r#"[{"s":1,"f":1,"t":1,"text":"new"}]"#).expect("write");
    assert!(
        engine
            .import_bundled_ibn_kathir_if_changed(&json, 3)
            .expect("changed")
    );
    let row = engine
        .get_verse_tafseer(key(1, 1), "169")
        .expect("query")
        .expect("row");
    assert_eq!(row.plain_text, "new");
    assert!(engine.delete_tafseer("169").expect("delete"));
    assert!(
        engine
            .import_bundled_ibn_kathir_if_changed(&json, 4)
            .expect("deleted")
    );
}

// ── Damaged translations.db (f09-6) ─────────────────────────────────────────

#[test]
fn damaged_translations_db_is_set_aside_and_recreated() {
    let dir = temp_dir("damaged");
    let db = dir.join("translations.db");
    std::fs::write(&db, vec![b'x'; 8192]).expect("junk");
    std::fs::write(dir.join("translations.db-wal"), b"junk").expect("junk wal");

    let engine = TranslationEngine::open(&db).expect("recovers");
    assert!(engine.installed_edition_ids().expect("ids").is_empty());
    let aside = std::fs::read(dir.join("translations.db.corrupt")).expect("set aside");
    assert_eq!(aside, vec![b'x'; 8192]);
    engine
        .import_saheeh_json_str(r#"{"1:1":{"t":"text"}}"#, 1)
        .expect("import");
    drop(engine);

    // A healthy database is left alone.
    let engine = TranslationEngine::open(&db).expect("reopen");
    let rows = engine
        .get_verse_translations(key(1, 1), &["saheeh"])
        .expect("verse");
    assert_eq!(rows[0].text, "text");
    drop(engine);

    // Page 1 is intact, so SQLite opens the file, but its tables are unreadable.
    let mut bytes = std::fs::read(&db).expect("read");
    let page_size = usize::from(u16::from_be_bytes([bytes[16], bytes[17]]));
    assert!(bytes.len() > page_size);
    bytes[page_size..].fill(0xFF);
    std::fs::write(&db, &bytes).expect("damage");
    let engine = TranslationEngine::open(&db).expect("recovers");
    assert!(!engine.is_installed("saheeh").expect("is_installed"));
    let aside = std::fs::read(dir.join("translations.db.corrupt")).expect("set aside");
    assert_eq!(aside[page_size..], bytes[page_size..]);
    engine
        .import_saheeh_json_str(r#"{"1:1":{"t":"again"}}"#, 1)
        .expect("import");
}

#[test]
fn other_open_errors_do_not_move_the_file() {
    let dir = temp_dir("not_a_file");
    let db = dir.join("translations.db");
    std::fs::create_dir(&db).expect("directory");
    assert!(TranslationEngine::open(&db).is_err());
    assert!(db.is_dir());
    assert!(!dir.join("translations.db.corrupt").exists());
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
fn an_error_body_is_not_an_empty_surah() {
    let engine = TafseerEngine::open_in_memory().expect("engine");
    for body in [
        "{}",
        r#"{"error":"try again later"}"#,
        r#"{"tafsirs":null}"#,
    ] {
        assert!(TafseerEngine::extract_quran_com_next_page(body).is_err());
        assert!(
            engine
                .import_quran_com_chapter_json(&tafseer_meta("16"), 1, body, 1)
                .is_err(),
            "{body}"
        );
    }
    // A surah without any commentary is a valid answer.
    engine
        .import_quran_com_chapter_json(&tafseer_meta("16"), 114, r#"{"tafsirs":[]}"#, 1)
        .expect("empty surah");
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

// ── Truncated tafseer chapters (f10-1) ──────────────────────────────────────

#[test]
fn truncated_tafseer_chapter_is_refused() {
    let engine = TafseerEngine::open_in_memory().expect("engine");
    let meta = tafseer_meta("16");
    let first = r#"{"tafsirs":[{"verse_key":"2:1","text":"one"},{"verse_key":"2:2","text":"two"}],"pagination":{"next_page":2}}"#;
    let last = r#"{"tafsirs":[{"verse_key":"2:3","text":""},{"verse_key":"2:4","text":"four"}],"pagination":{"next_page":null}}"#;

    assert!(TafseerEngine::parse_quran_com_chapter_json(first).is_err());
    assert!(
        engine
            .import_quran_com_chapter_json(&meta, 2, first, 1)
            .is_err()
    );
    assert!(
        engine
            .import_quran_com_chapter_pages_json(&meta, 2, &[first], 1)
            .is_err()
    );
    assert!(engine.installed_chapters("16").expect("none").is_empty());

    let saved = engine
        .import_quran_com_chapter_pages_json(&meta, 2, &[first, last], 1)
        .expect("both pages");
    assert_eq!(saved, 4);
    // A refused page leaves the saved surah alone.
    assert!(
        engine
            .import_quran_com_chapter_json(&meta, 2, first, 1)
            .is_err()
    );
    let row = engine
        .get_verse_tafseer(key(2, 4), "16")
        .expect("query")
        .expect("row");
    assert_eq!(row.plain_text, "four");
}

#[test]
fn tafseer_chapter_url_requests_the_whole_surah() {
    let planned = plan_tafseer_chapter_download(std::path::Path::new("/docs"), "16", 2)
        .expect("plan")
        .specs[0]
        .url
        .clone();
    let built = quran_com_chapter_tafseer_url("16", 2, 1).expect("url");
    for url in [planned, built] {
        let per_page: Vec<&str> = url.split("per_page=").skip(1).collect();
        assert_eq!(per_page.len(), 1, "{url}");
        assert!(per_page[0].parse::<u16>().expect("number") >= 286, "{url}");
        // iOS replaces this text to request later pages.
        assert_eq!(url.matches("page=1").count(), 1, "{url}");
    }
}

// ── Editions filed under the last verse of a passage ────────────────────────

/// Quran.com gives verses 8 to 13 of Al-Baqarah one text in "817" and files it under 2:13.
#[test]
fn commentary_filed_under_the_last_verse_belongs_to_the_verses_before_it() {
    let engine = TafseerEngine::open_in_memory().expect("tafseer engine");
    let chapter = r#"{"tafsirs":[
        {"verse_key":"2:7","text":"<p>one to seven</p>"},
        {"verse_key":"2:13","text":"<p>eight to thirteen</p>"},
        {"verse_key":"2:16","text":"<p>fourteen to sixteen</p>"}]}"#;
    for id in ["817", "818", "381", "170", "169"] {
        engine
            .import_quran_com_chapter_json(&tafseer_meta(id), 2, chapter, 1)
            .expect("import surah");
    }
    let shown = |id: &str, ayah: u16| {
        engine
            .get_verse_tafseer(key(2, ayah), id)
            .expect("lookup")
            .map(|t| (t.plain_text, t.from_ayah, t.to_ayah))
    };
    let passage = |text: &str, from, to| Some((text.to_owned(), from, to));

    for id in ["817", "818", "381", "170"] {
        assert_eq!(shown(id, 1), passage("one to seven", 1, 7));
        assert_eq!(shown(id, 7), passage("one to seven", 1, 7));
        assert_eq!(shown(id, 8), passage("eight to thirteen", 8, 13));
        assert_eq!(shown(id, 10), passage("eight to thirteen", 8, 13));
        assert_eq!(shown(id, 13), passage("eight to thirteen", 8, 13));
        assert_eq!(shown(id, 14), passage("fourteen to sixteen", 14, 16));
        // The next passage has no text, and this one is not about it.
        assert_eq!(shown(id, 17), None);
    }
    // Every other edition files a passage under its first verse.
    assert_eq!(shown("169", 1), None);
    assert_eq!(
        shown("169", 8).map(|t| t.0).as_deref(),
        Some("one to seven")
    );
    assert_eq!(
        shown("169", 17).map(|t| t.0).as_deref(),
        Some("fourteen to sixteen")
    );
}

/// "381" has an entry for every verse, and only the last one of a passage has the text (78:16, 78:30).
#[test]
fn commentary_filed_under_the_last_verse_is_found_past_entries_without_text() {
    let engine = TafseerEngine::open_in_memory().expect("tafseer engine");
    let entry = |ayah: u16| match ayah {
        16 => r#"{"verse_key":"78:16","text":"<p>one to sixteen</p>"}"#.to_owned(),
        30 => r#"{"verse_key":"78:30","text":"<p>seventeen to thirty</p>"}"#.to_owned(),
        31 => r#"{"verse_key":"78:31","text":null}"#.to_owned(),
        _ => format!(r#"{{"verse_key":"78:{ayah}","text":""}}"#),
    };
    let entries: Vec<String> = (1..=31).map(entry).collect();
    engine
        .import_quran_com_chapter_json(
            &tafseer_meta("381"),
            78,
            &format!(r#"{{"tafsirs":[{}]}}"#, entries.join(",")),
            1,
        )
        .expect("import surah");
    // The same as the React Native app saved it: every verse with the text of the commentary before it.
    let mut saved = engine
        .get_verse_tafseer(key(78, 16), "381")
        .expect("lookup")
        .map(|t| vec![t.raw_html])
        .expect("text of 78:16");
    saved.push("<p>seventeen to thirty</p>".to_owned());
    let taken_over = TafseerEngine::open_in_memory().expect("tafseer engine");
    let rows: Vec<TafseerVerseInput> = (16..=31)
        .rev()
        .map(|ayah| {
            let first = if ayah < 30 { 16 } else { 30 };
            TafseerVerseInput {
                verse_key: key(78, ayah),
                text_html: saved[usize::from(first == 30)].clone(),
                group_verse_key: Some(format!("78:{first}")),
                from_ayah: Some(first),
                to_ayah: Some(if first == 16 { 29 } else { 31 }),
            }
        })
        .collect();
    taken_over
        .save_tafseer_verses(&tafseer_meta("381"), &rows, 1)
        .expect("take over");

    for engine in [&engine, &taken_over] {
        let shown = |ayah: u16| {
            engine
                .get_verse_tafseer(key(78, ayah), "381")
                .expect("lookup")
                .map(|t| (t.plain_text, t.from_ayah, t.to_ayah))
        };
        let passage = |text: &str, from, to| Some((text.to_owned(), from, to));
        assert_eq!(shown(1), passage("one to sixteen", 1, 16));
        assert_eq!(shown(16), passage("one to sixteen", 1, 16));
        assert_eq!(shown(17), passage("seventeen to thirty", 17, 30));
        assert_eq!(shown(29), passage("seventeen to thirty", 17, 30));
        assert_eq!(shown(30), passage("seventeen to thirty", 17, 30));
        assert_eq!(shown(31), None);
    }
}

// ── Selection after deleting a tafseer (f10-8) ──────────────────────────────

#[test]
fn deleting_a_tafseer_changes_only_its_own_selection() {
    let resolve = |active| resolve_tafseer_fallback_after_delete(active, "14", &["90", "169"]);
    assert_eq!(resolve(None), None);
    assert_eq!(resolve(Some("169")).as_deref(), Some("169"));
    assert_eq!(resolve(Some("14")).as_deref(), Some("90"));
}

// ── Tafseer inline spacing (c11-3, and-079#2) and newlines (c11-4) ──────────

/// Returns each paragraph as the apps draw it: its span texts back to back.
fn drawn_paragraphs(html: &str) -> Vec<String> {
    let parsed = sanitize_tafseer_html(html);
    let drawn: Vec<String> = parsed
        .sections
        .iter()
        .map(|section| match section {
            TafseerSectionNode::Heading { text, .. } => text.clone(),
            TafseerSectionNode::Paragraph { spans } => {
                assert!(spans.iter().all(|s| !s.text.trim().is_empty()));
                spans.iter().map(|s| s.text.as_str()).collect()
            }
        })
        .collect();
    assert_eq!(parsed.plain_text, drawn.join("\n\n"));
    drawn
}

#[test]
fn tafseer_spans_keep_the_spaces_between_words() {
    for (html, expected) in [
        (
            r#"<p>اللہ <span class="saw"> صلی اللہ علیہ وسلم </span> نے</p>"#,
            "اللہ صلی اللہ علیہ وسلم نے",
        ),
        (r#"<p>A<span class="blue"> b:</span>c</p>"#, "A b:c"),
        (r#"<p>A <span class="blue">b</span> c</p>"#, "A b c"),
        (
            r#"<p> <span class="blue"> x</span> <span class="red">y </span> </p>"#,
            "x y",
        ),
        (r#"<p>a<span class="blue"> </span>b</p>"#, "a b"),
        (r#"<p>a <span class="blue">b c </p>"#, "a b c"),
        (
            r#"<p>(<span class="reference">Bukhari 4474</span>).</p>"#,
            "(Bukhari 4474).",
        ),
        // Inline tags and nested spans add no space; a line break does.
        (
            r#"<p>{<b>a</b>} (<span class="x"><span class="y">b</span></span>).<br/>c</p>"#,
            "{a} (b). c",
        ),
    ] {
        assert_eq!(drawn_paragraphs(html), [expected], "{html}");
    }

    let html = r#"<p><span class="blue">x</span> <span class="red">y</span></p>"#;
    let TafseerSectionNode::Paragraph { spans } = &sanitize_tafseer_html(html).sections[0] else {
        panic!("paragraph");
    };
    let kinds: Vec<TafseerSpanKind> = spans.iter().map(|s| s.kind).collect();
    assert_eq!(kinds, [TafseerSpanKind::Narrator, TafseerSpanKind::Hadith]);
}

#[test]
fn tafseer_without_block_tags_keeps_its_lines() {
    assert_eq!(
        drawn_paragraphs(
            "Title\nLine  one - <span class=\"saw\">pbuh</span> - end \r\n\n<span>Line</span>\n two\n"
        ),
        ["Title\nLine one - pbuh - end\nLine\ntwo"]
    );
    // Next to block tags a newline is only source formatting.
    assert_eq!(drawn_paragraphs("<p>a\r\n  b</p>\n<p>c</p>"), ["a b", "c"]);
}

#[test]
fn damaged_tafaseer_db_is_set_aside_and_recreated() {
    let dir = temp_dir("damaged_tafaseer");
    let db = dir.join("tafaseer.db");
    std::fs::write(&db, vec![b'x'; 8192]).expect("junk");
    let engine = TafseerEngine::open(&db).expect("recovers");
    assert!(!engine.is_installed("169").expect("is_installed"));
    assert_eq!(
        std::fs::read(dir.join("tafaseer.db.corrupt")).expect("set aside"),
        vec![b'x'; 8192]
    );
    let verses = [TafseerVerseInput {
        verse_key: key(1, 1),
        text_html: "<p>text</p>".to_owned(),
        group_verse_key: None,
        from_ayah: None,
        to_ayah: None,
    }];
    engine
        .save_tafseer_verses(&tafseer_meta("169"), &verses, 1)
        .expect("save");
    drop(engine);

    // A healthy database is left alone.
    let engine = TafseerEngine::open(&db).expect("reopen");
    assert!(engine.edition_verse_count("169").expect("count").is_some());
    drop(engine);

    // Page 1 is intact, so SQLite opens the file, but its tables are unreadable.
    let mut bytes = std::fs::read(&db).expect("read");
    let page_size = usize::from(u16::from_be_bytes([bytes[16], bytes[17]]));
    bytes[page_size..].fill(0xFF);
    std::fs::write(&db, &bytes).expect("damage");
    let engine = TafseerEngine::open(&db).expect("recovers");
    assert!(engine.edition_verse_count("169").expect("count").is_none());
}
