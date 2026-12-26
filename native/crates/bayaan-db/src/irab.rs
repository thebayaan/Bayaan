//! Read-only SQLite adapter for `irab-v2.db`.
//!
//! Reads word-level grammatical i'rab, morphology (`word_irab` + interned `texts`), and
//! classical i'rab books (`books`, `passages`, `verse_passages` ordered by `book_id, ord`).
//!
//! Transparently supports **both**:
//! - Pre-PR #522 plain UTF-8 `TEXT` passages (no `meta.passages_encoding`)
//! - PR #522 (`c47320be`) raw-deflate `BLOB` passages (`meta.passages_encoding = 'deflate-raw'`,
//!   decompressed via `flate2::read::DeflateDecoder`)

use std::collections::HashMap;
use std::path::Path;
use std::sync::Mutex;

use bayaan_models::{
    BayaanError, BayaanResult, IrabEntry, IrabEntryKind, IrabPassage, IrabWord, MorphFact, VerseKey,
};
use lru::LruCache;
use rusqlite::types::ValueRef;
use rusqlite::{Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use serde_json::Value as JsonValue;

use crate::sqlite::{
    i64_to_u16, i64_to_u32, lock_mutex, map_sqlite_err, nonzero_cap, open_read_only,
};

/// Canonical `meta.passages_encoding` value for PR #522 compressed `irab-v2.db`.
pub const PASSAGES_ENCODING_DEFLATE_RAW: &str = "deflate-raw";

const VERSE_CACHE_CAP: usize = 128;

/// Metadata for a classical i'rab book from the `books` table.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct IrabBook {
    pub id: u32,
    pub name_ar: String,
    pub author_ar: String,
}

/// Classical i'rab book with its ordered, deduplicated passages across one or more verses
/// (Word Study `'books'` tab).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct IrabBookPassages {
    pub book_id: u32,
    pub book_name_ar: String,
    pub author_ar: String,
    pub passages: Vec<IrabPassage>,
}

/// Book passages and the verses, of those asked for, that they discuss
/// (`VerseBooksGroup` in `services/irab/irabFormat.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct IrabVerseBooksGroup {
    /// In the order given.
    pub verse_keys: Vec<VerseKey>,
    pub books: Vec<IrabBookPassages>,
}

struct IrabInner {
    conn: Connection,
    word_cache: LruCache<VerseKey, Vec<IrabWord>>,
    passage_cache: LruCache<VerseKey, Vec<IrabPassage>>,
}

/// Thread-safe, read-only SQLite adapter for `irab-v2.db`.
pub struct IrabDb {
    inner: Mutex<IrabInner>,
    texts: HashMap<u32, String>,
    passages_encoding: Option<String>,
    books: Vec<IrabBook>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<IrabDb>();
};

impl IrabDb {
    /// Opens `irab-v2.db` in strict read-only mode, interning `texts` and reading `meta`.
    pub fn open(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let conn = open_read_only(path)?;
        Self::from_connection(conn)
    }

    /// Wraps an already-open `rusqlite::Connection` (intended for synthetic in-memory tests).
    pub fn from_connection(conn: Connection) -> BayaanResult<Self> {
        let passages_encoding: Option<String> = conn
            .query_row(
                "SELECT value FROM meta WHERE key = 'passages_encoding'",
                [],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?;

        let mut texts = HashMap::new();
        {
            let mut stmt = conn
                .prepare("SELECT id, text FROM texts")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((row.get::<_, i64>(0)?, row.get::<_, String>(1)?))
                })
                .map_err(map_sqlite_err)?;
            for row in rows {
                let (id_i, text) = row.map_err(map_sqlite_err)?;
                texts.insert(i64_to_u32(id_i, "texts.id")?, text);
            }
        }

        let mut books = Vec::new();
        {
            let mut stmt = conn
                .prepare("SELECT id, name_ar, author_ar FROM books ORDER BY id")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, i64>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, String>(2)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            for row in rows {
                let (id_i, name_ar, author_ar) = row.map_err(map_sqlite_err)?;
                books.push(IrabBook {
                    id: i64_to_u32(id_i, "books.id")?,
                    name_ar,
                    author_ar,
                });
            }
        }

