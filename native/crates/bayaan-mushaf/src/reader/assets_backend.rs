//! Assets-directory backend: lazy pooled databases, rewayah overlays and the QCF pages file.

use super::*;
use crate::rewayah_overlays::{RewayahBasmalaOverlay, RewayahDiffOverlay};
use bayaan_models::{BayaanError, BayaanResult, MushafScript, RewayahId};
use bayaan_quran::RewayahVerseUnits;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, RwLock};

pub(super) struct AssetsDirBackend {
    pub(super) root: PathBuf,
    qcf_pages_override: Option<PathBuf>,
    pools: RwLock<HashMap<PathBuf, Arc<SqliteConnectionPool>>>,
    qcf_pages: RwLock<Option<Arc<QcfPagesFile>>>,
    rewayah_basmalas: RwLock<HashMap<RewayahId, Arc<RewayahBasmalaOverlay>>>,
    rewayah_diffs: RwLock<HashMap<RewayahId, Arc<RewayahDiffOverlay>>>,
    rewayah_units: Mutex<BoundedRewayahUnitsCache>,
}

impl AssetsDirBackend {
    pub(super) fn new(root: PathBuf, qcf_pages_override: Option<PathBuf>) -> Self {
        Self {
            root,
            qcf_pages_override,
            pools: RwLock::new(HashMap::new()),
            qcf_pages: RwLock::new(None),
            rewayah_basmalas: RwLock::new(HashMap::new()),
            rewayah_diffs: RwLock::new(HashMap::new()),
            rewayah_units: Mutex::new(BoundedRewayahUnitsCache::default()),
        }
    }

    fn resolve_overlay_json_path(&self, filename: &str) -> Option<PathBuf> {
        let in_dk = self.root.join("digitalkhatt").join(filename);
        if in_dk.is_file() {
            return Some(in_dk);
        }
        let in_root = self.root.join(filename);
        if in_root.is_file() {
            return Some(in_root);
        }
        if let Some(parent) = self.root.parent() {
            for cand in [
                parent.join("data").join(filename),
                parent.join("digitalkhatt").join(filename),
                parent.join(filename),
            ] {
                if cand.is_file() {
                    return Some(cand);
                }
            }
            if let Some(grandparent) = parent.parent() {
                for cand in [
                    grandparent.join("data").join(filename),
                    grandparent.join("digitalkhatt").join(filename),
                ] {
                    if cand.is_file() {
                        return Some(cand);
                    }
                }
            }
        }
        None
    }

    pub(super) fn load_rewayah_basmala(&self, rewayah: RewayahId) -> Arc<RewayahBasmalaOverlay> {
        if let Ok(guard) = self.rewayah_basmalas.read()
            && let Some(cached) = guard.get(&rewayah)
        {
            return Arc::clone(cached);
        }

        let loaded = if rewayah == RewayahId::Hafs {
            Arc::new(RewayahBasmalaOverlay::hafs_builtin())
        } else if let Some(prefix) = rewayah.overlay_prefix()
            && let Some(path) = self.resolve_overlay_json_path(&format!("{prefix}-basmala.json"))
            && let Ok(parsed) = RewayahBasmalaOverlay::from_file(rewayah, &path)
        {
            Arc::new(parsed)
        } else {
            Arc::new(RewayahBasmalaOverlay::hafs_builtin())
        };

        if let Ok(mut guard) = self.rewayah_basmalas.write() {
            return Arc::clone(guard.entry(rewayah).or_insert_with(|| Arc::clone(&loaded)));
        }
        loaded
    }

    pub(super) fn load_rewayah_diff(&self, rewayah: RewayahId) -> Arc<RewayahDiffOverlay> {
        if let Ok(guard) = self.rewayah_diffs.read()
            && let Some(cached) = guard.get(&rewayah)
        {
            return Arc::clone(cached);
        }

        let loaded = if rewayah == RewayahId::Hafs {
            Arc::new(RewayahDiffOverlay::empty(rewayah))
        } else if let Some(prefix) = rewayah.overlay_prefix()
            && let Some(path) = self.resolve_overlay_json_path(&format!("{prefix}-diff.json"))
            && let Ok(parsed) = RewayahDiffOverlay::from_file(rewayah, &path)
        {
            Arc::new(parsed)
        } else {
            Arc::new(RewayahDiffOverlay::empty(rewayah))
        };

        if let Ok(mut guard) = self.rewayah_diffs.write() {
            return Arc::clone(guard.entry(rewayah).or_insert_with(|| Arc::clone(&loaded)));
        }
        loaded
    }

    fn load_rewayah_verse_units(
        &self,
        rewayah: RewayahId,
        surah: u16,
    ) -> BayaanResult<Arc<RewayahVerseUnits>> {
        if !(1..=114).contains(&surah) {
            return Err(BayaanError::InvalidSurah { surah });
        }
        if let Ok(mut guard) = self.rewayah_units.lock()
            && let Some(cached) = guard.get(&(rewayah, surah))
        {
            return Ok(cached);
        }

        let words_path = resolve_words_db_path(&self.root, MushafScript::Madani1421, rewayah)?;
        let slots = {
            let conn = self.checkout_path(&words_path)?;
            query_surah_verse_unit_slots(&conn, &[surah])?
        };
        let built = Arc::new(RewayahVerseUnits::build(
            rewayah,
            &slots,
            format!("{}:{surah}", rewayah.canonical_slug()),
        )?);

        if let Ok(mut guard) = self.rewayah_units.lock() {
            if let Some(existing) = guard.get(&(rewayah, surah)) {
                return Ok(existing);
            }
            return Ok(guard.insert((rewayah, surah), built));
        }
        Ok(built)
    }

