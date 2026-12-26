//! Data version, fingerprint and bundled audio constants, with the fingerprint,
//! bundled audio and illustration lookup helpers.

use bayaan_models::{BayaanError, BayaanResult};
use sha2::{Digest, Sha256};

use super::*;

// ── Version, Fingerprint & Bundled Asset Constants ──────────────────────────

/// Canonical `ADHKAR_DATA_VERSION` matching `services/database/adhkarDataVersion.ts`.
pub const ADHKAR_DATA_VERSION: u32 = 9;

/// Exact SHA-256 fingerprint of UTF-8 `data/adhkar.json` for v9
/// (`services/database/__tests__/fixtures/adhkar-data-fingerprints.json["9"]`).
pub const ADHKAR_DATA_SHA256_V9: &str =
    "4e4a564618f2b11aabf89d574329dd71ef7fabaf06f059fb937239097c1c1291";

/// Historical pinned SHA-256 fingerprints across Bayaan Adhkar data versions 5, 6, 8, and 9.
pub const ADHKAR_DATA_FINGERPRINTS: [(u32, &str); 4] = [
    (
        5,
        "bc0598781799ad7d5a055e919990a0da828c8b8ebff8dbf4d3d4cd9b80405677",
    ),
    (
        6,
        "bf75cb5a0ec2ed88d543c3b909b253ff8bedd0eb30f7b3f3eec0df0acab9d3bd",
    ),
    (
        8,
        "0293995e0afbf526cc53be86c54278464b2f81b77797eb204cd8100aa1ad0bb8",
    ),
    (9, ADHKAR_DATA_SHA256_V9),
];

/// Total number of bundled Adhkar MP3 clips (`utils/adhkarAudio.ts`: 406 regular + 19 evening).
pub const BUNDLED_ADHKAR_AUDIO_COUNT: usize = 425;

/// Number of regular numbered MP3 clips (`adhkar_1.mp3` ..= `adhkar_406.mp3`).
pub const BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT: usize = 406;

/// Number of evening-prefixed MP3 clips (`adhkar_evening_*.mp3`).
pub const BUNDLED_ADHKAR_EVENING_AUDIO_COUNT: usize = 19;

/// Number of active `super_category_audio_overrides` entries on `evening-adhkar`.
pub const EVENING_AUDIO_OVERRIDE_COUNT: usize = 13;

/// Number of evening-variant rows (`evening-77`, `78`, `80`, `81`, `89`, `90`).
pub const EVENING_VARIANT_ROW_AUDIO_COUNT: usize = 6;

/// Total bundled dark + light super-category PNG illustrations (29 super-categories x 2 themes).
pub const BUNDLED_ADHKAR_ILLUSTRATION_COUNT: usize = 58;

/// Number of dhikr rows mapped to Digital Khatt Quran passages (`utils/adhkarQuran.ts`).
pub const ADHKAR_QURAN_MAPPED_ROW_COUNT: usize = 55;

/// Session expiry age for non-period Adhkar lists (24 hours in ms).
pub const ADHKAR_SESSION_MAX_AGE_MS: i64 = 86_400_000;

/// All 19 bundled `adhkar_evening_*.mp3` clips in canonical order (`utils/adhkarAudio.ts`).
pub const BUNDLED_EVENING_AUDIO_FILES: [&str; BUNDLED_ADHKAR_EVENING_AUDIO_COUNT] = [
    "adhkar_evening_75.mp3",
    "adhkar_evening_76.mp3",
    "adhkar_evening_77.mp3",
    "adhkar_evening_78.mp3",
    "adhkar_evening_79.mp3",
    "adhkar_evening_80.mp3",
    "adhkar_evening_81.mp3",
    "adhkar_evening_82.mp3",
    "adhkar_evening_83.mp3",
    "adhkar_evening_84.mp3",
    "adhkar_evening_85.mp3",
    "adhkar_evening_86.mp3",
    "adhkar_evening_87.mp3",
    "adhkar_evening_88.mp3",
    "adhkar_evening_89.mp3",
    "adhkar_evening_90.mp3",
    "adhkar_evening_91.mp3",
    "adhkar_evening_92.mp3",
    "adhkar_evening_98.mp3",
];

