//! Localized number, digit, decimal, and audio duration formatting.
//!
//! Applies CLDR digit localization (`latn`, `arab`, `arabext`, `beng`, `deva`),
//! localized group/decimal separators (including French NBSP `\u{00A0}`), and
//! South Asian lakh/crore secondary grouping (`12,34,567`) for `bn`, `hi`,
//! `ml`, and `ta`.

use bayaan_models::{LanguageCode, NumberingSystem};

use crate::registry::language_config;

/// Replaces ASCII digits `'0'..='9'` in `text` with the active numbering
/// system's localized digits (`arab`, `arabext`, `beng`, `deva`), leaving
/// `latn` languages and all non-digit characters untouched.
pub fn localize_digits(lang: LanguageCode, text: &str) -> String {
    let numbering = language_config(lang).numbering_system;
    if numbering == NumberingSystem::Latn {
        return text.to_owned();
    }

    let zero_cp = numbering.digit_zero() as u32;
    let mut out = String::with_capacity(text.len() * 2);
    for ch in text.chars() {
        if ch.is_ascii_digit() {
            let offset = u32::from((ch as u8) - b'0');
            let localized = char::from_u32(zero_cp + offset).unwrap_or(ch);
            out.push(localized);
        } else {
            out.push(ch);
        }
    }
    out
}

/// Formats a signed integer with locale-appropriate digit grouping and digits.
///
/// - Rightmost group is always 3 digits.
/// - Higher groups use `secondary_group_size` (`2` for South Asian lakh/crore
///   in `bn`, `hi`, `ml`, `ta`; `3` elsewhere).
/// - Negative values are prefixed with `'-'` and handle `i64::MIN` safely.
pub fn format_number(lang: LanguageCode, n: i64) -> String {
    let config = language_config(lang);
    let abs_digits = n.unsigned_abs().to_string();
    let grouped = group_ascii_digits(
        &abs_digits,
        config.group_separator,
        usize::from(config.secondary_group_size),
    );

    let signed = if n < 0 {
        format!("-{grouped}")
    } else {
        grouped
    };
    localize_digits(lang, &signed)
}

/// Formats a floating-point value with `decimals` fractional digits, localized
/// group and decimal separators, and localized digits.
///
/// Non-finite values (`NaN`, `±inf`) are returned safely without panicking.
pub fn format_decimal(lang: LanguageCode, value: f64, decimals: usize) -> String {
    if !value.is_finite() {
        return value.to_string();
    }

    let config = language_config(lang);
    let negative = value.is_sign_negative() && value != 0.0;
    let formatted = format!("{:.*}", decimals, value.abs());

    let body = match formatted.split_once('.') {
        Some((int_part, frac_part)) => {
            let grouped = group_ascii_digits(
                int_part,
                config.group_separator,
                usize::from(config.secondary_group_size),
            );
            format!("{grouped}{}{frac_part}", config.decimal_separator)
        }
        None => group_ascii_digits(
            &formatted,
            config.group_separator,
            usize::from(config.secondary_group_size),
        ),
    };

    let signed = if negative { format!("-{body}") } else { body };
    localize_digits(lang, &signed)
}

/// Formats an audio duration in seconds as `M:SS` (under 1 hour) or `H:MM:SS`
/// (1 hour and above), with digits localized for `lang`.
pub fn format_duration(lang: LanguageCode, seconds: u64) -> String {
    let hours = seconds / 3600;
    let minutes = (seconds % 3600) / 60;
    let secs = seconds % 60;

    let raw = if hours > 0 {
        format!("{hours}:{minutes:02}:{secs:02}")
    } else {
        format!("{minutes}:{secs:02}")
    };
    localize_digits(lang, &raw)
}

fn group_ascii_digits(digits: &str, separator: &str, secondary_group: usize) -> String {
    let len = digits.len();
    if len <= 3 || separator.is_empty() || secondary_group == 0 {
        return digits.to_owned();
    }

    let head_len = len - 3;
    let head = &digits[..head_len];
    let tail = &digits[head_len..];

    let mut out = String::with_capacity(len + (len / secondary_group + 1) * separator.len());
    let first_chunk = match head_len % secondary_group {
        0 => secondary_group,
        rem => rem,
    };

    out.push_str(&head[..first_chunk]);
    let mut pos = first_chunk;
    while pos < head_len {
        out.push_str(separator);
        out.push_str(&head[pos..pos + secondary_group]);
        pos += secondary_group;
    }
    out.push_str(separator);
    out.push_str(tail);
    out
}
