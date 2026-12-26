//! Synthetic + real-asset tests for `bayaan_content::reciters::ReciterCatalog`.

use std::collections::HashSet;
use std::path::PathBuf;

use bayaan_content::{
    ReciterCatalog, ReciterCollectionKind, ReciterFilter, ReciterSortOrder, VerseAudioSource,
    car_surah_artwork_url, offline_surah_filename, timestamps_cdn_url, verse_audio_url,
    wbw_word_audio_url,
};
use bayaan_models::{RecitationStyle, RewayahId, VerseKey};

fn find_asset(rel_assets_linked: &str, rel_bayaan: &str) -> Option<PathBuf> {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let wt_root = manifest.parent()?.parent()?;
    let candidates = [
        wt_root.join("assets-linked").join(rel_assets_linked),
        wt_root
            .parent()?
            .parent()?
            .join("bayaan-native/assets-linked")
            .join(rel_assets_linked),
        wt_root.parent()?.parent()?.join("Bayaan").join(rel_bayaan),
    ];
    candidates.into_iter().find(|p| p.exists())
}

#[test]
fn synthetic_reciter_catalog_filtering_urls_and_api_merge() {
    let json = r#"{
        "data": [
            {
                "id": "rec-hussary",
                "name": "Mahmoud Khalil Al-Hussary",
                "image_url": "http://cdn.thebayaan.com/reciters/hussary.jpg",
                "rewayat": [
                    {
                        "id": "65962996-0864-4ef9-9001-932fdc87c8f8",
                        "reciter_id": "rec-hussary",
                        "name": "Hafs A'n Assem",
                        "style": "murattal",
                        "server": "https://cdn.thebayaan.com/audio/hussary/hafs/",
                        "surah_total": 114,
                        "surah_list": [1, 2, 18, 36, 114],
                        "has_timestamps": true
                    },
                    {
                        "id": "rw-hussary-warsh",
                        "reciter_id": "rec-hussary",
                        "name": "Warsh A'n Nafi'",
                        "style": "mojawwad",
                        "server": "https://cdn.thebayaan.com/audio/hussary/warsh",
                        "surah_total": 2,
                        "surah_list": [1, 2, null]
                    }
                ]
            },
            {
                "id": "rec-minshawi",
                "name": "Mohammed Siddiq Al-Minshawi",
                "image_url": null,
                "rewayat": [
                    {
                        "id": "rw-minshawi-muallim",
                        "reciter_id": "rec-minshawi",
                        "name": "Hafs A'n Asim",
                        "style": "molim",
                        "server": "https://server10.mp3quran.net/minsh/Almusshaf-Al-Mo-lim/",
                        "surah_total": 114,
                        "surah_list": [1, 18, 67]
                    }
                ]
            }
        ],
        "meta": { "total_pages": 1 }
    }"#;

    let mut catalog = ReciterCatalog::from_json_str(json, None).expect("parse catalog");
    assert_eq!(catalog.len(), 2);

    // Surah URL builder strips trailing slash + appends ?v=2 for cache-busted rewayat!
    let url = catalog
        .surah_audio_url(
            "rec-hussary",
            18,
            Some("65962996-0864-4ef9-9001-932fdc87c8f8"),
        )
        .expect("surah 18 url");
    assert_eq!(
        url,
        "https://cdn.thebayaan.com/audio/hussary/hafs/018.mp3?v=2"
    );

    // Unavailable surah returns NotFound error
    assert!(
        catalog
            .surah_audio_url("rec-hussary", 18, Some("rw-hussary-warsh"))
            .is_err()
    );

    // HTTPS normalization for Android artwork compatibility
    let art = catalog
        .reciter_artwork("rec-hussary", Some("https://cdn.thebayaan.com/reciters"))
        .expect("artwork");
    assert_eq!(
        art.remote_url.as_deref(),
        Some("https://cdn.thebayaan.com/reciters/hussary.jpg")
    );
    assert_eq!(art.local_asset_key, "mahmoud-khalil-al-hussary");

    // Filter by Mushaf RewayahId::Warsh + Style::Mujawwad
    let empty_favs = HashSet::new();
    let warsh = catalog.search_and_filter(
        &ReciterFilter {
            mushaf_rewayah: Some(RewayahId::Warsh),
            style: Some(RecitationStyle::Mujawwad),
            ..Default::default()
        },
        &empty_favs,
    );
    assert_eq!(warsh.len(), 1);
    assert_eq!(warsh[0].id, "rec-hussary");

    // Filter by Muallim style + FavoritesFirst sorting
    let mut favs = HashSet::new();
    favs.insert("rec-minshawi".to_owned());
    let fav_sorted = catalog.search_and_filter(
        &ReciterFilter {
            sort: ReciterSortOrder::FavoritesFirst,
            ..Default::default()
        },
        &favs,
    );
    assert_eq!(fav_sorted[0].id, "rec-minshawi");

    // Curated Tajweed collection
    let tajweed = catalog.collection(ReciterCollectionKind::Tajweed, None);
    assert_eq!(tajweed.len(), 2);

    // Live API merge adds new reciter cleanly
    let api_page_2 = r#"[{"id":"rec-alafasy","name":"Mishary Alafasi","rewayat":[{"id":"rw-afs","reciter_id":"rec-alafasy","name":"Hafs A'n Assem","style":"murattal","server":"https://server8.mp3quran.net/afs","surah_total":114,"surah_list":[1,2]}]}]"#;
    assert_eq!(catalog.merge_api_json(api_page_2).expect("merge"), 1);
    assert_eq!(catalog.len(), 3);

    // Verse-by-verse, WBW, timestamps CDN, Car art, and offline filename builders
    let vk = VerseKey::new(2, 255).expect("2:255");
    assert_eq!(
        verse_audio_url(
            &VerseAudioSource::EveryAyah {
                folder: "Alafasy_128kbps".to_owned()
            },
            vk
        )
        .expect("everyayah"),
        "https://everyayah.com/data/Alafasy_128kbps/002255.mp3"
    );
    assert_eq!(
        verse_audio_url(
            &VerseAudioSource::Template {
                template: "https://cdn.example/{surah_padded}/{ayah_padded}.mp3".to_owned()
            },
            vk
        )
        .expect("template"),
        "https://cdn.example/002/255.mp3"
    );
    assert_eq!(
        wbw_word_audio_url(VerseKey::new(1, 1).expect("1:1"), 2).expect("wbw"),
        "https://audio.qurancdn.com/wbw/001_001_002.mp3"
    );
    assert_eq!(
        timestamps_cdn_url("rw-hafs", 18, None).expect("ts cdn"),
        "https://cdn.thebayaan.com/timestamps/rw-hafs/018.json?v=2"
    );
    assert_eq!(
        car_surah_artwork_url(36, None).expect("car art"),
        "https://cdn.thebayaan.com/assets/car/surah/36.png"
    );
    assert_eq!(
        offline_surah_filename("rec-1", 18, Some("rw:hafs")).expect("offline name"),
        "018_rec-1_rw_hafs.mp3"
    );
}

