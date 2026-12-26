//! Islamic terminology glossary and sacred-term localization QA checker.
//!
//! Guards critical Quranic and Islamic terminology invariants from Bayaan's
//! canonical glossary (`bayaan-glossary.json`), including:
//! - **CRITICAL**: Banning `"Ayah"` / `"Ayahs"` in Indonesian (`id`) and Malay
//!   (`ms`), where `"Ayah"` means `"Father"` (must always be `"Ayat"`).
//! - Preventing secular mistranslations of `Surah` (`bab`, `chapitre`, `bölüm`),
//!   `Hizb` (`party`, `partai`, `parti`, `پارٹی`, `দল`), and `Mushaf` (`buku`,
//!   `livre`, `kitap`).
//! - Enforcing local Islamic orthography for `Tajwid`/`Tecvid`, `Tafsir`/`Tefsir`,
//!   `Zikir` (Malay vs Indonesian `Dzikir`), `কিরাআত` (Bengali), and preserving
//!   the `"Bayaan"` brand name.
//! - Checking interpolation placeholder parity (`{{var}}`) across translations.

use std::collections::{BTreeMap, BTreeSet};

use bayaan_models::LanguageCode;
use serde::{Deserialize, Serialize};

/// Severity of a glossary QA violation.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum Severity {
    /// Release-blocking terminology error (e.g. `"Ayah"` in Indonesian/Malay).
    Error,
    /// Non-blocking editorial warning (e.g. preferred regional orthography).
    Warning,
}

/// Translation policy for a canonical Islamic or domain term.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TermPolicy {
    /// Keep the established Arabic loanword unchanged (`Hizb`, `Mushaf`, `Hafs`).
    PreserveArabic,
    /// Use the established local Islamic orthography (`Ayat`, `Ayet`, `Sourate`, `Tajwid`).
    LocalizeIslamic,
    /// Depends on UI context (`Hifz`, `Tilawah`).
    ContextDependent,
    /// Keep the product brand name verbatim (`Bayaan`).
    PreserveBrand,
}

/// Canonical sacred, Quranic, or domain term in Bayaan's glossary.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SacredTerm {
    pub id: &'static str,
    pub en: &'static str,
    pub ar: &'static str,
    pub policy: TermPolicy,
    pub notes: &'static str,
}

/// Rule flagging forbidden or mistranslated terms in a target language.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ForbiddenRule {
    pub term_id: &'static str,
    /// Target language (`None` applies to every non-English target language).
    pub language: Option<LanguageCode>,
    /// Whole-word forbidden terms (matched case-insensitively).
    pub forbidden_words: &'static [&'static str],
    /// English source words that activate this rule; empty means **always active**.
    pub source_triggers: &'static [&'static str],
    pub severity: Severity,
    pub reason: &'static str,
}

/// A detected terminology violation for a specific translation key.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GlossaryViolation {
    pub key: String,
    pub language: LanguageCode,
    pub term_id: &'static str,
    pub matched_word: String,
    pub severity: Severity,
    pub reason: &'static str,
}

