//! The take's verdict (`practice/judge.ts`).

use std::collections::{HashMap, HashSet};

use super::*;

/// Pure verdict function ported 1:1 from `develop-ref/services/recitation/practice/judge.ts`.
#[must_use]
pub fn judge_practice(
    wanted_ayat: &[(u16, u16)],
    accept_any: bool,
    recited: &[(u16, u16, f32)],
    flags: &[PracticeCorrectionFlag],
    dismissed: &HashSet<String>,
) -> (PracticeOutcome, Vec<PracticeCorrectionFlag>) {
    let mut by_key: HashMap<String, PracticeCorrectionFlag> = HashMap::new();
    for flag in flags {
        if !dismissed.contains(&flag.key) {
            by_key.insert(flag.key.clone(), flag.clone());
        }
    }
    let mut shown: Vec<PracticeCorrectionFlag> = by_key.into_values().collect();
    shown.sort_by_key(|a| (a.surah, a.ayah, a.word));

    if recited.is_empty() && shown.is_empty() {
        return (PracticeOutcome::Nothing, shown);
    }

    let wanted: HashSet<(u16, u16)> = wanted_ayat.iter().copied().collect();
    let heard: HashSet<(u16, u16)> = recited.iter().map(|&(s, a, _)| (s, a)).collect();
    let hits = heard.iter().filter(|k| wanted.contains(k)).count();

    if hits == 0 && shown.is_empty() {
        return (PracticeOutcome::Other, shown);
    }
    if !shown.is_empty() {
        return (PracticeOutcome::Flagged, shown);
    }
    let complete = if accept_any {
        hits > 0
    } else {
        !wanted.is_empty() && hits == wanted.len()
    };
    let outcome = if complete {
        PracticeOutcome::Clean
    } else {
        PracticeOutcome::Partial
    };
    (outcome, shown)
}
