//! Unit tests for this module.

use super::*;
use bayaan_models::{MushafLine, MushafLineType, MushafWord, PageLayout, VerseKey};

fn make_synthetic_page(script: MushafScript, rewayah: RewayahId, page: u16) -> PageLayout {
    let mut lines = Vec::with_capacity(15);
    for ln in 1..=15u8 {
        let mut words = Vec::with_capacity(9);
        for w in 1..=9u16 {
            let id = u32::from(page) * 200 + u32::from(ln) * 10 + u32::from(w);
            words.push(MushafWord {
                id,
                location: format!("2:{}:{}", (page % 280) + 1, w),
                verse_key: VerseKey {
                    surah: 2,
                    ayah: (page % 280) + 1,
                },
                position: w,
                text: "ٱلْمُفْلِحُونَ".to_owned(),
                is_ayah_end: w == 9,
                page_number: page,
                line_number: ln,
            });
        }
        lines.push(MushafLine {
            page_number: page,
            line_number: ln,
            line_type: MushafLineType::Ayah,
            is_centered: false,
            surah_number: None,
            first_word_id: words.first().map(|w| w.id),
            last_word_id: words.last().map(|w| w.id),
            words,
        });
    }
    PageLayout {
        page_number: page,
        script,
        rewayah,
        juz_number: Some(((page - 1) / 20 + 1).min(30) as u8),
        hizb_number: Some(((page - 1) / 10 + 1).min(60) as u8),
        lines,
    }
}

#[test]
fn memory_tier_caps_and_ram_detection() {
    assert_eq!(MemoryTier::LowRam2Gb.max_pages(), 6);
    assert_eq!(MemoryTier::Standard4Gb.max_pages(), 12);
    assert_eq!(MemoryTier::Tablet.max_pages(), 24);

    assert_eq!(MemoryTier::from_ram_mb(2048), MemoryTier::LowRam2Gb);
    assert_eq!(MemoryTier::from_ram_mb(4096), MemoryTier::Standard4Gb);
    assert_eq!(MemoryTier::from_ram_mb(8192), MemoryTier::Tablet);
    assert!(BoundedMushafCache::with_capacity(0).is_err());
}

#[test]
fn prefetch_window_strictly_bounded_to_three_pages() {
    assert_eq!(prefetch_pages(1, 604), vec![1, 2]);
    assert_eq!(prefetch_pages(2, 604), vec![1, 2, 3]);
    assert_eq!(prefetch_pages(300, 604), vec![299, 300, 301]);
    assert_eq!(prefetch_pages(604, 604), vec![603, 604]);
    assert_eq!(prefetch_pages(1, 1), vec![1]);
    assert!(prefetch_pages(0, 604).is_empty());
    assert!(prefetch_pages(605, 604).is_empty());
    assert!(prefetch_pages(1, 0).is_empty());
}

#[test]
fn memory_pressure_retains_only_current_page_and_resets_bytes() {
    let mut cache = BoundedMushafCache::new(MemoryTier::LowRam2Gb);
    for p in 1..=6u16 {
        let key = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, p);
        cache.insert(
            key,
            make_synthetic_page(MushafScript::Madani1421, RewayahId::Hafs, p),
        );
    }
    let active_key = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, 3);
    cache.set_current_page(active_key);
    let bytes_before = cache.stats().estimated_bytes;
    assert_eq!(cache.stats().live_pages, 6);

    let evicted = cache.on_memory_pressure();
    assert_eq!(evicted, 5);
    let stats = cache.stats();
    assert_eq!(stats.live_pages, 1);
    assert_eq!(stats.evictions, 5);
    assert!(stats.estimated_bytes > 0 && stats.estimated_bytes < bytes_before / 3);

    // Active foreground page must still be a cache hit.
    assert!(cache.get(&active_key).is_some());
    assert_eq!(cache.stats().hits, 1);
    // Other pages must be evicted (misses).
    let evicted_key = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, 1);
    assert!(cache.get(&evicted_key).is_none());
    assert_eq!(cache.stats().misses, 1);
}

