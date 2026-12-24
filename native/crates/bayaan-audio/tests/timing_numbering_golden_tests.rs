#![deny(clippy::unwrap_used)]

use std::collections::{BTreeMap, HashMap};
use std::fs;
use std::path::{Path, PathBuf};

use bayaan_audio::{
    AudioUnitTarget, CanonicalRewayah, EntryAyahRange, RawAyahTimestamp, RewayahMemory,
    RewayahVerseMapService, SET_CLASS_MIN_OBSERVATIONS, SET_CLASS_RETRY_AFTER_MS,
    SurahNumberingInput, TimingNumbering, TimingNumberingMode, TimingNumberingService,
    TimingSetClass, TimingSetVotes, WordTimingSegment, binary_search_ayah, binary_search_word,
    classify_timing_set, decide_surah_numbering, format_playback_verse_label,
    format_verse_key_range, get_timing_entry_stats, hafs_keys_to_unit_keys, is_in_basmala_intro,
    numbers_every_surah_like_hafs, parse_raw_timestamps_json, resolve_track_rewayah,
    runs_through_every_verse, surah_has_basmala_intro,
};
use bayaan_models::RewayahId;

/// Resolves the frozen timing fixtures directory: honors `M4_FIXTURES_DIR` when explicitly set,
/// otherwise uses the self-contained fixtures bundled under `crates/bayaan-audio/tests/fixtures/timings`.
fn fixtures_root() -> PathBuf {
    if let Ok(dir) = std::env::var("M4_FIXTURES_DIR") {
        let p = PathBuf::from(dir);
        let sub = p.join("timings");
        if sub.is_dir() {
            return sub;
        }
        if p.is_dir() {
            return p;
        }
    }
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("tests")
        .join("fixtures")
        .join("timings")
}

fn load_fixture_timings(set_dir: &str, surah: u16) -> Vec<RawAyahTimestamp> {
    let path = fixtures_root()
        .join(set_dir)
        .join(format!("{surah:03}.json"));
    let text = fs::read_to_string(&path)
        .unwrap_or_else(|e| panic!("failed to read fixture {}: {e}", path.display()));
    parse_raw_timestamps_json(&text)
        .unwrap_or_else(|e| panic!("failed to parse fixture {}: {e}", path.display()))
}

fn load_fixture_set(set_dir: &str) -> BTreeMap<u16, Vec<RawAyahTimestamp>> {
    let dir = fixtures_root().join(set_dir);
    let mut map = BTreeMap::new();
    let entries = fs::read_dir(&dir)
        .unwrap_or_else(|e| panic!("failed to read fixture set {}: {e}", dir.display()));
    for entry in entries {
        let entry = entry.expect("dir entry");
        let path = entry.path();
        if path.extension().and_then(|s| s.to_str()) != Some("json") {
            continue;
        }
        let stem = path
            .file_stem()
            .and_then(|s| s.to_str())
            .expect("json file stem");
        let surah: u16 = stem.parse().expect("numeric surah filename");
        let text = fs::read_to_string(&path).expect("read fixture json");
        let rows = parse_raw_timestamps_json(&text).expect("parse fixture json");
        map.insert(surah, rows);
    }
    map
}

