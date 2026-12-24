// @ai-generated
//! Typed verse references, hizb pages, line metrics and reading rows, read from the bundled assets.

use std::path::PathBuf;
use std::sync::Arc;

use bayaan_ffi::{
    BayaanEngine, FfiMemoryTier, FfiNavigationCommand, FfiReadingTranslationPart, FfiShapedPage,
    FfiUnitKey,
};
use bayaan_models::{BayaanError, LanguageCode, MushafRenderer, MushafScript, RewayahId, VerseKey};

fn engine() -> Result<Arc<BayaanEngine>, BayaanError> {
    let assets = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../assets-linked");
    BayaanEngine::open_fast(
        assets.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
}

/// The Hafs verse a typed reference leads to and the number its result row shows.
fn typed(
    engine: &BayaanEngine,
    input: &str,
    rewayah: RewayahId,
) -> Option<(VerseKey, Option<FfiUnitKey>)> {
    let found = engine.parse_navigation_command_for_rewayah(
        input.to_owned(),
        Some(MushafScript::Madani1421),
        rewayah,
    )?;
    match found.command {
        FfiNavigationCommand::Verse { verse_key } => Some((verse_key, found.rewayah_verse)),
        other => panic!("{input} is not a verse: {other:?}"),
    }
}

fn verse(surah: u16, ayah: u16) -> Result<VerseKey, BayaanError> {
    VerseKey::new(surah, ayah)
}

fn unit(surah: u16, ayah: u16) -> Option<FfiUnitKey> {
    Some(FfiUnitKey { surah, ayah })
}

#[test]
fn a_typed_verse_is_the_rewayahs_own_verse() -> Result<(), BayaanError> {
    let engine = engine()?;
    let warsh = |input| typed(&engine, input, RewayahId::Warsh);

    for input in [
        "2:285",
        "٢:٢٨٥",
        "surah 2 ayah 285",
        "al-baqarah 285",
        "ayah 2:285",
    ] {
        assert_eq!(
            warsh(input),
            Some((verse(2, 286)?, unit(2, 285))),
            "{input}"
        );
    }
    // Warsh has 285 verses in al-Baqarah and 167 in al-An'am.
    assert_eq!(warsh("2:286"), None);
    assert_eq!(warsh("surah 2 ayah 286"), None);
    assert_eq!(warsh("al-baqarah 286"), None);
    for input in ["6:167", "surah 6 ayah 167"] {
        let (key, shown) = warsh(input).expect(input);
        assert_eq!(key.surah, 6);
        assert_eq!(shown, unit(6, 167));
    }
    // Its basmala has no number, so verse 1 of al-Fatiha is Hafs 1:2.
    assert_eq!(warsh("1:1"), Some((verse(1, 2)?, unit(1, 1))));
    // A nickname is a Hafs verse, shown under the number Warsh gives its first words.
    assert_eq!(warsh("ayatul kursi"), Some((verse(2, 255)?, unit(2, 253))));

    assert_eq!(
        typed(&engine, "2:285", RewayahId::Hafs),
        Some((verse(2, 285)?, unit(2, 285)))
    );
    assert_eq!(
        typed(&engine, "2:286", RewayahId::Hafs),
        Some((verse(2, 286)?, unit(2, 286)))
    );
    assert_eq!(typed(&engine, "6:167", RewayahId::Hafs), None);
    Ok(())
}

#[test]
fn commands_that_name_no_verse_ignore_the_rewayah() -> Result<(), BayaanError> {
    let engine = engine()?;
    for input in [
        "page 50",
        "juz 30",
        "hizb 15",
        "سورة البقرة",
        "18",
        "ayah 285",
        "115:1",
    ] {
        let found = engine.parse_navigation_command_for_rewayah(
            input.to_owned(),
            Some(MushafScript::Madani1421),
            RewayahId::Warsh,
        );
        assert_eq!(
            found.map(|f| f.command),
            engine.parse_navigation_command(input.to_owned(), Some(MushafScript::Madani1421)),
            "{input}"
        );
        assert!(found.is_none_or(|f| f.rewayah_verse.is_none()), "{input}");
    }
    Ok(())
}

#[test]
fn every_hizb_has_a_start_page() -> Result<(), BayaanError> {
    let engine = engine()?;
    for script in [MushafScript::Madani1421, MushafScript::IndoPak] {
        let mut previous = 0;
        for hizb in 1..=60_u8 {
            let page = engine.page_for_hizb(hizb, script)?;
            assert!(page > previous, "hizb {hizb} {script:?}: page {page}");
            previous = page;
            if hizb % 2 == 1 {
                assert_eq!(page, engine.page_for_juz(hizb.div_ceil(2), script)?);
            }
        }
    }
    assert!(engine.page_for_hizb(0, MushafScript::Madani1421).is_err());
    assert!(engine.page_for_hizb(61, MushafScript::Madani1421).is_err());
    Ok(())
}

fn font_sizes(page: &FfiShapedPage) -> Vec<f32> {
    page.lines
        .iter()
        .filter(|line| !line.words.is_empty())
        .map(|line| line.font_size)
        .collect()
}

fn assert_all_near(sizes: &[f32], expected: f32) {
    assert!(!sizes.is_empty());
    assert!(
        sizes.iter().all(|size| (size - expected).abs() < 0.01),
        "expected {expected}, got {sizes:?}"
    );
}

#[test]
fn a_line_shaped_without_a_font_size_is_eighteen_font_sizes_wide() -> Result<(), BayaanError> {
    let engine = engine()?;
    let by_renderer = |font_size| {
        engine.shape_mushaf_page_for_renderer(
            MushafRenderer::DkV2,
            RewayahId::Hafs,
            50,
            381.0,
            700.0,
            false,
            false,
            font_size,
            None,
        )
    };
    assert_all_near(&font_sizes(&by_renderer(None)?.page), 381.0 / 18.0);
    assert_all_near(&font_sizes(&by_renderer(Some(18.0))?.page), 18.0);

    let by_script = |font_size| {
        engine.shape_mushaf_page(MushafScript::Madani1421, 50, 381.0, font_size, false, false)
    };
    assert_all_near(&font_sizes(&by_script(0.0)?), 381.0 / 18.0);
    assert_all_near(&font_sizes(&by_script(18.0)?), 18.0);
    Ok(())
}

#[test]
fn allah_names_are_found_on_a_basmala_line() -> Result<(), BayaanError> {
    let engine = engine()?;
    let (script, rewayah) = (MushafScript::Madani1421, RewayahId::Hafs);
    let by_line =
        engine.get_page_allah_name_spans_colored(script, rewayah, 50, "gold".to_owned(), false)?;
    let basmala = by_line
        .iter()
        .find(|line| line.line_number == 2)
        .expect("line 2 of page 50 is the basmala");
    assert_eq!(basmala.spans.len(), 1);
    assert_eq!(basmala.spans[0].start_char, 7);

    let flat = engine.get_page_allah_name_spans(script, rewayah, 50)?;
    let lines: Vec<_> = by_line.into_iter().flat_map(|line| line.spans).collect();
    assert_eq!(flat, lines);
    Ok(())
}

fn part(hafs_key: &str, owned_here: bool, note: Option<&str>) -> FfiReadingTranslationPart {
    FfiReadingTranslationPart {
        hafs_key: hafs_key.to_owned(),
        owned_here,
        shared: note.is_some(),
        note: note.map(str::to_owned),
    }
}

#[test]
fn a_translation_divided_between_two_verses_is_owned_by_the_first() -> Result<(), BayaanError> {
    let engine = engine()?;
    let script = MushafScript::Madani1421;
    let surah = engine.get_verse_by_verse_surah(script, RewayahId::Warsh, 1, false, false)?;
    let parts = |row: &str| {
        surah
            .verses
            .iter()
            .find(|v| v.row_key == row)
            .map(|v| v.translation_parts.clone())
    };
    let note = "Translation of all of Hafs 1:7, which Warsh divides between verses 1:6 and 1:7.";
    assert_eq!(parts("1:6"), Some(vec![part("1:7", true, Some(note))]));
    assert_eq!(parts("1:7"), Some(vec![part("1:7", false, Some(note))]));
    assert_eq!(parts("basmala"), Some(vec![part("1:1", true, None)]));

    // Warsh joins Hafs 2:1 and 2:2, on the page projection too.
    let page = engine.get_verse_by_verse_page_for_rewayah(
        script,
        RewayahId::Warsh,
        2,
        false,
        false,
        bayaan_models::NumberingSystem::Arab,
    )?;
    let joined = page.entries.iter().find_map(|entry| match entry {
        bayaan_ffi::FfiReadingEntry::Verse { verse } if verse.row_key == "2:1" => Some(verse),
        _ => None,
    });
    assert_eq!(
        joined.map(|v| v.translation_parts.clone()),
        Some(vec![part("2:1", true, None), part("2:2", true, None)])
    );

    let hafs = engine.get_verse_by_verse_surah(script, RewayahId::Hafs, 1, false, false)?;
    for row in &hafs.verses {
        assert_eq!(row.translation_parts, [part(&row.row_key, true, None)]);
    }
    Ok(())
}

#[test]
fn a_reading_over_two_words_says_which_words() -> Result<(), BayaanError> {
    let engine = engine()?;
    let slot = |key: VerseKey, position| engine.mushaf_word_readings(key, position);

    let first = slot(verse(27, 20)?, 4)?.expect("27:20:4 differs");
    let second = slot(verse(27, 20)?, 5)?.expect("27:20:5 differs");
    let span = first.merged_span.expect("one reading over both words");
    assert_eq!(second.merged_span, Some(span));
    assert_eq!(
        (span.first_word_id, span.last_word_id),
        (first.word_id, second.word_id)
    );

    let single = slot(verse(106, 4)?, 4)?.expect("106:4:4 has verse ends");
    assert_eq!(single.merged_span, None);
    Ok(())
}

#[test]
fn a_verse_is_transliterated_as_in_the_react_native_app() -> Result<(), BayaanError> {
    let engine = engine()?;
    let basmala = verse(1, 1)?;
    assert_eq!(
        engine.get_verse_transliteration_markup(basmala)?,
        "Bismi All<u>a</u>hi a<b>l</b>rra<u>h</u>m<u>a</u>ni a<b>l</b>rra<u>h</u>eem<b>i</b>"
    );
    assert_eq!(
        engine.get_verse_transliteration(basmala)?,
        "Bismi Allahi alrrahmani alrraheemi"
    );
    let last = engine.get_verse_transliteration(verse(114, 6)?)?;
    assert!(!last.is_empty() && !last.contains(['<', '>']));
    Ok(())
}
