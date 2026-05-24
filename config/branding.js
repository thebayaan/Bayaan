/**
 * Qariah v2 — Branding configuration.
 *
 * Single source of truth for every brand-specific string, URL, and asset path.
 * The branding-conformance CI workflow (.github/workflows/branding-conformance.yml)
 * fails the build if hardcoded "Bayaan" or "thebayaan.com" reappears anywhere
 * outside this file (or the explicit allowlist).
 *
 * Shape conforms to upstream's `Branding` interface from RFC-007 (merge ebf37ea):
 * upstream's flat fields (appName, appSlug, urlScheme, bundleId, supportUrl,
 * termsUrl, privacyUrl, shareBaseUrl, emailProductName, catalog) are present
 * verbatim so PR #237's call-site changes drop in cleanly once merged. Qariah
 * extension fields (urls.home, urls.github, theme, assets, analytics, auth,
 * shareWatermark, storageKeyPrefix, associatedDomain) live alongside.
 *
 * **Why CommonJS, not TypeScript?** This file is loaded directly by Expo CLI
 * (`@expo/config` → `@expo/require-utils`) when evaluating `app.config.ts`.
 * Expo transpiles the entry config but does NOT recursively transpile imported
 * files, so this module has to resolve as plain JavaScript at runtime. The
 * sibling `branding.d.ts` file gives TypeScript code full literal-narrow types.
 *
 * **Export shape:** `module.exports = branding` (default) — matches upstream's
 * RFC-007 export pattern. Consumers `require('@/config/branding')` and use the
 * returned object directly, or `import branding from '@/config/branding'`.
 */

