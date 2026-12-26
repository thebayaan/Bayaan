// @ai-generated
//! Synthetic asset databases.

use super::*;

pub(super) fn create_synthetic_timestamps_db(path: &std::path::Path) {
    let conn = Connection::open(path).expect("create timestamps.db");
    conn.execute_batch(
        "CREATE TABLE timestamp_meta (
            rewayat_id TEXT PRIMARY KEY,
            slug TEXT NOT NULL,
            source TEXT NOT NULL,
            audio_source TEXT NOT NULL,
            version INTEGER NOT NULL,
            total_ayahs INTEGER NOT NULL,
            has_word_segments INTEGER NOT NULL,
            audio_url_pattern TEXT,
            url_padding TEXT NOT NULL
         );
         CREATE TABLE ayah_timestamps (
            rewayat_id TEXT NOT NULL,
            surah_number INTEGER NOT NULL,
            ayah_number INTEGER NOT NULL,
            timestamp_from INTEGER NOT NULL,
            timestamp_to INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL,
            PRIMARY KEY (rewayat_id, surah_number, ayah_number)
         );
         INSERT INTO timestamp_meta VALUES ('hafs-1', 'alafasy', 'qdc', 'r2', 2, 12, 0, NULL, '3');",
    )
    .expect("timestamps schema");

    // Surah 1: 7 ayahs (0..35_000 ms)
    for ayah in 1..=7u16 {
        let from = i64::from(ayah - 1) * 5_000;
        let to = i64::from(ayah) * 5_000;
        conn.execute(
            "INSERT INTO ayah_timestamps VALUES ('hafs-1', 1, ?1, ?2, ?3, 5000)",
            (i64::from(ayah), from, to),
        )
        .expect("insert s1 timing");
    }
    // Surah 2: 5 ayahs (0..25_000 ms)
    for ayah in 1..=5u16 {
        let from = i64::from(ayah - 1) * 5_000;
        let to = i64::from(ayah) * 5_000;
        conn.execute(
            "INSERT INTO ayah_timestamps VALUES ('hafs-1', 2, ?1, ?2, ?3, 5000)",
            (i64::from(ayah), from, to),
        )
        .expect("insert s2 timing");
    }
}

pub(super) fn create_synthetic_mushaf_dir(mushaf_dir: &std::path::Path) {
    let dk_dir = mushaf_dir.join("digitalkhatt");
    std::fs::create_dir_all(&dk_dir).expect("mkdir digitalkhatt");

    let layout_conn =
        Connection::open(dk_dir.join("digital-khatt-15-lines.db")).expect("layout db");
    layout_conn
        .execute_batch(
            "CREATE TABLE info (name TEXT, value TEXT);
             CREATE TABLE pages (
                page_number INTEGER,
                line_number INTEGER,
                line_type TEXT,
                is_centered INTEGER,
                first_word_id INTEGER,
                last_word_id INTEGER,
                surah_number INTEGER
             );",
        )
        .expect("layout schema");

    let hafs_words_path = dk_dir.join(RewayahId::Hafs.words_db_filename());
    let words_conn = Connection::open(&hafs_words_path).expect("words db");
    words_conn
        .execute_batch(
            "CREATE TABLE words (
                id INTEGER PRIMARY KEY,
                location TEXT,
                surah INTEGER,
                ayah INTEGER,
                word INTEGER,
                text TEXT
             );",
        )
        .expect("words schema");

    // Populate 4 pages: page 1 (Fatiha 1:1..1:7), pages 2..4 (Baqarah 2:1..2:3)
    let fatiha_words: [(u16, u16, &str); 14] = [
        (1, 1, "بِسْمِ"),
        (1, 2, "ٱللَّهِ"),
        (1, 3, "ٱلرَّحْمَٰنِ"),
        (1, 4, "ٱلرَّحِيمِ"),
        (1, 5, "۝١"),
        (2, 1, "ٱلْحَمْدُ"),
        (2, 2, "لِلَّهِ"),
        (2, 3, "۝٢"),
        (3, 1, "ٱلرَّحْمَٰنِ"),
        (3, 2, "۝٣"),
        (4, 1, "مَٰلِكِ"),
        (4, 2, "۝٤"),
        (5, 1, "إِيَّاكَ"),
        (5, 2, "۝٥"),
    ];
    let mut id = 1u32;
    for (ayah, pos, txt) in fatiha_words {
        words_conn
            .execute(
                "INSERT INTO words VALUES (?1, ?2, 1, ?3, ?4, ?5)",
                (
                    id,
                    format!("1:{ayah}:{pos}"),
                    i64::from(ayah),
                    i64::from(pos),
                    txt,
                ),
            )
            .expect("insert word");
        id += 1;
    }
    // Remaining 2 verses of Fatiha (1:6, 1:7) so surah 1 has all 7 verses
    for (ayah, txt, mark) in [(6u16, "ٱهْدِنَا", "۝٦"), (7u16, "صِرَٰطَ", "۝٧")]
    {
        words_conn
            .execute(
                "INSERT INTO words VALUES (?1, ?2, 1, ?3, 1, ?4)",
                (id, format!("1:{ayah}:1"), i64::from(ayah), txt),
            )
            .expect("insert w1");
        id += 1;
        words_conn
            .execute(
                "INSERT INTO words VALUES (?1, ?2, 1, ?3, 2, ?4)",
                (id, format!("1:{ayah}:2"), i64::from(ayah), mark),
            )
            .expect("insert w2");
        id += 1;
    }
    let page1_last_id = id - 1;

    layout_conn
        .execute(
            "INSERT INTO pages VALUES (1, 1, 'surah_name', 1, NULL, NULL, 1)",
            [],
        )
        .expect("p1 banner");
    layout_conn
        .execute(
            "INSERT INTO pages VALUES (1, 2, 'ayah', 1, 1, ?1, 1)",
            [page1_last_id],
        )
        .expect("p1 ayah line");

    // Pages 2, 3, 4 each have one verse from Surah 2
    for page in 2..=4u16 {
        let ayah = page - 1;
        let first_id = id;
        words_conn
            .execute(
                "INSERT INTO words VALUES (?1, ?2, 2, ?3, 1, 'الٓمٓ')",
                (id, format!("2:{ayah}:1"), i64::from(ayah)),
            )
            .expect("insert p2..4 word");
        id += 1;
        words_conn
            .execute(
                "INSERT INTO words VALUES (?1, ?2, 2, ?3, 2, ?4)",
                (
                    id,
                    format!("2:{ayah}:2"),
                    i64::from(ayah),
                    format!("۝{ayah}"),
                ),
            )
            .expect("insert p2..4 end");
        let last_id = id;
        id += 1;
        layout_conn
            .execute(
                "INSERT INTO pages VALUES (?1, 1, 'ayah', 0, ?2, ?3, 2)",
                (i64::from(page), first_id, last_id),
            )
            .expect("insert page line");
    }
    drop(words_conn);
    std::fs::copy(
        &hafs_words_path,
        dk_dir.join(RewayahId::Warsh.words_db_filename()),
    )
    .expect("copy warsh words db");
}

