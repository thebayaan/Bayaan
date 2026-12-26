//! Lazy on-demand locale JSON bundle loader with English fallback and
//! `{{var}}` interpolation.
//!
//! Memory invariant: [`LocaleStore`] loads **at most two languages** into memory
//! at any time — English (`en`, the fallback source language) and the single
//! active [`LanguageCode`]. Switching languages immediately evicts the previous
//! active language's bundles.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{PoisonError, RwLock};

use bayaan_models::{BayaanError, BayaanResult, LanguageCode};
use serde_json::Value;

use crate::bundled::bundled_locale_json;
use crate::format::{format_number, localize_digits};
use crate::plurals::{PluralCategory, plural_category};
use crate::registry::is_rtl_language;

/// Canonical source/fallback language.
pub const SOURCE_LANGUAGE: LanguageCode = LanguageCode::En;

/// Default namespace used when a key omits the `"ns:"` prefix.
pub const DEFAULT_NAMESPACE: &str = "common";

/// All 9 Bayaan UI locale namespaces.
pub const NAMESPACES: [&str; 9] = [
    "collection",
    "common",
    "content",
    "hifz",
    "home",
    "player",
    "reader",
    "settings",
    "sheets",
];

type FlatMap = HashMap<String, String>;

#[derive(Debug)]
struct StoreInner {
    locales_dir: Option<PathBuf>,
    use_bundled_fallback: bool,
    active_language: LanguageCode,
    /// Lazily loaded `en` namespaces (`None` caches a confirmed missing file).
    source_bundles: HashMap<String, Option<FlatMap>>,
    /// Lazily loaded namespaces for `active_language` when `active_language != En`.
    active_bundles: HashMap<String, Option<FlatMap>>,
}

/// Thread-safe, lazy on-demand locale store backed by a locales directory or
/// in-memory JSON bundles.
#[derive(Debug)]
pub struct LocaleStore {
    inner: RwLock<StoreInner>,
}

impl LocaleStore {
    /// Creates a lazy filesystem-backed [`LocaleStore`] rooted at `locales_dir`
    /// (expecting `<locales_dir>/<lang>/<ns>.json`, e.g. `assets-linked/locales/i18n-locales`).
    ///
    /// No JSON files are read until a namespace is first queried or explicitly
    /// preloaded via [`Self::preload_namespace`].
    pub fn from_directory(
        locales_dir: impl Into<PathBuf>,
        active_language: LanguageCode,
    ) -> BayaanResult<Self> {
        let dir = locales_dir.into();
        if !dir.is_dir() {
            return Err(BayaanError::IoError {
                message: format!("locales directory does not exist: {}", dir.display()),
            });
        }
        Ok(Self {
            inner: RwLock::new(StoreInner {
                locales_dir: Some(dir),
                use_bundled_fallback: true,
                active_language,
                source_bundles: HashMap::new(),
                active_bundles: HashMap::new(),
            }),
        })
    }

    /// Creates a zero-I/O lazy [`LocaleStore`] backed by the embedded authoritative
    /// `en` and `ar` core locale bundles from `origin/develop`.
    ///
    /// No JSON is parsed until a namespace is first queried or preloaded; switching
    /// languages preserves the strict two-language memory bound.
    pub fn bundled_en_ar(active_language: LanguageCode) -> Self {
        Self {
            inner: RwLock::new(StoreInner {
                locales_dir: None,
                use_bundled_fallback: true,
                active_language,
                source_bundles: HashMap::new(),
                active_bundles: HashMap::new(),
            }),
        }
    }

    /// Creates an empty in-memory [`LocaleStore`] populated via
    /// [`Self::load_namespace_json`].
    pub fn in_memory(active_language: LanguageCode) -> Self {
        Self {
            inner: RwLock::new(StoreInner {
                locales_dir: None,
                use_bundled_fallback: false,
                active_language,
                source_bundles: HashMap::new(),
                active_bundles: HashMap::new(),
            }),
        }
    }

    /// Returns the currently active UI language.
    pub fn active_language(&self) -> LanguageCode {
        let guard = self.inner.read().unwrap_or_else(PoisonError::into_inner);
        guard.active_language
    }

    /// Returns `true` when the active UI language uses right-to-left layout.
    pub fn is_rtl(&self) -> bool {
        is_rtl_language(self.active_language())
    }

