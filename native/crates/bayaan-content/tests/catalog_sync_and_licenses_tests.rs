//! Dedicated F-CT-01 (`catalog_sync` + killswitch + `RECITER_MERGES`) & F-TL-06
//! (`licenses/NPL-1.2.txt` + `licenses/quran-asr-small-MIT.txt`) verification tests.

use std::path::PathBuf;

use bayaan_content::{
    CATALOG_API_PAGE_SIZE, CATALOG_FIRST_LOAD_TIMEOUT_MS, CATALOG_FOREGROUND_REFRESH_MS,
    CATALOG_FOREGROUND_RETRY_MS, CATALOG_POLL_FOREGROUND_DEBOUNCE_MS, CATALOG_POLL_TIMEOUT_MS,
    CATALOG_REFRESH_TIMEOUT_MS, KILLSWITCH_TIMEOUT_MS, RECITER_MERGES, ReciterCatalog,
    build_reciters_api_page_url, canonical_reciter_id, canonical_reciter_slug,
    catalog_api_sync_plan, catalog_has_newer_version, catalog_numeric_version_is_newer,
    catalog_poll_plan, parse_backend_killswitch_http_response, parse_backend_killswitch_json,
    parse_catalog_version_poll_decision, parse_catalog_version_response_json,
    parse_reciters_api_next_page, sha256_hex_file,
};

fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../..")
        .canonicalize()
        .expect("workspace root")
}

