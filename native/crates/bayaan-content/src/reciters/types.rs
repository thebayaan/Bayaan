//! Domain types of the reciter catalog: reciters, rewayah streams, filters, sort orders and
//! audio source records.

use super::*;

// ── Domain Types ────────────────────────────────────────────────────────────

/// Sort mode for `BrowseReciters` / `FilterModal` (`FilterModal.tsx:42`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum ReciterBrowseSortMode {
    #[default]
    Featured,
    Alphabetical,
    Favorites,
}

/// Complete composable filter + sort query for `BrowseAllReciters` (`BrowseReciters.tsx:272-361`).
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct BrowseRecitersFilter {
    pub surah_id: Option<u16>,
    pub query: Option<String>,
    pub teacher: Option<String>,
    pub student: Option<String>,
    pub styles: Vec<String>,
    pub rewayat_chip_keys: Vec<String>,
    pub sort_by: ReciterBrowseSortMode,
}

/// Curated editorial reciter collections (mirrors `Bayaan/data/reciterCollections.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ReciterCollectionKind {
    Featured,
    Trending,
    BayaanOriginals,
    Tajweed,
    Memorization,
    BeginnerFriendly,
    DiverseRewayat,
}

/// One moshaf / rewayah recitation stream offered by a reciter.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CatalogRewayahStream {
    pub id: String,
    pub reciter_id: String,
    /// Raw API rewayah name (e.g. `"Hafs A'n Assem"`).
    pub raw_name: String,
    /// Canonical URL/filter slug (e.g. `"hafs"`, `"warsh"`, `"qalon"`, `"al-duri-amr"`).
    pub slug: String,
    /// Clean user-facing label (e.g. `"Hafs"`, `"Warsh"`, `"Qalun"`).
    pub display_name: String,
    /// Mapped Mushaf [`RewayahId`] when one of Bayaan's 8 Mushaf rewayat applies.
    pub mushaf_rewayah: Option<RewayahId>,
    pub raw_style: String,
    pub style: RecitationStyle,
    /// Normalized audio server base URL (trailing slash trimmed).
    pub server_url: String,
    pub surah_total: u16,
    /// Sorted unique valid 1..=114 surah numbers available on this stream.
    pub surah_list: Vec<u16>,
    pub source_type: Option<String>,
    pub mp3quran_read_id: Option<u32>,
    pub qdc_reciter_id: Option<u32>,
    pub has_timestamps: bool,
    pub timestamps_surah_list: Vec<u16>,
}

impl CatalogRewayahStream {
    /// Returns `true` if `surah` (1..=114) is available on this stream.
    pub fn has_surah(&self, surah: u16) -> bool {
        if !(1..=114).contains(&surah) {
            return false;
        }
        self.surah_list.is_empty() || self.surah_list.binary_search(&surah).is_ok()
    }

    /// Returns `true` if all 114 surahs are available on this stream.
    pub fn is_complete_quran(&self) -> bool {
        self.surah_total >= 114 || self.surah_list.len() >= 114
    }

    /// Builds the streaming MP3 URL for `surah` (1..=114), applying Bayaan's exact
    /// Cloudflare R2 `?v=2` cache-buster overrides from `utils/audioFileUrl.ts`.
    pub fn audio_url(&self, surah: u16) -> BayaanResult<String> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        if !self.has_surah(surah) {
            return Err(BayaanError::NotFound {
                entity: "reciter_surah".to_owned(),
                key: format!("{}:{}:{surah}", self.reciter_id, self.id),
            });
        }
        Ok(build_surah_audio_url(&self.server_url, &self.id, surah))
    }

    /// Converts into the UniFFI-shared [`bayaan_models::ReciterRewayah`] record.
    pub fn to_model(&self) -> ReciterRewayah {
        ReciterRewayah {
            id: self.id.clone(),
            reciter_id: self.reciter_id.clone(),
            name: self.raw_name.clone(),
            rewayah_id: self.mushaf_rewayah,
            style: self.style,
            server_url: self.server_url.clone(),
            surah_total: self.surah_total,
            surah_list: self.surah_list.clone(),
        }
    }
}

/// Full reciter catalog record.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CatalogReciter {
    pub id: String,
    pub name: String,
    pub name_arabic: Option<String>,
    pub slug: String,
    pub image_url: Option<String>,
    pub date: Option<String>,
    pub rewayat: Vec<CatalogRewayahStream>,
}

impl CatalogReciter {
    /// A saved reciter the catalogue no longer lists: nothing to play, and the name and photo of
    /// `known`, an older copy, when there is one.
    pub fn departed(id: &str, known: Option<&CatalogReciter>) -> Self {
        Self {
            id: id.to_owned(),
            name: known.map_or_else(|| "Reciter".to_owned(), |r| r.name.clone()),
            name_arabic: known.map_or_else(|| Some("القارئ".to_owned()), |r| r.name_arabic.clone()),
            slug: known.map_or_else(|| id.to_owned(), |r| r.slug.clone()),
            image_url: known.and_then(|r| r.image_url.clone()),
            date: None,
            rewayat: Vec::new(),
        }
    }

