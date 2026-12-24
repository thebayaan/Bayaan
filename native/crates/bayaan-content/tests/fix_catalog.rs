// @ai-generated
//! Regression tests for the reciter catalogue, adhkar and QCF font fixes.

use std::collections::BTreeMap;
use std::path::PathBuf;

use bayaan_content::{
    AdhkarEngine, AdhkarSessionEvent, AdhkarSessionState, BUILT_IN_DEFAULT_RECITER_ID,
    CANONICAL_REWAYAT_REGISTRY, ReciterCatalog, SEARCH_FEATURED_RECITER_NAMES, SYSTEM_PLAYLISTS,
    audio_file_cache_version, build_reciters_cache_json, build_surah_audio_url,
    reduce_adhkar_session, shorten_category_title,
};
use serde_json::{Value, json};

const ABDULBASIT: &str = "2821b3d7-ef99-49b2-9f45-bac57f8c3235";
const HAFS: &str = "Hafs A'n Assem";
const WARSH: &str = "Warsh A'n Nafi'";

fn native_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..")
}

fn real_catalog() -> Option<ReciterCatalog> {
    let dir = native_dir().join("assets-linked/catalogs");
    let path = dir.join("reciters-fallback.json");
    if !path.is_file() {
        eprintln!("skipping: reciters-fallback.json is absent");
        return None;
    }
    let slugs = dir.join("rewayat-slugs.json");
    Some(
        ReciterCatalog::from_json_files(path, slugs.is_file().then_some(slugs.as_path()))
            .expect("real catalog"),
    )
}

fn stream(id: &str, name: &str, surahs: &[u16]) -> Value {
    json!({
        "id": id, "name": name, "style": "murattal",
        "server": format!("https://audio.example/{id}/"),
        "surah_total": surahs.len(), "surah_list": surahs,
    })
}

fn reciter(id: &str, name: &str, rewayat: &[Value]) -> Value {
    json!({"id": id, "name": name, "rewayat": rewayat})
}

fn catalog(reciters: &[Value]) -> ReciterCatalog {
    ReciterCatalog::from_json_str(&json!(reciters).to_string(), None).expect("catalog")
}

fn page(reciters: &[Value]) -> String {
    json!({"data": reciters, "meta": {"total_pages": 2}}).to_string()
}

fn ids(cat: &ReciterCatalog) -> Vec<&str> {
    cat.all().iter().map(|r| r.id.as_str()).collect()
}

fn all_surahs() -> Vec<u16> {
    (1..=114).collect()
}

// ── Default reciter and rewayah ─────────────────────────────────────────────

#[test]
fn default_reciter_falls_back_like_rn() {
    let hafs = [stream("h", HAFS, &[1])];
    let warsh = [stream("w", WARSH, &[1])];
    let mishary = reciter(BUILT_IN_DEFAULT_RECITER_ID, "Mishary Alafasi", &hafs);
    let a = reciter("a", "A", &warsh);
    let b = reciter("b", "B", &hafs);
    let id =
        |cat: &ReciterCatalog, picked| cat.resolve_default_reciter(picked).map(|r| r.id.clone());

    let full = catalog(&[a.clone(), b.clone(), mishary]);
    assert_eq!(id(&full, Some("a")).as_deref(), Some("a"));
    assert_eq!(
        id(&full, None).as_deref(),
        Some(BUILT_IN_DEFAULT_RECITER_ID)
    );
    assert_eq!(
        id(&full, Some("gone")).as_deref(),
        Some(BUILT_IN_DEFAULT_RECITER_ID)
    );
    assert_eq!(id(&catalog(&[a.clone(), b]), None).as_deref(), Some("b"));
    assert_eq!(id(&catalog(&[a]), None).as_deref(), Some("a"));
    assert_eq!(id(&catalog(&[]), None), None);
}

#[test]
fn default_playback_is_hafs_first_and_honours_the_saved_rewayah() {
    let Some(cat) = real_catalog() else { return };
    let warsh_id = cat.get(ABDULBASIT).expect("abdulbasit").rewayat[0]
        .id
        .clone();

    let (rec, rw) = cat
        .default_playback(Some(ABDULBASIT), None, 1)
        .expect("default stream");
    assert_eq!((rec.id.as_str(), rw.slug.as_str()), (ABDULBASIT, "hafs"));
    assert_eq!(rw.raw_style, "murattal");

    let (_, rw) = cat
        .default_playback(Some(ABDULBASIT), Some(&warsh_id), 1)
        .expect("saved stream");
    assert_eq!(
        (rw.id.as_str(), rw.slug.as_str()),
        (warsh_id.as_str(), "warsh")
    );

    // Mishary's first rewayah has six surahs, and Al-Kahf is not one of them.
    let (rec, rw) = cat.default_playback(None, None, 18).expect("Al-Kahf");
    assert_eq!(rec.id, BUILT_IN_DEFAULT_RECITER_ID);
    assert_eq!((rw.slug.as_str(), rw.surah_total), ("hafs", 114));
}