/// All 13 active `evening-adhkar` `super_category_audio_overrides` (`dhikr_id -> audio_file`).
pub const EVENING_AUDIO_OVERRIDES: [(&str, &str); EVENING_AUDIO_OVERRIDE_COUNT] = [
    ("75", "adhkar_evening_75.mp3"),
    ("76", "adhkar_evening_76.mp3"),
    ("79", "adhkar_evening_79.mp3"),
    ("82", "adhkar_evening_82.mp3"),
    ("83", "adhkar_evening_83.mp3"),
    ("84", "adhkar_evening_84.mp3"),
    ("85", "adhkar_evening_85.mp3"),
    ("86", "adhkar_evening_86.mp3"),
    ("87", "adhkar_evening_87.mp3"),
    ("88", "adhkar_evening_88.mp3"),
    ("91", "adhkar_evening_91.mp3"),
    ("92", "adhkar_evening_92.mp3"),
    ("98", "adhkar_evening_98.mp3"),
];

/// All 6 evening-variant rows carrying native `adhkar_evening_*.mp3` row audio files.
pub const EVENING_VARIANT_ROW_AUDIO_FILES: [(&str, &str); EVENING_VARIANT_ROW_AUDIO_COUNT] = [
    ("evening-77", "adhkar_evening_77.mp3"),
    ("evening-78", "adhkar_evening_78.mp3"),
    ("evening-80", "adhkar_evening_80.mp3"),
    ("evening-81", "adhkar_evening_81.mp3"),
    ("evening-89", "adhkar_evening_89.mp3"),
    ("evening-90", "adhkar_evening_90.mp3"),
];

/// Widget featured morning dhikr IDs (`data/widgets/adhkar-periods.json`).
pub const MORNING_PERIOD_FEATURED_IDS: [&str; 10] =
    ["83", "86", "87", "88", "91", "92", "94", "95", "96", "98"];

/// Widget featured evening dhikr IDs (`data/widgets/adhkar-periods.json`).
pub const EVENING_PERIOD_FEATURED_IDS: [&str; 9] =
    ["83", "86", "87", "88", "91", "92", "96", "97", "98"];

// ── Fingerprint, Bundled Audio, Illustration & Period Helpers ───────────────

/// Computes the lowercase hex SHA-256 fingerprint of UTF-8 `data/adhkar.json`,
/// matching `scripts/adhkar-content/dataFingerprint.ts`.
pub fn adhkar_data_sha256(utf8_json: &str) -> String {
    let digest = Sha256::digest(utf8_json.as_bytes());
    let mut hex = String::with_capacity(digest.len() * 2);
    for byte in digest {
        use std::fmt::Write;
        let _ = write!(&mut hex, "{byte:02x}");
    }
    hex
}

/// Maps a SHA-256 hex digest to its pinned `ADHKAR_DATA_VERSION` (5, 6, 8, or 9), if known.
pub fn adhkar_data_version_for_sha256(sha256_hex: &str) -> Option<u32> {
    ADHKAR_DATA_FINGERPRINTS
        .iter()
        .find_map(|&(ver, fp)| fp.eq_ignore_ascii_case(sha256_hex).then_some(ver))
}

/// Verifies that `utf8_json` matches the exact v9 SHA-256 fingerprint ([`ADHKAR_DATA_SHA256_V9`]).
pub fn verify_adhkar_v9_fingerprint(utf8_json: &str) -> BayaanResult<String> {
    let actual = adhkar_data_sha256(utf8_json);
    if actual.eq_ignore_ascii_case(ADHKAR_DATA_SHA256_V9) {
        Ok(actual)
    } else {
        Err(BayaanError::InvalidArgument {
            message: format!(
                "adhkar.json SHA-256 mismatch: expected v{ADHKAR_DATA_VERSION} '{ADHKAR_DATA_SHA256_V9}', got '{actual}'"
            ),
        })
    }
}

