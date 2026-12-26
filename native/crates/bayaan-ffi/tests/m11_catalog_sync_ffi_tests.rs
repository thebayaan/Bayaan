//! End-to-end FFI integration tests for `F-CT-01` runtime catalog services:
//! - Remote killswitch (`{"useBackendApi": false}`) reverting to bundled 224-reciter fallback
//! - `catalogVersionPoll` (`bayaan:lastSeenCatalogVersion` persistence + `CatalogUpdated` event)
//! - `RECITER_MERGES` (`37761060-bd83-4b46-8fec-e71627eb0531` -> `b5312425-cc6b-4e53-b862-5b389c5dea94`)

use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use bayaan_ffi::{
    BayaanEngine, BayaanEngineObserver, FfiEngineEvent, FfiFavoriteReciter, FfiMemoryTier,
};
use bayaan_models::LanguageCode;

#[derive(Clone)]
struct CollectingObserver {
    events: Arc<Mutex<Vec<FfiEngineEvent>>>,
}

impl CollectingObserver {
    fn new() -> Self {
        Self {
            events: Arc::new(Mutex::new(Vec::new())),
        }
    }

    fn take_catalog_versions(&self) -> Vec<String> {
        let mut guard = self.events.lock().expect("observer lock");
        let versions = guard
            .iter()
            .filter_map(|ev| match ev {
                FfiEngineEvent::CatalogUpdated { catalog_version } => Some(catalog_version.clone()),
                _ => None,
            })
            .collect();
        guard.clear();
        versions
    }
}

impl BayaanEngineObserver for CollectingObserver {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        self.events.lock().expect("observer lock").push(event);
    }
}

fn bundled_bayaan_data_dir() -> Option<PathBuf> {
    let dir =
        PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../ios/BayaanApp/Resources/bayaan_data");
    dir.is_dir().then(|| dir.canonicalize().unwrap_or(dir))
}

