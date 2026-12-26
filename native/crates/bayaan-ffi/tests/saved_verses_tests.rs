// @ai-generated
//! Saved verses, shared text and library lookups, read from the bundled assets.

use std::path::PathBuf;
use std::sync::Arc;

use bayaan_ffi::{BayaanEngine, FfiCustomReciter, FfiDownloadedSurah, FfiMemoryTier};
use bayaan_models::{BayaanError, LanguageCode, MushafScript, RewayahId, VerseKey};

const END_OF_AYAH: char = '\u{06DD}';

fn engine() -> Result<Arc<BayaanEngine>, BayaanError> {
    let assets = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../assets-linked");
    BayaanEngine::open_fast(
        assets.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
}

fn keys(keys: &[&str]) -> Vec<String> {
    keys.iter().map(|key| (*key).to_owned()).collect()
}

fn without_markers(text: &str) -> Vec<&str> {
    text.split(' ')
        .map(|word| word.split(END_OF_AYAH).next().unwrap_or_default())
        .filter(|word| !word.is_empty())
        .collect()
}

#[test]
fn shared_text_of_a_split_verse_holds_only_its_own_words() -> Result<(), BayaanError> {
    let engine = engine()?;
    // Warsh ends a verse in the middle of Hafs 1:7.
    let texts = engine.get_verse_unit_texts(RewayahId::Warsh, keys(&["1:6", "1:7"]))?;
    let whole = engine.get_verse_arabic_text(RewayahId::Warsh, VerseKey::new(1, 7)?)?;

    let sixth = without_markers(&texts[0]);
    let seventh = without_markers(&texts[1]);
    assert!(!sixth.is_empty() && !seventh.is_empty());
    assert_eq!([sixth, seventh].concat(), without_markers(&whole));
    assert!(texts.iter().all(|text| text.contains(END_OF_AYAH)));

    assert!(
        engine
            .get_verse_unit_texts(RewayahId::Warsh, keys(&["1:8"]))
            .is_err()
    );
    Ok(())
}

#[test]
fn saved_verses_are_named_in_their_own_rewayah() -> Result<(), BayaanError> {
    let engine = engine()?;
    let describe =
        |verse_keys: &[&str]| engine.describe_saved_verse(RewayahId::Warsh, keys(verse_keys));

    // Warsh joins Hafs 2:1 and 2:2, so its numbers run one behind.
    let shifted = describe(&["2:6"])?;
    assert_eq!(shifted.label, "2:5");
    assert_eq!(shifted.unit_keys, ["2:5"]);
    assert_eq!(
        shifted.text,
        engine.get_verse_unit_texts(RewayahId::Warsh, keys(&["2:5"]))?[0]
    );

    // Both parts of a split verse, then each part by its word anchor.
    assert_eq!(describe(&["1:7"])?.label, "1:6-7");
    assert_eq!(describe(&["1:7:1"])?.label, "1:6");
    assert_eq!(describe(&["1:7:5"])?.label, "1:7");

    // A note over a surah boundary keeps reading order whatever order it was stored in.
    let note = describe(&["3:2", "2:286"])?;
    assert_eq!(note.label, "2:285 - 3:1");
    assert_eq!(note.unit_keys, ["2:285", "3:1"]);
    Ok(())
}

#[test]
fn a_verse_the_rewayah_does_not_number_keeps_its_hafs_reference() -> Result<(), BayaanError> {
    let engine = engine()?;
    let basmala = engine.describe_saved_verse(RewayahId::Warsh, keys(&["1:1"]))?;
    assert_eq!(basmala.label, "Hafs 1:1");
    assert!(basmala.unit_keys.is_empty() && basmala.text.is_empty());

    let broken = engine.describe_saved_verse(RewayahId::Warsh, keys(&["not a verse"]))?;
    assert_eq!(broken.label, "");
    Ok(())
}

#[test]
fn a_download_without_a_rewayah_plays_only_for_the_first_one() -> Result<(), BayaanError> {
    let engine = engine()?;
    // Abdul Basit's first catalogue rewayah is not Hafs.
    let reciter = engine
        .get_reciter("2821b3d7-ef99-49b2-9f45-bac57f8c3235".to_owned())?
        .filter(|reciter| reciter.rewayat.len() > 1)
        .ok_or_else(|| BayaanError::NotFound {
            entity: "reciter".to_owned(),
            key: "with several rewayat".to_owned(),
        })?;
    engine.upsert_downloaded_surah(FfiDownloadedSurah {
        reciter_id: reciter.id.clone(),
        rewayat_id: String::new(),
        surah_number: 18,
        local_path: "downloads/018.mp3".to_owned(),
        file_size_bytes: 1,
        downloaded_at_ms: 1,
    })?;

    let find = |stream: &str| {
        engine.find_download_for_playback(reciter.id.clone(), 18, Some(stream.to_owned()))
    };
    let first = &reciter.rewayat[0];
    let second = &reciter.rewayat[1];
    let found = find(&first.id)?.map(|row| row.local_path);
    assert_eq!(found.as_deref(), Some("downloads/018.mp3"));
    assert!(find(&second.id)?.is_none());
    Ok(())
}

#[test]
fn custom_reciters_are_found_without_exact_spelling() -> Result<(), BayaanError> {
    let engine = engine()?;
    engine.upsert_custom_reciter(FfiCustomReciter {
        id: "own-1".to_owned(),
        name: "أحمد".to_owned(),
        image_uri: None,
        created_at_ms: 1,
    })?;
    let hits = engine.search_custom_reciters("احمد".to_owned(), Some(3))?;
    assert_eq!(hits.len(), 1);
    assert_eq!(hits[0].id, "own-1");
    assert!(
        engine
            .search_custom_reciters("زيد".to_owned(), None)?
            .is_empty()
    );
    Ok(())
}

/// The IndoPak font lacks eight marks. An app that never hears of them leaves Quranic marks out.
#[test]
fn marks_the_indopak_font_lacks_reach_the_apps() -> Result<(), BayaanError> {
    let engine = engine()?;
    let mut marks = 0;
    for page in 3..=5 {
        let shaped =
            engine.shape_mushaf_page(MushafScript::IndoPak, page, 1080.0, 0.0, false, false)?;
        for line in &shaped.lines {
            assert_eq!(
                line.fallback_font_family.is_some(),
                !line.fallback_glyphs.is_empty(),
                "page {page} line {}",
                line.line_number
            );
            assert_ne!(line.fallback_font_family, Some(String::new()));
            for glyph in &line.fallback_glyphs {
                assert_ne!(glyph.glyph_id, 0);
                assert!(line.words.iter().any(|w| Some(w.word_id) == glyph.word_id));
            }
            marks += line.fallback_glyphs.len();
        }
    }
    assert!(marks > 0, "these pages have marks the font lacks");
    Ok(())
}

#[test]
fn a_search_in_the_favourites_ranks_only_the_favourites() -> Result<(), BayaanError> {
    let engine = engine()?;
    let reciters = engine.search_reciters(None, None, None, false)?;
    let id_of = |name: &str| {
        reciters
            .iter()
            .find(|r| r.name.contains(name))
            .map(|r| r.id.clone())
    };
    let (Some(husary), Some(minshawi)) = (id_of("Hussary"), id_of("Minshawi")) else {
        panic!("both reciters are in the bundled catalogue");
    };
    let favourites = vec![minshawi.clone(), husary.clone()];

    let found = engine.rank_reciters_within("husary".to_owned(), favourites.clone(), None)?;
    assert_eq!(found, [husary]);
    // An empty search keeps the list and its order.
    let all = engine.rank_reciters_within(String::new(), favourites.clone(), None)?;
    assert_eq!(all, favourites);
    let gone = engine.rank_reciters_within("husary".to_owned(), vec!["gone".to_owned()], None)?;
    assert!(gone.is_empty());
    Ok(())
}
