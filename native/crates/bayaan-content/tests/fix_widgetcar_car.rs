// @ai-generated
//! Car snapshot, voice search and deep link regressions, compared with
//! `services/car/snapshot/*.ts`, `CarVoiceSearch.swift` and `CarSearch.kt`.

use std::error::Error;

use bayaan_content::widget_car_planner::{
    CAR_BUILT_IN_DEFAULT_RECITER_ID, CarArtwork, CarItem, CarItemAction, CarPlayRequest,
    CarSnapshotDocument, CarSnapshotInput, CarVoiceSurface, DeepLinkPatternKind, DeepLinkRoute,
    PlannerReciterInput, PlannerRewayahInput, PlannerSurahPlayCount, PlannerSystemPlaylistInput,
    PlannerTrackInput, PlannerUploadInput, build_car_snapshot, car_next_playback_rate,
    car_voice_search, parse_deep_link, parse_deep_link_with_context,
};
use bayaan_db::UserUploadType;
use bayaan_models::LocalTimeContext;

type TestResult = Result<(), Box<dyn Error>>;

const FRIDAY: u8 = 6;
const TUESDAY: u8 = 3;
const THURSDAY: u8 = 5;

fn at(weekday: u8, hour: u8) -> LocalTimeContext {
    LocalTimeContext {
        year: 2026,
        month: 12,
        day: 5 + weekday, // 2026-12-06 is a Sunday
        weekday,
        hour,
        minute: 0,
        tz_offset_seconds: 0,
    }
}

fn rewayah(id: &str, surah_ids: &[u16]) -> PlannerRewayahInput {
    PlannerRewayahInput {
        id: id.to_owned(),
        name: "Hafs".to_owned(),
        style: "murattal".to_owned(),
        surah_ids: surah_ids.to_vec(),
    }
}

fn reciter(id: &str, name: &str, rewayat: Vec<PlannerRewayahInput>) -> PlannerReciterInput {
    PlannerReciterInput {
        id: id.to_owned(),
        name: name.to_owned(),
        image_url: None,
        is_favorite: false,
        is_spotlight_candidate: false,
        rewayat,
    }
}

fn full(id: &str, name: &str) -> PlannerReciterInput {
    reciter(id, name, vec![rewayah(&format!("rw-{id}"), &[])])
}

fn recent(
    reciter_id: &str,
    rewayat_id: &str,
    surah_id: u16,
    timestamp_ms: i64,
) -> PlannerTrackInput {
    PlannerTrackInput {
        surah_id,
        surah_name: None,
        reciter_id: reciter_id.to_owned(),
        reciter_name: reciter_id.to_owned(),
        rewayat_id: Some(rewayat_id.to_owned()),
        is_user_upload: false,
        user_recitation_id: None,
        progress: 0.5,
        duration_sec: 100.0,
        timestamp_ms,
    }
}

fn recent_upload(upload_id: &str, reciter_id: &str, timestamp_ms: i64) -> PlannerTrackInput {
    PlannerTrackInput {
        is_user_upload: true,
        user_recitation_id: Some(upload_id.to_owned()),
        ..recent(reciter_id, "", 0, timestamp_ms)
    }
}

fn system_playlist(id: &str, title: &str, surah_ids: &[u16]) -> PlannerSystemPlaylistInput {
    PlannerSystemPlaylistInput {
        id: id.to_owned(),
        title: title.to_owned(),
        subtitle: String::new(),
        background_color: "#123456".to_owned(),
        order: 1,
        items: surah_ids.iter().map(|&s| (s, None)).collect(),
    }
}

fn time_of_day_playlists() -> Vec<PlannerSystemPlaylistInput> {
    vec![
        system_playlist(
            "morning-reflections",
            "Morning Reflections",
            &[1, 93, 94, 112, 113, 114],
        ),
        system_playlist("quick-listen", "Quick Listen", &[36, 55, 56, 67, 78]),
        system_playlist("evening-serenity", "Evening Serenity", &[67, 36]),
    ]
}

fn section<'a>(snap: &'a CarSnapshotDocument, id: &str) -> &'a [CarItem] {
    snap.home
        .sections
        .iter()
        .find(|s| s.id == id)
        .map_or(&[], |s| s.items.as_slice())
}

fn ids(items: &[CarItem]) -> Vec<&str> {
    items.iter().map(|i| i.id.as_str()).collect()
}

