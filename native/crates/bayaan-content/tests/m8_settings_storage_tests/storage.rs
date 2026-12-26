// @ai-generated
//! What the storage page counts and cleans.

use super::*;

// ── 1. IR-AND-002: Android `bayaan_data/` Exclusion, Protected Caches & `.part` Orphan Sweep ──

#[test]
fn ir_and_002_bayaan_data_and_bundled_assets_dir_contribute_zero_bytes_to_other_bytes() {
    let root = make_temp_dir("ir_and_002_breakdown");
    let docs = root.join("files");
    let caches = root.join("cache");

    // Simulated Android extracted APK read-only assets under <filesDir>/bayaan_data/
    write_bytes(
        &docs.join(ANDROID_BUNDLED_ASSETS_SUBDIR).join("quran.db"),
        &[7u8; 65_536],
    );
    write_bytes(
        &docs
            .join(ANDROID_BUNDLED_ASSETS_SUBDIR)
            .join("mushaf/hafs.db"),
        &[8u8; 32_768],
    );
    // Custom bundled_assets_dir (both top-level and nested)
    let custom_assets = docs.join("custom_apk_assets");
    write_bytes(&custom_assets.join("pack.bin"), &[9u8; 16_384]);

    // Real user data that MUST be counted accurately
    write_bytes(&docs.join("qcf-fonts/p1-v4.ttf"), &[1u8; 2_000]);
    write_bytes(&docs.join("recitation/v1/model.onnx"), &[2u8; 3_000]);
    write_bytes(&docs.join("user-recitations/rec1.m4a"), &[3u8; 1_500]);
    write_bytes(&docs.join("001_mishary_hafs.mp3"), &[4u8; 4_000]);
    write_bytes(&docs.join("user.db"), &[5u8; 1_200]);
    write_bytes(&docs.join("notes_export.txt"), &[6u8; 250]);

    // Protected iOS + Android cache dirs MUST NOT be counted as clearable cache bytes
    for protected in PROTECTED_CACHE_ENTRIES {
        write_bytes(&caches.join(protected).join("keep.dat"), &[0xAAu8; 5_000]);
    }
    // Clearable cache entry MUST be counted
    write_bytes(&caches.join("image-cache/thumb.png"), &[0xBBu8; 777]);

    // Case A: bundled_assets_dir = None -> `<filesDir>/bayaan_data/` STILL contributes 0 bytes!
    let breakdown_default = compute_storage_breakdown(&StorageBreakdownPaths {
        documents_dir: &docs,
        caches_dir: Some(&caches),
        sqlite_dir: None,
        bundled_assets_dir: None,
    });
    assert_eq!(breakdown_default.qcf_fonts_bytes, 2_000);
    assert_eq!(breakdown_default.qcf_fonts_count, 1);
    assert_eq!(breakdown_default.tilawa_models_bytes, 3_000);
    assert_eq!(breakdown_default.uploads_bytes, 1_500);
    assert_eq!(breakdown_default.uploads_count, 1);
    assert_eq!(breakdown_default.surah_audio_bytes, 4_000);
    assert_eq!(breakdown_default.surah_audio_count, 1);
    assert_eq!(breakdown_default.databases_bytes, 1_200);
    assert_eq!(breakdown_default.caches_bytes, 777);
    // `custom_apk_assets` IS counted when not passed as bundled_assets_dir, while `bayaan_data/` is NOT!
    assert_eq!(breakdown_default.other_bytes, 250 + 16_384);

    // Case B: explicit bundled_assets_dir = Some(&custom_assets) -> BOTH `bayaan_data/` AND `custom_apk_assets/` = 0 bytes!
    let breakdown_explicit = compute_storage_breakdown(&StorageBreakdownPaths {
        documents_dir: &docs,
        caches_dir: Some(&caches),
        sqlite_dir: None,
        bundled_assets_dir: Some(&custom_assets),
    });
    assert_eq!(
        breakdown_explicit.other_bytes, 250,
        "neither bayaan_data/ nor explicit bundled_assets_dir may leak into other_bytes"
    );
    assert_eq!(
        breakdown_explicit.total_bytes,
        2_000 + 3_000 + 1_500 + 4_000 + 1_200 + 777 + 250
    );

    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn ir_and_002_protected_cache_entries_include_all_ios_and_android_directories() {
    assert_eq!(PROTECTED_CACHE_ENTRIES.len(), 6);
    for required in [
        "com.apple.nsurlsessiond",
        "io.sentry",
        "sentry",
        "bayaan-car",
        "code_cache",
        "androidx.work",
    ] {
        assert!(
            PROTECTED_CACHE_ENTRIES.contains(&required),
            "PROTECTED_CACHE_ENTRIES missing required entry '{required}'"
        );
        assert!(
            is_protected_cache_entry(required),
            "is_protected_cache_entry('{required}') must be true"
        );
    }
    assert!(!is_protected_cache_entry("image-cache"));
    assert!(!is_protected_cache_entry("downloads"));

    let root = make_temp_dir("ir_and_002_cache");
    let caches = root.join("cache");
    for protected in PROTECTED_CACHE_ENTRIES {
        write_bytes(&caches.join(protected).join("live.bin"), &[1u8; 1_024]);
    }
    write_bytes(&caches.join("bayaan_data/extracted.bin"), &[2u8; 2_048]);
    write_bytes(&caches.join("http-cache/a.dat"), &[3u8; 600]);
    write_bytes(&caches.join("temp.tmp"), &[4u8; 400]);

    // All 6 protected dirs + bayaan_data excluded from cache measurement and clear plan
    assert_eq!(compute_cache_storage_bytes(&caches), 1_000);
    let plan = plan_clear_cache_directory(&caches);
    assert_eq!(plan.len(), 2);
    for entry in &plan {
        for protected in PROTECTED_CACHE_ENTRIES {
            assert!(
                !entry.contains(protected),
                "protected dir '{protected}' leaked into clear plan: {entry}"
            );
        }
        assert!(!entry.contains("bayaan_data"));
    }

    let custom_bundled = caches.join("apk-bundled");
    write_bytes(&custom_bundled.join("asset.db"), &[5u8; 512]);
    let plan_with_excl = plan_clear_cache_directory_with_exclusions(&caches, Some(&custom_bundled));
    assert!(!plan_with_excl.iter().any(|p| p.contains("apk-bundled")));

    let report = clear_cache_directory_resilient(&caches, Some(&custom_bundled));
    assert!(report.errors.is_empty());
    assert_eq!(report.deleted_entries, 2);
    assert_eq!(report.reclaimed_bytes, 1_000);
    // Explicit bundled_assets_dir survived resilient clear; clearing again with exclusion reclaims 0.
    assert!(custom_bundled.join("asset.db").is_file());
    assert_eq!(
        clear_cache_directory_resilient(&caches, Some(&custom_bundled)).reclaimed_bytes,
        0
    );

    // Without explicit bundled_assets_dir, `apk-bundled` (512 bytes) is reclaimed while `bayaan_data`
    // and all 6 PROTECTED_CACHE_ENTRIES survive untouched.
    assert_eq!(clear_cache_directory_safe(&caches).unwrap_or(0), 512);
    assert_eq!(clear_cache_directory_safe(&caches).unwrap_or(99), 0);

    for protected in PROTECTED_CACHE_ENTRIES {
        assert!(
            caches.join(protected).join("live.bin").is_file(),
            "protected cache entry '{protected}' must survive Clear Cache"
        );
    }
    assert!(caches.join("bayaan_data/extracted.bin").is_file());

    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn ir_and_002_orphan_sweep_cleans_android_part_staging_without_touching_bayaan_data_or_protected_dirs()
 {
    let root = make_temp_dir("ir_and_002_sweep");
    let docs = root.join("files");
    let caches = root.join("cache");
    let custom_bundled = docs.join("extracted_apk_assets");

    let coord = DownloadCoordinator::new();

    // Register an active QCF download whose `.part` file MUST NOT be swept
    let qcf_plan = match plan_qcf_font_download(&docs, 7) {
        Ok(p) => p,
        Err(err) => panic!("plan_qcf_font_download failed: {err}"),
    };
    let active_part_path = qcf_plan.specs[0].part_path.clone();
    if let Err(err) = coord.enqueue(qcf_plan.specs[0].clone(), 1_000) {
        panic!("enqueue failed: {err}");
    }
    write_bytes(Path::new(&active_part_path), b"in-flight-font");

    // Stale `.part` files that MUST be swept:
    let stale_docs_part = docs.join("018_mishary_hafs.mp3.part");
    let stale_docs_dl_part = docs.join("downloads/translations/en.asad.json.part");
    let stale_cache_dl_part = caches
        .join(CACHES_DOWNLOADS_SUBDIR)
        .join("036_husary.mp3.part");
    let stale_cache_nested_part = caches
        .join(CACHES_DOWNLOADS_SUBDIR)
        .join("tafaseer/16/001.json.download");
    let cfnet_orphan = caches
        .join(IOS_URLSESSION_DOWNLOADS_SUBDIR)
        .join("com.bayaan.app/CFNetworkDownload_999.tmp");
    let legacy_qcf = docs.join("qcf-fonts/QCF2005.ttf");

    write_bytes(&stale_docs_part, b"stale-mp3");
    write_bytes(&stale_docs_dl_part, b"stale-tr");
    write_bytes(&stale_cache_dl_part, b"stale-android-cache-part");
    write_bytes(&stale_cache_nested_part, b"stale-android-nested-dl");
    write_bytes(&cfnet_orphan, b"stale-cfnet");
    write_bytes(&legacy_qcf, b"legacy-qcf2");

    // Files inside `<filesDir>/bayaan_data/`, explicit `bundled_assets_dir`, and protected cache dirs
    // that MUST NEVER be touched even if they end in `.part` or `.download`!
    let bayaan_data_part = docs.join(ANDROID_BUNDLED_ASSETS_SUBDIR).join("keep.part");
    let custom_bundled_part = custom_bundled.join("keep_custom.part");
    let sentry_part = caches.join("sentry/envelope.part");
    let code_cache_part = caches.join("code_cache/dex.part");
    let work_part = caches.join("androidx.work/job.part");
    let car_part = caches.join("bayaan-car/artwork/cover.part");
    let ios_sentry_part = caches.join("io.sentry/report.part");

    for protected_file in [
        &bayaan_data_part,
        &custom_bundled_part,
        &sentry_part,
        &code_cache_part,
        &work_part,
        &car_part,
        &ios_sentry_part,
    ] {
        write_bytes(protected_file, b"must-never-be-swept");
    }

    let sweep = match coord.plan_orphan_sweep_with_bundled_assets(
        &docs,
        Some(&caches),
        Some(&custom_bundled),
    ) {
        Ok(plan) => plan,
        Err(err) => panic!("plan_orphan_sweep_with_bundled_assets failed: {err}"),
    };

    // Every expected stale path is scheduled for deletion
    for expected_stale in [
        &stale_docs_part,
        &stale_docs_dl_part,
        &stale_cache_dl_part,
        &stale_cache_nested_part,
        &cfnet_orphan,
        &legacy_qcf,
    ] {
        let s = expected_stale.to_string_lossy().into_owned();
        assert!(
            sweep.paths_to_delete.contains(&s),
            "expected stale path '{s}' to be swept; got {:?}",
            sweep.paths_to_delete
        );
    }

    // Active `.part` and ALL protected/bundled files are strictly absent from paths_to_delete
    assert!(!sweep.paths_to_delete.contains(&active_part_path));
    for untouchable in [
        &bayaan_data_part,
        &custom_bundled_part,
        &sentry_part,
        &code_cache_part,
        &work_part,
        &car_part,
        &ios_sentry_part,
    ] {
        let s = untouchable.to_string_lossy().into_owned();
        assert!(
            !sweep.paths_to_delete.contains(&s),
            "protected/bundled path '{s}' MUST NEVER appear in orphan sweep!"
        );
    }

    // Protected cache list includes all 6 iOS + Android directories
    assert_eq!(sweep.protected_cache_entries.len(), 6);
    for req in [
        "com.apple.nsurlsessiond",
        "io.sentry",
        "sentry",
        "bayaan-car",
        "code_cache",
        "androidx.work",
    ] {
        assert!(sweep.protected_cache_entries.iter().any(|e| e == req));
    }

    let _ = std::fs::remove_dir_all(&root);
}

// ── 2. Storage 5 Categories, 5-Segment Bar Math & Byte Formatting (`storage.tsx`) ──

#[test]
fn storage_5_categories_bar_math_and_byte_formatting_match_contract() {
    assert_eq!(STORAGE_CATEGORIES.len(), 5);
    assert_eq!(STORAGE_CATEGORIES[0].id, StorageCategoryId::OtherApps);
    assert_eq!(STORAGE_CATEGORIES[0].color_hex, STORAGE_COLOR_OTHER_APPS);
    assert_eq!(STORAGE_CATEGORIES[1].id, StorageCategoryId::Downloads);
    assert_eq!(STORAGE_CATEGORIES[1].color_hex, STORAGE_COLOR_DOWNLOADS);
    assert_eq!(STORAGE_CATEGORIES[2].id, StorageCategoryId::Uploads);
    assert_eq!(STORAGE_CATEGORIES[2].color_hex, STORAGE_COLOR_UPLOADS);
    assert_eq!(STORAGE_CATEGORIES[3].id, StorageCategoryId::Cache);
    assert_eq!(STORAGE_CATEGORIES[3].color_hex, STORAGE_COLOR_CACHE);
    assert_eq!(STORAGE_CATEGORIES[4].id, StorageCategoryId::Free);
    assert_eq!(STORAGE_CATEGORIES[4].color_hex, STORAGE_COLOR_FREE);

    assert_eq!(
        CLEAR_PLAYER_CACHE_STORAGE_KEYS,
        [
            "player-store",
            "player-recently-played-storage",
            "@bayaan/last_track",
            "@bayaan/last_position",
            "bayaan.mainPlayerSession.v1",
        ]
    );

    // Exact other_apps calculation: max(0, (total - free) - downloads - uploads - cache)
    let breakdown = StorageUsageBreakdown::from_device_and_app_totals(
        100_000_000_000,
        30_000_000_000,
        500_000,
        250_000,
        100_000,
    );
    assert_eq!(
        breakdown.other_apps_bytes,
        70_000_000_000 - 500_000 - 250_000 - 100_000
    );

    // All 3 small app segments widen to 2% each, borrowing from other_apps (70% -> 64%)
    let bar = compute_storage_bar_segments(&breakdown);
    assert!((bar.downloads_pct - 2.0).abs() < 1e-6);
    assert!((bar.uploads_pct - 2.0).abs() < 1e-6);
    assert!((bar.cache_pct - 2.0).abs() < 1e-6);
    assert!((bar.free_pct - 30.0).abs() < 1e-6);
    assert!((bar.other_apps_pct - 64.0).abs() < 1e-6);

    // Overflow (>100%) proportional scaling when device is nearly empty + 3 tiny app slivers
    let nearly_empty = StorageUsageBreakdown::from_device_and_app_totals(
        100_000_000_000,
        99_000_000_000,
        10_000,
        10_000,
        10_000,
    );
    let scaled = compute_storage_bar_segments(&nearly_empty);
    let total_pct = scaled.other_apps_pct
        + scaled.downloads_pct
        + scaled.uploads_pct
        + scaled.cache_pct
        + scaled.free_pct;
    assert!((total_pct - 100.0).abs() < 1e-6);
    assert_eq!(scaled.other_apps_pct, 0.0);

    // Base-1024 formatting with decimal separator parity (`storageService.ts:147-157`)
    let zero = format_storage_bytes(0, ".");
    assert_eq!(zero.value, "0");
    assert_eq!(zero.unit, StorageByteUnit::Bytes);
    assert_eq!(zero.unit_i18n_key, "content:units.bytes");

    let mb_en = format_storage_bytes(1_572_864, "."); // 1.5 MB
    assert_eq!(mb_en.value, "1.5");
    assert_eq!(mb_en.unit, StorageByteUnit::Mb);
    assert_eq!(mb_en.unit_i18n_key, "content:units.mb");

    let mb_ar = format_storage_bytes(1_572_864, "\u{066B}");
    assert_eq!(mb_ar.value, "1\u{066B}5");
    assert_eq!(mb_ar.unit, StorageByteUnit::Mb);

    if let Some(contract) = load_m8_contract_json() {
        let cats = contract["storage_management"]["categories_ordered"].as_array();
        assert_eq!(cats.map(Vec::len), Some(5));
        if let Some(cats) = cats {
            for (spec, json_cat) in STORAGE_CATEGORIES.iter().zip(cats.iter()) {
                assert_eq!(json_cat["id"].as_str(), Some(spec.key));
                assert_eq!(json_cat["color"].as_str(), Some(spec.color_hex));
                assert_eq!(json_cat["i18n_key"].as_str(), Some(spec.i18n_key));
            }
        }
    }
}

#[test]
fn m8_m1_storage_usage_excludes_qcf_from_downloads_and_accounts_tilawa_dirs() {
    let root = make_temp_dir("m8_m1_storage");
    let docs = root.join("Documents");
    let caches = root.join("Caches");
    write_bytes(&docs.join("001_mishary_hafs.mp3"), &vec![1u8; 5_000]);
    write_bytes(&docs.join("qcf-fonts/p1-v4.ttf"), &vec![2u8; 9_000]);
    write_bytes(
        &docs.join(TILAWA_MODELS_SUBDIR).join("v1.onnx"),
        &vec![3u8; 2_000],
    );
    write_bytes(
        &docs.join(LEGACY_TILAWA_MODELS_SUBDIR).join("old.onnx"),
        &vec![4u8; 1_000],
    );
    write_bytes(&docs.join("user-recitations/u1.m4a"), &vec![5u8; 3_000]);
    write_bytes(&caches.join("temp.bin"), &vec![6u8; 4_000]);

    let disk = compute_storage_breakdown(&StorageBreakdownPaths {
        documents_dir: &docs,
        sqlite_dir: None,
        caches_dir: Some(&caches),
        bundled_assets_dir: None,
    });
    assert_eq!(disk.surah_audio_bytes, 5_000);
    assert_eq!(disk.qcf_fonts_bytes, 9_000);
    assert_eq!(disk.tilawa_models_bytes, 3_000);
    assert_eq!(
        disk.other_bytes, 0,
        "legacy tilawa-models must not leak to other_bytes"
    );

    let usage = build_storage_usage_breakdown(&disk, 100_000, 40_000);
    assert_eq!(
        usage.downloads_bytes, 5_000,
        "downloads_bytes must strictly equal surah_audio_bytes (never add qcf_fonts_bytes)"
    );
    assert_eq!(usage.uploads_bytes, 3_000);
    assert_eq!(usage.cache_bytes, 4_000);
    assert_eq!(usage.other_apps_bytes, 48_000);

    let _ = std::fs::remove_dir_all(&root);
}
