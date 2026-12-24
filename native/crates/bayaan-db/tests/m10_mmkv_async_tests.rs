//! Exhaustive unit & fixture tests for M10 pure-Rust MMKVCore 2.4.0 Meta v4
//! and iOS `RCTAsyncLocalStorage_V1` / Android `RKStorage` readers.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::async_storage::{
    ALL_PERSISTED_ZUSTAND_KEYS, ALL_RAW_ASYNC_STORAGE_KEYS, DEFAULT_BUNDLED_TAFSEER_ID,
    IOS_ASYNC_STORAGE_INLINE_THRESHOLD, IOS_ASYNC_STORAGE_LEGACY_FALLBACK_SUBPATHS,
    IOS_ASYNC_STORAGE_PRIMARY_SUBPATH, KEY_ADHKAR_SESSION_V1, KEY_ADHKAR_SETTINGS,
    KEY_AMBIENT_STORE, KEY_ANALYTICS_CONSENT_STORE, KEY_CACHE_RECITER_SERVERS, KEY_CACHE_RECITERS,
    KEY_DEV_SETTINGS_STORE, KEY_DOWNLOADS_STORE, KEY_FOLLOW_ALONG_STORE, KEY_HAS_RATED,
    KEY_LAST_SEEN_CATALOG_VERSION, KEY_LAST_SEEN_VERSION, KEY_LEGACY_FAVORITE_RECITERS,
    KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS, KEY_LEGACY_LAST_POSITION, KEY_LEGACY_LAST_TRACK,
    KEY_LOVED_TRACKS_STORE, KEY_MUSHAF_PLAYER_STORE, KEY_MUSHAF_SEARCH_HISTORY,
    KEY_MUSHAF_SETTINGS, KEY_PLAY_COUNT_STORAGE, KEY_PLAYER_FAVORITE_RECITERS,
    KEY_PLAYER_RECENTLY_PLAYED, KEY_PLAYER_STORE, KEY_RECENT_SEARCHES, KEY_RECITER_MERGES_APPLIED,
    KEY_RECITER_STORAGE, KEY_SETTINGS_STORAGE, KEY_TAFSEER_STORE, KEY_THEME_STORAGE,
    KEY_UPLOADS_LAST_ORPHAN_CHECK, LegacyRecentlyPlayedTrack, extract_download_filename,
    ios_async_storage_overflow_filename, md5_hex, parse_async_storage_map, parse_zustand_envelope,
    read_and_parse_android_rk_storage, read_and_parse_ios_async_storage, read_android_rk_storage,
    read_ios_async_storage, read_ios_async_storage_detailed, read_ios_async_storage_with_fallbacks,
    write_android_rk_storage, write_ios_async_storage,
};
use bayaan_db::mmkv_v4::{
    self, MMKV_ALL_STORE_IDS, MMKV_FLAG_ENABLE_KEY_EXPIRE, MMKV_META_INFO_SIZE,
    MMKV_META_VERSION_DEFAULT, MMKV_META_VERSION_FLAG, MMKV_META_VERSION_RANDOM_IV,
    MMKV_META_VERSION_SEQUENCE, MMKV_MIGRATABLE_STORE_IDS, MMKV_SKIPPED_CACHE_STORE_IDS,
    MMKV_STORE_ANALYTICS, MMKV_STORE_ANALYTICS_AGGREGATION, MMKV_STORE_I18N,
    MMKV_STORE_MUSHAF_LAYOUTS, MMKV_STORE_MUSHAF_LINE_FITS, MMKV_STORE_MUSHAF_SESSION,
    MMKV_STORE_TABLET_SIDEBAR, MMKV_STORE_TIMING_SET_REWAYAH, MmkvSourceOrigin, MmkvV4Builder,
    decode_mmkv_bool, decode_mmkv_bytes, decode_mmkv_f64, decode_mmkv_string,
    is_skipped_mmkv_cache_store, parse_mmkv_bytes, parse_mmkv_meta_info,
    read_all_migratable_mmkv_stores, read_mmkv_store_dir, read_mmkv_store_file,
};
use bayaan_models::BayaanError;
use serde_json::json;

struct TempDirGuard {
    path: PathBuf,
}

impl TempDirGuard {
    fn new(label: &str) -> Self {
        static COUNTER: AtomicU64 = AtomicU64::new(0);
        let id = COUNTER.fetch_add(1, Ordering::Relaxed);
        let path =
            std::env::temp_dir().join(format!("bayaan_m10_{label}_{}_{}", std::process::id(), id));
        let _ = std::fs::remove_dir_all(&path);
        std::fs::create_dir_all(&path).expect("create temp test dir");
        Self { path }
    }

    fn path(&self) -> &std::path::Path {
        &self.path
    }
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.path);
    }
}

// ── MMKVCore 2.4.0 Meta v4 Tests ─────────────────────────────────────────────

#[test]
fn mmkv_v4_exact_contract_bytes_for_double_length_string_and_crc_meta() {
    // Contract reference example: key "language_preference", value "en"
    // Double-length string: outer_val_len = 3, val_bytes = [0x02, 0x65, 0x6e]
    let mut builder = MmkvV4Builder::new().with_page_padding(16_384);
    builder.put_string("language_preference", "en");
    let (data, crc) = builder.build();

    assert_eq!(data.len(), 16_384);
    assert_eq!(crc.len(), 16_384);

    // Meta v4 leaves data[0..4] zeroed!
    assert_eq!(&data[0..4], &[0, 0, 0, 0]);
    // Leading varint32 at offset 4 is 0x00.
    assert_eq!(data[4], 0x00);

    let meta = parse_mmkv_meta_info(&crc).expect("valid meta v4");
    assert_eq!(meta.version, MMKV_META_VERSION_FLAG);
    assert_eq!(meta.sequence, 1);
    assert!(!meta.is_encrypted());
    assert!(!meta.enable_key_expire());
    // Payload: 1 (leading 0x00) + 1 (key_len=19) + 19 (key) + 1 (outer_len=3) + 3 ([0x02,'e','n']) = 25
    assert_eq!(meta.actual_size, 25);
    assert_eq!(
        u32::from_le_bytes(crc[28..32].try_into().expect("4 bytes")),
        25
    );

    // Check raw encoded value bytes directly in data buffer
    let val_start = 4 + 1 + 1 + "language_preference".len();
    assert_eq!(data[val_start], 3); // outer_val_len
    assert_eq!(&data[val_start + 1..val_start + 4], &[0x02, b'e', b'n']);

    let parsed = parse_mmkv_bytes(MMKV_STORE_I18N, &data, Some(&crc)).expect("parse ok");
    assert!(parsed.exists);
    assert!(!parsed.skipped_cache);
    assert_eq!(parsed.diagnostics.crc_valid, Some(true));
    assert!(!parsed.diagnostics.truncated_tail);
    assert_eq!(parsed.diagnostics.declared_actual_size, 25);
    assert_eq!(parsed.diagnostics.parsed_payload_bytes, 25);
    assert_eq!(parsed.diagnostics.records_decoded, 1);
    assert_eq!(
        parsed.get_raw("language_preference"),
        Some(&[0x02, b'e', b'n'][..])
    );
    assert_eq!(
        parsed.get_string("language_preference").as_deref(),
        Some("en")
    );
}

