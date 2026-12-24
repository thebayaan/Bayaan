//! SQLite adapter for Word-by-Word (WBW) translations & transliterations.
//!
//! Matches Bayaan's multi-language WBW architecture:
//! - Bundled `wbw-en.db` (opened read-only) supplies canonical word rows (`id`, `text_uthmani`,
//!   `text_indopak`, English `translation`, `transliteration`, and `audio_url`), including fixes
//!   for the 3 known upstream `U+FFFD` transliteration glitches (`2:57:10`, `5:2:20`, `24:18:6`).
//! - 55 of its `text_uthmani` words lost a letter to `U+FFFD`. RN never draws that column: it
//!   draws the mushaf's own DigitalKhatt words. Here a damaged word is read from the same
//!   place of `digital-khatt-v2.db`; without that database it is `None`, never damaged text.
//! - Optional full language packs (`wbw-<lang>.db`, read-only) and per-surah on-demand cache
//!   overlays (`wbw-cache-<lang>.db`, WAL read-write) override `translation` by `(verse_key, position)`
//!   without altering Arabic text, transliteration, audio URLs, or word numbering.
//! - Write helpers atomically persist downloaded Quran.com API v4 WBW chapters into
//!   `wbw-cache-<lang>.db`.

use std::collections::HashMap;
use std::path::Path;
use std::sync::Mutex;

use bayaan_models::{BayaanError, BayaanResult, VerseKey, WbwWord};
use lru::LruCache;
use rusqlite::{Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use serde_json::Value as JsonValue;

use crate::sqlite::{
    configure_wal, i64_to_u16, i64_to_u32, lock_mutex, map_sqlite_err, nonzero_cap, open_read_only,
    open_read_write_wal,
};

const WBW_CACHE_CAP: usize = 256;

/// Authoritative QuranCDN Word-by-Word audio base URL (`services/wbw/wordAudio.ts:31`).
pub const WBW_AUDIO_CDN_BASE: &str = "https://audio.qurancdn.com/wbw";

/// Constructs the canonical Hafs Word-by-Word pronunciation MP3 URL strictly from
/// 1-based word-only `word_position` (`services/wbw/wordAudio.ts:6-31`).
///
/// NEVER read the total-token `audio_url` column from `wbw-en.db`: Quran.com's DB
/// column counts stop marks (waqf signs), which misnumbers verses like `2:2` (where
/// word 5 `فِيهِ ۛ` has DB `audio_url = "wbw/002_002_006.mp3"` instead of `005`).
pub fn word_audio_url(surah: u16, ayah: u16, word_position: u16) -> BayaanResult<String> {
    let _ = VerseKey::new(surah, ayah)?;
    if word_position == 0 {
        return Err(BayaanError::InvalidArgument {
            message: "word_position must be >= 1".to_owned(),
        });
    }
    Ok(format!(
        "{WBW_AUDIO_CDN_BASE}/{surah:03}_{ayah:03}_{word_position:03}.mp3"
    ))
}

/// Single localized word translation to persist into `wbw-cache-<lang>.db`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WbwCachedTranslation {
    pub verse_key: VerseKey,
    pub position: u16,
    pub translation: String,
}

struct WbwInner {
    base_conn: Connection,
    /// `digital-khatt-v2.db`, the source of words that `base_conn` holds damaged.
    mushaf_conn: Option<Connection>,
    full_packs: HashMap<String, Connection>,
    cache_overlays: HashMap<String, Connection>,
    base_cache: LruCache<VerseKey, Vec<WbwWord>>,
    localized_cache: LruCache<(String, VerseKey), Vec<WbwWord>>,
}

/// Thread-safe WBW adapter over bundled `wbw-en.db` + optional per-language overlays.
pub struct WbwDb {
    inner: Mutex<WbwInner>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<WbwDb>();
};

impl WbwDb {
    /// Opens bundled `wbw-en.db` in strict read-only mode, with `digital-khatt-v2.db` as the
    /// source of the Arabic words that `wbw-en.db` holds damaged.
    pub fn open(
        base_wbw_path: impl AsRef<Path>,
        mushaf_words_path: Option<&Path>,
    ) -> BayaanResult<Self> {
        let conn = open_read_only(base_wbw_path)?;
        let mushaf_conn = mushaf_words_path.map(open_read_only).transpose()?;
        Ok(Self::from_connections(conn, mushaf_conn))
    }

