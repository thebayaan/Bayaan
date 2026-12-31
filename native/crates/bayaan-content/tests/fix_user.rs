// @ai-generated
//! Regression tests for the Home feed: Continue Listening cards, the rewayah and favorites shelves
//! and the random recitation picker.

use std::path::Path;

use bayaan_content::{
    CANONICAL_REWAYAT_REGISTRY, HomeFeedOptions, HomeShelfKind, ReciterCatalog,
    SituationalPickTarget, build_home_feed, pick_random_recitations,
};
use bayaan_db::{FavoriteReciter, ListeningHistoryEntry, UserDb};
use bayaan_models::LocalTimeContext;

fn noon() -> LocalTimeContext {
    LocalTimeContext {
        year: 2026,
        month: 7,
        day: 24,
        hour: 12,
        minute: 0,
        weekday: 6,
        tz_offset_seconds: 0,
    }
}

fn play(db: &UserDb, reciter: &str, surah: u16, upload: Option<&str>, at: i64) {
    let id = match upload {
        Some(upload) => format!("upload-{upload}"),
        None => format!("{reciter}:rw:{surah}"),
    };
    db.record_listening_history(
        &ListeningHistoryEntry {
            id,
            reciter_id: reciter.to_owned(),
            rewayat_id: Some("rw".to_owned()),
            surah_number: Some(surah),
            position_ms: 1_000,
            duration_ms: 60_000,
            is_user_upload: upload.is_some(),
            user_recitation_id: upload.map(str::to_owned),
            title_override: None,
            artist_override: None,
            play_count: 1,
            updated_at_ms: at,
        },
        true,
    )
    .expect("record");
}

fn continue_listening(db: &UserDb, recent_limit: u32) -> Vec<String> {
    let options = HomeFeedOptions {
        recent_limit,
        ..HomeFeedOptions::default()
    };
    let feed = build_home_feed(&noon(), Some(db), None, None, &options).expect("feed");
    let shelf = feed.shelf(HomeShelfKind::ContinueListening).expect("shelf");
    let ids: Vec<String> = shelf
        .listening_history
        .iter()
        .map(|e| e.id.clone())
        .collect();
    let activity: Vec<String> = feed
        .recent_activity
        .iter()
        .map(|a| a.entry.id.clone())
        .collect();
    assert_eq!(ids, activity);
    ids
}

// c08-1, f12-3, f19-1, c31-2, rs-040+2, rs-052#0
#[test]
fn continue_listening_has_one_card_per_reciter_and_at_most_ten() {
    let db = UserDb::open_in_memory().expect("db");
    play(&db, "B", 18, None, 1000);
    play(&db, "C", 67, None, 1001);
    play(&db, "A", 18, Some("up-1"), 1002);
    for surah in 78..=102 {
        play(&db, "A", surah, None, 2000 + i64::from(surah));
    }
    assert_eq!(
        continue_listening(&db, 20),
        ["A:rw:102", "upload-up-1", "C:rw:67", "B:rw:18"]
    );
    // After Remove, no older surah of A takes the card's place.
    db.remove_listening_history_entry("A:rw:102")
        .expect("remove");
    assert_eq!(
        continue_listening(&db, 20),
        ["upload-up-1", "C:rw:67", "B:rw:18"]
    );

    for i in 0..12 {
        play(&db, &format!("R{i}"), 1, None, 3000 + i);
    }
    let ids = continue_listening(&db, 20);
    assert_eq!((ids.len(), ids[0].as_str()), (10, "R11:rw:1"));
}