#[test]
fn all_24_frozen_timing_json_fixtures_parse_and_resolve_with_zero_skips() {
    let root = fixtures_root();
    assert!(root.is_dir(), "fixtures root missing: {}", root.display());

    // Enumerate EVERY timing JSON file across all 7 sets and assert exact count == 24.
    let expected_sets: [(&str, &str, CanonicalRewayah); 7] = [
        ("bazzi-296", "296", CanonicalRewayah::AlBazzi),
        ("doori-269", "269", CanonicalRewayah::AlDuriAbiAmr),
        ("hafs-clean", "hafs-clean", CanonicalRewayah::Hafs),
        ("hafs-preroll", "hafs-preroll", CanonicalRewayah::Hafs),
        ("shubah-305", "305", CanonicalRewayah::Shubah),
        ("warsh-134", "134", CanonicalRewayah::Warsh),
        ("warsh-14", "14", CanonicalRewayah::Warsh),
    ];

    let mut total_json_files = 0usize;
    let mut svc = TimingNumberingService::new();

    for (set_dir, rewayat_id, rw) in expected_sets {
        let set_map = load_fixture_set(set_dir);
        assert!(
            !set_map.is_empty(),
            "expected non-empty fixture set {set_dir}"
        );
        total_json_files += set_map.len();

        for (&surah, entries) in &set_map {
            assert!(
                !entries.is_empty(),
                "fixture {set_dir}/{surah:03}.json must contain timing entries"
            );

            // Resolve through TimingNumberingService with full local fixture loader.
            let numbering = svc.resolve_with_loader(
                rewayat_id,
                surah,
                entries,
                Some(rw),
                |s| set_map.contains_key(&s),
                |_, s| set_map.get(&s).cloned(),
                1_000,
            );

            // Every single one of the 24 frozen fixtures must match its golden expected mode
            // (`develop-ref/services/timestamps/__tests__/TimingNumberingService.test.ts:310-321`).
            let expected_mode = match (set_dir, surah) {
                ("bazzi-296", 112) => TimingNumberingMode::Riwayah,
                ("doori-269", 67) => TimingNumberingMode::Disabled, // 31 entries != Hafs 30 & Doori 30!
                ("hafs-clean", 1 | 2 | 112) => TimingNumberingMode::Hafs,
                ("hafs-preroll", 112) => TimingNumberingMode::Hafs,
                ("shubah-305", 1 | 2 | 112) => TimingNumberingMode::Hafs,
                ("warsh-134", 1 | 2 | 96 | 99 | 101 | 106 | 107) => TimingNumberingMode::Hafs,
                ("warsh-14", 112) => TimingNumberingMode::Hafs, // identical numbering in Warsh & Hafs
                ("warsh-14", 1 | 2 | 96 | 99 | 101 | 106 | 107) => TimingNumberingMode::Riwayah,
                other => panic!("unexpected fixture file {other:?}"),
            };

            assert_eq!(
                numbering.mode(),
                expected_mode,
                "fixture {set_dir}/{surah:03}.json resolved to {:?} ({}) instead of {:?}",
                numbering.mode(),
                numbering.reason(),
                expected_mode
            );

            // Verify O(log n) lookup finds every non-zero timing entry at its midpoint.
            for e in entries.iter().filter(|e| e.ayah_number > 0) {
                let mid = e.timestamp_from_ms + (e.timestamp_to_ms - e.timestamp_from_ms) / 2;
                let found = numbering
                    .entry_at_position_ms(mid)
                    .unwrap_or_else(|| panic!("lookup failed at {mid}ms in {set_dir}/{surah:03}"));
                assert!(
                    found.ayah_number > 0,
                    "lookup returned ayah 0 in {set_dir}/{surah:03}"
                );
            }
        }
    }

    assert_eq!(
        total_json_files, 24,
        "must verify ALL 24 frozen timing JSON fixtures"
    );
}

