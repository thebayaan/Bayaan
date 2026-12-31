//! Synthetic + real-asset tests for Multi-Translation, Multi-Tafseer, HTML sanitizer,
//! PR #589 20-language smart defaults, and System Playlists.

use std::collections::{BTreeMap, HashSet};
use std::path::PathBuf;

use bayaan_content::{
    AVAILABLE_TAFASEER, AVAILABLE_TRANSLATIONS, EditionInstallState, SYSTEM_PLAYLISTS,
    TafseerEditionMeta, TafseerEngine, TafseerSectionNode, TafseerSpanKind, TafseerVerseInput,
    TranslationEditionMeta, TranslationEngine, TranslationVerseInput, default_active_tafseer,
    default_active_translations, pending_recommended_downloads, recommended_content_for_language,
    sanitize_tafseer_html, strip_translation_markup,
};
use bayaan_models::{LanguageCode, TextDirection, VerseKey};

fn find_bayaan_data(rel_bayaan: &str) -> Option<PathBuf> {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let wt_root = manifest.parent()?.parent()?;
    let candidate = wt_root.parent()?.parent()?.join("Bayaan").join(rel_bayaan);
    // Files the React Native app no longer carries are kept in vendor-data/.
    [candidate, wt_root.join("vendor-data").join(rel_bayaan)]
        .into_iter()
        .find(|path| path.exists())
}

#[test]
fn recommended_content_covers_all_20_languages_and_arabic_needs_no_translation() {
    assert_eq!(AVAILABLE_TRANSLATIONS.len(), 117);
    assert_eq!(AVAILABLE_TAFASEER.len(), 20);
    assert_eq!(SYSTEM_PLAYLISTS.len(), 12);

    // Arabic: NO translation needed, recommends Arabic Tafsir Muyassar ("16")
    let ar = recommended_content_for_language(LanguageCode::Ar);
    assert!(!ar.needs_translation);
    assert_eq!(ar.translation_id, None);
    assert_eq!(ar.tafseer_id, Some("16"));

    let mut installed = HashSet::new();
    installed.insert("saheeh".to_owned());
    assert!(default_active_translations(LanguageCode::Ar, &installed).is_empty());

    // English: bundled "clear-quran" + "169", zero pending downloads
    let en_pending =
        pending_recommended_downloads(LanguageCode::En, &HashSet::new(), &HashSet::new());
    assert!(!en_pending.has_pending_downloads);
    assert_eq!(
        default_active_translations(LanguageCode::En, &HashSet::new()),
        vec!["clear-quran"]
    );

    // Urdu: recommends downloadable ur.jalandhry + tafseer 160
    let ur_pending =
        pending_recommended_downloads(LanguageCode::Ur, &HashSet::new(), &HashSet::new());
    assert!(ur_pending.has_pending_downloads);
    assert_eq!(
        ur_pending.translation.expect("ur trans").identifier,
        "ur.jalandhry"
    );
    assert_eq!(ur_pending.tafseer.expect("ur tafseer").identifier, "160");

    // Verify EVERY single non-null recommended ID across all 20 languages resolves in static catalog
    for lang in LanguageCode::ALL {
        let rec = recommended_content_for_language(lang);
        if let Some(tid) = rec.translation_id {
            assert!(
                tid == "saheeh"
                    || tid == "clear-quran"
                    || AVAILABLE_TRANSLATIONS.iter().any(|e| e.identifier == tid),
                "recommended translation '{tid}' for {:?} missing from catalog",
                lang
            );
        }
        if let Some(tfid) = rec.tafseer_id {
            assert!(
                AVAILABLE_TAFASEER.iter().any(|e| e.identifier == tfid),
                "recommended tafseer '{tfid}' for {:?} missing from catalog",
                lang
            );
        }
    }

    let mut installed_tf = HashSet::new();
    installed_tf.insert("169".to_owned());
    installed_tf.insert("16".to_owned());
    assert_eq!(
        default_active_tafseer(LanguageCode::Ar, &installed_tf).as_deref(),
        Some("16")
    );
}

