//! Digital Khatt justification: kashida and alternate stretching of a line.

use std::collections::{BTreeMap, HashMap};

use rustybuzz::Feature;
use ttf_parser::Tag;

use super::{
    AnalyzedLine, AnalyzedWord, BEH_LEFT_PAIR_FIRST, BEH_LEFT_PAIR_SECOND, FINAL_ASCENDANT_LETTERS,
    KASHIDA_LEFT_WITHOUT_RZ, KASHIDA_RIGHT_LETTERS, MushafShaperSession,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub(super) enum StretchType {
    Beh,
    FinaAscendant,
    OtherKashidas,
    Kaf,
    SecondKashidaNotSameSubWord,
    SecondKashidaSameSubWord,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum AppliedResult {
    NoChange,
    Positive,
    Overflow,
    Forbidden,
}

#[derive(Debug, Clone)]
pub(super) struct WordJustState {
    pub(super) width: f32,
    pub(super) applied_kashidas: HashMap<StretchType, (usize, usize)>,
}

pub(super) struct JustContext<'a, 's, 'l> {
    pub(super) shaper: &'s mut MushafShaperSession<'a>,
    pub(super) font_size: f32,
    pub(super) analyzed: &'l AnalyzedLine,
    pub(super) desired_width: f32,
    pub(super) text_line_width: f32,
    pub(super) word_states: Vec<WordJustState>,
    /// Map from line char index -> list of static `(tag, value)` feature pairs.
    pub(super) char_features: BTreeMap<usize, Vec<(&'static str, u32)>>,
    pub(super) rb_features_scratch: Vec<Feature>,
    pub(super) expansions_applied: u16,
}

impl<'a, 's, 'l> JustContext<'a, 's, 'l> {
    fn shape_word_width_with_overrides(
        &mut self,
        word_index: usize,
        overrides: &[(usize, Vec<(&'static str, u32)>)],
    ) -> f32 {
        let Some(word) = self.analyzed.words.get(word_index) else {
            return 0.0;
        };
        self.rb_features_scratch.clear();
        for line_idx in word.start_char..=word.end_char {
            let feats = overrides
                .iter()
                .find(|(idx, _)| *idx == line_idx)
                .map(|(_, list)| list.as_slice())
                .or_else(|| self.char_features.get(&line_idx).map(Vec::as_slice));
            if let Some(feats) = feats {
                let rel = (line_idx - word.start_char) as u32;
                for &(tag_str, value) in feats {
                    let b = tag_str.as_bytes();
                    if b.len() == 4 {
                        self.rb_features_scratch.push(Feature {
                            tag: Tag::from_bytes(&[b[0], b[1], b[2], b[3]]),
                            value,
                            start: rel,
                            end: rel + 1,
                        });
                    }
                }
            }
        }
        self.shaper
            .measure_rtl_width(&word.text, self.font_size, &self.rb_features_scratch)
    }

    fn try_apply_overrides(
        &mut self,
        word_index: usize,
        overrides: Vec<(usize, Vec<(&'static str, u32)>)>,
    ) -> AppliedResult {
        let prev_width = match self.word_states.get(word_index) {
            Some(ws) => ws.width,
            None => return AppliedResult::Forbidden,
        };
        let new_width = self.shape_word_width_with_overrides(word_index, &overrides);
        let diff = new_width - prev_width;

        if diff.abs() <= 1e-4 {
            return AppliedResult::NoChange;
        }
        if self.text_line_width + diff < self.desired_width {
            self.text_line_width += diff;
            if let Some(ws) = self.word_states.get_mut(word_index) {
                ws.width = new_width;
            }
            for (idx, list) in overrides {
                self.char_features.insert(idx, list);
            }
            self.expansions_applied = self.expansions_applied.saturating_add(1);
            AppliedResult::Positive
        } else {
            AppliedResult::Overflow
        }
    }

    /// Runs the exact 19-stage Digital Khatt justification sequence from `JustificationService.ts`.
    pub(super) fn apply_experimental_just(&mut self) {
        let _ = self.apply_kashidas_subwords(StretchType::Beh, 2)
            || self.apply_alternates_subwords("بتثكن", 2)
            || self.apply_kashidas_subwords(StretchType::FinaAscendant, 3)
            || self.apply_kashidas_subwords(StretchType::OtherKashidas, 2)
            || self.apply_alternates_subwords("ىصضسشفقيئ", 2)
            || self.apply_kashidas_subwords(StretchType::Kaf, 1)
            || self.apply_kashidas_subwords(StretchType::Beh, 1)
            || self.apply_alternates_subwords("بتثكن", 1)
            || self.apply_kashidas_subwords(StretchType::FinaAscendant, 1)
            || self.apply_kashidas_subwords(StretchType::OtherKashidas, 1)
            || self.apply_alternates_subwords("ىصضسشفقيئ", 1)
            || self.apply_alternates_subwords("بتثكن", 2)
            || self.apply_alternates_subwords("ىصضسشفقيئبتثكن", 2)
            || self.apply_kashidas_subwords(StretchType::Beh, 1)
            || self.apply_kashidas_subwords(StretchType::FinaAscendant, 1)
            || self.apply_kashidas_subwords(StretchType::OtherKashidas, 1)
            || self.apply_alternates_subwords("ىصضسشفقيئبتثكن", 2)
            || self.apply_kashidas_subwords(StretchType::SecondKashidaNotSameSubWord, 2)
            || self.apply_kashidas_subwords(StretchType::SecondKashidaSameSubWord, 2);
    }

    fn apply_kashidas_subwords(&mut self, stretch_type: StretchType, nb_levels: usize) -> bool {
        let word_count = self.analyzed.words.len();
        let all_matches: Vec<Vec<(usize, Vec<usize>)>> = self
            .analyzed
            .words
            .iter()
            .map(|word| match_subwords_for_kashida(word, stretch_type))
            .collect();

        for _level in 1..=nb_levels {
            for word_index in 0..word_count {
                let (t1, t2, t3, t5) = match self.word_states.get(word_index) {
                    Some(ws) => (
                        ws.applied_kashidas.get(&StretchType::Beh).copied(),
                        ws.applied_kashidas
                            .get(&StretchType::FinaAscendant)
                            .copied(),
                        ws.applied_kashidas
                            .get(&StretchType::OtherKashidas)
                            .copied(),
                        ws.applied_kashidas
                            .get(&StretchType::SecondKashidaNotSameSubWord)
                            .copied(),
                    ),
                    None => continue,
                };

                // Mutual exclusivity between primary stretch classes.
                if stretch_type == StretchType::Beh && (t2.is_some() || t3.is_some()) {
                    continue;
                }
                if stretch_type == StretchType::FinaAscendant && (t1.is_some() || t3.is_some()) {
                    continue;
                }
                if stretch_type == StretchType::OtherKashidas && (t1.is_some() || t2.is_some()) {
                    continue;
                }

                let mut done = false;
                if let Some(sub_matches) = all_matches.get(word_index) {
                    for &(sub_idx, ref match_positions) in sub_matches.iter().rev() {
                        if done {
                            break;
                        }
                        for &first_sub_match in match_positions {
                            let second_sub_match = first_sub_match + 1;
                            if stretch_type == StretchType::SecondKashidaNotSameSubWord {
                                let t123 = t1.or(t2).or(t3);
                                if t123.is_some_and(|(s, _)| s == sub_idx) {
                                    continue;
                                }
                            } else if stretch_type == StretchType::SecondKashidaSameSubWord {
                                let t123 = t1.or(t2).or(t3);
                                if t123 == Some((sub_idx, first_sub_match))
                                    || t5 == Some((sub_idx, first_sub_match))
                                {
                                    continue;
                                }
                            }

                            let res = if stretch_type == StretchType::Kaf {
                                self.apply_kaf(
                                    word_index,
                                    sub_idx,
                                    first_sub_match,
                                    second_sub_match,
                                )
                            } else {
                                self.apply_kashida(
                                    word_index,
                                    sub_idx,
                                    first_sub_match,
                                    second_sub_match,
                                )
                            };

                            match res {
                                AppliedResult::Positive => {
                                    if let Some(ws) = self.word_states.get_mut(word_index) {
                                        ws.applied_kashidas
                                            .insert(stretch_type, (sub_idx, first_sub_match));
                                    }
                                    done = true;
                                    break;
                                }
                                AppliedResult::Overflow => return true,
                                AppliedResult::Forbidden => continue,
                                AppliedResult::NoChange => {
                                    done = true;
                                    break;
                                }
                            }
                        }
                    }
                }
            }
        }
        false
    }

    fn apply_alternates_subwords(&mut self, eligible_chars: &str, nb_levels: usize) -> bool {
        let word_count = self.analyzed.words.len();
        let all_matches: Vec<Vec<(usize, usize)>> = self
            .analyzed
            .words
            .iter()
            .map(|word| {
                let mut pairs = Vec::new();
                for (sub_idx, sub) in word.subwords.iter().enumerate() {
                    if let Some(&last_ch) = sub.base_chars.last()
                        && eligible_chars.contains(last_ch)
                        && let Some(&rel_char_idx) = sub.base_char_indices.last()
                    {
                        pairs.push((sub_idx, word.start_char + rel_char_idx));
                    }
                }
                pairs
            })
            .collect();

        for _level in 1..=nb_levels {
            for word_index in 0..word_count {
                if let Some(sub_matches) = all_matches.get(word_index) {
                    for &(_sub_idx, line_char_idx) in sub_matches.iter().rev() {
                        match self.apply_alternate(word_index, line_char_idx) {
                            AppliedResult::Overflow => return true,
                            AppliedResult::Forbidden => continue,
                            AppliedResult::Positive | AppliedResult::NoChange => break,
                        }
                    }
                }
            }
        }
        false
    }

    fn apply_kashida(
        &mut self,
        word_index: usize,
        sub_word_index: usize,
        first_sub_match: usize,
        second_sub_match: usize,
    ) -> AppliedResult {
        let Some(word) = self.analyzed.words.get(word_index) else {
            return AppliedResult::Forbidden;
        };
        let Some(sub) = word.subwords.get(sub_word_index) else {
            return AppliedResult::Forbidden;
        };
        let (Some(&first_rel), Some(&second_rel)) = (
            sub.base_char_indices.get(first_sub_match),
            sub.base_char_indices.get(second_sub_match),
        ) else {
            return AppliedResult::Forbidden;
        };
        let first_line_idx = word.start_char + first_rel;
        let second_line_idx = word.start_char + second_rel;

        // Block double-kashida on same character.
        if self
            .char_features
            .get(&second_line_idx)
            .is_some_and(|f| f.iter().any(|&(name, _)| name == "cv01"))
        {
            return AppliedResult::Forbidden;
        }

        let (Some(&ch3), Some(&ch4)) = (
            self.analyzed.chars.get(first_line_idx),
            self.analyzed.chars.get(second_line_idx),
        ) else {
            return AppliedResult::Forbidden;
        };

        let last_base_rel = sub.base_char_indices.last().copied();
        let first_base_rel = sub.base_char_indices.first().copied();
        let final_subword_match = last_base_rel == Some(second_rel);

        // Forbidden pairs (matching JustificationService.ts lines 531–549).
        if ch4 == 'ق' && final_subword_match {
            return AppliedResult::Forbidden;
        }
        if ch3 == 'ل'
            && (matches!(ch4, 'ك' | 'د' | 'ذ' | 'ة') || (ch4 == 'ه' && final_subword_match))
        {
            return AppliedResult::Forbidden;
        }
        if "ئبتثنيى".contains(ch3) && first_base_rel != Some(first_rel) && matches!(ch4, 'ر' | 'ز')
        {
            return AppliedResult::Forbidden;
        }

        let prev_cv01 = self
            .char_features
            .get(&first_line_idx)
            .and_then(|list| list.iter().find(|&&(n, _)| n == "cv01").map(|&(_, v)| v))
            .unwrap_or(0);
        let cv01_value = (prev_cv01 + 1).min(6);

        let mut first_updates = Vec::with_capacity(3);
        first_updates.push(("cv01", cv01_value));
        let mut second_new_features: Vec<(&'static str, u32)> = Vec::with_capacity(2);

        if "بتثنيئ".contains(ch3) {
            first_updates.push(("cv10", 1));
        }

        // OpenType decomposition features cv11–cv18 (matching JustificationService.ts lines 572–632).
        let second_from_end_rel = sub
            .base_char_indices
            .len()
            .checked_sub(2)
            .and_then(|idx| sub.base_char_indices.get(idx).copied());

        if ch3 == 'ه' && ch4 == 'م' && final_subword_match {
            first_updates.push(("cv11", 1));
            second_new_features.push(("cv11", 1));
        } else if "بتثنيئ".contains(ch3) && first_base_rel == Some(first_rel) && "جحخ".contains(ch4)
        {
            first_updates.push(("cv12", 1));
            second_new_features.push(("cv12", 1));
        } else if ch3 == 'م' && first_base_rel == Some(first_rel) && "جحخ".contains(ch4) {
            first_updates.push(("cv13", 1));
            second_new_features.push(("cv13", 1));
        } else if matches!(ch3, 'ف' | 'ق')
            && first_base_rel == Some(first_rel)
            && "جحخ".contains(ch4)
        {
            first_updates.push(("cv14", 1));
            second_new_features.push(("cv14", 1));
        } else if ch3 == 'ل' && first_base_rel == Some(first_rel) && "جحخ".contains(ch4) {
            first_updates.push(("cv15", 1));
            second_new_features.push(("cv15", 1));
        } else if matches!(ch3, 'ع' | 'غ')
            && first_base_rel == Some(first_rel)
            && ("آادذٱأإل".contains(ch4)
                || ("بتثنيئ".contains(ch4)
                    && sub
                        .base_chars
                        .get(2)
                        .is_some_and(|c| matches!(c, 'س' | 'ش'))))
        {
            first_updates.push(("cv16", 1));
            second_new_features.push(("cv16", 1));
        } else if "جحخ".contains(ch3) {
            if "آادذٱأإل".contains(ch4)
                || (matches!(ch4, 'ه' | 'ة') && final_subword_match)
                || ("بتثنيئ".contains(ch4)
                    && second_from_end_rel == Some(second_rel)
                    && sub.base_chars.last().is_some_and(|c| "رزن".contains(*c)))
            {
                first_updates.push(("cv16", 1));
                second_new_features.push(("cv16", 1));
            } else if first_base_rel == Some(first_rel) && ch4 == 'م' {
                first_updates.push(("cv18", 1));
                second_new_features.push(("cv18", 1));
            }
        } else if "سشصض".contains(ch3) && matches!(ch4, 'ر' | 'ز') {
            first_updates.push(("cv17", 1));
            second_new_features.push(("cv17", 1));
        }

        let merged_first =
            merge_char_features(self.char_features.get(&first_line_idx), &first_updates);
        let cv02_value = if FINAL_ASCENDANT_LETTERS.contains(ch4) && final_subword_match {
            cv01_value
        } else {
            2 * cv01_value
        };
        second_new_features.push(("cv02", cv02_value));

        self.try_apply_overrides(
            word_index,
            vec![
                (first_line_idx, merged_first),
                (second_line_idx, second_new_features),
            ],
        )
    }

    fn apply_kaf(
        &mut self,
        word_index: usize,
        sub_word_index: usize,
        first_sub_match: usize,
        second_sub_match: usize,
    ) -> AppliedResult {
        let Some(word) = self.analyzed.words.get(word_index) else {
            return AppliedResult::Forbidden;
        };
        let Some(sub) = word.subwords.get(sub_word_index) else {
            return AppliedResult::Forbidden;
        };
        let (Some(&first_rel), Some(&second_rel)) = (
            sub.base_char_indices.get(first_sub_match),
            sub.base_char_indices.get(second_sub_match),
        ) else {
            return AppliedResult::Forbidden;
        };
        let first_line_idx = word.start_char + first_rel;
        let second_line_idx = word.start_char + second_rel;

        let merged_first =
            merge_char_features(self.char_features.get(&first_line_idx), &[("cv03", 1)]);
        let merged_second =
            merge_char_features(self.char_features.get(&second_line_idx), &[("cv03", 1)]);

        let second_cv01 = merged_second
            .iter()
            .find(|&&(n, _)| n == "cv01")
            .map(|&(_, v)| v)
            .unwrap_or(0);

        let mut overrides = Vec::with_capacity(3);
        overrides.push((first_line_idx, merged_first));
        overrides.push((second_line_idx, merged_second));

        if let Some(fatha_idx) = find_following_fatha(&self.analyzed.chars, first_line_idx) {
            overrides.push((fatha_idx, vec![("cv01", 1 + second_cv01 / 3)]));
        }

        self.try_apply_overrides(word_index, overrides)
    }

    fn apply_alternate(&mut self, word_index: usize, line_char_idx: usize) -> AppliedResult {
        let prev = self.char_features.get(&line_char_idx);
        if prev.is_some_and(|list| list.iter().any(|&(n, v)| n == "cv02" && v > 0)) {
            return AppliedResult::Forbidden;
        }
        let prev_cv01 = prev
            .and_then(|list| list.iter().find(|&&(n, _)| n == "cv01").map(|&(_, v)| v))
            .unwrap_or(0);
        let new_cv01 = (prev_cv01 + 1).min(12);
        let merged = merge_char_features(prev, &[("cv01", new_cv01)]);

        let mut overrides = Vec::with_capacity(2);
        overrides.push((line_char_idx, merged));

        if let Some(fatha_idx) = find_following_fatha(&self.analyzed.chars, line_char_idx) {
            overrides.push((fatha_idx, vec![("cv01", 1 + new_cv01 / 3)]));
        }

        self.try_apply_overrides(word_index, overrides)
    }
}

fn find_following_fatha(chars: &[char], idx: usize) -> Option<usize> {
    if chars.get(idx + 1) == Some(&'\u{064E}') {
        Some(idx + 1)
    } else if chars.get(idx + 1) == Some(&'\u{0651}') && chars.get(idx + 2) == Some(&'\u{064E}') {
        Some(idx + 2)
    } else {
        None
    }
}

fn merge_char_features(
    prev: Option<&Vec<(&'static str, u32)>>,
    updates: &[(&'static str, u32)],
) -> Vec<(&'static str, u32)> {
    let mut merged = prev.cloned().unwrap_or_default();
    for &(name, val) in updates {
        if let Some(entry) = merged.iter_mut().find(|(n, _)| *n == name) {
            entry.1 = val;
        } else {
            merged.push((name, val));
        }
    }
    merged
}

/// Finds candidate adjacent base-character indices per subword for a given [`StretchType`].
pub(super) fn match_subwords_for_kashida(
    word: &AnalyzedWord,
    stretch_type: StretchType,
) -> Vec<(usize, Vec<usize>)> {
    let mut out = Vec::new();
    for (sub_idx, sub) in word.subwords.iter().enumerate() {
        let len = sub.base_chars.len();
        if len < 2 {
            continue;
        }
        let mut positions = Vec::new();
        let is_beh = |i: usize| -> bool {
            i > 0
                && i + 2 < len
                && BEH_LEFT_PAIR_FIRST.contains(sub.base_chars[i])
                && BEH_LEFT_PAIR_SECOND.contains(sub.base_chars[i + 1])
        };
        let is_fina_asc = |i: usize| -> bool {
            i + 2 == len
                && KASHIDA_RIGHT_LETTERS.contains(sub.base_chars[i])
                && FINAL_ASCENDANT_LETTERS.contains(sub.base_chars[i + 1])
        };
        let is_other_rz = |i: usize| -> bool {
            KASHIDA_RIGHT_LETTERS.contains(sub.base_chars[i])
                && matches!(sub.base_chars[i + 1], 'ر' | 'ز')
        };
        let is_other_left = |i: usize| -> bool {
            KASHIDA_RIGHT_LETTERS.contains(sub.base_chars[i])
                && (sub.base_chars[i + 1] == 'ل'
                    || KASHIDA_LEFT_WITHOUT_RZ.contains(sub.base_chars[i + 1]))
        };
        let is_kaf = |i: usize| -> bool { sub.base_chars[i] == 'ك' };

        match stretch_type {
            StretchType::Beh => {
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_beh(i)) {
                    positions.push(pos);
                }
            }
            StretchType::FinaAscendant => {
                let i = len - 2;
                if is_fina_asc(i) {
                    positions.push(i);
                }
            }
            StretchType::OtherKashidas => {
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_other_rz(i)) {
                    positions.push(pos);
                }
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_other_left(i))
                    && !positions.contains(&pos)
                {
                    positions.push(pos);
                }
            }
            StretchType::Kaf => {
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_kaf(i)) {
                    positions.push(pos);
                }
            }
            StretchType::SecondKashidaNotSameSubWord => {
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_beh(i)) {
                    positions.push(pos);
                }
                let last = len - 2;
                if is_fina_asc(last) && !positions.contains(&last) {
                    positions.push(last);
                }
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_other_rz(i))
                    && !positions.contains(&pos)
                {
                    positions.push(pos);
                }
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_other_left(i))
                    && !positions.contains(&pos)
                {
                    positions.push(pos);
                }
            }
            StretchType::SecondKashidaSameSubWord => {
                // Exact parity with `JustificationService.ts:335-348`:
                // 1) `^.+(?<k1>[بتثنيسشصض][بتثنيم]).+$` (greedy, rightmost `is_beh`)
                // 2) `(?<k1>[right][آادذٱأإكلهة])$` (final ascendant at `len - 2`)
                // 3) `(?<k1>[right][رز])` (unanchored forward `matchAll`, non-overlapping)
                // 4) `(?<k1>[right](?:[ل]|[left_no_rz]))` (unanchored forward `matchAll`, non-overlapping)
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_beh(i)) {
                    positions.push(pos);
                }
                let last = len - 2;
                if is_fina_asc(last) && !positions.contains(&last) {
                    positions.push(last);
                }
                let mut i = 0;
                while i + 1 < len {
                    if is_other_rz(i) {
                        if !positions.contains(&i) {
                            positions.push(i);
                        }
                        i += 2;
                    } else {
                        i += 1;
                    }
                }
                let mut i = 0;
                while i + 1 < len {
                    if is_other_left(i) {
                        if !positions.contains(&i) {
                            positions.push(i);
                        }
                        i += 2;
                    } else {
                        i += 1;
                    }
                }
            }
        }

        if !positions.is_empty() {
            out.push((sub_idx, positions));
        }
    }
    out
}

// ---------------------------------------------------------------------------
// High-Level Line & Page Shaping APIs
// ---------------------------------------------------------------------------