#[test]
fn hafs_coverage_oracle_matches_embedded_versemaps_and_timing_numbering_100_percent() {
    let oracle_path = fixtures_root().join("hafs-coverage-oracle.json");
    let oracle_text = fs::read_to_string(&oracle_path).expect("read hafs-coverage-oracle.json");
    let oracle: HashMap<String, HashMap<String, Vec<Vec<u16>>>> =
        serde_json::from_str(&oracle_text).expect("parse hafs-coverage-oracle.json");

    let verse_map = RewayahVerseMapService::new();
    let mut svc = TimingNumberingService::new();

    // Map each oracle entry to its corresponding frozen fixture set and canonical rewayah.
    let cases: [(&str, CanonicalRewayah, &str, &str, &[u16]); 3] = [
        (
            "warsh",
            CanonicalRewayah::Warsh,
            "warsh-14",
            "14",
            &[1, 2, 112],
        ),
        (
            "bazzi",
            CanonicalRewayah::AlBazzi,
            "bazzi-296",
            "296",
            &[112],
        ),
        (
            "doori",
            CanonicalRewayah::AlDuriAbiAmr,
            "doori-269",
            "269",
            &[67],
        ),
    ];

    for (oracle_key, rw, set_dir, rewayat_id, surahs) in cases {
        let rw_oracle = oracle
            .get(oracle_key)
            .unwrap_or_else(|| panic!("missing oracle key {oracle_key}"));
        let set_map = load_fixture_set(set_dir);

        for &surah in surahs {
            let expected_per_entry = rw_oracle
                .get(&surah.to_string())
                .unwrap_or_else(|| panic!("missing oracle {oracle_key}/{surah}"));

            // 1. Verify RewayahVerseMapService directly matches EVERY entry in the oracle.
            assert_eq!(
                verse_map.verse_count(rw, surah),
                Some(expected_per_entry.len() as u16),
                "verse count mismatch for {oracle_key} surah {surah}"
            );
            for (idx, expected_hafs_ayahs) in expected_per_entry.iter().enumerate() {
                let entry_ayah = (idx + 1) as u16;
                let expected_keys: Vec<String> = expected_hafs_ayahs
                    .iter()
                    .map(|a| format!("{surah}:{a}"))
                    .collect();
                let actual_keys = verse_map.to_hafs_keys(rw, &format!("{surah}:{entry_ayah}"));
                assert_eq!(
                    actual_keys, expected_keys,
                    "verse map mismatch at {oracle_key} {surah}:{entry_ayah}"
                );
            }

            // 2. Verify TimingNumbering matches EVERY entry in the oracle.
            // Note: doori-269/067 has 31 corrupt entries (Disabled), and warsh-14/112 has identical
            // numbering to Hafs (mode == Hafs), both of which still map every entry 1:1 with the oracle!
            let entries = set_map.get(&surah).expect("fixture entries");
            let numbering = if set_dir == "doori-269" {
                TimingNumbering::create(
                    surah,
                    TimingNumberingMode::Riwayah,
                    Some(rw),
                    "oracle-explicit-riwayah",
                    entries,
                    &verse_map,
                )
            } else {
                svc.resolve_with_loader(
                    rewayat_id,
                    surah,
                    entries,
                    Some(rw),
                    |s| set_map.contains_key(&s),
                    |_, s| set_map.get(&s).cloned(),
                    1_000,
                )
            };
            let expected_mode = if set_dir == "warsh-14" && surah == 112 {
                TimingNumberingMode::Hafs
            } else {
                TimingNumberingMode::Riwayah
            };
            assert_eq!(numbering.mode(), expected_mode);
            for (idx, expected_hafs_ayahs) in expected_per_entry.iter().enumerate() {
                let entry_ayah = (idx + 1) as u16;
                let expected_keys: Vec<String> = expected_hafs_ayahs
                    .iter()
                    .map(|a| format!("{surah}:{a}"))
                    .collect();
                assert_eq!(
                    numbering.hafs_keys_for_entry(entry_ayah),
                    expected_keys,
                    "TimingNumbering mismatch at {oracle_key} {surah}:{entry_ayah}"
                );
            }
        }
    }
}