#[test]
fn synthetic_multi_translation_engine_parallel_queries_and_fts5_search() {
    let engine = TranslationEngine::open_in_memory().expect("mem translation engine");

    // 1. Import Saheeh format with footnotes
    let saheeh_json = r#"{
        "1:1": {
            "t": "In the name of Allāh,<sup foot_note=\"226402\">1</sup> the Entirely Merciful, the Especially Merciful.<sup foot_note=\"226403\">2</sup>",
            "f": {"226402": "Allāh is the proper name of God.", "226403": "Two intensive forms of mercy."}
        },
        "1:2": {
            "t": "[All] praise is [due] to Allāh, Lord of the worlds"
        }
    }"#;
    assert_eq!(
        engine
            .import_saheeh_json_str(saheeh_json, 1000)
            .expect("saheeh"),
        2
    );

    // 2. Import Clear Quran format (0-indexed array)
    let clear_json = r#"{
        "translations": [
            {"resource_id": 131, "text": "In the Name of Allah—the Most Compassionate, Most Merciful."},
            {"resource_id": 131, "text": "All praise is for Allah—Lord of all worlds,<sup foot_note=76373>1</sup>"}
        ]
    }"#;
    assert_eq!(
        engine
            .import_clear_quran_json_str(clear_json, 1100)
            .expect("clear quran"),
        2
    );

    // 3. Import live AlQuran.cloud format (Urdu RTL — omitting direction to verify derivation!)
    let alquran_ur = r#"{
        "code": 200,
        "status": "OK",
        "data": {
            "edition": {
                "identifier": "ur.jalandhry",
                "language": "ur",
                "name": "جالندہری",
                "englishName": "Fateh Muhammad Jalandhry"
            },
            "surahs": [
                {
                    "number": 1,
                    "ayahs": [
                        {"number": 1, "numberInSurah": 1, "text": "شروع الله کا نام لے کر جو بڑا مہربان نہایت رحم والا ہے"},
                        {"number": 2, "numberInSurah": 2, "text": "سب طرح کی تعریف خدا ہی کو (سزاوار) ہے جو تمام مخلوقات کا پروردگار ہے"}
                    ]
                }
            ]
        }
    }"#;
    assert_eq!(
        engine
            .import_alquran_cloud_json_str(alquran_ur, 1200)
            .expect("alquran ur"),
        2
    );

    // Parallel multi-translation query preserves exact caller order & footnotes & RTL direction
    let k1_1 = VerseKey::new(1, 1).expect("1:1");
    let multi = engine
        .get_verse_translations(k1_1, &["saheeh", "clear-quran", "ur.jalandhry"])
        .expect("multi query");
    assert_eq!(multi.len(), 3);
    assert_eq!(multi[0].edition_id, "saheeh");
    assert_eq!(
        multi[0].text,
        "In the name of Allāh, the Entirely Merciful, the Especially Merciful."
    );
    assert_eq!(multi[0].footnotes.len(), 2);
    assert_eq!(multi[1].edition_id, "clear-quran");
    assert_eq!(multi[2].edition_id, "ur.jalandhry");
    assert_eq!(multi[2].direction, TextDirection::Rtl);

    // Full surah parallel batch query
    let surah1 = engine
        .get_surah_translations(1, &["saheeh", "clear-quran"])
        .expect("surah 1");
    assert_eq!(surah1.len(), 7);
    assert_eq!(surah1[0].translations.len(), 2);
    assert_eq!(surah1[1].translations.len(), 2);
    assert_eq!(
        surah1[1].translations[1].text,
        "All praise is for Allah—Lord of all worlds,"
    );

    // Catalog manifest: Urdu recommended edition pinned first with Installed state!
    let ur_catalog = engine.catalog(Some(LanguageCode::Ur)).expect("ur catalog");
    assert_eq!(ur_catalog.len(), 119);
    assert_eq!(ur_catalog[0].identifier, "ur.jalandhry");
    assert!(ur_catalog[0].is_recommended);
    assert_eq!(ur_catalog[0].install_state, EditionInstallState::Installed);

    // FTS5 full-text search across editions & scoped edition filter
    let hits = engine
        .search("Compassionate Merciful", None, None, 10, 0)
        .expect("fts search");
    assert_eq!(hits.len(), 1);
    assert_eq!(hits[0].edition_id, "clear-quran");
    assert_eq!(hits[0].verse_key, k1_1);

    let scoped = engine
        .search("worlds", Some(&["saheeh"]), Some(1), 10, 0)
        .expect("scoped fts");
    assert_eq!(scoped.len(), 1);
    assert_eq!(scoped[0].edition_id, "saheeh");
    assert_eq!(scoped[0].verse_key, VerseKey { surah: 1, ayah: 2 });

    // Strip markup helper test
    assert_eq!(
        strip_translation_markup(
            "Lord of all worlds,<sup foot_note=76373>1</sup>&nbsp;<b>Amen</b>"
        ),
        "Lord of all worlds, Amen"
    );

    // Delete translation removes both data and FTS index rows
    assert!(engine.delete_translation("clear-quran").expect("del"));
    assert!(
        engine
            .search("Compassionate", Some(&["clear-quran"]), None, 10, 0)
            .expect("empty after del")
            .is_empty()
    );
}