    /// Wraps an already-open base `wbw-en.db` connection (for synthetic tests).
    pub fn from_connection(base_conn: Connection) -> Self {
        Self::from_connections(base_conn, None)
    }

    /// Wraps already-open `wbw-en.db` and `digital-khatt-v2.db` connections.
    pub fn from_connections(base_conn: Connection, mushaf_conn: Option<Connection>) -> Self {
        Self {
            inner: Mutex::new(WbwInner {
                base_conn,
                mushaf_conn,
                full_packs: HashMap::new(),
                cache_overlays: HashMap::new(),
                base_cache: LruCache::new(nonzero_cap(WBW_CACHE_CAP)),
                localized_cache: LruCache::new(nonzero_cap(WBW_CACHE_CAP)),
            }),
        }
    }

    /// Opens (or creates) a per-language cache overlay DB (`wbw-cache-<lang>.db`) in WAL mode
    /// and ensures its `cached_chapters` / `word_translations` schema exists.
    pub fn attach_cache_overlay(
        &self,
        lang: &str,
        cache_db_path: impl AsRef<Path>,
    ) -> BayaanResult<()> {
        let norm_lang = normalize_lang(lang)?;
        let conn = open_read_write_wal(cache_db_path)?;
        init_cache_overlay_schema(&conn)?;
        self.attach_cache_connection(&norm_lang, conn)
    }

    /// Attaches an already-open cache overlay connection (for synthetic in-memory tests).
    pub fn attach_cache_connection(&self, lang: &str, conn: Connection) -> BayaanResult<()> {
        let norm_lang = normalize_lang(lang)?;
        let _ = configure_wal(&conn);
        init_cache_overlay_schema(&conn)?;
        let mut inner = lock_mutex(&self.inner, "wbw")?;
        inner.cache_overlays.insert(norm_lang.clone(), conn);
        invalidate_lang_cache(&mut inner.localized_cache, &norm_lang);
        Ok(())
    }

    /// Opens a downloaded full language pack (`wbw-<lang>.db`) in strict read-only mode.
    pub fn attach_full_pack(&self, lang: &str, pack_db_path: impl AsRef<Path>) -> BayaanResult<()> {
        let norm_lang = normalize_lang(lang)?;
        let conn = open_read_only(pack_db_path)?;
        let mut inner = lock_mutex(&self.inner, "wbw")?;
        inner.full_packs.insert(norm_lang.clone(), conn);
        invalidate_lang_cache(&mut inner.localized_cache, &norm_lang);
        Ok(())
    }

    /// Convenience helper attaching `wbw-<lang>.db` (if present) and opening/creating
    /// `wbw-cache-<lang>.db` inside `overlay_dir`.
    pub fn attach_language_dir(
        &self,
        lang: &str,
        overlay_dir: impl AsRef<Path>,
    ) -> BayaanResult<()> {
        let norm_lang = normalize_lang(lang)?;
        if is_base_only_lang(&norm_lang) {
            return Ok(());
        }
        let dir = overlay_dir.as_ref();
        let pack_path = dir.join(format!("wbw-{norm_lang}.db"));
        if pack_path.exists() {
            self.attach_full_pack(&norm_lang, &pack_path)?;
        }
        let cache_path = dir.join(format!("wbw-cache-{norm_lang}.db"));
        self.attach_cache_overlay(&norm_lang, &cache_path)?;
        Ok(())
    }

    /// Returns bundled English WBW words for `verse_key`, ordered by 1-based `position`.
    pub fn words_for_verse(&self, verse_key: VerseKey) -> BayaanResult<Vec<WbwWord>> {
        self.words_for_verse_in_lang(verse_key, "en")
    }