fn surah_request(item: &CarItem) -> Option<(&str, &str, u16)> {
    match &item.action {
        CarItemAction::Play {
            request:
                CarPlayRequest::Surah {
                    reciter_id,
                    rewayat_id,
                    surah_id,
                    ..
                },
        } => Some((reciter_id, rewayat_id, *surah_id)),
        _ => None,
    }
}

/// c16-1, c17-4, f13-7: the first of several equally full rewayat wins, as in `findRewayat`.
#[test]
fn equally_full_rewayat_resolve_to_the_first() -> TestResult {
    let huthaify = reciter(
        "r1",
        "Ali Alhuthaifi",
        vec![
            rewayah("partial", &[1, 18]),
            rewayah("hafs", &[]),
            rewayah("qalon", &[]),
            rewayah("shubah", &[]),
        ],
    );
    let snap = build_car_snapshot(
        &CarSnapshotInput {
            reciters: vec![huthaify],
            default_reciter_id: Some("r1".to_owned()),
            ..CarSnapshotInput::default()
        },
        &at(FRIDAY, 14),
    )?;
    assert_eq!(snap.top_rewayat_id.as_deref(), Some("hafs"));
    let kahf = section(&snap, "for-now")
        .iter()
        .find(|i| i.id == "now:kahf")
        .ok_or("no now:kahf card")?;
    assert_eq!(surah_request(kahf), Some(("r1", "hafs", 18)));

    for (query, surah) in [("Al-Kahf by Ali Alhuthaifi", 18), ("Ali Alhuthaifi", 1)] {
        let hits = car_voice_search(
            &snap,
            CarVoiceSurface::Siri,
            Some(query),
            None,
            false,
            false,
            5,
        );
        assert!(
            matches!(
                &hits.first().ok_or("no voice match")?.request,
                CarPlayRequest::Surah { rewayat_id, surah_id, .. }
                    if rewayat_id == "hafs" && *surah_id == surah
            ),
            "{query}: {hits:?}"
        );
    }
    Ok(())
}

/// f13-4, f14-11: `resolveDefaultReciter` order when nothing was played.
#[test]
fn a_new_user_gets_the_built_in_default_reciter() -> TestResult {
    let top = |reciters: Vec<PlannerReciterInput>, default: Option<&str>| {
        build_car_snapshot(
            &CarSnapshotInput {
                reciters,
                default_reciter_id: default.map(str::to_owned),
                system_playlists: time_of_day_playlists(),
                ..CarSnapshotInput::default()
            },
            &at(FRIDAY, 14),
        )
    };
    let warsh = || {
        let mut r = full("warsh", "Warsh Only");
        r.rewayat[0].name = "Warsh".to_owned();
        r
    };
    let built_in = || full(CAR_BUILT_IN_DEFAULT_RECITER_ID, "Mishary Alafasi");

    for default in [None, Some("gone")] {
        let snap = top(vec![warsh(), full("b", "Other"), built_in()], default)?;
        assert_eq!(
            snap.top_reciter_id.as_deref(),
            Some(CAR_BUILT_IN_DEFAULT_RECITER_ID)
        );
        assert_eq!(snap.lists["system:evening-serenity"].items.len(), 2);
        assert!(ids(section(&snap, "for-now")).contains(&"now:kahf"));
    }
    let picked = top(vec![built_in(), full("b", "Other")], Some("b"))?;
    assert_eq!(picked.top_reciter_id.as_deref(), Some("b"));
    let hafs = top(vec![warsh(), full("b", "Other")], None)?;
    assert_eq!(hafs.top_reciter_id.as_deref(), Some("b"));
    let first = top(vec![warsh()], None)?;
    assert_eq!(first.top_reciter_id.as_deref(), Some("warsh"));
    assert_eq!(top(Vec::new(), None)?.top_reciter_id, None);
    Ok(())
}

/// f14-3, f13-3, c17-3, c16-4 (planner part): the snapshot names the rewayah its rows count in.
#[test]
fn system_playlist_rows_come_with_their_rewayah() -> TestResult {
    let snap = build_car_snapshot(
        &CarSnapshotInput {
            reciters: vec![reciter(
                "r1",
                "Partial Reciter",
                vec![rewayah("a", &[]), rewayah("b", &[36, 55, 56])],
            )],
            recent_tracks: vec![recent("r1", "b", 36, 1)],
            system_playlists: vec![system_playlist("heart", "Heart", &[12, 18, 19, 36, 55, 56])],
            ..CarSnapshotInput::default()
        },
        &at(TUESDAY, 8),
    )?;
    assert_eq!(snap.top_rewayat_id.as_deref(), Some("b"));
    let rows = &snap.lists["system:heart"].items;
    assert_eq!(ids(rows), ["sys:heart:36", "sys:heart:55", "sys:heart:56"]);
    for (idx, row) in rows.iter().enumerate() {
        assert!(matches!(
            &row.action,
            CarItemAction::Play {
                request: CarPlayRequest::Playlist { start_index: Some(i), system: true, .. }
            } if *i == idx
        ));
    }
    let json = serde_json::to_value(&snap)?;
    assert_eq!(json["topRewayatId"], "b");
    Ok(())
}