#[test]
fn mmkv_v4_all_value_types_long_strings_arabic_and_empty_string_vs_tombstone() {
    let long_ascii = "A".repeat(20_000); // Forces 3-byte varint32 inner/outer length!
    let arabic = "بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ — سورة الفاتحة";
    let raw_buf = vec![0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0xFF];

    let mut builder = MmkvV4Builder::new()
        .with_leading_varint(300) // multi-byte leading dummy varint
        .with_flags(MMKV_FLAG_ENABLE_KEY_EXPIRE);
    builder
        .put_string("empty_str", "")
        .put_string("arabic", arabic)
        .put_string("long_str", &long_ascii)
        .put_bytes("buf", &raw_buf)
        .put_f64("page", 604.0)
        .put_f64("neg", -42.75)
        .put_f64("zero", 0.0)
        .put_bool("flag_true", true)
        .put_bool("flag_false", false)
        .put_string("json_obj", r#"{"date":"2026-12-10","listeningMs":90000}"#);

    let (data, crc) = builder.build();
    let parsed = parse_mmkv_bytes("test-types", &data, Some(&crc)).expect("parse ok");

    assert_eq!(parsed.diagnostics.crc_valid, Some(true));
    assert!(parsed.meta.as_ref().expect("meta").enable_key_expire());
    assert_eq!(parsed.len(), 10);
    assert!(!parsed.is_empty());

    // Empty string has outer_val_len=1, val_bytes=[0x00] — NOT deleted as tombstone!
    assert!(parsed.contains_key("empty_str"));
    assert_eq!(parsed.get_raw("empty_str"), Some(&[0x00][..]));
    assert_eq!(parsed.get_string("empty_str").as_deref(), Some(""));

    assert_eq!(parsed.get_string("arabic").as_deref(), Some(arabic));
    assert_eq!(
        parsed.get_string("long_str").as_deref(),
        Some(long_ascii.as_str())
    );
    assert_eq!(parsed.get_bytes("buf"), Some(raw_buf.as_slice()));
    assert_eq!(parsed.get_f64("page"), Some(604.0));
    assert_eq!(parsed.get_f64("neg"), Some(-42.75));
    assert_eq!(parsed.get_f64("zero"), Some(0.0));
    assert_eq!(parsed.get_bool("flag_true"), Some(true));
    assert_eq!(parsed.get_bool("flag_false"), Some(false));

    let json_val = parsed
        .get_json("json_obj")
        .expect("valid json")
        .expect("some json");
    assert_eq!(json_val["date"], "2026-12-10");
    assert_eq!(json_val["listeningMs"], 90_000);
    assert_eq!(parsed.get_json("nonexistent").expect("ok none"), None);

    // Direct decoder edge checks
    assert_eq!(decode_mmkv_bool(&[0x02]), None);
    assert_eq!(decode_mmkv_bool(&[]), None);
    assert_eq!(decode_mmkv_f64(&[1, 2, 3]), None);
    assert_eq!(decode_mmkv_bytes(&[0x05, 0x01, 0x02]), None); // truncated inner
    assert_eq!(decode_mmkv_string(&[0x02, 0xFF, 0xFE]), None); // invalid UTF-8
}

#[test]
fn mmkv_v4_append_log_last_write_wins_and_tombstones() {
    let mut builder = MmkvV4Builder::new();
    builder
        .put_string("lang", "en")
        .put_string("temp", "will-be-deleted")
        .put_string("resurrect", "first")
        .put_string("lang", "ar") // overwrite
        .put_tombstone("temp") // delete
        .put_tombstone("never_existed") // safe no-op tombstone
        .put_tombstone("resurrect") // delete then re-add
        .put_string("resurrect", "second");

    let (data, crc) = builder.build();
    let parsed = parse_mmkv_bytes("append-log", &data, Some(&crc)).expect("parse ok");

    assert_eq!(parsed.diagnostics.crc_valid, Some(true));
    assert_eq!(parsed.diagnostics.records_decoded, 8);
    assert_eq!(parsed.diagnostics.tombstones_applied, 3);
    assert_eq!(parsed.len(), 2);
    assert_eq!(parsed.get_string("lang").as_deref(), Some("ar"));
    assert!(!parsed.contains_key("temp"));
    assert_eq!(parsed.get_string("resurrect").as_deref(), Some("second"));
}

#[test]
fn mmkv_v4_legacy_v2_header_missing_crc_and_stale_header_precedence() {
    // 1. Legacy v0, v1, v2 stores (use data[0..4])
    for version in [
        MMKV_META_VERSION_DEFAULT,
        MMKV_META_VERSION_SEQUENCE,
        MMKV_META_VERSION_RANDOM_IV,
    ] {
        let mut legacy_builder = MmkvV4Builder::new()
            .with_version(version)
            .with_sequence(7)
            .with_legacy_header_size(true);
        legacy_builder.put_string("k", "legacy-val");
        let (legacy_data, legacy_crc) = legacy_builder.build();
        assert_ne!(&legacy_data[0..4], &[0, 0, 0, 0]);
        let parsed =
            parse_mmkv_bytes("legacy", &legacy_data, Some(&legacy_crc)).expect("parse legacy");
        assert_eq!(parsed.get_string("k").as_deref(), Some("legacy-val"));
        assert_eq!(parsed.diagnostics.crc_valid, Some(true));
        assert_eq!(parsed.meta.as_ref().expect("meta").sequence, 7);

        // Missing .crc falls back to data[0..4]
        let parsed_no_crc = parse_mmkv_bytes("legacy", &legacy_data, None).expect("parse no crc");
        assert_eq!(parsed_no_crc.get_string("k").as_deref(), Some("legacy-val"));
        assert_eq!(parsed_no_crc.diagnostics.crc_valid, None);
    }

    // 2. Corrupt CRC with valid payload still recovers all records while flagging crc_valid=false
    let mut bad_crc_builder = MmkvV4Builder::new().with_corrupt_crc(0xDEAD_BEEF);
    bad_crc_builder.put_string("k", "intact");
    let (bad_d, bad_c) = bad_crc_builder.build();
    let parsed_bad_crc = parse_mmkv_bytes("bad-crc", &bad_d, Some(&bad_c)).expect("parse");
    assert_eq!(parsed_bad_crc.diagnostics.crc_valid, Some(false));
    assert!(!parsed_bad_crc.diagnostics.truncated_tail);
    assert_eq!(parsed_bad_crc.get_string("k").as_deref(), Some("intact"));

    // 3. Empty post-clearAll store with 1-byte leading varint 0x00
    let mut cleared_crc = vec![0u8; MMKV_META_INFO_SIZE];
    let cleared_data = vec![0x00, 0x00, 0x00, 0x00, 0x00];
    let cleared_digest = crc32fast::hash(&[0x00]);
    cleared_crc[0..4].copy_from_slice(&cleared_digest.to_le_bytes());
    cleared_crc[4..8].copy_from_slice(&4u32.to_le_bytes());
    cleared_crc[28..32].copy_from_slice(&1u32.to_le_bytes());
    let parsed_cleared =
        parse_mmkv_bytes("cleared", &cleared_data, Some(&cleared_crc)).expect("cleared ok");
    assert!(parsed_cleared.is_empty());
    assert_eq!(parsed_cleared.diagnostics.crc_valid, Some(true));
    assert!(!parsed_cleared.diagnostics.truncated_tail);

    // 4. Upgraded v4 store with stale smaller data[0..4] MUST trust .crc[28..32]
    let mut upgraded = MmkvV4Builder::new().with_stale_header_size(5);
    upgraded
        .put_string("first", "one")
        .put_string("second", "two");
    let (up_data, up_crc) = upgraded.build();
    assert_eq!(u32::from_le_bytes(up_data[0..4].try_into().expect("4b")), 5);
    let parsed_up = parse_mmkv_bytes("upgraded", &up_data, Some(&up_crc)).expect("parse up");
    assert_eq!(parsed_up.diagnostics.crc_valid, Some(true));
    assert_eq!(parsed_up.get_string("first").as_deref(), Some("one"));
    assert_eq!(parsed_up.get_string("second").as_deref(), Some("two"));
}

#[test]
fn mmkv_v4_corrupt_and_truncated_tail_recovery_preserves_prior_records() {
    // Checkpoint two good records, then append a third record and a half-written corrupt tail
    let mut builder = MmkvV4Builder::new();
    builder
        .put_string("good_1", "alpha")
        .put_f64("good_2", 114.0);
    builder.mark_last_confirmed_checkpoint();
    builder.put_bool("good_3", true);
    // Corrupt truncated record: key_len=10, only 3 bytes of key!
    builder.append_raw_tail(&[0x0A, b'b', b'a', b'd']);
    let (data, mut crc) = builder.build();
    // Corrupt CRC digest to simulate crash before .crc flush
    crc[0] ^= 0xFF;

    let parsed = parse_mmkv_bytes("crash-tail", &data, Some(&crc)).expect("must recover");
    assert_eq!(parsed.diagnostics.crc_valid, Some(false));
    assert_eq!(parsed.diagnostics.last_confirmed_crc_valid, Some(true));
    assert!(parsed.diagnostics.truncated_tail);
    assert!(parsed.diagnostics.corrupt_tail_offset.is_some());
    // All 3 complete records before the half-written tail are recovered!
    assert_eq!(parsed.get_string("good_1").as_deref(), Some("alpha"));
    assert_eq!(parsed.get_f64("good_2"), Some(114.0));
    assert_eq!(parsed.get_bool("good_3"), Some(true));
    assert_eq!(parsed.len(), 3);

    // Also test declared actual_size > file size (hard truncated file)
    let mut big_claim = MmkvV4Builder::new().with_declared_actual_size(999_999);
    big_claim.put_string("survived", "yes");
    let (trunc_data, trunc_crc) = big_claim.build();
    let parsed_trunc =
        parse_mmkv_bytes("hard-trunc", &trunc_data, Some(&trunc_crc)).expect("must not panic");
    assert!(parsed_trunc.diagnostics.truncated_tail);
    assert_eq!(parsed_trunc.diagnostics.crc_valid, Some(false));
    assert_eq!(parsed_trunc.get_string("survived").as_deref(), Some("yes"));

    // Test every single byte prefix truncation of a valid store — zero panics!
    let mut multi = MmkvV4Builder::new();
    multi
        .put_string("k1", "value-one")
        .put_f64("k2", 42.5)
        .put_bool("k3", false)
        .put_tombstone("k1");
    let (full_data, full_crc) = multi.build();
    for cut in 0..=full_data.len() {
        let res = parse_mmkv_bytes("prefix-cut", &full_data[..cut], Some(&full_crc));
        assert!(res.is_ok(), "prefix cut at {cut} must not error or panic");
    }
    for crc_cut in 0..=full_crc.len() {
        let res = parse_mmkv_bytes("crc-cut", &full_data, Some(&full_crc[..crc_cut]));
        assert!(res.is_ok(), "crc cut at {crc_cut} must not error or panic");
    }
}

#[test]
fn mmkv_v4_fuzz_malformed_inputs_and_encrypted_rejection() {
    // 1. Encrypted store rejected cleanly
    let mut enc = MmkvV4Builder::new().with_iv([0x11; 16]);
    enc.put_string("secret", "cipher");
    let (enc_data, enc_crc) = enc.build();
    let err = parse_mmkv_bytes("encrypted", &enc_data, Some(&enc_crc))
        .expect_err("encrypted store must fail");
    assert!(matches!(err, BayaanError::SerializationError { .. }));

    // 2. Empty file / 1..3 byte header / empty meta store
    let empty = parse_mmkv_bytes("empty", &[], None).expect("empty ok");
    assert!(empty.is_empty());
    let short = parse_mmkv_bytes("short", &[0x01, 0x02], None).expect("short ok");
    assert!(short.diagnostics.truncated_tail);
    assert!(short.is_empty());

    let (zero_data, zero_crc) = MmkvV4Builder::new().with_page_padding(4096).build();
    let zero_parsed =
        parse_mmkv_bytes("empty-v4", &zero_data, Some(&zero_crc)).expect("empty v4 ok");
    assert!(zero_parsed.is_empty());
    assert_eq!(zero_parsed.diagnostics.crc_valid, Some(true));

    // 3. Corrupt tails: zero key_len, invalid UTF-8 key, overflowing varint32, truncated value
    let nasty_tails: [&[u8]; 5] = [
        &[0x00, 0x00, 0x00],                         // key_len == 0
        &[0x02, 0xFF, 0xFE, 0x01, 0x00],             // invalid UTF-8 key
        &[0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01],       // overflowing varint32
        &[0x01, b'a', 0xFF, 0xFF, 0xFF, 0xFF, 0x0F], // giant val_len > remaining
        &[0x01, b'a', 0x05, 0x01, 0x02],             // truncated val_bytes
    ];
    for (idx, tail) in nasty_tails.iter().enumerate() {
        let mut b = MmkvV4Builder::new();
        b.put_string("ok", "preserved");
        b.append_raw_tail(tail);
        let (d, c) = b.build();
        let parsed = parse_mmkv_bytes(&format!("nasty-{idx}"), &d, Some(&c))
            .expect("nasty tail must not panic");
        assert!(parsed.diagnostics.truncated_tail);
        assert_eq!(parsed.get_string("ok").as_deref(), Some("preserved"));
    }

    // 4. Deterministic pseudo-random byte fuzzing (200 cases)
    let mut state: u64 = 0x5EED_CAFE_1234_5678;
    for case in 0..200 {
        let len = (case * 17) % 193;
        let mut fuzz_data = Vec::with_capacity(len);
        for _ in 0..len {
            state = state
                .wrapping_mul(6364136223846793005)
                .wrapping_add(1442695040888963407);
            fuzz_data.push((state >> 32) as u8);
        }
        let mut fuzz_crc = [0u8; MMKV_META_INFO_SIZE];
        // Keep IV zeroed so we exercise parser body rather than encryption check
        fuzz_crc[4..8].copy_from_slice(&4u32.to_le_bytes());
        fuzz_crc[28..32].copy_from_slice(&((state as u32) % 512).to_le_bytes());
        let _ = parse_mmkv_bytes("fuzz", &fuzz_data, Some(&fuzz_crc));
        let _ = parse_mmkv_bytes("fuzz-nocrc", &fuzz_data, None);
    }
}

#[test]
fn mmkv_v4_ios_primary_fallback_android_dir_and_cache_skipping_all_8_stores() {
    assert_eq!(MMKV_ALL_STORE_IDS.len(), 8);
    assert_eq!(MMKV_MIGRATABLE_STORE_IDS.len(), 6);
    assert_eq!(MMKV_SKIPPED_CACHE_STORE_IDS.len(), 2);
    assert!(is_skipped_mmkv_cache_store(MMKV_STORE_MUSHAF_LAYOUTS));
    assert!(is_skipped_mmkv_cache_store(MMKV_STORE_MUSHAF_LINE_FITS));
    assert!(!is_skipped_mmkv_cache_store(MMKV_STORE_I18N));

    let root = TempDirGuard::new("mmkv_ios_android");
    let app_group_root = root.path().join("group.com.bayaan.app");
    let docs_mmkv = root.path().join("Documents").join("mmkv");
    std::fs::create_dir_all(&app_group_root).expect("mkdir app group");
    std::fs::create_dir_all(&docs_mmkv).expect("mkdir docs mmkv");

    // 1. i18n in BOTH primary (AppGroup) & fallback (Documents/mmkv) — primary must win,
    //    and a tombstoned key in primary must NOT be resurrected from fallback!
    let mut fb_i18n = MmkvV4Builder::new();
    fb_i18n
        .put_string("language_preference", "en")
        .put_string("old_deleted", "stale");
    fb_i18n
        .write_to_dir(&docs_mmkv, MMKV_STORE_I18N)
        .expect("write fb i18n");

    let mut prim_i18n = MmkvV4Builder::new().with_page_padding(16_384);
    prim_i18n
        .put_string("language_preference", "ar")
        .put_string("old_deleted", "tmp")
        .put_tombstone("old_deleted");
    prim_i18n
        .write_to_dir(&app_group_root, MMKV_STORE_I18N)
        .expect("write primary i18n");

    // 2. tablet-sidebar ONLY in pre-AppGroup fallback
    let mut fb_sidebar = MmkvV4Builder::new();
    fb_sidebar.put_bool("collapsed", true);
    fb_sidebar
        .write_to_dir(&docs_mmkv, MMKV_STORE_TABLET_SIDEBAR)
        .expect("write fb sidebar");

    // 3. analytics in primary
    let mut prim_analytics = MmkvV4Builder::new();
    prim_analytics.put_string("device_id", "11111111-2222-4333-8444-555555555555");
    prim_analytics
        .write_to_dir(&app_group_root, MMKV_STORE_ANALYTICS)
        .expect("write analytics");

    // 4. analytics-aggregation in primary
    let mut prim_agg = MmkvV4Builder::new();
    prim_agg
        .put_string(
            "analytics:daily:2026-12-09",
            r#"{"date":"2026-12-09","listeningMs":120000,"reciters":{"37761060-bd83-4b46-8fec-e71627eb0531":60000}}"#,
        )
        .put_string(
            "analytics:khatmah:current",
            r#"{"id":"k1","startedAt":"2026-11-01T00:00:00Z","surahsCompleted":["1","2"]}"#,
        )
        .put_string("analytics:goal", "25")
        .put_string("analytics:daily:corrupt", "{not-json");
    prim_agg
        .write_to_dir(&app_group_root, MMKV_STORE_ANALYTICS_AGGREGATION)
        .expect("write agg");

    // 5. mushaf-session in primary
    let mut prim_session = MmkvV4Builder::new();
    prim_session
        .put_bool("lastScreenWasMushaf", true)
        .put_f64("lastReadPage", 293.0)
        .put_f64("lastReadSurahId", 18.0)
        .put_f64("lastReadSurahPage", 293.0)
        .put_f64("lastOpeningPage", 293.0)
        .put_string("lastOpeningText", "الْحَمْدُ لِلَّهِ الَّذِي أَنزَلَ عَلَىٰ عَبْدِهِ الْكِتَابَ");
    prim_session
        .write_to_dir(&app_group_root, MMKV_STORE_MUSHAF_SESSION)
        .expect("write mushaf-session");

    // 6. timing-set-rewayah in primary
    let mut prim_timing = MmkvV4Builder::new();
    prim_timing
        .put_string("rew-101", "warsh")
        .put_string("rew-202", "qalun");
    prim_timing
        .write_to_dir(&app_group_root, MMKV_STORE_TIMING_SET_REWAYAH)
        .expect("write timing-set-rewayah");

    // 7 & 8. Put intentionally corrupt/encrypted-looking garbage in the 2 disposable cache stores
    // to prove they are NEVER even opened/parsed!
    std::fs::write(
        app_group_root.join(MMKV_STORE_MUSHAF_LAYOUTS),
        b"corrupt-cache",
    )
    .expect("write cache 1");
    std::fs::write(
        app_group_root.join(MMKV_STORE_MUSHAF_LINE_FITS),
        b"corrupt-cache",
    )
    .expect("write cache 2");

    // Direct cache calls return skipped_cache == true
    let skipped_1 =
        read_mmkv_store_dir(&app_group_root, Some(&docs_mmkv), MMKV_STORE_MUSHAF_LAYOUTS)
            .expect("skip layout cache");
    assert!(skipped_1.skipped_cache);
    assert_eq!(skipped_1.origin, MmkvSourceOrigin::SkippedCache);
    assert!(skipped_1.is_empty());

    let skipped_2 = read_mmkv_store_file(
        &app_group_root.join(MMKV_STORE_MUSHAF_LINE_FITS),
        None,
        MMKV_STORE_MUSHAF_LINE_FITS,
    )
    .expect("skip line fit cache");
    assert!(skipped_2.skipped_cache);

    // Path traversal store IDs rejected cleanly
    assert!(matches!(
        read_mmkv_store_dir(&app_group_root, None, "../secret"),
        Err(BayaanError::InvalidArgument { .. })
    ));
    assert!(matches!(
        read_mmkv_store_dir(&app_group_root, None, ""),
        Err(BayaanError::InvalidArgument { .. })
    ));

    // Read full snapshot across iOS primary + fallback
    let snap = read_all_migratable_mmkv_stores(&app_group_root, Some(&docs_mmkv))
        .expect("read all 6 migratable stores");

    assert_eq!(
        snap.skipped_cache_stores,
        vec!["mushaf-layouts", "mushaf-line-fits"]
    );
    assert_eq!(
        snap.stores[MMKV_STORE_I18N].origin,
        MmkvSourceOrigin::Primary
    );
    assert!(!snap.stores[MMKV_STORE_I18N].contains_key("old_deleted"));
    assert_eq!(snap.i18n.language_preference.as_deref(), Some("ar"));

    assert_eq!(
        snap.stores[MMKV_STORE_TABLET_SIDEBAR].origin,
        MmkvSourceOrigin::Fallback
    );
    assert_eq!(snap.tablet_sidebar.collapsed, Some(true));

    assert_eq!(
        snap.analytics.device_id.as_deref(),
        Some("11111111-2222-4333-8444-555555555555")
    );
    assert_eq!(snap.analytics_aggregation.daily_aggregates.len(), 1);
    assert_eq!(
        snap.analytics_aggregation.daily_aggregates["2026-12-09"]["listeningMs"],
        120_000
    );
    assert_eq!(snap.analytics_aggregation.daily_goal_minutes, Some(25.0));
    assert!(snap.analytics_aggregation.khatmah_current.is_some());
    assert_eq!(
        snap.analytics_aggregation.skipped_invalid_keys,
        vec!["analytics:daily:corrupt"]
    );

    assert_eq!(snap.mushaf_session.last_screen_was_mushaf, Some(true));
    assert_eq!(snap.mushaf_session.last_read_page, Some(293));
    assert_eq!(snap.mushaf_session.last_read_surah_id, Some(18));
    assert_eq!(snap.mushaf_session.last_read_surah_page, Some(293));
    assert_eq!(snap.mushaf_session.last_opening_page, Some(293));
    assert!(snap.mushaf_session.last_opening_text.is_some());

    assert_eq!(
        snap.timing_set_rewayah
            .entries
            .get("rew-101")
            .map(String::as_str),
        Some("warsh")
    );
    assert_eq!(
        snap.timing_set_rewayah
            .entries
            .get("rew-202")
            .map(String::as_str),
        Some("qalun")
    );

    // Android single-dir layout (`<filesDir>/mmkv`, fallback = None) with missing optional stores
    let android_mmkv = root.path().join("android_files").join("mmkv");
    let mut and_i18n = MmkvV4Builder::new().with_page_padding(4096);
    and_i18n.put_string("language_preference", "en");
    and_i18n
        .write_to_dir(&android_mmkv, MMKV_STORE_I18N)
        .expect("write android i18n");

    let and_snap = read_all_migratable_mmkv_stores(&android_mmkv, None).expect("android read");
    assert_eq!(and_snap.i18n.language_preference.as_deref(), Some("en"));
    assert_eq!(
        and_snap.stores[MMKV_STORE_I18N].origin,
        MmkvSourceOrigin::Primary
    );
    assert_eq!(
        and_snap.stores[MMKV_STORE_TABLET_SIDEBAR].origin,
        MmkvSourceOrigin::Missing
    );
    assert!(!and_snap.stores[MMKV_STORE_TABLET_SIDEBAR].exists);
}

// ── RFC 1321 MD5 Tests ───────────────────────────────────────────────────────

#[test]
fn md5_matches_all_rfc1321_vectors_and_bayaan_async_storage_keys() {
    // Official RFC 1321 Section A.5 test suite
    let rfc_vectors = [
        ("", "d41d8cd98f00b204e9800998ecf8427e"),
        ("a", "0cc175b9c0f1b6a831c399e269772661"),
        ("abc", "900150983cd24fb0d6963f7d28e17f72"),
        ("message digest", "f96b697d7cb7938d525a2f31aaf161d0"),
        (
            "abcdefghijklmnopqrstuvwxyz",
            "c3fcd3d76192e4007dfb496cca67e13b",
        ),
        (
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789",
            "d174ab98d277d9f5a5611c2c9f419d9f",
        ),
        (
            "12345678901234567890123456789012345678901234567890123456789012345678901234567890",
            "57edf4a22be3c955ac49da2e2107b67a",
        ),
    ];
    for (input, expected) in rfc_vectors {
        assert_eq!(md5_hex(input.as_bytes()), expected, "RFC vector '{input}'");
    }

    // Verified against macOS `md5 -q -s <key>` for real Bayaan AsyncStorage keys
    assert_eq!(
        ios_async_storage_overflow_filename(KEY_MUSHAF_SETTINGS),
        "672a7854b5c3e195bf6ca495d64b5040"
    );
    assert_eq!(
        ios_async_storage_overflow_filename(KEY_DOWNLOADS_STORE),
        "624f27441487f5a7f31c6d86e40b096f"
    );
    assert_eq!(
        ios_async_storage_overflow_filename(KEY_PLAYER_RECENTLY_PLAYED),
        "e1f8a4870ae10db09f0305aad494a402"
    );
    assert_eq!(
        ios_async_storage_overflow_filename(KEY_HAS_RATED),
        "e23b933356c1bb356e163861153280e7"
    );
    assert_eq!(
        ios_async_storage_overflow_filename(KEY_PLAYER_FAVORITE_RECITERS),
        "01c9f0e1fd3ddba690160f245763f82b"
    );
}

// ── iOS RCTAsyncLocalStorage_V1 + Android RKStorage Tests ────────────────────

#[test]
fn ios_async_storage_inline_utf16_threshold_md5_overflow_and_fallbacks() {
    let root = TempDirGuard::new("ios_async_storage");
    let primary_dir = root.path().join("primary");
    let fallback_dir = root.path().join("fallback");

    // Build exact boundary strings:
    // - 1024 ASCII chars (1024 UTF-16 code units -> INLINE)
    // - 1025 ASCII chars (1025 UTF-16 code units -> OVERFLOW MD5 file)
    // - 513 emoji '📖' (each is a surrogate pair = 2 UTF-16 units => 1026 UTF-16 units -> OVERFLOW!)
    let inline_boundary = "x".repeat(IOS_ASYNC_STORAGE_INLINE_THRESHOLD);
    let overflow_ascii = "y".repeat(IOS_ASYNC_STORAGE_INLINE_THRESHOLD + 1);
    let overflow_surrogate = "📖".repeat(513);

    let mut entries = BTreeMap::new();
    entries.insert("inline_exact".to_owned(), inline_boundary.clone());
    entries.insert("overflow_ascii".to_owned(), overflow_ascii.clone());
    entries.insert("overflow_emoji".to_owned(), overflow_surrogate.clone());

    write_ios_async_storage(&fallback_dir, &entries).expect("write ios async storage");

    // Verify wire layout in manifest.json directly
    let manifest_raw =
        std::fs::read_to_string(fallback_dir.join("manifest.json")).expect("read manifest");
    let manifest: serde_json::Value = serde_json::from_str(&manifest_raw).expect("parse manifest");
    assert_eq!(manifest["inline_exact"], inline_boundary);
    assert!(manifest["overflow_ascii"].is_null());
    assert!(manifest["overflow_emoji"].is_null());
    assert!(
        fallback_dir
            .join(ios_async_storage_overflow_filename("overflow_ascii"))
            .is_file()
    );
    assert!(
        fallback_dir
            .join(ios_async_storage_overflow_filename("overflow_emoji"))
            .is_file()
    );

    // Primary does not exist yet => fallback resolves cleanly!
    assert_eq!(
        IOS_ASYNC_STORAGE_PRIMARY_SUBPATH,
        "Application Support/com.bayaan.app/RCTAsyncLocalStorage_V1"
    );
    assert_eq!(
        IOS_ASYNC_STORAGE_LEGACY_FALLBACK_SUBPATHS,
        [
            "RCTAsyncLocalStorage_V1",
            "RNCAsyncLocalStorage_V1",
            "RCTAsyncLocalStorage"
        ]
    );
    let report = read_ios_async_storage_with_fallbacks(&primary_dir, &[fallback_dir.as_path()])
        .expect("fallback read");
    assert_eq!(report.source_dir.as_deref(), Some(fallback_dir.as_path()));
    assert_eq!(report.inline_count, 1);
    assert_eq!(report.overflow_count, 2);
    assert_eq!(report.entries, entries);
    assert!(report.missing_overflow_keys.is_empty());
    assert!(report.invalid_utf8_overflow_keys.is_empty());
    assert!(report.skipped_non_string_keys.is_empty());

    // Once primary exists, primary wins over fallback!
    let mut primary_entries = BTreeMap::new();
    primary_entries.insert("from_primary".to_owned(), "yes".to_owned());
    write_ios_async_storage(&primary_dir, &primary_entries).expect("write primary");
    let prim_report =
        read_ios_async_storage_with_fallbacks(&primary_dir, &[fallback_dir.as_path()])
            .expect("primary read");
    assert_eq!(
        prim_report.source_dir.as_deref(),
        Some(primary_dir.as_path())
    );
    assert_eq!(prim_report.entries, primary_entries);
}

#[test]
fn ios_async_storage_handles_missing_empty_corrupt_and_dangling_overflow_files() {
    let root = TempDirGuard::new("ios_async_malformed");

    // 1. Missing directory -> Ok(empty)
    let missing = read_ios_async_storage(&root.path().join("does_not_exist")).expect("missing ok");
    assert!(missing.is_empty());

    // 2. Empty manifest.json -> Ok(empty)
    let empty_dir = root.path().join("empty");
    std::fs::create_dir_all(&empty_dir).expect("mkdir");
    std::fs::write(empty_dir.join("manifest.json"), "   ").expect("write empty");
    assert!(
        read_ios_async_storage(&empty_dir)
            .expect("empty ok")
            .is_empty()
    );

    // 3. Corrupt JSON manifest -> Err(SerializationError)
    let corrupt_dir = root.path().join("corrupt");
    std::fs::create_dir_all(&corrupt_dir).expect("mkdir");
    std::fs::write(corrupt_dir.join("manifest.json"), "{broken json").expect("write corrupt");
    assert!(matches!(
        read_ios_async_storage(&corrupt_dir),
        Err(BayaanError::SerializationError { .. })
    ));

    // 4. Non-object JSON manifest -> Err(SerializationError)
    let array_dir = root.path().join("array");
    std::fs::create_dir_all(&array_dir).expect("mkdir");
    std::fs::write(array_dir.join("manifest.json"), "[]").expect("write array");
    assert!(matches!(
        read_ios_async_storage(&array_dir),
        Err(BayaanError::SerializationError { .. })
    ));

    // 5. Dangling null overflow key, invalid UTF-8 overflow file, and non-string value in manifest
    let partial_dir = root.path().join("partial");
    std::fs::create_dir_all(&partial_dir).expect("mkdir");
    std::fs::write(
        partial_dir.join("manifest.json"),
        r#"{
            "good": "hello",
            "dangling_null": null,
            "bad_utf8": null,
            "unexpected_num": 42
        }"#,
    )
    .expect("write partial manifest");
    std::fs::write(
        partial_dir.join(ios_async_storage_overflow_filename("bad_utf8")),
        [0xFFu8, 0xFE, 0xFD],
    )
    .expect("write bad utf8");

    let detailed = read_ios_async_storage_detailed(&partial_dir).expect("fault-isolated read");
    assert_eq!(detailed.entries.len(), 1);
    assert_eq!(
        detailed.entries.get("good").map(String::as_str),
        Some("hello")
    );
    assert_eq!(detailed.missing_overflow_keys, vec!["dangling_null"]);
    assert_eq!(detailed.invalid_utf8_overflow_keys, vec!["bad_utf8"]);
    assert_eq!(detailed.skipped_non_string_keys, vec!["unexpected_num"]);
}

