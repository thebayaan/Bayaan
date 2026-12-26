//! Algorithmic Tajweed analysis of Arabic text.

use super::{
    TajweedConfig, TajweedRule, TajweedSpan, is_idgham_ghunnah_letter, is_ikhfa_letter,
    is_non_letter_marker, is_open_tanween_mark, is_qalqalah_letter, is_sun_letter,
    is_tafkhim_letter, is_tashkeel, is_waqf_mark,
};

#[derive(Debug, Clone)]
struct BaseCluster {
    /// Index of the base letter in `chars`.
    base_idx: usize,
    /// Exclusive end index in `chars` including all combining tashkeel marks.
    end_idx: usize,
    base_char: char,
    /// 0-based word index within the text (incremented on spaces).
    word_idx: usize,
    has_shadda: bool,
    has_sukun: bool,
    has_fatha: bool,
    has_damma: bool,
    has_kasra: bool,
    has_tanween: bool,
    has_maddah: bool,
    has_superscript_alef: bool,
    has_rounded_zero: bool,
    has_small_meem: bool,
    has_hamza_mark: bool,
}

impl BaseCluster {
    fn has_short_vowel(&self) -> bool {
        self.has_fatha || self.has_damma || self.has_kasra || self.has_tanween
    }

    fn is_sakinah_candidate(&self) -> bool {
        !self.has_short_vowel() && !self.has_shadda && !self.has_rounded_zero
    }

    fn is_hamza_carrier(&self) -> bool {
        matches!(self.base_char, 'ء' | 'أ' | 'إ' | 'ؤ' | 'ئ') || self.has_hamza_mark
    }
}