    /// Returns WBW words for `verse_key` with localized translations overlaid for `lang`.
    ///
    /// Lookup order:
    /// 1. Attached full pack (`wbw-<lang>.db`) if present
    /// 2. Attached per-surah cache (`wbw-cache-<lang>.db`) if `verse_key.surah` is marked cached
    /// 3. Bundled English fallback (`wbw-en.db`)
    pub fn words_for_verse_in_lang(
        &self,
        verse_key: VerseKey,
        lang: &str,
    ) -> BayaanResult<Vec<WbwWord>> {
        verse_key.validate()?;
        let norm_lang = normalize_lang(lang)?;
        let mut inner = lock_mutex(&self.inner, "wbw")?;

        let base_words = load_base_verse(&mut inner, verse_key)?;
        if is_base_only_lang(&norm_lang) || base_words.is_empty() {
            return Ok(base_words);
        }

        let cache_key = (norm_lang.clone(), verse_key);
        if let Some(cached) = inner.localized_cache.get(&cache_key) {
            return Ok(cached.clone());
        }

        let key_str = verse_key.as_key_string();
        let mut overrides: HashMap<u16, String> = HashMap::new();

        // Tier 1: full language pack (`wbw-<lang>.db`)
        if let Some(pack_conn) = inner.full_packs.get(&norm_lang) {
            let mut stmt = pack_conn
                .prepare("SELECT position, translation FROM words WHERE verse_key = ?1 ORDER BY position")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([&key_str], |row| {
                    Ok((row.get::<_, i64>(0)?, row.get::<_, String>(1)?))
                })
                .map_err(map_sqlite_err)?;
            for row in rows {
                let (pos_i, tr) = row.map_err(map_sqlite_err)?;
                if let Some(clean) = readable_non_empty(Some(&tr)) {
                    overrides.insert(i64_to_u16(pos_i, "words.position")?, clean);
                }
            }
        }

        // Tier 2: per-surah overlay cache (`wbw-cache-<lang>.db`)
        if overrides.is_empty()
            && let Some(cache_conn) = inner.cache_overlays.get(&norm_lang)
        {
            let chapter_cached = is_chapter_cached_conn(cache_conn, verse_key.surah)?;
            if chapter_cached {
                let mut stmt = cache_conn
                    .prepare(
                        "SELECT position, translation FROM word_translations WHERE verse_key = ?1 ORDER BY position",
                    )
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([&key_str], |row| {
                        Ok((row.get::<_, i64>(0)?, row.get::<_, String>(1)?))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    let (pos_i, tr) = row.map_err(map_sqlite_err)?;
                    if let Some(clean) = readable_non_empty(Some(&tr)) {
                        overrides.insert(i64_to_u16(pos_i, "word_translations.position")?, clean);
                    }
                }
            }
        }

        if overrides.is_empty() {
            return Ok(base_words);
        }

        let merged: Vec<WbwWord> = base_words
            .into_iter()
            .map(|mut word| {
                if let Some(localized) = overrides.get(&word.position) {
                    word.translation = localized.clone();
                }
                word
            })
            .collect();

        inner.localized_cache.put(cache_key, merged.clone());
        Ok(merged)
    }

    /// Returns a single word at 1-based WBW `position` in `verse_key`.
    pub fn word_at(
        &self,
        verse_key: VerseKey,
        position: u16,
        lang: Option<&str>,
    ) -> BayaanResult<Option<WbwWord>> {
        if position == 0 {
            return Ok(None);
        }
        let words = self.words_for_verse_in_lang(verse_key, lang.unwrap_or("en"))?;
        Ok(words.into_iter().find(|w| w.position == position))
    }

    /// Returns the joined Latin transliteration string for `verse_key`, built from clean
    /// word-by-word transliterations (including all 3 `U+FFFD` fixes).
    pub fn verse_transliteration(&self, verse_key: VerseKey) -> BayaanResult<String> {
        let words = self.words_for_verse(verse_key)?;
        let joined = words
            .into_iter()
            .filter_map(|w| w.transliteration)
            .filter(|t| !t.trim().is_empty())
            .collect::<Vec<_>>()
            .join(" ");
        Ok(joined)
    }

    /// Returns every WBW word in `surah` (1..=114), ordered by ayah then word position.
    pub fn words_for_surah(&self, surah: u16, lang: Option<&str>) -> BayaanResult<Vec<WbwWord>> {
        let max_ayah = VerseKey::max_ayah_for_surah(surah)?;
        let lang_code = lang.unwrap_or("en");
        let mut all = Vec::new();
        for ayah in 1..=max_ayah {
            let key = VerseKey::new(surah, ayah)?;
            all.extend(self.words_for_verse_in_lang(key, lang_code)?);
        }
        Ok(all)
    }

    /// True if `surah` has been completely persisted in `wbw-cache-<lang>.db`.
    pub fn is_chapter_cached(&self, lang: &str, surah: u16) -> BayaanResult<bool> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let norm_lang = normalize_lang(lang)?;
        let inner = lock_mutex(&self.inner, "wbw")?;
        if inner.full_packs.contains_key(&norm_lang) || is_base_only_lang(&norm_lang) {
            return Ok(true);
        }
        let Some(cache_conn) = inner.cache_overlays.get(&norm_lang) else {
            return Ok(false);
        };
        is_chapter_cached_conn(cache_conn, surah)
    }

