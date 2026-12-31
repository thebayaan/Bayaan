// @ai-generated
//! An install of the RN app as it is since Quran Foundation: account-scoped annotations and
//! reading place, translations under Quran Foundation ids with their footnotes. The table
//! definitions are those of `services/database/migrations/userSync*.ts` and
//! `services/translation/TranslationDbService.ts`, the keys those of
//! `services/mushaf/MushafSessionStore.ts`.

use super::*;
use bayaan_db::mmkv_v4::{MMKV_STORE_MUSHAF_SESSION, MmkvV4Builder};
use bayaan_ffi::user_v2_types::FfiHighlightColor;

const ACCOUNT: &str = "acct-1";
const ACCOUNT_SCOPE: &str = "qf:acct-1";
/// An account that signed out earlier, whose highlights never reached Quran.com.
const LEFT_SCOPE: &str = "qf:acct-0";

/// `user_sync_v1`: the annotation tables rebuilt with an owner, and the sync tables. `account`
/// rows go in before or after the guest's, so that no order of the table gives the right answer.
fn migrate_to_user_sync(install: &Install, account_rows_first: bool, account_rows: &str) {
    let db = Connection::open(install.sqlite("verse-annotations.db")).expect("annotations");
    db.execute_batch(
        "ALTER TABLE bookmarks RENAME TO bookmarks_legacy;
         ALTER TABLE notes RENAME TO notes_legacy;
         ALTER TABLE highlights RENAME TO highlights_legacy;
         DROP INDEX idx_bookmarks_surah;
         DROP INDEX idx_notes_surah;
         DROP INDEX idx_highlights_surah;
         CREATE TABLE bookmarks (
           id TEXT PRIMARY KEY,
           owner_scope TEXT NOT NULL DEFAULT 'guest',
           verse_key TEXT NOT NULL,
           surah_number INTEGER NOT NULL,
           ayah_number INTEGER NOT NULL,
           created_at INTEGER NOT NULL,
           rewayah_id TEXT NOT NULL DEFAULT 'hafs',
           remote_id TEXT,
           server_created_at INTEGER,
           server_updated_at INTEGER
         );
         CREATE TABLE notes (
           id TEXT PRIMARY KEY,
           owner_scope TEXT NOT NULL DEFAULT 'guest',
           verse_key TEXT NOT NULL,
           surah_number INTEGER NOT NULL,
           ayah_number INTEGER NOT NULL,
           content TEXT NOT NULL,
           verse_keys TEXT,
           created_at INTEGER NOT NULL,
           updated_at INTEGER NOT NULL,
           rewayah_id TEXT NOT NULL DEFAULT 'hafs',
           remote_id TEXT,
           server_created_at INTEGER,
           server_updated_at INTEGER
         );
         CREATE TABLE highlights (
           id TEXT PRIMARY KEY,
           owner_scope TEXT NOT NULL DEFAULT 'guest',
           verse_key TEXT NOT NULL,
           surah_number INTEGER NOT NULL,
           ayah_number INTEGER NOT NULL,
           color TEXT NOT NULL,
           created_at INTEGER NOT NULL,
           rewayah_id TEXT NOT NULL DEFAULT 'hafs',
           remote_id TEXT,
           server_created_at INTEGER,
           server_updated_at INTEGER
         );
         CREATE UNIQUE INDEX idx_bookmarks_owner_verse_key ON bookmarks(owner_scope, verse_key);
         CREATE INDEX idx_notes_owner_verse_key ON notes(owner_scope, verse_key);
         CREATE UNIQUE INDEX idx_highlights_owner_verse_key ON highlights(owner_scope, verse_key);
         CREATE TABLE qf_sync_state (
           owner_scope TEXT PRIMARY KEY,
           last_mutation_at TEXT,
           last_successful_sync_at INTEGER,
           created_at INTEGER NOT NULL,
           updated_at INTEGER NOT NULL
         );
         CREATE TABLE qf_sync_outbox (
           local_operation_id TEXT PRIMARY KEY,
           owner_scope TEXT NOT NULL,
           account_id TEXT NOT NULL,
           resource TEXT NOT NULL,
           mutation_type TEXT NOT NULL,
           local_id TEXT,
           remote_id TEXT,
           payload_json TEXT NOT NULL,
           base_server_updated_at INTEGER,
           attempts INTEGER NOT NULL DEFAULT 0,
           next_attempt_at INTEGER,
           created_at INTEGER NOT NULL
         );",
    )
    .expect("user_sync_v1");
    let copy_guest = "
        INSERT INTO bookmarks (id, owner_scope, verse_key, surah_number, ayah_number, created_at,
                               rewayah_id)
          SELECT id, 'guest', verse_key, surah_number, ayah_number, created_at,
                 COALESCE(rewayah_id, 'hafs') FROM bookmarks_legacy;
        INSERT INTO notes (id, owner_scope, verse_key, surah_number, ayah_number, content,
                           verse_keys, created_at, updated_at, rewayah_id)
          SELECT id, 'guest', verse_key, surah_number, ayah_number, content, verse_keys,
                 created_at, updated_at, COALESCE(rewayah_id, 'hafs') FROM notes_legacy;
        INSERT INTO highlights (id, owner_scope, verse_key, surah_number, ayah_number, color,
                                created_at, rewayah_id)
          SELECT id, 'guest', verse_key, surah_number, ayah_number, color, created_at,
                 COALESCE(rewayah_id, 'hafs') FROM highlights_legacy;";
    let order = if account_rows_first {
        [account_rows, copy_guest]
    } else {
        [copy_guest, account_rows]
    };
    for sql in order {
        db.execute_batch(sql).expect("rows");
    }
    db.execute_batch(
        "DROP TABLE bookmarks_legacy; DROP TABLE notes_legacy; DROP TABLE highlights_legacy;",
    )
    .expect("legacy tables");
}

