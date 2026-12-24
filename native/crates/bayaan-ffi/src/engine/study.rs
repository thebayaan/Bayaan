//! Word study, i'rab, word by word, similar verses and the read helpers behind them.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::SystemTime;

use bayaan_models::{
    BayaanError, GharibEntry, IrabPassage, IrabWord, LanguageCode, MushafScript, RasmNote,
    RewayahId, SimilarVerseGroup, SimilarVerseMatch, VerseKey, WbwWord, WordStudySource,
};
use bayaan_mushaf::{MushafEngine, TajweedConfig, analyze_text_tajweed, word_contains_allah_name};
use bayaan_quran::{default_script_for_rewayah, dk_to_qul_position};
use serde::Deserialize;
use serde::de::DeserializeOwned;

use crate::mushaf_native_ffi::{
    FfiIrabBookInfo, FfiIrabBookPassages, FfiPageThemeZebraEntry, FfiQuranRoot, FfiQuranRootLemma,
    FfiRootSearchHits, FfiSharedPhraseGroup, FfiWordReadingSlot, FfiWordStudyBooksTab,
    FfiWordStudyWordsTab,
};
use crate::mushaf_types::{FfiTajweedSpan, convert_tajweed_spans};
use crate::types::FfiAyahTheme;

use super::{BayaanEngine, lock_state, read_lock};

/// Theme passages by surah, in reading order.
type ThemesBySurah = HashMap<u16, Vec<FfiAyahTheme>>;

/// The last theme catalog read, with its path and modification time.
///
/// Its two files hold 440 KB of JSON, and every mushaf page asks for them with "Show themes" on.
static THEMES: Mutex<Option<(PathBuf, SystemTime, ThemesBySurah)>> = Mutex::new(None);

#[uniffi::export]
impl BayaanEngine {
    // ── Word Study, I'rab & WBW ─────────────────────────────────────────────

