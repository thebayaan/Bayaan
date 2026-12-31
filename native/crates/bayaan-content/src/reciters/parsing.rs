//! Loading the catalog from bundled or API JSON, merging API pages, and mapping raw records
//! and rewayah slugs to domain types.

use super::*;

impl ReciterCatalog {
    /// Loads reciters from a JSON file (`reciters-fallback.json` or live API response JSON).
    pub fn from_json_file(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to read reciters JSON '{}': {e}",
                path.as_ref().display()
            ),
        })?;
        Self::from_json_str(&content, None)
    }

    /// Loads reciters JSON alongside an optional `rewayat-slugs.json` mapping file.
    pub fn from_json_files(
        reciters_path: impl AsRef<Path>,
        rewayat_slugs_path: Option<&Path>,
    ) -> BayaanResult<Self> {
        let reciters_json =
            std::fs::read_to_string(reciters_path.as_ref()).map_err(|e| BayaanError::IoError {
                message: format!(
                    "failed to read reciters JSON '{}': {e}",
                    reciters_path.as_ref().display()
                ),
            })?;
        let slugs_json = match rewayat_slugs_path {
            Some(p) => Some(
                std::fs::read_to_string(p).map_err(|e| BayaanError::IoError {
                    message: format!("failed to read rewayat slugs JSON '{}': {e}", p.display()),
                })?,
            ),
            None => None,
        };
        Self::from_json_str(&reciters_json, slugs_json.as_deref())
    }

    /// Parses reciters JSON (either bare JSON array `[...]` or live API envelope
    /// `{"data": [...], "meta": {...}}`) plus optional `rewayat-slugs.json`.
    pub fn from_json_str(
        reciters_json: &str,
        rewayat_slugs_json: Option<&str>,
    ) -> BayaanResult<Self> {
        let mut slug_map = default_rewayah_slug_map();
        if let Some(slugs_str) = rewayat_slugs_json {
            let parsed: RawRewayatSlugs =
                serde_json::from_str(slugs_str).map_err(|e| BayaanError::SerializationError {
                    message: format!("failed to parse rewayat-slugs JSON: {e}"),
                })?;
            for (k, v) in parsed.rewayat {
                slug_map.insert(k.to_lowercase(), v);
            }
        }

        let raw_list = parse_raw_reciter_list(reciters_json)?;
        Ok(Self::build(raw_list, slug_map))
    }

    /// Merges a fresh API response page (`{"data": [...]}` or `[...]`) into this catalog,
    /// updating existing reciters by ID and appending newly added reciters.
    pub fn merge_api_json(&mut self, api_json: &str) -> BayaanResult<usize> {
        let incoming = parse_raw_reciter_list(api_json)?;
        let count = incoming.len();
        let mut by_id: HashMap<String, CatalogReciter> =
            self.reciters.drain(..).map(|r| (r.id.clone(), r)).collect();

        for raw in incoming {
            let reciter = convert_raw_reciter(raw, &self.rewayah_slug_map);
            by_id.insert(reciter.id.clone(), reciter);
        }

        let mut merged: Vec<CatalogReciter> = by_id.into_values().collect();
        merged.sort_by_cached_key(|a| (a.name.to_lowercase(), a.id.clone()));

        let rebuilt = Self::from_converted(merged, self.rewayah_slug_map.clone());
        *self = rebuilt;
        Ok(count)
    }

    /// Replaces the whole catalog with the pages of one complete API download, in API order, so
    /// reciters the backend removed disappear (`services/dataService.ts` `populateReciters`).
    ///
    /// Leaves the catalog unchanged when a page is malformed (`Err`) or there are no reciters
    /// (`Ok(0)`). Timestamp marks are not carried over: call [`Self::mark_timestamp_rewayat_ids`]
    /// again. Returns the number of reciters now listed.
    pub fn replace_from_api_pages<S: AsRef<str>>(&mut self, pages: &[S]) -> BayaanResult<usize> {
        let mut seen: HashSet<String> = HashSet::new();
        let mut rows = Vec::new();
        for page in pages {
            for raw in parse_raw_reciter_list(page.as_ref())? {
                // A row can repeat when the list shifts between two page requests.
                if seen.insert(raw.id.clone()) {
                    rows.push(raw);
                }
            }
        }
        if rows.is_empty() {
            return Ok(0);
        }
        *self = Self::build(rows, self.rewayah_slug_map.clone());
        Ok(self.len())
    }

    /// Marks timestamp-supported rewayat IDs (e.g. from `TimestampsDb::list_reciters`).
    pub fn mark_timestamp_rewayat_ids(&mut self, supported_rewayat_ids: &HashSet<String>) {
        for reciter in &mut self.reciters {
            for rw in &mut reciter.rewayat {
                if supported_rewayat_ids.contains(&rw.id) {
                    rw.has_timestamps = true;
                }
            }
        }
    }

    fn build(raw_list: Vec<RawReciter>, slug_map: HashMap<String, String>) -> Self {
        let converted: Vec<CatalogReciter> = raw_list
            .into_iter()
            .map(|r| convert_raw_reciter(r, &slug_map))
            .collect();
        Self::from_converted(converted, slug_map)
    }

    fn from_converted(
        reciters: Vec<CatalogReciter>,
        rewayah_slug_map: HashMap<String, String>,
    ) -> Self {
        let mut reciters = fold_merged_reciters(reciters);
        // Removed reciters (`utils/removedReciters.ts`) never reach the catalog, and a
        // removed recitation listed under another reciter is dropped from it.
        reciters.retain(|r| {
            !bayaan_db::removed_reciters::is_removed_catalog_reciter(
                &r.slug,
                r.rewayat.iter().map(|rw| rw.id.as_str()),
            )
        });
        for reciter in &mut reciters {
            reciter
                .rewayat
                .retain(|rw| !bayaan_db::removed_reciters::is_removed_rewayah_id(&rw.id));
        }
        let mut id_index = HashMap::with_capacity(reciters.len());
        let mut slug_index = HashMap::with_capacity(reciters.len());
        let mut rewayat_index = HashMap::new();

        for (r_idx, reciter) in reciters.iter().enumerate() {
            id_index.insert(reciter.id.clone(), r_idx);
            slug_index.insert(reciter.slug.clone(), r_idx);
            for (rw_idx, rw) in reciter.rewayat.iter().enumerate() {
                rewayat_index.insert(rw.id.clone(), (r_idx, rw_idx));
            }
        }

        let search_docs: Vec<ReciterSearchDoc> =
            reciters.iter().map(reciter_to_search_doc).collect();
        let unified_search = UnifiedCatalogSearch::new(&search_docs);

        Self {
            reciters,
            id_index,
            slug_index,
            rewayat_index,
            rewayah_slug_map,
            unified_search,
        }
    }
}

