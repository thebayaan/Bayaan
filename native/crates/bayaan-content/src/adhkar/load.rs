//! Loading the Adhkar catalog from `adhkar.json` or SQLite and building the
//! engine indexes.

use std::collections::HashMap;
use std::path::Path;

use bayaan_models::{AdhkarCategory, BayaanError, BayaanResult};
use rusqlite::{Connection, OpenFlags};
use serde::Deserialize;

use super::*;

impl AdhkarEngine {
    /// Loads Bayaan's `adhkar.json` from a file path (supports v5–v9 schemas).
    pub fn from_json_file(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to read adhkar JSON '{}': {e}",
                path.as_ref().display()
            ),
        })?;
        Self::from_json_str(&content)
    }

    /// Loads `adhkar.json` from disk and verifies its exact v9 SHA-256 fingerprint.
    pub fn from_json_file_verified_v9(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to read adhkar JSON '{}': {e}",
                path.as_ref().display()
            ),
        })?;
        Self::from_json_str_verified_v9(&content)
    }

    /// Parses `adhkar.json` and rejects the payload unless its SHA-256 matches [`ADHKAR_DATA_SHA256_V9`].
    pub fn from_json_str_verified_v9(json: &str) -> BayaanResult<Self> {
        let _ = verify_adhkar_v9_fingerprint(json)?;
        Self::from_json_str(json)
    }

    /// Parses Bayaan's `adhkar.json` string into an indexed [`AdhkarEngine`].
    pub fn from_json_str(json: &str) -> BayaanResult<Self> {
        let sha256 = adhkar_data_sha256(json);
        let raw: RawAdhkarJson =
            serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse adhkar JSON: {e}"),
            })?;

        let categories: Vec<AdhkarCategory> = raw
            .categories
            .into_iter()
            .map(|c| AdhkarCategory {
                id: c.id,
                title: c.title,
                audio_url: c.audio_url,
                broad_tags: c.broad_tags,
                dhikr_count: c.dhikr_count,
            })
            .collect();

        let cat_title_lookup: HashMap<&str, &str> = categories
            .iter()
            .map(|c| (c.id.as_str(), c.title.as_str()))
            .collect();

        let adhkar: Vec<DhikrEntry> = raw
            .adhkar
            .into_iter()
            .map(|d| {
                let category_name = d
                    .category_name
                    .filter(|s| !s.is_empty())
                    .or_else(|| {
                        cat_title_lookup
                            .get(d.category_id.as_str())
                            .map(|s| (*s).to_owned())
                    })
                    .unwrap_or_default();
                DhikrEntry {
                    id: d.id,
                    category_id: d.category_id,
                    category_name,
                    arabic: d.arabic,
                    translation: d.translation.unwrap_or_default(),
                    transliteration: d.transliteration.unwrap_or_default(),
                    reference: d.instruction.unwrap_or_default(),
                    repeat_count: d.repeat_count.max(1),
                    audio_url: d.audio_url,
                    audio_file: d.audio_file,
                    order_index: d.order_index,
                }
            })
            .collect();

        let meta = raw.meta.unwrap_or_else(|| AdhkarCatalogMeta {
            total_categories: categories.len() as u32,
            total_duas: adhkar.len() as u32,
            ..Default::default()
        });

        Ok(Self::build(
            meta,
            Some(sha256),
            categories,
            adhkar,
            raw.super_category_dhikr_ids,
            raw.super_category_audio_overrides,
        ))
    }

    /// Loads Adhkar directly from a Bayaan SQLite `adhkar.db` in read-only mode.
    pub fn from_sqlite(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let path_ref = path.as_ref();
        if !path_ref.exists() {
            return Err(BayaanError::IoError {
                message: format!("adhkar sqlite file does not exist: {}", path_ref.display()),
            });
        }
        let conn = Connection::open_with_flags(
            path_ref,
            OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )
        .map_err(|e| BayaanError::DatabaseError {
            message: format!("failed to open '{}': {e}", path_ref.display()),
        })?;

        // Read categories + tags
        let mut cat_tags: HashMap<String, Vec<String>> = HashMap::new();
        if sqlite_table_exists(&conn, "category_tags")?
            && sqlite_table_exists(&conn, "adhkar_tags")?
        {
            let mut stmt = conn
                .prepare(
                    "SELECT ct.category_id, t.name
                       FROM category_tags ct
                       JOIN adhkar_tags t ON t.id = ct.tag_id",
                )
                .map_err(map_db)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
                })
                .map_err(map_db)?;
            for row in rows {
                let (cid, tag) = row.map_err(map_db)?;
                cat_tags.entry(cid).or_default().push(tag);
            }
        }

        let mut categories = Vec::new();
        {
            let mut stmt = conn
                .prepare("SELECT id, title, dhikr_count FROM adhkar_categories ORDER BY id")
                .map_err(map_db)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                    ))
                })
                .map_err(map_db)?;
            for row in rows {
                let (id, title, count_i) = row.map_err(map_db)?;
                let tags = cat_tags.remove(&id).unwrap_or_default();
                categories.push(AdhkarCategory {
                    id,
                    title,
                    audio_url: None,
                    broad_tags: tags,
                    dhikr_count: u32::try_from(count_i.max(0)).unwrap_or(0),
                });
            }
        }

        let cat_titles: HashMap<String, String> = categories
            .iter()
            .map(|c| (c.id.clone(), c.title.clone()))
            .collect();

        let mut adhkar = Vec::new();
        {
            let mut stmt = conn
                .prepare(
                    "SELECT id, category_id, arabic, translation, transliteration,
                            instruction, repeat_count, audio_file, sort_order
                       FROM adhkar
                      ORDER BY category_id, sort_order",
                )
                .map_err(map_db)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, String>(2)?,
                        row.get::<_, Option<String>>(3)?,
                        row.get::<_, Option<String>>(4)?,
                        row.get::<_, Option<String>>(5)?,
                        row.get::<_, i64>(6)?,
                        row.get::<_, Option<String>>(7)?,
                        row.get::<_, i64>(8)?,
                    ))
                })
                .map_err(map_db)?;
            for row in rows {
                let (
                    id,
                    category_id,
                    arabic,
                    translation,
                    transliteration,
                    instruction,
                    repeat_i,
                    audio_file,
                    order_i,
                ) = row.map_err(map_db)?;
                let category_name = cat_titles.get(&category_id).cloned().unwrap_or_default();
                adhkar.push(DhikrEntry {
                    id,
                    category_id,
                    category_name,
                    arabic,
                    translation: translation.unwrap_or_default(),
                    transliteration: transliteration.unwrap_or_default(),
                    reference: instruction.unwrap_or_default(),
                    repeat_count: u16::try_from(repeat_i.max(1)).unwrap_or(1),
                    audio_url: None,
                    audio_file,
                    order_index: u32::try_from(order_i.max(0)).unwrap_or(0),
                });
            }
        }

        let mut super_dhikr_ids = HashMap::new();
        let mut super_audio_overrides = HashMap::new();
        if sqlite_table_exists(&conn, "super_categories")?
            && sqlite_col_exists(&conn, "super_categories", "dhikr_ids")?
        {
            let has_overrides = sqlite_col_exists(&conn, "super_categories", "audio_overrides")?;
            let sql = if has_overrides {
                "SELECT id, dhikr_ids, audio_overrides FROM super_categories"
            } else {
                "SELECT id, dhikr_ids, NULL FROM super_categories"
            };
            let mut stmt = conn.prepare(sql).map_err(map_db)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, Option<String>>(1)?,
                        row.get::<_, Option<String>>(2)?,
                    ))
                })
                .map_err(map_db)?;
            for row in rows {
                let (sid, ids_opt, ov_opt) = row.map_err(map_db)?;
                if let Some(ids_json) = ids_opt
                    && let Ok(ids) = serde_json::from_str::<Vec<String>>(&ids_json)
                {
                    super_dhikr_ids.insert(sid.clone(), ids);
                }
                if let Some(ov_json) = ov_opt
                    && let Ok(map) = serde_json::from_str::<HashMap<String, String>>(&ov_json)
                {
                    super_audio_overrides.insert(sid, map);
                }
            }
        }

        let meta = AdhkarCatalogMeta {
            total_categories: categories.len() as u32,
            total_duas: adhkar.len() as u32,
            ..Default::default()
        };

        Ok(Self::build(
            meta,
            None,
            categories,
            adhkar,
            super_dhikr_ids,
            super_audio_overrides,
        ))
    }

    fn build(
        meta: AdhkarCatalogMeta,
        source_sha256: Option<String>,
        categories: Vec<AdhkarCategory>,
        adhkar: Vec<DhikrEntry>,
        mut super_dhikr_ids: HashMap<String, Vec<String>>,
        mut super_audio_overrides: HashMap<String, HashMap<String, String>>,
    ) -> Self {
        let mut category_index = HashMap::with_capacity(categories.len());
        for (i, c) in categories.iter().enumerate() {
            category_index.insert(c.id.clone(), i);
        }

        let mut dhikr_index = HashMap::with_capacity(adhkar.len());
        let mut by_category: HashMap<String, Vec<usize>> = HashMap::new();
        for (i, d) in adhkar.iter().enumerate() {
            dhikr_index.insert(d.id.clone(), i);
            by_category
                .entry(d.category_id.clone())
                .or_default()
                .push(i);
        }
        for indices in by_category.values_mut() {
            indices.sort_by_key(|&i| adhkar[i].order_index);
        }

        let mut super_categories = Vec::with_capacity(SUPER_CATEGORY_SEEDS.len());
        let mut super_index = HashMap::with_capacity(SUPER_CATEGORY_SEEDS.len());
        for (i, seed) in SUPER_CATEGORY_SEEDS.iter().enumerate() {
            let dhikr_ids = super_dhikr_ids.remove(seed.id);
            let audio_overrides = super_audio_overrides.remove(seed.id).unwrap_or_default();

            let item_count = if let Some(ref explicit) = dhikr_ids {
                explicit
                    .iter()
                    .filter(|id| dhikr_index.contains_key(id.as_str()))
                    .count() as u32
            } else {
                seed.category_ids
                    .iter()
                    .map(|cid| by_category.get(*cid).map_or(0, Vec::len))
                    .sum::<usize>() as u32
            };

            super_index.insert(seed.id.to_owned(), i);
            super_categories.push(AdhkarSuperCategory {
                id: seed.id.to_owned(),
                title: seed.title.to_owned(),
                arabic_title: seed.arabic_title.to_owned(),
                color: seed.color.to_owned(),
                height_multiplier: seed.height_multiplier,
                column: seed.column,
                sort_order: seed.sort_order,
                section: seed.section,
                category_ids: seed.category_ids.iter().map(|s| (*s).to_owned()).collect(),
                dhikr_ids,
                audio_overrides,
                item_count,
            });
        }

        Self {
            meta,
            source_sha256,
            super_categories,
            super_index,
            categories,
            category_index,
            adhkar,
            dhikr_index,
            by_category,
        }
    }
}