/// f13-8: one Jump back in card per reciter and per upload (`recentlyPlayedStore.ts`).
#[test]
fn jump_back_in_keeps_one_card_per_reciter_and_upload() -> TestResult {
    let mut recent_tracks: Vec<PlannerTrackInput> = (78..=89)
        .map(|s| recent("a", "rw-a", s, 1_000 + i64::from(s)))
        .collect();
    recent_tracks.extend([
        recent_upload("gone", "a", 5_000),
        recent_upload("up", "b", 900),
        recent("b", "rw-b", 18, 800),
        recent_upload("up", "b", 700),
        recent("c", "rw-c", 2, 600),
    ]);
    let snap = build_car_snapshot(
        &CarSnapshotInput {
            reciters: vec![full("a", "A"), full("b", "B"), full("c", "C")],
            recent_tracks,
            uploads: vec![PlannerUploadInput {
                id: "up".to_owned(),
                original_filename: "up.mp3".to_owned(),
                playable: true,
                ..PlannerUploadInput::default()
            }],
            ..CarSnapshotInput::default()
        },
        &at(TUESDAY, 8),
    )?;
    let expected = [
        "recent:a:rw-a:89",
        "recent:upload:up",
        "recent:b:rw-b:18",
        "recent:c:rw-c:2",
    ];
    assert_eq!(ids(section(&snap, "jump-back-in")), expected);
    assert_eq!(ids(&snap.search_recents), expected);
    Ok(())
}

/// f13-5, c17-6, and-022#3: `situational.ts` picks and `personalized.ts` "More from".
#[test]
fn home_offers_time_of_day_up_next_and_more_from() -> TestResult {
    let mut last = recent("r1", "rw-r1", 18, 1);
    last.progress = 0.97;
    let mut input = CarSnapshotInput {
        reciters: vec![full("r1", "Mishary Alafasi")],
        recent_tracks: vec![last],
        system_playlists: time_of_day_playlists(),
        ..CarSnapshotInput::default()
    };

    let morning = build_car_snapshot(&input, &at(TUESDAY, 8))?;
    let for_now = section(&morning, "for-now");
    assert_eq!(ids(for_now), ["now:resume", "now:morning", "now:upnext"]);
    assert_eq!(for_now[1].title, "Morning Reflections");
    assert_eq!(for_now[1].subtitle.as_deref(), Some("6 surahs"));
    assert!(matches!(
        &for_now[1].action,
        CarItemAction::Play {
            request: CarPlayRequest::Playlist { playlist_id, system: true, start_index: None }
        } if playlist_id == "morning-reflections"
    ));
    assert_eq!(surah_request(&for_now[2]), Some(("r1", "rw-r1", 19)));
    let section_ids: Vec<&str> = morning
        .home
        .sections
        .iter()
        .map(|s| s.id.as_str())
        .collect();
    assert_eq!(
        section_ids,
        [
            "for-now",
            "surprise",
            "jump-back-in",
            "more-from",
            "your-playlists"
        ]
    );
    let more = section(&morning, "more-from");
    let more_surahs: Vec<u16> = more.iter().filter_map(surah_request).map(|r| r.2).collect();
    assert_eq!(more_surahs, [36, 55, 56, 67, 19, 12, 32, 73]);
    assert_eq!(morning.home.sections[3].title, "More from Mishary Alafasi");

    for (hour, id) in [
        (4, "now:morning"),
        (10, "now:morning"),
        (11, "now:afternoon"),
        (16, "now:afternoon"),
        (17, "now:evening"),
        (20, "now:evening"),
    ] {
        let snap = build_car_snapshot(&input, &at(TUESDAY, hour))?;
        assert_eq!(
            ids(section(&snap, "for-now")),
            ["now:resume", id, "now:upnext"],
            "{hour}h"
        );
    }
    let night = build_car_snapshot(&input, &at(THURSDAY, 22))?;
    assert_eq!(
        ids(section(&night, "for-now")),
        [
            "now:resume",
            "now:kahf",
            "now:mulk",
            "now:evening",
            "now:upnext"
        ]
    );

    // Not finished: nothing is up next. Finished An-Nas: there is no later surah.
    for (surah, progress) in [(18, 0.94), (114, 1.0)] {
        input.recent_tracks[0].surah_id = surah;
        input.recent_tracks[0].progress = progress;
        let snap = build_car_snapshot(&input, &at(TUESDAY, 8))?;
        assert_eq!(
            ids(section(&snap, "for-now")),
            ["now:resume", "now:morning"]
        );
    }
    Ok(())
}