    /// Lists all cached chapter numbers in `wbw-cache-<lang>.db` (`ORDER BY chapter_number`).
    pub fn cached_chapters(&self, lang: &str) -> BayaanResult<Vec<u16>> {
        let norm_lang = normalize_lang(lang)?;
        let inner = lock_mutex(&self.inner, "wbw")?;
        let Some(cache_conn) = inner.cache_overlays.get(&norm_lang) else {
            return Ok(Vec::new());
        };
        let mut stmt = cache_conn
            .prepare("SELECT chapter_number FROM cached_chapters ORDER BY chapter_number")
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| row.get::<_, i64>(0))
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            out.push(i64_to_u16(
                row.map_err(map_sqlite_err)?,
                "cached_chapters.chapter_number",
            )?);
        }
        Ok(out)
    }

    /// Atomically caches downloaded WBW word translations for an entire surah inside
    /// `wbw-cache-<lang>.db`.
    ///
    /// Writes `cached_chapters` as the final step of the transaction so partial downloads
    /// are never exposed to readers. Returns the number of persisted word rows.
    pub fn cache_chapter_translations(
        &self,
        lang: &str,
        surah: u16,
        entries: &[WbwCachedTranslation],
        fetched_at_ms: i64,
    ) -> BayaanResult<usize> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let norm_lang = normalize_lang(lang)?;
        if is_base_only_lang(&norm_lang) {
            return Err(BayaanError::InvalidArgument {
                message: format!("cannot write cache overlay for bundled language '{norm_lang}'"),
            });
        }

        let mut inner = lock_mutex(&self.inner, "wbw")?;
        let cache_conn = inner.cache_overlays.get_mut(&norm_lang).ok_or_else(|| {
            BayaanError::DatabaseNotOpen {
                name: format!("wbw-cache-{norm_lang}.db"),
            }
        })?;

        let tx = cache_conn.transaction().map_err(map_sqlite_err)?;
        tx.execute(
            "DELETE FROM cached_chapters WHERE chapter_number = ?1",
            [i64::from(surah)],
        )
        .map_err(map_sqlite_err)?;

        let like_pattern = format!("{surah}:%");
        tx.execute(
            "DELETE FROM word_translations WHERE verse_key LIKE ?1",
            [&like_pattern],
        )
        .map_err(map_sqlite_err)?;

        let mut written = 0usize;
        {
            let mut insert_stmt = tx
                .prepare(
                    "INSERT OR REPLACE INTO word_translations (verse_key, position, translation)
                     VALUES (?1, ?2, ?3)",
                )
                .map_err(map_sqlite_err)?;

            for entry in entries {
                entry.verse_key.validate()?;
                if entry.verse_key.surah != surah || entry.position == 0 {
                    continue;
                }
                let Some(clean) = readable_non_empty(Some(&entry.translation)) else {
                    continue;
                };
                insert_stmt
                    .execute((
                        entry.verse_key.as_key_string(),
                        i64::from(entry.position),
                        clean,
                    ))
                    .map_err(map_sqlite_err)?;
                written += 1;
            }
        }

        tx.execute(
            "INSERT OR REPLACE INTO cached_chapters (chapter_number, fetched_at) VALUES (?1, ?2)",
            (i64::from(surah), fetched_at_ms),
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;

        invalidate_lang_surah_cache(&mut inner.localized_cache, &norm_lang, surah);
        Ok(written)
    }

    /// Parses a Quran.com API v4 chapter verses JSON response (`/verses/by_chapter/{surah}?words=true`)
    /// and caches all word translations atomically into `wbw-cache-<lang>.db`.
    pub fn cache_quran_com_chapter_json(
        &self,
        lang: &str,
        surah: u16,
        json: &str,
        fetched_at_ms: i64,
    ) -> BayaanResult<usize> {
        let entries = parse_quran_com_chapter_json(surah, json)?;
        self.cache_chapter_translations(lang, surah, &entries, fetched_at_ms)
    }

    /// Removes a cached surah from `wbw-cache-<lang>.db`.
    pub fn evict_cached_chapter(&self, lang: &str, surah: u16) -> BayaanResult<()> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let norm_lang = normalize_lang(lang)?;
        let mut inner = lock_mutex(&self.inner, "wbw")?;
        if let Some(cache_conn) = inner.cache_overlays.get_mut(&norm_lang) {
            let tx = cache_conn.transaction().map_err(map_sqlite_err)?;
            tx.execute(
                "DELETE FROM cached_chapters WHERE chapter_number = ?1",
                [i64::from(surah)],
            )
            .map_err(map_sqlite_err)?;
            let like_pattern = format!("{surah}:%");
            tx.execute(
                "DELETE FROM word_translations WHERE verse_key LIKE ?1",
                [&like_pattern],
            )
            .map_err(map_sqlite_err)?;
            tx.commit().map_err(map_sqlite_err)?;
        }
        invalidate_lang_surah_cache(&mut inner.localized_cache, &norm_lang, surah);
        Ok(())
    }
}