#[test]
fn warsh_14_vs_warsh_134_set_vote_and_merged_split_remapping() {
    let warsh_14 = load_fixture_set("warsh-14");
    let warsh_134 = load_fixture_set("warsh-134");
    let mut svc = TimingNumberingService::new();

    // Discriminating sample surahs for Warsh sorted shortest-first by Hafs verse count
    // (`[106, 107, 99, 101, 96]`, matching `TimingNumberingService.ts` — numerically `[96, 99, 101, 106, 107]`).
    let mut sample =
        svc.discriminating_sample_surahs(CanonicalRewayah::Warsh, |s| warsh_14.contains_key(&s));
    assert_eq!(sample, vec![106, 107, 99, 101, 96]);
    sample.sort_unstable();
    assert_eq!(sample, vec![96, 99, 101, 106, 107]);

    // warsh-14 surah 1 (7 verses in BOTH Warsh and Hafs!) needs set-level vote -> Riwayah!
    let w14_s1 = svc.resolve_with_loader(
        "14",
        1,
        warsh_14.get(&1).expect("w14 s1"),
        Some(CanonicalRewayah::Warsh),
        |s| warsh_14.contains_key(&s),
        |_, s| warsh_14.get(&s).cloned(),
        2_000,
    );
    assert_eq!(w14_s1.mode(), TimingNumberingMode::Riwayah);
    assert_eq!(
        svc.known_set_class("14", CanonicalRewayah::Warsh, 2_000),
        Some(TimingSetClass::Riwayah)
    );

    // Fatiha 1:1 (Basmala, unnumbered in Warsh) falls back to nearest reciter verse (entry 1)
    let fatiha_basmala = w14_s1
        .start_entry_for_hafs_ayah(1)
        .expect("nearest reciter verse fallback");
    assert_eq!(fatiha_basmala.ayah_number, 1);
    assert_eq!(
        w14_s1.end_entry_ayah_for_hafs_ayah(1),
        Some(1),
        "range ending at 1:1 must still play reciter verse 1"
    );
    // Fatiha 1:7 in Hafs splits into Warsh 1:6 AND 1:7!
    assert_eq!(
        w14_s1.entry_range_for_hafs_ayah(7),
        Some(EntryAyahRange { start: 6, end: 7 })
    );
    assert_eq!(w14_s1.hafs_keys_for_entry(6), vec!["1:7"]);
    assert_eq!(w14_s1.hafs_keys_for_entry(7), vec!["1:7"]);

    // warsh-14 surah 2: entry 1 merges Hafs 2:1 & 2:2; Hafs 2:255 (Ayat al-Kursi) splits into Warsh 2:253..=254!
    let w14_s2 = svc.resolve_with_loader(
        "14",
        2,
        warsh_14.get(&2).expect("w14 s2"),
        Some(CanonicalRewayah::Warsh),
        |s| warsh_14.contains_key(&s),
        |_, s| warsh_14.get(&s).cloned(),
        2_000,
    );
    assert_eq!(w14_s2.mode(), TimingNumberingMode::Riwayah);
    assert_eq!(w14_s2.hafs_keys_for_entry(1), vec!["2:1", "2:2"]);
    assert_eq!(
        w14_s2.entry_range_for_hafs_ayah(255),
        Some(EntryAyahRange {
            start: 253,
            end: 254,
        })
    );
    // Display label for Warsh entry 1 on Hafs Mushaf is "2:1-2"; on Warsh Mushaf is "2:1"!
    let verse_map = svc.verse_map();
    let e1 = w14_s2.entry_by_ayah(1).expect("entry 1");
    let mid = e1.timestamp_from_ms + (e1.timestamp_to_ms - e1.timestamp_from_ms) / 2;
    let on_hafs = w14_s2
        .track_position_ms(mid, CanonicalRewayah::Hafs)
        .expect("track on hafs");
    assert_eq!(on_hafs.display_label.as_deref(), Some("2:1-2"));
    assert_eq!(on_hafs.hafs_keys, vec!["2:1", "2:2"]);
    let on_warsh = w14_s2
        .track_position_ms(mid, CanonicalRewayah::Warsh)
        .expect("track on warsh");
    assert_eq!(on_warsh.display_label.as_deref(), Some("2:1"));
    assert_eq!(on_warsh.unit_keys, vec!["2:1"]);
    assert_eq!(
        format_playback_verse_label(
            &["1:1".to_owned()],
            Some("1:1"),
            Some(TimingNumberingMode::Hafs),
            Some(CanonicalRewayah::Hafs),
            CanonicalRewayah::Warsh,
            verse_map,
        ),
        None,
        "Hafs Fatiha 1:1 has no verse number in Warsh mushaf"
    );

    // warsh-134 is a Hafs-numbered timing set for a Warsh reciter -> set vote detects Hafs!
    let w134_s1 = svc.resolve_with_loader(
        "134",
        1,
        warsh_134.get(&1).expect("w134 s1"),
        Some(CanonicalRewayah::Warsh),
        |s| warsh_134.contains_key(&s),
        |_, s| warsh_134.get(&s).cloned(),
        2_000,
    );
    assert_eq!(w134_s1.mode(), TimingNumberingMode::Hafs);
    assert_eq!(
        svc.known_set_class("134", CanonicalRewayah::Warsh, 2_000),
        Some(TimingSetClass::Hafs)
    );
}