/// Analyzes any Arabic Quranic text (single word, verse, or full Mushaf line)
/// using pure-Rust orthographic Tajweed rules and emits merged [`TajweedSpan`]s.
///
/// Honors `config.enabled == false` with an immediate O(1) empty return.
pub fn analyze_text_tajweed(text: &str, config: &TajweedConfig) -> Vec<TajweedSpan> {
    if !config.enabled || text.is_empty() {
        return Vec::new();
    }

    let chars: Vec<char> = text.chars().collect();
    let mut per_char: Vec<Option<TajweedRule>> = vec![None; chars.len()];
    let clusters = extract_base_clusters(&chars);

    let assign_cluster =
        |per_char: &mut [Option<TajweedRule>], cl: &BaseCluster, rule: TajweedRule| {
            for slot in &mut per_char[cl.base_idx..cl.end_idx] {
                if !is_waqf_mark(chars[cl.base_idx]) {
                    *slot = Some(rule);
                }
            }
        };

    // Pass 1: Silent / Hamzat Wasl / Lam Shamsiyyah
    for (ci, cl) in clusters.iter().enumerate() {
        if cl.base_char == 'ٱ' {
            assign_cluster(&mut per_char, cl, TajweedRule::HamzatWasl);
            continue;
        }

        // Lam Shamsiyyah: bare ل (no vowel/sukun/shadda) followed by sun letter with shadda in same word.
        if cl.base_char == 'ل'
            && !cl.has_short_vowel()
            && !cl.has_sukun
            && !cl.has_shadda
            && let Some(next) = clusters.get(ci + 1)
            && next.word_idx == cl.word_idx
            && next.has_shadda
            && is_sun_letter(next.base_char)
        {
            let preceded_by_def_article = ci
                .checked_sub(1)
                .and_then(|p| clusters.get(p))
                .is_some_and(|prev| {
                    prev.word_idx == cl.word_idx && matches!(prev.base_char, 'ٱ' | 'ا' | 'ل')
                });
            if preceded_by_def_article {
                assign_cluster(&mut per_char, cl, TajweedRule::LamShamsiyyah);
                continue;
            }
        }

        // Silent letter with small high rounded/upright zero (۟ / ۠), e.g., كَانُوا۟ / أُو۟لَٰٓئِكَ
        if cl.has_rounded_zero && matches!(cl.base_char, 'ا' | 'و' | 'ي' | 'ى') {
            assign_cluster(&mut per_char, cl, TajweedRule::Silent);
            continue;
        }
    }

    // Pass 2: Madd rules (Necessary, Obligatory Muttasil/Munfasil, Normal, Permissible)
    for (ci, cl) in clusters.iter().enumerate() {
        // Standalone small waw/yeh (ۥ / ۦ) -> MaddNormal
        if matches!(cl.base_char, '\u{06E5}' | '\u{06E6}') {
            assign_cluster(&mut per_char, cl, TajweedRule::MaddNormal);
            continue;
        }

        // Maddah (ٓ U+0653) distinguishes Necessary, Obligatory Muttasil, and Obligatory Munfasil.
        if cl.has_maddah {
            let next_real = find_next_pronounceable_cluster(&clusters, ci);
            let madd_rule = match next_real {
                Some(next) if next.word_idx == cl.word_idx && next.is_hamza_carrier() => {
                    TajweedRule::MaddObligatoryMuttasil
                }
                Some(next) if next.word_idx != cl.word_idx && next.is_hamza_carrier() => {
                    TajweedRule::MaddObligatoryMunfasil
                }
                Some(next)
                    if next.word_idx == cl.word_idx && (next.has_shadda || next.has_sukun) =>
                {
                    TajweedRule::MaddNecessary
                }
                _ => {
                    // Muqatta'at (الٓمٓ, قٓ, نٓ, صٓ, عٓسٓقٓ) or Madd Lazim harfi.
                    TajweedRule::MaddNecessary
                }
            };
            assign_cluster(&mut per_char, cl, madd_rule);
            continue;
        }

        // Superscript / dagger alef (ٰ U+0670) -> MaddNormal on the mark (and carrier if `ى`).
        if cl.has_superscript_alef {
            for idx in cl.base_idx..cl.end_idx {
                if chars[idx] == '\u{0670}' || (cl.base_char == 'ى' && idx == cl.base_idx) {
                    per_char[idx] = Some(TajweedRule::MaddNormal);
                }
            }
        }

        // Madd 'Arid lis-Sukun (Permissible 2/4/6) on a long vowel right before a verse-final letter.
        if matches!(cl.base_char, 'ا' | 'و' | 'ي' | 'ى')
            && !cl.has_short_vowel()
            && !cl.has_shadda
            && !cl.has_sukun
            && !cl.has_rounded_zero
            && is_before_verse_final_consonant(&clusters, &chars, ci)
        {
            assign_cluster(&mut per_char, cl, TajweedRule::MaddPermissible);
        }
    }

    // Pass 3: Qalqalah (`ق ط ب ج د` with sukun)
    for cl in &clusters {
        if is_qalqalah_letter(cl.base_char) && cl.has_sukun && !cl.has_shadda {
            assign_cluster(&mut per_char, cl, TajweedRule::Qalqalah);
        }
    }

    // Pass 4: Ghunnah (`نّ` and `مّ`)
    for cl in &clusters {
        if matches!(cl.base_char, 'ن' | 'م') && cl.has_shadda {
            assign_cluster(&mut per_char, cl, TajweedRule::Ghunnah);
        }
    }

    // Pass 5: Nun Sakinah / Tanween & Mim Sakinah rules (Iqlab, Idgham, Ikhfa)
    for (ci, cl) in clusters.iter().enumerate() {
        let is_nun_sakinah = cl.base_char == 'ن' && cl.is_sakinah_candidate();
        let is_tanween = cl.has_tanween;
        let is_iqlab_marked = cl.has_small_meem;

        if is_iqlab_marked {
            assign_cluster(&mut per_char, cl, TajweedRule::Iqlab);
            if let Some(next) = find_next_pronounceable_cluster(&clusters, ci)
                && next.base_char == 'ب'
            {
                assign_cluster(&mut per_char, next, TajweedRule::Iqlab);
            }
            continue;
        }

        if is_nun_sakinah || is_tanween {
            // Skip trailing silent alif / alif maqsurah carried by fathatan (e.g. هُدࣰى / نَفْسًا).
            let mut look_idx = ci;
            if is_tanween
                && let Some(after) = clusters.get(ci + 1)
                && after.word_idx == cl.word_idx
                && matches!(after.base_char, 'ا' | 'ى')
                && !after.has_short_vowel()
            {
                look_idx = ci + 1;
            }

            if let Some(next) = find_next_pronounceable_cluster(&clusters, look_idx) {
                let same_word = next.word_idx == cl.word_idx;
                let rule = if next.base_char == 'ب' {
                    Some(TajweedRule::Iqlab)
                } else if !same_word && is_idgham_ghunnah_letter(next.base_char) {
                    Some(TajweedRule::IdghamGhunnah)
                } else if !same_word && matches!(next.base_char, 'ل' | 'ر') {
                    Some(TajweedRule::IdghamWithoutGhunnah)
                } else if is_ikhfa_letter(next.base_char) && (!is_nun_sakinah || !cl.has_sukun) {
                    // In Digital Khatt / Uthmani script, Izhar nun carries sukun; Ikhfa nun is bare.
                    Some(TajweedRule::Ikhfa)
                } else if is_ikhfa_letter(next.base_char) && is_nun_sakinah && cl.has_sukun {
                    // Standard Arabic text (non-Uthmani) may write explicit sukun on nun before Ikhfa.
                    Some(TajweedRule::Ikhfa)
                } else {
                    None
                };

                if let Some(r) = rule {
                    assign_cluster(&mut per_char, cl, r);
                    if look_idx != ci
                        && let Some(carrier) = clusters.get(look_idx)
                    {
                        assign_cluster(&mut per_char, carrier, r);
                    }
                    // Color assimilated target letter across word boundary (matches QPC).
                    if matches!(
                        r,
                        TajweedRule::IdghamGhunnah | TajweedRule::IdghamWithoutGhunnah
                    ) && !same_word
                    {
                        assign_cluster(&mut per_char, next, r);
                    }
                }
            }
            continue;
        }

        // Mim Sakinah (`م` without vowel/shadda) -> Idgham Shafawi (`م`) or Ikhfa Shafawi (`ب`)
        if cl.base_char == 'م'
            && cl.is_sakinah_candidate()
            && let Some(next) = find_next_pronounceable_cluster(&clusters, ci)
        {
            if next.base_char == 'م' {
                assign_cluster(&mut per_char, cl, TajweedRule::IdghamShafawi);
                assign_cluster(&mut per_char, next, TajweedRule::IdghamShafawi);
            } else if next.base_char == 'ب' {
                assign_cluster(&mut per_char, cl, TajweedRule::IkhfaShafawi);
            }
        }
    }

    // Pass 6: Optional Tafkhim (preserves Qalqalah / higher-priority rules in algorithmic mode)
    if config.include_tafkhim {
        apply_tafkhim(&chars, &mut per_char, false);
    }

    // Safety net: strip any rule from waqf marks, ayah-end ornaments, rub', sajdah.
    strip_waqf_and_markers(&chars, &mut per_char);

    build_spans_from_char_rules(text, &per_char, config)
}

