//! Changelog release models, summaries and missed-release lookup.

use super::{CHANGELOG_RELEASES_JSON, parse_normalized_semver};
use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};

// ── Changelog: 5 Releases (`v2.3`..`v1.3`) from `data/changelog.json` ──

pub const CHANGELOG_RELEASE_COUNT: usize = 5;

/// Pinned SHA-256 digest of authoritative `origin/develop/data/changelog.json`.
pub const CHANGELOG_JSON_SHA256: &str =
    "806f36b2d55a29ebb604a60459915cbbedd314aa6bff0bbae49b19e7c129ed26";

/// Whether `fullChangelog.technical` is rendered in Settings -> What's New (`ChangelogContent.tsx`).
pub const CHANGELOG_RENDERS_TECHNICAL_SECTION: bool = false;

/// Display section descriptors rendered in Settings -> What's New (`features`, `improvements`, `fixes`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ChangelogSectionDisplaySpec {
    pub key: &'static str,
    pub icon: &'static str,
    pub i18n_key: &'static str,
}

pub const CHANGELOG_DISPLAY_SECTIONS: [ChangelogSectionDisplaySpec; 3] = [
    ChangelogSectionDisplaySpec {
        key: "features",
        icon: "✨",
        i18n_key: "settings:changelog.features",
    },
    ChangelogSectionDisplaySpec {
        key: "improvements",
        icon: "⚡",
        i18n_key: "settings:changelog.improvements",
    },
    ChangelogSectionDisplaySpec {
        key: "fixes",
        icon: "🔧",
        i18n_key: "settings:changelog.fixes",
    },
];

/// Static O(1) summary metadata for each of the 5 releases in `data/changelog.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ChangelogReleaseSummary {
    pub version: &'static str,
    pub release_date: &'static str,
    pub title: &'static str,
    pub highlight_count: usize,
    pub has_full_changelog: bool,
}

pub const CHANGELOG_RELEASE_SUMMARIES: [ChangelogReleaseSummary; CHANGELOG_RELEASE_COUNT] = [
    ChangelogReleaseSummary {
        version: "2.3",
        release_date: "2026-10-18",
        title: "Wherever You Are",
        highlight_count: 7,
        has_full_changelog: true,
    },
    ChangelogReleaseSummary {
        version: "2.2",
        release_date: "2026-04-22",
        title: "A More Personal Mushaf",
        highlight_count: 5,
        has_full_changelog: true,
    },
    ChangelogReleaseSummary {
        version: "2.1",
        release_date: "2026-03-11",
        title: "Deeper Understanding",
        highlight_count: 4,
        has_full_changelog: false,
    },
    ChangelogReleaseSummary {
        version: "2.0",
        release_date: "2026-02-18",
        title: "A New Chapter",
        highlight_count: 6,
        has_full_changelog: true,
    },
    ChangelogReleaseSummary {
        version: "1.3",
        release_date: "2026-01-13",
        title: "Offline Mode, Playlists & More!",
        highlight_count: 3,
        has_full_changelog: true,
    },
];

/// One highlight card inside a changelog release entry.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChangelogHighlight {
    pub title: String,
    pub description: String,
    pub icon: String,
}

/// Detailed section lists inside `fullChangelog` (`data/changelog.json`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct FullChangelogDetails {
    #[serde(default)]
    pub features: Vec<String>,
    #[serde(default)]
    pub improvements: Vec<String>,
    #[serde(default)]
    pub fixes: Vec<String>,
    #[serde(default)]
    pub technical: Vec<String>,
}

/// One full changelog release entry parsed from [`CHANGELOG_RELEASES_JSON`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChangelogRelease {
    pub version: String,
    #[serde(rename = "releaseDate")]
    pub release_date: String,
    pub title: String,
    #[serde(default)]
    pub highlights: Vec<ChangelogHighlight>,
    #[serde(rename = "fullChangelog", default)]
    pub full_changelog: Option<FullChangelogDetails>,
}

/// Parses and returns all 5 canonical changelog releases (`v2.3`..`v1.3`) from [`CHANGELOG_RELEASES_JSON`].
pub fn changelog_releases() -> BayaanResult<Vec<ChangelogRelease>> {
    serde_json::from_str(CHANGELOG_RELEASES_JSON).map_err(|err| BayaanError::SerializationError {
        message: format!("failed to parse embedded changelog.json: {err}"),
    })
}

/// Returns the latest changelog release rendered by `Settings -> What's New` (`v2.3` "Wherever You Are").
pub fn latest_changelog_release() -> BayaanResult<ChangelogRelease> {
    let mut releases = changelog_releases()?;
    releases
        .drain(..)
        .next()
        .ok_or_else(|| BayaanError::NotFound {
            entity: "changelog_release".to_owned(),
            key: "latest".to_owned(),
        })
}

/// Returns all changelog entries with `last_seen < entry.version <= current_version`, sorted newest first
/// (`utils/versionUtils.ts::getMissedChangelogs`).
pub fn missed_changelog_releases(
    last_seen_version: Option<&str>,
    current_version: &str,
) -> BayaanResult<Vec<ChangelogRelease>> {
    let releases = changelog_releases()?;
    let Some(curr_ver) = parse_normalized_semver(current_version) else {
        return Ok(Vec::new());
    };
    let last_ver = last_seen_version
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .and_then(parse_normalized_semver);

    let mut filtered: Vec<ChangelogRelease> = releases
        .into_iter()
        .filter(|entry| {
            let Some(entry_ver) = parse_normalized_semver(&entry.version) else {
                return false;
            };
            match last_ver {
                Some(last) => entry_ver > last && entry_ver <= curr_ver,
                None => entry_ver <= curr_ver,
            }
        })
        .collect();

    filtered.sort_by(|a, b| {
        let va = parse_normalized_semver(&a.version);
        let vb = parse_normalized_semver(&b.version);
        vb.cmp(&va)
    });
    Ok(filtered)
}