#[test]
fn bazzi_112_5_split_preroll_ayah_0_and_shubah_repeated_verse_exception() {
    let verse_map = RewayahVerseMapService::new();

    // 1. Bazzi 112 has 5 entries (exceeding Hafs's 4!) — entry 3 & 4 both cover Hafs 112:3!
    let bazzi_112 = load_fixture_timings("bazzi-296", 112);
    assert_eq!(bazzi_112.len(), 5);
    let decision = decide_surah_numbering(
        SurahNumberingInput {
            reciter_rewayah: Some(CanonicalRewayah::AlBazzi),
            surah: 112,
            entries: &bazzi_112,
            set_class: None,
        },
        &verse_map,
    );
    assert_eq!(decision.mode, TimingNumberingMode::Riwayah);
    let numbering = TimingNumbering::create(
        112,
        decision.mode,
        Some(CanonicalRewayah::AlBazzi),
        decision.reason,
        &bazzi_112,
        &verse_map,
    );
    assert_eq!(
        numbering.entry_range_for_hafs_ayah(3),
        Some(EntryAyahRange { start: 3, end: 4 })
    );
    assert_eq!(numbering.hafs_keys_for_entry(5), vec!["112:4"]);
    // Contract 4.2 AudioUnitTarget: Bazzi unit 112:3 maps cleanly to single entry 3!
    let unit = AudioUnitTarget {
        key: "112:3".to_owned(),
        rewayah: CanonicalRewayah::AlBazzi,
        surah: 112,
        ayah: 3,
        hafs_first_ayah: 3,
        hafs_last_ayah: 3,
    };
    assert_eq!(
        numbering.entry_range_for_unit(&unit),
        Some(EntryAyahRange { start: 3, end: 3 })
    );

    // 2. hafs-preroll/112.json contains explicit ayahNumber == 0 pre-roll entry!
    let preroll = load_fixture_timings("hafs-preroll", 112);
    assert_eq!(preroll[0].ayah_number, 0);
    let stats = get_timing_entry_stats(&preroll);
    assert_eq!(stats.count, 4);
    assert!(stats.contiguous);
    assert!(surah_has_basmala_intro(112));
    assert!(!surah_has_basmala_intro(1));
    assert!(!surah_has_basmala_intro(9));
    // Position inside ayah 0 pre-roll is in basmala intro; binary_search_ayah returns the ayah-0 entry
    // (`utils/timestampUtils.ts::binarySearchAyah`), and `is_in_basmala_intro` skips ayah-0 to verse 1!
    assert!(is_in_basmala_intro(
        &preroll,
        preroll[0].timestamp_from_ms + 500,
        112
    ));
    assert_eq!(
        binary_search_ayah(&preroll, preroll[0].timestamp_from_ms + 500).map(|e| e.ayah_number),
        Some(0)
    );
    let v1_start = preroll[1].timestamp_from_ms;
    assert!(!is_in_basmala_intro(&preroll, v1_start, 112));
    assert_eq!(
        binary_search_ayah(&preroll, v1_start + 100).map(|e| e.ayah_number),
        Some(1)
    );

    // 3. Shu'bah (Kufi identical counts to Hafs) allows repeated-verse recordings (shubah-305/002)
    //    while refusing missing-verse or step-back corrupted tracks!
    assert!(numbers_every_surah_like_hafs(
        CanonicalRewayah::Shubah,
        &verse_map
    ));
    let shubah_002 = load_fixture_timings("shubah-305", 2);
    assert!(runs_through_every_verse(&shubah_002, 286));
    let shubah_decision = decide_surah_numbering(
        SurahNumberingInput {
            reciter_rewayah: Some(CanonicalRewayah::Shubah),
            surah: 2,
            entries: &shubah_002,
            set_class: None,
        },
        &verse_map,
    );
    assert_eq!(shubah_decision.mode, TimingNumberingMode::Hafs);

    // Corrupted step-back (1, 2, 1, 3, 4) MUST be refused (Disabled)!
    let stepped_back = vec![
        RawAyahTimestamp {
            surah_number: 112,
            ayah_number: 1,
            timestamp_from_ms: 0,
            timestamp_to_ms: 1000,
            duration_ms: 1000,
        },
        RawAyahTimestamp {
            surah_number: 112,
            ayah_number: 2,
            timestamp_from_ms: 1000,
            timestamp_to_ms: 2000,
            duration_ms: 1000,
        },
        RawAyahTimestamp {
            surah_number: 112,
            ayah_number: 1,
            timestamp_from_ms: 2000,
            timestamp_to_ms: 3000,
            duration_ms: 1000,
        },
        RawAyahTimestamp {
            surah_number: 112,
            ayah_number: 3,
            timestamp_from_ms: 3000,
            timestamp_to_ms: 4000,
            duration_ms: 1000,
        },
        RawAyahTimestamp {
            surah_number: 112,
            ayah_number: 4,
            timestamp_from_ms: 4000,
            timestamp_to_ms: 5000,
            duration_ms: 1000,
        },
    ];
    assert!(!runs_through_every_verse(&stepped_back, 4));
    let bad = decide_surah_numbering(
        SurahNumberingInput {
            reciter_rewayah: Some(CanonicalRewayah::Shubah),
            surah: 112,
            entries: &stepped_back,
            set_class: None,
        },
        &verse_map,
    );
    assert_eq!(bad.mode, TimingNumberingMode::Disabled);
}

