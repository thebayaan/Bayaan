//! Rewayah verse-unit derivation and anchors.

#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

use bayaan_models::{MushafScript, RewayahId};

#[test]
fn rewayah_verse_units_handle_unnumbered_basmala_splits_merges_and_anchors() {
    use bayaan_quran::{
        ParsedAnchorKey, RewayahVerseUnits, StoredVerseRef, UnitKey, VerseUnitSlot,
        format_anchor_key, format_unit_range_label, is_script_compatible_with_rewayah,
        parse_anchor_key, parse_unit_key, parse_verse_marker, rewayah_counts_fatihah_basmala,
        shared_translation_note,
    };

    assert_eq!(parse_verse_marker("\u{06DD}\u{0661}\u{0662}"), Some(12));
    assert_eq!(parse_verse_marker("\u{06DD}\u{06F7}"), Some(7));
    assert_eq!(parse_verse_marker("\u{06DD}\u{0661}\u{06F2}"), None); // mixed scripts
    assert_eq!(parse_verse_marker("abc"), None);

    assert_eq!(parse_unit_key("1:7"), Some(UnitKey { surah: 1, ayah: 7 }));
    assert_eq!(parse_unit_key("115:1"), None);
    assert_eq!(
        parse_anchor_key("1:7"),
        Some(ParsedAnchorKey {
            surah: 1,
            ayah: 7,
            word: 1,
            has_word: false
        })
    );
    assert_eq!(
        parse_anchor_key("1:7:5"),
        Some(ParsedAnchorKey {
            surah: 1,
            ayah: 7,
            word: 5,
            has_word: true
        })
    );
    assert_eq!(format_anchor_key("1:7", 1, true), "1:7");
    assert_eq!(format_anchor_key("1:7", 1, false), "1:7:1");
    assert_eq!(format_anchor_key("1:7", 5, false), "1:7:5");
    assert_eq!(format_unit_range_label(2, 255, 2, 255), "2:255");
    assert_eq!(format_unit_range_label(2, 255, 2, 257), "2:255-257");
    assert_eq!(format_unit_range_label(2, 286, 3, 2), "2:286 - 3:2");
    assert!(rewayah_counts_fatihah_basmala(RewayahId::Hafs));
    assert!(!rewayah_counts_fatihah_basmala(RewayahId::Warsh));
    assert!(is_script_compatible_with_rewayah(
        RewayahId::Warsh,
        MushafScript::Madani1421
    ));
    assert!(!is_script_compatible_with_rewayah(
        RewayahId::Warsh,
        MushafScript::IndoPak
    ));

    // Simulate Warsh Al-Fatihah (P10 unnumbered Basmala + split Hafs 1:7 -> Warsh 1:6 & 1:7)
    // plus Surah 2 merged Hafs 2:1 + 2:2 -> Warsh 2:1.
    let warsh_slots = vec![
        // Hafs 1:1 unnumbered Basmala (marker slot blank)
        VerseUnitSlot {
            id: 1,
            surah: 1,
            ayah: 1,
            word: 1,
            text: "بِسْمِ".into(),
        },
        VerseUnitSlot {
            id: 2,
            surah: 1,
            ayah: 1,
            word: 2,
            text: "ٱللَّهِ".into(),
        },
        VerseUnitSlot {
            id: 3,
            surah: 1,
            ayah: 1,
            word: 3,
            text: String::new(),
        },
        // Hafs 1:2 -> Warsh 1:1
        VerseUnitSlot {
            id: 4,
            surah: 1,
            ayah: 2,
            word: 1,
            text: "ٱلْحَمْدُ".into(),
        },
        VerseUnitSlot {
            id: 5,
            surah: 1,
            ayah: 2,
            word: 2,
            text: "\u{06DD}\u{0661}".into(),
        },
        // Hafs 1:3 -> Warsh 1:2 (split Hafs 1:3 into Warsh 1:2 & 1:3 via inline marker)
        VerseUnitSlot {
            id: 6,
            surah: 1,
            ayah: 3,
            word: 1,
            text: "صِرَٰطَ".into(),
        },
        VerseUnitSlot {
            id: 7,
            surah: 1,
            ayah: 3,
            word: 2,
            text: "عَلَيْهِمْ \u{06DD}\u{0662}".into(),
        },
        VerseUnitSlot {
            id: 8,
            surah: 1,
            ayah: 3,
            word: 3,
            text: "غَيْرِ".into(),
        },
        VerseUnitSlot {
            id: 9,
            surah: 1,
            ayah: 3,
            word: 4,
            text: "\u{06DD}\u{0663}".into(),
        },
        // Surah 2: Hafs 2:1 + 2:2 merged into Warsh 2:1
        VerseUnitSlot {
            id: 10,
            surah: 2,
            ayah: 1,
            word: 1,
            text: "الٓمٓ".into(),
        },
        VerseUnitSlot {
            id: 11,
            surah: 2,
            ayah: 1,
            word: 2,
            text: String::new(),
        },
        VerseUnitSlot {
            id: 12,
            surah: 2,
            ayah: 2,
            word: 1,
            text: "ذَٰلِكَ".into(),
        },
        VerseUnitSlot {
            id: 13,
            surah: 2,
            ayah: 2,
            word: 2,
            text: "\u{06DD}\u{0661}".into(),
        },
    ];

    let units = match RewayahVerseUnits::build(RewayahId::Warsh, &warsh_slots, "warsh-test") {
        Ok(u) => u,
        Err(err) => panic!("build failed: {err}"),
    };

    assert_eq!(units.surahs(), vec![1, 2]);
    assert_eq!(units.verse_count(1), 3);
    assert_eq!(units.verse_count(2), 1);

    // P10 unnumbered Basmala (word IDs 1..=3) belongs to no unit.
    assert!(units.is_unnumbered_word_id(1));
    assert!(units.is_unnumbered_word_id(3));
    assert!(!units.is_unnumbered_word_id(4));
    assert!(units.unit_for_word_id(2).is_none());
    assert_eq!(
        units.unit_at_or_after_word_id(2).map(|u| u.key.as_str()),
        Some("1:1")
    );

    // Split Hafs 1:3 -> Warsh 1:2 ("1:3:1") and Warsh 1:3 ("1:3:3").
    let w12 = match units.unit_by_key("1:2") {
        Some(u) => u,
        None => panic!("missing 1:2"),
    };
    let w13 = match units.unit_by_key("1:3") {
        Some(u) => u,
        None => panic!("missing 1:3"),
    };
    let a12 = match units.hafs_anchor(w12) {
        Ok(a) => a,
        Err(err) => panic!("{err}"),
    };
    let a13 = match units.hafs_anchor(w13) {
        Ok(a) => a,
        Err(err) => panic!("{err}"),
    };
    assert_eq!(a12.key, "1:3:1");
    assert_eq!(a13.key, "1:3:3");

    // Stored bare "1:3" marks both Warsh 1:2 and 1:3; "1:3:3" marks only Warsh 1:3.
    assert_eq!(
        units
            .units_for_stored_key("1:3")
            .iter()
            .map(|u| u.key.as_str())
            .collect::<Vec<_>>(),
        vec!["1:2", "1:3"]
    );
    assert_eq!(
        units
            .units_for_stored_key("1:3:3")
            .iter()
            .map(|u| u.key.as_str())
            .collect::<Vec<_>>(),
        vec!["1:3"]
    );

    // Translation ownership on split Hafs 1:3.
    let parts_12 = match units.translation_parts(w12) {
        Ok(p) => p,
        Err(err) => panic!("{err}"),
    };
    let parts_13 = match units.translation_parts(w13) {
        Ok(p) => p,
        Err(err) => panic!("{err}"),
    };
    assert_eq!(parts_12.len(), 1);
    assert!(parts_12[0].shared);
    assert!(parts_12[0].owned_here);
    assert_eq!(parts_12[0].shared_with, vec!["1:2", "1:3"]);
    assert!(!parts_13[0].owned_here);
    assert_eq!(
        shared_translation_note(&parts_12[0], RewayahId::Warsh),
        "Translation of all of Hafs 1:3, which Warsh divides between verses 1:2 and 1:3."
    );

    // Merged Hafs 2:1 + 2:2 -> Warsh 2:1 ("2:1")
    let w21 = match units.unit_by_key("2:1") {
        Some(u) => u,
        None => panic!("missing 2:1"),
    };
    assert_eq!(w21.hafs_keys, vec!["2:1", "2:2"]);
    let a21 = match units.hafs_anchor(w21) {
        Ok(a) => a,
        Err(err) => panic!("{err}"),
    };
    assert_eq!(a21.key, "2:1");
    assert_eq!(
        units.map_hafs_keys_to_unit_keys(&["1:3", "2:2"]),
        vec!["1:2", "1:3", "2:1"]
    );

    // Stored Hafs row resolves cleanly onto Warsh display units.
    let resolved = units.units_for_stored_verse(
        StoredVerseRef {
            verse_key: "1:3",
            rewayah_id: Some(RewayahId::Hafs),
        },
        None,
    );
    assert!(resolved.exact);
    assert_eq!(
        resolved
            .units
            .iter()
            .map(|u| u.key.as_str())
            .collect::<Vec<_>>(),
        vec!["1:2", "1:3"]
    );
}
