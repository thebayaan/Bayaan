// @ai-generated
//! Regression tests for the user data audit fixes: listening history, annotations, recent reads,
//! search history, uploads and widget taps.

use std::path::{Path, PathBuf};

use bayaan_db::{
    AnnotatedHighlight, AnnotationBatchChanges, DownloadedSurah, FavoriteReciter, FieldPatch,
    FlatBookmark, HighlightColor, ListeningHistoryEntry, MultiVerseNote, RecentSearchItem,
    RecentSearchItemKind, TasbihOp, UPLOAD_OTHER_TITLE_MAX_LEN, UnitAnnotationMarks, UserDb,
    UserUpload, UserUploadOrganizeUpdate, UserUploadType,
};
use bayaan_models::{RewayahId, VerseHighlight, VerseKey, VerseNote};
use bayaan_quran::{RewayahVerseUnits, VerseUnitSlot};
use rusqlite::Connection;

const DISMISSED: &str = "player.recently_played_dismissed_key";

struct TempDir(PathBuf);

impl TempDir {
    fn new(tag: &str) -> Self {
        let dir =
            std::env::temp_dir().join(format!("bayaan_fix_user_{tag}_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");
        Self(dir)
    }

    fn db_path(&self) -> PathBuf {
        self.0.join("user.db")
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn memory() -> UserDb {
    UserDb::open_in_memory().expect("user db")
}

fn key(text: &str) -> VerseKey {
    VerseKey::parse(text).expect("verse key")
}

/// A catalogue entry `(id, reciter, rewayah, surah)` at position and time `at`.
fn entry(id: &str, reciter: &str, rewayat: &str, surah: u16, at: i64) -> ListeningHistoryEntry {
    ListeningHistoryEntry {
        id: id.to_owned(),
        reciter_id: reciter.to_owned(),
        rewayat_id: Some(rewayat.to_owned()),
        surah_number: Some(surah),
        position_ms: at as u64,
        duration_ms: 900_000,
        is_user_upload: false,
        user_recitation_id: None,
        title_override: None,
        artist_override: None,
        play_count: 1,
        updated_at_ms: at,
    }
}

fn upload(id: &str, upload_id: &str, reciter: &str, at: i64) -> ListeningHistoryEntry {
    ListeningHistoryEntry {
        is_user_upload: true,
        user_recitation_id: Some(upload_id.to_owned()),
        ..entry(id, reciter, "rw", 18, at)
    }
}

fn play(db: &UserDb, e: &ListeningHistoryEntry) {
    db.record_listening_history(e, true).expect("play");
}

fn report(db: &UserDb, e: &ListeningHistoryEntry) {
    db.record_listening_history(e, false).expect("report");
}

fn history_ids(db: &UserDb) -> Vec<String> {
    let rows = db.list_listening_history(500).expect("history");
    rows.into_iter().map(|e| e.id).collect()
}

/// The clock was a month ahead and has been put right: what was heard then must not stay on top.
#[test]
fn entries_saved_while_the_clock_was_ahead_make_way_for_new_ones() {
    const MONTH: i64 = 30 * 24 * 3_600_000;
    let now = 1_766_700_000_000;
    let db = memory();
    play(&db, &entry("before", "a", "rw", 1, now - 5_000));
    play(&db, &entry("ahead-1", "a", "rw", 2, now + MONTH));
    play(&db, &entry("ahead-2", "b", "rw", 3, now + MONTH + 9_000));

    db.settle_listening_history_from_the_future(now)
        .expect("settle");
    play(&db, &entry("new", "a", "rw", 67, now + 1));
    assert_eq!(history_ids(&db), ["new", "ahead-2", "ahead-1", "before"]);
    let cards = db.list_recent_listening_cards(10).expect("cards");
    assert_eq!(
        cards.iter().map(|c| c.id.as_str()).collect::<Vec<_>>(),
        ["new", "ahead-2"]
    );

    // Nothing lies ahead any more, so nothing changes.
    db.settle_listening_history_from_the_future(now + 2)
        .expect("settle");
    assert_eq!(history_ids(&db), ["new", "ahead-2", "ahead-1", "before"]);
}

fn card_ids(db: &UserDb, limit: u32) -> Vec<String> {
    let rows = db.list_recent_listening_cards(limit).expect("cards");
    rows.into_iter().map(|e| e.id).collect()
}

/// Inserts a row as an older version stored it, past the merging that writes do now.
fn insert_raw(conn: &Connection, e: &ListeningHistoryEntry) {
    conn.execute(
        "INSERT INTO listening_history (id, reciter_id, rewayat_id, surah_number, position_ms,
             duration_ms, is_user_upload, user_recitation_id, play_count, updated_at_ms)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
        (
            &e.id,
            &e.reciter_id,
            e.rewayat_id.as_deref().unwrap_or(""),
            e.surah_number.unwrap_or(0),
            e.position_ms as i64,
            e.duration_ms as i64,
            e.is_user_upload,
            e.user_recitation_id.as_deref(),
            e.play_count,
            e.updated_at_ms,
        ),
    )
    .expect("insert raw");
}

// c08-1, f12-3, f19-1, c31-2, rs-040+2, rs-052#0
#[test]
fn cards_are_one_per_reciter_and_one_per_upload() {
    let db = memory();
    play(&db, &entry("C:rw:67", "C", "rw", 67, 500));
    play(&db, &entry("B:rw:18", "B", "rw", 18, 501));
    play(&db, &upload("upload-u1", "u1", "A", 502));
    for surah in 78..=102 {
        report(
            &db,
            &entry(
                &format!("A:rw:{surah}"),
                "A",
                "rw",
                surah,
                1000 + i64::from(surah),
            ),
        );
    }
    play(&db, &entry("no-surah", "D", "rw", 1, 5000));
    db.remove_listening_history_entry("no-surah").expect("rm");
    let corrupt = ListeningHistoryEntry {
        surah_number: None,
        ..entry("corrupt", "D", "rw", 1, 6000)
    };
    play(&db, &corrupt);

    assert_eq!(
        card_ids(&db, 10),
        ["A:rw:102", "upload-u1", "B:rw:18", "C:rw:67"]
    );
    assert_eq!(card_ids(&db, 2), ["A:rw:102", "upload-u1"]);
    // Every surah's resume position is still stored.
    assert_eq!(history_ids(&db).len(), 29);
}

// c08-1, f19-2, rs-052#0
#[test]
fn removing_a_card_leaves_no_older_surah_of_the_reciter() {
    let db = memory();
    play(&db, &entry("A:rw:78", "A", "rw", 78, 1));
    play(&db, &entry("A:other:79", "A", "other", 79, 2));
    play(&db, &upload("upload-u1", "u1", "A", 3));
    play(&db, &entry("B:rw:18", "B", "rw", 18, 4));

    assert!(!db.remove_listening_history_entry("nope").expect("rm"));
    assert!(db.remove_listening_history_entry("A:other:79").expect("rm"));
    assert_eq!(card_ids(&db, 10), ["B:rw:18", "upload-u1"]);
    // Its card is not of the loaded track (B), so a report makes it again, as in RN.
    report(&db, &entry("A:rw:78", "A", "rw", 78, 5));
    assert_eq!(card_ids(&db, 10), ["A:rw:78", "B:rw:18", "upload-u1"]);

    assert!(db.remove_listening_history_entry("upload:u1").expect("rm"));
    assert_eq!(card_ids(&db, 10), ["A:rw:78", "B:rw:18"]);
}

// f22-3, f12-6, c31-3, rs-040#2, rs-052#1
#[test]
fn a_recitation_has_one_row_whatever_ids_its_writers_use() {
    let db = memory();
    play(&db, &entry("R:w:18", "R", "w", 18, 400));
    play(&db, &upload("upload:u1", "u1", "R", 401));
    // The iOS player resumes both imported cards.
    play(&db, &entry("R-w-18", "R", "w", 18, 600));
    play(&db, &upload("upload-u1", "u1", "R", 601));
    assert_eq!(history_ids(&db), ["upload-u1", "R-w-18"]);
    let row = db
        .get_listening_position("R", Some("w"), 18)
        .expect("position")
        .expect("row");
    assert_eq!((row.position_ms, row.play_count), (600, 2));

    // Another rewayah is another recitation.
    play(&db, &entry("R-w2-18", "R", "w2", 18, 700));
    assert_eq!(history_ids(&db).len(), 3);

    // A card drawn before the row changed id can still be removed.
    assert!(db.remove_listening_history_entry("R:w:18").expect("rm"));
    assert_eq!(history_ids(&db), ["upload-u1"]);

    // Android records "default" for an unknown rewayah and then reports without one.
    let db = memory();
    let unknown = ListeningHistoryEntry {
        rewayat_id: None,
        ..entry("R:default:18", "R", "", 18, 1)
    };
    play(&db, &unknown);
    db.update_listening_position("R", None, 18, 5000, 0, 2)
        .expect("update");
    assert_eq!(history_ids(&db), ["R:default:18"]);
    let row = db.last_listened().expect("last").expect("row");
    assert_eq!((row.position_ms, row.duration_ms), (5000, 900_000));
}

#[test]
fn duplicates_stored_by_older_versions_merge_on_the_next_write() {
    let dir = TempDir::new("dups");
    drop(UserDb::open(dir.db_path()).expect("create"));
    let conn = Connection::open(dir.db_path()).expect("raw");
    insert_raw(&conn, &entry("R:w:18", "R", "w", 18, 100));
    insert_raw(&conn, &entry("R-w-18", "R", "w", 18, 200));
    insert_raw(&conn, &upload("upload:u1", "u1", "R", 110));
    insert_raw(&conn, &upload("upload-u1", "u1", "R", 210));
    drop(conn);

    let db = UserDb::open(dir.db_path()).expect("open");
    assert_eq!(card_ids(&db, 10), ["upload-u1", "R-w-18"]);
    db.update_listening_position("R", Some("w"), 18, 300, 0, 300)
        .expect("update");
    play(&db, &upload("upload-u1", "u1", "R", 310));
    assert_eq!(history_ids(&db), ["upload-u1", "R-w-18"]);
    let rows = db.list_listening_history(10).expect("rows");
    assert_eq!((rows[0].play_count, rows[1].play_count), (3, 2));
}

// f12-5, f19-2, and-021#6, c31-4
#[test]
fn a_dismissed_track_stays_away_until_a_new_play_or_another_track() {
    let dir = TempDir::new("dismiss");
    let db = UserDb::open(dir.db_path()).expect("open");
    let tick = |db: &UserDb, reciter: &str, surah: u16, at: i64| {
        db.update_listening_position(reciter, Some("w"), surah, at as u64, 0, at)
            .expect("tick");
    };
    play(&db, &entry("A:w:18", "A", "w", 18, 1));
    assert_eq!(db.clear_listening_history().expect("clear"), 1);
    assert_eq!(
        db.get_preference(DISMISSED).expect("pref").as_deref(),
        Some("\"A:18\"")
    );
    tick(&db, "A", 18, 2);
    drop(db);
    let db = UserDb::open(dir.db_path()).expect("reopen");
    report(&db, &entry("A-w-18", "A", "w", 18, 3));
    assert!(history_ids(&db).is_empty());

    // The queue moves on, then comes back.
    tick(&db, "A", 19, 4);
    tick(&db, "A", 18, 5);
    assert_eq!(history_ids(&db), ["A:w:18", "A:w:19"]);

    // Removing the playing card, then another one, keeps both away.
    play(&db, &entry("B:w:36", "B", "w", 36, 6));
    play(&db, &entry("A:w:18", "A", "w", 18, 7));
    assert!(db.remove_listening_history_entry("A:w:18").expect("rm"));
    assert!(db.remove_listening_history_entry("B:w:36").expect("rm"));
    tick(&db, "A", 18, 8);
    assert!(history_ids(&db).is_empty());
    db.clear_listening_history().expect("clear again");
    tick(&db, "A", 18, 9);
    assert!(history_ids(&db).is_empty());

    play(&db, &entry("A:w:18", "A", "w", 18, 10));
    tick(&db, "A", 18, 11);
    let rows = db.list_listening_history(10).expect("rows");
    assert_eq!((rows.len(), rows[0].position_ms), (1, 11));
}

#[test]
fn the_dismissal_imported_from_rn_is_honoured() {
    let db = memory();
    db.set_preference(DISMISSED, "\"rec-1:18\"", 1)
        .expect("pref");
    report(&db, &entry("rec-1:w:18", "rec-1", "w", 18, 2));
    assert!(history_ids(&db).is_empty());
    report(&db, &entry("rec-2:w:18", "rec-2", "w", 18, 3));
    report(&db, &entry("rec-1:w:18", "rec-1", "w", 18, 4));
    assert_eq!(history_ids(&db).len(), 2);
}

// Uploads as RN's updateUploadProgress: in place, and never a new card.
#[test]
fn an_upload_report_updates_its_card_in_place_and_makes_none() {
    let db = memory();
    report(&db, &upload("upload-u1", "u1", "A", 1));
    assert!(history_ids(&db).is_empty());

    play(&db, &upload("upload-u1", "u1", "A", 2));
    play(&db, &entry("B:w:18", "B", "w", 18, 3));
    report(&db, &upload("upload-u1", "u1", "A", 4));
    let rows = db.list_listening_history(10).expect("rows");
    assert_eq!(rows[0].id, "B:w:18");
    assert_eq!((rows[1].position_ms, rows[1].updated_at_ms), (4, 2));

    db.clear_listening_history().expect("clear");
    report(&db, &upload("upload-u1", "u1", "A", 5));
    assert!(history_ids(&db).is_empty());
}

#[test]
fn a_catalogue_position_is_not_read_from_an_upload() {
    let db = memory();
    play(&db, &upload("upload-u1", "u1", "A", 10));
    let position = db.get_listening_position("A", Some("rw"), 18);
    assert_eq!(position.expect("position"), None);
}

#[test]
fn merging_a_reciter_keeps_the_newest_position_and_the_dismissal() {
    let db = memory();
    play(&db, &entry("new:w:18", "new", "w", 18, 200));
    play(&db, &entry("old:w:18", "old", "w", 18, 100));
    play(&db, &entry("old:w:19", "old", "w", 19, 101));
    db.set_preference(DISMISSED, "\"old:36\"", 1).expect("pref");
    let moved = db.remap_reciter_id("old", "new").expect("remap");
    assert_eq!(moved.listening_history_updated, 2);
    let rows = db.list_listening_history(10).expect("rows");
    let rows: Vec<_> = rows
        .iter()
        .map(|r| (r.reciter_id.as_str(), r.surah_number, r.position_ms))
        .collect();
    assert_eq!(rows, [("new", Some(18), 200), ("new", Some(19), 101)]);
    assert_eq!(
        db.get_preference(DISMISSED).expect("pref").as_deref(),
        Some("\"new:36\"")
    );
}

// @ai-start
#[test]
fn two_loaded_tracks_can_both_stay_dismissed() {
    // The engine notes a paused surah and the mushaf's surah before it clears the list.
    let db = memory();
    play(&db, &entry("A:rw:18", "A", "rw", 18, 100));
    play(&db, &entry("B:rw:2", "B", "rw", 2, 101));
    db.set_preference(DISMISSED, r#"["A:18","B:2"]"#, 1)
        .expect("pref");
    db.clear_listening_history().expect("clear");
    for loaded in [
        entry("B:rw:2", "B", "rw", 2, 102),
        entry("A:rw:18", "A", "rw", 18, 103),
    ] {
        db.record_listening_history(&loaded, false).expect("report");
    }
    assert!(db.list_listening_history(10).expect("rows").is_empty());

    db.remap_reciter_id("B", "C").expect("remap");
    assert_eq!(
        db.get_preference(DISMISSED).expect("pref").as_deref(),
        Some(r#"["A:18","C:2"]"#)
    );

    // Another track ends it for both.
    db.record_listening_history(&entry("D:rw:3", "D", "rw", 3, 104), false)
        .expect("another track");
    db.record_listening_history(&entry("A:rw:18", "A", "rw", 18, 105), false)
        .expect("report");
    assert_eq!(db.list_listening_history(10).expect("rows").len(), 2);
}
// @ai-end

fn highlight(id: &str, verse: &str, words: Option<(u16, u16)>, hex: &str) -> VerseHighlight {
    VerseHighlight {
        id: id.to_owned(),
        verse_key: key(verse),
        word_from: words.map(|w| w.0),
        word_to: words.map(|w| w.1),
        color_hex: hex.to_owned(),
        created_at_ms: 200,
        updated_at_ms: 200,
    }
}

fn anchored(id: &str, anchor: &str, color: HighlightColor, at: i64) -> AnnotatedHighlight {
    AnnotatedHighlight {
        id: id.to_owned(),
        verse_key: anchor.to_owned(),
        surah_number: 0,
        ayah_number: 0,
        color,
        page_number: None,
        rewayah_id: RewayahId::Warsh,
        created_at_ms: at,
        updated_at_ms: at,
    }
}

// f02-6, c24-1, rs-052#4
#[test]
fn recolouring_a_verse_updates_its_one_highlight() {
    let dir = TempDir::new("highlight");
    let db = UserDb::open(dir.db_path()).expect("open");
    db.upsert_annotated_highlight(&anchored("rn-1", "2:255", HighlightColor::Purple, 100))
        .expect("migrated");
    let words = highlight("words", "2:255", Some((1, 5)), HighlightColor::Green.hex());
    db.upsert_highlight(&words, None).expect("words");

    let saved = db
        .set_verse_highlight_color(
            "hl_2_255",
            key("2:255"),
            HighlightColor::Yellow,
            Some(42),
            200,
        )
        .expect("recolour");
    assert_eq!((saved.id.as_str(), saved.created_at_ms), ("rn-1", 100));
    let rows = db.highlights_for_verse(key("2:255")).expect("rows");
    let ids: Vec<&str> = rows.iter().map(|r| r.id.as_str()).collect();
    assert_eq!(ids, ["rn-1", "words"]);
    assert_eq!(rows[0].color_hex, HighlightColor::Yellow.hex());
    let stored = db.list_annotated_highlights().expect("annotated");
    assert!(
        stored
            .iter()
            .any(|h| h.id == "rn-1" && h.rewayah_id == RewayahId::Warsh)
    );

    // A pair that an older version wrote becomes one row, from either write path.
    let conn = Connection::open(dir.db_path()).expect("raw");
    let add_twin = || {
        conn.execute(
            "INSERT INTO verse_highlights (id, verse_key, surah_number, ayah_number, color_hex,
                 created_at_ms, updated_at_ms) VALUES ('twin', '2:255', 2, 255, '#D4B0FF', 1, 1)",
            [],
        )
        .expect("twin");
    };
    add_twin();
    let green = highlight("hl_2_255", "2:255", None, HighlightColor::Green.hex());
    db.upsert_highlight(&green, None).expect("green");
    assert_eq!(db.list_highlights().expect("list").len(), 2);
    add_twin();
    db.upsert_annotated_highlight(&anchored("hl-2:255", "2:255", HighlightColor::Blue, 300))
        .expect("blue");
    assert_eq!(db.list_highlights().expect("list").len(), 2);
}

// c24-6
#[test]
fn a_highlight_on_a_part_of_a_verse_is_listed_but_not_removed_with_the_verse() {
    let db = memory();
    for anchor in ["1:7:5", "2:7", "2:70", "2:70:3"] {
        db.upsert_annotated_highlight(&anchored(anchor, anchor, HighlightColor::Blue, 1))
            .expect("highlight");
    }
    assert_eq!(db.highlights_for_verse(key("1:7")).expect("list").len(), 1);
    assert_eq!(
        db.delete_highlights_for_verse(key("1:7")).expect("delete"),
        0
    );
    assert_eq!(
        db.delete_highlights_for_verse(key("2:7")).expect("delete"),
        1
    );
    assert_eq!(db.highlights_for_verse(key("2:70")).expect("list").len(), 2);
}

fn note(id: &str, verse: &str, body: &str, tags: &[&str], at: i64) -> VerseNote {
    VerseNote {
        id: id.to_owned(),
        verse_key: key(verse),
        body: body.to_owned(),
        tags: tags.iter().map(|t| (*t).to_owned()).collect(),
        created_at_ms: at,
        updated_at_ms: at,
    }
}

fn multi_note(id: &str, anchor: &str, keys: &[&str]) -> MultiVerseNote {
    MultiVerseNote {
        id: id.to_owned(),
        verse_key: anchor.to_owned(),
        surah_number: 0,
        ayah_number: 0,
        content: "body".to_owned(),
        verse_keys: keys.iter().map(|k| (*k).to_owned()).collect(),
        tags: vec!["mine".to_owned()],
        rewayah_id: RewayahId::Warsh,
        created_at_ms: 1,
        updated_at_ms: 1,
    }
}

// f02-8, c24-4
#[test]
fn a_range_note_covers_all_of_its_verses() {
    let dir = TempDir::new("range");
    let db = UserDb::open(dir.db_path()).expect("open");
    db.upsert_note(&note("n", "2:1", "R", &["x", "verse_keys:2:1,2:2,2:3"], 1))
        .expect("note");
    let check = |db: &UserDb, id: &str| {
        let saved = db.get_multi_verse_note(id).expect("get").expect("note");
        assert_eq!(saved.verse_keys, ["2:1", "2:2", "2:3"]);
        assert_eq!(saved.tags, ["x"]);
    };
    check(&db, "n");
    assert_eq!(db.notes_for_verse(key("2:2")).expect("list").len(), 1);
    assert_eq!(db.notes_count_for_verse(key("2:3")).expect("count"), 1);

    // Rows that an older version saved with the tag are repaired on open.
    let conn = Connection::open(dir.db_path()).expect("raw");
    conn.execute_batch(
        r#"INSERT INTO verse_notes (id, verse_key, surah_number, ayah_number, body, tags_json,
               created_at_ms, updated_at_ms)
           VALUES ('old', '2:1', 2, 1, 'R', '["x","verse_keys:2:1,2:2,2:3"]', 1, 1),
                  ('bad', '3:1', 3, 1, 'R', '["verse_keys:abc"]', 1, 1);"#,
    )
    .expect("old rows");
    drop(conn);
    drop(db);
    for _ in 0..2 {
        let db = UserDb::open(dir.db_path()).expect("reopen");
        check(&db, "old");
        let bad = db.get_multi_verse_note("bad").expect("get").expect("note");
        assert_eq!(bad.tags, ["verse_keys:abc"]);
        assert!(bad.verse_keys.is_empty());
    }
}

// c24-5
#[test]
fn editing_a_note_from_inside_its_range_changes_only_the_text() {
    let db = memory();
    let original = multi_note("n", "2:5", &["2:5", "2:6", "2:7"]);
    db.add_multi_verse_note(&original).expect("note");
    db.upsert_note(&note("n", "2:6", "fixed", &[], 9))
        .expect("edit");
    let saved = db.get_multi_verse_note("n").expect("get").expect("note");
    let expected = MultiVerseNote {
        content: "fixed".to_owned(),
        surah_number: 2,
        ayah_number: 5,
        updated_at_ms: 9,
        ..original
    };
    assert_eq!(saved, expected);
}

// c24-7
#[test]
fn notes_on_a_part_of_a_verse_are_found_for_the_verse() {
    let db = memory();
    for n in [
        multi_note("part", "1:7:5", &[]),
        multi_note("range", "1:6", &["1:6", "1:7:1"]),
        multi_note("far", "2:70", &["2:70", "2:71:1"]),
    ] {
        db.add_multi_verse_note(&n).expect("note");
    }
    assert_eq!(db.notes_for_verse(key("1:7")).expect("list").len(), 2);
    assert_eq!(db.notes_count_for_verse(key("1:7")).expect("count"), 2);
    assert!(db.notes_for_verse(key("2:7")).expect("list").is_empty());
}

/// Al-Fatihah with Hafs 1:1 whole and Hafs 1:2 split at word 3, in the shape of a Warsh split.
fn split_units(rewayah: RewayahId, split: bool) -> RewayahVerseUnits {
    let second = if split { "\u{06DD}\u{0662}" } else { "w" };
    let last = if split {
        "\u{06DD}\u{0663}"
    } else {
        "\u{06DD}\u{0662}"
    };
    let rows = [
        (1, 1, "w"),
        (1, 2, "\u{06DD}\u{0661}"),
        (2, 1, "w"),
        (2, 2, second),
        (2, 3, "w"),
        (2, 4, last),
    ];
    let slots: Vec<VerseUnitSlot> = rows
        .iter()
        .zip(1..)
        .map(|(&(ayah, word, text), id)| VerseUnitSlot {
            id,
            surah: 1,
            ayah,
            word,
            text: text.to_owned(),
        })
        .collect();
    RewayahVerseUnits::build(rewayah, &slots, "test").expect("units")
}

fn bookmark(anchor: &str, rewayah_id: RewayahId) -> FlatBookmark {
    FlatBookmark {
        id: format!("bm-{anchor}"),
        verse_key: anchor.to_owned(),
        surah_number: 0,
        ayah_number: 0,
        page_number: None,
        label: None,
        rewayah_id,
        created_at_ms: 1,
        updated_at_ms: 1,
    }
}

// f02-3, c24-2 (core part)
#[test]
fn stored_rows_mark_the_verses_of_the_shown_rewayah() {
    let db = memory();
    let warsh = split_units(RewayahId::Warsh, true);
    let marks = |units: &RewayahVerseUnits| -> Vec<UnitAnnotationMarks> {
        db.unit_annotations_for_surah(units, 1).expect("marks")
    };
    let bookmarks = |units: &RewayahVerseUnits| -> Vec<(String, Vec<String>)> {
        marks(units)
            .into_iter()
            .map(|m| (m.unit_key, m.bookmark_row_keys))
            .collect()
    };
    let unit = |name: &str, rows: &[&str]| {
        let rows = rows.iter().map(|r| (*r).to_owned()).collect::<Vec<_>>();
        (name.to_owned(), rows)
    };

    for anchor in ["1:2:1", "1:2:3"] {
        db.add_flat_bookmark(&bookmark(anchor, RewayahId::Warsh))
            .expect("bookmark");
    }
    assert_eq!(
        bookmarks(&warsh),
        [unit("1:2", &["1:2:1"]), unit("1:3", &["1:2:3"])]
    );
    // Removing one part leaves the other.
    let changes = AnnotationBatchChanges {
        remove_bookmarks: marks(&warsh).remove(0).bookmark_row_keys,
        ..AnnotationBatchChanges::default()
    };
    db.apply_annotation_changes(&changes, 2).expect("remove");
    assert_eq!(bookmarks(&warsh), [unit("1:3", &["1:2:3"])]);
    // In Hafs only rows of the whole verse count, as in RN.
    let hafs = split_units(RewayahId::Hafs, false);
    assert!(bookmarks(&hafs).is_empty());

    db.add_flat_bookmark(&bookmark("1:2", RewayahId::Hafs))
        .expect("bookmark");
    assert_eq!(
        bookmarks(&warsh),
        [unit("1:2", &["1:2"]), unit("1:3", &["1:2", "1:2:3"])]
    );
    assert_eq!(bookmarks(&hafs), [unit("1:2", &["1:2"])]);

    // A verse shows the colour saved at its own anchor before that of a Hafs row.
    let whole = AnnotatedHighlight {
        rewayah_id: RewayahId::Hafs,
        ..anchored("whole", "1:2", HighlightColor::Purple, 9)
    };
    db.upsert_annotated_highlight(&whole).expect("whole");
    db.upsert_annotated_highlight(&anchored("part", "1:2:3", HighlightColor::Green, 1))
        .expect("part");
    db.add_multi_verse_note(&multi_note("n", "1:1", &["1:1", "1:2:1"]))
        .expect("note");
    let all = marks(&warsh);
    let colors: Vec<_> = all.iter().map(|m| m.highlight_color).collect();
    assert_eq!(
        colors,
        [
            None,
            Some(HighlightColor::Purple),
            Some(HighlightColor::Green)
        ]
    );
    assert_eq!(all[2].highlight_row_keys, ["1:2", "1:2:3"]);
    let notes: Vec<_> = all.iter().map(|m| m.note_ids.len()).collect();
    assert_eq!(notes, [1, 1, 0]);
}

// f11-3
#[test]
fn downloads_are_listed_in_the_order_they_were_added() {
    let db = memory();
    for (surah, at) in [(1, 100), (2, 200), (4, 300), (3, 300)] {
        db.record_downloaded_surah(&DownloadedSurah {
            reciter_id: "r".to_owned(),
            rewayat_id: "w".to_owned(),
            surah_number: surah,
            local_path: format!("{surah:03}.mp3"),
            file_size_bytes: 1,
            downloaded_at_ms: at,
        })
        .expect("download");
    }
    let rows = db.list_downloaded_surahs().expect("list");
    let surahs: Vec<u16> = rows.iter().map(|d| d.surah_number).collect();
    assert_eq!(surahs, [1, 2, 4, 3]);
}

// f12-11
#[test]
fn favorite_reciters_are_listed_in_the_order_they_were_added() {
    let db = memory();
    for (id, at) in [
        ("z-minshawi", 1),
        ("m-husary", 2),
        ("a-alafasy", 3),
        ("y", 4),
        ("b", 4),
    ] {
        db.add_favorite_reciter(&FavoriteReciter {
            reciter_id: id.to_owned(),
            rewayat_id: None,
            created_at_ms: at,
        })
        .expect("favorite");
    }
    let ids = |rows: Vec<FavoriteReciter>| -> Vec<String> {
        rows.into_iter().map(|f| f.reciter_id).collect()
    };
    assert_eq!(
        ids(db.list_favorite_reciters().expect("list")),
        ["z-minshawi", "m-husary", "a-alafasy", "y", "b"]
    );
    let picked = db
        .set_favorite_reciters_batch(&["new", "a-alafasy", "z-minshawi"], 10)
        .expect("batch");
    assert_eq!(ids(picked), ["z-minshawi", "a-alafasy", "new"]);
}

// f20-4: port of store/__tests__/mushafSettingsStore.recentReads.test.ts
#[test]
fn recent_reads_follow_the_rn_chains() {
    let db = memory();
    let chips = || -> Vec<(Option<u16>, u16)> {
        let reads = db.list_recent_reads().expect("list");
        reads.iter().map(|r| (r.surah_id, r.page)).collect()
    };
    db.update_active_read(2, 29, 1).expect("turn");
    db.update_active_read(2, 30, 2).expect("turn");
    assert_eq!(chips(), [(Some(2), 30)]);
    db.start_recent_read(2, 30, 3).expect("same page");
    assert_eq!(db.list_recent_reads().expect("list")[0].timestamp_ms, 2);
    db.start_recent_read(36, 440, 4).expect("jump");
    db.update_active_read(36, 441, 5).expect("turn");
    assert_eq!(chips(), [(Some(36), 441), (Some(2), 30)]);
    db.start_recent_read(18, 293, 6).expect("jump");
    db.start_recent_read(2, 30, 7).expect("older place");
    assert_eq!(chips(), [(Some(2), 30), (Some(18), 293), (Some(36), 441)]);
    let resumed = db.resume_recent_read(2, 8).expect("resume");
    assert_eq!((resumed[0].page, resumed[0].timestamp_ms), (441, 8));
    db.resume_recent_read(9, 9).expect("out of range");
    assert_eq!(chips().len(), 3);
    db.clear_recent_reads().expect("clear");
    assert!(chips().is_empty());
    for page in 2..=13 {
        db.start_recent_read(2, page, i64::from(page))
            .expect("jump");
    }
    assert_eq!((chips().len(), chips()[0]), (10, (Some(2), 13)));
}

#[test]
fn recent_reads_imported_from_rn_are_listed_in_order() {
    let db = memory();
    let imported = r#"[{"surahId":18,"page":293,"timestamp":3},{"page":42,"timestamp":2},"junk"]"#;
    db.set_preference("mushaf.recentPages", imported, 1)
        .expect("pref");
    let reads = db.list_recent_reads().expect("list");
    let reads: Vec<_> = reads
        .iter()
        .map(|r| (r.surah_id, r.page, r.timestamp_ms))
        .collect();
    assert_eq!(reads, [(Some(18), 293, 3), (None, 42, 2)]);
}

// c32-1
#[test]
fn a_new_search_is_first_after_the_clock_went_back() {
    let db = memory();
    let push = |query: &str, at: i64| -> Vec<String> {
        let rows = db.push_search_history("quran", query, None, 3, at);
        rows.expect("push").into_iter().map(|r| r.query).collect()
    };
    for (query, at) in [("a", 1000), ("b", 1001), ("c", 1002)] {
        push(query, at);
    }
    assert_eq!(push("d", 10), ["d", "c", "b"]);
    assert_eq!(push("b", 11), ["b", "d", "c"]);

    for i in 0..11 {
        let items = db
            .push_recent_search_item(&RecentSearchItem {
                kind: RecentSearchItemKind::Surah,
                target_id: i.to_string(),
                positions: Vec::new(),
                display_label: None,
                payload_json: None,
                timestamp_ms: if i == 10 { 5 } else { 10_000 + i },
            })
            .expect("push item");
        assert_eq!(items[0].target_id, i.to_string());
        assert!(items.len() <= 10);
    }
}

fn stored_upload(id: &str, title: &str, path: &str) -> UserUpload {
    UserUpload {
        id: id.to_owned(),
        local_path: path.to_owned(),
        original_filename: path.to_owned(),
        title: Some(title.to_owned()),
        reciter_id: None,
        custom_reciter_id: None,
        surah_number: None,
        start_verse: None,
        end_verse: None,
        duration_ms: None,
        upload_type: None,
        category: None,
        rewayah: None,
        style: None,
        recording_type: None,
        is_personal: false,
        created_at_ms: 1,
        updated_at_ms: 1,
    }
}

// c33-1
#[test]
fn an_upload_with_a_long_title_can_be_organized() {
    let db = memory();
    let long = "a".repeat(120);
    db.upsert_user_upload(&stored_upload("u", &long, "u.mp3"))
        .expect("upload");
    let organize = |title: FieldPatch<String>, upload_type: UserUploadType| {
        let update = UserUploadOrganizeUpdate {
            upload_type: FieldPatch::Set(upload_type),
            surah_number: FieldPatch::Set(18),
            title,
            ..UserUploadOrganizeUpdate::default()
        };
        let saved = db.organize_user_upload("u", &update, 2);
        saved.expect("organize").expect("upload").title
    };
    let kept = organize(FieldPatch::Keep, UserUploadType::Surah);
    assert_eq!(kept.as_deref(), Some(long.as_str()));
    let same = organize(FieldPatch::Set(long.clone()), UserUploadType::Surah);
    assert_eq!(same.as_deref(), Some(long.as_str()));
    // 160 scalars: 80 letters, each with a combining mark.
    let marked = "\u{0628}\u{064E}".repeat(80);
    let cut = organize(FieldPatch::Set(marked.clone()), UserUploadType::Other).expect("title");
    assert_eq!(cut.chars().count(), UPLOAD_OTHER_TITLE_MAX_LEN);
    assert!(marked.starts_with(&cut));
    let blank = organize(FieldPatch::Set("  ".to_owned()), UserUploadType::Other);
    assert_eq!(blank, None);
}

// c33-2
#[test]
fn an_upload_committed_during_the_orphan_sweep_is_not_an_orphan() {
    let dir = TempDir::new("orphan");
    let uploads: &Path = &dir.0.join("user-recitations");
    std::fs::create_dir_all(uploads).expect("mkdir");
    let db = UserDb::open(dir.db_path()).expect("open");
    std::thread::scope(|scope| {
        let importer = scope.spawn(|| {
            for i in 0..300 {
                let name = format!("{i}.mp3");
                db.upsert_user_upload(&stored_upload(&name, "t", &name))
                    .expect("row");
                std::fs::write(uploads.join(&name), b"x").expect("file");
            }
        });
        while !importer.is_finished() {
            let report = db.detect_orphan_upload_files(uploads).expect("sweep");
            assert_eq!(report.orphan_paths, Vec::<String>::new());
        }
    });
}

// c16-5 (core part)
#[test]
fn queued_tasbih_taps_apply_all_or_none() {
    let dir = TempDir::new("tasbih");
    let db = UserDb::open(dir.db_path()).expect("open");
    let op = |key: &str, reset: bool, increments: u32| TasbihOp {
        dhikr_key: key.to_owned(),
        reset,
        increments,
        target_count: 33,
    };
    let ops = [op("91", false, 33), op("95", false, 10)];
    let count = |key: &str| {
        let progress = db.get_tasbih_progress(key, "2026-01-02").expect("get");
        progress.map(|p| (p.count, p.completed))
    };
    let conn = Connection::open(dir.db_path()).expect("raw");
    conn.execute_batch(
        "CREATE TRIGGER fail BEFORE INSERT ON tasbih_daily_counts WHEN NEW.dhikr_key = '95'
         BEGIN SELECT RAISE(ABORT, 'x'); END;",
    )
    .expect("trigger");
    assert!(db.apply_tasbih_ops("2026-01-02", &ops, 1).is_err());
    assert_eq!(count("91"), None);
    conn.execute_batch("DROP TRIGGER fail;").expect("drop");
    db.apply_tasbih_ops("2026-01-02", &ops, 1).expect("apply");
    assert_eq!(
        (count("91"), count("95")),
        (Some((33, true)), Some((10, false)))
    );
    let more = [op("95", false, 25), op("91", true, 2)];
    db.apply_tasbih_ops("2026-01-02", &more, 2).expect("apply");
    assert_eq!(
        (count("91"), count("95")),
        (Some((2, false)), Some((35, true)))
    );
}