#[test]
fn rewayah_memory_retry_cooldown_generation_guard_and_word_binary_search() {
    // 1. RewayahMemory persistence + catalog_loaded == false guard + unlisted retention
    let mut svc = TimingNumberingService::new();
    assert_eq!(
        svc.resolve_reciter_rewayah("14", Some("Warsh A'n Nafi'"), true),
        Some(CanonicalRewayah::Warsh)
    );
    // While catalog is not yet loaded, nothing is assumed (`TimingNumberingService.test.ts:471-479`):
    // returns None and does NOT erase remembered Warsh!
    assert_eq!(svc.resolve_reciter_rewayah("14", None, false), None);
    // Once catalog loads without listing rewayat "14", remembered Warsh is returned!
    assert_eq!(
        svc.resolve_reciter_rewayah("14", None, true),
        Some(CanonicalRewayah::Warsh)
    );
    // Round-trip via string map ignores unknown slugs
    let mut raw = svc.rewayah_memory().to_string_map();
    raw.insert("bogus".to_owned(), "not-a-rewayah".to_owned());
    let hydrated = RewayahMemory::from_string_map(&raw);
    assert_eq!(hydrated.get("14"), Some(CanonicalRewayah::Warsh));
    assert_eq!(hydrated.get("bogus"), None);

    // 2. Vote classification thresholds (SET_CLASS_THRESHOLD == 0.95)
    assert_eq!(
        classify_timing_set(
            TimingSetVotes {
                hafs: 1,
                riwayah: 0,
                neither: 0
            },
            SET_CLASS_MIN_OBSERVATIONS,
        ),
        None
    );
    assert_eq!(
        classify_timing_set(
            TimingSetVotes {
                hafs: 5,
                riwayah: 0,
                neither: 0
            },
            SET_CLASS_MIN_OBSERVATIONS,
        ),
        Some(TimingSetClass::Hafs)
    );
    assert_eq!(
        classify_timing_set(
            TimingSetVotes {
                hafs: 4,
                riwayah: 1,
                neither: 0
            },
            SET_CLASS_MIN_OBSERVATIONS,
        ),
        Some(TimingSetClass::Unknown)
    );
    assert_eq!(
        classify_timing_set(
            TimingSetVotes {
                hafs: 0,
                riwayah: 5,
                neither: 0
            },
            SET_CLASS_MIN_OBSERVATIONS,
        ),
        Some(TimingSetClass::Riwayah)
    );
    assert_eq!(
        classify_timing_set(
            TimingSetVotes {
                hafs: 2,
                riwayah: 2,
                neither: 1
            },
            SET_CLASS_MIN_OBSERVATIONS,
        ),
        Some(TimingSetClass::Unknown)
    );

    // 3. Timeout cooldown + background verdict + reset() generation guard
    let gen0 = svc.generation();
    svc.record_vote_timeout("999", CanonicalRewayah::Warsh, gen0, 10_000);
    // Inside 5-min retry window, known_set_class returns Unknown immediately
    assert_eq!(
        svc.known_set_class("999", CanonicalRewayah::Warsh, 10_000 + 60_000),
        Some(TimingSetClass::Unknown)
    );
    // After 5-min retry window, known_set_class expires to None so callers may retry
    assert_eq!(
        svc.known_set_class(
            "999",
            CanonicalRewayah::Warsh,
            10_000 + SET_CLASS_RETRY_AFTER_MS
        ),
        None
    );
    // Reset bumps generation so a stale vote from gen0 is ignored
    svc.reset();
    assert_ne!(svc.generation(), gen0);
    let warsh_14 = load_fixture_set("warsh-14");
    let samples: Vec<(u16, Vec<RawAyahTimestamp>)> = [96, 99, 101, 106, 107]
        .into_iter()
        .map(|s| (s, warsh_14.get(&s).cloned().unwrap_or_default()))
        .collect();
    let _ = svc.record_vote_samples("14", CanonicalRewayah::Warsh, &samples, gen0, 20_000);
    assert_eq!(
        svc.known_set_class("14", CanonicalRewayah::Warsh, 20_000),
        None,
        "stale generation vote must not populate cache after reset()"
    );

    // 4. O(log n) word binary search + track rewayah fallback resolution + range formatting
    let segments = vec![
        WordTimingSegment {
            word_position: 1,
            timestamp_from_ms: 0,
            timestamp_to_ms: 450,
        },
        WordTimingSegment {
            word_position: 2,
            timestamp_from_ms: 450,
            timestamp_to_ms: 920,
        },
        WordTimingSegment {
            word_position: 3,
            timestamp_from_ms: 920,
            timestamp_to_ms: 1500,
        },
    ];
    assert_eq!(
        binary_search_word(&segments, 0).map(|w| w.word_position),
        Some(1)
    );
    assert_eq!(
        binary_search_word(&segments, 449).map(|w| w.word_position),
        Some(1)
    );
    assert_eq!(
        binary_search_word(&segments, 450).map(|w| w.word_position),
        Some(2)
    );
    assert_eq!(
        binary_search_word(&segments, 1499).map(|w| w.word_position),
        Some(3)
    );
    assert_eq!(binary_search_word(&segments, 1500), None);

    // Known bundled rewayah -> no fallback; unbundled canonical rewayah (Al-Kisa'i) -> Hafs fallback!
    let r_warsh = resolve_track_rewayah(Some("Warsh A'n Nafi'"), None, true);
    assert_eq!(r_warsh.rewayah, RewayahId::Warsh);
    assert!(!r_warsh.is_fallback);
    let r_kisai = resolve_track_rewayah(Some("Al-Kisa'i"), None, true);
    assert_eq!(r_kisai.rewayah, RewayahId::Hafs);
    assert!(r_kisai.is_fallback);
    // Combined Qira'ah slug "rowis-rawh-an-yakoob" -> None canonical slug, falls back cleanly
    assert_eq!(
        CanonicalRewayah::resolve_from_name("rowis-rawh-an-yakoob"),
        None
    );

    // Range formatting & hafs_keys_to_unit_keys
    assert_eq!(
        format_verse_key_range(&["2:1".to_owned(), "2:2".to_owned()]).as_deref(),
        Some("2:1-2")
    );
    assert_eq!(
        format_verse_key_range(&["2:286".to_owned(), "3:1".to_owned()]).as_deref(),
        Some("2:286-3:1")
    );
    let vm = RewayahVerseMapService::new();
    assert_eq!(
        hafs_keys_to_unit_keys(&["1:7".to_owned()], CanonicalRewayah::Warsh, &vm),
        vec!["1:6", "1:7"]
    );
}

