#![deny(clippy::unwrap_used)]

use std::fs;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

use bayaan_content::{
    QCF_TYPEFACE_LRU_CAPACITY, QcfFontCacheVariant, QcfFontManager, commit_staged_qcf_font,
    is_qcf_page_ready_on_disk, is_v4_page_font_filename, plan_legacy_qcf_cleanup,
    plan_qcf_neighbor_prefetch, plan_qcf_page_download, qcf_font_family_for_page,
    qcf_font_part_path_for_page, qcf_font_path_for_page, sweep_legacy_qcf_fonts,
};

fn make_temp_dir(label: &str) -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let dir = std::env::temp_dir().join(format!(
        "bayaan_qcf_fonts_{label}_{}_{nanos}",
        std::process::id()
    ));
    fs::create_dir_all(&dir).expect("create temp dir");
    dir
}

fn minimal_valid_sfnt() -> Vec<u8> {
    let mut font = Vec::new();
    // sfnt scaler (TrueType) + numTables(1) + header fields
    font.extend_from_slice(&[0x00, 0x01, 0x00, 0x00]);
    font.extend_from_slice(&1u16.to_be_bytes());
    font.extend_from_slice(&[0u8; 6]);
    // 1 table directory record (16 bytes) -> table at offset 28, len 12
    font.extend_from_slice(b"head");
    font.extend_from_slice(&0u32.to_be_bytes());
    font.extend_from_slice(&28u32.to_be_bytes());
    font.extend_from_slice(&12u32.to_be_bytes());
    font.extend_from_slice(&[0u8; 12]);
    font
}

#[test]
fn qcf_v4_paths_urls_atomic_part_commit_and_corrupt_rejection() {
    let docs = make_temp_dir("paths");

    let plan = plan_qcf_page_download(&docs, 1).expect("plan p1");
    assert_eq!(plan.specs.len(), 1);
    assert_eq!(
        plan.specs[0].url,
        "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p1.ttf"
    );
    assert_eq!(plan.specs[0].relative_path, "qcf-fonts/p1-v4.ttf");
    assert!(plan.specs[0].final_path.ends_with("qcf-fonts/p1-v4.ttf"));
    assert!(
        plan.specs[0]
            .part_path
            .ends_with("qcf-fonts/p1-v4.ttf.part")
    );
    assert!(plan_qcf_page_download(&docs, 0).is_err());
    assert!(plan_qcf_page_download(&docs, 605).is_err());

    let final_path = qcf_font_path_for_page(&docs, 42).expect("p42 path");
    let part_path = qcf_font_part_path_for_page(&docs, 42).expect("p42 part path");
    assert!(final_path.ends_with("qcf-fonts/p42-v4.ttf"));
    assert!(part_path.ends_with("qcf-fonts/p42-v4.ttf.part"));
    assert!(!is_qcf_page_ready_on_disk(&docs, 42).expect("not ready"));

    // Corrupt staged file is rejected & cleaned up
    fs::create_dir_all(part_path.parent().expect("parent")).expect("mkdir");
    fs::write(&part_path, b"not-a-ttf").expect("write corrupt part");
    assert!(commit_staged_qcf_font(&docs, 42).is_err());
    assert!(!part_path.exists());
    assert!(!final_path.exists());

    // Valid sfnt staged file commits atomically to Documents/qcf-fonts/p42-v4.ttf
    fs::write(&part_path, minimal_valid_sfnt()).expect("write valid part");
    let committed = commit_staged_qcf_font(&docs, 42).expect("atomic commit");
    assert_eq!(committed, final_path);
    assert!(final_path.is_file());
    assert!(!part_path.exists());
    assert!(is_qcf_page_ready_on_disk(&docs, 42).expect("ready on disk"));

    // Neighbor prefetch skips already-present pages
    let missing = plan_qcf_neighbor_prefetch(&docs, 42, 1).expect("neighbors");
    assert_eq!(missing, vec![43, 41]);

    let _ = fs::remove_dir_all(&docs);
}