    /// Switches the active UI language, immediately evicting any previously
    /// loaded non-English language bundles from memory.
    pub fn set_active_language(&self, lang: LanguageCode) {
        let mut guard = self.inner.write().unwrap_or_else(PoisonError::into_inner);
        if guard.active_language != lang {
            guard.active_language = lang;
            guard.active_bundles.clear();
        }
    }

    /// Parses and inserts a single JSON namespace bundle in memory.
    ///
    /// Enforces the two-language memory bound: `lang` must be either
    /// [`SOURCE_LANGUAGE`] (`en`) or the current [`Self::active_language`].
    pub fn load_namespace_json(
        &self,
        lang: LanguageCode,
        namespace: &str,
        json_str: &str,
    ) -> BayaanResult<()> {
        let flat = parse_and_flatten_json(json_str)?;
        let mut guard = self.inner.write().unwrap_or_else(PoisonError::into_inner);
        if lang == SOURCE_LANGUAGE {
            guard
                .source_bundles
                .insert(namespace.to_owned(), Some(flat));
            return Ok(());
        }
        if lang == guard.active_language {
            guard
                .active_bundles
                .insert(namespace.to_owned(), Some(flat));
            return Ok(());
        }
        Err(BayaanError::InvalidArgument {
            message: format!(
                "cannot load '{}' while active language is '{}'; call set_active_language first",
                lang.as_bcp47(),
                guard.active_language.as_bcp47()
            ),
        })
    }

    /// Explicitly loads a namespace from disk for the active language (and `en`
    /// fallback if not already loaded). No-op for purely in-memory stores.
    pub fn preload_namespace(&self, namespace: &str) -> BayaanResult<()> {
        let active = self.active_language();
        if active != SOURCE_LANGUAGE {
            self.ensure_namespace_loaded(active, namespace)?;
        }
        self.ensure_namespace_loaded(SOURCE_LANGUAGE, namespace)?;
        Ok(())
    }

    /// Returns the languages that currently have at least one namespace loaded
    /// in memory (always at most 2: `en` and/or `active_language`).
    pub fn loaded_languages(&self) -> Vec<LanguageCode> {
        let guard = self.inner.read().unwrap_or_else(PoisonError::into_inner);
        let mut out = Vec::with_capacity(2);
        if guard.source_bundles.values().any(Option::is_some) {
            out.push(SOURCE_LANGUAGE);
        }
        if guard.active_language != SOURCE_LANGUAGE
            && guard.active_bundles.values().any(Option::is_some)
        {
            out.push(guard.active_language);
        }
        out
    }

    /// Returns the sorted list of namespace names currently loaded in memory for `lang`.
    pub fn loaded_namespaces(&self, lang: LanguageCode) -> Vec<String> {
        let guard = self.inner.read().unwrap_or_else(PoisonError::into_inner);
        let map = if lang == SOURCE_LANGUAGE {
            &guard.source_bundles
        } else if lang == guard.active_language {
            &guard.active_bundles
        } else {
            return Vec::new();
        };

        let mut names: Vec<String> = map
            .iter()
            .filter_map(|(k, v)| v.as_ref().map(|_| k.clone()))
            .collect();
        names.sort();
        names
    }

    /// Resolves `"ns:key.path"` (or `"key.path"` under `"common"`) with fallback
    /// to English and finally to the original `key` when missing.
    pub fn t(&self, key: &str) -> String {
        self.t_with(key, &[])
    }

    /// Resolves `"ns:key.path"` and interpolates `{{var}}` / `{var}` placeholders from `params`.
    ///
    /// Empty translations in a non-English locale fall back to English (`returnEmptyString: false`).
    pub fn t_with(&self, key: &str, params: &[(&str, &str)]) -> String {
        let (ns, path) = split_namespace_key(key);
        let active = self.active_language();

        if let Some(template) = self.lookup_exact(active, ns, path)
            && !template.is_empty()
        {
            return interpolate(&template, params);
        }
        if active != SOURCE_LANGUAGE
            && let Some(template) = self.lookup_exact(SOURCE_LANGUAGE, ns, path)
            && !template.is_empty()
        {
            return interpolate(&template, params);
        }
        key.to_owned()
    }

    /// Resolves `"ns:key.path"` and applies active-language digit localization
    /// (matching `i18next`'s `postProcess: ['localizedDigits']` for Arabic/non-Latin digits).
    pub fn t_localized(&self, key: &str) -> String {
        self.t_with_localized(key, &[])
    }

