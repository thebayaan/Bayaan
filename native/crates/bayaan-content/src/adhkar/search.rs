//! Catalog search and the Arabic normalization it uses.

use bayaan_models::AdhkarCategory;

use super::*;

impl AdhkarEngine {
    /// Searches across super-categories, categories, and dhikr items (Arabic with
    /// diacritics normalized, transliteration, English translation, and virtues/references).
    pub fn search(&self, query: &str, limit: usize) -> AdhkarSearchResults {
        let trimmed = query.trim();
        if trimmed.is_empty() || limit == 0 {
            return AdhkarSearchResults::default();
        }
        let q_latin = trimmed.to_lowercase();
        let q_arabic = normalize_arabic_for_search(trimmed);

        let super_categories: Vec<AdhkarSuperCategory> = self
            .super_categories
            .iter()
            .filter(|sc| {
                sc.title.to_lowercase().contains(&q_latin)
                    || (!q_arabic.is_empty()
                        && normalize_arabic_for_search(&sc.arabic_title).contains(&q_arabic))
            })
            .take(limit)
            .cloned()
            .collect();

        let categories: Vec<AdhkarCategory> = self
            .categories
            .iter()
            .filter(|c| {
                c.title.to_lowercase().contains(&q_latin)
                    || shorten_category_title(&c.title)
                        .to_lowercase()
                        .contains(&q_latin)
                    || c.broad_tags
                        .iter()
                        .any(|t| t.to_lowercase().contains(&q_latin))
            })
            .take(limit)
            .cloned()
            .collect();

        let mut scored: Vec<(u8, usize)> = Vec::new();
        for (idx, d) in self.adhkar.iter().enumerate() {
            let score = if !q_arabic.is_empty()
                && normalize_arabic_for_search(&d.arabic).contains(&q_arabic)
            {
                3
            } else if d.translation.to_lowercase().contains(&q_latin)
                || d.transliteration.to_lowercase().contains(&q_latin)
            {
                2
            } else if d.reference.to_lowercase().contains(&q_latin)
                || d.category_name.to_lowercase().contains(&q_latin)
            {
                1
            } else {
                0
            };
            if score > 0 {
                scored.push((score, idx));
            }
        }
        scored.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));

        let adhkar = scored
            .into_iter()
            .take(limit)
            .map(|(_, i)| self.adhkar[i].clone())
            .collect();

        AdhkarSearchResults {
            super_categories,
            categories,
            adhkar,
        }
    }
}

/// Strips Arabic diacritics/tashkeel and normalizes alef/ya/ta-marbuta for forgiving search.
pub(crate) fn normalize_arabic_for_search(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            // Arabic combining diacritics & tatweel
            '\u{0610}'..='\u{061A}'
            | '\u{0640}'
            | '\u{064B}'..='\u{065F}'
            | '\u{0670}'
            | '\u{06D6}'..='\u{06ED}' => continue,
            '\u{0622}' | '\u{0623}' | '\u{0625}' | '\u{0671}' => out.push('\u{0627}'),
            '\u{0649}' => out.push('\u{064A}'),
            '\u{0629}' => out.push('\u{0647}'),
            c if c.is_alphabetic() || c.is_whitespace() => {
                for lc in c.to_lowercase() {
                    out.push(lc);
                }
            }
            _ => {}
        }
    }
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}