const branding = {
  // ───────── Upstream Branding interface (RFC-007) ─────────
  appName: 'Qariah',
  appSlug: 'qariah',
  urlScheme: 'qariah',
  bundleId: {
    ios: 'com.qariah.app',
    android: 'com.qariah.app',
  },
  supportUrl: 'https://qariah.app/support',
  termsUrl: 'https://qariah.app/terms',
  privacyUrl: 'https://qariah.app/privacy',
  shareBaseUrl: 'https://app.qariah.app',
  emailProductName: 'Qariah',
  catalog: {
    // RFC-007 fields:
    source: 'remote',
    fallbackPath: './assets/data/catalog.json',
    // Qariah extension: live-update URL when source = 'remote'.
    // Uploaded by scripts/upload-catalog.mjs to R2 bucket `qariah-audio` at
    // `catalog/catalog-v1.json`. Sprint 5 S5.2 swap from the original
    // `qariahaudio.s3.wasabisys.com` Wasabi-hosted JSON (Wasabi access removed
    // during Sprint 2 R2 migration → 403 since). App falls back to
    // `fallbackPath` on any non-200; bundled is the source of truth for
    // shipped builds.
    liveUrl: 'https://new.qariah-storage.xyz/catalog/catalog-v1.json',
  },

  // Sprint 17 (S17.6) — RFC-010 catalog-version polling endpoint.
  // Lightweight `{version, url?}` doc served from the same R2 bucket;
  // published atomically by the ops console after each catalog write.
  // Mobile clients poll on cold-start + foreground and trigger a refetch
  // when server-version > last-seen-version. Versioned `url` (when present)
  // is CDN-cacheable forever — preferred over the live mutable `liveUrl`.
  catalogVersionEndpoint:
    'https://new.qariah-storage.xyz/catalog/catalog-version.json',

  // ───────── Qariah extension fields ─────────

  /** Universal-link host. Set when DNS + apple-app-site-association are wired up. */
  associatedDomain: undefined,

  /** Extra URLs beyond upstream's flat support/terms/privacy/share fields. */
  urls: {
    home: 'https://qariah.app',
    github: 'https://github.com/Qariah',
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
        // Sage — matches splash light + iOS light icon background. Picked
        // during Sprint-10 brand-artwork rollout. Was inherited Bayaan teal
        // (`#8dc9d6`) when this file was authored.
        backgroundColor: '#a4bba9',
      },
      androidNotification: './assets/branding/notification_icon.png',
    },
    splash: {
      image: './assets/branding/splash-icon.png',
      imageDark: './assets/branding/splash-icon-dark.png',
      // Splash bg colors match the iOS icon backgrounds so the launch
      // transition (splash → first app frame) is seamless. Light splash on
      // Sage hands off to the cream-app theme; dark splash on Teal hands
      // off to the night-app theme. Picked during Sprint-10 brand-artwork
      // rollout. Were `#ffffff` / `#000000` (placeholders) before.
      backgroundColor: '#a4bba9',
      backgroundColorDark: '#2f5059',
    },
  },

  analytics: {
    posthogApiKeyEnvVar: 'EXPO_PUBLIC_POSTHOG_API_KEY',
  },

  /**
   * Sprint 8 — Qariah-side aggregated stats published as static JSON to R2.
   * The publisher (`scripts/publish-trending-reciters.mjs`) queries PostHog
   * with a server-side Personal API Token and writes pre-aggregated results
   * to these URLs; the client `fetch()`es with no auth. See ledger note
   * "PostHog → R2 static-aggregate pipeline" for the full pattern.
   */
  stats: {
    /** Top reciters by `playback_started` count over a rolling window. */
    topRecitersUrl: 'https://new.qariah-storage.xyz/stats/top-reciters.json',
  },

  /**
   * Sprint 23 (S23.3) RFC-011 — Continue-Reading hero history size.
   * Replaces the Sprint-18 `qariahRecentPagesCarousel` boolean flag with
   * the RFC-011 numeric config (doc-PR thebayaan/Bayaan#264). `5` renders
   * a horizontal carousel of the last 5 stopping points; `1` would
   * restore Bayaan's single-card hero. Clamped to [1, 10] at read time.
   */
  continueReadingHistorySize: 5,

  /**
   * Listen-tab home-row order + visibility (XF-NNN RFC, upstream PR #260).
   *
   * Single source of truth for which rows render and in what order. The
   * legacy `qariah*Row` feature flags are SUPERSEDED by this array as of
   * Sprint 15: each row's `enabled: true|false` reproduces the prior flag
   * value verbatim. The flags themselves remain in `config/featureFlags.ts`
   * as deprecation telegraphs for one observation sprint, then removed.
   *
   * Order matches the Sprint 13 product call (Continue → Rewaya → Country
   * → Translations → Honored → Paradise → Newly Added → Full Recording →
   * Favorites → Trending), with hidden rows appended at the end.
   */
  homeRowConfig: [
    // ----- Visible rows (Sprint 13 + 14 lineup) -----
    {id: 'continue-listening', enabled: true},
    {id: 'rewayat', enabled: true}, // Qariah relabels as "Browse by Rewaya"
    {id: 'country', enabled: true},
    {id: 'translations', enabled: true}, // Sprint 15 (S15.5): flipped on — 3 translation reciters surface; auto-hides via empty-data guard if none exist
    {id: 'honored', enabled: true},
    {id: 'paradise', enabled: true},
    {id: 'newly-added', enabled: true},
    {id: 'full-recording', enabled: true},
    {id: 'favorites', enabled: true},
    {id: 'trending', enabled: true}, // auto-hides on empty R2 JSON
    // ----- Flag-hidden rows (preserved per fork-discipline rule #2) -----
    {id: 'most-played', enabled: false}, // Sprint 13 hid (was Sprint 8 default-on)
    // Bayaan defaults — explicitly hidden by Qariah curation

    {id: 'new-to-quran', enabled: false},
    {id: 'featured', enabled: false},
    {id: 'adhkar', enabled: false}, // Qariah doesn't ship adhkar at launch
    {id: 'playlists', enabled: false},
    {id: 'exclusives', enabled: false},
    {id: 'tajweed', enabled: false},
    {id: 'memorization', enabled: false},
    {id: 'follow-along', enabled: false},
    {id: 'collection', enabled: false},
  ],

  /**
   * RFC-013 — anchor the PlayerSheet ayah list on the start of a partial
   * recitation's ayah range, when one exists. Called on cold-mount and on
   * every currentSurah change thereafter. Returns `"surah:ayah"` (e.g.
   * `"2:197"`) or `undefined` to keep the default scroll-to-top behavior.
   *
   * The lazy `require` keeps `app.config.ts`'s config-time `require` of
   * this file from pulling in React-Native modules — `services/dataService`
   * transitively imports RN code which would crash at Expo CLI eval time.
   * Runtime callers (`QuranView`) hit the field after the bundler has
   * loaded the full RN module graph, so the require resolves cleanly.
   *
   * Replaces the inline `getSurahMetadataSync` branch Qariah carried in
   * `components/player/v2/PlayerContent/QuranView/index.tsx` from Sprint 23
   * post-close addendum until upstream merged RFC-013 (#269) on 2026-05-23.
   */
  initialPlayerVerseKey: track => {
    if (!track?.surahId || !track.reciterId) return undefined;
    const surahNum = parseInt(track.surahId, 10);
    if (Number.isNaN(surahNum)) return undefined;
    // Lazy require — only evaluated at runtime, never by app.config.ts.
    // eslint-disable-next-line @typescript-eslint/no-var-requires, global-require
    const {getSurahMetadataSync} = require('../services/dataService');
    const meta = getSurahMetadataSync(
      track.reciterId,
      track.rewayatId,
      surahNum,
    );
    if (!meta || meta.is_full || !meta.range) return undefined;
    return `${track.surahId}:${meta.range.from}`;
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

/**
 * Sprint 25 (S25.2) RFC-008 — Listen-tab top region slot.
 * Replaces the Sprint-19 `qariahListenTabTopGrid` feature flag (now
 * retired) with the upstream `branding.listenTabTopComponent` seam
 * (upstream PR thebayaan/Bayaan#266). RecitersView.tsx consumes the
 * component as `<ListenTabTopComponent />` when defined, else falls
 * back to upstream's `RecitersHero`.
 *
 * Installed via `Object.defineProperty` getter so the `require()` only
 * fires on field access at runtime, NOT at `app.config.ts` config-time
 * load. ListenTabTopGrid transitively imports React-Native modules that
 * crash Expo CLI if evaluated at Node config-time. Same lazy-deferral
 * pattern as `initialPlayerVerseKey` above, expressed as a getter
 * because the upstream consumer reads the field as a value (not a
 * factory function) per RFC-008's `ComponentType<...>` typing.
 * `app.config.ts` never accesses this field; the getter never fires
 * during Expo CLI evaluation.
 */
Object.defineProperty(branding, 'listenTabTopComponent', {
  enumerable: true,
  configurable: true,
  get() {
    // eslint-disable-next-line @typescript-eslint/no-var-requires, global-require
    return require('../components/hero/ListenTabTopGrid').ListenTabTopGrid;
  },
});

module.exports = branding;
