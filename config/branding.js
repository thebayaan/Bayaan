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
 *
 * **Why CommonJS, not TypeScript?** This file is loaded directly by Expo CLI
 * (`@expo/config` → `@expo/require-utils`) when evaluating `app.config.ts`.
 * Expo transpiles the entry config but does NOT recursively transpile imported
 * files, so this module has to resolve as plain JavaScript at runtime. The
 * sibling `branding.d.ts` file gives TypeScript code full literal-narrow types.
 */

const branding = {
  appName: 'Qariah',

  slug: 'qariah',
  scheme: 'qariah',
  bundleId: {
    ios: 'com.qariah.app',
    android: 'com.qariah.app',
  },
  /** Universal-link host. Set when DNS + apple-app-site-association are wired up. */
  associatedDomain: undefined,

  urls: {
    home: 'https://qariah.app',
    support: 'https://qariah.app/support',
    privacy: 'https://qariah.app/privacy',
    terms: 'https://qariah.app/terms',
    github: 'https://github.com/omar-zarka/qariah-v2',
    /** Base URL for deep-link share URLs (e.g. https://app.qariah.app/surah/1) */
    shareBase: 'https://app.qariah.app',
  },
  /** Text shown on share-card watermarks ("made with <watermark>"). */
  shareWatermark: 'made with Qariah',
  /** AsyncStorage key prefix for user-data keys. */
  storageKeyPrefix: '@qariah',

  theme: {
    defaultPrimaryColor: 'Indigo',
  },

  assets: {
    appIcon: {
      iosLegacy: './assets/branding/icon.png',
      ios: {
        dark: './assets/branding/ios-dark.png',
        light: './assets/branding/ios-light.png',
        tinted: './assets/branding/ios-tinted.png',
      },
      androidAdaptive: {
        foregroundImage: './assets/branding/adaptive-icon.png',
        backgroundColor: '#8dc9d6',
      },
      androidNotification: './assets/branding/notification_icon.png',
    },
    splash: {
      image: './assets/branding/splash-icon.png',
      imageDark: './assets/branding/splash-icon-dark.png',
      backgroundColor: '#ffffff',
      backgroundColorDark: '#000000',
    },
  },

  catalog: {
    // Live-update path. Uploaded by scripts/upload-catalog.mjs to R2 bucket
    // `qariah-audio` at `catalog/catalog-v1.json`. Sprint 5 S5.2 swap from
    // the original `qariahaudio.s3.wasabisys.com` Wasabi-hosted JSON (Wasabi
    // access removed during Sprint 2 R2 migration → 403 since). App falls
    // back to `bundledFallback` on any non-200; bundled is the source of
    // truth for shipped builds.
    liveUrl: 'https://new.qariah-storage.xyz/catalog/catalog-v1.json',
    bundledFallback: './assets/data/catalog.json',
  },

  analytics: {
    posthogApiKeyEnvVar: 'EXPO_PUBLIC_POSTHOG_API_KEY',
  },

  auth: {
    enabled: true,
    provider: 'qf',
    qfOAuthBaseUrl: 'https://oauth2.quran.foundation',
    qfApiBaseUrl: 'https://apis.quran.foundation',
    qfClientIdEnvVar: 'EXPO_PUBLIC_QF_CLIENT_ID',
    qfClientSecretEnvVar: 'QF_CLIENT_SECRET',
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
};

module.exports = {branding};