#[test]
fn android_rk_storage_strict_readonly_empty_table_and_error_handling() {
    let root = TempDirGuard::new("android_rk");

    // 1. Missing file -> Err(IoError)
    assert!(matches!(
        read_android_rk_storage(&root.path().join("missing_RKStorage")),
        Err(BayaanError::IoError { .. })
    ));

    // 2. Corrupt non-SQLite file -> Err(DatabaseError)
    let corrupt_path = root.path().join("corrupt_RKStorage");
    std::fs::write(&corrupt_path, b"not a sqlite database at all").expect("write corrupt");
    assert!(matches!(
        read_android_rk_storage(&corrupt_path),
        Err(BayaanError::DatabaseError { .. })
    ));

    // 3. Valid SQLite DB without catalystLocalStorage table -> Ok(empty)
    let no_table_path = root.path().join("empty_RKStorage");
    {
        let conn = rusqlite::Connection::open(&no_table_path).expect("create empty db");
        conn.execute("CREATE TABLE other (id INTEGER)", [])
            .expect("create other");
    }
    assert!(
        read_android_rk_storage(&no_table_path)
            .expect("no table ok")
            .is_empty()
    );

    // 4. Mixed column affinities (NULL value skipped, int/real/text coerced safely)
    //    AND source file opened strictly read-only (0o444 permissions + byte-identical).
    let ro_path = root.path().join("readonly_RKStorage");
    {
        let conn = rusqlite::Connection::open(&ro_path).expect("create ro db");
        conn.execute_batch(
            "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value);
             INSERT INTO catalystLocalStorage (key, value) VALUES ('k_text', 'hello');
             INSERT INTO catalystLocalStorage (key, value) VALUES ('k_null', NULL);
             INSERT INTO catalystLocalStorage (key, value) VALUES ('k_int', 42);",
        )
        .expect("seed db");
    }
    let bytes_before = std::fs::read(&ro_path).expect("read before");

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&ro_path, std::fs::Permissions::from_mode(0o444))
            .expect("chmod 444");
    }

    let kv = read_android_rk_storage(&ro_path).expect("strict read-only succeeds on 0o444 file");
    assert_eq!(kv.get("k_text").map(String::as_str), Some("hello"));
    assert!(!kv.contains_key("k_null"));
    assert_eq!(kv.get("k_int").map(String::as_str), Some("42"));

    let bytes_after = std::fs::read(&ro_path).expect("read after");
    assert_eq!(bytes_before, bytes_after);

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(&ro_path, std::fs::Permissions::from_mode(0o644));
    }

    // 5. WAL-mode RKStorage with active WAL frames reads all committed WAL rows cleanly
    let wal_path = root.path().join("wal_RKStorage");
    {
        let conn = rusqlite::Connection::open(&wal_path).expect("create wal db");
        conn.execute_batch(
            "PRAGMA journal_mode = WAL;
             CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT NOT NULL);
             INSERT INTO catalystLocalStorage (key, value) VALUES ('wal_key', '{\"state\":{\"ok\":true},\"version\":0}');",
        )
        .expect("seed wal db");
        // Keep WAL writer connection open while reading read-only!
        let wal_kv = read_android_rk_storage(&wal_path).expect("read wal db while open");
        assert_eq!(
            wal_kv.get("wal_key").map(String::as_str),
            Some("{\"state\":{\"ok\":true},\"version\":0}")
        );
    }
}