#[test]
fn default_playback_skips_streams_without_the_surah() {
    let cat = catalog(&[reciter(
        "a",
        "A",
        &[stream("w", WARSH, &[1, 2]), stream("h", HAFS, &[1])],
    )]);
    let play = |preferred, surah| {
        cat.default_playback(Some("a"), preferred, surah)
            .map(|(_, rw)| rw.id.as_str())
    };
    assert_eq!(play(None, 1), Some("h"));
    assert_eq!(play(None, 2), Some("w"));
    assert_eq!(play(Some("h"), 2), Some("w"));
    assert_eq!(play(None, 3), None);
}

#[test]
fn default_rewayah_is_the_first_hafs_whatever_its_style() {
    let mut mujawwad = stream("h1", HAFS, &[1]);
    mujawwad["style"] = json!("mojawwad");
    let cat = catalog(&[reciter(
        "a",
        "A",
        &[stream("w", WARSH, &[1]), mujawwad, stream("h2", HAFS, &[1])],
    )]);
    let rec = &cat.all()[0];
    assert_eq!(rec.default_rewayah().map(|rw| rw.id.as_str()), Some("h1"));
    let order: Vec<&str> = rec
        .hafs_first_rewayat()
        .iter()
        .map(|r| r.id.as_str())
        .collect();
    assert_eq!(order, ["h1", "w", "h2"]);
}

#[test]
fn widget_playback_takes_the_fullest_stream_and_the_first_on_a_tie() {
    let partial = || stream("kisai", "AlDorai A'n Al-Kisa'ai", &[12, 14, 25, 87, 97, 99]);
    let hafs = || stream("hafs", HAFS, &all_surahs());
    let warsh = || stream("warsh", WARSH, &all_surahs());
    let cat = catalog(&[
        reciter("a", "A", &[partial(), hafs(), warsh()]),
        reciter("b", "B", &[partial(), warsh(), hafs()]),
        reciter("c", "C", &[partial()]),
    ]);
    let play = |id, surah, ayah| {
        cat.widget_playback(id, Some("b"), surah, ayah)
            .map(|(_, rw)| rw.id.as_str())
    };
    assert_eq!(play(Some("a"), 18, false), Some("hafs"));
    assert_eq!(play(Some("a"), 12, false), Some("hafs"));
    assert_eq!(play(Some("b"), 18, false), Some("warsh"));
    assert_eq!(play(Some("b"), 18, true), Some("hafs"));
    // The default reciter's rewayat are Hafs first, so Hafs wins the tie.
    assert_eq!(play(None, 18, false), Some("hafs"));
    assert_eq!(play(Some(""), 18, false), Some("hafs"));
    assert_eq!(play(Some("c"), 12, true), Some("kisai"));
    assert_eq!(play(Some("c"), 18, false), None);
    assert_eq!(play(Some("gone"), 18, false), None);
}

#[test]
fn audio_url_without_a_rewayah_uses_the_first_that_has_the_surah() {
    let cat = catalog(&[reciter(
        "a",
        "A",
        &[stream("w", WARSH, &[1, 3]), stream("h", HAFS, &[1, 2])],
    )]);
    for none in [None, Some(""), Some(" ")] {
        let url = |surah| cat.surah_audio_url("a", surah, none).ok();
        assert_eq!(url(1).as_deref(), Some("https://audio.example/w/001.mp3"));
        assert_eq!(url(2).as_deref(), Some("https://audio.example/h/002.mp3"));
        assert_eq!(url(3).as_deref(), Some("https://audio.example/w/003.mp3"));
        assert_eq!(url(4), None);
        assert!(cat.has_surah("a", none, 3));
        assert!(!cat.has_surah("a", none, 4));
    }
    assert!(cat.surah_audio_url("a", 2, Some("w")).is_err());
    assert!(cat.surah_audio_url("a", 1, Some("gone")).is_err());
}

// ── API refresh ─────────────────────────────────────────────────────────────