/// Core sacred and Quranic terminology entries verified across Bayaan locales.
pub const SACRED_TERMS: &[SacredTerm] = &[
    SacredTerm {
        id: "allah",
        en: "Allah",
        ar: "الله",
        policy: TermPolicy::PreserveArabic,
        notes: "Sacred name of God; always preserve reverently.",
    },
    SacredTerm {
        id: "quran",
        en: "Quran",
        ar: "القرآن",
        policy: TermPolicy::LocalizeIslamic,
        notes: "The Holy Quran; use established local Islamic orthography.",
    },
    SacredTerm {
        id: "surah",
        en: "Surah",
        ar: "سورة",
        policy: TermPolicy::LocalizeIslamic,
        notes: "One of the 114 chapters; never translate as generic 'chapter' ('bab', 'chapitre', 'bölüm').",
    },
    SacredTerm {
        id: "ayah",
        en: "Ayah",
        ar: "آية",
        policy: TermPolicy::LocalizeIslamic,
        notes: "CRITICAL: NEVER use 'Ayah' in Indonesian/Malay (means Father); always use 'Ayat'.",
    },
    SacredTerm {
        id: "juz",
        en: "Juz",
        ar: "جزء",
        policy: TermPolicy::LocalizeIslamic,
        notes: "One of the 30 divisions of the Quran (Juz/Para/Cüz/Juzuk).",
    },
    SacredTerm {
        id: "hizb",
        en: "Hizb",
        ar: "حزب",
        policy: TermPolicy::PreserveArabic,
        notes: "One of the 60 divisions of the Quran; never translate as political 'party'.",
    },
    SacredTerm {
        id: "mushaf",
        en: "Mushaf",
        ar: "المصحف",
        policy: TermPolicy::PreserveArabic,
        notes: "The written codex of the Quran; never reduce to generic 'book' ('buku').",
    },
    SacredTerm {
        id: "basmala",
        en: "Basmala",
        ar: "البسملة",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Opening formula 'Bismillah ar-Rahman ar-Rahim'.",
    },
    SacredTerm {
        id: "sajdah",
        en: "Sajdah",
        ar: "سجدة",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Verse/place of prostration in recitation.",
    },
    SacredTerm {
        id: "tajweed",
        en: "Tajweed",
        ar: "تجويد",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Rules of Quranic recitation ('Tajwid' in id/ms, 'Tecvid' in tr).",
    },
    SacredTerm {
        id: "tafsir",
        en: "Tafsir",
        ar: "التفسير",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Quranic exegesis ('Tafsir' in id/ms, 'Tefsir' in tr).",
    },
    SacredTerm {
        id: "rewayah",
        en: "Rewayah",
        ar: "رواية",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Canonical recitation transmission ('Riwayat' in id/ms, 'Rivayet' in tr).",
    },
    SacredTerm {
        id: "qiraat",
        en: "Qira'at",
        ar: "قراءات",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Canonical Quranic readings ('কিরাআত' in bn, not colloquial 'কিরাত').",
    },
    SacredTerm {
        id: "hafs",
        en: "Hafs",
        ar: "حفص",
        policy: TermPolicy::PreserveArabic,
        notes: "Transmission of Hafs 'an 'Asim.",
    },
    SacredTerm {
        id: "warsh",
        en: "Warsh",
        ar: "ورش",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Transmission of Warsh 'an Nafi'.",
    },
    SacredTerm {
        id: "adhkar",
        en: "Adhkar",
        ar: "الأذكار",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Remembrances of Allah ('Zikir' in standard Malay, not Indonesian 'Dzikir').",
    },
    SacredTerm {
        id: "dua",
        en: "Dua",
        ar: "دعاء",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Supplication.",
    },
    SacredTerm {
        id: "salah",
        en: "Salah",
        ar: "صلاة",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Ritual prayer.",
    },
    SacredTerm {
        id: "irab",
        en: "I'rab",
        ar: "الإعراب",
        policy: TermPolicy::LocalizeIslamic,
        notes: "Quranic grammatical/syntactic analysis.",
    },
    SacredTerm {
        id: "rasm",
        en: "Rasm",
        ar: "الرسم",
        policy: TermPolicy::PreserveArabic,
        notes: "Uthmani Mushaf orthography.",
    },
    SacredTerm {
        id: "bayaan",
        en: "Bayaan",
        ar: "بيان",
        policy: TermPolicy::PreserveBrand,
        notes: "Application brand name; never translate literally.",
    },
];