    /// Returns word-level I'rab & morphology analyses for `verse_key` from `irab-v2.db`.
    pub fn irab_for_verse(&self, verse_key: VerseKey) -> Result<Vec<IrabWord>, BayaanError> {
        self.ensure_irab()?;
        let guard = read_lock(&self.irab, "irab")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "irab-v2.db".to_owned(),
        })?;
        db.irab_for_verse(verse_key)
    }

    /// Returns classical I'rab commentary passages for `verse_key`.
    pub fn irab_passages_for_verse(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<IrabPassage>, BayaanError> {
        self.ensure_irab()?;
        let guard = read_lock(&self.irab, "irab")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "irab-v2.db".to_owned(),
        })?;
        db.passages_for_verse(verse_key)
    }

    /// Returns Gharib al-Quran vocabulary entries for `verse_key`.
    pub fn gharib_for_verse(&self, verse_key: VerseKey) -> Result<Vec<GharibEntry>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "gharib-v1.db".to_owned(),
        })?;
        db.gharib_for_verse(verse_key)
    }

    /// Returns confirmed orthographic Rasm notes for `verse_key`.
    pub fn rasm_for_verse(&self, verse_key: VerseKey) -> Result<Vec<RasmNote>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "rasm-v1.db".to_owned(),
        })?;
        db.rasm_for_verse(verse_key)
    }

    /// Returns unified similar-verse groups for `verse_key`.
    pub fn similar_verses(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<SimilarVerseGroup>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "matching-ayah.db / mutashabihat.db".to_owned(),
        })?;
        db.similar_verses_for_verse(verse_key)
    }

    /// Returns the thematic ayah range covering `verse_key` (`ThemeDataService.ts` 1:1 parity).
    pub fn themes_for_verse(&self, verse_key: VerseKey) -> Result<Vec<FfiAyahTheme>, BayaanError> {
        verse_key.validate()?;
        let mut themes = self.surah_themes(verse_key.surah)?;
        themes.retain(|t| (t.ayah_from..=t.ayah_to).contains(&verse_key.ayah));
        Ok(themes)
    }

    /// Returns Word-by-Word (WBW) rows for `verse_key`.
    pub fn wbw_for_verse(
        &self,
        verse_key: VerseKey,
        language: Option<LanguageCode>,
    ) -> Result<Vec<WbwWord>, BayaanError> {
        self.ensure_wbw()?;
        let guard = read_lock(&self.wbw, "wbw")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "wbw-en.db".to_owned(),
        })?;
        let lang = language.unwrap_or(read_lock(&self.locales, "locales")?.active_language());
        if lang != LanguageCode::En
            && let Some(ref dir) = *read_lock(&self.wbw_overlay_dir, "wbw_overlay_dir")?
        {
            let _ = db.attach_language_dir(lang.as_bcp47(), dir);
        }
        db.words_for_verse_in_lang(verse_key, lang.as_bcp47())
    }

    /// Parses and atomically caches a downloaded Quran.com API v4 WBW chapter JSON payload.
    pub fn cache_wbw_chapter_json(
        &self,
        language: LanguageCode,
        surah: u16,
        json: String,
        fetched_at_ms: i64,
    ) -> Result<u32, BayaanError> {
        self.ensure_wbw()?;
        let guard = read_lock(&self.wbw, "wbw")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "wbw-en.db".to_owned(),
        })?;
        if let Some(ref dir) = *read_lock(&self.wbw_overlay_dir, "wbw_overlay_dir")? {
            db.attach_language_dir(language.as_bcp47(), dir)?;
        }
        let written =
            db.cache_quran_com_chapter_json(language.as_bcp47(), surah, &json, fetched_at_ms)?;
        Ok(written.min(u32::MAX as usize) as u32)
    }

    // ── Mushaf, Study & Search Read Helpers (Zero SQLite in Swift) ──────────

    pub fn mushaf_verse_words(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        verse_key: VerseKey,
    ) -> Result<Vec<bayaan_models::MushafWord>, BayaanError> {
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(engine) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        engine.verse_words(script, rewayah, verse_key)
    }

    pub fn mushaf_page_line_count(
        &self,
        script: MushafScript,
        page_number: u16,
    ) -> Result<u8, BayaanError> {
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(engine) = guard.as_ref() else {
            return Ok(if page_number <= 2 { 8 } else { 15 });
        };
        engine.page_line_count(script, page_number)
    }

    pub fn mushaf_first_verse_on_page(
        &self,
        script: MushafScript,
        page_number: u16,
    ) -> Result<Option<VerseKey>, BayaanError> {
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(engine) = guard.as_ref() else {
            return Ok(None);
        };
        engine.first_verse_on_page(script, page_number)
    }

    /// Returns how the 8 rewayat read the word at word-by-word `position` of `verse_key`, or
    /// `None` when they all read it alike.
    pub fn mushaf_word_readings(
        &self,
        verse_key: VerseKey,
        position: u16,
    ) -> Result<Option<FfiWordReadingSlot>, BayaanError> {
        Ok(self
            .mushaf_verse_readings(verse_key)?
            .into_iter()
            .find(|slot| slot.position == position))
    }

    pub fn search_all_roots(&self) -> Result<Vec<FfiQuranRoot>, BayaanError> {
        let _ = self.ensure_search();
        let guard = read_lock(&self.search, "search")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db.all_roots().into_iter().map(Into::into).collect())
    }

    pub fn search_root_lemmas(&self, root_id: u32) -> Result<Vec<FfiQuranRootLemma>, BayaanError> {
        let _ = self.ensure_search();
        let guard = read_lock(&self.search, "search")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db
            .lemmas_with_postings_for_root(root_id)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Executes an exact morphological root search against `quran-search-v1.db` lemma postings
    /// for `root_id`, optionally narrowed to a single `lemma_id` (`SearchDb::search_root_by_id`).
    #[uniffi::method(default(lemma_id = None))]
    pub fn search_root_by_id(
        &self,
        root_id: u32,
        lemma_id: Option<u32>,
    ) -> Result<FfiRootSearchHits, BayaanError> {
        self.ensure_search()?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        Ok(db.search_root_by_id(root_id, lemma_id)?.into())
    }

    /// Resolves a spaced or unspaced Arabic root string (e.g. `"ر ح م"`, `"رحم"`, or `"root:رحم"`)
    /// to its canonical root entry and decodes all morphological verse postings across its lemmas.
    pub fn search_root(&self, root_text: String) -> Result<Option<FfiRootSearchHits>, BayaanError> {
        self.ensure_search()?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        Ok(db.root_details(&root_text)?.map(Into::into))
    }

    /// Lists all thematic passage ranges in `surah` (`1..=114`) in reading order, or none when no
    /// theme data is staged.
    pub fn themes_for_surah(&self, surah: u16) -> Result<Vec<FfiAyahTheme>, BayaanError> {
        match self.surah_themes(surah) {
            Err(BayaanError::DatabaseNotOpen { .. }) => Ok(Vec::new()),
            themes => themes,
        }
    }

    /// Computes Layer 0 `theme_zebra` verse theme indices for `page`
    /// (`ThemeDataService.ts` 1:1 parity — even `theme_index` paints `Color(textColor).alpha(0.12)`).
    pub fn get_page_theme_zebra_entries(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
    ) -> Result<Vec<FfiPageThemeZebraEntry>, BayaanError> {
        self.ensure_mushaf()?;
        // Snapshot distinct verses & surahs on this page, then DROP `mushaf` lock BEFORE
        // acquiring `word_study` (strict acyclic lock hierarchy).
        let (ordered_verses, surahs) = {
            let guard = read_lock(&self.mushaf, "mushaf")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "mushaf".to_owned(),
            })?;
            let layout = engine.get_page(script, rewayah, page)?;
            let mut verses: Vec<VerseKey> = Vec::new();
            let mut seen_verses: HashSet<VerseKey> = HashSet::new();
            let mut surah_list: Vec<u16> = Vec::new();
            for line in &layout.lines {
                if line.line_type != bayaan_models::MushafLineType::Ayah {
                    continue;
                }
                for w in &line.words {
                    if seen_verses.insert(w.verse_key) {
                        verses.push(w.verse_key);
                    }
                    if !surah_list.contains(&w.verse_key.surah) {
                        surah_list.push(w.verse_key.surah);
                    }
                }
            }
            (verses, surah_list)
        };

        let mut themes_by_surah = ThemesBySurah::new();
        for s in surahs {
            themes_by_surah.insert(s, self.themes_for_surah(s)?);
        }

        let mut out = Vec::new();
        for vk in ordered_verses {
            let Some(surah_themes) = themes_by_surah.get(&vk.surah) else {
                continue;
            };
            if let Some((idx, theme)) = surah_themes
                .iter()
                .enumerate()
                .find(|(_, t)| vk.ayah >= t.ayah_from && vk.ayah <= t.ayah_to)
            {
                let theme_index = idx as u32;
                out.push(FfiPageThemeZebraEntry {
                    verse_key: vk,
                    theme_index,
                    is_even_theme: theme_index.is_multiple_of(2),
                    theme: theme.theme.clone(),
                    ayah_from: theme.ayah_from,
                    ayah_to: theme.ayah_to,
                });
            }
        }
        Ok(out)
    }

    /// Computes Hafs Tajweed spans for a single word at exact 1-based `word_position` within
    /// `verse_key` (using QPC Hafs Tajweed data when loaded, falling back to Rust's algorithmic
    /// Hafs Tajweed analyzer).
    pub fn get_word_tajweed_spans(
        &self,
        verse_key: VerseKey,
        word_position: u16,
        text: String,
        dark_mode: bool,
    ) -> Result<Vec<FfiTajweedSpan>, BayaanError> {
        if text.is_empty() {
            return Ok(Vec::new());
        }
        let cfg = TajweedConfig::for_theme(dark_mode);
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        if let Some(engine) = guard.as_ref()
            && word_position > 0
        {
            let dk_positions = bayaan_quran::qul_to_dk_positions(verse_key, word_position);
            return Ok(convert_tajweed_spans(
                engine
                    .tajweed()
                    .analyze_word_positions(verse_key, &dk_positions, &text, &cfg),
            ));
        }
        Ok(convert_tajweed_spans(analyze_text_tajweed(&text, &cfg)))
    }

    /// Computes Hafs Tajweed spans for a single verse text (using QPC Hafs Tajweed data when
    /// loaded, falling back to Rust's algorithmic Hafs Tajweed analyzer).
    pub fn get_verse_tajweed_spans(
        &self,
        verse_key: VerseKey,
        text: String,
        dark_mode: bool,
    ) -> Result<Vec<FfiTajweedSpan>, BayaanError> {
        if text.is_empty() {
            return Ok(Vec::new());
        }
        let cfg = TajweedConfig::for_theme(dark_mode);
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        if let Some(engine) = guard.as_ref() {
            return Ok(convert_tajweed_spans(
                engine.tajweed().analyze_verse_text(verse_key, &text, &cfg),
            ));
        }
        Ok(convert_tajweed_spans(analyze_text_tajweed(&text, &cfg)))
    }

    /// Resolves exact `"surah:ayah:position"` word keys containing Allah/Rabb divine names on
    /// `page` in pure Rust (drives QCF 1440 mono-overlay highlighting without Swift regexes).
    pub fn get_page_allah_name_word_keys(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
    ) -> Result<Vec<String>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        // For QCF layouts, inspect Digital Khatt Arabic word texts on the same 604p page
        // because QCF `words` carry PUA glyph codes rather than Unicode Arabic text.
        let text_script = match script {
            MushafScript::QcfV1 | MushafScript::QcfV2 => MushafScript::Madani1421,
            other => other,
        };
        let layout = engine.get_page(text_script, rewayah, page)?;
        let mut keys = Vec::new();
        for line in &layout.lines {
            if line.line_type != bayaan_models::MushafLineType::Ayah {
                continue;
            }
            for w in &line.words {
                if !w.is_ayah_end && word_contains_allah_name(&w.text) {
                    keys.push(format!(
                        "{}:{}:{}",
                        w.verse_key.surah, w.verse_key.ayah, w.position
                    ));
                }
            }
        }
        Ok(keys)
    }

    pub fn study_matching_ayahs(
        &self,
        verse_key: VerseKey,
        limit: u16,
    ) -> Result<Vec<bayaan_models::SimilarVerseMatch>, BayaanError> {
        let _ = self.ensure_word_study();
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.matching_ayahs_for_verse(verse_key, limit)
    }

    pub fn study_mutashabihat(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<SimilarVerseGroup>, BayaanError> {
        let _ = self.ensure_word_study();
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.mutashabihat_for_verse(verse_key)
    }

    // ── M2: Complete Study ('similar' vs 'phrases'), Word Study ('words' vs 'books'), WBW Audio ──

    /// Constructs the canonical 1-based word-only Hafs WBW audio URL
    /// (`https://audio.qurancdn.com/wbw/{surah:03}_{ayah:03}_{word_position:03}.mp3`),
    /// strictly skipping stop marks (`origin/develop` `services/wbw/wordAudio.ts:6-31`).
    pub fn word_audio_url(
        &self,
        surah: u16,
        ayah: u16,
        word_position: u16,
    ) -> Result<String, BayaanError> {
        bayaan_db::word_audio_url(surah, ayah, word_position)
    }

    /// Returns Similar Verses (`'similar'` tab from `matching-ayah.db`) scored >= `min_score`.
    pub fn study_similar_verses(
        &self,
        verse_key: VerseKey,
        min_score: u16,
    ) -> Result<Vec<SimilarVerseMatch>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.matching_ayahs_for_verse(verse_key, min_score)
    }

    /// Returns Shared Phrases (`'phrases'` tab from `mutashabihat.db`) with exact occurrence counts.
    pub fn study_shared_phrases(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<FfiSharedPhraseGroup>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db
            .shared_phrases_for_verse(verse_key)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns `true` if `verse_key` has at least one Similar Verse (`'similar'` tab badge).
    pub fn study_has_similar_verses(&self, verse_key: VerseKey) -> Result<bool, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(false);
        };
        db.has_similar_verses(verse_key)
    }

    /// Returns `true` if `verse_key` has at least one Shared Phrase (`'phrases'` tab badge).
    pub fn study_has_shared_phrases(&self, verse_key: VerseKey) -> Result<bool, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(false);
        };
        db.has_shared_phrases(verse_key)
    }

    /// Lists all classical I'rab commentary books in `irab-v2.db`.
    pub fn irab_books(&self) -> Result<Vec<FfiIrabBookInfo>, BayaanError> {
        self.ensure_irab()?;
        let guard = read_lock(&self.irab, "irab")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db.books().into_iter().map(Into::into).collect())
    }

    /// Returns classical I'rab commentary passages grouped & deduplicated by book across `verse_keys`
    /// (Word Study `'books'` tab).
    pub fn irab_book_passages_for_verses(
        &self,
        verse_keys: Vec<VerseKey>,
    ) -> Result<Vec<FfiIrabBookPassages>, BayaanError> {
        self.ensure_irab()?;
        let guard = read_lock(&self.irab, "irab")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db
            .book_passages_for_verses(&verse_keys)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Lists all Gharib al-Quran dictionary sources in `gharib-v1.db`.
    pub fn gharib_sources(&self) -> Result<Vec<WordStudySource>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.gharib_sources()
    }

    /// Lists all Rasm orthographic note sources in `rasm-v1.db`.
    pub fn rasm_sources(&self) -> Result<Vec<WordStudySource>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.rasm_sources()
    }

    /// Returns all cross-rewayah reading differences across `verse_key` from `dk_readings.db`.
    ///
    /// `position` is the word-by-word position, as in the rest of Word Study. The database counts
    /// Digital Khatt slots, which run one ahead after `بَعْدَ مَا` in 2:181, 8:6 and 13:37.
    pub fn mushaf_verse_readings(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<FfiWordReadingSlot>, BayaanError> {
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(engine) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        let mut slots: Vec<FfiWordReadingSlot> = engine
            .read_verse_readings(verse_key)?
            .into_iter()
            .map(|mut slot| {
                slot.position = dk_to_qul_position(verse_key, slot.position);
                slot.into()
            })
            .collect();
        // `بَعْدَ مَا` is one word over two slots; a reading that spans both is stored on each.
        slots.dedup_by_key(|slot| slot.position);
        Ok(slots)
    }

    /// Returns space-joined Latin transliteration for `verse_key` from `wbw-en.db`.
    pub fn get_verse_transliteration(&self, verse_key: VerseKey) -> Result<String, BayaanError> {
        self.ensure_wbw()?;
        let guard = read_lock(&self.wbw, "wbw")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "wbw-en.db".to_owned(),
        })?;
        db.verse_transliteration(verse_key)
    }

    /// Returns the complete Word Study `'words'` tab payload for `verse_key` (WBW words with
    /// 1-based word-only audio URLs, per-word I'rab, Gharib glosses, Rasm notes, cross-rewayah
    /// readings, and verse transliteration). Acquires each subsystem lock sequentially (never nested).
    pub fn get_word_study_words_tab(
        &self,
        verse_key: VerseKey,
        language: Option<LanguageCode>,
    ) -> Result<FfiWordStudyWordsTab, BayaanError> {
        verse_key.validate()?;
        let wbw_words = self.wbw_for_verse(verse_key, language).unwrap_or_default();
        let transliteration = wbw_words
            .iter()
            .filter_map(|w| w.transliteration.as_deref())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .collect::<Vec<_>>()
            .join(" ");
        let irab_words = self.irab_for_verse(verse_key).unwrap_or_default();
        let gharib_entries = self.gharib_for_verse(verse_key).unwrap_or_default();
        let rasm_notes = self.rasm_for_verse(verse_key).unwrap_or_default();
        let rewayah_readings = self.mushaf_verse_readings(verse_key).unwrap_or_default();

        Ok(FfiWordStudyWordsTab {
            verse_key,
            wbw_words,
            irab_words,
            gharib_entries,
            rasm_notes,
            rewayah_readings,
            transliteration,
        })
    }

    /// Returns the complete Word Study `'books'` tab payload (classical I'rab books & passages)
    /// across one or more selected `verse_keys`.
    pub fn get_word_study_books_tab(
        &self,
        verse_keys: Vec<VerseKey>,
    ) -> Result<FfiWordStudyBooksTab, BayaanError> {
        for vk in &verse_keys {
            vk.validate()?;
        }
        let books = self.irab_book_passages_for_verses(verse_keys.clone())?;
        Ok(FfiWordStudyBooksTab { verse_keys, books })
    }
}

