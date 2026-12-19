//! UniFFI DTOs for `bayaan-content`: Adhkar (29 super-categories + Tasbih),
//! Reciters Catalog (224+ reciters + collections + system playlists),
//! Multi-Translation, Multi-Tafseer, and PR #589 Recommended Content.

use std::collections::HashMap;

use bayaan_content::{
    AdhkarAudioRef, AdhkarCategoryGroup, AdhkarSearchResults, AdhkarSuperCategory, BentoColumn,
    CatalogApiSyncPlan, CatalogPollPlan, CatalogReciter, CatalogRewayahStream,
    CatalogVersionPollDecision, DhikrEntry, EditionInstallState, ReciterCollectionKind,
    SuperCategoryAdhkar, SuperCategoryDailyProgress, SuperCategorySection, SystemPlaylistSpec,
    TafseerCatalogEntry, TafseerInlineSpan, TafseerSectionNode, TafseerSpanKind,
    TranslationCatalogEntry, TranslationSearchHit, VerseTafseer, VerseTranslation,
};
use bayaan_db::{TasbihProgress, TasbihStats};
use bayaan_models::{
    AdhkarCategory, LanguageCode, RecitationStyle, RewayahId, TextDirection, VerseKey,
};

// ── Adhkar & Tasbih ─────────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiSuperCategorySection {
    Main,
    Other,
}

