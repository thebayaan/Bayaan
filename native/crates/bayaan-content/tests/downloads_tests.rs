//! Comprehensive unit tests for `bayaan_content::downloads` (ADR-009 / FFI_SPEC §3.7).

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_content::downloads::{SECOND_LOOK_ALTERNATIVES_BYTES, SECOND_LOOK_ALTERNATIVES_SHA256};
use bayaan_content::{
    CATALOG_POLL_MIN_INTERVAL_MS, DownloadCoordinator, DownloadRetryPolicy,
    IOS_URLSESSION_DOWNLOADS_SUBDIR, PROTECTED_CACHE_ENTRIES, QCF_V4_CDN_BASE,
    QCF_V4_LEGACY_CLEANUP_PATTERN, TILAWA_SECOND_LOOK_SPEC, TILAWA_V0_MODEL_SPEC,
    TILAWA_V0_REFERENCE_SPEC, TILAWA_V1_MODEL_SPEC, TILAWA_V1_REFERENCE_SPEC,
    TILAWA_V3_FULL_MODEL_SPEC, TILAWA_V3_LITE_MODEL_SPEC, TILAWA_V5_REFERENCE_SPEC,
    TILAWA_V5_VERIFIER_SPEC, catalog_has_newer_version, commit_staged_file_atomic, crc32_bytes,
    crc32_file, is_cfnetwork_orphan_filename, is_legacy_qcf_font_filename,
    is_protected_cache_entry, parse_expected_content_length, part_staging_path,
    plan_bulk_surah_downloads, plan_qcf_font_batch, plan_qcf_font_download, plan_surah_download,
    plan_tafseer_chapter_download, plan_tilawa_v1_bundle, plan_tilawa_v5_bundle,
    plan_timestamps_download, plan_translation_download, qcf_v4_cdn_url, qcf_v4_relative_path,
    resolve_documents_relative_path, sha256_hex_bytes, sha256_hex_file, should_poll_catalog,
};
use bayaan_models::{
    DownloadCommitAction, DownloadKind, DownloadRetryDecision, DownloadSpec, DownloadState,
};

static TMP_COUNTER: AtomicU64 = AtomicU64::new(0);

