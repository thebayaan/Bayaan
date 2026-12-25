// @ai-generated
//! The Continue Reading widget.

use super::*;

// ── Continue Reading (`collectSnapshotInput.ts`) ────────────────────────────

fn save_session(
    engine: &BayaanEngine,
    rewayah: RewayahId,
    page: u16,
    last_verse_key: Option<VerseKey>,
) -> TestResult {
    engine.save_mushaf_session_state(FfiMushafSessionState {
        script: MushafScript::Madani1421,
        rewayah,
        page,
        view_mode: "mushaf".to_owned(),
        last_verse_key,
        updated_at_ms: 1_797_426_000_000,
    })?;
    Ok(())
}

fn last_read(engine: &BayaanEngine) -> Result<FfiWidgetLastRead, Box<dyn Error>> {
    widget_bundle(engine)?
        .snapshot
        .last_read
        .ok_or_else(|| "expected a last-read page".into())
}

/// Writes a Mushaf assets folder with one line per verse: `(page, id, surah, ayah, word, text)`.
fn write_mushaf(
    dir: &Path,
    words_db: &str,
    words: &[(u16, u32, u16, u16, u16, &str)],
) -> TestResult {
    let digital_khatt = dir.join("digitalkhatt");
    std::fs::create_dir_all(&digital_khatt)?;

    let layout = Connection::open(digital_khatt.join("digital-khatt-15-lines.db"))?;
    layout.execute_batch(
        "CREATE TABLE pages (page_number INTEGER, line_number INTEGER, line_type TEXT,
            is_centered INTEGER, first_word_id INTEGER, last_word_id INTEGER, surah_number INTEGER)",
    )?;
    let text = Connection::open(digital_khatt.join(words_db))?;
    text.execute_batch(
        "CREATE TABLE words (id INTEGER PRIMARY KEY, location TEXT, surah INTEGER,
            ayah INTEGER, word INTEGER, text TEXT)",
    )?;

    let mut line = 0;
    for verse in words.chunk_by(|a, b| (a.0, a.2, a.3) == (b.0, b.2, b.3)) {
        line += 1;
        let (Some(first), Some(last)) = (verse.first(), verse.last()) else {
            continue;
        };
        layout.execute(
            "INSERT INTO pages VALUES (?1, ?2, 'ayah', 0, ?3, ?4, '')",
            (first.0, line, first.1, last.1),
        )?;
    }
    for &(_, id, surah, ayah, word, word_text) in words {
        text.execute(
            "INSERT INTO words VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            (
                id,
                format!("{surah}:{ayah}:{word}"),
                surah,
                ayah,
                word,
                word_text,
            ),
        )?;
    }
    Ok(())
}

fn engine_with_mushaf(mushaf_dir: &Path) -> Result<Arc<BayaanEngine>, Box<dyn Error>> {
    Ok(BayaanEngine::new(BayaanEngineConfig {
        mushaf_dir: Some(mushaf_dir.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    })?)
}

#[test]
fn continue_reading_follows_the_reader_after_an_upgrade_from_rn() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    // The row the RN migration inserts. iOS never updates it.
    engine.save_reading_progress(FfiReadingProgress {
        id: "default".to_owned(),
        last_page: 50,
        last_verse_key: None,
        rewayah: RewayahId::Hafs,
        scroll_offset: 0.0,
        pages_read: vec![50],
        khatm_count: 0,
        updated_at_ms: 1_797_000_000_000,
    })?;
    let migrated = last_read(&engine)?;
    assert_eq!((migrated.page, migrated.surah_id), (50, 3));

    save_session(&engine, RewayahId::Hafs, 293, None)?;
    let current = last_read(&engine)?;
    assert_eq!(
        (current.page, current.surah_id, current.juz),
        (293, 18, 15),
        "the widget must show the page the reader is on"
    );
    Ok(())
}

#[test]
fn continue_reading_names_the_last_surah_that_starts_on_the_page() -> TestResult {
    let dir = TempDir::new("page_surah")?;
    // Page 440 ends Fatir and starts Ya-Sin. Page 604 holds three surahs.
    write_mushaf(
        &dir.path,
        "digital-khatt-v2.db",
        &[
            (440, 1, 35, 45, 1, "وَلَوْ"),
            (440, 2, 35, 45, 2, "۝٤٥"),
            (440, 3, 36, 1, 1, "يسٓ"),
            (440, 4, 36, 1, 2, "۝١"),
            (604, 5, 112, 1, 1, "قُلْ"),
            (604, 6, 113, 1, 1, "قُلْ"),
            (604, 7, 114, 1, 1, "قُلْ"),
        ],
    )?;
    let engine = engine_with_mushaf(&dir.path)?;

    save_session(&engine, RewayahId::Hafs, 440, None)?;
    let page_440 = last_read(&engine)?;
    assert!(
        page_440.opening_text.starts_with("وَلَوْ"),
        "the page opens in Fatir"
    );
    assert_eq!(
        (page_440.surah_id, page_440.surah_name.as_str()),
        (36, "Ya-Sin")
    );
    save_session(&engine, RewayahId::Hafs, 604, None)?;
    assert_eq!(last_read(&engine)?.surah_id, 114);

    // The surah the reader's header named wins over the page.
    save_session(&engine, RewayahId::Hafs, 604, Some(VerseKey::new(112, 1)?))?;
    assert_eq!(last_read(&engine)?.surah_id, 112);
    Ok(())
}