    /// Resolves `"ns:key.path"`, interpolates `params`, and applies active-language digit localization.
    pub fn t_with_localized(&self, key: &str, params: &[(&str, &str)]) -> String {
        let rendered = self.t_with(key, params);
        localize_digits(self.active_language(), &rendered)
    }

    /// Resolves a pluralized key `"ns:key.path"` using CLDR plural category rules
    /// for the active language (falling back to English plural rules when the
    /// key is absent in the active locale), and interpolates `params`.
    ///
    /// If `"count"` is not present in `params`, a localized `format_number`
    /// string for the resolved language is automatically supplied as `{{count}}`.
    pub fn t_plural(&self, key: &str, count: i64, params: &[(&str, &str)]) -> String {
        let (ns, path) = split_namespace_key(key);
        let active = self.active_language();

        let resolved = self
            .lookup_plural(active, ns, path, count)
            .map(|tpl| (active, tpl))
            .or_else(|| {
                if active != SOURCE_LANGUAGE {
                    self.lookup_plural(SOURCE_LANGUAGE, ns, path, count)
                        .map(|tpl| (SOURCE_LANGUAGE, tpl))
                } else {
                    None
                }
            });

        let Some((resolved_lang, template)) = resolved else {
            return key.to_owned();
        };

        if params.iter().any(|&(name, _)| name == "count") {
            interpolate(&template, params)
        } else {
            let formatted_count = format_number(resolved_lang, count);
            let mut extended = Vec::with_capacity(params.len() + 1);
            extended.push(("count", formatted_count.as_str()));
            extended.extend_from_slice(params);
            interpolate(&template, &extended)
        }
    }

    /// Looks up a single raw string in `lang` without falling back to English.
    pub fn raw_value(&self, lang: LanguageCode, key: &str) -> Option<String> {
        let (ns, path) = split_namespace_key(key);
        self.lookup_exact(lang, ns, path)
    }

    fn lookup_plural(
        &self,
        lang: LanguageCode,
        ns: &str,
        base_path: &str,
        count: i64,
    ) -> Option<String> {
        let category = plural_category(lang, count);
        let suffixed = format!("{base_path}_{}", category.as_suffix());
        if let Some(val) = self.lookup_exact(lang, ns, &suffixed)
            && !val.is_empty()
        {
            return Some(val);
        }
        if category != PluralCategory::Other {
            let other_key = format!("{base_path}_other");
            if let Some(val) = self.lookup_exact(lang, ns, &other_key)
                && !val.is_empty()
            {
                return Some(val);
            }
        }
        self.lookup_exact(lang, ns, base_path)
            .filter(|val| !val.is_empty())
    }

    fn lookup_exact(&self, lang: LanguageCode, ns: &str, path: &str) -> Option<String> {
        if self.ensure_namespace_loaded(lang, ns).is_err() {
            return None;
        }
        let guard = self.inner.read().unwrap_or_else(PoisonError::into_inner);
        let bundles = if lang == SOURCE_LANGUAGE {
            &guard.source_bundles
        } else if lang == guard.active_language {
            &guard.active_bundles
        } else {
            return None;
        };
        bundles
            .get(ns)
            .and_then(|opt| opt.as_ref())
            .and_then(|map| map.get(path))
            .cloned()
    }

    fn ensure_namespace_loaded(&self, lang: LanguageCode, ns: &str) -> BayaanResult<()> {
        // Fast path: check if already loaded (or known missing) under read lock.
        let (locales_dir, use_bundled_fallback) = {
            let guard = self.inner.read().unwrap_or_else(PoisonError::into_inner);
            let bundles = if lang == SOURCE_LANGUAGE {
                &guard.source_bundles
            } else if lang == guard.active_language {
                &guard.active_bundles
            } else {
                return Ok(());
            };
            if bundles.contains_key(ns) {
                return Ok(());
            }
            (guard.locales_dir.clone(), guard.use_bundled_fallback)
        };

        if locales_dir.is_none() && !use_bundled_fallback {
            return Ok(());
        }

        // Read & parse JSON outside the lock to avoid blocking concurrent readers.
        let mut merged: Option<FlatMap> = if use_bundled_fallback {
            match bundled_locale_json(lang, ns) {
                Some(raw) => Some(parse_and_flatten_json(raw)?),
                None => None,
            }
        } else {
            None
        };

        if let Some(dir) = locales_dir {
            let file_path = namespace_file_path(&dir, lang, ns);
            if file_path.is_file() {
                let content =
                    std::fs::read_to_string(&file_path).map_err(|err| BayaanError::IoError {
                        message: format!("failed to read {}: {err}", file_path.display()),
                    })?;
                let disk_flat = parse_and_flatten_json(&content)?;
                match &mut merged {
                    Some(base) => base.extend(disk_flat),
                    None => merged = Some(disk_flat),
                }
            }
        }

        let mut guard = self.inner.write().unwrap_or_else(PoisonError::into_inner);
        if lang == SOURCE_LANGUAGE {
            guard.source_bundles.entry(ns.to_owned()).or_insert(merged);
        } else if lang == guard.active_language {
            guard.active_bundles.entry(ns.to_owned()).or_insert(merged);
        }
        Ok(())
    }
}

