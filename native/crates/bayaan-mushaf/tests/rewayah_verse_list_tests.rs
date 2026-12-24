// @ai-generated
//! Verse-list rows and word tokens of the non-Hafs rewayat, over the bundled data.

use std::path::PathBuf;

use bayaan_models::{MushafScript, NumberingSystem, RewayahId};
use bayaan_mushaf::{MemoryTier, MushafEngine, TajweedConfig};

const SCRIPT: MushafScript = MushafScript::Madani1421;

fn open_engine() -> Option<MushafEngine> {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../assets-linked/mushaf");
    dir.is_dir()
        .then(|| MushafEngine::open_assets_dir(&dir, MemoryTier::Standard4Gb).expect("open engine"))
}

fn page_rows(
    engine: &MushafEngine,
    rewayah: RewayahId,
    page: u16,
) -> bayaan_mushaf::ReadingPageProjection {
    engine
        .project_page_verses(
            SCRIPT,
            rewayah,
            page,
            &TajweedConfig::disabled(),
            NumberingSystem::Arab,
            &[],
        )
        .expect("project page")
}

#[test]
fn verse_crossing_a_page_is_one_whole_row_on_both_pages() {
    let Some(engine) = open_engine() else {
        return;
    };
    let before = page_rows(&engine, RewayahId::Warsh, 354);
    let after = page_rows(&engine, RewayahId::Warsh, 355);
    let row = before.row("24:36").expect("row on page 354");
    assert_eq!(Some(row), after.row("24:36"));
    assert_eq!(row.hafs_keys, ["24:36", "24:37"]);
    assert_eq!(row.verse_key.as_key_string(), "24:36");
    assert_eq!(row.ayah_medallion.as_ref().map(|m| m.ayah_number), Some(36));
    assert_eq!((row.page_number, row.end_page_number), (354, 355));
    assert!(!row.is_partial_start && !row.is_partial_end);

    // The neighbour completes rows; it adds none.
    assert_eq!(
        before.verses().last().map(|v| &v.row_key),
        Some(&row.row_key)
    );
    assert_eq!(
        after.verses().next().map(|v| &v.row_key),
        Some(&row.row_key)
    );

    let range = engine
        .project_page_range_verses(
            SCRIPT,
            RewayahId::Warsh,
            354,
            355,
            &TajweedConfig::disabled(),
            NumberingSystem::Arab,
            &[],
            || false,
        )
        .expect("project range");
    assert_eq!(range, [before, after]);
}

#[test]
fn page_rows_equal_the_rows_of_the_whole_surah() {
    let Some(engine) = open_engine() else {
        return;
    };
    let surah_pages: [(u16, &[u16]); 5] = [
        (2, &[34, 35]),
        (4, &[85, 86]),
        (14, &[258, 259]),
        (20, &[317, 318]),
        (24, &[354, 355, 356]),
    ];
    for rewayah in RewayahId::ALL {
        let mut crossing = 0;
        for (surah, pages) in surah_pages {
            let whole = engine
                .project_surah_verses(
                    SCRIPT,
                    rewayah,
                    surah,
                    &TajweedConfig::disabled(),
                    NumberingSystem::Arab,
                    &[],
                )
                .expect("project surah");
            for &page in pages {
                for row in page_rows(&engine, rewayah, page).verses() {
                    if row.verse_key.surah != surah {
                        continue;
                    }
                    let expected = whole.verses.iter().find(|v| v.row_key == row.row_key);
                    assert_eq!(Some(row), expected, "{rewayah:?} p.{page} {}", row.row_key);
                    if row.page_number < row.end_page_number {
                        crossing += 1;
                    }
                }
            }
        }
        let expected_crossing = match rewayah {
            RewayahId::Hafs | RewayahId::Shubah => 0,
            RewayahId::Duri | RewayahId::Susi => 5,
            _ => 4,
        };
        assert_eq!(crossing, expected_crossing * 2, "{rewayah:?}");
    }
}

#[test]
fn word_with_an_inline_marker_is_not_a_marker_token() {
    let Some(engine) = open_engine() else {
        return;
    };
    for script in [MushafScript::Madani1421, MushafScript::Madani1441] {
        for (rewayah, inline_count) in [(RewayahId::Warsh, 59), (RewayahId::Bazzi, 67)] {
            let mut inline = 0;
            for page in 1..=604 {
                let layout = engine.get_page(script, rewayah, page).expect("page");
                for word in layout.lines.iter().flat_map(|l| &l.words) {
                    let bare_marker = word.text.trim().starts_with('\u{06DD}');
                    assert_eq!(
                        word.is_ayah_end, bare_marker,
                        "{rewayah:?} {}",
                        word.location
                    );
                    if !bare_marker && word.text.contains('\u{06DD}') {
                        inline += 1;
                    }
                }
            }
            assert_eq!(inline, inline_count, "{script:?} {rewayah:?}");
        }
    }

    // The verse list and the page chrome still find the marker of a split verse.
    let page = page_rows(&engine, RewayahId::Warsh, 1);
    let split = page.row("1:6").expect("Warsh 1:6");
    assert_eq!(
        split.ayah_medallion.as_ref().map(|m| m.ayah_number),
        Some(6)
    );
    assert!(!split.arabic_text.contains('\u{06DD}'));
    let layout = engine
        .get_page(SCRIPT, RewayahId::Warsh, 1)
        .expect("Warsh page 1");
    let decorations = bayaan_mushaf::extract_page_decorations(&layout, None, NumberingSystem::Arab);
    assert_eq!(decorations.ayah_medallions.len(), 7);
}