impl BayaanEngine {
    /// Theme passages of `surah` in reading order.
    ///
    /// They come from `quran-themes.json`, as in React Native. `ayah-themes.db` lacks passages for
    /// 36 verses (2:134, 40:61, 54:45-55 and 55:56-78) and has no Arabic titles, so it only stands
    /// in when the JSON is not staged.
    fn surah_themes(&self, surah: u16) -> Result<Vec<FfiAyahTheme>, BayaanError> {
        VerseKey::max_ayah_for_surah(surah)?;
        if let Some(themes) = self.catalog_themes(surah)? {
            return Ok(themes);
        }
        let _ = self.ensure_word_study();
        let guard = read_lock(&self.word_study, "word_study")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "ayah-themes.db".to_owned(),
        })?;
        Ok(db
            .themes_for_surah(surah)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Passages of `surah` from `quran-themes.json`, or `None` when it is not staged.
    fn catalog_themes(&self, surah: u16) -> Result<Option<Vec<FfiAyahTheme>>, BayaanError> {
        let Some(root) = read_lock(&self.assets_root, "assets_root")?.clone() else {
            return Ok(None);
        };
        // The apps bundle JSON catalogs in `data/`, `assets-linked/` holds them in `catalogs/`.
        let staged = ["data", "catalogs"].iter().find_map(|dir| {
            let path = root.join(dir).join("quran-themes.json");
            let modified = fs::metadata(&path).ok()?.modified().ok()?;
            Some((path, modified))
        });
        let Some((path, modified)) = staged else {
            return Ok(None);
        };
        let mut cached = lock_state(&THEMES, "themes")?;
        if !cached
            .as_ref()
            .is_some_and(|(p, m, _)| *p == path && *m == modified)
        {
            *cached = read_theme_catalog(&path).map(|themes| (path, modified, themes));
        }
        Ok(cached
            .as_ref()
            .map(|(_, _, themes)| themes.get(&surah).cloned().unwrap_or_default()))
    }
}

