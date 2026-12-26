//! Read-only catalog queries: metadata, super-categories, categories and dhikr
//! lookups.

use bayaan_models::AdhkarCategory;

use super::*;

impl AdhkarEngine {
    // ── Catalog Queries ─────────────────────────────────────────────────────

    /// Returns catalog metadata header (`total_categories`, `total_duas`, `source_book`, etc.).
    pub fn meta(&self) -> &AdhkarCatalogMeta {
        &self.meta
    }

    /// Returns the lowercase SHA-256 hex digest of the source UTF-8 `adhkar.json`, when loaded from JSON.
    pub fn source_sha256(&self) -> Option<&str> {
        self.source_sha256.as_deref()
    }

    /// Returns the pinned `ADHKAR_DATA_VERSION` (5, 6, 8, or 9) matching `source_sha256`, if known.
    pub fn verified_data_version(&self) -> Option<u32> {
        self.source_sha256
            .as_deref()
            .and_then(adhkar_data_version_for_sha256)
    }

    /// Returns `true` when loaded from exact v9 `adhkar.json` (`ADHKAR_DATA_SHA256_V9`).
    pub fn is_verified_v9(&self) -> bool {
        self.source_sha256
            .as_deref()
            .is_some_and(|hex| hex.eq_ignore_ascii_case(ADHKAR_DATA_SHA256_V9))
    }

    /// Returns all 29 super-categories in canonical section + sort order.
    pub fn super_categories(&self) -> &[AdhkarSuperCategory] {
        &self.super_categories
    }

    /// Returns super-categories filtered by `section` (`Main` = 13, `Other` = 16).
    pub fn super_categories_by_section(
        &self,
        section: SuperCategorySection,
    ) -> Vec<&AdhkarSuperCategory> {
        let mut list: Vec<&AdhkarSuperCategory> = self
            .super_categories
            .iter()
            .filter(|s| s.section == section)
            .collect();
        list.sort_by_key(|s| (s.sort_order, s.id.as_str()));
        list
    }

    /// Splits a section's super-categories into `(left_column, right_column)` for bento layout.
    pub fn bento_columns(
        &self,
        section: SuperCategorySection,
    ) -> (Vec<&AdhkarSuperCategory>, Vec<&AdhkarSuperCategory>) {
        let mut left = Vec::new();
        let mut right = Vec::new();
        for sc in self
            .super_categories
            .iter()
            .filter(|s| s.section == section)
        {
            match sc.column {
                BentoColumn::Left => left.push(sc),
                BentoColumn::Right => right.push(sc),
            }
        }
        left.sort_by_key(|s| s.sort_order);
        right.sort_by_key(|s| s.sort_order);
        (left, right)
    }

    /// Interleaves a section's left and right bento columns into row-major display order,
    /// matching `AdhkarView.tsx:57-71` and `RecitersView.tsx:641-655`.
    pub fn bento_interleaved(&self, section: SuperCategorySection) -> Vec<&AdhkarSuperCategory> {
        let (left, right) = self.bento_columns(section);
        let max_len = left.len().max(right.len());
        let mut out = Vec::with_capacity(left.len() + right.len());
        for i in 0..max_len {
            if let Some(item) = left.get(i) {
                out.push(*item);
            }
            if let Some(item) = right.get(i) {
                out.push(*item);
            }
        }
        out
    }

    /// Returns the dark/light illustration keys & asset paths for a super-category (`constants/adhkarImages.ts`).
    pub fn illustration_for_super_category(&self, super_id: &str) -> Option<AdhkarIllustrationSet> {
        let _ = self.super_category(super_id)?;
        illustration_set_for_super_category(super_id)
    }

    /// Looks up one super-category by its slug ID (e.g. `"morning-adhkar"`).
    pub fn super_category(&self, id: &str) -> Option<&AdhkarSuperCategory> {
        self.super_index.get(id).map(|&i| &self.super_categories[i])
    }