/// Complete table of forbidden-term localization guardrails.
pub const FORBIDDEN_RULES: &[ForbiddenRule] = &[
    // CRITICAL TRAP: "Ayah" means "Father" in Indonesian & Malay! Always banned.
    ForbiddenRule {
        term_id: "ayah",
        language: Some(LanguageCode::Id),
        forbidden_words: &["ayah", "ayahs"],
        source_triggers: &[],
        severity: Severity::Error,
        reason: "CRITICAL TRAP: 'Ayah' means 'Father' in Bahasa Indonesia; always use 'Ayat'.",
    },
    ForbiddenRule {
        term_id: "ayah",
        language: Some(LanguageCode::Ms),
        forbidden_words: &["ayah", "ayahs"],
        source_triggers: &[],
        severity: Severity::Error,
        reason: "CRITICAL TRAP: 'Ayah' means 'Father' in Bahasa Melayu; always use 'Ayat'.",
    },
    // Surah: never generic "chapter"
    ForbiddenRule {
        term_id: "surah",
        language: Some(LanguageCode::Id),
        forbidden_words: &["bab"],
        source_triggers: &["surah", "surahs"],
        severity: Severity::Error,
        reason: "Use 'Surah' in Indonesian; never translate as generic 'bab' (chapter).",
    },
    ForbiddenRule {
        term_id: "surah",
        language: Some(LanguageCode::Ms),
        forbidden_words: &["bab"],
        source_triggers: &["surah", "surahs"],
        severity: Severity::Error,
        reason: "Use 'Surah' in Malay; never translate as generic 'bab' (chapter).",
    },
    ForbiddenRule {
        term_id: "surah",
        language: Some(LanguageCode::Fr),
        forbidden_words: &["chapitre", "chapitres"],
        source_triggers: &["surah", "surahs"],
        severity: Severity::Error,
        reason: "Use 'Sourate' in French; never translate Surah as generic 'chapitre'.",
    },
    ForbiddenRule {
        term_id: "surah",
        language: Some(LanguageCode::Tr),
        forbidden_words: &["bölüm", "bölümler"],
        source_triggers: &["surah", "surahs"],
        severity: Severity::Error,
        reason: "Use 'Sure' in Turkish; never translate Surah as generic 'bölüm'.",
    },
    // Hizb: never political "party"
    ForbiddenRule {
        term_id: "hizb",
        language: None,
        forbidden_words: &["party"],
        source_triggers: &["hizb"],
        severity: Severity::Error,
        reason: "Never translate 'Hizb' (Quranic 1/60th division) as 'party'.",
    },
    ForbiddenRule {
        term_id: "hizb",
        language: Some(LanguageCode::Id),
        forbidden_words: &["partai", "kelompok", "golongan"],
        source_triggers: &["hizb"],
        severity: Severity::Error,
        reason: "Preserve 'Hizb' in Indonesian; never translate as 'partai' or 'kelompok'.",
    },
    ForbiddenRule {
        term_id: "hizb",
        language: Some(LanguageCode::Ms),
        forbidden_words: &["parti", "kumpulan", "puak"],
        source_triggers: &["hizb"],
        severity: Severity::Error,
        reason: "Preserve 'Hizb' in Malay; never translate as 'parti' or 'kumpulan'.",
    },
    ForbiddenRule {
        term_id: "hizb",
        language: Some(LanguageCode::Tr),
        forbidden_words: &["parti", "grup"],
        source_triggers: &["hizb"],
        severity: Severity::Error,
        reason: "Preserve 'Hizb'/'Hizib' in Turkish; never translate as 'parti' or 'grup'.",
    },
    ForbiddenRule {
        term_id: "hizb",
        language: Some(LanguageCode::Fr),
        forbidden_words: &["parti", "faction", "groupe"],
        source_triggers: &["hizb"],
        severity: Severity::Error,
        reason: "Preserve 'Hizb' in French; never translate as 'parti' or 'groupe'.",
    },
    ForbiddenRule {
        term_id: "hizb",
        language: Some(LanguageCode::Ur),
        forbidden_words: &["پارٹی", "جماعت"],
        source_triggers: &["hizb"],
        severity: Severity::Error,
        reason: "Preserve 'حزب' in Urdu; never translate as 'پارٹی' or 'جماعت'.",
    },
    ForbiddenRule {
        term_id: "hizb",
        language: Some(LanguageCode::Bn),
        forbidden_words: &["দল", "পার্টি"],
        source_triggers: &["hizb"],
        severity: Severity::Error,
        reason: "Preserve 'হিযব' in Bengali; never translate as 'দল' (political party).",
    },
    // Mushaf: never generic "book"
    ForbiddenRule {
        term_id: "mushaf",
        language: Some(LanguageCode::Id),
        forbidden_words: &["buku"],
        source_triggers: &["mushaf"],
        severity: Severity::Error,
        reason: "Preserve 'Mushaf' in Indonesian; never translate as generic 'buku' (book).",
    },
    ForbiddenRule {
        term_id: "mushaf",
        language: Some(LanguageCode::Ms),
        forbidden_words: &["buku"],
        source_triggers: &["mushaf"],
        severity: Severity::Error,
        reason: "Preserve 'Mushaf' in Malay; never translate as generic 'buku' (book).",
    },
    ForbiddenRule {
        term_id: "mushaf",
        language: Some(LanguageCode::Fr),
        forbidden_words: &["livre"],
        source_triggers: &["mushaf"],
        severity: Severity::Warning,
        reason: "Preserve 'Mushaf' when referring to the Quran codex; avoid generic 'livre'.",
    },
    ForbiddenRule {
        term_id: "mushaf",
        language: Some(LanguageCode::Tr),
        forbidden_words: &["kitap"],
        source_triggers: &["mushaf"],
        severity: Severity::Warning,
        reason: "Preserve 'Mushaf' when referring to the Quran codex; avoid generic 'kitap'.",
    },
    // Tajweed local Islamic orthography
    ForbiddenRule {
        term_id: "tajweed",
        language: Some(LanguageCode::Id),
        forbidden_words: &["tajweed"],
        source_triggers: &["tajweed"],
        severity: Severity::Error,
        reason: "Use Indonesian Islamic orthography 'Tajwid', not English 'Tajweed'.",
    },
    ForbiddenRule {
        term_id: "tajweed",
        language: Some(LanguageCode::Ms),
        forbidden_words: &["tajweed"],
        source_triggers: &["tajweed"],
        severity: Severity::Error,
        reason: "Use Malay Islamic orthography 'Tajwid', not English 'Tajweed'.",
    },
    ForbiddenRule {
        term_id: "tajweed",
        language: Some(LanguageCode::Tr),
        forbidden_words: &["tajweed", "tajwid"],
        source_triggers: &["tajweed"],
        severity: Severity::Error,
        reason: "Use Turkish Islamic orthography 'Tecvid'.",
    },
    // Tafsir local Islamic orthography
    ForbiddenRule {
        term_id: "tafsir",
        language: Some(LanguageCode::Id),
        forbidden_words: &["tafseer", "tafaseer"],
        source_triggers: &["tafseer", "tafsir", "tafaseer"],
        severity: Severity::Error,
        reason: "Use Indonesian orthography 'Tafsir', not English 'Tafseer'.",
    },
    ForbiddenRule {
        term_id: "tafsir",
        language: Some(LanguageCode::Ms),
        forbidden_words: &["tafseer", "tafaseer"],
        source_triggers: &["tafseer", "tafsir", "tafaseer"],
        severity: Severity::Error,
        reason: "Use Malay orthography 'Tafsir', not English 'Tafseer'.",
    },
    ForbiddenRule {
        term_id: "tafsir",
        language: Some(LanguageCode::Tr),
        forbidden_words: &["tafseer", "tafaseer", "tafsir"],
        source_triggers: &["tafseer", "tafsir", "tafaseer"],
        severity: Severity::Error,
        reason: "Use Turkish orthography 'Tefsir'.",
    },
    // Rewayah orthography
    ForbiddenRule {
        term_id: "rewayah",
        language: Some(LanguageCode::Id),
        forbidden_words: &["rewayah", "rewayat"],
        source_triggers: &["rewayah", "rewayat"],
        severity: Severity::Warning,
        reason: "Prefer Indonesian Islamic orthography 'Riwayat' over 'Rewayah'.",
    },
    ForbiddenRule {
        term_id: "rewayah",
        language: Some(LanguageCode::Ms),
        forbidden_words: &["rewayah", "rewayat"],
        source_triggers: &["rewayah", "rewayat"],
        severity: Severity::Warning,
        reason: "Prefer Malay Islamic orthography 'Riwayat' over 'Rewayah'.",
    },
    ForbiddenRule {
        term_id: "rewayah",
        language: Some(LanguageCode::Tr),
        forbidden_words: &["rewayah", "rewayat"],
        source_triggers: &["rewayah", "rewayat"],
        severity: Severity::Warning,
        reason: "Prefer Turkish orthography 'Rivayet' over 'Rewayah'.",
    },
    // Adhkar in Malay vs Indonesian
    ForbiddenRule {
        term_id: "adhkar",
        language: Some(LanguageCode::Ms),
        forbidden_words: &["dzikir"],
        source_triggers: &["adhkar", "dhikr"],
        severity: Severity::Warning,
        reason: "Standard Malay (DBP/JAKIM) spelling is 'Zikir', not Indonesian 'Dzikir'.",
    },
    // Bengali scholarly Qira'at
    ForbiddenRule {
        term_id: "qiraat",
        language: Some(LanguageCode::Bn),
        forbidden_words: &["কিরাত"],
        source_triggers: &["qiraat", "qira", "readings"],
        severity: Severity::Warning,
        reason: "In Bengali, use scholarly 'কিরাআত' for canonical Qira'at instead of colloquial 'কিরাত'.",
    },
    // Product brand name Bayaan must never be literally translated
    ForbiddenRule {
        term_id: "bayaan",
        language: Some(LanguageCode::Id),
        forbidden_words: &["penjelasan", "pernyataan"],
        source_triggers: &["bayaan"],
        severity: Severity::Warning,
        reason: "Preserve the app brand name 'Bayaan'; never translate it literally.",
    },
    ForbiddenRule {
        term_id: "bayaan",
        language: Some(LanguageCode::Fr),
        forbidden_words: &["déclaration", "explication"],
        source_triggers: &["bayaan"],
        severity: Severity::Warning,
        reason: "Preserve the app brand name 'Bayaan'; never translate it literally.",
    },
];