#[test]
fn synthetic_multi_tafseer_engine_html_sanitizer_and_group_fallback() {
    // 1. HTML sanitizer & semantic span parser (including security stripping of script/style)
    let dirty_html = r#"
        <style>.x{color:red}</style>
        <script>alert('xss')</script>
        <h1>Introduction to Al-Fatihah</h1>
        <h2>Virtue of the Opening</h2>
        <p><span class="blue">Abu Hurayrah</span> narrated that the Prophet said:
        <span class="red">It is the Mother of the Qur&#39;an</span> &amp;
        <span class="arabic qpc-hafs">ٱلْحَمْدُ لِلَّهِ</span>
        (<span class="reference">Bukhari 4474</span>).</p>
    "#;
    let sanitized = sanitize_tafseer_html(dirty_html);
    assert!(!sanitized.plain_text.contains("alert"));
    assert!(!sanitized.plain_text.contains("color:red"));
    assert!(sanitized.plain_text.contains("Mother of the Qur'an &"));
    assert_eq!(sanitized.sections.len(), 3);
    assert_eq!(
        sanitized.sections[0],
        TafseerSectionNode::Heading {
            level: 1,
            text: "Introduction to Al-Fatihah".to_owned(),
        }
    );
    if let TafseerSectionNode::Paragraph { ref spans } = sanitized.sections[2] {
        assert!(spans.iter().any(|s| s.kind == TafseerSpanKind::Narrator));
        assert!(spans.iter().any(|s| s.kind == TafseerSpanKind::Hadith));
        assert!(spans.iter().any(|s| s.kind == TafseerSpanKind::QuranQuote));
        assert!(spans.iter().any(|s| s.kind == TafseerSpanKind::Reference));
    } else {
        panic!("expected paragraph section at index 2");
    }

    // 2. Multi-Tafseer engine with compact JSON + Quran.com v4 grouped chapter response
    let engine = TafseerEngine::open_in_memory().expect("mem tafseer");

    let compact_169 = r#"[
        {"s": 1, "f": 1, "t": 1, "text": "<h2>Basmalah</h2><p>Starting with Allah's Name.</p>"},
        {"s": 2, "f": 1, "t": 5, "text": "<h2>Alif Lam Mim</h2><p>Guidance for the Muttaqin.</p>"}
    ]"#;
    let meta_169 = TafseerEditionMeta {
        identifier: "169".to_owned(),
        name: "Ibn Kathir (Abridged)".to_owned(),
        english_name: "Ibn Kathir (Abridged)".to_owned(),
        author_name: Some("Hafiz Ibn Kathir".to_owned()),
        language: "English".to_owned(),
        direction: TextDirection::Ltr,
    };
    assert_eq!(
        engine
            .import_compact_json_str(&meta_169, compact_169, 1000)
            .expect("import 169"),
        6 // 1:1 + 2:1..=2:5
    );

    // Quran.com v4 response where 2:2 has null text (inherits 2:1 group leader)
    let qf_chapter_json = r#"{
        "tafsirs": [
            {"resource_id": 16, "verse_key": "2:1", "text": "<p>الم: هذه الحروف للتنبيه على إعجاز القرآن.</p>"},
            {"resource_id": 16, "verse_key": "2:2", "text": null},
            {"resource_id": 16, "verse_key": "2:3", "text": ""}
        ]
    }"#;
    let parsed_16 = TafseerEngine::parse_quran_com_chapter_json(qf_chapter_json).expect("parse qf");
    assert_eq!(parsed_16.len(), 3);
    assert_eq!(parsed_16[2].from_ayah, Some(1));
    assert_eq!(parsed_16[2].to_ayah, Some(3));

    let meta_16 = TafseerEditionMeta {
        identifier: "16".to_owned(),
        name: "Tafsir Muyassar".to_owned(),
        english_name: "Tafsir Muyassar".to_owned(),
        author_name: Some("الميسر".to_owned()),
        language: "Arabic".to_owned(),
        direction: TextDirection::Rtl,
    };
    engine
        .save_tafseer_verses(&meta_16, &parsed_16, 1100)
        .expect("save 16");

    // Multi-tafseer query for 2:3 returns BOTH Ibn Kathir (group 2:1..5) AND Muyassar (group 2:1..3)!
    let multi = engine
        .get_verse_tafaseer(VerseKey::new(2, 3).expect("2:3"), &["169", "16"])
        .expect("multi tafseer");
    assert_eq!(multi.len(), 2);
    assert_eq!(multi[0].edition_id, "169");
    assert_eq!(multi[0].from_ayah, 1);
    assert_eq!(multi[0].to_ayah, 5);
    assert_eq!(multi[1].edition_id, "16");
    assert_eq!(multi[1].direction, TextDirection::Rtl);
    assert_eq!(multi[1].to_ayah, 3);

    // Fallback test: verse 2:4 not explicitly stored in Muyassar ("16") falls back to 2:1..3 group
    let fallback = engine
        .get_verse_tafseer(VerseKey::new(2, 4).expect("2:4"), "16")
        .expect("fallback")
        .expect("resolved");
    assert_eq!(fallback.group_verse_key, "2:1");

    // FTS5 search across tafaseer
    let hits = engine
        .search("Muttaqin", Some(&["169"]), 10, 0)
        .expect("search tafseer");
    assert_eq!(hits.len(), 1);
    assert_eq!(hits[0].group_verse_key, "2:1");

    // Save custom verse check for extra safety
    let _ = TranslationVerseInput {
        verse_key: VerseKey::new(1, 1).expect("1:1"),
        text: "test".to_owned(),
        footnotes: BTreeMap::new(),
    };
    let _ = TafseerVerseInput {
        verse_key: VerseKey::new(1, 1).expect("1:1"),
        text_html: "<p>test</p>".to_owned(),
        group_verse_key: None,
        from_ayah: None,
        to_ayah: None,
    };
    let _ = TranslationEditionMeta {
        identifier: "x".to_owned(),
        name: "x".to_owned(),
        english_name: "x".to_owned(),
        language: "en".to_owned(),
        direction: TextDirection::Ltr,
    };
}