pub(super) fn create_synthetic_assets_dir(root: &std::path::Path) {
    let db_dir = root.join("databases");
    let data_dir = root.join("data");
    std::fs::create_dir_all(&db_dir).expect("mkdir databases");
    std::fs::create_dir_all(&data_dir).expect("mkdir data");

    create_synthetic_mushaf_dir(&db_dir.join("mushaf"));
    create_synthetic_timestamps_db(&db_dir.join("timestamps.db"));

    std::fs::write(
        data_dir.join("qcf-pages.json"),
        r#"{
          "pages": {
            "1": [
              {"line_number": 1, "line_type": "surah_name", "is_centered": true, "surah_number": 1, "words": []},
              {"line_number": 2, "line_type": "ayah", "is_centered": true, "surah_number": 1, "words": [
                {"id": 1, "surah": 1, "ayah": 1, "position": 1, "glyph": "\uFC01", "is_ayah_end": false},
                {"id": 2, "surah": 1, "ayah": 1, "position": 2, "glyph": "\uFC02", "is_ayah_end": true}
              ]}
            ]
          }
        }"#,
    )
    .expect("write qcf-pages.json");

    std::fs::write(
        data_dir.join("adhkar.json"),
        r#"{
          "categories": [
            {"id": "27", "title": "Words of remembrance for morning and evening", "broad_tags": ["Morning", "Evening"], "dhikr_count": 1}
          ],
          "adhkar": [
            {"id": "dhikr-1", "category_id": "27", "arabic": "سُبْحَانَ اللَّهِ", "translation": "Glory be to Allah", "repeat_count": 33, "order_index": 0}
          ],
          "super_category_dhikr_ids": {
            "morning-adhkar": ["dhikr-1"],
            "evening-adhkar": ["dhikr-1"]
          },
          "super_category_audio_overrides": {}
        }"#,
    )
    .expect("write adhkar.json");

    std::fs::write(
        data_dir.join("reciters-fallback.json"),
        r#"[
          {
            "id": "alafasy",
            "name": "Mishary Alafasi",
            "name_arabic": "مشاري العفاسي",
            "slug": "mishary-alafasy",
            "rewayat": [
              {
                "id": "hafs-1",
                "name": "Hafs A'n Assem",
                "style": "murattal",
                "server": "https://server8.mp3quran.net/afs",
                "surah_total": 114,
                "surah_list": [1, 2, 18, 67, 114]
              }
            ]
          }
        ]"#,
    )
    .expect("write reciters-fallback.json");
}

pub(super) fn create_synthetic_search_db_file(path: &Path) {
    use bayaan_db::{QuranPosting, encode_postings, pack_posting};

    let conn = Connection::open(path).expect("create search db");
    conn.execute_batch(
        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
         CREATE TABLE forms (form TEXT PRIMARY KEY, postings TEXT NOT NULL, whole INTEGER NOT NULL) WITHOUT ROWID;
         CREATE TABLE roots (id INTEGER PRIMARY KEY, root TEXT NOT NULL UNIQUE, words INTEGER NOT NULL, ayahs INTEGER NOT NULL);
         CREATE TABLE lemmas (id INTEGER PRIMARY KEY, root_id INTEGER NOT NULL, lemma TEXT, words INTEGER NOT NULL, ayahs INTEGER NOT NULL, postings TEXT NOT NULL);
         INSERT INTO meta VALUES ('format','2'),('normalizer','3'),('complete','1'),('verses','6236'),('words','2'),('forms','2'),('roots','1'),('lemmas','1');",
    )
    .expect("search schema");

    let p1 = pack_posting(QuranPosting {
        verse_index: 0,
        position: 1,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("pack p1");
    let p2 = pack_posting(QuranPosting {
        verse_index: 0,
        position: 2,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("pack p2");

    conn.execute(
        "INSERT INTO forms VALUES ('بسم', ?1, 0)",
        [encode_postings(&[p1]).expect("enc p1")],
    )
    .expect("insert form 1");
    conn.execute(
        "INSERT INTO forms VALUES ('الله', ?1, 0)",
        [encode_postings(&[p2]).expect("enc p2")],
    )
    .expect("insert form 2");
}