/// Returns all canonical [`SacredTerm`] entries.
pub const fn all_sacred_terms() -> &'static [SacredTerm] {
    SACRED_TERMS
}

/// Looks up a [`SacredTerm`] by canonical ID (e.g. `"ayah"`, `"hizb"`, `"bayaan"`).
pub fn sacred_term(id: &str) -> Option<&'static SacredTerm> {
    SACRED_TERMS.iter().find(|term| term.id == id)
}

/// Checks a single translated string against all applicable forbidden-term rules
/// for `lang`.
pub fn check_translation(
    lang: LanguageCode,
    key: &str,
    source_en: &str,
    translated: &str,
) -> Vec<GlossaryViolation> {
    let mut violations = Vec::new();
    let source_words = tokenize_words(source_en);
    let translated_words = tokenize_words(translated);

    for rule in FORBIDDEN_RULES {
        if let Some(target_lang) = rule.language
            && target_lang != lang
        {
            continue;
        }
        if rule.language.is_none() && lang == LanguageCode::En {
            continue;
        }

        let triggered = rule.source_triggers.is_empty()
            || rule
                .source_triggers
                .iter()
                .any(|trigger| source_words.contains(&trigger.to_lowercase()));
        if !triggered {
            continue;
        }

        for &forbidden in rule.forbidden_words {
            let needle = forbidden.to_lowercase();
            if translated_words.contains(&needle) {
                violations.push(GlossaryViolation {
                    key: key.to_owned(),
                    language: lang,
                    term_id: rule.term_id,
                    matched_word: forbidden.to_owned(),
                    severity: rule.severity,
                    reason: rule.reason,
                });
            }
        }
    }

    violations
}