    /// Returns the first Hafs stream of any style, else the first stream.
    pub fn default_rewayah(&self) -> Option<&CatalogRewayahStream> {
        self.hafs_first_rewayat().first().copied()
    }

    /// The streams with the first Hafs one moved to the front and the rest in catalog order
    /// (`store/reciterStore.ts` `withHafsFirst`). RN orders only its default reciter this way.
    pub fn hafs_first_rewayat(&self) -> Vec<&CatalogRewayahStream> {
        let mut streams: Vec<&CatalogRewayahStream> = self.rewayat.iter().collect();
        if let Some(hafs) = streams.iter().position(|r| r.slug == "hafs") {
            streams[..=hafs].rotate_right(1);
        }
        streams
    }

    /// The stream to play `surah` in when the caller has no rewayah, such as a loved surah saved
    /// without one: the first that has the surah, else the first
    /// (`utils/rewayatForSurah.ts` `defaultRewayatIdForSurah`).
    pub fn rewayah_for_surah(&self, surah: u16) -> Option<&CatalogRewayahStream> {
        self.rewayat
            .iter()
            .find(|r| r.has_surah(surah))
            .or_else(|| self.rewayat.first())
    }

    /// Returns true if any rewayah of this reciter offers all 114 surahs.
    pub fn has_complete_quran(&self) -> bool {
        self.rewayat
            .iter()
            .any(CatalogRewayahStream::is_complete_quran)
    }

    /// Returns true if any rewayah of this reciter supports Follow-Along timestamps.
    pub fn has_timestamps(&self) -> bool {
        self.rewayat.iter().any(|r| r.has_timestamps)
    }

    /// Returns the highest surah count across this reciter's streams.
    pub fn max_surah_count(&self) -> u16 {
        self.rewayat
            .iter()
            .map(|r| r.surah_total.max(r.surah_list.len() as u16))
            .max()
            .unwrap_or(0)
    }

    /// Converts into the UniFFI-shared [`bayaan_models::Reciter`] record.
    pub fn to_model(&self) -> Reciter {
        Reciter {
            id: self.id.clone(),
            name: self.name.clone(),
            name_arabic: self.name_arabic.clone(),
            image_url: self.image_url.clone(),
            rewayat: self
                .rewayat
                .iter()
                .map(CatalogRewayahStream::to_model)
                .collect(),
        }
    }
}

/// Resolved reciter portrait / artwork reference.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterArtwork {
    pub reciter_id: String,
    /// HTTPS-normalized remote image URL when present in catalog.
    pub remote_url: Option<String>,
    /// Canonical hyphenated local asset key (mirrors `reciterImages.ts`).
    pub local_asset_key: String,
    /// Optional CDN fallback URL constructed when `cdn_base` is supplied.
    pub cdn_fallback_url: Option<String>,
}

/// Summary count of reciters offering a given canonical rewayah.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RewayahCatalogSummary {
    pub slug: String,
    pub display_name: String,
    pub teacher: String,
    pub mushaf_rewayah: Option<RewayahId>,
    pub reciter_count: u32,
}

/// Sort order for reciter directory queries.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub enum ReciterSortOrder {
    #[default]
    Default,
    NameAsc,
    SurahCountDesc,
    FavoritesFirst,
}

/// Composable query & filter criteria for [`ReciterCatalog::search_and_filter`].
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterFilter {
    pub query: Option<String>,
    pub rewayah_slug: Option<String>,
    pub mushaf_rewayah: Option<RewayahId>,
    pub style: Option<RecitationStyle>,
    pub has_surah: Option<u16>,
    pub complete_quran_only: bool,
    pub has_timestamps_only: bool,
    pub favorites_only: bool,
    pub collection: Option<ReciterCollectionKind>,
    pub sort: ReciterSortOrder,
}

/// Verse-by-verse audio source pattern for [`verse_audio_url`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum VerseAudioSource {
    /// Standard EveryAyah folder (e.g. `"Alafasy_128kbps"` ->
    /// `https://everyayah.com/data/Alafasy_128kbps/001001.mp3`).
    EveryAyah { folder: String },
    /// QuranCDN / verses.quran.com path (e.g. `"Alafasy/mp3"` ->
    /// `https://verses.quran.com/Alafasy/mp3/001001.mp3`).
    QuranCdn { reciter_path: String },
    /// Custom base URL appending `/{surah:03}{ayah:03}.mp3`.
    BaseUrl { base_url: String },
    /// Custom template supporting `{surah}`, `{surah_padded}`, `{ayah}`,
    /// `{ayah_padded}`, and `{verse_key}` placeholders.
    Template { template: String },
}