/// The highlights of one account on 1:1, which the guest has marked yellow, and on 3:7.
fn highlights_of(scope: &str, id: &str, color: &str) -> String {
    format!(
        "INSERT INTO highlights (id, owner_scope, verse_key, surah_number, ayah_number, color,
                                 created_at)
         VALUES ('{id}-1', '{scope}', '1:1', 1, 1, '{color}', {T0}),
                ('{id}-2', '{scope}', '3:7', 3, 7, 'green', {T0});"
    )
}

/// The guest page, and the account's beside it (`MushafSessionStore.ts`).
fn write_reading_places(install: &Install) {
    let page = format!("lastReadPage:qf:{ACCOUNT}");
    let mut store = MmkvV4Builder::new();
    store
        .put_f64("lastReadPage", 42.0)
        .put_f64("lastReadSurahId", 2.0)
        .put_f64("lastReadSurahPage", 42.0)
        .put_f64(&page, 440.0)
        .put_f64(&format!("{page}:surahId"), 36.0)
        .put_f64(&format!("{page}:surahPage"), 440.0)
        .put_f64(&format!("{page}:updatedAt"), (T0 + 5_000) as f64);
    let dir = install.0.join("AppGroup");
    std::fs::create_dir_all(&dir).expect("app group");
    store
        .write_to_dir(&dir, MMKV_STORE_MUSHAF_SESSION)
        .expect("session store");
}

/// The settings store with the chosen translation and the active recent read, `(page, time)`.
fn write_settings(install: &Install, translation: &str, (page, at): (u16, i64)) {
    let mut saved = stores();
    saved.insert(
        "mushaf-settings".to_owned(),
        json!({"state": {"selectedTranslationId": translation, "wbwTranslationId": "59",
                "recentPages": [{"surahId": 36, "page": page, "timestamp": at}]},
            "version": 23})
        .to_string(),
    );
    write_ios_async_storage(&install.0.join("AsyncStorage"), &saved).expect("stores");
}