#[test]
fn real_bayaan_bundled_translations_and_ibn_kathir_import_and_query() {
    let Some(saheeh_path) =
        find_bayaan_data("data/SaheehInternational.translation-with-footnote-tags.json")
    else {
        eprintln!("skipping real translations/tafseer test: Bayaan/data fixtures absent");
        return;
    };
    let clear_path = find_bayaan_data("data/clear-quran-translation.json");
    let ibn_kathir_path = find_bayaan_data("data/ibn-kathir-tafseer-compact.json");

    // Real Saheeh (6,236 verses) + Real Clear Quran (6,236 verses) + FTS5 search!
    let t_engine = TranslationEngine::open_in_memory().expect("t engine");
    let saheeh_count = t_engine
        .import_saheeh_json_file(&saheeh_path, 1700000000000)
        .expect("import real saheeh");
    assert_eq!(saheeh_count, 6236);

    if let Some(cp) = clear_path {
        let clear_count = t_engine
            .import_clear_quran_json_file(&cp, 1700000000000)
            .expect("import real clear quran");
        assert_eq!(clear_count, 6236);

        // Parallel query for Ayat al-Kursi (2:255)
        let kursi = t_engine
            .get_verse_translations(
                VerseKey::new(2, 255).expect("2:255"),
                &["saheeh", "clear-quran"],
            )
            .expect("kursi");
        assert_eq!(kursi.len(), 2);
        assert!(kursi[0].text.contains("Ever-Living"));
        assert!(kursi[1].text.contains("Ever-Living"));
    }

    // Real FTS5 search across 6,236+ verses finds Ayat al-Kursi immediately
    let fts_hits = t_engine
        .search("drowsiness sleep", Some(&["saheeh"]), None, 10, 0)
        .expect("fts kursi");
    assert!(fts_hits.iter().any(|h| h.verse_key
        == VerseKey {
            surah: 2,
            ayah: 255
        }));

    // Real Ibn Kathir compact JSON (1,895 groups -> ~6,231+ verses)
    if let Some(ik_path) = ibn_kathir_path {
        let tf_engine = TafseerEngine::open_in_memory().expect("tf engine");
        let ik_count = tf_engine
            .import_bundled_ibn_kathir_file(&ik_path, 1700000000000)
            .expect("import real ibn kathir");
        assert!(
            ik_count >= 6200,
            "expected >= 6200 expanded verses, got {ik_count}"
        );

        // @ai-start
        // The text of a group is stored once. Every verse of it still shows it, in its range.
        let source: Vec<serde_json::Value> =
            serde_json::from_str(&std::fs::read_to_string(&ik_path).expect("read ibn kathir"))
                .expect("parse ibn kathir");
        let mut checked = 0;
        for group in &source {
            let number =
                |key: &str| u16::try_from(group[key].as_u64().expect("number")).expect("u16");
            let (surah, from, to) = (number("s"), number("f"), number("t"));
            for ayah in from..=to {
                let shown = tf_engine
                    .get_verse_tafseer(VerseKey::new(surah, ayah).expect("verse"), "169")
                    .expect("read")
                    .expect("stored");
                assert_eq!(
                    group["text"].as_str(),
                    Some(shown.raw_html.as_str()),
                    "{surah}:{ayah}"
                );
                assert_eq!(
                    (shown.from_ayah, shown.to_ayah),
                    (from, to),
                    "{surah}:{ayah}"
                );
                checked += 1;
            }
        }
        assert_eq!(checked, ik_count);
        // @ai-end

        let fatihah = tf_engine
            .get_verse_tafseer(VerseKey::new(1, 1).expect("1:1"), "169")
            .expect("get 1:1")
            .expect("exists");
        assert!(!fatihah.sections.is_empty());
        assert!(!fatihah.plain_text.is_empty());
        assert!(!fatihah.plain_text.contains('<'));

        let kursi_tf = tf_engine
            .get_verse_tafseer(VerseKey::new(2, 255).expect("2:255"), "169")
            .expect("get 2:255")
            .expect("exists");
        assert!(
            kursi_tf.plain_text.to_lowercase().contains("kursi")
                || kursi_tf.plain_text.to_lowercase().contains("greatest")
        );
    }
}