        Ok(Self {
            inner: Mutex::new(IrabInner {
                conn,
                word_cache: LruCache::new(nonzero_cap(VERSE_CACHE_CAP)),
                passage_cache: LruCache::new(nonzero_cap(VERSE_CACHE_CAP)),
            }),
            texts,
            passages_encoding,
            books,
        })
    }

    /// Value of `meta.passages_encoding` (`Some("deflate-raw")` for PR #522 compressed DBs).
    pub fn passages_encoding(&self) -> Option<&str> {
        self.passages_encoding.as_deref()
    }

    /// True when the opened `irab-v2.db` uses PR #522 `deflate-raw` passage compression.
    pub fn is_compressed(&self) -> bool {
        self.passages_encoding.as_deref() == Some(PASSAGES_ENCODING_DEFLATE_RAW)
    }

    /// Number of interned strings loaded from `texts`.
    pub fn interned_text_count(&self) -> usize {
        self.texts.len()
    }

    /// Lists all classical i'rab books present in the database (`ORDER BY id`).
    pub fn books(&self) -> Vec<IrabBook> {
        self.books.clone()
    }

    /// Returns all word-level i'rab and morphology records for a Hafs verse (ordered by `position`).
    pub fn irab_for_verse(&self, verse_key: VerseKey) -> BayaanResult<Vec<IrabWord>> {
        verse_key.validate()?;
        let mut inner = lock_mutex(&self.inner, "irab")?;
        if let Some(cached) = inner.word_cache.get(&verse_key) {
            return Ok(cached.clone());
        }

        let key_str = verse_key.as_key_string();
        let mut words = Vec::new();
        {
            let mut stmt = inner
                .conn
                .prepare(
                    "SELECT position, entries, agreed, morph
                       FROM word_irab
                      WHERE verse_key = ?1
                      ORDER BY position",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([&key_str], |row| {
                    Ok((
                        row.get::<_, i64>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, String>(3)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            for row in rows {
                let (pos_i, entries_json, agreed_i, morph_json) = row.map_err(map_sqlite_err)?;
                words.push(IrabWord {
                    verse_key,
                    position: i64_to_u16(pos_i, "word_irab.position")?,
                    entries: decode_irab_entries(&entries_json, &self.texts),
                    agreed: agreed_i == 1,
                    morph: decode_morph_facts(&morph_json, &self.texts),
                });
            }
        }

        inner.word_cache.put(verse_key, words.clone());
        Ok(words)
    }

    /// Returns the i'rab record for a single 1-based WBW word position in a verse.
    pub fn irab_for_word(
        &self,
        verse_key: VerseKey,
        position: u16,
    ) -> BayaanResult<Option<IrabWord>> {
        if position == 0 {
            return Ok(None);
        }
        let words = self.irab_for_verse(verse_key)?;
        Ok(words.into_iter().find(|w| w.position == position))
    }

    /// Returns all classical book passages discussing `verse_key`, ordered by `book_id, ord`.
    ///
    /// Transparently handles both uncompressed UTF-8 `TEXT` and `deflate-raw` `BLOB` payloads.
    pub fn passages_for_verse(&self, verse_key: VerseKey) -> BayaanResult<Vec<IrabPassage>> {
        verse_key.validate()?;
        let mut inner = lock_mutex(&self.inner, "irab")?;
        if let Some(cached) = inner.passage_cache.get(&verse_key) {
            return Ok(cached.clone());
        }

        let key_str = verse_key.as_key_string();
        let is_deflate = self.is_compressed();
        let mut passages = Vec::new();
        {
            let mut stmt = inner
                .conn
                .prepare(
                    "SELECT p.id, b.id, b.name_ar, b.author_ar, p.part, p.page, p.text
                       FROM verse_passages v
                       JOIN books b ON b.id = v.book_id
                       JOIN passages p ON p.id = v.passage_id
                      WHERE v.verse_key = ?1
                      ORDER BY v.book_id, v.ord",
                )
                .map_err(map_sqlite_err)?;

            let mut rows = stmt.query([&key_str]).map_err(map_sqlite_err)?;
            while let Some(row) = rows.next().map_err(map_sqlite_err)? {
                passages.push(read_passage_row(row, is_deflate)?);
            }
        }

        inner.passage_cache.put(verse_key, passages.clone());
        Ok(passages)
    }

    /// Fetches a single passage by its primary key `passages.id`.
    pub fn passage_by_id(&self, passage_id: u32) -> BayaanResult<Option<IrabPassage>> {
        let inner = lock_mutex(&self.inner, "irab")?;
        let is_deflate = self.is_compressed();
        let mut stmt = inner
            .conn
            .prepare(
                "SELECT p.id, b.id, b.name_ar, b.author_ar, p.part, p.page, p.text
                   FROM passages p
                   JOIN books b ON b.id = p.book_id
                  WHERE p.id = ?1",
            )
            .map_err(map_sqlite_err)?;
        let mut rows = stmt
            .query([i64::from(passage_id)])
            .map_err(map_sqlite_err)?;
        match rows.next().map_err(map_sqlite_err)? {
            Some(row) => Ok(Some(read_passage_row(row, is_deflate)?)),
            None => Ok(None),
        }
    }

    /// Aggregates and deduplicates classical i'rab book passages across `verse_keys`,
    /// grouped by canonical `book_id` order. It does not say which verses a passage discusses;
    /// [`Self::book_passage_groups_for_verses`] does.
    pub fn book_passages_for_verses(
        &self,
        verse_keys: &[VerseKey],
    ) -> BayaanResult<Vec<IrabBookPassages>> {
        let mut by_book: std::collections::BTreeMap<u32, IrabBookPassages> =
            std::collections::BTreeMap::new();
        let mut seen_passage_ids = std::collections::HashSet::new();

        for &vk in verse_keys {
            let passages = self.passages_for_verse(vk)?;
            for passage in passages {
                if !seen_passage_ids.insert(passage.id) {
                    continue;
                }
                let entry = by_book
                    .entry(passage.book_id)
                    .or_insert_with(|| IrabBookPassages {
                        book_id: passage.book_id,
                        book_name_ar: passage.book_name_ar.clone(),
                        author_ar: passage.author_ar.clone(),
                        passages: Vec::new(),
                    });
                entry.passages.push(passage);
            }
        }

        Ok(by_book.into_values().collect())
    }

    /// Returns the book passages of `verse_keys` with each passage once, in the group of exactly
    /// the verses that have it (`mergeBookPassages` in `services/irab/irabFormat.ts`).
    ///
    /// Groups, books and passages keep the order they first appear in, verse by verse. A verse
    /// with no passage of its own makes no group.
    pub fn book_passage_groups_for_verses(
        &self,
        verse_keys: &[VerseKey],
    ) -> BayaanResult<Vec<IrabVerseBooksGroup>> {
        let mut verses_of: HashMap<u32, Vec<VerseKey>> = HashMap::new();
        let mut passages = Vec::new();
        for &verse_key in verse_keys {
            for passage in self.passages_for_verse(verse_key)? {
                let verses = verses_of.entry(passage.id).or_default();
                if verses.is_empty() {
                    passages.push(passage);
                }
                if !verses.contains(&verse_key) {
                    verses.push(verse_key);
                }
            }
        }

        let mut groups: Vec<IrabVerseBooksGroup> = Vec::new();
        for passage in passages {
            let verses = verses_of.remove(&passage.id).unwrap_or_default();
            let group_at = groups
                .iter()
                .position(|group| group.verse_keys == verses)
                .unwrap_or_else(|| {
                    groups.push(IrabVerseBooksGroup {
                        verse_keys: verses,
                        books: Vec::new(),
                    });
                    groups.len() - 1
                });
            let books = &mut groups[group_at].books;
            let book_at = books
                .iter()
                .position(|book| book.book_id == passage.book_id)
                .unwrap_or_else(|| {
                    books.push(IrabBookPassages {
                        book_id: passage.book_id,
                        book_name_ar: passage.book_name_ar.clone(),
                        author_ar: passage.author_ar.clone(),
                        passages: Vec::new(),
                    });
                    books.len() - 1
                });
            books[book_at].passages.push(passage);
        }
        Ok(groups)
    }
}

fn read_passage_row(row: &rusqlite::Row<'_>, is_deflate_raw: bool) -> BayaanResult<IrabPassage> {
    let id = i64_to_u32(row.get::<_, i64>(0).map_err(map_sqlite_err)?, "passages.id")?;
    let book_id = i64_to_u32(row.get::<_, i64>(1).map_err(map_sqlite_err)?, "books.id")?;
    let book_name_ar: String = row.get(2).map_err(map_sqlite_err)?;
    let author_ar: String = row.get(3).map_err(map_sqlite_err)?;
    let part: Option<String> = row
        .get::<_, Option<String>>(4)
        .map_err(map_sqlite_err)?
        .filter(|s| !s.is_empty());
    let page: Option<String> = row
        .get::<_, Option<String>>(5)
        .map_err(map_sqlite_err)?
        .filter(|s| !s.is_empty());
    let text_ref = row.get_ref(6).map_err(map_sqlite_err)?;
    let text = decode_passage_text(text_ref, is_deflate_raw)?;

    Ok(IrabPassage {
        id,
        book_id,
        book_name_ar,
        author_ar,
        part,
        page,
        text,
    })
}

fn decode_passage_text(val: ValueRef<'_>, is_deflate_raw: bool) -> BayaanResult<String> {
    match val {
        ValueRef::Text(bytes) => std::str::from_utf8(bytes).map(str::to_owned).map_err(|e| {
            BayaanError::SerializationError {
                message: format!("invalid UTF-8 in irab passage text: {e}"),
            }
        }),
        ValueRef::Blob(bytes) => {
            if is_deflate_raw {
                crate::inflate_raw_utf8(bytes)
            } else {
                crate::inflate_raw_utf8(bytes).or_else(|_| {
                    std::str::from_utf8(bytes).map(str::to_owned).map_err(|e| {
                        BayaanError::DecompressionError {
                            message: format!("failed to decode passage blob: {e}"),
                        }
                    })
                })
            }
        }
        other => Err(BayaanError::DatabaseError {
            message: format!(
                "unexpected SQLite type for passages.text: {:?}",
                other.data_type()
            ),
        }),
    }
}

/// Decodes `word_irab.entries` JSON (`[[kind_code, label_id, text_id, span_from?, span_to?], ...]`).
pub(crate) fn decode_irab_entries(json: &str, texts: &HashMap<u32, String>) -> Vec<IrabEntry> {
    let Ok(JsonValue::Array(rows)) = serde_json::from_str::<JsonValue>(json) else {
        return Vec::new();
    };
    let mut out = Vec::with_capacity(rows.len());
    for item in rows {
        let Some(arr) = item.as_array() else {
            continue;
        };
        if arr.len() < 3 {
            continue;
        }
        let Some(kind_code) = arr[0].as_str() else {
            continue;
        };
        let Some(kind) = IrabEntryKind::from_code(kind_code) else {
            continue;
        };
        let Some(label_id) = arr[1].as_u64().and_then(|n| u32::try_from(n).ok()) else {
            continue;
        };
        let Some(body_id) = arr[2].as_u64().and_then(|n| u32::try_from(n).ok()) else {
            continue;
        };
        let (Some(label), Some(text)) = (texts.get(&label_id), texts.get(&body_id)) else {
            continue;
        };
        let (span_from, span_to) = if arr.len() >= 5 {
            match (arr[3].as_str(), arr[4].as_str()) {
                (Some(from), Some(to)) => (Some(from.to_owned()), Some(to.to_owned())),
                _ => (None, None),
            }
        } else {
            (None, None)
        };
        out.push(IrabEntry {
            kind,
            label: label.clone(),
            text: text.clone(),
            span_from,
            span_to,
        });
    }
    out
}

/// Decodes `word_irab.morph` JSON (`[[label_id, value_id], ...]`).
pub(crate) fn decode_morph_facts(json: &str, texts: &HashMap<u32, String>) -> Vec<MorphFact> {
    let Ok(JsonValue::Array(rows)) = serde_json::from_str::<JsonValue>(json) else {
        return Vec::new();
    };
    let mut out = Vec::with_capacity(rows.len());
    for item in rows {
        let Some(arr) = item.as_array() else {
            continue;
        };
        if arr.len() < 2 {
            continue;
        }
        let Some(label_id) = arr[0].as_u64().and_then(|n| u32::try_from(n).ok()) else {
            continue;
        };
        let Some(value_id) = arr[1].as_u64().and_then(|n| u32::try_from(n).ok()) else {
            continue;
        };
        if let (Some(label), Some(value)) = (texts.get(&label_id), texts.get(&value_id)) {
            out.push(MorphFact {
                label: label.clone(),
                value: value.clone(),
            });
        }
    }
    out
}