#[test]
fn ffi_catalog_killswitch_version_poll_and_reciter_merges() {
    let Some(assets_dir) = bundled_bayaan_data_dir() else {
        eprintln!(
            "skipping external fixture test (path not present in CI): ios/BayaanApp/Resources/bayaan_data"
        );
        return;
    };
    let engine = BayaanEngine::open_assets_dir(
        assets_dir.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open assets dir");

    let observer = CollectingObserver::new();
    engine
        .set_observer(Box::new(observer.clone()))
        .expect("attach observer");

    // 1. Baseline bundled fallback catalog contains 224 reciters.
    let initial = engine
        .search_reciters(None, None, None, false)
        .expect("initial reciters");
    assert_eq!(initial.len(), 224, "expected 224 bundled fallback reciters");

    // 2. Hot-merge a synthetic live-API reciter -> 225 reciters active.
    let api_payload = r#"{
      "data": [{
        "id": "api-only-reciter-m11",
        "name": "API Only Reciter",
        "slug": "api-only-reciter-m11",
        "rewayat": [{
          "id": "api-only-rw-m11",
          "name": "Hafs",
          "style": "Murattal",
          "server": "https://cdn.thebayaan.com/test",
          "surah_list": [1]
        }]
      }],
      "meta": {"total_pages": 2}
    }"#;
    let count_after_api = engine
        .load_reciters_json(api_payload.into())
        .expect("merge api payload");
    assert_eq!(count_after_api, 225);
    assert!(
        engine
            .get_reciter("api-only-reciter-m11".into())
            .expect("lookup")
            .is_some()
    );
    assert_eq!(
        engine.catalog_parse_reciters_api_next_page(api_payload.into(), 1),
        Some(2)
    );
    assert_eq!(
        engine.catalog_parse_reciters_api_next_page(api_payload.into(), 2),
        None
    );

    // 3. Killswitch fail-open on HTTP 503 or `useBackendApi: true` keeps live 225 reciters.
    let fail_open = engine
        .catalog_evaluate_killswitch_response(503, r#"{"useBackendApi": false}"#.into())
        .expect("503 fail-open");
    assert!(fail_open.use_backend_api);
    assert!(!fail_open.fallback_applied);
    assert_eq!(fail_open.active_reciter_count, 225);

    let enabled = engine
        .catalog_evaluate_killswitch_response(200, r#"{"useBackendApi": true}"#.into())
        .expect("200 enabled");
    assert!(enabled.use_backend_api);
    assert!(!enabled.fallback_applied);
    assert_eq!(enabled.active_reciter_count, 225);

    // 4. Killswitch active (`{"useBackendApi": false}`) restores bundled 224-reciter fallback!
    let disabled = engine
        .catalog_evaluate_killswitch_response(200, r#"{"useBackendApi": false}"#.into())
        .expect("200 disabled");
    assert!(!disabled.use_backend_api);
    assert!(disabled.fallback_applied);
    assert_eq!(disabled.active_reciter_count, 224);
    assert!(
        engine
            .get_reciter("api-only-reciter-m11".into())
            .expect("lookup after fallback")
            .is_none()
    );
    assert!(
        observer
            .take_catalog_versions()
            .contains(&"bundled-fallback".to_owned())
    );

    // 5. catalogVersionPoll: unconfigured no-op, cold-start poll, watermark commit, debounce.
    let noop_plan = engine.catalog_plan_version_poll(None, None, 10_000);
    assert!(!noop_plan.should_poll);
    assert_eq!(noop_plan.endpoint_url, None);

    let poll_plan = engine.catalog_plan_version_poll(
        Some("https://cdn.thebayaan.com/catalog/version.json".into()),
        None,
        10_000,
    );
    assert!(poll_plan.should_poll);
    assert_eq!(poll_plan.timeout_ms, 1_500);

    assert_eq!(engine.catalog_last_seen_version().expect("meta"), None);
    let decision = engine
        .catalog_evaluate_version_poll_response(
            200,
            r#"{"version": 7, "url": "https://cdn.thebayaan.com/catalog/v7.json"}"#.into(),
        )
        .expect("evaluate poll");
    assert!(decision.should_refetch);
    assert_eq!(decision.remote_version.as_deref(), Some("7"));
    assert_eq!(
        decision.versioned_url.as_deref(),
        Some("https://cdn.thebayaan.com/catalog/v7.json")
    );

    assert!(engine.catalog_check_version("7".into()).expect("commit 7"));
    assert_eq!(
        engine
            .catalog_last_seen_version()
            .expect("persisted watermark")
            .as_deref(),
        Some("7")
    );
    assert!(observer.take_catalog_versions().contains(&"7".to_owned()));

    // Same or older version must NOT trigger refetch or re-emit.
    let same_decision = engine
        .catalog_evaluate_version_poll_response(200, r#"{"version": 7}"#.into())
        .expect("same");
    assert!(!same_decision.should_refetch);
    assert!(!engine.catalog_check_version("6".into()).expect("downgrade"));

    // 6. RECITER_MERGES (`yaser-salamah` -> `yasser-salamah`) in UserDb.
    engine
        .add_favorite_reciter(FfiFavoriteReciter {
            reciter_id: "37761060-bd83-4b46-8fec-e71627eb0531".into(),
            rewayat_id: None,
            created_at_ms: 1_700_000_000_000,
        })
        .expect("add legacy merged reciter");
    let merged_rows = engine.apply_reciter_merges().expect("apply merges");
    assert!(merged_rows >= 1);
    let favs = engine.list_favorite_reciters().expect("list favs");
    assert!(
        favs.iter()
            .any(|f| f.reciter_id == "b5312425-cc6b-4e53-b862-5b389c5dea94")
    );
    assert!(
        !favs
            .iter()
            .any(|f| f.reciter_id == "37761060-bd83-4b46-8fec-e71627eb0531")
    );
}