// f18-3, c09-1, f19-8
#[test]
fn rewayah_shelf_keeps_the_registry_order() {
    let catalogs = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../assets-linked/catalogs");
    let reciters = catalogs.join("reciters-fallback.json");
    if !reciters.is_file() {
        eprintln!("skipping: assets-linked/catalogs/reciters-fallback.json absent");
        return;
    }
    let slugs = catalogs.join("rewayat-slugs.json");
    let slugs = slugs.exists().then_some(slugs.as_path());
    let catalog = ReciterCatalog::from_json_files(&reciters, slugs).expect("catalog");
    let options = HomeFeedOptions::default();
    let feed = build_home_feed(&noon(), None, Some(&catalog), None, &options).expect("feed");
    let shelf = feed.shelf(HomeShelfKind::Rewayat).expect("shelf");
    let shown: Vec<&str> = shelf.rewayat.iter().map(|r| r.slug.as_str()).collect();
    let registry: Vec<&str> = CANONICAL_REWAYAT_REGISTRY
        .iter()
        .map(|info| info.slug)
        .filter(|slug| shown.contains(slug))
        .collect();
    assert_eq!(shown, registry);
    let names: Vec<&str> = shelf
        .rewayat
        .iter()
        .map(|r| r.display_name.as_str())
        .take(4)
        .collect();
    assert_eq!(names, ["Warsh", "Qalun", "Al-Bazzi", "Qunbul"]);
}

// utils/randomRecitation.ts keeps the first rewayah when several have the most surahs.
#[test]
fn random_recitation_uses_the_first_of_equally_long_rewayat() {
    let json = r#"[{"id":"r","name":"R","slug":"r","image_url":null,"rewayat":[
        {"id":"first","name":"Hafs A'n Assem","style":"murattal","server":"https://x/1/","surah_total":2,"surah_list":[36,37]},
        {"id":"last","name":"Warsh A'n Nafi'","style":"murattal","server":"https://x/2/","surah_total":2,"surah_list":[100,101]}]}]"#;
    let catalog = ReciterCatalog::from_json_str(json, None).expect("catalog");
    for seed in 0..20 {
        for pick in pick_random_recitations(&catalog, 2, seed) {
            assert_eq!(pick.rewayat_id, "first");
        }
    }
}

// useFavoriteReciters.ts shows the saved copy of a favourite the catalogue no longer lists.
#[test]
fn a_favourite_who_left_the_catalogue_stays_on_the_favorites_shelf() {
    let surahs: Vec<String> = (1..=114).map(|surah| surah.to_string()).collect();
    let listed = |id: &str, name: &str| {
        format!(
            r#"{{"id":"{id}","name":"{name}","slug":"{id}","image_url":null,"rewayat":[
            {{"id":"{id}-hafs","name":"Hafs A'n Assem","style":"murattal","server":"https://x/{id}/",
            "surah_total":114,"surah_list":[{}]}}]}}"#,
            surahs.join(",")
        )
    };
    let json = format!("[{},{}]", listed("other", "Other"), listed("kept", "Kept"));
    let catalog = ReciterCatalog::from_json_str(&json, None).expect("catalog");
    let db = UserDb::open_in_memory().expect("db");
    for (reciter_id, created_at_ms) in [("gone", 1), ("kept", 2)] {
        db.add_favorite_reciter(&FavoriteReciter {
            reciter_id: reciter_id.to_owned(),
            rewayat_id: None,
            created_at_ms,
        })
        .expect("favorite");
    }

    // Both orders of the shuffle are among these seeds.
    for session_seed in 0..10 {
        let options = HomeFeedOptions {
            session_seed,
            ..HomeFeedOptions::default()
        };
        let feed =
            build_home_feed(&noon(), Some(&db), Some(&catalog), None, &options).expect("feed");
        let shelf = feed.shelf(HomeShelfKind::Favorites).expect("shelf");
        assert!(shelf.is_visible);
        let mut shown: Vec<(&str, &str, usize)> = shelf
            .reciters
            .iter()
            .map(|r| (r.id.as_str(), r.name.as_str(), r.rewayat.len()))
            .collect();
        shown.sort_unstable();
        assert_eq!(shown, [("gone", "Reciter", 0), ("kept", "Kept", 1)]);

        // Picks are made for the favourite that can be played, wherever the other landed.
        let picked: Vec<&str> = feed
            .situational
            .situational_picks
            .iter()
            .filter_map(|pick| match &pick.target {
                SituationalPickTarget::Surah { reciter_id, .. } => reciter_id.as_deref(),
                _ => None,
            })
            .collect();
        assert!(!picked.is_empty());
        assert!(picked.iter().all(|id| *id == "kept"), "{picked:?}");
    }
}