#[test]
fn legacy_qcf2_sweep_removes_old_files_and_preserves_v4_fonts() {
    let docs = make_temp_dir("legacy");
    let fonts_dir = docs.join("qcf-fonts");
    fs::create_dir_all(&fonts_dir).expect("mkdir");

    let valid_v4 = fonts_dir.join("p1-v4.ttf");
    let legacy_ttf = fonts_dir.join("QCF2001.ttf");
    let legacy_dl = fonts_dir.join("QCF2604.ttf.download");
    // @ai-start
    // A current page's part may be downloading or resuming right now.
    let resumable_part = fonts_dir.join("p2-v4.ttf.part");
    let stale_parts = ["p3-v4.ttf.download", "QCF2005.ttf.part", "p605-v4.ttf.part"]
        .map(|name| fonts_dir.join(name));
    // @ai-end

    fs::write(&valid_v4, minimal_valid_sfnt()).expect("write v4");
    fs::write(&legacy_ttf, b"legacy-v2-font").expect("write legacy ttf");
    fs::write(&legacy_dl, b"legacy-v2-partial").expect("write legacy dl");
    // @ai-start
    fs::write(&resumable_part, b"half-a-font").expect("write resumable part");
    for part in &stale_parts {
        fs::write(part, b"aborted-part").expect("write stale part");
    }
    // @ai-end

    assert!(is_v4_page_font_filename("p1-v4.ttf"));
    assert!(is_v4_page_font_filename("p604-v4.ttf"));
    assert!(!is_v4_page_font_filename("p605-v4.ttf"));
    assert!(!is_v4_page_font_filename("QCF2001.ttf"));

    let plan = plan_legacy_qcf_cleanup(&docs);
    assert_eq!(plan.legacy_files_to_remove.len(), 2);
    // @ai-start
    assert_eq!(plan.stale_part_files_to_remove.len(), 3);
    // @ai-end
    assert!(plan.reclaimable_bytes > 0);

    let report = sweep_legacy_qcf_fonts(&docs).expect("sweep");
    assert_eq!(report.removed_legacy_files, 2);
    // @ai-start
    assert_eq!(report.removed_stale_parts, 3);
    // @ai-end
    assert!(valid_v4.is_file(), "valid p1-v4.ttf MUST be preserved");
    assert!(!legacy_ttf.exists());
    assert!(!legacy_dl.exists());
    // @ai-start
    assert_eq!(
        fs::read(&resumable_part).expect("resumable part kept"),
        b"half-a-font"
    );
    assert!(stale_parts.iter().all(|part| !part.exists()));
    // @ai-end

    let _ = fs::remove_dir_all(&docs);
}

#[test]
fn qcf_font_manager_enforces_24_typeface_lru_across_variants() {
    let docs = make_temp_dir("lru");
    let mgr = QcfFontManager::new();
    assert_eq!(QCF_TYPEFACE_LRU_CAPACITY, 24);
    assert_eq!(
        QcfFontCacheVariant::for_display(false, false),
        QcfFontCacheVariant::V4Mono
    );
    assert_eq!(
        QcfFontCacheVariant::for_display(true, false),
        QcfFontCacheVariant::V4
    );
    assert_eq!(
        QcfFontCacheVariant::for_display(true, true),
        QcfFontCacheVariant::V4Dark
    );
    assert_eq!(
        qcf_font_family_for_page(1, QcfFontCacheVariant::V4Dark).expect("family"),
        "p1-v4-dark"
    );

    // Fill 8 pages x 3 variants = 24 typefaces (exact capacity, 0 evictions)
    for page in 1..=8u16 {
        for variant in [
            QcfFontCacheVariant::V4,
            QcfFontCacheVariant::V4Dark,
            QcfFontCacheVariant::V4Mono,
        ] {
            let evicted = mgr
                .record_typeface_loaded(page, variant, 250_000)
                .expect("record");
            assert!(evicted.is_none());
        }
    }

    // Touch (1, V4) so it moves to MRU; now (1, V4Dark) is the oldest LRU entry
    assert!(mgr.touch_typeface(1, QcfFontCacheVariant::V4).expect("hit"));
    assert!(
        !mgr.touch_typeface(99, QcfFontCacheVariant::V4)
            .expect("miss")
    );

    // Inserting 25th typeface MUST evict (1, V4Dark), NOT (1, V4)!
    let evicted = mgr
        .record_typeface_loaded(9, QcfFontCacheVariant::V4, 250_000)
        .expect("record 25th");
    let evicted_key = evicted.expect("should evict oldest entry");
    assert_eq!(evicted_key.page_number, 1);
    assert_eq!(evicted_key.variant, QcfFontCacheVariant::V4Dark);
    assert!(
        mgr.peek_typeface(1, QcfFontCacheVariant::V4)
            .expect("still cached")
    );
    assert!(
        !mgr.peek_typeface(1, QcfFontCacheVariant::V4Dark)
            .expect("evicted")
    );

    // Put a font on disk for page 1 and verify readiness & stats
    let p1_path = qcf_font_path_for_page(&docs, 1).expect("p1");
    fs::create_dir_all(p1_path.parent().expect("parent")).expect("mkdir");
    fs::write(&p1_path, minimal_valid_sfnt()).expect("write p1");

    let ready = mgr
        .is_qcf_page_ready(&docs, 1, QcfFontCacheVariant::V4)
        .expect("readiness");
    assert!(ready.in_memory_lru);
    assert!(ready.on_disk);
    assert!(ready.is_ready_offline);
    assert!(ready.local_path.ends_with("qcf-fonts/p1-v4.ttf"));

    let stats = mgr.cache_stats(Some(&docs)).expect("stats");
    assert_eq!(stats.loaded_typefaces, 24);
    assert_eq!(stats.capacity, 24);
    assert_eq!(stats.hits, 1);
    assert_eq!(stats.misses, 1);
    assert_eq!(stats.evictions, 1);
    assert_eq!(stats.downloaded_pages_on_disk, 1);
    assert!(stats.disk_bytes >= 40);

    let (evicted_count, freed_bytes) = mgr.evict_all();
    assert_eq!(evicted_count, 24);
    assert_eq!(freed_bytes, 24 * 250_000);

    let _ = fs::remove_dir_all(&docs);
}
