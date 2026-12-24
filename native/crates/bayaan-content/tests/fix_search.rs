// @ai-generated
//! Arabic rewayah search over the bundled reciter catalogue. The counts come from running
//! `utils/search/createSearchIndex.ts` on the same catalogue with the `ar` labels.

use std::collections::BTreeSet;
use std::path::PathBuf;

use bayaan_content::reciters::ReciterCatalog;

fn load_catalog() -> Result<Option<ReciterCatalog>, String> {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../assets-linked/catalogs");
    let reciters = dir.join("reciters-fallback.json");
    if !reciters.is_file() {
        return Ok(None);
    }
    let slugs = dir.join("rewayat-slugs.json");
    ReciterCatalog::from_json_files(&reciters, slugs.is_file().then_some(slugs.as_path()))
        .map(Some)
        .map_err(|e| format!("failed to load reciters: {e}"))
}

#[test]
fn arabic_rewayah_labels_rank_the_same_reciters_as_rn() -> Result<(), String> {
    let Some(catalog) = load_catalog()? else {
        return Ok(());
    };
    let ids = |query: &str| -> Result<BTreeSet<String>, String> {
        Ok(catalog
            .rank_reciters(query, None)
            .map_err(|e| format!("rank {query}: {e}"))?
            .into_iter()
            .map(|hit| hit.id.clone())
            .collect())
    };
    for (query, expected) in [
        ("ورش", 15),
        ("قالون", 12),
        ("حفص", 202),
        ("شعبة", 5),
        ("البزي", 3),
        ("الدوري", 10),
        ("السوسي", 6),
        ("هشام", 6),
        ("أبو الحارث", 11),
        ("hafs", 202),
        ("khalaf", 4),
    ] {
        assert_eq!(ids(query)?.len(), expected, "{query}");
    }
    assert_eq!(ids("ورش")?, ids("warsh")?);
    Ok(())
}
