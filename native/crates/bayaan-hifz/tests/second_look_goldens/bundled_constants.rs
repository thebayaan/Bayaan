//! Bundled constants and `alternatives.json`.

use bayaan_hifz::constants::{
    ALTERNATIVES_JSON_BYTES, ALTERNATIVES_JSON_SHA256, AlternativesTable, FollowerConstants,
    V1Constants,
};

// ── 5. Bundled Constants & `alternatives.json` Verification ─────────────────

#[test]
fn bundled_alternatives_v1_and_follower_constants_load_with_npl_notice() {
    let dev_root = std::env::var("BAYAAN_DEVELOP_REF_DIR")
        .ok()
        .filter(|v| !v.is_empty() && v != "__MISSING__")
        .map(std::path::PathBuf::from)
        .or_else(|| {
            std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                .parent()
                .and_then(|p| p.parent())
                .and_then(|p| p.parent())
                .map(|p| {
                    if p.join("services/recitation").is_dir() {
                        p.to_path_buf()
                    } else {
                        p.join("Bayaan")
                    }
                })
        })
        .unwrap_or_default()
        .join("services/recitation");

    // Synthetic minimal alternatives table test (hermetic in CI)
    let mini_json = r#"{"letters":"من العزيز مجريها","lists":"0;1,2","ayat":[",1,2,;"]}"#;
    let mini = AlternativesTable::from_json(mini_json).expect("mini alternatives");
    assert_eq!(mini.alternatives_of(1, 1, 0), Vec::<&str>::new());
    assert_eq!(mini.alternatives_of(1, 1, 1), vec!["من"]);
    assert_eq!(mini.alternatives_of(1, 1, 2), vec!["العزيز", "مجريها"]);
    assert_eq!(mini.alternatives_of(1, 1, 3), Vec::<&str>::new());
    assert_eq!(mini.alternatives_of(115, 1, 0), Vec::<&str>::new());

    // When `develop-ref` is present on disk, verify exact 1,364,715 B file + lookups + NPL-1.2 notice.
    let alt_path = dev_root.join("secondLook/alternatives.json");
    if alt_path.is_file() {
        let raw = std::fs::read(&alt_path).expect("read alternatives.json");
        assert_eq!(raw.len(), ALTERNATIVES_JSON_BYTES);
        assert_eq!(
            ALTERNATIVES_JSON_SHA256,
            "4e2f0c1eca713ee68db0a2acb7fbb59061e0a7ac951a58d90a84978c52051efa"
        );
        let text = std::str::from_utf8(&raw).expect("utf8");
        let table = AlternativesTable::from_json(text).expect("parse full alternatives.json");
        // Trailing empty cells per ayah are omitted in the compact JSON; all 114 surahs / 6,236 ayahs are indexed.
        assert!(table.word_slot_count() > 70_000);
        assert_eq!(table.alternatives_of(1, 1, 1), vec!["من"]);
        assert_eq!(table.alternatives_of(1, 1, 2), vec!["العزيز", "مجريها"]);
        assert!(table.alternatives_of(1, 1, 0).is_empty());
        assert!(table.alternatives_of(1, 1, 3).is_empty());
        assert!(table.alternatives_of(1, 1, 4).is_empty());
        assert!(table.alternatives_of(1, 8, 0).is_empty());
        assert!(table.alternatives_of(115, 1, 0).is_empty());
    }

    let v1_path = dev_root.join("v1/constants.json");
    if v1_path.is_file() {
        let json = std::fs::read_to_string(&v1_path).expect("read v1/constants.json");
        let v1 = V1Constants::from_json(&json).expect("parse v1/constants.json");
        assert_eq!(v1.added.keep_gain, 10.0);
        assert_eq!(v1.added.repeat_slack, 5.0);
        assert_eq!(v1.skipped.keep_gain, 15.0);
        assert_eq!(v1.skipped.max_ayat, 3);
        assert!(v1.restart.on);
        assert_eq!(v1.first_word.wait_seconds, 8.0);
    }

    let npl_path = dev_root.join("followerConstants.npl.json");
    if npl_path.is_file() {
        let json = std::fs::read_to_string(&npl_path).expect("read followerConstants.npl.json");
        let fc = FollowerConstants::from_json(&json).expect("parse followerConstants.npl.json");
        assert!(fc.has_npl_license_notice());
        assert_eq!(fc.second_judge.alt_margin, 3.0);
        assert_eq!(fc.second_judge.hold_seconds, 0.48);
        assert_eq!(fc.cancel.keep_first_per_letter, -6.0);
        assert_eq!(fc.cancel.keep_gap, -3.34);
        assert_eq!(fc.cancel.margin_seconds, 0.3);
        assert_eq!(fc.cancel.silence_seconds, 1.0);
        assert_eq!(fc.cancel.min_cut_seconds, 0.2);
    }
}
