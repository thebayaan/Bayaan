/**
 * Qariah v2 — Branding configuration.
 *
 * Single source of truth for every brand-specific string, URL, and asset path.
 * The branding-conformance CI workflow (.github/workflows/branding-conformance.yml)
 * fails the build if hardcoded "Bayaan" or "thebayaan.com" reappears anywhere
 * outside this file (or the explicit allowlist).
 *
 * The long-term goal is for Bayaan upstream to read its own branding from a
 * compatible config layer, at which point Qariah's only delta is the values in
 * this file. Refactors that turn hardcoded Bayaan strings into config-driven
 * reads should be PR'd upstream — see CONTRIBUTING-QARIAH.md.
 */

export const branding = {
  /** Display name shown in the app, app stores, and lock-screen metadata. */
  appName: 'Qariah',

  /** App / package identity. Used in the manifest, OAuth client config, etc. */
  bundleId: {
    ios: 'com.qariah.app',
    android: 'com.qariah.app',
  },

  /** External-facing URLs (settings → about, links from the app, etc.). */
  urls: {
    home: 'https://qariah.app',
    support: 'https://qariah.app/support',
    privacy: 'https://qariah.app/privacy',
    terms: 'https://qariah.app/terms',
    github: 'https://github.com/omar-zarka/qariah-v2',
  },

  /** Theme / palette defaults. Theme picker still works the same; this just sets defaults. */
  theme: {
    /** Default primary accent on first launch. Theme picker can override. */
    defaultPrimaryColor: 'Indigo',
  },

  /** Asset paths. App icons, splash screens, etc. live under assets/branding/. */
  assets: {
    appIcon: './assets/branding/qariah-icon.png',
    splashScreen: './assets/branding/qariah-splash.png',
  },

  /**
   * Catalog source. Bayaan's `services/dataService.ts` uses these to fetch
   * the reciter catalog at runtime, with a bundled fallback for offline /
   * first-launch resilience.
   */
  catalog: {
    /** Live catalog URL (versioned for cache busting). Hosted on Qariah's object storage. */
    liveUrl: 'https://qariahaudio.s3.wasabisys.com/catalog/catalog-v1.json',
    /** Bundled-fallback path inside the app binary. Refreshed on every release. */
    bundledFallback: './assets/data/catalog.json',
  },

  /** Analytics. Qariah has its own PostHog project; key is injected via env. */
  analytics: {
    posthogApiKeyEnvVar: 'EXPO_PUBLIC_POSTHOG_API_KEY',
  },

  /** Auth. Qariah uses QF OAuth as IdP. Credentials injected via env / secure storage. */
  auth: {
    enabled: true,
    provider: 'qf',
    qfOAuthBaseUrl: 'https://oauth2.quran.foundation',
    qfApiBaseUrl: 'https://apis.quran.foundation',
    /** OAuth client_id is injected from secure environment, never committed. */
    qfClientIdEnvVar: 'EXPO_PUBLIC_QF_CLIENT_ID',
    qfClientSecretEnvVar: 'QF_CLIENT_SECRET', // server-side only or PKCE
    scopes: [
      'openid',
      'offline_access',
      'user',
      'collection',
      'content',
      'post.read',
      'comment.read',
    ],
  },
} as const;

export type Branding = typeof branding;
