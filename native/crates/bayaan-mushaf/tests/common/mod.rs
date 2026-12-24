//! Helpers shared by the M2 parity integration tests.

use std::path::PathBuf;

pub(crate) fn assets_mushaf_dir() -> PathBuf {
    let staged = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("ios")
        .join("BayaanApp")
        .join("Resources")
        .join("bayaan_data")
        .join("databases")
        .join("mushaf");
    if staged
        .join("digitalkhatt")
        .join("warsh-diff.json")
        .is_file()
    {
        return staged;
    }
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf")
}