// ── Full 31-Key Contract Parity Across iOS & Android ─────────────────────────

fn build_full_31_key_fixture() -> BTreeMap<String, String> {
    let mut kv = BTreeMap::new();

    // 1. settings-storage
    kv.insert(
        KEY_SETTINGS_STORAGE.to_owned(),
        json!({
            "state": {
                "askEveryTime": false,
                "defaultReciterSelection": "b5312425-cc6b-4e53-b862-5b389c5dea94",
                "reciterPreferences": {"rec-1": "rew-1"},
                "browseViewMode": "list",
                "browseSortOption": "revelation",
                "reciterProfileViewMode": "card",
                "reciterProfileSortOption": "desc",
                "recitersViewOpenCount": 7
            },
            "version": 0
        })
        .to_string(),
    );

    // 2. downloads-store (padded > 1024 chars so iOS writes an MD5 overflow file!)
    let mut downloads = vec![
        json!({
            "reciterId": "37761060-bd83-4b46-8fec-e71627eb0531",
            "surahId": "1",
            "rewayatId": "123",
            "filePath": "file:///var/mobile/Containers/Data/Application/UUID/Documents/001_37761060-bd83-4b46-8fec-e71627eb0531_123.mp3",
            "fileSize": 0,
            "downloadDate": 1_730_000_000_000i64,
            "status": "completed"
        }),
        json!({
            "reciterId": "rec-2",
            "surahId": 114,
            "rewayatId": "",
            "filePath": "114_rec-2.mp3",
            "fileSize": 524_288,
            "downloadDate": 1_730_000_100i64, // seconds -> normalized to ms
            "status": "completed"
        }),
    ];
    for s in 2..=15 {
        downloads.push(json!({
            "reciterId": "b5312425-cc6b-4e53-b862-5b389c5dea94",
            "surahId": s,
            "rewayatId": "hafs",
            "filePath": format!("/data/user/0/com.bayaan.app/files/{s:03}_b5312425.mp3"),
            "fileSize": 100_000 + s * 1000,
            "downloadDate": 1_730_000_200_000i64,
            "status": "completed"
        }));
    }
    kv.insert(
        KEY_DOWNLOADS_STORE.to_owned(),
        json!({
            "state": {
                "downloads": downloads,
                "playlists": [{
                    "id": "legacy-pl-1",
                    "name": "Morning",
                    "createdAt": 1_730_000_000_000i64,
                    "trackIds": ["rec-2:114:"]
                }]
            },
            "version": 0
        })
        .to_string(),
    );

    // 3. player-favorite-reciters-storage (FIXED stale key #2!)
    kv.insert(
        KEY_PLAYER_FAVORITE_RECITERS.to_owned(),
        json!({
            "state": {
                "favoriteReciterIds": ["rec-a", "rec-b"],
                "favoriteReciters": {
                    "rec-a": {"id": "rec-a", "name": "Reciter A", "favoritedAt": 1_730_001_000_000i64},
                    "rec-b": {"id": "rec-b", "name": "Reciter B", "favoritedAt": 1_730_002_000i64}
                }
            },
            "version": 0
        })
        .to_string(),
    );

    // 4. loved-tracks-store
    kv.insert(
        KEY_LOVED_TRACKS_STORE.to_owned(),
        json!({
            "state": {
                "tracks": [{
                    "reciterId": "rec-a",
                    "surahId": "36",
                    "rewayatId": "hafs",
                    "timestamp": 1_730_003_000_000i64
                }],
                "lastSynced": 1_730_004_000_000i64
            },
            "version": 0
        })
        .to_string(),
    );

    // 5. player-recently-played-storage (progress is [0.0..1.0] fraction, duration in seconds!)
    kv.insert(
        KEY_PLAYER_RECENTLY_PLAYED.to_owned(),
        json!({
            "state": {
                "recentTracks": [{
                    "reciter": {"id": "rec-a", "name": "Reciter A"},
                    "surah": {"id": 18, "name": "Al-Kahf"},
                    "rewayatId": "hafs",
                    "progress": 0.5,
                    "duration": 120.0,
                    "timestamp": 1_730_005_000_000i64
                }],
                "dismissedKey": "rec-z:1"
            },
            "version": 0
        })
        .to_string(),
    );

    // 6. player-store
    kv.insert(
        KEY_PLAYER_STORE.to_owned(),
        json!({
            "state": {
                "settings": {"repeatMode": "track"},
                "queue": {"tracks": [], "currentIndex": 0, "total": 0},
                "playback": {"state": "paused", "position": 33.5, "duration": 180.0, "rate": 1.25}
            },
            "version": 0
        })
        .to_string(),
    );

    // 7. adhkar-settings (FIXED stale key #4!)
    kv.insert(
        KEY_ADHKAR_SETTINGS.to_owned(),
        json!({
            "state": {
                "readingAidsByLanguage": {
                    "en": {"showTranslation": true, "showTransliteration": false},
                    "ar": {"showTranslation": false, "showTransliteration": false}
                },
                "arabicFontSize": 26,
                "translationFontSize": 18,
                "transliterationFontSize": 14
            },
            "version": 1
        })
        .to_string(),
    );

    // 8. ambient-store (FIXED stale key #5!)
    kv.insert(
        KEY_AMBIENT_STORE.to_owned(),
        json!({
            "state": {
                "currentSound": "rain",
                "volume": 0.35
            },
            "version": 0
        })
        .to_string(),
    );

    // 9. analytics-consent-store
    kv.insert(
        KEY_ANALYTICS_CONSENT_STORE.to_owned(),
        json!({"state": {"analyticsEnabled": false}, "version": 0}).to_string(),
    );

    // 10. dev-settings-store
    kv.insert(
        KEY_DEV_SETTINGS_STORE.to_owned(),
        json!({
            "state": {
                "showFloatingDevMenu": true,
                "forceNetworkBanner": false,
                "randomCardVariantIndex": 3
            },
            "version": 0
        })
        .to_string(),
    );

    // 11. mushaf-player-store
    kv.insert(
        KEY_MUSHAF_PLAYER_STORE.to_owned(),
        json!({
            "state": {
                "rewayatId": "rew-hafs",
                "reciterName": "Al-Husary",
                "rate": 1.0,
                "savedVerseRepeatCount": 3,
                "savedRangeRepeatCount": 5
            },
            "version": 1
        })
        .to_string(),
    );

    // 12. mushaf-settings (FIXED stale key #1! v22!)
    kv.insert(
        KEY_MUSHAF_SETTINGS.to_owned(),
        json!({
            "state": {
                "readingAidsByLanguage": {
                    "en": {
                        "showTranslation": true,
                        "showTransliteration": false,
                        "wbwShowTranslation": true,
                        "wbwShowTransliteration": false
                    }
                },
                "arabicFontFamily": "Uthmani",
                "uthmaniFont": "v2",
                "mushafRenderer": "dk_v2",
                "viewMode": "mushaf",
                "scrollDirection": "horizontal",
                "pageLayout": "single",
                "arabicFontSize": 28,
                "translationFontSize": 16,
                "transliterationFontSize": 14,
                "arabicTextWeight": "medium",
                "showTajweed": true,
                "showThemes": true,
                "showWBW": true,
                "showAllahNameHighlight": true,
                "allahNameHighlightColor": "gold",
                "showCommunityReflections": false,
                "selectedTranslationId": "saheeh",
                "lightThemeId": "parchment",
                "darkThemeId": "dark-default",
                "rewayah": "warsh",
                "showRewayahDiffs": true,
                "recitationHideText": false,
                "recentPages": [{"page": 293, "timestamp": 1_730_006_000_000i64}]
            },
            "version": 22
        })
        .to_string(),
    );

    // 13. play-count-storage
    kv.insert(
        KEY_PLAY_COUNT_STORAGE.to_owned(),
        json!({
            "state": {
                "playCounts": [{"surahId": 1, "count": 42, "lastPlayed": 1_730_007_000_000i64}]
            },
            "version": 0
        })
        .to_string(),
    );

    // 14. reciter-storage
    kv.insert(
        KEY_RECITER_STORAGE.to_owned(),
        json!({"state": {"defaultReciterId": "rec-default"}, "version": 1}).to_string(),
    );

    // 15. tafseer-store
    kv.insert(
        KEY_TAFSEER_STORE.to_owned(),
        json!({"state": {"selectedTafseerId": "169"}, "version": 3}).to_string(),
    );

    // 16. theme-storage
    kv.insert(
        KEY_THEME_STORAGE.to_owned(),
        json!({"state": {"themeMode": "dark", "primaryColor": "Emerald"}, "version": 0})
            .to_string(),
    );

    // 17. follow-along-store
    kv.insert(
        KEY_FOLLOW_ALONG_STORE.to_owned(),
        json!({"state": {"followAlongEnabled": false}, "version": 0}).to_string(),
    );

    // ── All 14 Raw / Legacy AsyncStorage Keys ──
    kv.insert(
        KEY_MUSHAF_SEARCH_HISTORY.to_owned(),
        // @ai-start
        json!([{"type": "surah", "label": "Al-Kahf", "surahId": 18, "timestamp": 1_760_000_000_000_i64}])
            .to_string(),
        // @ai-end
    );
    kv.insert(
        KEY_RECENT_SEARCHES.to_owned(),
        json!([
            "legacy-string-ignored",
            {"type": "verse", "verseKey": "2:255", "positions": [0], "timestamp": 1_730_008_000_000i64}
        ])
        .to_string(),
    );
    kv.insert(
        KEY_ADHKAR_SESSION_V1.to_owned(),
        json!({
            "listId": "morning-adhkar",
            "listTitle": "Morning Adhkar",
            "mode": "all",
            "loop": false,
            "dhikrId": "dhikr-1",
            "positionSec": 12.5,
            "durationSec": 45.0,
            "lastActiveAt": 1_730_009_000_000i64
        })
        .to_string(),
    );
    kv.insert(KEY_LAST_SEEN_CATALOG_VERSION.to_owned(), "42".to_owned());
    kv.insert(
        KEY_RECITER_MERGES_APPLIED.to_owned(),
        "37761060-bd83-4b46-8fec-e71627eb0531>b5312425-cc6b-4e53-b862-5b389c5dea94".to_owned(),
    );
    kv.insert(
        KEY_UPLOADS_LAST_ORPHAN_CHECK.to_owned(),
        "1730010000000".to_owned(),
    );
    kv.insert(KEY_HAS_RATED.to_owned(), "true".to_owned());
    kv.insert(KEY_LAST_SEEN_VERSION.to_owned(), "2.3.0".to_owned());
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS.to_owned(),
        json!(["legacy-only-rec"]).to_string(),
    );
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS.to_owned(),
        json!({"legacy-only-rec": 1_700_000_000_000i64}).to_string(),
    );
    kv.insert(
        KEY_LEGACY_LAST_TRACK.to_owned(),
        json!({"surahId": "2", "reciterId": "rec-a"}).to_string(),
    );
    kv.insert(KEY_LEGACY_LAST_POSITION.to_owned(), "91.25".to_owned());
    kv.insert(
        KEY_CACHE_RECITERS.to_owned(),
        json!({"version": "4", "data": []}).to_string(),
    );
    kv.insert(
        KEY_CACHE_RECITER_SERVERS.to_owned(),
        json!({"version": "4", "data": {}}).to_string(),
    );

    assert_eq!(ALL_PERSISTED_ZUSTAND_KEYS.len(), 17);
    assert_eq!(ALL_RAW_ASYNC_STORAGE_KEYS.len(), 14);
    assert_eq!(kv.len(), 31);
    kv
}

