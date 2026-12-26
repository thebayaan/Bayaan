//! Unit tests of the RN annotations store.

use super::*;

#[test]
fn rn_annotations_crud_round_trip() {
    let db = RnAnnotationsDb::open_in_memory().expect("in-memory db");
    db.set_bookmarks(&["2:30".to_owned(), "2:31".to_owned()], true, "hafs")
        .expect("bookmark add");
    assert_eq!(db.list_bookmarks().expect("list").len(), 2);

    db.set_highlights(&["2:30".to_owned()], Some("yellow"), "hafs")
        .expect("hl set");
    let hls = db.get_highlights_for_surah(2).expect("hl surah");
    assert_eq!(hls.get("2:30").map(String::as_str), Some("yellow"));

    db.save_note("2:30", &["2:30".to_owned()], "Reflection note", "hafs")
        .expect("note save");
    let note = db.get_note("2:30").expect("get note").expect("present");
    assert_eq!(note.content, "Reflection note");

    db.delete_note("2:30").expect("delete");
    assert!(db.get_note("2:30").expect("after delete").is_none());
}