// ── Private Parsing & Mapping Helpers ───────────────────────────────────────

#[derive(Debug, Deserialize)]
#[serde(untagged)]
enum RawReciterPayload {
    List(Vec<RawReciter>),
    Envelope { data: Vec<RawReciter> },
}

/// Reads an explicit JSON null as the default, which `#[serde(default)]` alone does not.
fn null_to_default<'de, D, T>(deserializer: D) -> Result<T, D::Error>
where
    D: Deserializer<'de>,
    T: Default + Deserialize<'de>,
{
    Ok(Option::<T>::deserialize(deserializer)?.unwrap_or_default())
}

fn null_to_empty_list<'de, D, T>(deserializer: D) -> Result<Option<Vec<T>>, D::Error>
where
    D: Deserializer<'de>,
    T: Deserialize<'de>,
{
    null_to_default(deserializer).map(Some)
}

#[derive(Debug, Deserialize)]
struct RawReciter {
    id: String,
    name: String,
    #[serde(default)]
    name_arabic: Option<String>,
    #[serde(default)]
    slug: Option<String>,
    #[serde(default)]
    date: Option<String>,
    #[serde(default)]
    image_url: Option<String>,
    #[serde(default, deserialize_with = "null_to_default")]
    rewayat: Vec<RawRewayat>,
}