/// f13-5, c17-6: "On repeat" order, minimum days and reciter (`personalized.ts:buildOnRepeat`).
#[test]
fn on_repeat_lists_surahs_heard_on_two_or_more_days() -> TestResult {
    let count = |surah_id, days, last_played_ms| PlannerSurahPlayCount {
        surah_id,
        days,
        last_played_ms,
    };
    let snap = build_car_snapshot(
        &CarSnapshotInput {
            reciters: vec![
                reciter("top", "Top", vec![rewayah("t", &[18, 36, 67])]),
                full("b", "B"),
            ],
            recent_tracks: vec![recent("top", "t", 67, 2), recent("b", "rw-b", 2, 1)],
            play_counts: vec![
                count(36, 2, 10),
                count(1, 9, 10), // the top reciter does not have it
                count(18, 2, 20),
                count(2, 5, 10),
                count(67, 1, 99),
            ],
            ..CarSnapshotInput::default()
        },
        &at(TUESDAY, 8),
    )?;
    let items = section(&snap, "on-repeat");
    assert_eq!(ids(items), ["repeat:2", "repeat:18", "repeat:36"]);
    assert_eq!(surah_request(&items[0]), Some(("b", "rw-b", 2)));
    assert_eq!(surah_request(&items[1]), Some(("top", "t", 18)));
    assert_eq!(items[1].subtitle.as_deref(), Some("Top"));
    Ok(())
}

/// f13-6: upload rows read as on the phone (`services/car/snapshot/uploads.ts`).
#[test]
fn upload_rows_show_surah_and_reciter() -> TestResult {
    let upload = |id: &str, upload_type| PlannerUploadInput {
        id: id.to_owned(),
        original_filename: format!("AUD-20250318.{id}.m4a"),
        upload_type,
        playable: true,
        ..PlannerUploadInput::default()
    };
    let tagged = |id: &str, created_at_ms| PlannerUploadInput {
        surah_id: Some(36),
        reciter_id: Some("r1".to_owned()),
        title: Some("ignored".to_owned()),
        created_at_ms,
        ..upload(id, Some(UserUploadType::Surah))
    };
    let mut time = at(TUESDAY, 8);
    time.tz_offset_seconds = 3 * 3_600;
    let snap = build_car_snapshot(
        &CarSnapshotInput {
            reciters: vec![full("r1", "Mishary Alafasi")],
            uploads_enabled: true,
            uploads: vec![
                tagged("same1", 1_742_335_200_000), // 2025-03-18 22:00 UTC, the 19th at UTC+3
                tagged("same2", 1_742_169_600_000), // 2025-03-17 00:00 UTC
                PlannerUploadInput {
                    title: Some("Friday Lecture".to_owned()),
                    custom_reciter_name: Some("My Teacher".to_owned()),
                    ..upload("other", Some(UserUploadType::Other))
                },
                PlannerUploadInput {
                    // A surah number left behind on an untagged upload is not its surah.
                    surah_id: Some(36),
                    title: Some("ignored".to_owned()),
                    ..upload("untagged", None)
                },
                upload("bare", Some(UserUploadType::Surah)),
            ],
            ..CarSnapshotInput::default()
        },
        &time,
    )?;
    let items = &snap.lists["uploads"].items;
    let rows: Vec<(&str, &str)> = items
        .iter()
        .map(|i| (i.title.as_str(), i.subtitle.as_deref().unwrap_or_default()))
        .collect();
    let yasin = snap.surahs[35].name.as_str();
    assert_eq!(
        rows,
        [
            (yasin, "Mishary Alafasi · Mar 19, 2025"),
            (yasin, "Mishary Alafasi · Mar 17, 2025"),
            ("Friday Lecture", "My Teacher"),
            ("AUD-20250318.untagged", "Untagged"),
            ("AUD-20250318.bare", "AUD-20250318.bare"),
        ]
    );
    assert_eq!(items[0].artwork, CarArtwork::Surah { surah_id: 36 });
    assert!(matches!(items[3].artwork, CarArtwork::Icon { .. }));
    Ok(())
}

