//! Privacy and analytics consent policy and app lifecycle event tracking.

use serde::{Deserialize, Serialize};

// ── Privacy, Analytics & Telemetry Rules (`analyticsConsentStore.ts`, `AnalyticsService.ts`, `_layout.tsx`) ──

pub const ANALYTICS_CONSENT_STORAGE_KEY: &str = "analytics-consent-store";

/// PostHog opt-out model default once persisted preferences have hydrated (`analyticsConsentStore.ts:20`).
pub const ANALYTICS_OPT_OUT_DEFAULT: bool = true;

pub const POSTHOG_HOST: &str = "https://us.i.posthog.com";
pub const POSTHOG_FLUSH_AT: u32 = 20;
pub const POSTHOG_FLUSH_INTERVAL_MS: u64 = 30_000;
pub const POSTHOG_SUPER_PROPERTY_PLATFORM: &str = "mobile";

pub const SENTRY_TRACES_SAMPLE_RATE: f64 = 0.2;
pub const SENTRY_AUTO_SESSION_TRACKING: bool = true;

/// Maximum per-session ErrorBoundary retries before instructing the user to relaunch (`ErrorBoundary.tsx`).
pub const ERROR_BOUNDARY_MAX_SESSION_RETRIES: u32 = 2;

/// Pure-Rust privacy/analytics consent policy state machine implementing:
/// - PostHog opt-out default (`analyticsEnabled = true` after hydration unless user opted out)
/// - Pre-hydration fail-closed gate (zero events or `identify()` emitted before persisted consent loads)
/// - Sentry post-hydration fail-closed gate (respects build flag + hydrated user consent)
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnalyticsConsentPolicy {
    /// Compile/build-time killswitch (`EXPO_PUBLIC_ANALYTICS_ENABLED !== 'false'`).
    pub build_analytics_enabled: bool,
    /// Whether persisted user consent has finished hydrating from local storage.
    pub has_hydrated: bool,
    /// User toggle (`Settings -> Privacy -> Share anonymous usage data`), opt-out default `true`.
    pub user_analytics_enabled: bool,
    /// Whether the native PostHog client instance has been attached.
    pub posthog_attached: bool,
}

impl AnalyticsConsentPolicy {
    /// Cold-launch state before persisted consent loads (fail-closed until [`Self::hydrate`]).
    pub const fn new_cold_launch(build_analytics_enabled: bool) -> Self {
        Self {
            build_analytics_enabled,
            has_hydrated: false,
            user_analytics_enabled: ANALYTICS_OPT_OUT_DEFAULT,
            posthog_attached: false,
        }
    }

    /// Completes hydration with the persisted user preference (`None` -> opt-out default `true`).
    pub fn hydrate(&mut self, persisted_analytics_enabled: Option<bool>) {
        self.user_analytics_enabled =
            persisted_analytics_enabled.unwrap_or(ANALYTICS_OPT_OUT_DEFAULT);
        self.has_hydrated = true;
    }

    /// Updates user consent from `Settings -> Privacy -> Share anonymous usage data`.
    pub fn set_user_analytics_enabled(&mut self, enabled: bool) {
        self.user_analytics_enabled = enabled;
    }

    /// Marks the native PostHog client as attached/detached.
    pub fn set_posthog_attached(&mut self, attached: bool) {
        self.posthog_attached = attached;
    }

    /// Mirrors `AnalyticsService.ts::isConsentGranted`: returns `false` strictly while
    /// `!has_hydrated`, then returns `user_analytics_enabled` (default `true` unless opted out).
    pub const fn is_consent_granted(&self) -> bool {
        self.has_hydrated && self.user_analytics_enabled
    }

    /// Whether PostHog `capture()` and `identify()` calls are permitted to transmit now.
    pub const fn can_capture_posthog(&self) -> bool {
        self.build_analytics_enabled && self.is_consent_granted() && self.posthog_attached
    }

    /// Mirrors `AnalyticsService.ts::isReadyToCapture`:
    /// - `false` while un-hydrated (holds queued widget completions)
    /// - `true` immediately once hydrated when build analytics are disabled or user opted out
    ///   (events are dropped by design so the queue can drain)
    /// - otherwise requires `posthog_attached`.
    pub const fn is_ready_to_capture(&self) -> bool {
        if !self.has_hydrated {
            return false;
        }
        if !self.build_analytics_enabled || !self.user_analytics_enabled {
            return true;
        }
        self.posthog_attached
    }

    /// Post-hydration fail-closed gate for Sentry telemetry/crash reporting.
    pub const fn is_sentry_enabled(&self) -> bool {
        self.build_analytics_enabled && self.is_consent_granted()
    }
}

/// Formats canonical Sentry release tag `${appId}@${semanticVersion}+${buildNumber}` (`app/_layout.tsx`).
pub fn sentry_release_tag(app_id: &str, semantic_version: &str, build_number: &str) -> String {
    format!("{app_id}@{semantic_version}+{build_number}")
}

/// Native app lifecycle state for `app_opened` / `app_backgrounded` analytics gating
/// (`services/analytics/AnalyticsService.ts:77,341-383`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AppLifecycleState {
    Active,
    Inactive,
    Background,
}

/// Emitted analytics lifecycle event.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AnalyticsLifecycleEvent {
    AppOpened,
    AppBackgrounded,
}

/// Pure state machine matching `AnalyticsService.ts` lifecycle tracking:
/// - Headless background launch (e.g. CarPlay) does NOT emit `app_opened` on mount.
/// - Transient iOS `inactive` states emit nothing.
/// - Only transitions into `background` emit `app_backgrounded` (once per background cycle).
/// - Returning to `active` after a real `background` emits `app_opened`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AnalyticsLifecycleTracker {
    backgrounded: bool,
}

impl AnalyticsLifecycleTracker {
    pub const fn new(initial_state: AppLifecycleState) -> Self {
        Self {
            backgrounded: matches!(initial_state, AppLifecycleState::Background),
        }
    }

    /// Evaluates mount-time `app_opened` (`trackAppOpenedOnMount`).
    pub fn on_mount(
        &mut self,
        current_state: AppLifecycleState,
    ) -> Option<AnalyticsLifecycleEvent> {
        if matches!(current_state, AppLifecycleState::Background) {
            self.backgrounded = true;
            return None;
        }
        self.backgrounded = false;
        Some(AnalyticsLifecycleEvent::AppOpened)
    }

    /// Evaluates an OS lifecycle transition (`handleAppStateChange`).
    pub fn on_state_change(
        &mut self,
        next_state: AppLifecycleState,
    ) -> Option<AnalyticsLifecycleEvent> {
        match next_state {
            AppLifecycleState::Background => {
                if self.backgrounded {
                    None
                } else {
                    self.backgrounded = true;
                    Some(AnalyticsLifecycleEvent::AppBackgrounded)
                }
            }
            AppLifecycleState::Active if self.backgrounded => {
                self.backgrounded = false;
                Some(AnalyticsLifecycleEvent::AppOpened)
            }
            AppLifecycleState::Active | AppLifecycleState::Inactive => None,
        }
    }
}