#[derive(Debug, Deserialize)]
struct RawRewayat {
    id: String,
    #[serde(default)]
    reciter_id: Option<String>,
    name: String,
    #[serde(default, deserialize_with = "null_to_default")]
    style: String,
    server: String,
    #[serde(default, deserialize_with = "null_to_default")]
    surah_total: u16,
    /// `None` when the key is missing, which means all 114. An explicit null or empty list means
    /// no surah is available (`services/dataService.ts` turns null into `[]`).
    #[serde(default, deserialize_with = "null_to_empty_list")]
    surah_list: Option<Vec<Option<u16>>>,
    #[serde(default)]
    source_type: Option<String>,
    #[serde(default)]
    mp3quran_read_id: Option<u32>,
    #[serde(default)]
    qdc_reciter_id: Option<u32>,
    #[serde(default)]
    has_timestamps: Option<bool>,
    #[serde(default)]
    timestamps_surah_list: Option<Vec<u16>>,
}

#[derive(Debug, Deserialize)]
struct RawRewayatSlugs {
    #[serde(default)]
    rewayat: HashMap<String, String>,
}

fn parse_raw_reciter_list(json: &str) -> BayaanResult<Vec<RawReciter>> {
    let payload: RawReciterPayload =
        serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to parse reciters JSON: {e}"),
        })?;
    Ok(match payload {
        RawReciterPayload::List(v) => v,
        RawReciterPayload::Envelope { data } => data,
    })
}

fn convert_raw_reciter(raw: RawReciter, slug_map: &HashMap<String, String>) -> CatalogReciter {
    let reciter_id = raw.id;
    let slug = raw
        .slug
        .filter(|s| !s.trim().is_empty())
        .map(|s| format_reciter_asset_slug(&s))
        .unwrap_or_else(|| format_reciter_asset_slug(&raw.name));

    let rewayat: Vec<CatalogRewayahStream> = raw
        .rewayat
        .into_iter()
        .filter_map(|rw| {
            let lists_surahs = rw.surah_list.is_some();
            let mut surah_list: Vec<u16> = rw
                .surah_list
                .unwrap_or_default()
                .into_iter()
                .flatten()
                .filter(|&s| (1..=114).contains(&s))
                .collect();
            if lists_surahs && surah_list.is_empty() {
                // An empty `CatalogRewayahStream::surah_list` means all 114, so keeping this
                // stream would offer files that do not exist.
                return None;
            }
            surah_list.sort_unstable();
            surah_list.dedup();

            let rw_slug = normalize_rewayah_slug(&rw.name, slug_map);
            let canonical_info = find_canonical_info(&rw_slug);
            let display_name = canonical_info
                .map(|c| c.display_name.to_owned())
                .unwrap_or_else(|| rw.name.clone());
            let mushaf_rewayah = canonical_info
                .and_then(|c| c.mushaf_rewayah)
                .or_else(|| map_slug_to_mushaf_rewayah(&rw_slug));

            let surah_total = if rw.surah_total > 0 {
                rw.surah_total
            } else {
                surah_list.len() as u16
            };

            let timestamps_surah_list = rw.timestamps_surah_list.unwrap_or_default();
            let has_timestamps = rw
                .has_timestamps
                .unwrap_or(!timestamps_surah_list.is_empty());

            Some(CatalogRewayahStream {
                id: rw.id,
                reciter_id: rw.reciter_id.unwrap_or_else(|| reciter_id.clone()),
                raw_name: rw.name,
                slug: rw_slug,
                display_name,
                mushaf_rewayah,
                style: RecitationStyle::from_raw(&rw.style),
                raw_style: rw.style,
                server_url: rw.server.trim_end_matches('/').to_owned(),
                surah_total,
                surah_list,
                source_type: rw.source_type,
                mp3quran_read_id: rw.mp3quran_read_id,
                qdc_reciter_id: rw.qdc_reciter_id,
                has_timestamps,
                timestamps_surah_list,
            })
        })
        .collect();

    let name_arabic = raw
        .name_arabic
        .filter(|s| !s.trim().is_empty())
        .or_else(|| reciter_arabic_name_for(&reciter_id, &raw.name).map(str::to_owned));

    CatalogReciter {
        id: reciter_id,
        name: raw.name,
        name_arabic,
        slug,
        image_url: raw.image_url.and_then(|u| normalize_https_url(&u)),
        date: raw.date,
        rewayat,
    }
}