#[test]
fn all_31_keys_round_trip_identically_across_ios_and_android() {
    let fixture = build_full_31_key_fixture();
    let root = TempDirGuard::new("parity_31_keys");
    let ios_dir = root.path().join("RCTAsyncLocalStorage_V1");
    let android_db = root.path().join("RKStorage");

    write_ios_async_storage(&ios_dir, &fixture).expect("write ios 31 keys");
    write_android_rk_storage(&android_db, &fixture).expect("write android 31 keys");

    // Verify downloads-store exceeded 1024 chars and actually took the iOS MD5 overflow path
    assert!(
        ios_dir
            .join(ios_async_storage_overflow_filename(KEY_DOWNLOADS_STORE))
            .is_file()
    );

    let ios_parsed = read_and_parse_ios_async_storage(&ios_dir).expect("parse ios");
    let android_parsed = read_and_parse_android_rk_storage(&android_db).expect("parse android");

    // Byte-for-byte semantic parity between iOS RCTAsyncLocalStorage_V1 and Android RKStorage!
    assert_eq!(ios_parsed, android_parsed);

    let p = ios_parsed;
    assert!(p.malformed_keys.is_empty());
    assert!(p.unknown_keys.is_empty());
    assert_eq!(p.zustand_envelopes.len(), 17);
    assert_eq!(p.raw_keys.len(), 14);
    assert_eq!(
        p.skipped_cache_keys_present,
        vec![KEY_CACHE_RECITER_SERVERS, KEY_CACHE_RECITERS]
    );

    // Spot-check all 17 Zustand stores
    let settings = p.settings_storage.as_ref().expect("settings-storage");
    assert_eq!(settings.ask_every_time, Some(false));
    assert_eq!(settings.reciters_view_open_count, Some(7));

    let dl = p.downloads_store.as_ref().expect("downloads-store");
    assert_eq!(dl.downloads.len(), 16);
    assert_eq!(
        dl.downloads[0].file_name,
        "001_37761060-bd83-4b46-8fec-e71627eb0531_123.mp3"
    );
    assert_eq!(dl.downloads[0].file_size, 0);
    assert_eq!(dl.downloads[1].download_date_ms, 1_730_000_100_000);
    assert_eq!(dl.playlists.len(), 1);

    // Authoritative player-favorite-reciters-storage takes precedence over legacy favoriteReciters
    let eff_favs = p.effective_favorite_reciters();
    assert_eq!(eff_favs.len(), 2);
    assert_eq!(eff_favs[0].reciter_id, "rec-a");
    assert!(!eff_favs[0].from_legacy_fallback);
    assert_eq!(eff_favs[1].favorited_at_ms, Some(1_730_002_000_000));

    let loved = p.loved_tracks_store.as_ref().expect("loved-tracks");
    assert_eq!(loved.tracks.len(), 1);
    assert_eq!(loved.tracks[0].surah_id, 36);

    let rp = p.recently_played_store.as_ref().expect("recently-played");
    assert_eq!(rp.recent_tracks.len(), 1);
    assert_eq!(rp.recent_tracks[0].duration_ms(), 120_000);
    assert_eq!(rp.recent_tracks[0].elapsed_ms(), 60_000); // 0.5 * 120s == 60_000ms!
    assert_eq!(rp.dismissed_key.as_deref(), Some("rec-z:1"));

    assert!(
        p.player_store
            .as_ref()
            .expect("player-store")
            .playback
            .is_some()
    );

    let adhkar = p.adhkar_settings.as_ref().expect("adhkar-settings");
    assert_eq!(adhkar.version, Some(1));
    assert!(adhkar.reading_aids_by_language["en"]["showTranslation"]);
    assert_eq!(adhkar.arabic_font_size, Some(26.0));

    let ambient = p.ambient_store.as_ref().expect("ambient-store");
    assert_eq!(ambient.current_sound.as_deref(), Some("rain"));
    assert_eq!(ambient.volume, Some(0.35));

    assert_eq!(
        p.analytics_consent_store
            .as_ref()
            .expect("consent")
            .analytics_enabled,
        Some(false)
    );
    assert_eq!(
        p.dev_settings_store
            .as_ref()
            .expect("dev")
            .random_card_variant_index,
        Some(3)
    );

    let mp = p.mushaf_player_store.as_ref().expect("mushaf-player");
    assert_eq!(mp.saved_verse_repeat_count, Some(3));
    assert_eq!(mp.saved_range_repeat_count, Some(5));

    let ms = p.mushaf_settings.as_ref().expect("mushaf-settings");
    assert_eq!(ms.version, Some(22));
    assert_eq!(ms.rewayah.as_deref(), Some("warsh"));
    assert_eq!(ms.mushaf_renderer.as_deref(), Some("dk_v2"));
    assert_eq!(ms.recent_pages.len(), 1);
    assert_eq!(ms.recent_pages[0].page, 293);
    assert!(ms.reading_aids_by_language["en"]["wbwShowTranslation"]);

    assert_eq!(
        p.play_count_store.as_ref().expect("play-count").play_counts[0].count,
        42
    );
    assert_eq!(
        p.reciter_storage
            .as_ref()
            .expect("reciter")
            .default_reciter_id
            .as_deref(),
        Some("rec-default")
    );
    assert_eq!(
        p.tafseer_store
            .as_ref()
            .expect("tafseer")
            .selected_tafseer_id
            .as_deref(),
        Some("169")
    );
    assert_eq!(
        p.theme_storage
            .as_ref()
            .expect("theme")
            .theme_mode
            .as_deref(),
        Some("dark")
    );
    assert_eq!(
        p.follow_along_store
            .as_ref()
            .expect("follow-along")
            .follow_along_enabled,
        Some(false)
    );

    // Spot-check all 12 non-cache raw keys
    // @ai-start
    assert_eq!(
        p.mushaf_search_history,
        Some(vec![
            json!({"type": "surah", "label": "Al-Kahf", "surahId": 18, "timestamp": 1_760_000_000_000_i64})
        ])
    );
    // @ai-end
    // Legacy string entry in recentSearches was filtered out, keeping only object entry!
    assert_eq!(p.recent_searches.as_ref().expect("recentSearches").len(), 1);
    let adhkar_sess = p.adhkar_session_v1.as_ref().expect("adhkar-session-v1");
    assert_eq!(adhkar_sess.list_id, "morning-adhkar");
    assert_eq!(adhkar_sess.position_sec, 12.5);
    assert_eq!(p.last_seen_catalog_version, Some(42));
    assert!(p.reciter_merges_applied.is_some());
    assert_eq!(p.uploads_last_orphan_check_ms, Some(1_730_010_000_000));
    assert_eq!(p.has_rated, Some(true));
    assert_eq!(p.last_seen_version.as_deref(), Some("2.3.0"));
    assert_eq!(p.legacy_last_position_sec, Some(91.25));
    assert!(p.legacy_last_track.is_some());
}