/// `TranslationDbService.ts`: the footnote table, the downloaded Saheeh (20) and Pickthall (19).
fn download_qf_translations(install: &Install) {
    let db = Connection::open(install.sqlite("translations.db")).expect("translations");
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS translation_footnotes (
           identifier TEXT NOT NULL,
           footnote_id TEXT NOT NULL,
           text TEXT NOT NULL,
           PRIMARY KEY (identifier, footnote_id)
         );
         INSERT INTO translation_metadata VALUES
           ('20', 'Saheeh International', 'Saheeh International', 'English', 'ltr', 1, 1),
           ('19', 'Pickthall', 'Pickthall', 'English', 'ltr', 1, 2);
         INSERT INTO translations VALUES
           ('20', '1:1', 1, 1, 'In the name of Allah<sup foot_note=1>1</sup>'),
           ('19', '1:1', 1, 1, 'In the name<a class=f><sup foot_note=254011>1</sup></a> of Allah'),
           ('19', '1:2', 1, 2, 'Praise be &quot;to&quot; Allah');
         INSERT INTO translation_footnotes VALUES
           ('20', '1', 'Of Saheeh'),
           ('19', '254011', '<p>A note &amp; more</p><p>Its second part</p>');",
    )
    .expect("downloads");
}

fn highlight(engine: &BayaanEngine, verse_key: &str) -> Option<FfiHighlightColor> {
    engine
        .list_annotated_highlights()
        .expect("highlights")
        .into_iter()
        .find(|h| h.verse_key == verse_key)
        .map(|h| h.color)
}

#[test]
fn a_signed_in_reader_finds_what_the_account_showed() {
    let install = Install::new("qf_in");
    install.fill();
    let account = highlights_of(ACCOUNT_SCOPE, "account", "blue")
        + &highlights_of(LEFT_SCOPE, "left", "purple")
        + &format!(
            "INSERT INTO bookmarks (id, owner_scope, verse_key, surah_number, ayah_number,
                                    created_at)
             VALUES ('account-mark', '{ACCOUNT_SCOPE}', '2:2', 2, 2, {T0});
             INSERT INTO notes (id, owner_scope, verse_key, surah_number, ayah_number, content,
                                created_at, updated_at)
             VALUES ('account-note', '{ACCOUNT_SCOPE}', '4:1', 4, 1, 'Signed in', {T0}, {T0});
             INSERT INTO qf_sync_state VALUES ('{ACCOUNT_SCOPE}', '7', {T0}, {T0}, {T0});"
        );
    migrate_to_user_sync(&install, false, &account);
    write_reading_places(&install);
    // The reader reports the page it shows again after saving it.
    write_settings(&install, "20", (440, T0 + 6_000));
    download_qf_translations(&install);
    let engine = install.upgrade();

    // One mark a verse: the account's, before the guest's and a signed-out account's.
    assert_eq!(highlight(&engine, "1:1"), Some(FfiHighlightColor::Blue));
    assert_eq!(highlight(&engine, "3:7"), Some(FfiHighlightColor::Green));
    assert_eq!(highlight(&engine, "1:2"), Some(FfiHighlightColor::Green));
    let bookmarks = engine.list_flat_bookmarks().expect("bookmarks");
    assert_eq!(bookmarks.len(), 15);
    let shared = bookmarks.iter().find(|b| b.verse_key == "2:2");
    assert_eq!(shared.map(|b| b.rewayah_id), Some(RewayahId::Hafs));
    assert_eq!(engine.list_multi_verse_notes().expect("notes").len(), 7);

    // The account's page and its surah, not the page left from before signing in.
    let reading = engine
        .get_mushaf_session_state()
        .expect("session")
        .expect("a page");
    assert_eq!(reading.page, 440);
    assert_eq!(reading.last_verse_key.map(|v| v.surah), Some(36));

    // The downloaded Saheeh is the bundled one.
    let settings = engine.get_app_settings().expect("settings");
    assert_eq!(settings.active_translation_ids, ["saheeh"]);
    let catalog = engine.list_translation_catalog(None).expect("catalogue");
    assert!(catalog.iter().all(|e| e.identifier != "20"));
    let pickthall = catalog.iter().find(|e| e.identifier == "19").expect("19");
    assert_eq!(pickthall.language, "en");

    // Another download keeps its footnotes, under markers the apps can open.
    let verse = engine
        .get_verse_translations(1, 1, vec!["19".to_owned()])
        .expect("verse")
        .remove(0);
    assert_eq!(
        verse.raw_text,
        "In the name<sup foot_note=\"254011\">1</sup> of Allah"
    );
    assert_eq!(verse.text, "In the name of Allah");
    assert_eq!(
        verse.footnotes.get("254011").map(String::as_str),
        Some("A note & more\n\nIts second part")
    );
    let second = engine
        .get_verse_translations(1, 2, vec!["19".to_owned()])
        .expect("verse")
        .remove(0);
    assert_eq!(second.raw_text, "Praise be \"to\" Allah");
    assert!(second.footnotes.is_empty());

    // Running it again changes nothing.
    install.import(&engine);
    assert_eq!(highlight(&engine, "1:1"), Some(FfiHighlightColor::Blue));
}