fn extract_base_clusters(chars: &[char]) -> Vec<BaseCluster> {
    let mut clusters = Vec::new();
    let mut word_idx = 0usize;
    let mut i = 0usize;

    while i < chars.len() {
        let ch = chars[i];
        if ch.is_whitespace() {
            word_idx += 1;
            i += 1;
            continue;
        }
        // Skip ayah-end ornaments, digits, waqf, rub', sajdah, tatweel.
        if is_non_letter_marker(ch) || is_tashkeel(ch) {
            i += 1;
            continue;
        }

        let start = i;
        i += 1;
        let mut has_shadda = false;
        let mut has_sukun = false;
        let mut has_fatha = false;
        let mut has_damma = false;
        let mut has_kasra = false;
        let mut has_tanween = false;
        let mut has_maddah = false;
        let mut has_superscript_alef = false;
        let mut has_rounded_zero = false;
        let mut has_small_meem = false;
        let mut has_hamza_mark = false;

        while i < chars.len() && is_tashkeel(chars[i]) {
            match chars[i] {
                '\u{0651}' => has_shadda = true,
                '\u{0652}' | '\u{06E1}' => has_sukun = true,
                '\u{064E}' => has_fatha = true,
                '\u{064F}' => has_damma = true,
                '\u{0650}' => has_kasra = true,
                '\u{064B}' | '\u{064C}' | '\u{064D}' | '\u{08F0}' | '\u{08F1}' | '\u{08F2}' => {
                    has_tanween = true
                }
                '\u{0653}' => has_maddah = true,
                '\u{0670}' => has_superscript_alef = true,
                '\u{06DF}' | '\u{06E0}' => has_rounded_zero = true,
                mark @ ('\u{06E2}' | '\u{06ED}') if !is_open_tanween_mark(chars[i - 1], mark) => {
                    has_small_meem = true
                }
                '\u{0654}' | '\u{0655}' => has_hamza_mark = true,
                _ => {}
            }
            i += 1;
        }

        clusters.push(BaseCluster {
            base_idx: start,
            end_idx: i,
            base_char: ch,
            word_idx,
            has_shadda,
            has_sukun,
            has_fatha,
            has_damma,
            has_kasra,
            has_tanween,
            has_maddah,
            has_superscript_alef,
            has_rounded_zero,
            has_small_meem,
            has_hamza_mark,
        });
    }

    clusters
}

fn find_next_pronounceable_cluster(
    clusters: &[BaseCluster],
    after_idx: usize,
) -> Option<&BaseCluster> {
    clusters[after_idx + 1..]
        .iter()
        .find(|cl| !cl.has_rounded_zero && cl.base_char != 'ٱ')
}

