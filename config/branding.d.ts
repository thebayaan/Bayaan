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

/** Upstream Branding interface (RFC-007). All forks must satisfy this shape. */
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
