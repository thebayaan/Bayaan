//! Portable M8 Settings, Credits, Changelog, WhatsNewOnboarding, External Links,
//! iPad Split-View Navigation, and Privacy/Analytics Metadata (single source of truth for iOS & Android).
//!
//! Mirrors `origin/develop@e7495f2e` verbatim:
//! - 6 Credits sections / 26 items (`app/(tabs)/(d.settings)/credits.tsx`)
//! - 5 Changelog releases `v2.3`..`v1.3` (`data/changelog.json`, pinned by SHA-256)
//! - 21 `WhatsNewOnboarding` pages (`14` first-launch + `7` update-only, `data/onboardingPages.ts`)
//!   with exact semver gating (`utils/versionUtils.ts`)
//! - 6 External Links (`components/settings/settingsItems.ts`, `config/branding.js`, `utils/reviewUtils.ts`)
//! - Privacy & Analytics consent state machine (PostHog opt-out default post-hydration,
//!   pre-hydration fail-closed, Sentry post-hydration fail-closed)
//! - iPad Split-View navigation state machine (`SETTINGS_SPLIT_MIN_WIDTH = 900`, `340pt` list, `640pt` cap)
//! - About screen feature & coming-soon section keys (`app/(tabs)/(d.settings)/about.tsx`)

#[path = "settings_metadata/analytics.rs"]
mod analytics;
#[path = "settings_metadata/changelog.rs"]
mod changelog;
#[path = "settings_metadata/changelog_data.rs"]
mod changelog_data;
#[path = "settings_metadata/credits.rs"]
mod credits;
#[path = "settings_metadata/layout.rs"]
mod layout;
#[path = "settings_metadata/links.rs"]
mod links;
#[path = "settings_metadata/whats_new.rs"]
mod whats_new;

pub use analytics::*;
pub use changelog::*;
pub use changelog_data::*;
pub use credits::*;
pub use layout::*;
pub use links::*;
pub use whats_new::*;