// ── Raw JSON Deserialization ────────────────────────────────────────────────

#[derive(Debug, Deserialize)]
struct RawAdhkarJson {
    #[serde(default)]
    meta: Option<AdhkarCatalogMeta>,
    #[serde(default)]
    categories: Vec<RawCategory>,
    #[serde(default)]
    adhkar: Vec<RawDhikr>,
    #[serde(default)]
    super_category_dhikr_ids: HashMap<String, Vec<String>>,
    #[serde(default)]
    super_category_audio_overrides: HashMap<String, HashMap<String, String>>,
}

#[derive(Debug, Deserialize)]
struct RawCategory {
    id: String,
    title: String,
    #[serde(default)]
    audio_url: Option<String>,
    #[serde(default)]
    broad_tags: Vec<String>,
    #[serde(default)]
    dhikr_count: u32,
}

#[derive(Debug, Deserialize)]
struct RawDhikr {
    id: String,
    category_id: String,
    #[serde(default)]
    category_name: Option<String>,
    arabic: String,
    #[serde(default)]
    translation: Option<String>,
    #[serde(default)]
    transliteration: Option<String>,
    #[serde(default)]
    instruction: Option<String>,
    #[serde(default = "default_repeat_count")]
    repeat_count: u16,
    #[serde(default)]
    audio_url: Option<String>,
    #[serde(default)]
    audio_file: Option<String>,
    #[serde(default)]
    order_index: u32,
}

fn default_repeat_count() -> u16 {
    1
}

fn map_db(e: rusqlite::Error) -> BayaanError {
    BayaanError::DatabaseError {
        message: e.to_string(),
    }
}

fn sqlite_table_exists(conn: &Connection, table: &str) -> BayaanResult<bool> {
    let count: i64 = conn
        .query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?1",
            [table],
            |row| row.get(0),
        )
        .map_err(map_db)?;
    Ok(count > 0)
}

fn sqlite_col_exists(conn: &Connection, table: &str, col: &str) -> BayaanResult<bool> {
    let sql = format!("PRAGMA table_info(\"{}\")", table.replace('"', "\"\""));
    let mut stmt = conn.prepare(&sql).map_err(map_db)?;
    let rows = stmt
        .query_map([], |row| row.get::<_, String>(1))
        .map_err(map_db)?;
    for name in rows {
        if name.map_err(map_db)? == col {
            return Ok(true);
        }
    }
    Ok(false)
}
