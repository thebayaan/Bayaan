// @ai-generated
//! The eight legacy databases.

use super::*;

/// Populates all 8 user-migratable SQLite DBs plus bundled/retired DBs that MUST be skipped.
pub(super) fn create_all_eight_legacy_sqlite_dbs(
    sqlite_dir: &Path,
) -> Result<BTreeMap<String, String>, String> {
    must_ok(std::fs::create_dir_all(sqlite_dir), "mkdir sqlite_dir")?;

    // 1. verse-annotations.db (pre-v2.3 schema without rewayah_id + non-empty orphan notes_new)
    {
        let p = sqlite_dir.join("verse-annotations.db");
        let conn = must_ok(Connection::open(&p), "open verse-annotations.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE bookmarks (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    created_at INTEGER NOT NULL
                 );
                 CREATE TABLE notes (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    content TEXT NOT NULL,
                    verse_keys TEXT,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                 );
                 CREATE TABLE notes_new (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    content TEXT NOT NULL,
                    verse_keys TEXT,
                    rewayah_id TEXT,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                 );
                 CREATE TABLE highlights (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    color TEXT NOT NULL,
                    created_at INTEGER NOT NULL
                 );
                 INSERT INTO bookmarks VALUES ('bm-1', '2:255', 2, 255, 1730000000);
                 INSERT INTO bookmarks VALUES ('bm-2', '18:10:2', 18, 10, 1730000001000);
                 INSERT INTO notes VALUES ('note-1', '2:255', 2, 255, 'Ayat al-Kursi reflection', '2:255,2:256', 1730000100, 1730000200);
                 INSERT INTO notes_new VALUES ('note-orphan', '36:1', 36, 1, 'Recovered orphan note', NULL, 'shouba', 1730000300000, 1730000300000);
                 INSERT INTO highlights VALUES ('hl-1', '1:1', 1, 1, 'yellow', 1730000400000);
                 INSERT INTO highlights VALUES ('hl-2', '112:1', 112, 1, 'purple', 1730000405000);",
            ),
            "seed verse-annotations.db",
        )?;
    }

    // 2. playlists.db (with RECITER_MERGES source ID)
    {
        let p = sqlite_dir.join("playlists.db");
        let conn = must_ok(Connection::open(&p), "open playlists.db")?;
        must_ok(
            conn.execute_batch(&format!(
                "CREATE TABLE user_playlists (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    description TEXT,
                    color TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                 );
                 CREATE TABLE playlist_items (
                    id TEXT PRIMARY KEY,
                    playlist_id TEXT NOT NULL,
                    surah_id TEXT NOT NULL,
                    reciter_id TEXT NOT NULL,
                    rewayat_id TEXT,
                    order_index INTEGER NOT NULL,
                    added_at INTEGER NOT NULL,
                    user_recitation_id TEXT
                 );
                 INSERT INTO user_playlists VALUES ('pl-1', 'Fajr Favorites', 'Calm recitations', '#2E7D32', 1730001000000, 1730001000000);
                 INSERT INTO playlist_items VALUES ('pi-1', 'pl-1', '18', '{MERGED_FROM_ID}', 'rw-hafs', 0, 1730001001000, NULL);
                 INSERT INTO playlist_items VALUES ('pi-2', 'pl-1', '67', 'rec-alafasy', 'rw-alafasy', 1, 1730001002000, NULL);"
            )),
            "seed playlists.db",
        )?;
    }

    // 3. adhkar.db
    {
        let p = sqlite_dir.join("adhkar.db");
        let conn = must_ok(Connection::open(&p), "open adhkar.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE dhikr_favorites (
                    dhikr_id TEXT PRIMARY KEY,
                    created_at INTEGER
                 );
                 CREATE TABLE dhikr_counts (
                    dhikr_id TEXT PRIMARY KEY,
                    count INTEGER NOT NULL,
                    last_updated INTEGER
                 );
                 INSERT INTO dhikr_favorites VALUES ('morning-1', 1730002000000);
                 INSERT INTO dhikr_counts VALUES ('morning:morning-1', 33, 1730002000000);",
            ),
            "seed adhkar.db",
        )?;
    }

    // 4. uploads.db (older schema without style/recording_type + merged reciter + legacy rewayah)
    {
        let p = sqlite_dir.join("uploads.db");
        let conn = must_ok(Connection::open(&p), "open uploads.db")?;
        must_ok(
            conn.execute_batch(&format!(
                "CREATE TABLE custom_reciters (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    image_uri TEXT,
                    created_at INTEGER NOT NULL
                 );
                 CREATE TABLE uploaded_recitations (
                    id TEXT PRIMARY KEY,
                    file_path TEXT NOT NULL,
                    original_filename TEXT NOT NULL,
                    duration REAL,
                    date_added INTEGER NOT NULL,
                    type TEXT,
                    surah_number INTEGER,
                    start_verse INTEGER,
                    end_verse INTEGER,
                    title TEXT,
                    category TEXT,
                    reciter_id TEXT,
                    custom_reciter_id TEXT,
                    is_personal INTEGER,
                    rewayah TEXT
                 );
                 INSERT INTO custom_reciters VALUES ('cr-1', 'Local Imam', NULL, 1730003000000);
                 INSERT INTO uploaded_recitations VALUES (
                    'up-1', 'file:///var/mobile/Documents/user-recitations/taraweeh_01.m4a',
                    'taraweeh_01.m4a', 185.5, 1730003005000, 'surah', 1, 1, 7,
                    'Al-Fatihah Live', NULL, '{MERGED_FROM_ID}', 'cr-1', 0, 'qaloon'
                 );"
            )),
            "seed uploads.db",
        )?;
    }

    // 5. recitation-log.db (v4 schema with `added` PK discriminator)
    {
        let p = sqlite_dir.join("recitation-log.db");
        let conn = must_ok(Connection::open(&p), "open recitation-log.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE takes (
                    id TEXT PRIMARY KEY,
                    purpose TEXT NOT NULL,
                    started_at INTEGER NOT NULL,
                    ended_at INTEGER NOT NULL,
                    hidden INTEGER NOT NULL,
                    stop_reason TEXT NOT NULL,
                    ayat_count INTEGER NOT NULL,
                    flag_count INTEGER NOT NULL,
                    peek_count INTEGER NOT NULL,
                    stall_count INTEGER NOT NULL,
                    payload TEXT NOT NULL
                 );
                 CREATE TABLE take_ayat (
                    take_id TEXT NOT NULL,
                    ordinal INTEGER NOT NULL,
                    surah INTEGER NOT NULL,
                    ayah INTEGER NOT NULL,
                    recited INTEGER NOT NULL,
                    hidden INTEGER NOT NULL,
                    flags INTEGER NOT NULL,
                    peeks INTEGER NOT NULL,
                    stalls INTEGER NOT NULL,
                    recited_at INTEGER NOT NULL
                 );
                 CREATE TABLE word_results (
                    take_id TEXT NOT NULL,
                    surah INTEGER NOT NULL,
                    ayah INTEGER NOT NULL,
                    word INTEGER NOT NULL,
                    result TEXT NOT NULL,
                    kind TEXT,
                    hidden INTEGER NOT NULL,
                    at INTEGER NOT NULL,
                    added INTEGER NOT NULL DEFAULT 0
                 );
                 CREATE TABLE dismissed_flags (
                    key TEXT PRIMARY KEY,
                    kind TEXT NOT NULL,
                    surah INTEGER NOT NULL,
                    ayah INTEGER NOT NULL,
                    word INTEGER NOT NULL,
                    dismissed_at INTEGER NOT NULL
                 );
                 INSERT INTO takes VALUES ('take-1', 'practice', 1730004000000, 1730004060000, 1, 'completed', 1, 1, 0, 0, '{}');
                 INSERT INTO take_ayat VALUES ('take-1', 0, 1, 1, 1, 1, 1, 0, 0, 1730004010000);
                 INSERT INTO word_results VALUES ('take-1', 1, 1, 1, 'ok', NULL, 1, 1730004011000, 0);
                 INSERT INTO word_results VALUES ('take-1', 1, 1, 1, 'flag', 'addition', 1, 1730004012000, 1);
                 INSERT INTO dismissed_flags VALUES ('1:1:1:addition', 'addition', 1, 1, 1, 1730004020000);",
            ),
            "seed recitation-log.db",
        )?;
    }

    // 6. timestamps_v5.db (ayah 0 Basmala pre-roll + orphan surah excluded by INNER JOIN cached_surahs)
    {
        let p = sqlite_dir.join("timestamps_v5.db");
        let conn = must_ok(Connection::open(&p), "open timestamps_v5.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE cached_surahs (
                    rewayat_id TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    source TEXT NOT NULL,
                    fetched_at INTEGER NOT NULL,
                    data_version INTEGER NOT NULL DEFAULT 5,
                    PRIMARY KEY (rewayat_id, surah_number)
                 );
                 CREATE TABLE ayah_timestamps (
                    rewayat_id TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    timestamp_from INTEGER NOT NULL,
                    timestamp_to INTEGER NOT NULL,
                    duration_ms INTEGER NOT NULL
                 );
                 INSERT INTO cached_surahs VALUES ('rw-alafasy', 1, 'cdn', 1730005000000, 5);
                 INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 1, 0, 0, 4200, 4200);
                 INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 1, 1, 4200, 9100, 4900);
                 -- Orphan surah 2 without cached_surahs commit marker MUST NOT migrate:
                 INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 2, 1, 0, 3000, 3000);",
            ),
            "seed timestamps_v5.db",
        )?;
    }

    // 7. tafaseer.db (legacy schema_version=0 without group_verse_key/from_ayah/to_ayah)
    {
        let p = sqlite_dir.join("tafaseer.db");
        let conn = must_ok(Connection::open(&p), "open tafaseer.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE tafseer_metadata (
                    identifier TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    english_name TEXT NOT NULL,
                    language TEXT NOT NULL,
                    direction TEXT,
                    downloaded_at INTEGER NOT NULL,
                    verse_count INTEGER NOT NULL
                 );
                 CREATE TABLE tafaseer (
                    identifier TEXT NOT NULL,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    text TEXT NOT NULL
                 );
                 INSERT INTO tafseer_metadata VALUES ('169', 'تفسير ابن كثير', 'Ibn Kathir', 'en', 'ltr', 1730006000000, 2);
                 INSERT INTO tafaseer VALUES ('169', '1:1', 1, 1, '<p>Bismillah commentary</p>');
                 INSERT INTO tafaseer VALUES ('169', '1:2', 1, 2, '<p>Alhamdulillah commentary</p>');",
            ),
            "seed tafaseer.db",
        )?;
    }

    // 8. translations.db
    {
        let p = sqlite_dir.join("translations.db");
        let conn = must_ok(Connection::open(&p), "open translations.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE translation_metadata (
                    identifier TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    english_name TEXT NOT NULL,
                    language TEXT NOT NULL,
                    direction TEXT,
                    downloaded_at INTEGER NOT NULL,
                    verse_count INTEGER NOT NULL
                 );
                 CREATE TABLE translations (
                    identifier TEXT NOT NULL,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    text TEXT NOT NULL
                 );
                 INSERT INTO translation_metadata VALUES ('en.pickthall', 'Pickthall', 'Pickthall', 'en', 'ltr', 1730007000000, 1);
                 INSERT INTO translations VALUES ('en.pickthall', '1:1', 1, 1, 'In the name of Allah, the Beneficent, the Merciful.');",
            ),
            "seed translations.db",
        )?;
    }

    // Retired & bundled DBs that MUST be ignored completely
    for ignored_name in [
        "timestamps_v3.db",
        "timestamps_v4.db",
        "irab-v1.db",
        "quran-search-v1.db",
        "dk_words.v2.db",
    ] {
        let p = sqlite_dir.join(ignored_name);
        let conn = must_ok(Connection::open(&p), "open ignored db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE dummy (id INTEGER PRIMARY KEY); INSERT INTO dummy VALUES (1);",
            ),
            "seed ignored db",
        )?;
    }

    let mut hashes = BTreeMap::new();
    for name in [
        "verse-annotations.db",
        "playlists.db",
        "adhkar.db",
        "uploads.db",
        "recitation-log.db",
        "timestamps_v5.db",
        "tafaseer.db",
        "translations.db",
        "timestamps_v3.db",
        "timestamps_v4.db",
        "quran-search-v1.db",
    ] {
        hashes.insert(name.to_owned(), sha256_file(&sqlite_dir.join(name))?);
    }
    Ok(hashes)
}