impl From<SuperCategorySection> for FfiSuperCategorySection {
    fn from(s: SuperCategorySection) -> Self {
        match s {
            SuperCategorySection::Main => Self::Main,
            SuperCategorySection::Other => Self::Other,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiBentoColumn {
    Left,
    Right,
}

impl From<BentoColumn> for FfiBentoColumn {
    fn from(c: BentoColumn) -> Self {
        match c {
            BentoColumn::Left => Self::Left,
            BentoColumn::Right => Self::Right,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarSuperCategory {
    pub id: String,
    pub title: String,
    pub arabic_title: String,
    pub color: String,
    pub height_multiplier: u8,
    pub column: FfiBentoColumn,
    pub sort_order: u16,
    pub section: FfiSuperCategorySection,
    pub category_ids: Vec<String>,
    pub dhikr_ids: Option<Vec<String>>,
    pub audio_overrides: HashMap<String, String>,
    pub item_count: u32,
}

impl From<AdhkarSuperCategory> for FfiAdhkarSuperCategory {
    fn from(sc: AdhkarSuperCategory) -> Self {
        Self {
            id: sc.id,
            title: sc.title,
            arabic_title: sc.arabic_title,
            color: sc.color,
            height_multiplier: sc.height_multiplier,
            column: sc.column.into(),
            sort_order: sc.sort_order,
            section: sc.section.into(),
            category_ids: sc.category_ids,
            dhikr_ids: sc.dhikr_ids,
            audio_overrides: sc.audio_overrides,
            item_count: sc.item_count,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDhikrEntry {
    pub id: String,
    pub category_id: String,
    pub category_name: String,
    pub arabic: String,
    pub translation: String,
    pub transliteration: String,
    pub reference: String,
    pub repeat_count: u16,
    pub audio_url: Option<String>,
    pub audio_file: Option<String>,
    pub order_index: u32,
}

impl From<DhikrEntry> for FfiDhikrEntry {
    fn from(d: DhikrEntry) -> Self {
        Self {
            id: d.id,
            category_id: d.category_id,
            category_name: d.category_name,
            arabic: d.arabic,
            translation: d.translation,
            transliteration: d.transliteration,
            reference: d.reference,
            repeat_count: d.repeat_count,
            audio_url: d.audio_url,
            audio_file: d.audio_file,
            order_index: d.order_index,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarCategoryGroup {
    pub category_id: String,
    pub category_title: String,
    pub short_title: String,
    pub adhkar: Vec<FfiDhikrEntry>,
}

impl From<AdhkarCategoryGroup> for FfiAdhkarCategoryGroup {
    fn from(g: AdhkarCategoryGroup) -> Self {
        Self {
            category_id: g.category_id,
            category_title: g.category_title,
            short_title: g.short_title,
            adhkar: g.adhkar.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSuperCategoryAdhkar {
    pub super_category: FfiAdhkarSuperCategory,
    pub category_groups: Vec<FfiAdhkarCategoryGroup>,
    pub total_items: u32,
    pub skip_subcategory_screen: bool,
}

impl From<SuperCategoryAdhkar> for FfiSuperCategoryAdhkar {
    fn from(s: SuperCategoryAdhkar) -> Self {
        Self {
            super_category: s.super_category.into(),
            category_groups: s.category_groups.into_iter().map(Into::into).collect(),
            total_items: s.total_items,
            skip_subcategory_screen: s.skip_subcategory_screen,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarAudioRef {
    pub dhikr_id: String,
    pub audio_file: Option<String>,
    pub remote_url: Option<String>,
}

impl From<AdhkarAudioRef> for FfiAdhkarAudioRef {
    fn from(r: AdhkarAudioRef) -> Self {
        Self {
            dhikr_id: r.dhikr_id,
            audio_file: r.audio_file,
            remote_url: r.remote_url,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarSearchResults {
    pub super_categories: Vec<FfiAdhkarSuperCategory>,
    pub categories: Vec<AdhkarCategory>,
    pub adhkar: Vec<FfiDhikrEntry>,
}

impl From<AdhkarSearchResults> for FfiAdhkarSearchResults {
    fn from(r: AdhkarSearchResults) -> Self {
        Self {
            super_categories: r.super_categories.into_iter().map(Into::into).collect(),
            categories: r.categories,
            adhkar: r.adhkar.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTasbihProgress {
    pub dhikr_key: String,
    pub date_ymd: String,
    pub count: u32,
    pub target_count: u32,
    pub completed: bool,
    pub updated_at_ms: i64,
}

impl From<TasbihProgress> for FfiTasbihProgress {
    fn from(p: TasbihProgress) -> Self {
        Self {
            dhikr_key: p.dhikr_key,
            date_ymd: p.date_ymd,
            count: p.count,
            target_count: p.target_count,
            completed: p.completed,
            updated_at_ms: p.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiSuperCategoryDailyProgress {
    pub super_category_id: String,
    pub date_ymd: String,
    pub completed_items: u32,
    pub total_items: u32,
    pub total_taps: u32,
    pub percent_complete: f64,
    pub is_fully_completed: bool,
    pub item_counts: HashMap<String, u32>,
}

impl From<SuperCategoryDailyProgress> for FfiSuperCategoryDailyProgress {
    fn from(p: SuperCategoryDailyProgress) -> Self {
        Self {
            super_category_id: p.super_category_id,
            date_ymd: p.date_ymd,
            completed_items: p.completed_items,
            total_items: p.total_items,
            total_taps: p.total_taps,
            percent_complete: p.percent_complete,
            is_fully_completed: p.is_fully_completed,
            item_counts: p.item_counts,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTasbihStats {
    pub today_ymd: String,
    pub today_total_taps: u32,
    pub today_completed_items: u32,
    pub current_streak_days: u32,
    pub longest_streak_days: u32,
    pub lifetime_total_taps: u64,
    pub active_days_count: u32,
}

impl From<TasbihStats> for FfiTasbihStats {
    fn from(s: TasbihStats) -> Self {
        Self {
            today_ymd: s.today_ymd,
            today_total_taps: s.today_total_taps,
            today_completed_items: s.today_completed_items,
            current_streak_days: s.current_streak_days,
            longest_streak_days: s.longest_streak_days,
            lifetime_total_taps: s.lifetime_total_taps,
            active_days_count: s.active_days_count,
        }
    }
}

// ── Reciters & System Playlists ─────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiReciterCollectionKind {
    Featured,
    Trending,
    BayaanOriginals,
    Tajweed,
    Memorization,
    BeginnerFriendly,
    DiverseRewayat,
}

impl From<FfiReciterCollectionKind> for ReciterCollectionKind {
    fn from(k: FfiReciterCollectionKind) -> Self {
        match k {
            FfiReciterCollectionKind::Featured => Self::Featured,
            FfiReciterCollectionKind::Trending => Self::Trending,
            FfiReciterCollectionKind::BayaanOriginals => Self::BayaanOriginals,
            FfiReciterCollectionKind::Tajweed => Self::Tajweed,
            FfiReciterCollectionKind::Memorization => Self::Memorization,
            FfiReciterCollectionKind::BeginnerFriendly => Self::BeginnerFriendly,
            FfiReciterCollectionKind::DiverseRewayat => Self::DiverseRewayat,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCatalogRewayahStream {
    pub id: String,
    pub reciter_id: String,
    pub raw_name: String,
    pub slug: String,
    pub display_name: String,
    pub mushaf_rewayah: Option<RewayahId>,
    pub raw_style: String,
    pub style: RecitationStyle,
    pub server_url: String,
    pub surah_total: u16,
    pub surah_list: Vec<u16>,
    pub source_type: Option<String>,
    pub mp3quran_read_id: Option<u32>,
    pub qdc_reciter_id: Option<u32>,
    pub has_timestamps: bool,
    pub timestamps_surah_list: Vec<u16>,
}

impl From<CatalogRewayahStream> for FfiCatalogRewayahStream {
    fn from(r: CatalogRewayahStream) -> Self {
        Self {
            id: r.id,
            reciter_id: r.reciter_id,
            raw_name: r.raw_name,
            slug: r.slug,
            display_name: r.display_name,
            mushaf_rewayah: r.mushaf_rewayah,
            raw_style: r.raw_style,
            style: r.style,
            server_url: r.server_url,
            surah_total: r.surah_total,
            surah_list: r.surah_list,
            source_type: r.source_type,
            mp3quran_read_id: r.mp3quran_read_id,
            qdc_reciter_id: r.qdc_reciter_id,
            has_timestamps: r.has_timestamps,
            timestamps_surah_list: r.timestamps_surah_list,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCatalogReciter {
    pub id: String,
    pub name: String,
    pub name_arabic: Option<String>,
    pub slug: String,
    pub image_url: Option<String>,
    pub date: Option<String>,
    pub rewayat: Vec<FfiCatalogRewayahStream>,
}

impl From<CatalogReciter> for FfiCatalogReciter {
    fn from(r: CatalogReciter) -> Self {
        Self {
            id: r.id,
            name: r.name,
            name_arabic: r.name_arabic,
            slug: r.slug,
            image_url: r.image_url,
            date: r.date,
            rewayat: r.rewayat.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSystemPlaylistSpec {
    pub id: String,
    pub title: String,
    pub subtitle: Option<String>,
    pub description: String,
    pub background_color: String,
    pub surah_ids: Vec<u16>,
    pub height_multiplier: u8,
    pub column: FfiBentoColumn,
    pub order: u8,
}

impl From<&SystemPlaylistSpec> for FfiSystemPlaylistSpec {
    fn from(s: &SystemPlaylistSpec) -> Self {
        Self {
            id: s.id.to_owned(),
            title: s.title.to_owned(),
            subtitle: s.subtitle.map(str::to_owned),
            description: s.description.to_owned(),
            background_color: s.background_color.to_owned(),
            surah_ids: s.surah_ids.to_vec(),
            height_multiplier: s.height_multiplier,
            column: s.column.into(),
            order: s.order,
        }
    }
}

// ── Translations & Tafaseer ─────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiEditionInstallState {
    Bundled,
    Installed,
    Available,
}

impl From<EditionInstallState> for FfiEditionInstallState {
    fn from(s: EditionInstallState) -> Self {
        match s {
            EditionInstallState::Bundled => Self::Bundled,
            EditionInstallState::Installed => Self::Installed,
            EditionInstallState::Available => Self::Available,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTranslationCatalogEntry {
    pub identifier: String,
    pub language: String,
    pub name: String,
    pub english_name: String,
    pub direction: TextDirection,
    pub install_state: FfiEditionInstallState,
    pub is_recommended: bool,
    pub verse_count: u32,
    pub downloaded_at_ms: Option<i64>,
}

impl From<TranslationCatalogEntry> for FfiTranslationCatalogEntry {
    fn from(e: TranslationCatalogEntry) -> Self {
        Self {
            identifier: e.identifier,
            language: e.language,
            name: e.name,
            english_name: e.english_name,
            direction: e.direction,
            install_state: e.install_state.into(),
            is_recommended: e.is_recommended,
            verse_count: e.verse_count,
            downloaded_at_ms: e.downloaded_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiVerseTranslation {
    pub edition_id: String,
    pub edition_name: String,
    pub language: String,
    pub direction: TextDirection,
    pub verse_key: VerseKey,
    pub text: String,
    pub raw_text: String,
    pub footnotes: HashMap<String, String>,
}

impl From<VerseTranslation> for FfiVerseTranslation {
    fn from(v: VerseTranslation) -> Self {
        Self {
            edition_id: v.edition_id,
            edition_name: v.edition_name,
            language: v.language,
            direction: v.direction,
            verse_key: v.verse_key,
            text: v.text,
            raw_text: v.raw_text,
            footnotes: v.footnotes.into_iter().collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTranslationSearchHit {
    pub edition_id: String,
    pub edition_name: String,
    pub language: String,
    pub direction: TextDirection,
    pub verse_key: VerseKey,
    pub text: String,
    pub snippet: String,
}

impl From<TranslationSearchHit> for FfiTranslationSearchHit {
    fn from(h: TranslationSearchHit) -> Self {
        Self {
            edition_id: h.edition_id,
            edition_name: h.edition_name,
            language: h.language,
            direction: h.direction,
            verse_key: h.verse_key,
            text: h.text,
            snippet: h.snippet,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiTafseerSpanKind {
    Text,
    Narrator,
    Hadith,
    QuranQuote,
    Reference,
}

impl From<TafseerSpanKind> for FfiTafseerSpanKind {
    fn from(k: TafseerSpanKind) -> Self {
        match k {
            TafseerSpanKind::Text => Self::Text,
            TafseerSpanKind::Narrator => Self::Narrator,
            TafseerSpanKind::Hadith => Self::Hadith,
            TafseerSpanKind::QuranQuote => Self::QuranQuote,
            TafseerSpanKind::Reference => Self::Reference,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTafseerInlineSpan {
    pub kind: FfiTafseerSpanKind,
    pub text: String,
}

impl From<TafseerInlineSpan> for FfiTafseerInlineSpan {
    fn from(s: TafseerInlineSpan) -> Self {
        Self {
            kind: s.kind.into(),
            text: s.text,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiTafseerSectionNode {
    Heading { level: u8, text: String },
    Paragraph { spans: Vec<FfiTafseerInlineSpan> },
}

impl From<TafseerSectionNode> for FfiTafseerSectionNode {
    fn from(n: TafseerSectionNode) -> Self {
        match n {
            TafseerSectionNode::Heading { level, text } => Self::Heading { level, text },
            TafseerSectionNode::Paragraph { spans } => Self::Paragraph {
                spans: spans.into_iter().map(Into::into).collect(),
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTafseerCatalogEntry {
    pub identifier: String,
    pub language: String,
    pub name: String,
    pub english_name: String,
    pub author_name: Option<String>,
    pub direction: TextDirection,
    pub install_state: FfiEditionInstallState,
    pub is_recommended: bool,
    pub verse_count: u32,
    pub downloaded_at_ms: Option<i64>,
}

impl From<TafseerCatalogEntry> for FfiTafseerCatalogEntry {
    fn from(e: TafseerCatalogEntry) -> Self {
        Self {
            identifier: e.identifier,
            language: e.language,
            name: e.name,
            english_name: e.english_name,
            author_name: e.author_name,
            direction: e.direction,
            install_state: e.install_state.into(),
            is_recommended: e.is_recommended,
            verse_count: e.verse_count,
            downloaded_at_ms: e.downloaded_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiVerseTafseer {
    pub edition_id: String,
    pub edition_name: String,
    pub author_name: Option<String>,
    pub language: String,
    pub direction: TextDirection,
    pub surah_number: u16,
    pub from_ayah: u16,
    pub to_ayah: u16,
    pub group_verse_key: String,
    pub raw_html: String,
    pub plain_text: String,
    pub sections: Vec<FfiTafseerSectionNode>,
}

impl From<VerseTafseer> for FfiVerseTafseer {
    fn from(t: VerseTafseer) -> Self {
        Self {
            edition_id: t.edition_id,
            edition_name: t.edition_name,
            author_name: t.author_name,
            language: t.language,
            direction: t.direction,
            surah_number: t.surah_number,
            from_ayah: t.from_ayah,
            to_ayah: t.to_ayah,
            group_verse_key: t.group_verse_key,
            raw_html: t.raw_html,
            plain_text: t.plain_text,
            sections: t.sections.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRecommendedContent {
    pub language: LanguageCode,
    pub translation_id: Option<String>,
    pub tafseer_id: Option<String>,
    pub needs_translation: bool,
    pub default_active_translations: Vec<String>,
    pub default_active_tafseer: Option<String>,
    pub has_pending_downloads: bool,
    pub pending_translation_id: Option<String>,
    pub pending_tafseer_id: Option<String>,
}

// ── Runtime Catalog Sync: Killswitch & Version Poll (`F-CT-01`) ─────────────

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCatalogKillswitchResult {
    pub use_backend_api: bool,
    pub fallback_applied: bool,
    pub active_reciter_count: u32,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCatalogPollPlan {
    pub should_poll: bool,
    pub endpoint_url: Option<String>,
    pub timeout_ms: u64,
}

impl From<CatalogPollPlan> for FfiCatalogPollPlan {
    fn from(plan: CatalogPollPlan) -> Self {
        Self {
            should_poll: plan.should_poll,
            endpoint_url: plan.endpoint_url,
            timeout_ms: plan.timeout_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCatalogVersionPollDecision {
    pub should_refetch: bool,
    pub remote_version: Option<String>,
    pub versioned_url: Option<String>,
}

impl From<CatalogVersionPollDecision> for FfiCatalogVersionPollDecision {
    fn from(decision: CatalogVersionPollDecision) -> Self {
        Self {
            should_refetch: decision.should_refetch,
            remote_version: decision.remote_version,
            versioned_url: decision.versioned_url,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCatalogApiSyncPlan {
    pub can_fetch_from_api: bool,
    pub should_refresh_now: bool,
    pub killswitch_url: Option<String>,
    pub killswitch_timeout_ms: u64,
    pub first_page_url: Option<String>,
    pub first_load_timeout_ms: u64,
    pub refresh_timeout_ms: u64,
    pub page_size: u32,
}

impl From<CatalogApiSyncPlan> for FfiCatalogApiSyncPlan {
    fn from(plan: CatalogApiSyncPlan) -> Self {
        Self {
            can_fetch_from_api: plan.can_fetch_from_api,
            should_refresh_now: plan.should_refresh_now,
            killswitch_url: plan.killswitch_url,
            killswitch_timeout_ms: plan.killswitch_timeout_ms,
            first_page_url: plan.first_page_url,
            first_load_timeout_ms: plan.first_load_timeout_ms,
            refresh_timeout_ms: plan.refresh_timeout_ms,
            page_size: plan.page_size,
        }
    }
}
