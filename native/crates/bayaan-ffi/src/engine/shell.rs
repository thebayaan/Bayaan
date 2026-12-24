//! Tabs, sheets and deep links.

use bayaan_content::widget_car_planner::{
    HIFZ_TAB_ENABLED, PRIMARY_TABS, REGISTERED_SHEETS, build_deep_link_url,
    build_universal_link_url, classify_sheet_id, is_forbidden_shell_route, parse_deep_link,
    parse_deep_link_with_context, rewrite_warm_native_intent,
};
use bayaan_models::BayaanError;

use crate::engine::BayaanEngine;
use crate::types::{
    FfiDeepLinkRoute, FfiParsedDeepLink, FfiPrimaryTabSpec, FfiRegisteredSheetSpec,
    FfiSheetClassification,
};

#[uniffi::export]
impl BayaanEngine {
    // ════════════════════════════════════════════════════════════════════════
    // M9: Shell Contract (5 Tabs, 32 Sheets) & Canonical Deep-Link Router
    // ════════════════════════════════════════════════════════════════════════

    /// Returns all 5 canonical primary shell tabs (NO Hifz tab, NO Khatmah tab).
    pub fn shell_primary_tabs(&self) -> Vec<FfiPrimaryTabSpec> {
        PRIMARY_TABS.iter().map(Into::into).collect()
    }

    /// Authoritative invariant from `origin/develop`: the Hifz tab is disabled (`false`).
    pub fn shell_hifz_tab_enabled(&self) -> bool {
        HIFZ_TAB_ENABLED
    }

    /// Returns `true` when `path` references a disabled/removed route (`hifz`, `khatmah`, `khatma`).
    pub fn shell_is_forbidden_route(&self, path: String) -> bool {
        is_forbidden_shell_route(&path)
    }

    /// Returns all 32 registered modal sheets (`components/sheets/sheets.tsx`).
    pub fn shell_registered_sheets(&self) -> Vec<FfiRegisteredSheetSpec> {
        REGISTERED_SHEETS.iter().map(Into::into).collect()
    }

    /// Classifies `wire_id` as Registered, Retired (with replacement), or Unknown.
    pub fn shell_classify_sheet_id(&self, wire_id: String) -> FfiSheetClassification {
        classify_sheet_id(&wire_id).into()
    }

    /// Parses a deep link, universal link, ShareExtension handoff, or widget action URI
    /// using cold-launch semantics (`is_initial = true`).
    pub fn parse_deep_link(&self, raw_url: String) -> Result<FfiParsedDeepLink, BayaanError> {
        Ok(parse_deep_link(&raw_url)?.into())
    }

    /// Parses a deep link or universal link with explicit cold/warm launch context
    /// (`app/+native-intent.tsx` rewrites apply when `is_initial == false`).
    pub fn parse_deep_link_with_context(
        &self,
        raw_url: String,
        is_initial: bool,
    ) -> Result<FfiParsedDeepLink, BayaanError> {
        Ok(parse_deep_link_with_context(&raw_url, is_initial)?.into())
    }

    /// Applies the exact `app/+native-intent.tsx` warm-link rewrite (`mushaf?page=N` -> `mushaf/N`).
    pub fn rewrite_warm_native_intent(&self, path: String, is_initial: bool) -> String {
        rewrite_warm_native_intent(&path, is_initial)
    }

    /// Builds the canonical `bayaan://...` deep-link URL for `route`.
    pub fn build_deep_link_url(&self, route: FfiDeepLinkRoute) -> String {
        build_deep_link_url(&route.into())
    }

    /// Builds the canonical `https://app.thebayaan.com/...` Universal Link for shareable routes.
    pub fn build_universal_link_url(&self, route: FfiDeepLinkRoute) -> Option<String> {
        build_universal_link_url(&route.into())
    }
}