fn default_rewayah_slug_map() -> HashMap<String, String> {
    let entries = [
        ("hafs a'n assem", "hafs"),
        ("hafs a'n asim", "hafs"),
        ("hafs an asim", "hafs"),
        ("hafs", "hafs"),
        ("warsh a'n nafi'", "warsh"),
        (
            "warsh a'n nafi' men tariq abi baker alasbahani",
            "warsh-asbahani",
        ),
        ("warsh a'n nafi' men tariq alazraq", "warsh-azraq"),
        ("warsh", "warsh"),
        ("qalon a'n nafi'", "qalon"),
        ("qalun", "qalon"),
        ("qalon a'n nafi' men tariq abi nasheet", "qalon-nasheet"),
        ("albizi a'n ibn katheer", "al-bazzi"),
        ("al-bazzi", "al-bazzi"),
        ("bazzi", "al-bazzi"),
        ("albizi and qunbol a'n ibn katheer", "al-bazzi-qunbul"),
        ("qunbol a'n ibn katheer", "qunbul"),
        ("qunbul", "qunbul"),
        ("aldori a'n abi amr", "al-duri-amr"),
        ("al-duri", "al-duri-amr"),
        ("duri", "al-duri-amr"),
        ("assosi a'n abi amr", "al-susi"),
        ("al-susi", "al-susi"),
        ("susi", "al-susi"),
        ("hesham a'n ibn amer", "hisham"),
        ("hesham a'n abi a'mer", "hisham"),
        ("hisham", "hisham"),
        ("ibn thakwan a'n ibn amer", "ibn-dhakwan"),
        ("ibn dhakwan", "ibn-dhakwan"),
        ("shu'bah a'n assem", "shubah"),
        ("sho'bah a'n asim", "shubah"),
        ("shubah", "shubah"),
        ("khalaf a'n hamzah", "khalaf"),
        ("khallad a'n hamzah", "khallad"),
        ("abu al-harith a'n al-kisa'i", "abu-al-harith"),
        ("aldorai a'n al-kisa'ai", "al-duri-kisai"),
        ("ibn wardan a'n abi ja'far", "ibn-wardan"),
        ("ibn jammaz a'n abi ja'far", "ibn-jammaz"),
        ("ruwais a'n ya'qub", "ruwais"),
        ("rawh a'n ya'qub", "rawh"),
        ("rowis and rawh a'n yakoob al hadrami", "ruwais-rawh"),
        ("ishaq a'n khalaf al-bazzar", "ishaq"),
        ("idris a'n khalaf al-bazzar", "idris"),
    ];
    entries
        .into_iter()
        .map(|(k, v)| (k.to_owned(), v.to_owned()))
        .collect()
}

pub(super) fn normalize_rewayah_slug(raw: &str, slug_map: &HashMap<String, String>) -> String {
    let lower = raw.trim().to_lowercase();
    if let Some(mapped) = slug_map.get(&lower) {
        return mapped.clone();
    }
    if lower.contains("hafs") {
        return "hafs".to_owned();
    }
    if lower.contains("warsh") {
        return "warsh".to_owned();
    }
    if lower.contains("qalon") || lower.contains("qalun") {
        return "qalon".to_owned();
    }
    if lower.contains("shu'bah") || lower.contains("sho'bah") || lower.contains("shubah") {
        return "shubah".to_owned();
    }
    format_reciter_asset_slug(raw)
}

fn find_canonical_info(slug: &str) -> Option<&'static CanonicalRewayahInfo> {
    let base = match slug {
        "warsh-asbahani" | "warsh-azraq" => "warsh",
        "qalon-nasheet" => "qalon",
        "al-bazzi-qunbul" => "al-bazzi",
        other => other,
    };
    CANONICAL_REWAYAT_REGISTRY
        .iter()
        .find(|info| info.slug == base)
}

fn map_slug_to_mushaf_rewayah(slug: &str) -> Option<RewayahId> {
    match slug {
        "hafs" => Some(RewayahId::Hafs),
        "warsh" | "warsh-asbahani" | "warsh-azraq" => Some(RewayahId::Warsh),
        "qalon" | "qalon-nasheet" | "qalun" => Some(RewayahId::Qalun),
        "shubah" => Some(RewayahId::Shubah),
        "al-bazzi" | "al-bazzi-qunbul" | "bazzi" => Some(RewayahId::Bazzi),
        "qunbul" => Some(RewayahId::Qunbul),
        "al-duri-amr" | "duri" => Some(RewayahId::Duri),
        "al-susi" | "susi" => Some(RewayahId::Susi),
        _ => None,
    }
}