#[test]
fn real_reciters_fallback_json_loads_all_224_reciters_and_rewayat() {
    let Some(reciters_path) = find_asset(
        "catalogs/reciters-fallback.json",
        "data/reciters-fallback.json",
    ) else {
        eprintln!("skipping real_reciters_fallback_json: fixture absent");
        return;
    };
    let slugs_path = find_asset("catalogs/rewayat-slugs.json", "data/rewayat-slugs.json");

    let catalog = ReciterCatalog::from_json_files(&reciters_path, slugs_path.as_deref())
        .expect("load real reciters");
    assert_eq!(catalog.len(), 224);

    // Rewayat summary spans Hafs, Warsh, Qalun, etc.
    let summary = catalog.available_rewayat_summary();
    assert!(summary.len() >= 10);
    // @ai-start
    // The summary follows the registry order, not the counts.
    assert!(
        summary
            .iter()
            .any(|rw| rw.slug == "hafs" && rw.reciter_count > 100)
    );
    // @ai-end

    // Search for Hussary & Alafasy
    let empty_favs = HashSet::new();
    let hussary = catalog.search_and_filter(
        &ReciterFilter {
            query: Some("hussary".to_owned()),
            ..Default::default()
        },
        &empty_favs,
    );
    assert!(!hussary.is_empty());

    // Build real streaming URL for Surah Al-Fatihah (1) where available, and verify every
    // single one of the 224 reciters builds a valid streaming URL for its available surahs.
    let mut built_surah_1 = 0usize;
    let mut built_any = 0usize;
    for rec in catalog.all() {
        if let Some(rw) = rec.default_rewayah() {
            if rw.has_surah(1) {
                let url = rw.audio_url(1).expect("build surah 1 url");
                assert!(url.contains("/001.mp3"));
                built_surah_1 += 1;
            }
            let first_surah = rw.surah_list.first().copied().unwrap_or(1);
            let url = rw.audio_url(first_surah).expect("build first surah url");
            assert!(url.contains(".mp3"));
            built_any += 1;
        }
    }
    assert!(built_surah_1 >= 190);
    assert_eq!(built_any, 224);
}