#[test]
fn incremental_save_tafseer_chapter_is_non_destructive_and_updates_counts_accurately() {
    let engine = TafseerEngine::open_in_memory().expect("tafseer engine");
    let meta = TafseerEditionMeta {
        identifier: "169".into(),
        name: "Ibn Kathir (Abridged)".into(),
        english_name: "Ibn Kathir (Abridged)".into(),
        author_name: Some("Hafiz Ibn Kathir".into()),
        language: "English".into(),
        direction: bayaan_models::TextDirection::Ltr,
    };

    // Import Surah 1 incrementally
    let ch1_json = r#"{
        "tafsirs": [
            {"verse_key": "1:1", "text": "<p>Opening praise of Allah the Most Merciful</p>"},
            {"verse_key": "1:2", "text": "<p>All praise belongs to the Lord of all worlds</p>"}
        ]
    }"#;
    let n1 = engine
        .import_quran_com_chapter_json(&meta, 1, ch1_json, 1_000)
        .expect("import ch1");
    assert_eq!(n1, 2);

    // Import Surah 112 incrementally — MUST NOT wipe Surah 1!
    let ch112_json = r#"{
        "tafsirs": [
            {"verse_key": "112:1", "text": "<p>Say He is Allah the One and Only</p>"},
            {"verse_key": "112:2", "text": ""},
            {"verse_key": "112:3", "text": "<p>He neither begets nor is born</p>"}
        ]
    }"#;
    let n112 = engine
        .import_quran_com_chapter_json(&meta, 112, ch112_json, 2_000)
        .expect("import ch112");
    assert_eq!(n112, 3);
    assert_eq!(
        engine.installed_chapters("169").expect("chapters"),
        vec![1, 112]
    );

    // Both chapters readable & catalog reports exact accumulated verse_count = 5
    assert!(
        engine
            .get_verse_tafseer(VerseKey::new(1, 1).expect("1:1"), "169")
            .expect("get 1:1")
            .is_some()
    );
    let tf112_2 = engine
        .get_verse_tafseer(VerseKey::new(112, 2).expect("112:2"), "169")
        .expect("get 112:2")
        .expect("exists");
    assert_eq!(tf112_2.from_ayah, 1);
    assert_eq!(tf112_2.to_ayah, 2);

    let catalog = engine.catalog(None).expect("catalog");
    let ik_entry = catalog.iter().find(|e| e.identifier == "169").expect("169");
    assert_eq!(ik_entry.verse_count, 5);

    // Re-importing Surah 1 with 3 verses updates ONLY Surah 1 (total verse_count = 6)
    let ch1_updated = r#"{
        "tafsirs": [
            {"verse_key": "1:1", "text": "<p>Updated Fatiha commentary</p>"},
            {"verse_key": "1:2", "text": "<p>Lord of the worlds updated</p>"},
            {"verse_key": "1:3", "text": "<p>The Entirely Merciful</p>"}
        ]
    }"#;
    assert_eq!(
        engine
            .import_quran_com_chapter_json(&meta, 1, ch1_updated, 3_000)
            .expect("re-import ch1"),
        3
    );
    let catalog2 = engine.catalog(None).expect("catalog 2");
    let ik_entry2 = catalog2
        .iter()
        .find(|e| e.identifier == "169")
        .expect("169");
    assert_eq!(ik_entry2.verse_count, 6);

    // FTS5 index reflects updated Surah 1 and preserved Surah 112
    assert!(
        engine
            .search("Updated Fatiha", Some(&["169"]), 10, 0)
            .expect("fts ch1")
            .iter()
            .any(|h| h.surah_number == 1)
    );
    assert!(
        engine
            .search("begets", Some(&["169"]), 10, 0)
            .expect("fts ch112")
            .iter()
            .any(|h| h.surah_number == 112)
    );

    // Mismatched surah in verses is rejected cleanly
    assert!(
        engine
            .save_tafseer_chapter(
                &meta,
                2,
                &[bayaan_content::TafseerVerseInput {
                    verse_key: VerseKey::new(3, 1).expect("3:1"),
                    text_html: "<p>wrong surah</p>".into(),
                    group_verse_key: None,
                    from_ayah: None,
                    to_ayah: None,
                }],
                4_000
            )
            .is_err()
    );
}
