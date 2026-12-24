//! Wrong-keyboard-layout swapping (Arabic <-> US QWERTY).

/// Maps keystrokes typed on the wrong keyboard layout (Standard Arabic 101 <-> US QWERTY),
/// matching `utils/search/keyboardLayout.ts` `swapKeyboardLayout`.
///
/// Returns `None` when fewer than 3 non-whitespace characters are present, or when the
/// query contains neither or both scripts.
pub fn swap_keyboard_layout(query: &str) -> Option<String> {
    let text = query.trim().to_lowercase();
    let non_ws = text.chars().filter(|c| !c.is_whitespace()).count();
    if non_ws < 3 {
        return None;
    }
    let has_arabic = text.chars().any(|c| matches!(c, '\u{0600}'..='\u{06FF}'));
    let has_latin = text.chars().any(|c| c.is_ascii_alphabetic());
    if has_arabic == has_latin {
        return None;
    }

    let mut out = String::with_capacity(text.len() * 2);
    if has_arabic {
        for ch in text.chars() {
            if let Some(mapped) = arabic_to_latin_key(ch) {
                out.push(mapped);
            } else {
                out.push(ch);
            }
        }
    } else {
        for ch in text.chars() {
            if let Some(mapped) = latin_to_arabic_key(ch) {
                out.push_str(mapped);
            } else {
                out.push(ch);
            }
        }
    }
    Some(out)
}

const fn latin_to_arabic_key(ch: char) -> Option<&'static str> {
    match ch {
        '`' => Some("ذ"),
        'q' => Some("ض"),
        'w' => Some("ص"),
        'e' => Some("ث"),
        'r' => Some("ق"),
        't' => Some("ف"),
        'y' => Some("غ"),
        'u' => Some("ع"),
        'i' => Some("ه"),
        'o' => Some("خ"),
        'p' => Some("ح"),
        '[' => Some("ج"),
        ']' => Some("د"),
        'a' => Some("ش"),
        's' => Some("س"),
        'd' => Some("ي"),
        'f' => Some("ب"),
        'g' => Some("ل"),
        'h' => Some("ا"),
        'j' => Some("ت"),
        'k' => Some("ن"),
        'l' => Some("م"),
        ';' => Some("ك"),
        '\'' => Some("ط"),
        'z' => Some("ئ"),
        'x' => Some("ء"),
        'c' => Some("ؤ"),
        'v' => Some("ر"),
        'b' => Some("لا"),
        'n' => Some("ى"),
        'm' => Some("ة"),
        ',' => Some("و"),
        '.' => Some("ز"),
        '/' => Some("ظ"),
        _ => None,
    }
}

const fn arabic_to_latin_key(ch: char) -> Option<char> {
    match ch {
        'ذ' => Some('`'),
        'ض' => Some('q'),
        'ص' => Some('w'),
        'ث' => Some('e'),
        'ق' => Some('r'),
        'ف' => Some('t'),
        'غ' => Some('y'),
        'ع' => Some('u'),
        'ه' => Some('i'),
        'خ' => Some('o'),
        'ح' => Some('p'),
        'ج' => Some('['),
        'د' => Some(']'),
        'ش' => Some('a'),
        'س' => Some('s'),
        'ي' => Some('d'),
        'ب' => Some('f'),
        'ل' => Some('g'),
        'ا' => Some('h'),
        'ت' => Some('j'),
        'ن' => Some('k'),
        'م' => Some('l'),
        'ك' => Some(';'),
        'ط' => Some('\''),
        'ئ' => Some('z'),
        'ء' => Some('x'),
        'ؤ' => Some('c'),
        'ر' => Some('v'),
        'ى' => Some('n'),
        'ة' => Some('m'),
        'و' => Some(','),
        'ز' => Some('.'),
        'ظ' => Some('/'),
        _ => None,
    }
}