#[test]
fn a_signed_out_reader_finds_what_the_guest_showed() {
    let install = Install::new("qf_out");
    install.fill();
    // Signing out removed the account's state, bookmarks and notes. Highlights that never
    // reached Quran.com stay, and so does the reading place in MMKV.
    let left = highlights_of(ACCOUNT_SCOPE, "account", "blue");
    migrate_to_user_sync(&install, true, &left);
    write_reading_places(&install);
    write_settings(&install, "20", (440, T0));
    let engine = install.upgrade();

    assert_eq!(highlight(&engine, "1:1"), Some(FfiHighlightColor::Yellow));
    // The only copy of what was not synced is kept.
    assert_eq!(highlight(&engine, "3:7"), Some(FfiHighlightColor::Green));
    let reading = engine
        .get_mushaf_session_state()
        .expect("session")
        .expect("a page");
    assert_eq!(reading.page, 42);
    assert_eq!(reading.last_verse_key.map(|v| v.surah), Some(2));
    // Not downloaded yet, and the same edition all the same.
    let settings = engine.get_app_settings().expect("settings");
    assert_eq!(settings.active_translation_ids, ["saheeh"]);
}

/// An account that is still in the database, last synced at `synced_at`, with its page saved at
/// `T0 + 5 s`; the reader last on the guest's page 42 at `read_at`. The page and the colour of 1:1
/// after the upgrade.
fn upgrade_with_an_account(
    name: &str,
    synced_at: i64,
    read_at: i64,
) -> (u16, Option<FfiHighlightColor>) {
    let install = Install::new(name);
    install.fill();
    let account = highlights_of(ACCOUNT_SCOPE, "account", "blue")
        + &format!(
            "INSERT INTO qf_sync_state
             VALUES ('{ACCOUNT_SCOPE}', '7', {synced_at}, {T0}, {synced_at});"
        );
    migrate_to_user_sync(&install, true, &account);
    write_reading_places(&install);
    write_settings(&install, "20", (42, read_at));
    let engine = install.upgrade();
    let reading = engine
        .get_mushaf_session_state()
        .expect("session")
        .expect("a page");
    (reading.page, highlight(&engine, "1:1"))
}

#[test]
fn a_reader_whose_session_ran_out_finds_what_the_guest_showed() {
    // The app dropped the session without removing anything, and the reader went on a day later.
    assert_eq!(
        upgrade_with_an_account("qf_expired", T0 + 6_000, T0 + 86_400_000),
        (42, Some(FfiHighlightColor::Yellow))
    );
}

#[test]
fn an_older_page_from_another_device_is_still_the_accounts() {
    // Read as a guest, then signed in: the sync brought in a page saved before that read.
    assert_eq!(
        upgrade_with_an_account("qf_synced", T0 + 60_000, T0 + 30_000),
        (440, Some(FfiHighlightColor::Blue))
    );
}