#[test]
fn stress_test_1000_page_turns_proves_bounded_live_pages_and_memory() {
    // Test all 3 device tiers across 1,000 simulated page turns (RN #482 proof).
    for tier in [
        MemoryTier::LowRam2Gb,
        MemoryTier::Standard4Gb,
        MemoryTier::Tablet,
    ] {
        let mut cache = BoundedMushafCache::new(tier);
        let cap = tier.max_pages();
        let single_page_bytes = estimate_page_layout_bytes(&make_synthetic_page(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            1,
        ));
        // Allow generous 25% slack for slight string capacity variation, still strictly O(cap).
        let max_allowed_bytes = single_page_bytes * cap + (single_page_bytes / 4) * cap;

        let mut peak_live_pages = 0usize;
        let mut peak_bytes = 0usize;
        let mut current_page = 1u16;

        for turn in 0..1000u32 {
            // Mix sequential reading, backward flipping, and large Juz jumps.
            current_page = match turn % 10 {
                0..=6 => (current_page % 604) + 1,
                7 => {
                    if current_page > 1 {
                        current_page - 1
                    } else {
                        604
                    }
                }
                _ => (((turn * 37) % 604) + 1) as u16,
            };

            let key = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, current_page);
            let loaded_page = cache
                .get_or_load(key, |k| {
                    Ok(make_synthetic_page(k.script, k.rewayah, k.page_number))
                })
                .expect("get_or_load succeeds");
            assert_eq!(loaded_page.page_number, current_page);

            cache
                .prefetch_window(key, |k| {
                    Ok(make_synthetic_page(k.script, k.rewayah, k.page_number))
                })
                .expect("prefetch_window succeeds");

            let stats = cache.stats();
            assert!(
                stats.live_pages <= cap,
                "turn {turn} ({tier:?}): live_pages {} exceeded cap {cap}",
                stats.live_pages
            );
            assert!(
                stats.estimated_bytes <= max_allowed_bytes,
                "turn {turn} ({tier:?}): estimated_bytes {} exceeded ceiling {max_allowed_bytes}",
                stats.estimated_bytes
            );

            peak_live_pages = peak_live_pages.max(stats.live_pages);
            peak_bytes = peak_bytes.max(stats.estimated_bytes);

            // Trigger simulated OS memory warning every 250 turns.
            if turn > 0 && turn % 250 == 0 {
                cache.on_memory_pressure();
                let after_pressure = cache.stats();
                assert_eq!(after_pressure.live_pages, 1);
                assert!(cache.contains(&key));
            }
        }

        let final_stats = cache.stats();
        assert_eq!(peak_live_pages, cap);
        assert!(peak_bytes <= max_allowed_bytes);
        assert!(final_stats.live_pages <= cap);
        assert!(
            final_stats.hits > 500,
            "sequential turns should benefit from prefetch hits"
        );
        assert!(
            final_stats.evictions > 500,
            "LRU must have evicted pages continuously"
        );
    }
}

#[test]
fn tier_resize_clear_and_script_rewayah_key_isolation() {
    let mut cache = BoundedMushafCache::new(MemoryTier::Standard4Gb);
    for p in 1..=10u16 {
        let k = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, p);
        cache.insert(
            k,
            make_synthetic_page(MushafScript::Madani1421, RewayahId::Hafs, p),
        );
    }
    assert_eq!(cache.stats().live_pages, 10);

    // Prefetch insert must NOT steal current_key.
    let current = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, 10);
    let neighbor = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, 11);
    cache.insert_prefetch(
        neighbor,
        make_synthetic_page(MushafScript::Madani1421, RewayahId::Hafs, 11),
    );
    assert_eq!(cache.current_key(), Some(current));

    // Shrinking from Standard4Gb (12) -> LowRam2Gb (6) evicts excess LRU pages immediately.
    cache.set_tier(MemoryTier::LowRam2Gb);
    assert_eq!(cache.capacity(), 6);
    assert_eq!(cache.stats().live_pages, 6);
    assert_eq!(cache.stats().evictions, 5);

    // Distinct (script, rewayah) keys on same page number do not collide.
    let warsh_p1 = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Warsh, 1);
    let indopak_p1 = PageCacheKey::new(MushafScript::IndoPak, RewayahId::Hafs, 1);
    cache.insert(
        warsh_p1,
        make_synthetic_page(MushafScript::Madani1421, RewayahId::Warsh, 1),
    );
    cache.insert(
        indopak_p1,
        make_synthetic_page(MushafScript::IndoPak, RewayahId::Hafs, 1),
    );
    assert_eq!(
        cache.get(&warsh_p1).expect("warsh p1").rewayah,
        RewayahId::Warsh
    );
    assert_eq!(
        cache.get(&indopak_p1).expect("indopak p1").script,
        MushafScript::IndoPak
    );

    cache.clear();
    assert_eq!(cache.stats().live_pages, 0);
    assert_eq!(cache.stats().estimated_bytes, 0);
    assert_eq!(cache.current_key(), None);
}