#[test]
fn a_complete_api_download_replaces_the_catalog() {
    let rw = |id| [stream(id, HAFS, &[1])];
    let mut cat = catalog(&[reciter("a", "A", &rw("ra")), reciter("b", "B", &rw("rb"))]);

    let pages = [
        page(&[reciter("c", "C", &rw("rc")), reciter("a", "A2", &rw("ra"))]),
        page(&[reciter("c", "C again", &rw("rc"))]),
    ];
    assert_eq!(cat.replace_from_api_pages(&pages).expect("replace"), 2);
    assert_eq!(ids(&cat), ["c", "a"], "the API's order, each reciter once");
    assert_eq!(cat.get("a").map(|r| r.name.as_str()), Some("A2"));
    assert_eq!(cat.get("c").map(|r| r.name.as_str()), Some("C"));
    assert!(cat.get("b").is_none() && cat.find_rewayat("rb").is_none());
    assert_eq!(cat.to_search_docs().len(), 2);

    assert_eq!(cat.replace_from_api_pages(&[page(&[])]).expect("empty"), 0);
    let broken = [pages[1].clone(), "not json".to_owned()];
    assert!(cat.replace_from_api_pages(&broken).is_err());
    assert_eq!(
        ids(&cat),
        ["c", "a"],
        "kept after an empty or broken download"
    );
}

#[test]
fn merged_reciters_fold_across_api_pages() {
    let merge = &bayaan_content::RECITER_MERGES[0];
    let mut cat = catalog(&[]);
    let pages = [
        page(&[reciter(
            merge.from_id,
            merge.from_name,
            &[stream("r1", HAFS, &[1])],
        )]),
        page(&[reciter(
            merge.to_id,
            merge.to_name,
            &[stream("r2", WARSH, &[1])],
        )]),
    ];
    assert_eq!(cat.replace_from_api_pages(&pages).expect("replace"), 1);
    assert_eq!(ids(&cat), [merge.to_id]);
    assert_eq!(cat.all()[0].rewayat.len(), 2);
}

#[test]
fn an_api_page_with_null_fields_still_loads() {
    let mut missing_list = stream("a1", HAFS, &[]);
    missing_list
        .as_object_mut()
        .expect("object")
        .remove("surah_list");
    let mut null_list = stream("b1", HAFS, &[]);
    null_list["surah_list"] = Value::Null;
    let mut null_rest = stream("b2", HAFS, &[1, 18]);
    null_rest["style"] = Value::Null;
    null_rest["surah_total"] = Value::Null;
    let mut null_rewayat = reciter("c", "C", &[]);
    null_rewayat["rewayat"] = Value::Null;

    let mut cat = catalog(&[reciter("z", "Z", &[stream("z1", HAFS, &[1])])]);
    let body = page(&[
        reciter("a", "A", &[missing_list]),
        reciter("b", "B", &[null_list, null_rest, stream("b3", WARSH, &[])]),
        null_rewayat,
    ]);
    assert_eq!(cat.merge_api_json(&body).expect("null fields load"), 3);
    assert_eq!(ids(&cat), ["a", "b", "c", "z"]);

    assert!(cat.has_surah("a", Some("a1"), 114), "no list means all 114");
    let b = cat.get("b").expect("b");
    // RN offers no surah for a null or empty list, so those streams must not offer all 114.
    assert_eq!(b.rewayat.len(), 1);
    assert_eq!(
        (b.rewayat[0].id.as_str(), b.rewayat[0].surah_total),
        ("b2", 2)
    );
    assert_eq!(b.rewayat[0].raw_style, "");
    assert!(cat.get("c").expect("c").rewayat.is_empty());
}

#[test]
fn reciters_cache_json_reloads_as_the_downloaded_catalog() {
    let a = reciter("a", "A", &[stream("ra", HAFS, &[1])]);
    let mut b = reciter("b", "B", &[stream("rb", HAFS, &[1])]);
    b["rewayat"][0]["surah_list"] = Value::Null;
    let bare_list = json!([b]).to_string();

    let cached = build_reciters_cache_json(&[page(std::slice::from_ref(&a)), bare_list])
        .expect("cache")
        .expect("has reciters");
    let value: Value = serde_json::from_str(&cached).expect("json");
    assert_eq!(value["data"], json!([a, b]), "rows are kept as sent");
    let mut cat = catalog(&[]);
    assert_eq!(cat.replace_from_api_pages(&[cached]).expect("reload"), 2);

    assert_eq!(
        build_reciters_cache_json::<&str>(&[]).expect("no pages"),
        None
    );
    assert_eq!(
        build_reciters_cache_json(&[page(&[])]).expect("empty"),
        None
    );
    assert!(build_reciters_cache_json(&[page(&[a]), "oops".to_owned()]).is_err());
}