    /// Resolves all dhikr items inside `super_id`, honoring explicit `dhikr_ids` lists
    /// (Morning/Evening) and applying per-super-category `audio_overrides`.
    pub fn adhkar_for_super_category(&self, super_id: &str) -> Option<SuperCategoryAdhkar> {
        let sc = self.super_category(super_id)?.clone();

        let mut category_groups: Vec<AdhkarCategoryGroup> = Vec::new();
        let mut total_items: u32 = 0;

        if let Some(ref explicit_ids) = sc.dhikr_ids {
            let mut resolved: Vec<DhikrEntry> = Vec::with_capacity(explicit_ids.len());
            for id in explicit_ids {
                if let Some(entry) = self.dhikr(id) {
                    let mut item = entry.clone();
                    if let Some(override_file) = sc.audio_overrides.get(id) {
                        item.audio_file = Some(override_file.clone());
                    }
                    resolved.push(item);
                }
            }
            total_items = resolved.len() as u32;

            // Group consecutive items sharing the same category_id (matches AdhkarService.ts)
            for item in resolved {
                let append_existing = category_groups
                    .last()
                    .is_some_and(|g| g.category_id == item.category_id);
                if append_existing {
                    if let Some(last) = category_groups.last_mut() {
                        last.adhkar.push(item);
                    }
                } else {
                    let cat_title = self
                        .category(&item.category_id)
                        .map(|c| c.title.clone())
                        .unwrap_or_else(|| item.category_name.clone());
                    let short_title = shorten_category_title(&cat_title);
                    let cid = item.category_id.clone();
                    category_groups.push(AdhkarCategoryGroup {
                        category_id: cid,
                        category_title: cat_title,
                        short_title,
                        adhkar: vec![item],
                    });
                }
            }
        } else {
            for cid in &sc.category_ids {
                let items: Vec<DhikrEntry> = self
                    .adhkar_in_category(cid)
                    .into_iter()
                    .map(|entry| {
                        let mut item = entry.clone();
                        if let Some(override_file) = sc.audio_overrides.get(&item.id) {
                            item.audio_file = Some(override_file.clone());
                        }
                        item
                    })
                    .collect();
                if items.is_empty() {
                    continue;
                }
                total_items = total_items.saturating_add(items.len() as u32);
                let cat_title = self
                    .category(cid)
                    .map(|c| c.title.clone())
                    .unwrap_or_else(|| items[0].category_name.clone());
                let short_title = shorten_category_title(&cat_title);
                category_groups.push(AdhkarCategoryGroup {
                    category_id: cid.clone(),
                    category_title: cat_title,
                    short_title,
                    adhkar: items,
                });
            }
        }

        let skip_subcategory_screen = sc.category_ids.len() == 1 || sc.dhikr_ids.is_some();

        Some(SuperCategoryAdhkar {
            super_category: sc,
            category_groups,
            total_items,
            skip_subcategory_screen,
        })
    }

    /// Returns all underlying Hisnul Muslim / Quranic Duas / 99 Names categories.
    pub fn categories(&self) -> &[AdhkarCategory] {
        &self.categories
    }

    /// Filters categories by broad tag (e.g. `AdhkarBroadTag::Prayer`).
    pub fn categories_by_tag(&self, tag: AdhkarBroadTag) -> Vec<&AdhkarCategory> {
        let needle = tag.as_str();
        self.categories
            .iter()
            .filter(|c| c.broad_tags.iter().any(|t| t.eq_ignore_ascii_case(needle)))
            .collect()
    }

    /// Looks up one subcategory by ID (e.g. `"27"`, `"quranic-duas"`, `"names-of-allah"`).
    pub fn category(&self, id: &str) -> Option<&AdhkarCategory> {
        self.category_index.get(id).map(|&i| &self.categories[i])
    }

    /// Returns all dhikr items in `category_id` sorted by `order_index ASC`.
    pub fn adhkar_in_category(&self, category_id: &str) -> Vec<&DhikrEntry> {
        self.by_category
            .get(category_id)
            .map(|indices| indices.iter().map(|&i| &self.adhkar[i]).collect())
            .unwrap_or_default()
    }

    /// Looks up a single dhikr by ID.
    pub fn dhikr(&self, id: &str) -> Option<&DhikrEntry> {
        self.dhikr_index.get(id).map(|&i| &self.adhkar[i])
    }

    /// Returns every dhikr item loaded in the catalog.
    pub fn all_adhkar(&self) -> &[DhikrEntry] {
        &self.adhkar
    }

    /// Looks up multiple dhikr entries by ID in one pass, preserving requested order and
    /// skipping unknown IDs (replaces 29-category full catalog scans for Saved Adhkar).
    pub fn adhkar_by_ids(&self, ids: &[&str]) -> Vec<DhikrEntry> {
        let mut out = Vec::with_capacity(ids.len());
        for &id in ids {
            if let Some(entry) = self.dhikr(id) {
                out.push(entry.clone());
            }
        }
        out
    }
}