#[test]
fn legacy_schema_migrations_fallback_favorites_and_fault_isolation() {
    let mut kv = BTreeMap::new();

    // Legacy pre-Zustand favoriteReciters + favoriteRecitersTimestamps (no authoritative store)
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS.to_owned(),
        json!(["rec-old-1", "rec-old-2"]).to_string(),
    );
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS.to_owned(),
        json!({"rec-old-1": 1_700_000_000i64}).to_string(),
    );

    // Legacy mushaf-settings v8 (top-level reading aids + viewMode: 'reading' -> 'list')
    kv.insert(
        KEY_MUSHAF_SETTINGS.to_owned(),
        json!({
            "state": {
                "showTranslation": true,
                "wbwShowTransliteration": true,
                "viewMode": "reading",
                "rewayah": "qaloon"
            },
            "version": 8
        })
        .to_string(),
    );

    // Legacy adhkar-settings v0 (top-level showTranslation/showTransliteration)
    kv.insert(
        KEY_ADHKAR_SETTINGS.to_owned(),
        json!({
            "state": {
                "showTranslation": false,
                "showTransliteration": true
            },
            "version": 0
        })
        .to_string(),
    );

    // Legacy mushaf-player-store v0 (verseRepeatCount / rangeRepeatCount)
    kv.insert(
        KEY_MUSHAF_PLAYER_STORE.to_owned(),
        json!({
            "state": {
                "verseRepeatCount": 7,
                "rangeRepeatCount": 2
            },
            "version": 0
        })
        .to_string(),
    );

    // Legacy reciter-storage v0 (full defaultReciter object)
    kv.insert(
        KEY_RECITER_STORAGE.to_owned(),
        json!({
            "state": {"defaultReciter": {"id": "legacy-rec-id", "name": "Legacy"}},
            "version": 0
        })
        .to_string(),
    );

    // Legacy tafseer-store v2 (selectedTafseerId: null -> backfills "169")
    kv.insert(
        KEY_TAFSEER_STORE.to_owned(),
        json!({"state": {"selectedTafseerId": null}, "version": 2}).to_string(),
    );

    // Deliberately malformed Zustand JSON & raw key to verify fault isolation
    kv.insert(KEY_AMBIENT_STORE.to_owned(), "{corrupt!".to_owned());
    kv.insert(KEY_HAS_RATED.to_owned(), "maybe".to_owned());
    kv.insert("custom-unrecognized-key".to_owned(), "keep-me".to_owned());

    let parsed = parse_async_storage_map(&kv);

    let favs = parsed.effective_favorite_reciters();
    assert_eq!(favs.len(), 2);
    assert!(favs[0].from_legacy_fallback);
    assert_eq!(favs[0].reciter_id, "rec-old-1");
    assert_eq!(favs[0].favorited_at_ms, Some(1_700_000_000_000));
    assert_eq!(favs[1].favorited_at_ms, None);

    let ms = parsed.mushaf_settings.as_ref().expect("legacy mushaf");
    assert_eq!(ms.view_mode.as_deref(), Some("list"));
    assert!(ms.reading_aids_by_language["en"]["showTranslation"]);
    assert!(ms.reading_aids_by_language["en"]["wbwShowTransliteration"]);

    let adhkar = parsed.adhkar_settings.as_ref().expect("legacy adhkar");
    assert!(!adhkar.reading_aids_by_language["en"]["showTranslation"]);
    assert!(adhkar.reading_aids_by_language["en"]["showTransliteration"]);

    let mp = parsed.mushaf_player_store.as_ref().expect("legacy mp");
    assert_eq!(mp.saved_verse_repeat_count, Some(7));
    assert_eq!(mp.saved_range_repeat_count, Some(2));

    assert_eq!(
        parsed
            .reciter_storage
            .as_ref()
            .expect("legacy reciter")
            .default_reciter_id
            .as_deref(),
        Some("legacy-rec-id")
    );
    assert_eq!(
        parsed
            .tafseer_store
            .as_ref()
            .expect("legacy tafseer")
            .selected_tafseer_id
            .as_deref(),
        Some(DEFAULT_BUNDLED_TAFSEER_ID)
    );

    // Fault isolation verified
    assert!(parsed.malformed_keys.contains_key(KEY_AMBIENT_STORE));
    assert!(parsed.malformed_keys.contains_key(KEY_HAS_RATED));
    assert_eq!(
        parsed
            .unknown_keys
            .get("custom-unrecognized-key")
            .map(String::as_str),
        Some("keep-me")
    );

    // tafseer-store v3 with explicit null must NOT backfill "169"
    let mut kv_v3 = BTreeMap::new();
    kv_v3.insert(
        KEY_TAFSEER_STORE.to_owned(),
        json!({"state": {"selectedTafseerId": null}, "version": 3}).to_string(),
    );
    let parsed_v3 = parse_async_storage_map(&kv_v3);
    assert_eq!(
        parsed_v3
            .tafseer_store
            .as_ref()
            .expect("v3 tafseer")
            .selected_tafseer_id,
        None
    );

    // Helper edge cases
    assert_eq!(
        extract_download_filename("file:///var/mobile/Documents/001_a_b.mp3"),
        "001_a_b.mp3"
    );
    assert_eq!(
        extract_download_filename("C:\\Users\\x\\002_a.mp3"),
        "002_a.mp3"
    );
    assert_eq!(extract_download_filename("003_a.mp3"), "003_a.mp3");

    let frac_track = LegacyRecentlyPlayedTrack {
        progress: 1.0,
        duration_sec: 300.0,
        ..Default::default()
    };
    assert_eq!(frac_track.elapsed_ms(), 300_000);

    let legacy_sec_track = LegacyRecentlyPlayedTrack {
        progress: 45.0,
        duration_sec: 300.0,
        ..Default::default()
    };
    assert_eq!(legacy_sec_track.elapsed_ms(), 45_000);

    let bare_env = parse_zustand_envelope(r#"{"themeMode":"light"}"#).expect("bare obj");
    assert!(!bare_env.was_wrapped);
    assert_eq!(bare_env.version, None);
    assert!(parse_zustand_envelope("[]").is_err());
    assert!(parse_zustand_envelope(r#"{"state":"not-an-obj"}"#).is_err());
}

#[test]
fn mmkv_v4_domain_extractors_validate_bounds_and_malformed_json() {
    let mut sess_builder = MmkvV4Builder::new();
    sess_builder
        .put_bool("lastScreenWasMushaf", false)
        .put_f64("lastReadPage", 605.0) // out of 1..=604
        .put_f64("lastReadSurahId", 0.0) // out of 1..=114
        .put_f64("lastReadSurahPage", f64::NAN) // non-finite
        .put_f64("lastOpeningPage", 12.5); // fractional
    let (d, c) = sess_builder.build();
    let store = parse_mmkv_bytes(MMKV_STORE_MUSHAF_SESSION, &d, Some(&c)).expect("parse");
    let sess = mmkv_v4::extract_mushaf_session(&store);
    assert_eq!(sess.last_screen_was_mushaf, Some(false));
    assert_eq!(sess.last_read_page, None);
    assert_eq!(sess.last_read_surah_id, None);
    assert_eq!(sess.last_read_surah_page, None);
    assert_eq!(sess.last_opening_page, None);

    // get_json error cases: non-string binary and malformed JSON string
    assert!(matches!(
        store.get_json("lastReadPage"),
        Err(BayaanError::SerializationError { .. })
    ));

    let mut agg_builder = MmkvV4Builder::new();
    agg_builder
        .put_f64("analytics:goal", 15.0) // f64 fallback works
        .put_string("analytics:khatmah:current", "not-valid-json");
    let (ad, ac) = agg_builder.build();
    let agg_store =
        parse_mmkv_bytes(MMKV_STORE_ANALYTICS_AGGREGATION, &ad, Some(&ac)).expect("parse");
    assert!(matches!(
        agg_store.get_json("analytics:khatmah:current"),
        Err(BayaanError::SerializationError { .. })
    ));
    let agg = mmkv_v4::extract_analytics_aggregation(&agg_store);
    assert_eq!(agg.daily_goal_minutes, Some(15.0));
    assert!(agg.khatmah_current.is_none());
    assert_eq!(agg.skipped_invalid_keys, vec!["analytics:khatmah:current"]);
}
