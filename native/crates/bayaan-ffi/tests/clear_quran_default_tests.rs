// @ai-generated
//! What today's app added: a new installation reads The Clear Quran, a translation someone already
//! chose stays, and the players go down to a quarter speed.

#![deny(clippy::unwrap_used)]

use std::sync::Arc;

use bayaan_ffi::{BayaanEngine, FfiAppSettingsPatch};
use bayaan_models::LanguageCode;

fn engine() -> Arc<BayaanEngine> {
    BayaanEngine::in_memory().expect("engine")
}

#[test]
fn a_new_installation_reads_the_clear_quran() {
    let engine = engine();
    let settings = engine.get_app_settings().expect("settings");
    assert_eq!(settings.active_translation_ids, ["clear-quran"]);
    assert_eq!(
        engine.resolve_translation_fallback_after_delete(
            "en.pickthall".into(),
            "en.pickthall".into()
        ),
        "clear-quran"
    );
    let recommended = engine
        .get_recommended_content(LanguageCode::En)
        .expect("recommended");
    assert_eq!(recommended.translation_id.as_deref(), Some("clear-quran"));
}

#[test]
fn a_chosen_translation_stays() {
    let engine = engine();
    let chosen = engine
        .update_app_settings(FfiAppSettingsPatch {
            active_translation_ids: Some(vec!["saheeh".to_owned()]),
            ..FfiAppSettingsPatch::default()
        })
        .expect("choose");
    assert_eq!(chosen.active_translation_ids, ["saheeh"]);
    assert_eq!(
        engine
            .get_app_settings()
            .expect("settings")
            .active_translation_ids,
        ["saheeh"]
    );
}

#[test]
fn the_players_take_a_quarter_speed() {
    let engine = engine();
    engine.mushaf_player_set_rate(0.25).expect("set");
    assert_eq!(engine.mushaf_player_rate().expect("rate"), 0.25);
    engine.mushaf_player_set_rate(0.1).expect("set");
    assert_eq!(engine.mushaf_player_rate().expect("rate"), 0.25);

    let saved = engine
        .update_app_settings(FfiAppSettingsPatch {
            playback_speed: Some(0.25),
            ..FfiAppSettingsPatch::default()
        })
        .expect("save");
    assert_eq!(saved.playback_speed, 0.25);

    let presets = engine.audio_playback_speed_presets();
    // The main player's menu keeps today's speeds.
    assert_eq!(presets.options.first(), Some(&0.5));
    assert_eq!(presets.min_rate, 0.25);
}
