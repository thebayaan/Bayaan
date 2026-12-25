// @ai-generated
//! AsyncStorage on both platforms.

use super::*;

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