/// f14-13, c17-10: `CarPlaybackBridge.ts:nextRate`.
#[test]
fn an_unlisted_rate_returns_to_normal_speed() {
    for rate in [2.0, 0.5, 1.75, f64::NAN] {
        assert_eq!(car_next_playback_rate(rate), 1.0, "{rate}");
    }
    assert_eq!(car_next_playback_rate(1.0), 1.25);
    assert_eq!(car_next_playback_rate(1.25), 1.5);
}

/// The assistants keep the word "surah" in what they pass on, in the language it was said in.
#[test]
fn voice_search_understands_surah_in_arabic_and_urdu() -> TestResult {
    let snap = build_car_snapshot(
        &CarSnapshotInput {
            reciters: vec![full("a", "Mishary Alafasi")],
            default_reciter_id: Some("a".to_owned()),
            ..CarSnapshotInput::default()
        },
        &at(TUESDAY, 8),
    )?;
    let best = |query| {
        car_voice_search(
            &snap,
            CarVoiceSurface::Siri,
            Some(query),
            None,
            false,
            false,
            5,
        )
        .into_iter()
        .next()
        .and_then(|m| match m.request {
            CarPlayRequest::Surah { surah_id, .. } => Some(surah_id),
            _ => None,
        })
    };
    for query in [
        "البقرة",
        "سورة البقرة",
        "سُورَة البقرة",
        "سوره البقرة",
        "سورۃ البقرة",
        "سورة ٢",
        "سورہ ۲",
    ] {
        assert_eq!(best(query), Some(2), "{query}");
    }
    assert_eq!(best("سورة الكهف"), Some(18));
    Ok(())
}

/// c17-8, c17-9: RN Android (`CarSearch.kt`) and iOS (`CarVoiceSearch.swift`) differ here.
#[test]
fn android_auto_search_is_strict_on_reciters_and_lists_favorites() -> TestResult {
    let favorite = |mut r: PlannerReciterInput| {
        r.is_favorite = true;
        r
    };
    let snap = build_car_snapshot(
        &CarSnapshotInput {
            reciters: vec![
                favorite(full("a", "Mishary Alafasi")),
                favorite(full("b", "Abdulrahman Alsudaes")),
                favorite(reciter(
                    "c",
                    "Mohammad Refat",
                    vec![rewayah("rw-c", &[55, 56])],
                )),
                full("d", "Khalid Aljalil"),
            ],
            default_reciter_id: Some("a".to_owned()),
            ..CarSnapshotInput::default()
        },
        &at(TUESDAY, 8),
    )?;
    let reciters_for = |surface, query| -> Vec<String> {
        car_voice_search(&snap, surface, Some(query), None, false, false, 10)
            .into_iter()
            .filter_map(|m| match m.request {
                CarPlayRequest::Surah {
                    reciter_id,
                    surah_id: 18,
                    ..
                } => Some(reciter_id),
                _ => None,
            })
            .collect()
    };
    assert_eq!(
        reciters_for(CarVoiceSurface::AndroidAuto, "kahf"),
        ["a", "b"]
    );
    assert_eq!(reciters_for(CarVoiceSurface::Siri, "kahf"), ["a"]);
    assert_eq!(
        reciters_for(CarVoiceSurface::AndroidAuto, "kahf by Khalid Aljalil"),
        ["d"]
    );
    assert_eq!(reciters_for(CarVoiceSurface::Siri, "kahf by nobody"), ["a"]);
    assert!(
        car_voice_search(
            &snap,
            CarVoiceSurface::AndroidAuto,
            Some("kahf by nobody"),
            None,
            false,
            false,
            10
        )
        .is_empty()
    );
    Ok(())
}

