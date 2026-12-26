//! Unicode normalization forms.

use unicode_normalization::UnicodeNormalization;

// ── Unicode Normalization Helpers (shared with `bayaan-db`) ─────────────────

/// Returns the Unicode NFC (Canonical Decomposition followed by Canonical Composition)
/// form of `input`, matching JavaScript `String.prototype.normalize('NFC')`.
pub fn unicode_nfc(input: &str) -> String {
    input.nfc().collect()
}

/// Returns the Unicode NFKC (Compatibility Decomposition followed by Canonical Composition)
/// form of `input`, matching JavaScript `String.prototype.normalize('NFKC')`.
pub fn unicode_nfkc(input: &str) -> String {
    input.nfkc().collect()
}

/// Returns the Unicode NFD (Canonical Decomposition) form of `input`, matching
/// JavaScript `String.prototype.normalize('NFD')`.
pub fn unicode_nfd(input: &str) -> String {
    input.nfd().collect()
}
