// @ai-generated
//! Verse marks of the shown rewayah, recent reading places, the Allah-name highlight switch and
//! the imported reading session.

use std::path::PathBuf;
use std::sync::Arc;

use bayaan_ffi::{
    BayaanEngine, FfiAnnotatedHighlight, FfiAnnotationBatchChanges, FfiAppSettingsPatch,
    FfiFlatBookmark, FfiHighlightColor, FfiIosMigrationPaths, FfiMemoryTier, FfiMultiVerseNote,
    FfiRecentRead, FfiUnitAnnotationMarks,
};
use bayaan_models::{AllahNameHighlightColor, BayaanError, LanguageCode, RewayahId, VerseKey};

fn engine_with_assets() -> Result<Arc<BayaanEngine>, BayaanError> {
    let assets = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../assets-linked");
    BayaanEngine::open_fast(
        assets.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
}

fn bookmark(anchor: &str, surah: u16, ayah: u16) -> FfiFlatBookmark {
    FfiFlatBookmark {
        id: format!("bm-{anchor}"),
        verse_key: anchor.to_owned(),
        surah_number: surah,
        ayah_number: ayah,
        page_number: None,
        label: None,
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1,
        updated_at_ms: 1,
    }
}

fn unit<'a>(marks: &'a [FfiUnitAnnotationMarks], key: &str) -> Option<&'a FfiUnitAnnotationMarks> {
    marks.iter().find(|mark| mark.unit_key == key)
}

#[test]
fn marks_follow_the_verses_of_the_shown_rewayah() -> Result<(), BayaanError> {
    let engine = engine_with_assets()?;
    // Warsh ends a verse inside Hafs 1:7, and its 2:5 is Hafs 2:6.
    engine.add_flat_bookmark(bookmark("1:7", 1, 7))?;
    engine.upsert_annotated_highlight(FfiAnnotatedHighlight {
        id: "hl".to_owned(),
        verse_key: "2:6".to_owned(),
        surah_number: 2,
        ayah_number: 6,
        color: FfiHighlightColor::Green,
        page_number: None,
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1,
        updated_at_ms: 1,
    })?;
    engine.add_multi_verse_note(FfiMultiVerseNote {
        id: "note".to_owned(),
        verse_key: "2:6".to_owned(),
        surah_number: 2,
        ayah_number: 6,
        content: "note".to_owned(),
        verse_keys: vec!["2:6".to_owned()],
        tags: Vec::new(),
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1,
        updated_at_ms: 1,
    })?;

    let first = engine.unit_annotations_for_surah(RewayahId::Warsh, 1)?;
    for key in ["1:6", "1:7"] {
        let mark = unit(&first, key).expect("both halves are marked");
        assert_eq!(mark.bookmark_row_keys, ["1:7"]);
        assert_eq!(mark.highlight_color, None);
    }
    let second = engine.unit_annotations_for_surah(RewayahId::Warsh, 2)?;
    assert_eq!(second.len(), 1);
    assert_eq!(second[0].unit_key, "2:5");
    assert_eq!(second[0].highlight_row_keys, ["2:6"]);
    assert_eq!(second[0].highlight_color, Some(FfiHighlightColor::Green));
    assert_eq!(second[0].note_ids, ["note"]);

    // The row keys are what takes the mark off again.
    engine.apply_annotation_changes(
        FfiAnnotationBatchChanges {
            remove_bookmarks: first[0].bookmark_row_keys.clone(),
            remove_highlights: second[0].highlight_row_keys.clone(),
            ..FfiAnnotationBatchChanges::default()
        },
        2,
    )?;
    assert!(
        engine
            .unit_annotations_for_surah(RewayahId::Warsh, 1)?
            .is_empty()
    );
    let second = engine.unit_annotations_for_surah(RewayahId::Warsh, 2)?;
    assert!(second[0].highlight_row_keys.is_empty());
    assert_eq!(second[0].highlight_color, None);

    assert!(
        engine
            .unit_annotations_for_surah(RewayahId::Warsh, 115)
            .is_err()
    );
    Ok(())
}

fn pages(reads: &[FfiRecentRead]) -> Vec<u16> {
    reads.iter().map(|read| read.page).collect()
}