// ── Curated order ───────────────────────────────────────────────────────────

#[test]
fn spotlight_pool_is_featured_then_originals_then_trending() {
    let names = [
        "Yasser Al-Dosari",
        "Hazem Hassan",
        "Albaraa Basfar",
        "Bandar Balilah",
        "Mishary Alafasi",
    ];
    let rows: Vec<Value> = names.iter().map(|n| reciter(n, n, &[])).collect();
    let cat = catalog(&rows);
    let pool: Vec<&str> = cat
        .spotlight_reciters()
        .iter()
        .map(|r| r.name.as_str())
        .collect();
    assert_eq!(
        pool,
        [
            "Bandar Balilah",
            "Albaraa Basfar",
            "Hazem Hassan",
            "Yasser Al-Dosari"
        ]
    );
}

#[test]
fn rewayat_summary_keeps_the_registry_order() {
    let Some(cat) = real_catalog() else { return };
    let summary = cat.available_rewayat_summary();
    let registry: Vec<&str> = CANONICAL_REWAYAT_REGISTRY.iter().map(|r| r.slug).collect();
    let positions: Vec<usize> = summary
        .iter()
        .map(|s| {
            registry
                .iter()
                .position(|r| *r == s.slug)
                .expect("in registry")
        })
        .collect();
    assert!(positions.is_sorted(), "{positions:?}");
    let shelf: Vec<&str> = summary
        .iter()
        .map(|s| s.slug.as_str())
        .filter(|s| *s != "hafs")
        .collect();
    assert_eq!(
        shelf[..6],
        [
            "warsh",
            "qalon",
            "al-bazzi",
            "qunbul",
            "al-duri-amr",
            "al-susi"
        ]
    );
}

#[test]
fn seeded_playlist_reciter_varies_and_always_covers_the_playlist() {
    let Some(cat) = real_catalog() else { return };
    for playlist in &SYSTEM_PLAYLISTS {
        let mut seen: BTreeMap<&str, u32> = BTreeMap::new();
        for seed in 0..100 {
            let resolve = || cat.resolve_reciter_for_playlist_seeded(playlist.surah_ids, seed);
            let (rec, rw) = resolve().expect("a reciter covers the playlist");
            assert!(playlist.surah_ids.iter().all(|&s| rw.has_surah(s)));
            assert_eq!(resolve().map(|(r, _)| r.id.as_str()), Some(rec.id.as_str()));
            *seen.entry(rec.name.as_str()).or_default() += 1;
        }
        assert!(seen.len() >= 5, "{}: {seen:?}", playlist.id);
        let squash = |n: &str| n.split_whitespace().collect::<String>();
        for name in seen.keys() {
            assert!(
                SEARCH_FEATURED_RECITER_NAMES
                    .iter()
                    .any(|f| squash(f) == squash(name)),
                "{name} is not featured"
            );
        }
    }
}

// ── Audio URL versions ──────────────────────────────────────────────────────

#[test]
fn audio_file_versions_match_the_rn_table() {
    let id = "cdd6d877-da42-4d6a-b930-8827ae488be3";
    assert_eq!(
        build_surah_audio_url("https://h/x/", id, 66),
        "https://h/x/066.mp3"
    );
    assert_eq!(
        build_surah_audio_url("https://h/x/", id, 67),
        "https://h/x/067.mp3?v=2"
    );

    let Ok(source) = std::fs::read_to_string(native_dir().join("../utils/audioFileUrl.ts")) else {
        eprintln!("skipping: audioFileUrl.ts is absent");
        return;
    };
    let table = source
        .split_once("AUDIO_FILE_VERSIONS: ")
        .and_then(|(_, rest)| rest.split_once("= {"))
        .and_then(|(_, rest)| rest.split_once("\n};"))
        .expect("AUDIO_FILE_VERSIONS table")
        .0;
    let code: String = table
        .lines()
        .map(|line| line.split("//").next().unwrap_or("").trim())
        .collect();
    let mut entries = 0;
    let mut rest = code.as_str();
    while let Some((_, tail)) = rest.split_once('\'') {
        let (rewayat_id, tail) = tail.split_once("':").expect("quoted id");
        let tail = tail.trim_start();
        let mut versions: BTreeMap<u16, u32> = BTreeMap::new();
        if let Some(map) = tail.strip_prefix('{') {
            let (map, after) = map.split_once('}').expect("closed map");
            for pair in map.split(',').filter(|p| !p.trim().is_empty()) {
                let (surah, version) = pair.split_once(':').expect("surah: version");
                versions.insert(
                    surah.trim().parse().expect("surah"),
                    version.trim().parse().expect("version"),
                );
            }
            rest = after;
        } else {
            let (version, after) = tail.split_once(',').expect("number entry");
            let version = version.trim().parse().expect("version");
            versions.extend((1..=114).map(|surah| (surah, version)));
            rest = after;
        }
        for surah in 1..=114 {
            assert_eq!(
                audio_file_cache_version(rewayat_id, surah),
                versions.get(&surah).copied(),
                "{rewayat_id} surah {surah}"
            );
        }
        entries += 1;
    }
    assert!(entries >= 58, "parsed only {entries} entries");
}

