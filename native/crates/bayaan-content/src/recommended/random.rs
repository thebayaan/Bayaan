//! Deterministic session shuffle and the weighted random recitation picker.

use crate::reciters::ReciterCatalog;
use serde::{Deserialize, Serialize};

/// One weighted random recitation pick (`utils/randomRecitation.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RandomRecitationPick {
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: String,
    pub surah_id: u16,
}

// ── Public Algorithms & Entrypoints ─────────────────────────────────────────

/// Deterministic LCG + Fisher-Yates session shuffle matching `components/RecitersView.tsx:467-482`:
/// `currentSeed = (currentSeed * 9301 + 49297) % 233280; random = currentSeed / 233280`.
pub fn seeded_shuffle<T: Clone>(items: &[T], seed: i64) -> Vec<T> {
    let mut shuffled = items.to_vec();
    let len = shuffled.len();
    if len <= 1 {
        return shuffled;
    }

    let mut current_seed = seed.rem_euclid(233_280);
    let mut next_random = || -> f64 {
        current_seed = (current_seed * 9301 + 49_297).rem_euclid(233_280);
        current_seed as f64 / 233_280.0
    };

    for i in (1..len).rev() {
        let j = ((next_random() * (i + 1) as f64).floor() as usize).min(i);
        shuffled.swap(i, j);
    }
    shuffled
}

/// Deterministic weighted random recitation picker matching `utils/randomRecitation.ts:20-145`.
///
/// Surah weighting is `1 / sqrt(surah_id)` favoring longer surahs, with Al-Fatihah (`id == 1`)
/// de-weighted to `1 / sqrt(50)`.
pub fn pick_random_recitations(
    catalog: &ReciterCatalog,
    count: usize,
    seed: i64,
) -> Vec<RandomRecitationPick> {
    let reciters = catalog.all();
    if reciters.is_empty() || count == 0 {
        return Vec::new();
    }

    let mut current_seed = seed.rem_euclid(233_280);
    let mut next_random = || -> f64 {
        current_seed = (current_seed * 9301 + 49_297).rem_euclid(233_280);
        current_seed as f64 / 233_280.0
    };

    let mid_surah_weight = 1.0 / 50.0_f64.sqrt();
    let mut picks = Vec::with_capacity(count);

    for _ in 0..count {
        let r_idx = ((next_random() * reciters.len() as f64).floor() as usize)
            .min(reciters.len().saturating_sub(1));
        let reciter = &reciters[r_idx];
        let Some(primary_rw) = reciter
            .rewayat
            .iter()
            .rev() // the first of equals, as RN; max_by_key keeps the last
            .max_by_key(|rw| rw.surah_total.max(rw.surah_list.len() as u16))
        else {
            continue;
        };

        let available_surahs: Vec<u16> = if primary_rw.surah_list.is_empty() {
            (1..=114).collect()
        } else {
            primary_rw.surah_list.clone()
        };

        let surah_id = if available_surahs.is_empty() {
            1
        } else {
            let mut total_weight = 0.0;
            let weights: Vec<f64> = available_surahs
                .iter()
                .map(|&s| {
                    let w = if s == 1 {
                        mid_surah_weight
                    } else {
                        1.0 / f64::from(s).sqrt()
                    };
                    total_weight += w;
                    w
                })
                .collect();
            let mut roll = next_random() * total_weight;
            let mut chosen = available_surahs[available_surahs.len().saturating_sub(1)];
            for (i, &w) in weights.iter().enumerate() {
                roll -= w;
                if roll <= 0.0 {
                    chosen = available_surahs[i];
                    break;
                }
            }
            chosen
        };

        let matching_rw: Vec<&str> = reciter
            .rewayat
            .iter()
            .filter(|rw| rw.has_surah(surah_id))
            .map(|rw| rw.id.as_str())
            .collect();
        let rewayat_id = if !matching_rw.is_empty() {
            let rw_idx = ((next_random() * matching_rw.len() as f64).floor() as usize)
                .min(matching_rw.len().saturating_sub(1));
            matching_rw[rw_idx].to_owned()
        } else {
            primary_rw.id.clone()
        };

        picks.push(RandomRecitationPick {
            reciter_id: reciter.id.clone(),
            reciter_name: reciter.name.clone(),
            rewayat_id,
            surah_id,
        });
    }

    picks
}