/// Splits `"ns:key.path"` into `("ns", "key.path")`, defaulting to
/// `("common", key)` when no `':'` separator is present.
pub fn split_namespace_key(key: &str) -> (&str, &str) {
    match key.split_once(':') {
        Some((ns, path)) if !ns.is_empty() && !path.is_empty() => (ns, path),
        _ => (DEFAULT_NAMESPACE, key),
    }
}

/// Interpolates `{{var}}` (including `{{ var, format }}`) and single-brace `{var}`
/// placeholders in `template`.
///
/// Unmatched placeholders are preserved verbatim so missing parameters never panic.
pub fn interpolate(template: &str, params: &[(&str, &str)]) -> String {
    if params.is_empty() || !template.contains('{') {
        return template.to_owned();
    }

    let mut out = String::with_capacity(template.len());
    let mut rest = template;

    while let Some(open) = rest.find('{') {
        out.push_str(&rest[..open]);
        let after_brace = &rest[open..];

        if let Some(after_double) = after_brace.strip_prefix("{{") {
            let Some(end) = after_double.find("}}") else {
                out.push_str(after_brace);
                return out;
            };
            let inner = &after_double[..end];
            let var_name = inner.split(',').next().unwrap_or(inner).trim();
            if let Some(&(_, value)) = params.iter().find(|&&(name, _)| name == var_name) {
                out.push_str(value);
            } else {
                out.push_str(&after_brace[..2 + end + 2]);
            }
            rest = &after_double[end + 2..];
            continue;
        }

        // Single-brace `{var}` placeholder
        let after_single = &after_brace[1..];
        let Some(end) = after_single.find('}') else {
            out.push_str(after_brace);
            return out;
        };
        let inner = &after_single[..end];
        if inner.contains('{') {
            // Nested brace before closing `}` — emit this `{` literally and retry from next char.
            out.push('{');
            rest = after_single;
            continue;
        }
        let var_name = inner.split(',').next().unwrap_or(inner).trim();
        if let Some(&(_, value)) = params.iter().find(|&&(name, _)| name == var_name) {
            out.push_str(value);
        } else {
            out.push_str(&after_brace[..1 + end + 1]);
        }
        rest = &after_single[end + 1..];
    }

    out.push_str(rest);
    out
}

fn namespace_file_path(dir: &Path, lang: LanguageCode, ns: &str) -> PathBuf {
    dir.join(lang.as_bcp47()).join(format!("{ns}.json"))
}

/// Parses a locale JSON string and flattens nested objects into dot-separated keys.
pub fn parse_and_flatten_json(json_str: &str) -> BayaanResult<HashMap<String, String>> {
    let value: Value =
        serde_json::from_str(json_str).map_err(|err| BayaanError::SerializationError {
            message: format!("invalid locale JSON: {err}"),
        })?;
    let Some(obj) = value.as_object() else {
        return Err(BayaanError::SerializationError {
            message: "locale JSON root must be an object".to_owned(),
        });
    };

    let mut flat = HashMap::new();
    flatten_object(obj, "", &mut flat);
    Ok(flat)
}

fn flatten_object(obj: &serde_json::Map<String, Value>, prefix: &str, out: &mut FlatMap) {
    for (k, v) in obj {
        let full_key = if prefix.is_empty() {
            k.clone()
        } else {
            format!("{prefix}.{k}")
        };
        match v {
            Value::String(text) => {
                out.insert(full_key, text.clone());
            }
            Value::Object(child) => {
                flatten_object(child, &full_key, out);
            }
            _ => {}
        }
    }
}