// ── Adhkar ──────────────────────────────────────────────────────────────────

fn real_adhkar() -> Option<AdhkarEngine> {
    let path = native_dir().join("assets-linked/catalogs/adhkar.json");
    if !path.is_file() {
        eprintln!("skipping: adhkar.json is absent");
        return None;
    }
    Some(AdhkarEngine::from_json_file(path).expect("adhkar"))
}

fn owned(ids: &[&str]) -> Vec<String> {
    ids.iter().map(|&id| id.to_owned()).collect()
}

#[test]
fn restored_adhkar_session_is_dropped_when_its_dhikr_left_the_list() {
    let Some(engine) = real_adhkar() else { return };
    let paused_on = |index: usize| -> AdhkarSessionState {
        let queue = engine.build_play_all_queue_for_saved(&owned(&["75", "76", "77"]));
        let mut session = reduce_adhkar_session(
            None,
            AdhkarSessionEvent::PressCard {
                queue,
                index,
                loop_single: true,
            },
            10_000,
        )
        .expect("session");
        session.position_sec = 12.0;
        session.duration_sec = Some(30.0);
        session
    };
    let restore =
        |session, saved: &[&str]| engine.restore_session(session, &owned(saved), 0, 15_000);

    assert!(restore(paused_on(1), &["75", "77"]).is_none());
    assert!(restore(paused_on(2), &["75", "76"]).is_none());

    let moved = restore(paused_on(1), &["76", "75"]).expect("still saved");
    assert_eq!((moved.index, moved.items[0].dhikr_id.as_str()), (0, "76"));
    assert_eq!((moved.position_sec, moved.duration_sec), (12.0, Some(30.0)));

    let mut broken = paused_on(1);
    broken.index = 99;
    assert!(restore(broken, &["75", "76", "77"]).is_none());
}

#[test]
fn every_adhkar_category_has_the_rn_short_title() {
    let root = native_dir().join("..");
    let (Ok(ts), Ok(en)) = (
        std::fs::read_to_string(root.join("utils/adhkarUtils.ts")),
        std::fs::read_to_string(root.join("i18n/locales/en/content.json")),
    ) else {
        eprintln!("skipping: RN sources are absent");
        return;
    };
    let en: Value = serde_json::from_str(&en).expect("content.json");
    let table = ts
        .split_once("const TITLE_SHORTENINGS")
        .and_then(|(_, rest)| rest.split_once("= {"))
        .and_then(|(_, rest)| rest.split_once("\n};"))
        .expect("TITLE_SHORTENINGS table")
        .0;
    let code: String = table
        .lines()
        .map(str::trim)
        .filter(|line| !line.starts_with("//"))
        .collect();
    let mut rest = code.as_str();
    let mut entries = 0;
    while let Some(start) = rest.find(['\'', '"']) {
        let quote = &rest[start..=start];
        let (title, tail) = rest[start + 1..].split_once(quote).expect("title");
        let (_, tail) = tail.split_once('\'').expect("key");
        let (key, tail) = tail.split_once('\'').expect("key");
        assert_eq!(
            Some(shorten_category_title(title).as_str()),
            en["adhkarShortTitles"][key].as_str(),
            "{title}"
        );
        entries += 1;
        rest = tail;
    }
    assert_eq!(entries, 132);
}

#[test]
fn adhkar_search_matches_a_category_by_its_short_title() {
    let Some(engine) = real_adhkar() else { return };
    let hits = engine.search("dajjal", 200);
    assert!(hits.categories.iter().any(|c| c.id == "88"));
}
