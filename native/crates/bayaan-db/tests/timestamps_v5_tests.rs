#![deny(clippy::unwrap_used)]

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::{
    LocalTimestampCacheDb, RawAyahTiming, TIMESTAMP_DATA_VERSION, TimestampsDb,
    find_raw_timing_at_position, load_rn_local_surah_timestamps,
};
use rusqlite::Connection;

struct TempDir {
    path: PathBuf,
}

impl TempDir {
    fn new(prefix: &str) -> Self {
        static SEQ: AtomicU64 = AtomicU64::new(0);
        let id = SEQ.fetch_add(1, Ordering::Relaxed);
        let path =
            std::env::temp_dir().join(format!("bayaan_db_{prefix}_{}_{}", std::process::id(), id));
        let _ = fs::remove_dir_all(&path);
        fs::create_dir_all(&path).expect("create temp dir");
        Self { path }
    }

    fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

#[test]
fn local_timestamp_cache_db_enforces_atomic_guard_preroll_bazzi_and_stale_fallback() {
    let dir = TempDir::new("ts_v5");
    let db_path = dir.path().join("timestamps_v5.db");

    // 1. Seed a partial write (rows in `timestamps` WITHOUT a `cached_surahs` marker) and
    //    verify `LocalTimestampCacheDb` refuses to return partial/corrupt data!
    {
        let db = LocalTimestampCacheDb::open_read_write(&db_path).expect("open rw");
        assert!(!db.is_surah_cached("hafs-1", 112).expect("is_cached"));
        assert!(
            db.get_surah_timings("hafs-1", 112)
                .expect("get empty")
                .is_none()
        );
    }
    {
        let conn = Connection::open(&db_path).expect("raw sqlite open");
        conn.execute(
            "INSERT INTO ayah_timestamps (rewayat_id, surah_number, ayah_number, timestamp_from, timestamp_to, duration_ms)
             VALUES ('partial-1', 112, 1, 0, 2000, 2000)",
            [],
        )
        .expect("insert partial row");
    }
    {
        let db = LocalTimestampCacheDb::open_read_write(&db_path).expect("reopen rw");
        assert!(!db.is_surah_cached("partial-1", 112).expect("partial guard"));
        assert!(
            db.get_surah_timings("partial-1", 112)
                .expect("partial get")
                .is_none(),
            "surah without cached_surahs marker must NEVER be returned"
        );

        // 2. Write complete surah with ayah == 0 pre-roll AND Bazzi 112:5 (exceeds Hafs's 4!)
        let bazzi_with_preroll = vec![
            RawAyahTiming {
                surah: 112,
                ayah: 0,
                timestamp_from_ms: 0,
                timestamp_to_ms: 3_500,
                duration_ms: 3_500,
            },
            RawAyahTiming {
                surah: 112,
                ayah: 1,
                timestamp_from_ms: 3_500,
                timestamp_to_ms: 7_000,
                duration_ms: 3_500,
            },
            RawAyahTiming {
                surah: 112,
                ayah: 2,
                timestamp_from_ms: 7_000,
                timestamp_to_ms: 10_000,
                duration_ms: 3_000,
            },
            RawAyahTiming {
                surah: 112,
                ayah: 3,
                timestamp_from_ms: 10_000,
                timestamp_to_ms: 12_500,
                duration_ms: 2_500,
            },
            RawAyahTiming {
                surah: 112,
                ayah: 4,
                timestamp_from_ms: 12_500,
                timestamp_to_ms: 15_000,
                duration_ms: 2_500,
            },
            RawAyahTiming {
                surah: 112,
                ayah: 5,
                timestamp_from_ms: 15_000,
                timestamp_to_ms: 19_000,
                duration_ms: 4_000,
            },
        ];
        db.write_surah_timings(
            "296",
            112,
            &bazzi_with_preroll,
            "r2",
            1_700_000_000_000,
            TIMESTAMP_DATA_VERSION,
        )
        .expect("write complete bazzi 112");

        assert!(db.is_surah_cached("296", 112).expect("is_cached"));
        assert_eq!(
            db.cached_data_version("296", 112).expect("data_version"),
            Some(TIMESTAMP_DATA_VERSION)
        );
        let loaded = db
            .get_surah_timings("296", 112)
            .expect("get bazzi")
            .expect("some bazzi");
        assert!(loaded.is_fresh);
        assert_eq!(loaded.timings.len(), 6);
        assert_eq!(loaded.timings[0].ayah, 0);
        assert_eq!(loaded.timings[5].ayah, 5);
        assert_eq!(
            find_raw_timing_at_position(&loaded.timings, 16_000).map(|t| t.ayah),
            Some(5)
        );

        // 3. Stale data_version (v1 < v2) is still returned offline with `is_stale == true`
        //    and NOT pinned in LRU so a fresh write immediately replaces it!
        db.write_surah_timings(
            "hafs-old",
            1,
            &[RawAyahTiming {
                surah: 1,
                ayah: 1,
                timestamp_from_ms: 0,
                timestamp_to_ms: 4_000,
                duration_ms: 4_000,
            }],
            "bundled",
            1_600_000_000_000,
            1,
        )
        .expect("write stale v1");
        let stale = db
            .get_surah_timings("hafs-old", 1)
            .expect("get stale")
            .expect("stale fallback");
        assert!(!stale.is_fresh);
        assert_eq!(stale.data_version, 1);

        // Upgrade to v2 -> immediately visible as fresh!
        db.write_surah_timings(
            "hafs-old",
            1,
            &[RawAyahTiming {
                surah: 1,
                ayah: 1,
                timestamp_from_ms: 0,
                timestamp_to_ms: 4_500,
                duration_ms: 4_500,
            }],
            "r2",
            1_700_000_000_000,
            TIMESTAMP_DATA_VERSION,
        )
        .expect("upgrade v2");
        let fresh = db
            .get_surah_timings("hafs-old", 1)
            .expect("get fresh")
            .expect("fresh row");
        assert!(fresh.is_fresh);
        assert_eq!(fresh.timings[0].timestamp_to_ms, 4_500);
    }

    // 4. Read-only reopen rejects writes and serves complete rows cleanly
    let ro = LocalTimestampCacheDb::open_read_only(&db_path).expect("open ro");
    assert!(
        ro.write_surah_timings("x", 1, &[], "r2", 0, TIMESTAMP_DATA_VERSION)
            .is_err()
    );
    assert_eq!(
        ro.get_surah_timings("296", 112)
            .expect("ro read")
            .expect("bazzi")
            .timings
            .len(),
        6
    );
    let _ = ro.clear_caches();
}

#[test]
fn local_timestamp_cache_db_auto_migrates_legacy_schema_without_data_version() {
    let dir = TempDir::new("legacy_ts_v5");
    let db_path = dir.path().join("legacy_timestamps_v5.db");
    {
        let conn = Connection::open(&db_path).expect("create legacy db");
        conn.execute_batch(
            "CREATE TABLE ayah_timestamps (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                timestamp_from INTEGER NOT NULL,
                timestamp_to INTEGER NOT NULL,
                duration_ms INTEGER NOT NULL,
                PRIMARY KEY (rewayat_id, surah_number, ayah_number)
            );
            CREATE TABLE cached_surahs (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                source TEXT NOT NULL,
                fetched_at INTEGER NOT NULL,
                PRIMARY KEY (rewayat_id, surah_number)
            );
            INSERT INTO ayah_timestamps VALUES ('14', 112, 1, 0, 2000, 2000);
            INSERT INTO cached_surahs VALUES ('14', 112, 'r2', 1700000000000);",
        )
        .expect("seed legacy schema");
    }