/// Checks an entire flattened key-value locale map against its English source map.
pub fn check_locale_map(
    lang: LanguageCode,
    source_en: &BTreeMap<String, String>,
    translated: &BTreeMap<String, String>,
) -> Vec<GlossaryViolation> {
    let mut violations = Vec::new();
    for (key, trans_val) in translated {
        let src_val = source_en.get(key).map(String::as_str).unwrap_or("");
        violations.extend(check_translation(lang, key, src_val, trans_val));
    }
    violations
}

/// Returns `true` if any violation in `violations` has [`Severity::Error`].
pub fn has_errors(violations: &[GlossaryViolation]) -> bool {
    violations.iter().any(|v| v.severity == Severity::Error)
}

/// Extracts sorted unique interpolation variable names (`{{var}}`) from `text`.
pub fn extract_placeholders(text: &str) -> Vec<String> {
    let mut names = BTreeSet::new();
    let mut rest = text;

    while let Some(start) = rest.find("{{") {
        let after = &rest[start + 2..];
        let Some(end) = after.find("}}") else {
            break;
        };
        let inner = &after[..end];
        let name = inner.split(',').next().unwrap_or(inner).trim();
        if !name.is_empty() {
            names.insert(name.to_owned());
        }
        rest = &after[end + 2..];
    }

    names.into_iter().collect()
}

/// Verifies that `translated` preserves the exact same `{{var}}` placeholders
/// as `source_en` (optionally ignoring `{{count}}` for plural forms like Arabic
/// `_zero`/`_one`/`_two` that spell out numbers in words).
pub fn check_placeholder_parity(source_en: &str, translated: &str, is_plural: bool) -> bool {
    let filter_vars = |text: &str| -> Vec<String> {
        extract_placeholders(text)
            .into_iter()
            .filter(|name| !(is_plural && name == "count"))
            .collect()
    };
    filter_vars(source_en) == filter_vars(translated)
}

/// Splits `text` into lowercase whole-word tokens preserving Indic/Arabic
/// combining marks inside words while splitting on whitespace and punctuation.
fn tokenize_words(text: &str) -> BTreeSet<String> {
    let mut words = BTreeSet::new();
    let mut current = String::new();

    for ch in text.chars() {
        if is_word_char(ch) {
            for lower in ch.to_lowercase() {
                current.push(lower);
            }
        } else if !current.is_empty() {
            words.insert(std::mem::take(&mut current));
        }
    }
    if !current.is_empty() {
        words.insert(current);
    }

    words
}

#[inline]
fn is_word_char(ch: char) -> bool {
    ch.is_alphanumeric()
        || matches!(
            ch,
            '\u{064B}'..='\u{065F}'
            | '\u{0670}'
            | '\u{0900}'..='\u{0903}'
            | '\u{093A}'..='\u{094F}'
            | '\u{0981}'..='\u{0983}'
            | '\u{09BC}'
            | '\u{09BE}'..='\u{09CD}'
        )
}
