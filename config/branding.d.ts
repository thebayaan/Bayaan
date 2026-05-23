/**
 * Qariah v2 — Branding type declarations.
 *
 * Extends upstream's `Branding` interface (RFC-007, merge ebf37ea) with
 * Qariah-specific fields. Upstream's flat shape (appName, appSlug, urlScheme,
 * bundleId, supportUrl, termsUrl, privacyUrl, shareBaseUrl, emailProductName,
 * catalog) is preserved verbatim so PR #237's call-site changes drop in cleanly
 * once merged. Everything else (urls.home, urls.github, theme, assets,
 * analytics, auth, shareWatermark, storageKeyPrefix, associatedDomain) is a
 * Qariah-only extension.
 *
 * Values live in `branding.js` (CJS, runtime-loadable from app.config.ts).
 * This file gives TypeScript callers literal-narrow types.
 */

/** Catalog source config (upstream RFC-007 shape, with Qariah `liveUrl` extension). */
export interface BrandingCatalogConfig {
  /** Where the active catalog comes from at runtime. */
  source: 'bundled' | 'remote';
  /** Path to bundled JSON catalog file; undefined = use data/reciters-fallback.json. */
  fallbackPath?: string;
  /** Qariah extension: live-update URL when source = 'remote'. */
  liveUrl?: string;
}

/**
 * Identifier for a Listen-tab home row.
 *
 * Each id corresponds to a section rendered by `components/RecitersView.tsx`.
 * Forks select which rows to show and in what order by listing ids in
 * `Branding.homeRowConfig`. Unknown ids are ignored (forward-compat for forks
 * that haven't been updated when a new row is added upstream).
 *
 * Qariah extends the upstream base set (12 ids, PR #260) with 8 fork-only ids
 * covering its curated catalog surfaces.
 */
export type HomeRowId =
  // Upstream base 12 (PR #260)
  | 'continue-listening'
  | 'new-to-quran'
  | 'favorites'
  | 'featured'
  | 'adhkar'
  | 'follow-along'
  | 'playlists'
  | 'exclusives'
  | 'tajweed'
  | 'memorization'
  | 'rewayat'
  | 'collection'
  // Qariah extensions — additive only; Qariah relabels 'rewayat' in the title
  // string rather than introducing a separate id.
  | 'country'
  | 'translations'
  | 'honored'
  | 'paradise'
  | 'newly-added'
  | 'full-recording'
  | 'trending'
  | 'most-played';

/** Per-row toggle for the Listen-tab home rows. */
export interface HomeRow {
  id: HomeRowId;
  /** Whether this row renders. Rows whose data is empty still self-hide. */
  enabled: boolean;
}

/** App identity values that vary across forks. */
export interface Branding {
  appName: string;
  appSlug: string;
  urlScheme: string;
  bundleId: {ios: string; android: string};
  supportUrl: string;
  termsUrl: string;
  privacyUrl: string;
  shareBaseUrl: string;
  emailProductName: string;
  catalog: BrandingCatalogConfig;
  /**
   * Order + visibility of Listen-tab home rows.
   *
   * Optional — when undefined, RecitersView falls back to the built-in
   * default order (preserving today's Bayaan behavior verbatim). Forks
   * override by declaring their own array. Order in the array == render
   * order. Empty-data rows self-hide regardless of `enabled`.
   *
   * @example
   * homeRowConfig: [
   *   { id: 'continue-listening', enabled: true },
   *   { id: 'favorites', enabled: true },
   *   { id: 'featured', enabled: true },
   * ]
   */
  homeRowConfig?: HomeRow[];
}

/** Qariah-specific extensions on top of upstream's Branding interface. */
export interface QariahBranding extends Branding {
  appName: 'Qariah';
  appSlug: 'qariah';
  urlScheme: 'qariah';
  bundleId: {ios: 'com.qariah.app'; android: 'com.qariah.app'};

  /** Universal-link host. Set when DNS + apple-app-site-association are wired. */
  associatedDomain: string | undefined;

  /** Extra URLs beyond upstream's flat support/terms/privacy/share fields. */
  urls: {
    readonly home: string;
    readonly github: string;
  };

  /** Watermark text shown on share cards ("made with <watermark>"). */
  shareWatermark: string;

  /** AsyncStorage key prefix for user-data keys. */
  storageKeyPrefix: string;

  theme: {
    readonly defaultPrimaryColor: string;
  };

  assets: {
    readonly appIcon: {
      readonly iosLegacy: string;
      readonly ios: {
        readonly dark: string;
        readonly light: string;
        readonly tinted: string;
      };
      readonly androidAdaptive: {
        readonly foregroundImage: string;
        readonly backgroundColor: string;
      };
      readonly androidNotification: string;
    };
    readonly splash: {
      readonly image: string;
      readonly imageDark: string;
      readonly backgroundColor: string;
      readonly backgroundColorDark: string;
    };
  };

  analytics: {
    readonly posthogApiKeyEnvVar: string;
  };

  /** Sprint 8 — pre-aggregated stats served as static JSON from R2. */
  stats: {
    readonly topRecitersUrl: string;
  };

  /**
   * Sprint 16 RFC-010 (drafted upstream as a Branding field; lives on
   * QariahBranding while the upstream RFC is in review). Points at a small
   * JSON containing `{version: number, url?: string}` — version is a
   * monotonically incrementing counter (catalog mutations), url is an
   * immutable per-version snapshot. Polled on cold-start + AppState
   * 'active'; triggers a catalog refetch when server > last-seen.
   */
  catalogVersionEndpoint?: string;

  /**
   * Sprint 23 RFC-011 (drafted upstream as a `Branding` field via
   * doc-PR thebayaan/Bayaan#264; lives on QariahBranding while the
   * upstream code-PR is in review). Maximum number of recent reading
   * positions the Surahs-tab "Continue Reading" hero shows. `1` (or
   * omitted) preserves Bayaan's single-card behavior; values > 1 render
   * a horizontal carousel of the last N stopping points. Clamped to
   * [1, 10] at read time. Lifts to upstream `Branding` once the
   * RFC-011 code-PR merges, retiring this fork-only declaration.
   */
  continueReadingHistorySize?: number;

  auth: {
    readonly enabled: boolean;
    readonly provider: 'qf';
    readonly qfOAuthBaseUrl: string;
    readonly qfApiBaseUrl: string;
    readonly qfClientIdEnvVar: string;
    readonly qfClientSecretEnvVar: string;
    readonly scopes: readonly string[];
  };
}

declare const branding: QariahBranding;
export default branding;