/// Parses a Quran.com API v4 `/verses/by_chapter/{surah}?words=true` JSON body into
/// [`WbwCachedTranslation`] records, skipping ayah-end markers (`char_type_name == "end"`).
pub fn parse_quran_com_chapter_json(
    surah: u16,
    json: &str,
) -> BayaanResult<Vec<WbwCachedTranslation>> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    let root: JsonValue =
        serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
            message: format!("invalid Quran.com WBW JSON: {e}"),
        })?;
    let verses = root
        .get("verses")
        .and_then(JsonValue::as_array)
        .ok_or_else(|| BayaanError::SerializationError {
            message: "Quran.com WBW payload missing 'verses' array".to_owned(),
        })?;

    let mut entries = Vec::new();
    for verse in verses {
        let Some(vk_str) = verse.get("verse_key").and_then(JsonValue::as_str) else {
            continue;
        };
        let Ok(verse_key) = VerseKey::parse(vk_str) else {
            continue;
        };
        if verse_key.surah != surah {
            continue;
        }
        let Some(words) = verse.get("words").and_then(JsonValue::as_array) else {
            continue;
        };
        for word in words {
            if word.get("char_type_name").and_then(JsonValue::as_str) == Some("end") {
                continue;
            }
            let Some(pos_u64) = word.get("position").and_then(JsonValue::as_u64) else {
                continue;
            };
            let Ok(position) = u16::try_from(pos_u64) else {
                continue;
            };
            if position == 0 {
                continue;
            }
            let raw_text = word
                .get("translation")
                .and_then(|t| t.get("text"))
                .and_then(JsonValue::as_str);
            if let Some(clean) = readable_non_empty(raw_text) {
                entries.push(WbwCachedTranslation {
                    verse_key,
                    position,
                    translation: clean,
                });
            }
        }
    }
    Ok(entries)
}

fn init_cache_overlay_schema(conn: &Connection) -> BayaanResult<()> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS cached_chapters (
            chapter_number INTEGER PRIMARY KEY,
            fetched_at INTEGER NOT NULL
         );
         CREATE TABLE IF NOT EXISTS word_translations (
            verse_key TEXT NOT NULL,
            position INTEGER NOT NULL,
            translation TEXT NOT NULL,
            PRIMARY KEY (verse_key, position)
         );
         CREATE INDEX IF NOT EXISTS idx_wt_verse ON word_translations (verse_key);",
    )
    .map_err(map_sqlite_err)
}

