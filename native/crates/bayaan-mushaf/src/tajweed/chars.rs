//! Character and token classification helpers.

pub(super) fn is_dk_qpc_equiv(dk_ch: char, qpc_ch: char) -> bool {
    matches!(
        (dk_ch, qpc_ch),
        ('\u{0652}', '\u{06E1}')
            | ('\u{06DF}', '\u{06E1}')
            | ('\u{08F0}', '\u{064B}')
            | ('\u{08F1}', '\u{064C}')
            | ('\u{08F2}', '\u{064D}')
            | ('\u{064A}', '\u{0649}')
            | ('\u{0649}', '\u{064A}')
    )
}

pub(super) fn split_whitespace_with_offsets(text: &str) -> Vec<(usize, usize, &str)> {
    let mut tokens = Vec::new();
    let mut in_token = false;
    let mut start_byte = 0usize;
    let mut start_char = 0usize;
    for (char_idx, (byte_idx, ch)) in text.char_indices().enumerate() {
        if ch.is_whitespace() {
            if in_token {
                tokens.push((start_byte, start_char, &text[start_byte..byte_idx]));
                in_token = false;
            }
        } else if !in_token {
            start_byte = byte_idx;
            start_char = char_idx;
            in_token = true;
        }
    }
    if in_token {
        tokens.push((start_byte, start_char, &text[start_byte..]));
    }
    tokens
}

pub(super) fn is_standalone_non_word_marker(token: &str) -> bool {
    !token.is_empty()
        && token.chars().all(|ch| {
            is_non_letter_marker(ch)
                || matches!(ch, '\u{06DC}' | '\u{FD3E}' | '\u{FD3F}' | '(' | ')')
        })
}

pub(super) fn is_waqf_mark(ch: char) -> bool {
    matches!(
        ch,
        '\u{06D6}' | '\u{06D7}' | '\u{06D8}' | '\u{06D9}' | '\u{06DA}' | '\u{06DB}'
    )
}

pub(super) fn is_non_letter_marker(ch: char) -> bool {
    is_waqf_mark(ch)
        || matches!(
            ch,
            '\u{0640}' | '\u{06DD}' | '\u{06DE}' | '\u{06E9}' | '\u{200C}' | '\u{200D}'
        )
        || ('\u{0660}'..='\u{0669}').contains(&ch)
        || ('\u{06F0}'..='\u{06F9}').contains(&ch)
        || ch.is_ascii_digit()
}

pub(super) fn is_tashkeel(ch: char) -> bool {
    matches!(
        ch,
        '\u{064B}'..='\u{065F}'
            | '\u{0670}'
            | '\u{06DC}'
            | '\u{06DF}'..='\u{06E4}'
            | '\u{06E7}'
            | '\u{06E8}'
            | '\u{06EA}'..='\u{06ED}'
            | '\u{08F0}'..='\u{08F2}'
    )
}

/// Word-by-word Uthmani text writes open tanween as fathatan/dammatan + `U+06ED` or
/// kasratan + `U+06E2`; every other use of these two marks is an iqlab meem.
pub(super) fn is_open_tanween_mark(prev: char, mark: char) -> bool {
    matches!(
        (prev, mark),
        ('\u{064B}' | '\u{064C}', '\u{06ED}') | ('\u{064D}', '\u{06E2}')
    )
}

pub(super) fn is_tafkhim_letter(ch: char) -> bool {
    matches!(ch, 'خ' | 'ص' | 'ض' | 'غ' | 'ط' | 'ق' | 'ظ' | 'ر')
}

pub(super) fn is_qalqalah_letter(ch: char) -> bool {
    matches!(ch, 'ق' | 'ط' | 'ب' | 'ج' | 'د')
}

pub(super) fn is_sun_letter(ch: char) -> bool {
    matches!(
        ch,
        'ت' | 'ث' | 'د' | 'ذ' | 'ر' | 'ز' | 'س' | 'ش' | 'ص' | 'ض' | 'ط' | 'ظ' | 'ل' | 'ن'
    )
}

pub(super) fn is_idgham_ghunnah_letter(ch: char) -> bool {
    matches!(ch, 'ي' | 'ن' | 'م' | 'و')
}

pub(super) fn is_ikhfa_letter(ch: char) -> bool {
    matches!(
        ch,
        'ت' | 'ث' | 'ج' | 'د' | 'ذ' | 'ز' | 'س' | 'ش' | 'ص' | 'ض' | 'ط' | 'ظ' | 'ف' | 'ق' | 'ك'
    )
}
