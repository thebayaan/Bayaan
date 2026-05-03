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

  /**
   * App / package identity.
   * - `slug` is the Expo project slug (lowercase, no spaces); used internally by EAS.
   * - `scheme` is the URL scheme for deep links (lowercase).
   * - `bundleId` is the iOS bundle id / Android applicationId.
   * - `associatedDomain` is the universal-link host (https). Optional; leaving
   *   it unset disables universal-link registration.
   */
  slug: 'qariah',
  scheme: 'qariah',
  bundleId: {
    ios: 'com.qariah.app',
    android: 'com.qariah.app',
  },
  /** Universal-link host. Set when DNS + apple-app-site-association are wired up. */
  associatedDomain: undefined as string | undefined,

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

  /**
   * Asset paths. Brand-controlled images live under `assets/branding/`.
   * Schemas mirror Expo's `app.config` icon/splash slots so the config can
   * read them directly. Until the design team ships final Qariah artwork,
   * these intentionally point at the inherited Bayaan PNGs copied verbatim
   * into `assets/branding/` — that way the build succeeds end-to-end and
   * only the artwork layer needs swapping later (DIVERGENCE_LEDGER tracks).
   */
  assets: {
    appIcon: {
      /** Square legacy iOS icon (used by the asset catalog as the primary). */
      iosLegacy: './assets/branding/icon.png',
      /** iOS 18+ tinted/dark/light icon variants. */
      ios: {
        dark: './assets/branding/ios-dark.png',
        light: './assets/branding/ios-light.png',
        tinted: './assets/branding/ios-tinted.png',
      },
      /** Android adaptive icon (foreground PNG + background color). */
      androidAdaptive: {
        foregroundImage: './assets/branding/adaptive-icon.png',
        backgroundColor: '#8dc9d6',
      },
      /** Android notification icon (single-color, see expo-notifications). */
      androidNotification: './assets/branding/notification_icon.png',
    },
    splash: {
      image: './assets/branding/splash-icon.png',
      imageDark: './assets/branding/splash-icon-dark.png',
      backgroundColor: '#ffffff',
      backgroundColorDark: '#000000',
    },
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