fn is_before_verse_final_consonant(clusters: &[BaseCluster], chars: &[char], ci: usize) -> bool {
    let Some(curr) = clusters.get(ci) else {
        return false;
    };
    let Some(next) = clusters.get(ci + 1) else {
        return false;
    };
    if next.word_idx != curr.word_idx {
        return false;
    }
    // `next` must be the last cluster of its word.
    let is_last_in_word = clusters
        .get(ci + 2)
        .is_none_or(|after| after.word_idx != next.word_idx);
    if !is_last_in_word {
        return false;
    }
    // Check if the word is followed by end-of-text or an ayah-end marker `۝` (`U+06DD`).
    let mut scan = next.end_idx;
    while scan < chars.len() && (chars[scan].is_whitespace() || is_waqf_mark(chars[scan])) {
        scan += 1;
    }
    scan >= chars.len() || chars[scan] == '\u{06DD}'
}

pub(super) fn apply_tafkhim(
    chars: &[char],
    per_char: &mut [Option<TajweedRule>],
    override_existing: bool,
) {
    for i in 0..chars.len() {
        let ch = chars[i];
        if is_waqf_mark(ch) {
            per_char[i] = None;
            continue;
        }
        if !is_tafkhim_letter(ch) {
            continue;
        }
        let mut tashkeel_end = i + 1;
        while tashkeel_end < chars.len() && is_tashkeel(chars[tashkeel_end]) {
            tashkeel_end += 1;
        }
        // Ra with kasra / kasratan is light (tarqeeq), not heavy.
        if ch == 'ر'
            && chars[i + 1..tashkeel_end]
                .iter()
                .any(|&c| matches!(c, '\u{0650}' | '\u{064D}' | '\u{08F2}'))
        {
            continue;
        }
        if !override_existing && per_char[i].is_some() {
            continue;
        }
        per_char[i] = Some(TajweedRule::Tafkhim);
        for j in (i + 1)..tashkeel_end {
            if is_waqf_mark(chars[j]) {
                per_char[j] = None;
            } else if matches!(chars[j], '\u{06E2}' | '\u{06ED}')
                && !is_open_tanween_mark(chars[j - 1], chars[j])
            {
                // An iqlab meem keeps its aligned rule, as in `TajweedAlignmentService.ts`.
                continue;
            } else if override_existing || per_char[j].is_none() {
                per_char[j] = Some(TajweedRule::Tafkhim);
            }
        }
    }
}

pub(super) fn strip_waqf_and_markers(chars: &[char], per_char: &mut [Option<TajweedRule>]) {
    let mut in_ayah_end = false;
    for (i, &ch) in chars.iter().enumerate() {
        if ch == '\u{06DD}' {
            in_ayah_end = true;
            per_char[i] = None;
        } else if in_ayah_end {
            if ('\u{0660}'..='\u{0669}').contains(&ch)
                || ('\u{06F0}'..='\u{06F9}').contains(&ch)
                || ch.is_ascii_digit()
            {
                per_char[i] = None;
            } else {
                in_ayah_end = false;
            }
        }
        if is_waqf_mark(ch) || matches!(ch, '\u{06DE}' | '\u{06E9}') {
            per_char[i] = None;
        }
    }
}

pub(super) fn build_spans_from_char_rules(
    text: &str,
    per_char: &[Option<TajweedRule>],
    config: &TajweedConfig,
) -> Vec<TajweedSpan> {
    let char_byte_offsets: Vec<(usize, usize)> = text
        .char_indices()
        .map(|(b, ch)| (b, b + ch.len_utf8()))
        .collect();

    let mut spans: Vec<TajweedSpan> = Vec::new();
    for (char_idx, &maybe_rule) in per_char.iter().enumerate() {
        let Some(rule) = maybe_rule.filter(|&r| config.allows_rule(r)) else {
            continue;
        };
        let Some(&(start_b, end_b)) = char_byte_offsets.get(char_idx) else {
            continue;
        };
        if let Some(last) = spans.last_mut()
            && last.rule == rule
            && last.end_char == char_idx
        {
            last.end_char = char_idx + 1;
            last.end_byte = end_b;
            continue;
        }
        spans.push(TajweedSpan {
            rule,
            rule_key: rule.qpc_class().to_owned(),
            color_hex: config.palette.color_hex(rule).to_owned(),
            color_argb: config.palette.color_argb(rule),
            start_byte: start_b,
            end_byte: end_b,
            start_char: char_idx,
            end_char: char_idx + 1,
        });
    }
    spans
}

// ---------------------------------------------------------------------------
// High-Level TajweedEngine (QPC-aligned when loaded, pure-Rust algorithmic fallback)
// ---------------------------------------------------------------------------