fn load_base_verse(inner: &mut WbwInner, verse_key: VerseKey) -> BayaanResult<Vec<WbwWord>> {
    if let Some(cached) = inner.base_cache.get(&verse_key) {
        return Ok(cached.clone());
    }
    let key_str = verse_key.as_key_string();
    let mut words = Vec::new();
    {
        // Intentionally omit `audio_url` from the SQLite SELECT: `wbw-en.db`'s column uses
        // total-token numbering (counting waqf/stop marks, breaking verses like 2:2).
        // Always derive the canonical URL strictly from 1-based word-only `position`.
        let mut stmt = inner
            .base_conn
            .prepare(
                "SELECT id, position, text_uthmani, text_indopak, translation, transliteration
                   FROM words
                  WHERE verse_key = ?1
                  ORDER BY position",
            )
            .map_err(map_sqlite_err)?;

        let rows = stmt
            .query_map([&key_str], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, Option<String>>(2)?,
                    row.get::<_, Option<String>>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, Option<String>>(5)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        for row in rows {
            let (id_i, pos_i, text_uthmani, text_indopak, translation, transliteration) =
                row.map_err(map_sqlite_err)?;
            let position = i64_to_u16(pos_i, "words.position")?;
            let clean_translation = readable_non_empty(Some(&translation)).unwrap_or_default();
            let clean_translit = readable_non_empty(transliteration.as_deref())
                .or_else(|| transliteration_fix(verse_key, position).map(str::to_owned));
            let audio_url = word_audio_url(verse_key.surah, verse_key.ayah, position).ok();
            let text_uthmani = match text_uthmani {
                Some(text) if text.contains('\u{FFFD}') => {
                    mushaf_word(inner.mushaf_conn.as_ref(), verse_key, position)?
                }
                other => other,
            };
            let text_indopak = text_indopak.filter(|text| !text.contains('\u{FFFD}'));

            words.push(WbwWord {
                id: i64_to_u32(id_i, "words.id")?,
                verse_key,
                position,
                text_uthmani,
                text_indopak,
                translation: clean_translation,
                transliteration: clean_translit,
                audio_url,
            });
        }
    }

    inner.base_cache.put(verse_key, words.clone());
    Ok(words)
}

/// The mushaf's own word at WBW `position` of `verse_key`, or `None` when there is no
/// `digital-khatt-v2.db` or the word there is not usable.
///
/// The two sources number words alike except in 2:181, 8:6 and 13:37, where DigitalKhatt
/// writes one WBW word as two slots; none of the damaged words is in those verses.
fn mushaf_word(
    mushaf_conn: Option<&Connection>,
    verse_key: VerseKey,
    position: u16,
) -> BayaanResult<Option<String>> {
    if matches!(
        (verse_key.surah, verse_key.ayah),
        (2, 181) | (8, 6) | (13, 37)
    ) {
        return Ok(None);
    }
    let Some(conn) = mushaf_conn else {
        return Ok(None);
    };
    let text: Option<String> = conn
        .query_row(
            "SELECT text FROM words WHERE surah = ?1 AND ayah = ?2 AND word = ?3",
            [verse_key.surah, verse_key.ayah, position].map(i64::from),
            |row| row.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)?;
    // U+06DD opens the verse-end marker slot, which is not a word.
    Ok(readable_non_empty(text.as_deref()).filter(|word| !word.starts_with('\u{06DD}')))
}

fn is_chapter_cached_conn(conn: &Connection, surah: u16) -> BayaanResult<bool> {
    let found: Option<i64> = conn
        .query_row(
            "SELECT 1 FROM cached_chapters WHERE chapter_number = ?1 LIMIT 1",
            [i64::from(surah)],
            |row| row.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)?;
    Ok(found.is_some())
}

fn normalize_lang(lang: &str) -> BayaanResult<String> {
    let primary = lang
        .trim()
        .split(['-', '_'])
        .next()
        .unwrap_or("")
        .to_ascii_lowercase();
    if primary.is_empty() || !primary.bytes().all(|b| b.is_ascii_lowercase()) {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid WBW language code '{lang}'"),
        });
    }
    Ok(primary)
}

fn is_base_only_lang(norm_lang: &str) -> bool {
    matches!(norm_lang, "en" | "ar")
}

/// Drops strings containing U+FFFD (upstream encoding corruption) or whitespace-only strings.
fn readable_non_empty(text: Option<&str>) -> Option<String> {
    let raw = text?.trim();
    if raw.is_empty() || raw.contains('\u{FFFD}') {
        None
    } else {
        Some(raw.to_owned())
    }
}

/// Patches the 3 known `U+FFFD`-corrupted transliterations in bundled `wbw-en.db`.
fn transliteration_fix(verse_key: VerseKey, position: u16) -> Option<&'static str> {
    match (verse_key.surah, verse_key.ayah, position) {
        (2, 57, 10) => Some("ṭayyibāti"),
        (5, 2, 20) => Some("faḍlan"),
        (24, 18, 6) => Some("ʿalīmun"),
        _ => None,
    }
}

fn invalidate_lang_cache(cache: &mut LruCache<(String, VerseKey), Vec<WbwWord>>, lang: &str) {
    let keys: Vec<(String, VerseKey)> = cache
        .iter()
        .filter(|((k_lang, _), _)| k_lang == lang)
        .map(|(k, _)| k.clone())
        .collect();
    for k in keys {
        cache.pop(&k);
    }
}

fn invalidate_lang_surah_cache(
    cache: &mut LruCache<(String, VerseKey), Vec<WbwWord>>,
    lang: &str,
    surah: u16,
) {
    let keys: Vec<(String, VerseKey)> = cache
        .iter()
        .filter(|((k_lang, vk), _)| k_lang == lang && vk.surah == surah)
        .map(|(k, _)| k.clone())
        .collect();
    for k in keys {
        cache.pop(&k);
    }
}