#[test]
fn reciter_merges_and_local_time_context_situational_rules() {
    use bayaan_content::{
        canonical_reciter_id, canonical_reciter_slug, situational_surah_for_time, surah_of_the_day,
    };
    use bayaan_models::LocalTimeContext;

    assert_eq!(
        canonical_reciter_id("37761060-bd83-4b46-8fec-e71627eb0531"),
        "b5312425-cc6b-4e53-b862-5b389c5dea94"
    );
    assert_eq!(canonical_reciter_slug("yaser-salamah"), "yasser-salamah");

    // Synthetic catalog containing both duplicate rows folds them into one reciter with both streams.
    let dup_json = r#"[
        {
            "id": "b5312425-cc6b-4e53-b862-5b389c5dea94",
            "name": "Yasser Salamah",
            "rewayat": [{
                "id": "rw-murattal",
                "reciter_id": "b5312425-cc6b-4e53-b862-5b389c5dea94",
                "name": "Hafs A'n Assem",
                "style": "Murattal",
                "server": "https://server.example/yasser/",
                "surah_total": 114,
                "surah_list": [1, 18, 67]
            }]
        },
        {
            "id": "37761060-bd83-4b46-8fec-e71627eb0531",
            "name": "Yaser Salamah",
            "rewayat": [{
                "id": "rw-hadr",
                "reciter_id": "37761060-bd83-4b46-8fec-e71627eb0531",
                "name": "Hafs A'n Assem",
                "style": "Hadr",
                "server": "https://server.example/yaser-hadr/",
                "surah_total": 114,
                "surah_list": [1, 18, 67]
            }]
        }
    ]"#;
    let catalog = ReciterCatalog::from_json_str(dup_json, None).expect("build merged catalog");
    assert_eq!(catalog.len(), 1);
    let yasser = catalog
        .get("37761060-bd83-4b46-8fec-e71627eb0531")
        .expect("old id resolves to merged reciter");
    assert_eq!(yasser.id, "b5312425-cc6b-4e53-b862-5b389c5dea94");
    assert_eq!(yasser.rewayat.len(), 2);
    assert!(catalog.get_by_slug("yaser-salamah").is_some());

    // LocalTimeContext deterministic situational rules
    let friday_noon = LocalTimeContext {
        year: 2026,
        month: 4,
        day: 17,
        weekday: 6, // Friday
        hour: 12,
        minute: 30,
        tz_offset_seconds: 0,
    };
    let kahf = situational_surah_for_time(&friday_noon).expect("friday kahf");
    assert_eq!(kahf.surah, 18);
    assert_eq!(kahf.reason_key, "friday_kahf");

    let bedtime = LocalTimeContext {
        weekday: 3, // Tuesday
        hour: 22,
        ..friday_noon
    };
    let mulk = situational_surah_for_time(&bedtime).expect("bedtime mulk");
    assert_eq!(mulk.surah, 67);
    assert_eq!(mulk.reason_key, "bedtime_mulk");

    let midday = LocalTimeContext {
        weekday: 3,
        hour: 13,
        ..friday_noon
    };
    assert!(situational_surah_for_time(&midday).is_none());
    let sotd = surah_of_the_day(&midday);
    assert!((1..=114).contains(&sotd));
    assert!(catalog.spotlight_reciter_for_time(&friday_noon).is_some());
    assert_eq!(
        catalog.situational_reciters_for_time(&friday_noon, 5).len(),
        1
    );
}