/// Returns `true` if `audio_file` is one of Bayaan's 425 bundled MP3 files
/// (`adhkar_1.mp3..=adhkar_406.mp3` + 19 `adhkar_evening_*.mp3`), matching `utils/adhkarAudio.ts`.
pub fn has_bundled_adhkar_audio(audio_file: &str) -> bool {
    if BUNDLED_EVENING_AUDIO_FILES.contains(&audio_file) {
        return true;
    }
    let Some(rest) = audio_file.strip_prefix("adhkar_") else {
        return false;
    };
    let Some(num_str) = rest.strip_suffix(".mp3") else {
        return false;
    };
    if num_str.is_empty()
        || num_str.starts_with('0')
        || !num_str.bytes().all(|b| b.is_ascii_digit())
    {
        return false;
    }
    num_str
        .parse::<u16>()
        .is_ok_and(|n| (1..=BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT as u16).contains(&n))
}

/// Returns all 425 canonical bundled MP3 filenames (406 numbered + 19 evening)
/// matching `utils/adhkarAudio.ts` `getAllAudioFiles()`.
pub fn all_bundled_adhkar_audio_files() -> Vec<String> {
    let mut files = Vec::with_capacity(BUNDLED_ADHKAR_AUDIO_COUNT);
    for n in 1..=BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT {
        files.push(format!("adhkar_{n}.mp3"));
    }
    for &evening in &BUNDLED_EVENING_AUDIO_FILES {
        files.push(evening.to_owned());
    }
    files
}

/// Returns dark & light illustration keys and asset paths for a canonical super-category ID.
pub fn illustration_set_for_super_category(
    super_category_id: &str,
) -> Option<AdhkarIllustrationSet> {
    let exists = SUPER_CATEGORY_SEEDS
        .iter()
        .any(|s| s.id == super_category_id);
    if !exists {
        return None;
    }
    Some(AdhkarIllustrationSet {
        super_category_id: super_category_id.to_owned(),
        dark_key: format!("{super_category_id}-dark"),
        light_key: format!("{super_category_id}-light"),
        dark_asset_path: format!("assets/images/adhkar/{super_category_id}-dark.png"),
        light_asset_path: format!("assets/images/adhkar/{super_category_id}-light.png"),
    })
}

/// Returns the dark or light illustration key (`"{super_id}-dark"` / `"{super_id}-light"`)
/// for a canonical super-category ID (`constants/adhkarImages.ts`).
pub fn illustration_key_for_super_category(
    super_category_id: &str,
    theme: AdhkarIllustrationTheme,
) -> Option<String> {
    let set = illustration_set_for_super_category(super_category_id)?;
    Some(match theme {
        AdhkarIllustrationTheme::Dark => set.dark_key,
        AdhkarIllustrationTheme::Light => set.light_key,
    })
}

/// Returns all 29 super-category dark/light illustration sets in canonical seed order.
pub fn all_adhkar_illustration_sets() -> Vec<AdhkarIllustrationSet> {
    SUPER_CATEGORY_SEEDS
        .iter()
        .map(|s| AdhkarIllustrationSet {
            super_category_id: s.id.to_owned(),
            dark_key: format!("{}-dark", s.id),
            light_key: format!("{}-light", s.id),
            dark_asset_path: format!("assets/images/adhkar/{}-dark.png", s.id),
            light_asset_path: format!("assets/images/adhkar/{}-light.png", s.id),
        })
        .collect()
}

/// Returns all 58 dark & light illustration keys (29 super-categories x 2 themes).
pub fn all_adhkar_illustration_keys() -> Vec<String> {
    let mut keys = Vec::with_capacity(BUNDLED_ADHKAR_ILLUSTRATION_COUNT);
    for s in &SUPER_CATEGORY_SEEDS {
        keys.push(format!("{}-dark", s.id));
        keys.push(format!("{}-light", s.id));
    }
    keys
}