    let db = LocalTimestampCacheDb::open_read_write(&db_path).expect("auto-migrate");
    assert_eq!(db.cached_data_version("14", 112).expect("version"), Some(0));
    let loaded = db
        .get_surah_timings("14", 112)
        .expect("read migrated")
        .expect("legacy surah still available offline");
    assert!(!loaded.is_fresh);
    assert_eq!(loaded.timings.len(), 1);
}

#[test]
fn bundled_timestamps_db_raw_surah_timings_preserves_ayah_0_and_bazzi_5() {
    let conn = Connection::open_in_memory().expect("in-memory sqlite");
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
        INSERT INTO timestamp_meta VALUES ('296', 'bazzi-296', 'bundled', 'mp3quran', 2, 6236, 0, NULL, '3');
        INSERT INTO ayah_timestamps VALUES
            ('296', 112, 0, 0, 3000, 3000),
            ('296', 112, 1, 3000, 6000, 3000),
            ('296', 112, 2, 6000, 9000, 3000),
            ('296', 112, 3, 9000, 12000, 3000),
            ('296', 112, 4, 12000, 15000, 3000),
            ('296', 112, 5, 15000, 18000, 3000);",
    )
    .expect("seed bundled timestamps.db");

    let db = TimestampsDb::from_connection(conn).expect("open TimestampsDb");
    assert!(db.has_surah("296", 112).expect("has_surah 112"));
    assert!(!db.has_surah("296", 113).expect("has_surah 113"));

    let raw = db.raw_surah_timings("296", 112).expect("raw_surah_timings");
    assert_eq!(raw.len(), 6);
    assert_eq!(raw[0].ayah, 0);
    assert_eq!(raw[5].ayah, 5);
}

#[test]
fn load_rn_local_surah_timestamps_enforces_cached_surahs_and_preserves_ayah_0() {
    let dir = TempDir::new("rn_ts_guard");
    let db_path = dir.path().join("timestamps_v5.db");
    {
        let conn = Connection::open(&db_path).expect("create rn ts db");
        conn.execute_batch(
            "CREATE TABLE ayah_timestamps (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                timestamp_from INTEGER NOT NULL,
                timestamp_to INTEGER NOT NULL,
                duration_ms INTEGER NOT NULL,
                PRIMARY KEY (rewayat_id, surah_number, ayah_number)
             );
             CREATE TABLE cached_surahs (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                source TEXT NOT NULL,
                fetched_at INTEGER NOT NULL,
                data_version INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (rewayat_id, surah_number)
             );
             INSERT INTO ayah_timestamps VALUES ('partial', 112, 1, 0, 2000, 2000);
             INSERT INTO ayah_timestamps VALUES
                ('committed', 112, 0, 0, 1500, 1500),
                ('committed', 112, 1, 1500, 4000, 2500);
             INSERT INTO cached_surahs VALUES ('committed', 112, 'r2', 1700000000000, 2);",
        )
        .expect("seed rn db");
    }

    // Uncommitted partial surah MUST return empty!
    assert!(load_rn_local_surah_timestamps(dir.path(), "partial", 112).is_empty());
    // Committed surah MUST preserve ayah == 0 pre-roll!
    let rows = load_rn_local_surah_timestamps(dir.path(), "committed", 112);
    assert_eq!(rows.len(), 2);
    assert_eq!(rows[0].0, 0);
    assert_eq!(rows[1].0, 1);

    let ro = LocalTimestampCacheDb::open_read_only(&db_path).expect("ro open");
    assert!(!ro.is_surah_cached("partial", 112).expect("partial cached"));
    assert!(
        ro.is_surah_fresh("committed", 112)
            .expect("committed fresh")
    );
    assert_eq!(
        ro.surah_cache_status("committed", 112).expect("status"),
        Some(("r2".to_owned(), 2, true))
    );
}
