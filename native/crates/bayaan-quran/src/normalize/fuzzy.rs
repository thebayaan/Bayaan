//! Typo-tolerant edit distance and edit budgets.

/// Optimal-string-alignment Damerau-Levenshtein distance with early exit,
/// matching `utils/search/fuzzy.ts` `damerauLevenshtein`.
///
/// Returns `max + 1` as soon as the edit distance is known to exceed `max`.
pub fn damerau_levenshtein(a: &str, b: &str, max: usize) -> usize {
    let a_chars: Vec<char> = a.chars().collect();
    let b_chars: Vec<char> = b.chars().collect();
    let a_len = a_chars.len();
    let b_len = b_chars.len();
    if a_len.abs_diff(b_len) > max {
        return max.saturating_add(1);
    }

    let mut rows = vec![vec![0usize; b_len + 1]; a_len + 1];
    for (i, row) in rows.iter_mut().enumerate() {
        row[0] = i;
    }
    for (j, cell) in rows[0].iter_mut().enumerate() {
        *cell = j;
    }

    for i in 1..=a_len {
        let mut row_min = usize::MAX;
        for j in 1..=b_len {
            let cost = usize::from(a_chars[i - 1] != b_chars[j - 1]);
            let mut value = (rows[i - 1][j] + 1)
                .min(rows[i][j - 1] + 1)
                .min(rows[i - 1][j - 1] + cost);
            if i > 1
                && j > 1
                && a_chars[i - 1] == b_chars[j - 2]
                && a_chars[i - 2] == b_chars[j - 1]
            {
                value = value.min(rows[i - 2][j - 2] + 1);
            }
            rows[i][j] = value;
            row_min = row_min.min(value);
        }
        if row_min > max {
            return max.saturating_add(1);
        }
    }

    rows[a_len][b_len]
}

/// Typo edit budget per query token length (`utils/search/fuzzy.ts` `maxEditsFor`):
/// `< 4 -> 0`, `4..=6 -> 1`, `>= 7 -> 2`.
#[inline]
pub const fn max_edits_for(length: usize) -> usize {
    if length < 4 {
        0
    } else if length < 7 {
        1
    } else {
        2
    }
}