#[test]
fn catalog_poll_killswitch_and_reciter_merges() {
    // 1. Remote killswitch (`services/dataService.ts:31-50`)
    let disabled = parse_backend_killswitch_json(r#"{"useBackendApi": false}"#);
    assert!(!disabled.use_backend_api);
    assert!(disabled.fallback_to_bundled);

    let enabled = parse_backend_killswitch_json(r#"{"useBackendApi": true}"#);
    assert!(enabled.use_backend_api);
    assert!(!enabled.fallback_to_bundled);

    // Fail-open cases: missing key, null, string "false", malformed JSON, non-2xx HTTP status
    for raw in [
        r#"{}"#,
        r#"{"useBackendApi": null}"#,
        r#"{"useBackendApi": "false"}"#,
        "not json at all",
        "",
    ] {
        let decision = parse_backend_killswitch_json(raw);
        assert!(decision.use_backend_api, "expected fail-open for {raw:?}");
        assert!(!decision.fallback_to_bundled);
    }

    let http_err = parse_backend_killswitch_http_response(503, r#"{"useBackendApi": false}"#);
    assert!(http_err.use_backend_api);
    assert!(!http_err.fallback_to_bundled);

    let http_ok = parse_backend_killswitch_http_response(200, r#"{"useBackendApi": false}"#);
    assert!(!http_ok.use_backend_api);
    assert!(http_ok.fallback_to_bundled);

    // 2. Catalog version polling (`services/catalogVersionPoll.ts`)
    let unconfigured = catalog_poll_plan(None, None, 1_000_000);
    assert!(!unconfigured.should_poll);
    assert_eq!(unconfigured.endpoint_url, None);
    assert_eq!(unconfigured.timeout_ms, CATALOG_POLL_TIMEOUT_MS);

    let unresolved = catalog_poll_plan(Some("$(BAYAAN_CATALOG_VERSION_ENDPOINT)"), None, 1_000_000);
    assert!(!unresolved.should_poll);
    assert_eq!(unresolved.endpoint_url, None);

    let cold_start = catalog_poll_plan(
        Some("  https://cdn.thebayaan.com/catalog/version.json  "),
        None,
        1_000_000,
    );
    assert!(cold_start.should_poll);
    assert_eq!(
        cold_start.endpoint_url.as_deref(),
        Some("https://cdn.thebayaan.com/catalog/version.json")
    );

    let within_debounce = catalog_poll_plan(
        Some("https://cdn.thebayaan.com/catalog/version.json"),
        Some(1_000_000),
        1_000_000 + CATALOG_POLL_FOREGROUND_DEBOUNCE_MS,
    );
    assert!(!within_debounce.should_poll);

    let after_debounce = catalog_poll_plan(
        Some("https://cdn.thebayaan.com/catalog/version.json"),
        Some(1_000_000),
        1_000_000 + CATALOG_POLL_FOREGROUND_DEBOUNCE_MS + 1,
    );
    assert!(after_debounce.should_poll);

    let payload = parse_catalog_version_response_json(
        r#"{"version": 12, "updated_at": "2026-12-12T00:00:00Z", "url": "https://cdn.thebayaan.com/catalog/v12.json"}"#,
    )
    .expect("valid payload");
    assert_eq!(payload.version, "12");
    assert_eq!(
        payload.url.as_deref(),
        Some("https://cdn.thebayaan.com/catalog/v12.json")
    );
    assert!(parse_catalog_version_response_json(r#"{"version": "invalid"}"#).is_none());

    let upgrade = parse_catalog_version_poll_decision(
        Some("11"),
        200,
        r#"{"version": 12, "url": "https://cdn.thebayaan.com/catalog/v12.json"}"#,
    );
    assert!(upgrade.should_refetch);
    assert_eq!(upgrade.remote_version.as_deref(), Some("12"));
    assert_eq!(
        upgrade.versioned_url.as_deref(),
        Some("https://cdn.thebayaan.com/catalog/v12.json")
    );

    let same = parse_catalog_version_poll_decision(Some("12"), 200, r#"{"version": 12}"#);
    assert!(!same.should_refetch);

    let downgrade = parse_catalog_version_poll_decision(Some("12"), 200, r#"{"version": 10}"#);
    assert!(!downgrade.should_refetch);

    let bad_stored = parse_catalog_version_poll_decision(Some("NaN"), 200, r#"{"version": 1}"#);
    assert!(bad_stored.should_refetch);

    let err_status = parse_catalog_version_poll_decision(None, 500, r#"{"version": 99}"#);
    assert!(!err_status.should_refetch);

    assert!(catalog_numeric_version_is_newer(None, 1.0));
    assert!(!catalog_numeric_version_is_newer(None, 0.0));
    assert!(catalog_has_newer_version(Some("4"), "5"));
    assert!(!catalog_has_newer_version(Some("5"), "4"));
    assert!(catalog_has_newer_version(Some("v1"), "v2"));
    assert!(!catalog_has_newer_version(Some("v2"), "v2"));

    // 3. API sync plan + pagination
    let no_key = catalog_api_sync_plan(
        Some("https://api.thebayaan.com"),
        Some(""),
        None,
        None,
        false,
        10_000,
    );
    assert!(!no_key.can_fetch_from_api);
    assert!(!no_key.should_refresh_now);
    assert_eq!(no_key.first_page_url, None);

    let configured = catalog_api_sync_plan(
        Some("https://api.thebayaan.com/"),
        Some("secret-token"),
        Some("https://cdn.thebayaan.com/killswitch.json"),
        None,
        false,
        10_000,
    );
    assert!(configured.can_fetch_from_api);
    assert!(configured.should_refresh_now);
    assert_eq!(configured.killswitch_timeout_ms, KILLSWITCH_TIMEOUT_MS);
    assert_eq!(
        configured.first_load_timeout_ms,
        CATALOG_FIRST_LOAD_TIMEOUT_MS
    );
    assert_eq!(configured.refresh_timeout_ms, CATALOG_REFRESH_TIMEOUT_MS);
    assert_eq!(configured.page_size, CATALOG_API_PAGE_SIZE);
    assert_eq!(
        configured.first_page_url.as_deref(),
        Some("https://api.thebayaan.com/v1/reciters?page=1&limit=200")
    );
    assert_eq!(
        build_reciters_api_page_url("https://api.thebayaan.com/", 2, 200).as_deref(),
        Some("https://api.thebayaan.com/v1/reciters?page=2&limit=200")
    );
    assert_eq!(
        parse_reciters_api_next_page(r#"{"data":[],"meta":{"total_pages":3}}"#, 1),
        Some(2)
    );
    assert_eq!(
        parse_reciters_api_next_page(r#"{"data":[],"meta":{"total_pages":3}}"#, 3),
        None
    );

    // Foreground healthy vs disrupted retry cadence
    let healthy_skip = catalog_api_sync_plan(
        Some("https://api.thebayaan.com"),
        Some("key"),
        None,
        Some(10_000),
        false,
        10_000 + CATALOG_FOREGROUND_REFRESH_MS - 1,
    );
    assert!(!healthy_skip.should_refresh_now);

    let disrupted_retry = catalog_api_sync_plan(
        Some("https://api.thebayaan.com"),
        Some("key"),
        None,
        Some(10_000),
        true,
        10_000 + CATALOG_FOREGROUND_RETRY_MS,
    );
    assert!(disrupted_retry.should_refresh_now);

    // 4. RECITER_MERGES (`yaser-salamah` -> `yasser-salamah`)
    assert_eq!(RECITER_MERGES.len(), 1);
    assert_eq!(
        canonical_reciter_id("37761060-bd83-4b46-8fec-e71627eb0531"),
        "b5312425-cc6b-4e53-b862-5b389c5dea94"
    );
    assert_eq!(canonical_reciter_slug("yaser-salamah"), "yasser-salamah");

    let duplicate_json = r#"[
      {
        "id": "37761060-bd83-4b46-8fec-e71627eb0531",
        "name": "Yaser Salamah",
        "slug": "yaser-salamah",
        "rewayat": [{"id": "rw-old", "name": "Hafs", "style": "Murattal", "server": "https://cdn.thebayaan.com/old", "surah_list": [1, 2]}]
      },
      {
        "id": "b5312425-cc6b-4e53-b862-5b389c5dea94",
        "name": "Yasser Salamah",
        "slug": "yasser-salamah",
        "rewayat": [{"id": "rw-new", "name": "Hafs", "style": "Murattal", "server": "https://cdn.thebayaan.com/new", "surah_list": [1, 2, 3]}]
      }
    ]"#;
    let folded = ReciterCatalog::from_json_str(duplicate_json, None).expect("parse & fold");
    assert_eq!(folded.len(), 1);
    let kept = folded
        .get("37761060-bd83-4b46-8fec-e71627eb0531")
        .expect("canonical lookup");
    assert_eq!(kept.id, "b5312425-cc6b-4e53-b862-5b389c5dea94");
    assert_eq!(kept.slug, "yasser-salamah");
    assert_eq!(kept.rewayat.len(), 2);
}

#[test]
fn licenses_npl_1_2_and_quran_asr_small_mit_sha256_parity() {
    let root = repo_root();
    let expected = [
        (
            "NPL-1.2.txt",
            7_041u64,
            "77526bdbfac94132e5114c3a34492c33f915e4b7f310f00b9995500d3610cab5",
        ),
        (
            "quran-asr-small-MIT.txt",
            1_062u64,
            "3a9d79091d3c680c22dfa9af3dc8dfa12e62f6f9eb94bad36361393453a5583c",
        ),
        (
            "NoorBayan-Quranic-MIT.txt",
            1_066u64,
            "67fecc5f5049dedccb8b2a27b5d589eae359e795fbe88b70d438a90bb1e33f9c",
        ),
        (
            "quranic-arabic-corpus-notice.txt",
            929u64,
            "1e9ee924029eb8b76e81b7584310b894d847f7caa9c8e27b282a41ba43675c03",
        ),
        (
            "GPL-3.0.txt",
            35_149u64,
            "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986",
        ),
    ];

    let repo_licenses = root.join("licenses");
    for (name, expected_len, expected_sha) in expected {
        let p = repo_licenses.join(name);
        assert!(p.is_file(), "missing repo license file: {}", p.display());
        let (actual_len, actual_sha) = sha256_hex_file(&p).expect("sha256");
        assert_eq!(actual_len, expected_len, "byte size mismatch for {name}");
        assert_eq!(actual_sha, expected_sha, "SHA-256 mismatch for {name}");
    }

    // When iOS bayaan_data is staged, verify bundled licenses match 1:1 too.
    let staged_licenses = root.join("ios/BayaanApp/Resources/bayaan_data/licenses");
    if staged_licenses.is_dir() {
        for (name, expected_len, expected_sha) in expected {
            let p = staged_licenses.join(name);
            assert!(
                p.is_file(),
                "missing staged bundle license: {}",
                p.display()
            );
            let (actual_len, actual_sha) = sha256_hex_file(&p).expect("staged sha256");
            assert_eq!(
                actual_len, expected_len,
                "staged byte size mismatch for {name}"
            );
            assert_eq!(
                actual_sha, expected_sha,
                "staged SHA-256 mismatch for {name}"
            );
        }
    }
}