/// RN `CarSearch.search(query)` never sees the Assistant's artist extra, so that hint may help an
/// Android Auto search but must not empty it or override the reciter named in the query.
#[test]
fn android_auto_artist_hint_never_empties_a_search() -> TestResult {
    let snap = build_car_snapshot(
        &CarSnapshotInput {
            reciters: vec![
                full("a", "Mishary Alafasi"),
                full("b", "Abdulrahman Alsudaes"),
            ],
            default_reciter_id: Some("a".to_owned()),
            ..CarSnapshotInput::default()
        },
        &at(TUESDAY, 8),
    )?;
    let found = |query, hint| -> Vec<(String, u16)> {
        car_voice_search(
            &snap,
            CarVoiceSurface::AndroidAuto,
            Some(query),
            hint,
            false,
            false,
            10,
        )
        .into_iter()
        .filter_map(|m| match m.request {
            CarPlayRequest::Surah {
                reciter_id,
                surah_id,
                ..
            } => Some((reciter_id, surah_id)),
            _ => None,
        })
        .collect()
    };
    let one = |id: &str, surah| vec![(id.to_owned(), surah)];

    assert_eq!(found("Al-Kahf", Some("Quran")), one("a", 18));
    assert_eq!(found("Al-Kahf", Some("Abdulrahman Alsudaes")), one("b", 18));
    // The query's own reciter wins, with or without a usable hint.
    for hint in [None, Some("Quran"), Some("Mishary Alafasi")] {
        assert_eq!(found("kahf by Alsudaes", hint), one("b", 18), "{hint:?}");
        assert!(found("kahf by nobody", hint).is_empty(), "{hint:?}");
    }
    // "Play Alsudaes" arrives with the same name as query and hint.
    assert_eq!(found("Alsudaes", Some("Alsudaes")), one("b", 1));
    Ok(())
}

/// An upload keeps its card however many surahs were played since: the players find it by its id.
#[test]
fn an_upload_keeps_its_recent_card_after_a_long_sitting() -> TestResult {
    let has_upload_card = |newer_rows: u16| -> Result<bool, Box<dyn Error>> {
        let mut recent_tracks = vec![recent_upload("up-1", "a", 1)];
        recent_tracks
            .extend((1..=newer_rows).map(|s| recent("a", "rw-a", s, 1_000 + i64::from(s))));
        let snap = build_car_snapshot(
            &CarSnapshotInput {
                reciters: vec![full("a", "Mishary Alafasi")],
                recent_tracks,
                uploads: vec![PlannerUploadInput {
                    id: "up-1".to_owned(),
                    playable: true,
                    ..PlannerUploadInput::default()
                }],
                uploads_enabled: true,
                ..CarSnapshotInput::default()
            },
            &at(TUESDAY, 8),
        )?;
        let cards = ids(section(&snap, "jump-back-in"));
        assert!(cards.iter().any(|id| !id.starts_with("recent:upload:")));
        Ok(cards.contains(&"recent:upload:up-1"))
    };
    assert!(has_upload_card(19)?);
    assert!(has_upload_card(114)?);
    Ok(())
}

/// c13-3: `bayaan://mushaf` opens the reader where the user left off.
#[test]
fn bare_mushaf_link_opens_the_reader() -> TestResult {
    for is_initial in [true, false] {
        let link = parse_deep_link_with_context("bayaan://mushaf", is_initial)?;
        assert_eq!(
            link.route,
            DeepLinkRoute::MushafQuery {
                page: None,
                surah: None,
                ayah: None,
                anchor: None,
                rewayah: None,
                theme: None,
            }
        );
        assert_eq!(link.pattern, DeepLinkPatternKind::MushafQuery);
        assert_eq!(link.canonical_url, "bayaan://mushaf");
    }
    assert!(parse_deep_link("bayaan://mushaf?foo=bar").is_err());
    assert!(parse_deep_link("bayaan://mushaf?theme=dark").is_err());
    Ok(())
}

#[test]
fn a_bad_optional_parameter_does_not_stop_a_link() {
    for (link, plain) in [
        ("bayaan://quran/2?ayah=300", "bayaan://quran/2"),
        ("bayaan://quran/2/255?theme=sepia", "bayaan://quran/2/255"),
        (
            "bayaan://quran/2/255?rewayah=nope&word=0",
            "bayaan://quran/2/255",
        ),
        ("bayaan://mushaf/42?theme=sepia", "bayaan://mushaf/42"),
        (
            "bayaan://reciter/mishary/18?t=-5",
            "bayaan://reciter/mishary/18",
        ),
        (
            "bayaan://reciter/mishary/18?t=90s",
            "bayaan://reciter/mishary/18?t=90",
        ),
    ] {
        let opened = parse_deep_link(link).unwrap_or_else(|e| panic!("{link}: {e}"));
        assert_eq!(
            opened.route,
            parse_deep_link(plain).expect("plain").route,
            "{link}"
        );
    }
    // The place itself is still checked.
    assert!(parse_deep_link("bayaan://quran/2/300?theme=dark").is_err());
}
