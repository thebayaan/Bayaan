// @ai-generated
//! The MMKV file format.

use super::*;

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