#[test]
fn major1_post_timeout_background_vote_upgrades_verdict_while_preserving_failure_cooldown() {
    let mut svc = TimingNumberingService::new();
    let warsh_14 = load_fixture_set("warsh-14");
    let fatiha = warsh_14.get(&1).expect("warsh-14 fatiha");

    // 1. Initial 5s timeout stamps the 5-minute retry cooldown (`retry_vote_at_ms`),
    //    returning `Unknown` so concurrent/subsequent loads do NOT launch duplicate network fetches.
    let v_timeout = svc.complete_vote_with_loader(
        "14",
        CanonicalRewayah::Warsh,
        |_| false,
        |_, _| None,
        true,
        10_000,
    );
    assert_eq!(v_timeout, TimingSetClass::Unknown);
    assert_eq!(
        svc.known_set_class("14", CanonicalRewayah::Warsh, 10_500),
        Some(TimingSetClass::Unknown)
    );
    assert!(
        svc.missing_discriminating_sample_surahs(
            "14",
            CanonicalRewayah::Warsh,
            |_| true,
            |_| false,
            10_500
        )
        .is_empty(),
        "5-min cooldown must still throttle redundant sample downloads immediately after timeout"
    );
    // Ambiguous Surah 1 stays Disabled while downloads are still in flight.
    let during_cooldown = svc
        .resolve_sync("14", 1, fatiha, Some(CanonicalRewayah::Warsh), 10_500)
        .expect("cooldown resolves sync as Disabled");
    assert_eq!(during_cooldown.mode(), TimingNumberingMode::Disabled);

    // 2. 1 second later (STILL inside the 5-min retry cooldown!), background downloads finish
    //    populating all 5 discriminating Warsh sample surahs -> `complete_vote_with_loader(..., false)`
    //    MUST bypass `retry_vote_at_ms`, tally the samples, clear the cooldown, and upgrade to Riwayah!
    let v_bg = svc.complete_vote_with_loader(
        "14",
        CanonicalRewayah::Warsh,
        |s| warsh_14.contains_key(&s),
        |_, s| warsh_14.get(&s).cloned(),
        false,
        11_000,
    );
    assert_eq!(
        v_bg,
        TimingSetClass::Riwayah,
        "post-timeout background vote must immediately upgrade set class to Riwayah"
    );
    assert_eq!(
        svc.known_set_class("14", CanonicalRewayah::Warsh, 11_100),
        Some(TimingSetClass::Riwayah)
    );
    let upgraded = svc
        .resolve_sync("14", 1, fatiha, Some(CanonicalRewayah::Warsh), 11_100)
        .expect("upgraded Fatiha resolves sync");
    assert_eq!(upgraded.mode(), TimingNumberingMode::Riwayah);

    // 3. A stale delayed `timed_out: true` arriving AFTER a conclusive verdict MUST NEVER downgrade it.
    let v_late_timeout = svc.complete_vote_with_loader(
        "14",
        CanonicalRewayah::Warsh,
        |_| false,
        |_, _| None,
        true,
        11_200,
    );
    assert_eq!(v_late_timeout, TimingSetClass::Riwayah);
    assert_eq!(
        svc.known_set_class("14", CanonicalRewayah::Warsh, 11_300),
        Some(TimingSetClass::Riwayah)
    );

    // 4. Repeated network failure (< 3 samples downloaded when background finishes) MUST keep
    //    the 5-minute retry cooldown active so offline/broken sets stay throttled.
    let v_fail_timeout = svc.complete_vote_with_loader(
        "offline-warsh",
        CanonicalRewayah::Warsh,
        |_| false,
        |_, _| None,
        true,
        20_000,
    );
    assert_eq!(v_fail_timeout, TimingSetClass::Unknown);
    let v_fail_bg = svc.complete_vote_with_loader(
        "offline-warsh",
        CanonicalRewayah::Warsh,
        |s| s == 106 || s == 107,
        |_, s| warsh_14.get(&s).cloned(),
        false,
        21_000,
    );
    assert_eq!(v_fail_bg, TimingSetClass::Unknown);
    assert_eq!(
        svc.known_set_class("offline-warsh", CanonicalRewayah::Warsh, 22_000),
        Some(TimingSetClass::Unknown)
    );
    assert!(
        svc.missing_discriminating_sample_surahs(
            "offline-warsh",
            CanonicalRewayah::Warsh,
            |_| true,
            |_| false,
            22_000
        )
        .is_empty(),
        "failed background vote (< 3 observations) must preserve 5-min retry cooldown"
    );
}