#[test]
fn the_opening_text_is_the_first_six_tokens_of_the_first_verse() -> TestResult {
    let warsh = TempDir::new("warsh_opening")?;
    // In Warsh, 89:23 ends inside the Hafs verse, so one slot holds a word and the verse marker.
    write_mushaf(
        &warsh.path,
        "dk_words_warsh.db",
        &[
            (594, 1, 89, 23, 1, "وَجِىٓءَ"),
            (594, 2, 89, 23, 2, "يَو۟مَئِذِۭ"),
            (594, 3, 89, 23, 3, "بِجَهَنَّمَ ۝٢٥"),
            (594, 4, 89, 23, 4, "يَو۟مَئِذࣲ"),
            (594, 5, 89, 23, 5, "يَتَذَكَّرُ"),
            (594, 6, 89, 23, 6, "اُ۬لِانسَٰنُ"),
        ],
    )?;
    let engine = engine_with_mushaf(&warsh.path)?;
    let _ = engine.update_app_settings(FfiAppSettingsPatch {
        mushaf_script: Some(MushafScript::Madani1421),
        rewayah: Some(RewayahId::Warsh),
        ..FfiAppSettingsPatch::default()
    })?;
    save_session(&engine, RewayahId::Warsh, 594, None)?;
    assert_eq!(
        last_read(&engine)?.opening_text,
        "وَجِىٓءَ يَو۟مَئِذِۭ بِجَهَنَّمَ ۝٢٥ يَو۟مَئِذࣲ يَتَذَكَّرُ"
    );

    // A short verse ends the line. The next verse is never run into it.
    let hafs = TempDir::new("hafs_opening")?;
    write_mushaf(
        &hafs.path,
        "digital-khatt-v2.db",
        &[
            (604, 1, 112, 1, 1, "قُلْ"),
            (604, 2, 112, 1, 2, "هُوَ"),
            (604, 3, 112, 1, 3, "ٱللَّهُ"),
            (604, 4, 112, 1, 4, "أَحَدٌ"),
            (604, 5, 112, 1, 5, "۝١"),
            (604, 6, 112, 2, 1, "ٱللَّهُ"),
            (604, 7, 112, 2, 2, "ٱلصَّمَدُ"),
        ],
    )?;
    let engine = engine_with_mushaf(&hafs.path)?;
    save_session(&engine, RewayahId::Hafs, 604, None)?;
    assert_eq!(last_read(&engine)?.opening_text, "قُلْ هُوَ ٱللَّهُ أَحَدٌ ۝١");
    Ok(())
}

/// The pages the bug reports name, on the word databases the apps ship.
#[test]
fn shipped_mushaf_pages_match_rn_in_every_rewayah() -> TestResult {
    let mushaf_dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../assets-linked/mushaf");
    if !mushaf_dir
        .join("digitalkhatt/digital-khatt-15-lines.db")
        .is_file()
    {
        eprintln!("skipping shipped Mushaf pages: assets-linked/mushaf absent");
        return Ok(());
    }
    let engine = engine_with_mushaf(&mushaf_dir)?;
    for rewayah in RewayahId::ALL {
        let _ = engine.update_app_settings(FfiAppSettingsPatch {
            rewayah: Some(rewayah),
            ..FfiAppSettingsPatch::default()
        })?;
        // RN: getVerseText(first verse on the page).split(' ').slice(0, 6)
        let words = Connection::open(
            mushaf_dir
                .join("digitalkhatt")
                .join(rewayah.words_db_filename()),
        )?;
        for (page, first_verse, surah) in [
            (1, (1, 1), 1),
            (106, (4, 176), 5),
            (440, (35, 45), 36),
            (535, (56, 17), 56),
            (594, (89, 23), 90),
            (604, (112, 1), 114),
        ] {
            let slots: Vec<String> = words
                .prepare(
                    "SELECT text FROM words WHERE surah = ?1 AND ayah = ?2 AND text != '' ORDER BY word",
                )?
                .query_map(first_verse, |row| row.get(0))?
                .collect::<Result<_, _>>()?;
            let verse = slots.join(" ");
            let opening: Vec<&str> = verse.split(' ').take(6).collect();

            save_session(&engine, rewayah, page, None)?;
            let shown = last_read(&engine)?;
            assert_eq!(
                shown.opening_text,
                opening.join(" "),
                "{rewayah:?} page {page}"
            );
            assert_eq!(shown.surah_id, surah, "{rewayah:?} page {page}");
        }
    }
    Ok(())
}
