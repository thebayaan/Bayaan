// @ai-generated
//! Reciter search by the Arabic rewayah label, and name-list search.

use std::path::PathBuf;

use bayaan_db::search::{ReciterSearchDoc, ReciterSearchIndex, ReciterSearchRewayah, rank_names};

/// Registry name of every single rewayah and its id in `content:rewayah.short`
/// (`data/rewayat.ts`, `services/rewayah/RewayahIdentity.ts`).
const REWAYAT: [(&str, &str); 20] = [
    ("Hafs A'n Assem", "hafs"),
    ("Shu'bah A'n Assem", "shubah"),
    ("Albizi A'n Ibn Katheer", "al-bazzi"),
    ("Qunbol A'n Ibn Katheer", "qunbul"),
    ("Warsh A'n Nafi'", "warsh"),
    ("Qalon A'n Nafi'", "qalun"),
    ("Aldori A'n Abi Amr", "al-duri-abi-amr"),
    ("Assosi A'n Abi Amr", "al-susi"),
    ("Hesham A'n Ibn Amer", "hisham"),
    ("Ibn Thakwan A'n Ibn Amer", "ibn-dhakwan"),
    ("Khalaf A'n Hamzah", "khalaf-an-hamzah"),
    ("Khallad A'n Hamzah", "khallad"),
    ("AlDorai A'n Al-Kisa'ai", "al-duri-al-kisai"),
    ("Abu Al-Harith A'n Al-Kisa'i", "abu-al-harith"),
    ("Ibn Jammaz A'n Abi Ja'far", "ibn-jammaz"),
    ("Ibn Wardan A'n Abi Ja'far", "ibn-wardan"),
    ("Rawh A'n Ya'qub", "rawh"),
    ("Ruwais A'n Ya'qub", "ruwais"),
    ("Idris A'n Khalaf Al-Bazzar", "idris"),
    ("Ishaq A'n Khalaf Al-Bazzar", "ishaq"),
];

fn doc(id: &str, name: &str, name_arabic: &str, rewayah: &str) -> ReciterSearchDoc {
    ReciterSearchDoc {
        id: id.to_owned(),
        name: name.to_owned(),
        name_arabic: Some(name_arabic.to_owned()),
        rewayat: vec![ReciterSearchRewayah {
            raw_name: rewayah.to_owned(),
            style: "murattal".to_owned(),
        }],
    }
}

fn ranked(index: &ReciterSearchIndex, query: &str) -> Result<Vec<String>, String> {
    index
        .rank(query, None, None)
        .map(|hits| hits.into_iter().map(|hit| hit.item).collect())
        .map_err(|e| format!("rank {query}: {e}"))
}

#[test]
fn arabic_rewayah_label_finds_its_reciters() -> Result<(), String> {
    let index = ReciterSearchIndex::new(&[
        doc(
            "a",
            "Reader One",
            "القارئ الأول",
            "Warsh A'n Nafi' Men Tariq Alazraq",
        ),
        doc("b", "Reader Two", "القارئ الثاني", "Hafs A'n Assem"),
        doc(
            "c",
            "Reader Three",
            "القارئ الثالث",
            "Rowis and Rawh A'n Yakoob Al Hadrami",
        ),
    ]);
    assert_eq!(ranked(&index, "ورش")?, ["a"]);
    assert_eq!(ranked(&index, "حفص")?, ["b"]);
    assert_eq!(ranked(&index, "warsh")?, ["a"]);
    assert_eq!(ranked(&index, "hafs")?, ["b"]);
    // A combined recording has no short label in either language.
    assert!(ranked(&index, "رويس")?.is_empty());
    Ok(())
}

#[test]
fn every_arabic_label_in_the_locale_file_is_searchable() -> Result<(), String> {
    let path =
        PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../i18n/locales/ar/content.json");
    if !path.is_file() {
        return Ok(());
    }
    let raw = std::fs::read_to_string(&path).map_err(|e| e.to_string())?;
    let locale: serde_json::Value = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
    let labels = locale["rewayah"]["short"]
        .as_object()
        .ok_or("rewayah.short is missing")?;
    assert_eq!(labels.len(), REWAYAT.len());

    for (raw_name, id) in REWAYAT {
        let label = labels[id].as_str().ok_or(format!("no label for {id}"))?;
        let index = ReciterSearchIndex::new(&[doc(id, "Zyx", "ظظظ", raw_name)]);
        let hits = index
            .rank(label, None, None)
            .map_err(|e| format!("rank {label}: {e}"))?;
        // Full match on the 0.6-weight label field.
        assert_eq!(
            hits.first().map(|h| h.score),
            Some(60.0),
            "{raw_name}: {label}"
        );
    }
    Ok(())
}

#[test]
fn rank_names_folds_arabic_and_tolerates_typos() -> Result<(), String> {
    let rank = |names: &[&str], query: &str| {
        let names: Vec<String> = names.iter().map(|n| (*n).to_owned()).collect();
        rank_names(&names, query, Some(3), None).map_err(|e| e.to_string())
    };
    let names = ["أحمد", "Mohammed Ali", "Yusuf"];
    assert_eq!(rank(&names, "احمد")?, [0]);
    assert_eq!(rank(&names, "Mohamed")?, [1]);
    assert_eq!(rank(&names, "yusuf")?, [2]);
    // "احمد" typed on the English layout.
    assert_eq!(rank(&names, "hpl]")?, [0]);
    assert!(rank(&names, "  ")?.is_empty());
    assert_eq!(
        rank(&["Ali One", "Ali Two", "Ali Three", "Ali Four"], "ali")?,
        [0, 1, 2]
    );
    Ok(())
}