// @ai-start
#[test]
fn catalog_display_names_and_slugs_resolve_to_their_rewayah() {
    for entry in bayaan_content::CANONICAL_REWAYAT_REGISTRY {
        for name in [entry.display_name, entry.slug] {
            let resolved = CanonicalRewayah::resolve_from_name(name);
            // The combined Ruwais and Rawh recording is no single rewayah.
            if entry.slug == "ruwais-rawh" {
                assert_eq!(resolved, None, "{name}");
                continue;
            }
            let resolved = resolved.unwrap_or_else(|| panic!("{name} is unresolved"));
            assert_eq!(resolved.to_rewayah_id(), entry.mushaf_rewayah, "{name}");
        }
    }
    for (name, expected) in [
        ("Ibn Dhakwan", CanonicalRewayah::IbnDhakwan),
        ("Khalaf (Hamzah)", CanonicalRewayah::KhalafAnHamzah),
        ("Al-Duri (al-Kisa'i)", CanonicalRewayah::AlDuriAlKisai),
        ("Abu al-Harith", CanonicalRewayah::AbuAlHarith),
        ("Ibn Jammaz", CanonicalRewayah::IbnJammaz),
        ("Ibn Wardan", CanonicalRewayah::IbnWardan),
    ] {
        assert_eq!(CanonicalRewayah::resolve_from_name(name), Some(expected));
        assert_eq!(expected.short_label_en(), name);
    }
}

#[test]
fn a_duri_display_name_tracks_in_rewayah_numbering() {
    let name = "Al-Duri (Abu Amr)";
    let entries: Vec<RawAyahTimestamp> = (1..=7)
        .map(|ayah| RawAyahTimestamp {
            surah_number: 1,
            ayah_number: ayah,
            timestamp_from_ms: u64::from(ayah) * 1_000,
            timestamp_to_ms: u64::from(ayah) * 1_000 + 900,
            duration_ms: 900,
        })
        .collect();
    let decision = decide_surah_numbering(
        SurahNumberingInput {
            reciter_rewayah: CanonicalRewayah::resolve_from_name(name),
            surah: 1,
            entries: &entries,
            set_class: Some(TimingSetClass::Riwayah),
        },
        &RewayahVerseMapService::new(),
    );
    assert_eq!(decision.mode, TimingNumberingMode::Riwayah);

    let track = resolve_track_rewayah(Some(name), None, true);
    assert_eq!(track.rewayah, RewayahId::Duri);
    assert!(!track.is_fallback);
    assert_eq!(track.short_label, name);
}
// @ai-end