fn unique_temp_dir(tag: &str) -> PathBuf {
    let n = TMP_COUNTER.fetch_add(1, Ordering::Relaxed);
    let dir = std::env::temp_dir().join(format!("bayaan_dl_test_{tag}_{}_{n}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).expect("create temp dir");
    dir
}

#[test]
fn qcf_v4_urls_local_paths_and_legacy_qcf2_matcher() {
    let docs = Path::new("/app/Documents");

    // Local filename is `p{page}-v4.ttf` while CDN URL is `v4-tajweed/ttf/p{page}.ttf`.
    assert_eq!(
        qcf_v4_cdn_url(1).expect("url p1"),
        format!("{QCF_V4_CDN_BASE}/p1.ttf")
    );
    assert_eq!(
        qcf_v4_cdn_url(604).expect("url p604"),
        "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p604.ttf"
    );
    assert_eq!(
        qcf_v4_relative_path(42).expect("rel p42"),
        "qcf-fonts/p42-v4.ttf"
    );
    assert!(qcf_v4_cdn_url(0).is_err());
    assert!(qcf_v4_cdn_url(605).is_err());

    let plan = plan_qcf_font_download(docs, 42).expect("plan p42");
    assert_eq!(plan.kind, DownloadKind::QcfFont);
    assert_eq!(plan.specs.len(), 1);
    assert_eq!(
        plan.legacy_cleanup_patterns,
        vec![QCF_V4_LEGACY_CLEANUP_PATTERN]
    );
    let spec = &plan.specs[0];
    assert_eq!(
        spec.url,
        "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p42.ttf"
    );
    assert_eq!(spec.relative_path, "qcf-fonts/p42-v4.ttf");
    assert_eq!(spec.final_path, "/app/Documents/qcf-fonts/p42-v4.ttf");
    assert_eq!(spec.part_path, "/app/Documents/qcf-fonts/p42-v4.ttf.part");

    // Deduplicated batch plan
    let batch = plan_qcf_font_batch(docs, &[1, 2, 1, 604]).expect("batch");
    assert_eq!(batch.specs.len(), 3);
    assert_eq!(batch.specs[0].task_id, "qcf-v4:p1");
    assert_eq!(batch.specs[2].task_id, "qcf-v4:p604");

    // Legacy QCF2 regex matcher `^QCF2\d{3}\.ttf(\.download)?$`
    assert!(is_legacy_qcf_font_filename("QCF2001.ttf"));
    assert!(is_legacy_qcf_font_filename("QCF2604.ttf.download"));
    assert!(!is_legacy_qcf_font_filename("p1-v4.ttf"));
    assert!(!is_legacy_qcf_font_filename("p001-v4.ttf.part"));
    assert!(!is_legacy_qcf_font_filename("QCF201.ttf"));
    assert!(!is_legacy_qcf_font_filename("QCF2001.ttf.part"));
    assert!(!is_legacy_qcf_font_filename("QCF2001.otf"));
}

#[test]
fn tilawa_v5_bundle_plans_full_and_lite_tiers_without_second_look() {
    let docs = Path::new("/app/Documents");

    let full = plan_tilawa_v5_bundle(docs, true);
    assert_eq!(full.plan_id, "plan:tilawa:v5-full");
    assert_eq!(full.specs.len(), 3);
    assert_eq!(
        full.total_expected_bytes,
        Some(
            TILAWA_V5_REFERENCE_SPEC.expected_bytes
                + TILAWA_V3_FULL_MODEL_SPEC.expected_bytes
                + TILAWA_V5_VERIFIER_SPEC.expected_bytes
        )
    );
    assert_eq!(full.specs[0].task_id, "tilawa-v5-reference");
    assert_eq!(full.specs[0].expected_bytes, Some(8_517_268));
    assert_eq!(full.specs[1].task_id, "tilawa-v3-full");
    assert_eq!(full.specs[1].expected_bytes, Some(68_114_094));
    assert_eq!(full.specs[2].task_id, "tilawa-v5-verifier");
    assert_eq!(full.specs[2].expected_bytes, Some(2_293_351));

    let lite = plan_tilawa_v5_bundle(docs, false);
    assert_eq!(lite.plan_id, "plan:tilawa:v5-lite");
    assert_eq!(lite.specs.len(), 3);
    assert_eq!(
        lite.total_expected_bytes,
        Some(
            TILAWA_V5_REFERENCE_SPEC.expected_bytes
                + TILAWA_V3_LITE_MODEL_SPEC.expected_bytes
                + TILAWA_V5_VERIFIER_SPEC.expected_bytes
        )
    );
    assert_eq!(lite.specs[1].task_id, "tilawa-v3-lite");
    assert_eq!(lite.specs[1].expected_bytes, Some(24_869_045));
}

#[test]
fn tilawa_v1_bundle_and_surah_r2_v2_plans_match_develop_specs() {
    let docs = Path::new("/app/Documents");

    // Tilawa 'v1' pinned specs (exact bytes + SHA-256)
    let v1_plan = plan_tilawa_v1_bundle(docs, true);
    assert_eq!(v1_plan.specs.len(), 3);
    assert_eq!(
        v1_plan.total_expected_bytes,
        Some(
            TILAWA_V1_MODEL_SPEC.expected_bytes
                + TILAWA_V1_REFERENCE_SPEC.expected_bytes
                + TILAWA_SECOND_LOOK_SPEC.expected_bytes
        )
    );
    assert_eq!(
        v1_plan.specs[0].url,
        "https://github.com/yazinsai/tilawa/releases/download/models-v2/tilawa-v2-full-c16-l128-int8-1.onnx"
    );
    assert_eq!(v1_plan.specs[0].expected_bytes, Some(67_805_289));
    assert_eq!(
        v1_plan.specs[0].expected_sha256.as_deref(),
        Some("755f72bd74d7a1867823ad1a5849c04439454a0fbf571713a49168a01c157f8a")
    );
    assert_eq!(
        v1_plan.specs[0].relative_path,
        "recitation/v1/tilawa-v2-full-c16-l128-int8-1.onnx"
    );
    assert_eq!(
        v1_plan.specs[1].url,
        "https://raw.githubusercontent.com/yazinsai/tilawa/v2.1.0/packages/tilawa-core/assets/ref-v3.json"
    );
    assert_eq!(v1_plan.specs[1].expected_bytes, Some(8_517_218));
    assert_eq!(
        v1_plan.specs[1].expected_sha256.as_deref(),
        Some("e99a307aec4fd5d5d5bf8f3ad0d9dcb7f6f92c92f3e98c56a0ece874482d1c37")
    );
    assert_eq!(v1_plan.specs[1].relative_path, "recitation/v1/ref-v3.json");
    assert_eq!(
        v1_plan.specs[2].url,
        "https://huggingface.co/Abdou/quran-asr-small/resolve/004f898639f3127a74eac1b898a2cb3ef0b5268d/model.int8.onnx"
    );
    assert_eq!(v1_plan.specs[2].expected_bytes, Some(36_081_762));
    assert_eq!(
        v1_plan.specs[2].relative_path,
        "recitation/quran-asr-small.int8.onnx"
    );
    assert_eq!(
        v1_plan.specs[2].expected_sha256.as_deref(),
        Some("88f9df290d57b8890275d79187b77515aeeb12626a42bc76cbd0f8bfcaff00f0")
    );

    // Tilawa 'v0' compat specs (exact develop-ref/services/recitation/recitationAssets.ts URLs)
    assert_eq!(
        TILAWA_V0_MODEL_SPEC.url,
        "https://github.com/yazinsai/tilawa/releases/download/zipformer-a0w-ep1-a0.5/zipformer_a0w_ep1_a05.int8.onnx"
    );
    assert_eq!(TILAWA_V0_MODEL_SPEC.expected_bytes, 69_246_033);
    assert_eq!(
        TILAWA_V0_MODEL_SPEC.relative_path,
        "recitation/zipformer_a0w_ep1_a05.int8.onnx"
    );
    assert_eq!(
        TILAWA_V0_REFERENCE_SPEC.url,
        "https://github.com/yazinsai/tilawa/releases/download/v0.3.0/zipformer_quran.json"
    );
    assert_eq!(TILAWA_V0_REFERENCE_SPEC.expected_bytes, 5_453_439);
    assert_eq!(
        TILAWA_V0_REFERENCE_SPEC.relative_path,
        "recitation/zipformer_quran.json"
    );
    assert_eq!(SECOND_LOOK_ALTERNATIVES_BYTES, 1_364_715);
    assert_eq!(
        SECOND_LOOK_ALTERNATIVES_SHA256,
        "4e2f0c1eca713ee68db0a2acb7fbb59061e0a7ac951a58d90a84978c52051efa"
    );

    // Surah MP3 download applies R2 `?v=2` cache-busting & `Documents/{padded3}_{reciterId}_{rewayatId}.mp3`
    let reencoded = plan_surah_download(
        docs,
        "https://audio.thebayaan.com/reciter/",
        "rec-123",
        Some("bfafeb7e-1cde-491e-b816-6e530fbf34f8"),
        2,
    )
    .expect("surah plan");
    assert_eq!(
        reencoded.specs[0].url,
        "https://audio.thebayaan.com/reciter/002.mp3?v=2"
    );
    assert_eq!(
        reencoded.specs[0].relative_path,
        "002_rec-123_bfafeb7e-1cde-491e-b816-6e530fbf34f8.mp3"
    );
    assert_eq!(
        reencoded.specs[0].final_path,
        "/app/Documents/002_rec-123_bfafeb7e-1cde-491e-b816-6e530fbf34f8.mp3"
    );
    assert_eq!(
        reencoded.specs[0].part_path,
        "/app/Documents/002_rec-123_bfafeb7e-1cde-491e-b816-6e530fbf34f8.mp3.part"
    );

    // Non-overridden surah has no `?v=2`
    let normal = plan_surah_download(
        docs,
        "https://audio.thebayaan.com/reciter",
        "rec-123",
        Some("bfafeb7e-1cde-491e-b816-6e530fbf34f8"),
        3,
    )
    .expect("normal surah");
    assert_eq!(
        normal.specs[0].url,
        "https://audio.thebayaan.com/reciter/003.mp3"
    );

    // Bulk plan + translation + tafseer + timestamps plans
    let bulk = plan_bulk_surah_downloads(
        docs,
        "https://audio.thebayaan.com/reciter",
        "rec-123",
        None,
        &[1, 18, 18, 67],
    )
    .expect("bulk");
    assert_eq!(bulk.specs.len(), 3);
    assert_eq!(bulk.specs[1].relative_path, "018_rec-123.mp3");

    let tr = plan_translation_download(docs, "en.sahih").expect("tr plan");
    assert!(tr.specs[0].url.contains("en.sahih"));
    let tf = plan_tafseer_chapter_download(docs, "169", 18).expect("tf plan");
    assert!(tf.specs[0].url.contains("/tafsirs/169/by_chapter/18"));
    let ts = plan_timestamps_download(docs, "rw-1", 18).expect("ts plan");
    assert!(ts.specs[0].url.ends_with("/rw-1/018.json?v=2"));

    // Container-UUID-safe path resolver
    assert_eq!(
        resolve_documents_relative_path(
            docs,
            "file:///var/mobile/Containers/Data/Application/OLD-UUID/Documents/018_rec-123.mp3"
        ),
        PathBuf::from("/app/Documents/018_rec-123.mp3")
    );
    assert_eq!(
        resolve_documents_relative_path(docs, "qcf-fonts/p1-v4.ttf"),
        PathBuf::from("/app/Documents/qcf-fonts/p1-v4.ttf")
    );
}

#[test]
fn sha256_crc32_atomic_commit_and_corrupt_rejection() {
    let dir = unique_temp_dir("integrity");
    let final_path = dir.join("recitation/v1/ref-v3.json");
    let part_path = part_staging_path(&final_path);
    std::fs::create_dir_all(part_path.parent().expect("parent")).expect("mkdir");

    let payload = b"bayaan-deterministic-payload-bytes";
    std::fs::write(&part_path, payload).expect("write part");

    let expected_sha = sha256_hex_bytes(payload);
    let (file_len, file_sha) = sha256_hex_file(&part_path).expect("hash file");
    assert_eq!(file_len, payload.len() as u64);
    assert_eq!(file_sha, expected_sha);

    let (crc_len, file_crc) = crc32_file(&part_path).expect("crc32 file");
    assert_eq!(crc_len, payload.len() as u64);
    assert_eq!(file_crc, crc32_bytes(payload));

    // Content-Length header parsing (compressed bodies return None)
    assert_eq!(
        parse_expected_content_length(&[("Content-Length".into(), "12345".into())]),
        Some(12345)
    );
    assert_eq!(
        parse_expected_content_length(&[
            ("content-length".into(), "12345".into()),
            ("Content-Encoding".into(), "gzip".into()),
        ]),
        None
    );

    // Bad SHA-256 deletes corrupt .part file and never creates final file
    let bad_spec = DownloadSpec {
        task_id: "test-bad".into(),
        kind: DownloadKind::TilawaReference,
        url: "https://example.com/ref.json".into(),
        part_path: part_path.to_string_lossy().into_owned(),
        final_path: final_path.to_string_lossy().into_owned(),
        relative_path: "recitation/v1/ref-v3.json".into(),
        expected_bytes: Some(payload.len() as u64),
        expected_sha256: Some("00".repeat(32)),
        allow_cellular: true,
        metadata_json: "{}".into(),
    };
    let bad_action = commit_staged_file_atomic(&bad_spec, None).expect("verify bad");
    assert!(matches!(
        bad_action,
        DownloadCommitAction::DeleteCorruptAndFail { .. }
    ));
    assert!(!part_path.exists());
    assert!(!final_path.exists());

    // Good SHA-256 + matching byte size promotes `.part` -> final atomically
    std::fs::write(&part_path, payload).expect("rewrite part");
    let good_spec = DownloadSpec {
        task_id: "test-good".into(),
        expected_sha256: Some(expected_sha.clone()),
        ..bad_spec
    };
    let good_action = commit_staged_file_atomic(&good_spec, None).expect("commit good");
    assert!(matches!(
        good_action,
        DownloadCommitAction::CommitAtomicRename {
            verified_bytes,
            sha256_hex,
            ..
        } if verified_bytes == payload.len() as u64 && sha256_hex == expected_sha
    ));
    assert!(!part_path.exists());
    assert!(final_path.is_file());

    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn coordinator_dedup_progress_throttling_retry_backoff_and_orphan_sweep() {
    let docs = unique_temp_dir("coord_docs");
    let caches = unique_temp_dir("coord_caches");

    let coord = DownloadCoordinator::with_retry_policy(DownloadRetryPolicy {
        max_attempts: 4,
        base_delay_ms: 1_000,
        max_delay_ms: 5_000,
    });

    let plan = plan_qcf_font_download(&docs, 1).expect("plan p1");
    let spec = plan.specs[0].clone();

    // Enqueue + deduplication
    let s1 = coord.enqueue(spec.clone(), 1_000).expect("enqueue 1");
    assert_eq!(s1.state, DownloadState::Pending);
    let s2 = coord.enqueue(spec.clone(), 1_050).expect("enqueue dup");
    assert_eq!(s2.task_id, s1.task_id);
    assert_eq!(coord.list_tasks().expect("list").len(), 1);

    // Start + 10 Hz / 2% progress coalescing
    let started = coord.mark_started(&spec.task_id, 1_100).expect("start");
    assert_eq!(started.state, DownloadState::Downloading);
    assert_eq!(started.attempt, 1);

    // First progress always emits
    let p1 = coord
        .on_progress(&spec.task_id, 100, Some(10_000), 1_110)
        .expect("p1");
    assert!(p1.is_some());
    // 20 ms later and only +0.5% delta -> throttled (None)
    let p2 = coord
        .on_progress(&spec.task_id, 150, Some(10_000), 1_130)
        .expect("p2");
    assert!(p2.is_none());
    // 30 ms later but +3% delta (>= 2% threshold) -> emits!
    let p3 = coord
        .on_progress(&spec.task_id, 450, Some(10_000), 1_140)
        .expect("p3");
    assert!(p3.is_some());
    // 105 ms later with small delta (>= 100 ms threshold) -> emits!
    let p4 = coord
        .on_progress(&spec.task_id, 460, Some(10_000), 1_245)
        .expect("p4");
    assert!(p4.is_some());

    // Exponential retry backoff: attempt 1 -> 1s, attempt 2 -> 2s, attempt 3 -> 4s, attempt 4 -> GiveUp
    let (d1, st1) = coord
        .on_failed(
            &spec.task_id,
            Some(503),
            "http_503",
            "service unavailable",
            2_000,
        )
        .expect("fail 1");
    assert_eq!(
        d1,
        DownloadRetryDecision::Retry {
            delay_ms: 1_000,
            next_attempt: 2
        }
    );
    assert_eq!(st1.state, DownloadState::Pending);

    coord.mark_started(&spec.task_id, 3_000).expect("start 2");
    let (d2, _) = coord
        .on_failed(&spec.task_id, Some(503), "http_503", "still down", 3_100)
        .expect("fail 2");
    assert_eq!(
        d2,
        DownloadRetryDecision::Retry {
            delay_ms: 2_000,
            next_attempt: 3
        }
    );

    coord.mark_started(&spec.task_id, 5_100).expect("start 3");
    let (d3, _) = coord
        .on_failed(&spec.task_id, Some(503), "http_503", "still down", 5_200)
        .expect("fail 3");
    assert_eq!(
        d3,
        DownloadRetryDecision::Retry {
            delay_ms: 4_000,
            next_attempt: 4
        }
    );

    coord.mark_started(&spec.task_id, 9_200).expect("start 4");
    let (d4, st4) = coord
        .on_failed(&spec.task_id, Some(503), "http_503", "exhausted", 9_300)
        .expect("fail 4");
    assert!(matches!(d4, DownloadRetryDecision::GiveUp { .. }));
    assert_eq!(st4.state, DownloadState::Failed);

    // Non-retryable HTTP 404 gives up immediately on attempt 1
    let p2_plan = plan_qcf_font_download(&docs, 2).expect("plan p2");
    let p2_id = p2_plan.specs[0].task_id.clone();
    coord.enqueue_plan(&p2_plan, 10_000).expect("enqueue p2");
    coord.mark_started(&p2_id, 10_010).expect("start p2");
    let (d404, st404) = coord
        .on_failed(&p2_id, Some(404), "http_404", "not found", 10_020)
        .expect("fail 404");
    assert!(matches!(d404, DownloadRetryDecision::GiveUp { .. }));
    assert_eq!(st404.state, DownloadState::Failed);

    // Pause, resume, complete, and orphan sweep safety:
    let p3_plan = plan_qcf_font_download(&docs, 3).expect("plan p3");
    let p3_spec = p3_plan.specs[0].clone();
    coord.enqueue(p3_spec.clone(), 11_000).expect("enqueue p3");
    assert_eq!(
        coord.pause(&p3_spec.task_id, 11_100).expect("pause").state,
        DownloadState::Paused
    );
    assert_eq!(
        coord
            .resume(&p3_spec.task_id, 11_200)
            .expect("resume")
            .state,
        DownloadState::Pending
    );

    // Seed active `.part` (MUST NOT be swept!), stale `.part`, legacy `QCF2001.ttf`, and iOS CFNetwork tmp
    let qcf_dir = docs.join("qcf-fonts");
    std::fs::create_dir_all(&qcf_dir).expect("mkdir qcf");
    let active_part = PathBuf::from(&p3_spec.part_path);
    let stale_qcf_part = qcf_dir.join("p99-v4.ttf.part");
    let legacy_qcf2 = qcf_dir.join("QCF2001.ttf");
    let legacy_qcf2_dl = qcf_dir.join("QCF2604.ttf.download");
    let valid_v4_font = qcf_dir.join("p10-v4.ttf");
    let stale_mp3_part = docs.join("001_rec_rw.mp3.part");
    std::fs::write(&active_part, b"active-font-bytes").expect("write active");
    std::fs::write(&stale_qcf_part, b"stale").expect("write stale qcf");
    std::fs::write(&legacy_qcf2, b"old-v2").expect("write legacy");
    std::fs::write(&legacy_qcf2_dl, b"old-v2-dl").expect("write legacy dl");
    std::fs::write(&valid_v4_font, b"keep-me").expect("write valid");
    std::fs::write(&stale_mp3_part, b"stale-mp3").expect("write stale mp3");

    let cfnet_dir = caches
        .join(IOS_URLSESSION_DOWNLOADS_SUBDIR)
        .join("com.bayaan.app");
    std::fs::create_dir_all(&cfnet_dir).expect("mkdir cfnet");
    let cfnet_orphan = cfnet_dir.join("CFNetworkDownload_abc123.tmp");
    std::fs::write(&cfnet_orphan, b"orphan-mp3").expect("write cfnet");
    assert!(is_cfnetwork_orphan_filename("CFNetworkDownload_abc123.tmp"));
    assert!(!is_cfnetwork_orphan_filename("other.tmp"));

    let sweep = coord
        .plan_orphan_sweep(&docs, Some(&caches))
        .expect("orphan sweep");
    assert!(
        !sweep.paths_to_delete.contains(&p3_spec.part_path),
        "active .part must NEVER be swept"
    );
    assert!(
        !sweep
            .paths_to_delete
            .contains(&valid_v4_font.to_string_lossy().into_owned()),
        "valid installed V4 font must NEVER be swept"
    );
    assert!(
        sweep
            .paths_to_delete
            .contains(&stale_qcf_part.to_string_lossy().into_owned())
    );
    assert!(
        sweep
            .paths_to_delete
            .contains(&legacy_qcf2.to_string_lossy().into_owned())
    );
    assert!(
        sweep
            .paths_to_delete
            .contains(&legacy_qcf2_dl.to_string_lossy().into_owned())
    );
    assert!(
        sweep
            .paths_to_delete
            .contains(&stale_mp3_part.to_string_lossy().into_owned())
    );
    assert!(
        sweep
            .paths_to_delete
            .contains(&cfnet_orphan.to_string_lossy().into_owned())
    );
    assert_eq!(
        sweep.protected_cache_entries,
        PROTECTED_CACHE_ENTRIES
            .iter()
            .map(|s| (*s).to_owned())
            .collect::<Vec<_>>()
    );
    assert!(is_protected_cache_entry("com.apple.nsurlsessiond"));
    assert!(is_protected_cache_entry("bayaan-car"));
    assert!(!is_protected_cache_entry("image-cache"));

    // Now complete p3 cleanly via coordinator!
    let (commit_action, final_status) = coord
        .on_completed(&p3_spec.task_id, Some(17), 11_500)
        .expect("complete p3");
    assert!(matches!(
        commit_action,
        DownloadCommitAction::CommitAtomicRename {
            verified_bytes: 17,
            ..
        }
    ));
    assert_eq!(final_status.state, DownloadState::Completed);
    assert!(Path::new(&p3_spec.final_path).is_file());

    // Catalog poll helpers
    assert!(should_poll_catalog(None, 1_000));
    assert!(!should_poll_catalog(
        Some(1_000),
        1_000 + CATALOG_POLL_MIN_INTERVAL_MS - 1
    ));
    assert!(should_poll_catalog(
        Some(1_000),
        1_000 + CATALOG_POLL_MIN_INTERVAL_MS
    ));
    assert!(catalog_has_newer_version(Some("v1"), "v2"));
    assert!(!catalog_has_newer_version(Some("v2"), "v2"));
    assert!(!catalog_has_newer_version(Some("v2"), "  "));

    let _ = std::fs::remove_dir_all(&docs);
    let _ = std::fs::remove_dir_all(&caches);
}

#[test]
fn cancelled_download_cannot_be_resurrected_by_late_completed_failed_or_started_callbacks() {
    let docs = unique_temp_dir("cancel_no_resurrect");
    let coord = DownloadCoordinator::new();
    let plan = plan_qcf_font_download(&docs, 77).expect("plan p77");
    let spec = plan.specs[0].clone();

    coord.enqueue(spec.clone(), 1_000).expect("enqueue");
    coord.mark_started(&spec.task_id, 1_010).expect("start");

    // Cancel first, then simulate stale platform executor writing .part and calling on_completed / on_failed / mark_started.
    let cancelled = coord.cancel(&spec.task_id, 1_020).expect("cancel");
    assert_eq!(cancelled.state, DownloadState::Cancelled);

    std::fs::create_dir_all(Path::new(&spec.part_path).parent().expect("parent")).expect("mkdir");
    std::fs::write(&spec.part_path, b"late-payload-bytes").expect("write late part");

    let (action, st_after_complete) = coord
        .on_completed(&spec.task_id, Some(18), 1_030)
        .expect("late on_completed");
    assert!(matches!(
        action,
        DownloadCommitAction::DeleteCorruptAndFail { .. }
    ));
    assert_eq!(st_after_complete.state, DownloadState::Cancelled);
    assert!(
        !Path::new(&spec.final_path).exists(),
        "late on_completed after cancel must not create final_path"
    );
    assert!(
        !Path::new(&spec.part_path).exists(),
        "late on_completed after cancel must clean up stray .part file"
    );

    let (decision, st_after_fail) = coord
        .on_failed(&spec.task_id, Some(503), "io_commit", "late fail", 1_040)
        .expect("late on_failed");
    assert!(matches!(decision, DownloadRetryDecision::GiveUp { .. }));
    assert_eq!(st_after_fail.state, DownloadState::Cancelled);

    let st_after_start = coord
        .mark_started(&spec.task_id, 1_050)
        .expect("late mark_started");
    assert_eq!(st_after_start.state, DownloadState::Cancelled);

    let _ = std::fs::remove_dir_all(&docs);
}