    pub(super) fn load_rewayah_verse_units_for_surahs(
        &self,
        rewayah: RewayahId,
        surahs: &[u16],
    ) -> BayaanResult<Arc<RewayahVerseUnits>> {
        if surahs.len() == 1 {
            return self.load_rewayah_verse_units(rewayah, surahs[0]);
        }
        let mut sorted: Vec<u16> = surahs
            .iter()
            .copied()
            .filter(|s| (1..=114).contains(s))
            .collect();
        sorted.sort_unstable();
        sorted.dedup();
        if sorted.len() == 1 {
            return self.load_rewayah_verse_units(rewayah, sorted[0]);
        }
        let words_path = resolve_words_db_path(&self.root, MushafScript::Madani1421, rewayah)?;
        let slots = {
            let conn = self.checkout_path(&words_path)?;
            query_surah_verse_unit_slots(&conn, &sorted)?
        };
        let key = format!(
            "{}:{}",
            rewayah.canonical_slug(),
            sorted
                .iter()
                .map(u16::to_string)
                .collect::<Vec<_>>()
                .join(",")
        );
        Ok(Arc::new(RewayahVerseUnits::build(rewayah, &slots, key)?))
    }

    /// Resolves `qcf-pages.json` across both legacy `mushaf/qcf/qcf-pages.json` and
    /// canonical staged `bayaan_data/data/qcf-pages.json` layouts (plus explicit override).
    pub(super) fn resolve_qcf_pages_path(&self) -> Option<PathBuf> {
        if let Some(ref p) = self.qcf_pages_override
            && p.is_file()
        {
            return Some(p.clone());
        }
        let direct = self.root.join("qcf").join("qcf-pages.json");
        if direct.is_file() {
            return Some(direct);
        }
        let in_root = self.root.join("qcf-pages.json");
        if in_root.is_file() {
            return Some(in_root);
        }
        if let Some(parent) = self.root.parent() {
            for cand in [
                parent.join("data").join("qcf-pages.json"),
                parent.join("qcf-pages.json"),
            ] {
                if cand.is_file() {
                    return Some(cand);
                }
            }
            if let Some(grandparent) = parent.parent() {
                for cand in [
                    grandparent.join("data").join("qcf-pages.json"),
                    grandparent.join("qcf-pages.json"),
                ] {
                    if cand.is_file() {
                        return Some(cand);
                    }
                }
            }
        }
        None
    }

    pub(super) fn checkout_path(&self, path: &Path) -> BayaanResult<PooledConnection> {
        if let Some(pool) = self
            .pools
            .read()
            .map_err(|_| BayaanError::DatabaseError {
                message: "mushaf reader pools rwlock poisoned".to_owned(),
            })?
            .get(path)
            .cloned()
        {
            return pool.checkout();
        }

        if !path.is_file() {
            return Err(BayaanError::NotFound {
                entity: "mushaf sqlite database".to_owned(),
                key: path.display().to_string(),
            });
        }

        let pool = {
            let mut guard = self.pools.write().map_err(|_| BayaanError::DatabaseError {
                message: "mushaf reader pools rwlock poisoned".to_owned(),
            })?;
            Arc::clone(guard.entry(path.to_path_buf()).or_insert_with(|| {
                Arc::new(SqliteConnectionPool::new(
                    path.to_path_buf(),
                    MAX_IDLE_CONNS_PER_DB,
                ))
            }))
        };
        pool.checkout()
    }

    pub(super) fn load_qcf_pages(&self, qcf_path: &Path) -> BayaanResult<Arc<QcfPagesFile>> {
        if let Some(existing) = self
            .qcf_pages
            .read()
            .map_err(|_| BayaanError::DatabaseError {
                message: "mushaf qcf_pages rwlock poisoned".to_owned(),
            })?
            .as_ref()
            .cloned()
        {
            return Ok(existing);
        }

        // Read & parse JSON outside any lock.
        let raw = fs::read_to_string(qcf_path).map_err(|e| BayaanError::IoError {
            message: format!("failed to read '{}': {e}", qcf_path.display()),
        })?;
        let parsed: QcfPagesFile =
            serde_json::from_str(&raw).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse '{}': {e}", qcf_path.display()),
            })?;
        let arc = Arc::new(parsed);

        let mut guard = self
            .qcf_pages
            .write()
            .map_err(|_| BayaanError::DatabaseError {
                message: "mushaf qcf_pages rwlock poisoned".to_owned(),
            })?;
        Ok(Arc::clone(guard.get_or_insert(arc)))
    }

    pub(super) fn shrink_pools(&self) -> usize {
        if let Ok(mut units) = self.rewayah_units.lock() {
            units.clear();
        }
        let pools: Vec<Arc<SqliteConnectionPool>> = match self.pools.read() {
            Ok(guard) => guard.values().cloned().collect(),
            Err(_) => return 0,
        };
        pools.into_iter().map(|p| p.shrink_idle()).sum()
    }
}