/// `quran-themes.json`.
#[derive(Deserialize)]
struct ThemesFile {
    themes: Vec<ThemePassage>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ThemePassage {
    theme: String,
    surah: u16,
    ayah_from: u16,
    ayah_to: u16,
    verse_key_from: String,
    total_ayahs: u16,
    #[serde(default)]
    keywords: Vec<String>,
}

/// `quran-themes.ar.json`: Arabic titles by the first verse of each passage.
#[derive(Deserialize)]
struct ArabicThemesFile {
    themes: HashMap<String, String>,
}

/// Reads `quran-themes.json` at `path` with the Arabic titles beside it.
fn read_theme_catalog(path: &Path) -> Option<ThemesBySurah> {
    let file: ThemesFile = read_json(path)?;
    let mut titles_ar = read_json::<ArabicThemesFile>(&path.with_file_name("quran-themes.ar.json"))
        .map(|file| file.themes)
        .unwrap_or_default();
    let mut by_surah = ThemesBySurah::new();
    for passage in file.themes {
        let theme_ar = titles_ar
            .remove(&passage.verse_key_from)
            .filter(|title| !title.is_empty());
        by_surah
            .entry(passage.surah)
            .or_default()
            .push(FfiAyahTheme {
                theme: passage.theme,
                surah_number: passage.surah,
                ayah_from: passage.ayah_from,
                ayah_to: passage.ayah_to,
                keywords: passage.keywords,
                total_ayahs: passage.total_ayahs,
                theme_ar,
            });
    }
    Some(by_surah)
}

fn read_json<T: DeserializeOwned>(path: &Path) -> Option<T> {
    serde_json::from_slice(&fs::read(path).ok()?).ok()
}

pub(crate) fn read_verse_words_with_script_fallback(
    engine: &MushafEngine,
    rewayah: RewayahId,
    verse_key: VerseKey,
) -> Result<Vec<bayaan_models::MushafWord>, BayaanError> {
    let primary = default_script_for_rewayah(rewayah);
    match engine.verse_words(primary, rewayah, verse_key) {
        Ok(words) => Ok(words),
        Err(BayaanError::DatabaseNotOpen { .. }) => {
            for alt in [
                MushafScript::Madani1421,
                MushafScript::Madani1405,
                MushafScript::Madani1441,
            ] {
                if alt == primary {
                    continue;
                }
                if let Ok(words) = engine.verse_words(alt, rewayah, verse_key) {
                    return Ok(words);
                }
            }
            Err(BayaanError::DatabaseNotOpen {
                name: rewayah.words_db_filename().to_owned(),
            })
        }
        Err(other) => Err(other),
    }
}