#[test]
fn recent_reads_keep_the_places_left_by_jumps() -> Result<(), BayaanError> {
    let engine = BayaanEngine::in_memory()?;
    assert!(engine.list_recent_reads()?.is_empty());

    engine.start_recent_read(2, 2, 10)?;
    let turned = engine.update_active_read(2, 3, 20)?;
    assert_eq!(
        turned,
        [FfiRecentRead {
            surah_id: Some(2),
            page: 3,
            timestamp_ms: 20,
        }]
    );

    assert_eq!(pages(&engine.start_recent_read(36, 440, 30)?), [440, 3]);
    let resumed = engine.resume_recent_read(1, 40)?;
    assert_eq!(pages(&resumed), [3, 440]);
    assert_eq!(resumed[0].timestamp_ms, 40);
    assert_eq!(engine.resume_recent_read(u32::MAX, 50)?, resumed);
    assert_eq!(engine.list_recent_reads()?, resumed);

    engine.clear_recent_reads()?;
    assert!(engine.list_recent_reads()?.is_empty());
    Ok(())
}

#[test]
fn the_highlight_switch_brings_the_chosen_colour_back() -> Result<(), BayaanError> {
    let engine = BayaanEngine::in_memory()?;
    let on = engine.set_allah_name_highlight_enabled(true)?;
    assert_eq!(
        on.allah_name_highlight_color,
        Some(AllahNameHighlightColor::Gold)
    );

    engine.update_app_settings(FfiAppSettingsPatch {
        set_allah_name_highlight: true,
        allah_name_highlight_color: Some(AllahNameHighlightColor::Emerald),
        ..FfiAppSettingsPatch::default()
    })?;
    let off = engine.set_allah_name_highlight_enabled(false)?;
    assert_eq!(off.allah_name_highlight_color, None);
    assert_eq!(
        engine.get_preference("mushaf.allahNameHighlightColor".to_owned())?,
        Some("\"emerald\"".to_owned())
    );
    // A second "off" has no colour to save and keeps the saved one.
    engine.set_allah_name_highlight_enabled(false)?;

    let on = engine.set_allah_name_highlight_enabled(true)?;
    assert_eq!(
        on.allah_name_highlight_color,
        Some(AllahNameHighlightColor::Emerald)
    );
    assert_eq!(engine.get_app_settings()?, on);
    Ok(())
}

#[test]
fn an_imported_colour_comes_back_when_the_highlight_is_turned_on() -> Result<(), BayaanError> {
    let engine = BayaanEngine::in_memory()?;
    // What the RN import leaves for a switched-off highlight.
    engine.set_preference(
        "mushaf.allahNameHighlightColor".to_owned(),
        "\"rose\"".to_owned(),
        1,
    )?;
    let on = engine.set_allah_name_highlight_enabled(true)?;
    assert_eq!(
        on.allah_name_highlight_color,
        Some(AllahNameHighlightColor::Rose)
    );
    Ok(())
}

/// Imports a reading session saved on `surah_page` with the last-read page 293.
fn imported_verse(surah_page: &str, surah: &str) -> Result<Option<VerseKey>, BayaanError> {
    let engine = BayaanEngine::in_memory()?;
    for (key, value) in [
        ("mushaf_session.lastReadPage", "293"),
        ("mushaf_session.lastReadSurahPage", surah_page),
        ("mushaf_session.lastReadSurahId", surah),
    ] {
        engine.set_preference(key.to_owned(), value.to_owned(), 1)?;
    }
    let missing = std::env::temp_dir().join("bayaan-reading-marks-no-rn-data");
    let dir = |name: &str| missing.join(name).to_string_lossy().into_owned();
    engine.migrate_ios_rn_v2(
        FfiIosMigrationPaths {
            documents_dir: dir("Documents"),
            sqlite_dir: dir("Documents/SQLite"),
            async_storage_dir: dir("AsyncStorage"),
            app_group_dir: dir("AppGroup"),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        },
        None,
    )?;
    let session = engine.get_mushaf_session_state()?.expect("seeded session");
    assert_eq!(session.page, 293);
    Ok(session.last_verse_key)
}

#[test]
fn the_imported_session_keeps_the_surah_of_its_page() -> Result<(), BayaanError> {
    assert_eq!(imported_verse("293", "18")?, Some(VerseKey::new(18, 1)?));
    // A surah saved with another page says nothing about this one.
    assert_eq!(imported_verse("292", "18")?, None);
    assert_eq!(imported_verse("293", "115")?, None);
    Ok(())
}
