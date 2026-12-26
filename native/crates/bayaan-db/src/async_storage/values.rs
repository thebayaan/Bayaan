//! Normalisers of values that the store and raw key parsers share.

use std::collections::BTreeMap;

use serde_json::Value;

/// Extracts `readingAidsByLanguage` from modern stores OR migrates legacy top-level reading-aid
/// booleans into `"en"` (matching `store/readingAidsByLanguage.ts:moveSingleValuesToEnglish`).
pub(super) fn extract_reading_aids_by_language(
    state: &Value,
    aid_keys: &[&str],
) -> BTreeMap<String, BTreeMap<String, bool>> {
    let mut by_lang: BTreeMap<String, BTreeMap<String, bool>> = BTreeMap::new();

    if let Some(langs_obj) = state
        .get("readingAidsByLanguage")
        .and_then(Value::as_object)
    {
        for (lang, saved_val) in langs_obj {
            if let Some(saved_obj) = saved_val.as_object() {
                let mut picked = BTreeMap::new();
                for &k in aid_keys {
                    if let Some(b) = saved_obj.get(k).and_then(Value::as_bool) {
                        picked.insert(k.to_owned(), b);
                    }
                }
                if !picked.is_empty() {
                    by_lang.insert(lang.clone(), picked);
                }
            }
        }
    }

    if by_lang.is_empty() {
        let mut english = BTreeMap::new();
        for &k in aid_keys {
            if let Some(b) = state.get(k).and_then(Value::as_bool) {
                english.insert(k.to_owned(), b);
            }
        }
        if !english.is_empty() {
            by_lang.insert("en".to_owned(), english);
        }
    }

    by_lang
}

pub(super) fn parse_surah_id(val: &Value) -> Option<u16> {
    let n = val
        .as_u64()
        .or_else(|| val.as_str().and_then(|s| s.trim().parse::<u64>().ok()))?;
    if (1..=114).contains(&n) {
        Some(n as u16)
    } else {
        None
    }
}

pub(super) fn normalize_timestamp_ms(raw: i64) -> i64 {
    if raw <= 0 {
        0
    } else if raw < 10_000_000_000 {
        raw.saturating_mul(1000)
    } else {
        raw
    }
}

pub(super) fn seconds_or_ms_to_ms(raw: f64) -> i64 {
    if !raw.is_finite() || raw <= 0.0 {
        return 0;
    }
    if raw < 86_400.0 {
        (raw * 1000.0).round() as i64
    } else {
        raw.round() as i64
    }
}
