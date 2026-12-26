// @ai-generated
//! Continue Listening through the exported engine calls.

use bayaan_content::RECITER_MERGES;
use bayaan_ffi::{BayaanEngine, BayaanEngineConfig, FfiListeningHistoryEntry};
use bayaan_models::BayaanError;

fn entry(reciter: &str, surah: u16, at: i64) -> FfiListeningHistoryEntry {
    FfiListeningHistoryEntry {
        id: format!("{reciter}-w-{surah}"),
        reciter_id: reciter.to_owned(),
        rewayat_id: Some("w".to_owned()),
        surah_number: Some(surah),
        position_ms: at as u64,
        duration_ms: 90_000,
        is_user_upload: false,
        user_recitation_id: None,
        title_override: None,
        artist_override: None,
        play_count: 1,
        updated_at_ms: at,
    }
}

// f12-5, f19-2, and-021#6
#[test]
fn a_cleared_track_is_not_recreated_by_its_next_position_update() -> Result<(), BayaanError> {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;
    engine.record_listening_history(entry("A", 78, 1), true)?;
    engine.record_listening_history(entry("A", 79, 2), true)?;
    let tick = |surah| {
        engine.update_listening_position("A".to_owned(), Some("w".to_owned()), surah, 9, 0, 9)
    };
    assert!(engine.remove_listening_history_entry("A-w-79".to_owned())?);
    tick(79)?;
    assert!(engine.list_listening_history(10)?.is_empty());
    engine.record_listening_history(entry("A", 79, 10), true)?;
    assert_eq!(engine.clear_listening_history()?, 1);
    tick(79)?;
    assert!(engine.list_listening_history(10)?.is_empty());
    Ok(())
}

// f12-6: merging reciters keeps the newer position of the same recitation.
#[test]
fn applying_reciter_merges_keeps_the_newer_position() -> Result<(), BayaanError> {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;
    let merge = &RECITER_MERGES[0];
    engine.record_listening_history(entry(merge.from_id, 18, 100), true)?;
    engine.record_listening_history(entry(merge.to_id, 18, 200), true)?;
    engine.apply_reciter_merges()?;
    let rows = engine.list_listening_history(10)?;
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].reciter_id, merge.to_id);
    assert_eq!(rows[0].position_ms, 200);
    Ok(())
}
