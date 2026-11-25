import type {ComponentType} from 'react';
import type {ImageSourcePropType} from 'react-native';
import type {Track} from '@/types/audio';
import type {TranslationProvider} from '@/types/TranslationProvider';
import type {TafsirProvider} from '@/types/TafsirProvider';
import type {CommunityReflectionsProvider} from '@/types/CommunityReflection';
import type {AyahTimestamp} from '@/types/timestamps';
import type {UpdateSource} from '@/services/updateCheck';
import type {SettingsSection} from '@/components/settings/settingsItems';

/** Catalog source config for the active branding. */
export interface BrandingCatalogConfig {
  source: 'bundled' | 'remote';
  /** Path to bundled JSON catalog file; undefined = use data/reciters-fallback.json. */
  fallbackPath?: string;
}

/**
 * Identifier for a Listen-tab home row.
 *
 * Each id corresponds to a section rendered by `components/RecitersView.tsx`.
 * Forks select which rows to show and in what order by listing ids in
 * `Branding.homeRowConfig`. Unknown ids are ignored (forward-compat for forks
 * that haven't been updated when a new row is added upstream).
 */
export type HomeRowId =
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
  // @ai Qariah rows (additive).
  | 'country'
  | 'honored'
  | 'paradise'
  | 'newly-added-recitations'
  | 'follow-along-recitations' // #847: recitations with follow-along
  | 'memorize-with-me' // #531: qariahs with the catalog tag `memorize-with-me`
  | 'full-recording';

/** Per-row toggle for the Listen-tab home rows. */
export interface HomeRow {
  id: HomeRowId;
  /** Whether this row renders. Rows whose data is empty still self-hide. */
  enabled: boolean;
}

/**
 * Props passed to a fork's `listenTabTopComponent` (RFC-008).
 *
 * Reserved for future extension — the slot starts with no required props
 * so forks can ship a plain `() => JSX.Element`. Any future additions
 * (theming context, navigation hooks, …) must default to optional so
 * existing implementations keep compiling.
 */
export interface ListenTabTopComponentProps {}

/**
 * RFC-012 — identifier for a Search/Browse-tab filter dimension.
 *
 * Each id is a predicate the `BrowseReciters` filter pipeline can apply
 * to the reciter list. Forks declare an array in `branding.searchFilters`
 * to opt in to the user-editable chip framework; when undefined, the
 * Search tab keeps today's bespoke chip set (teacher/student) unchanged.
 *
 * v1 ships the exists-today subset only — every dimension here resolves
 * against fields that already exist on `Reciter` / `Reciter.rewayat[]`.
 * Future dimensions (`country`, `translation`) require the corresponding
 * fields to be added to the `Reciter` type and populated from the
 * catalog first; they're not part of this PR.
 */
export type SearchFilterDimension =
  | 'rewaya' // Reciter.rewayat[].name — teacher/student (already bespoke; here for future migration)
  | 'has-surah' // surah picker → Reciter.rewayat[].surah_list includes (already bespoke; here for future migration)
  | 'has-photo' // Reciter.image_url present
  | 'recitation-style'; // Reciter.rewayat[].style — canonical slugs 'murattal'|'mojawwad'|'moalim' per data/rewayat-slugs.json (already bespoke; here for future migration)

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
  /**
   * RFC-010 — optional URL the app polls on cold-start (and on
   * `AppState 'active'`, debounced) to discover catalog updates. The
   * response is expected to be JSON of shape:
   *
   *   { version: number, updated_at?: string, url?: string }
   *
   * If `version` exceeds the locally-tracked last-seen version, the app
   * refetches the catalog. When `url` is present, it points at an
   * immutable per-version snapshot — preferred over the live catalog URL
   * because the URL itself is the CDN cache key.
   *
   * Undefined (default) → no polling. Bayaan ships undefined; forks with
   * dynamic catalog operations (e.g. Qariah's ops console) set it.
   *
   * Fail-open: any poll failure is swallowed. The bundled catalog is
   * always the source of truth on cold-start.
   */
  catalogVersionEndpoint?: string;
  /**
   * RFC-008 — optional component that replaces the Listen-tab top
   * region (the default `RecitersHero`). Forks return a React
   * component; `undefined` keeps Bayaan's `RecitersHero` verbatim.
   *
   * The component renders directly inside the Listen-tab ScrollView at
   * the top, above the rows controlled by `homeRowConfig`. It receives
   * no required props today; `ListenTabTopComponentProps` is a slot for
   * future extension.
   */
  listenTabTopComponent?: ComponentType<ListenTabTopComponentProps>;
  /**
   * RFC-012 — composable Search-tab filter dimensions. When set, the
   * Search tab renders a user-editable chip per id; tiles on the Home
   * tab can deeplink in with chips pre-applied via the matching URL
   * params on the `reciter/browse` route. RFC-012 chips render AFTER
   * Bayaan's existing bespoke chips (teacher/student) — trailing
   * position is intentional so users of a forked build see the
   * familiar chips first and the fork's additions after.
   *
   * Tri-state semantics:
   *   - `undefined` (default) — "not migrated"; Search tab keeps
   *     today's bespoke chip set unchanged. Bayaan ships this.
   *   - `[]` — "explicitly disable all RFC-012 chips". Observably the
   *     same as `undefined` today, but the intent is distinct for
   *     future v2 migration when bespoke chips themselves move under
   *     this seam.
   *   - non-empty array — opt in to the listed dimensions.
   *
   * v1 ships exists-today dimensions only — see `SearchFilterDimension`.
   *
   * @example
   * searchFilters: ['rewaya', 'has-surah', 'has-photo']
   */
  searchFilters?: SearchFilterDimension[];
  /**
   * RFC-013 — optional hook returning the verse_key (e.g. `"2:197"`) the
   * PlayerSheet ayah list (`QuranView`) should anchor on for the
   * currently-playing track. Called on cold-mount and on every
   * currentSurah change thereafter. Returning `undefined` (the default)
   * keeps the current scroll-to-top-of-surah behavior verbatim.
   *
   * Used by forks that ship range-restricted recitations (audio tracks
   * covering only a subset of a surah). The hook returns the start of
   * that subset; QuranView handles the rest (initial-scroll position +
   * deferred imperative scroll on subsequent surah changes).
   *
   * If the returned verse_key isn't found in the current surah's verses,
   * QuranView silently falls back to scrolling to the top.
   *
   * @example
   * // Fork with catalog metadata describing partial recitations:
   * initialPlayerVerseKey: (track) => {
   *   if (!track.surahId || !track.reciterId) return undefined;
   *   const surahNum = parseInt(track.surahId, 10);
   *   if (Number.isNaN(surahNum)) return undefined;
   *   const meta = getSurahMetadata(track.reciterId, track.rewayatId, surahNum);
   *   if (!meta || meta.is_full || !meta.range) return undefined;
   *   return `${track.surahId}:${meta.range.from}`;
   * }
   */
  initialPlayerVerseKey?: (track: Track) => string | undefined;
  /**
   * RFC-009 — optional translation source for Settings → Translations.
   * `undefined` keeps Bayaan's default (the alQuran.cloud-backed
   * `alQuranCloudTranslationProvider`).
   */
  translationProvider?: TranslationProvider;
  /**
   * RFC-009 — optional tafsir source for Settings → Tafsir. `undefined`
   * keeps Bayaan's default (the api.quran.com-backed
   * `quranComTafsirProvider`).
   */
  tafsirProvider?: TafsirProvider;
  /**
   * RFC-018 — optional fetcher for community-authored reflections on an
   * ayah. Paired with `ayahCommunityReflectionsComponent` below.
   *
   * `undefined` (Bayaan default) → the entire community-reflections
   * surface is off: the Mushaf-settings toggle row never renders, the
   * inline slot returns nothing, and the action-sheet row is hidden.
   * A fork supplies a provider (e.g. Qariah's QuranReflect-backed
   * fetcher) to light it up without forking the verse-render path.
   *
   * Resolves to a possibly-empty array of reflections for the
   * (surahNumber, ayahNumber). The provider owns filtering/sorting and
   * caching — the consuming component calls it freely. Throws/rejects on
   * network or auth/scope errors; the consumer renders an empty/error
   * state silently.
   *
   * See docs/rfcs/018-community-reflections-provider.md.
   */
  communityReflectionsProvider?: CommunityReflectionsProvider;
  /**
   * RFC-018 — optional render slot (RFC-008 component-slot pattern)
   * mounted under the Arabic line in the verse list when the user's
   * `MushafSettingsStore.showCommunityReflections` toggle is on.
   *
   * `undefined` (Bayaan default) → nothing renders even if
   * `communityReflectionsProvider` is set (a fork can supply data
   * without inline UI, e.g. to power only the action-sheet popup). The
   * upstream default-noop `<AyahCommunityReflections />` wrapper checks
   * this field and returns null when unset, so mounting it in `VerseItem`
   * is free for Bayaan.
   *
   * The component is responsible for calling
   * `communityReflectionsProvider` itself (provider-internal caching is
   * what keeps that from being a second fetch). It runs per-ayah on a
   * recycling FlashList, so it must be non-blocking and tolerate rapid
   * mount/unmount/key churn; the upstream wrapper additionally guards it
   * with an error boundary at the mount site.
   *
   * Props start at `{surahNumber, ayahNumber}` only; future additions
   * (theme context, an open-popup callback) must default to optional so
   * existing implementations keep compiling.
   *
   * See docs/rfcs/018-community-reflections-provider.md.
   */
  ayahCommunityReflectionsComponent?: ComponentType<{
    surahNumber: number;
    ayahNumber: number;
  }>;
  /**
   * RFC-014 — strategy for wiring the player Mushaf FlashList's scroll
   * handling.
   *
   * `'gorhom'`: the player's dismiss-aware scroll component (see
   *   `usePlayerScrollable`) is passed as `renderScrollComponent` on
   *   FlashList, so a downward drag at the top of the list dismisses the
   *   player. The name predates the move off the gorhom sheet and is kept
   *   so existing branding configs keep working.
   *
   * `'native'` — gorhom wrapper skipped; imperative scroll calls reach
   *   the native scroll node immediately, regardless of the sheet's
   *   animation state. The sheet's swipe-down-to-dismiss gesture stops
   *   working at the Mushaf list level — forks opting in must provide
   *   an alternative dismiss affordance (e.g. an explicit close button
   *   in the player header). A `__DEV__`-only warning fires once per
   *   JS context to surface this responsibility.
   *
   * Field absent from `config/branding.js` → consumer applies
   * `?? 'gorhom'` at the call site, byte-equivalent to today's behavior.
   *
   * Applies identically on iOS and Android — forks don't need
   * platform-conditional branding. A future strategy (e.g.
   * `'gesture-handler-v3'`) is an additive change to this union.
   *
   * See docs/rfcs/014-player-scroll-strategy-seam.md.
   */
  playerMushafScrollBehavior?: 'gorhom' | 'native';
  /**
   * RFC-015 — base URL for ayah-timestamp JSONs served from a fork's
   * R2 bucket (or any CDN with the same
   * `{base}/{rewayatId}/{NNN}.json` layout `TimestampFetchService`
   * constructs).
   *
   * Field absent → consumer applies `?? 'https://cdn.thebayaan.com/timestamps'`
   * at the call site → byte-equivalent to today's behavior.
   *
   * Forks set this to their own mirror's base when the `has_timestamps`
   * flag is true for any reciter in their catalog and the timestamp
   * JSONs live somewhere other than the Bayaan production CDN. No
   * trailing slash; consumer composes
   * `${timestampCdnBase}/${rewayatId}/${paddedSurah}.json`.
   *
   * See docs/rfcs/015-timestamp-cdn-seam.md.
   */
  timestampCdnBase?: string;
  /**
   * Base URL for the surah cards CarPlay, Android Auto and the native widgets
   * show, laid out as `{base}{surahId}.png` (dark) and
   * `{base}{surahId}-light.png` (light; car only). Follows the RFC-015
   * pattern; RFC-021 extended it to the widgets.
   *
   * Field absent → `'https://cdn.thebayaan.com/assets/car/surah/'`.
   * Must be https; a trailing slash is optional. A non-https value falls
   * back to the default (see utils/surahArtworkBase.ts).
   */
  surahArtworkCdnBase?: string;
  /**
   * RFC-019 — optional provider for **bundled** ayah-timing data, for forks
   * that ship their own offline-authored timestamps for a reciter rather than
   * serving them from a CDN (see `timestampCdnBase`, RFC-015).
   *
   * Called by `TimestampFetchService.fetchAndCache` (the data path) before any
   * network fetch, and only for a `(rewayatId, surahNumber)` the companion
   * `timestampLocalSurahList` claims. Return the surah's timestamps (validated
   * with the same first-element shape guard the R2 path uses, then written to
   * the cache with source `'local'`), or `null` to fall through to the
   * existing R2/CDN path.
   *
   * Field absent → consumer applies `?? null` at the call site →
   * byte-equivalent to today's behavior (network-only resolution). Bayaan
   * ships this unset.
   *
   * Must be synchronous and side-effect-free. Read bundled data from a
   * module-level import, not I/O.
   *
   * See docs/rfcs/019-timestamp-local-provider.md.
   */
  timestampLocalProvider?: (
    rewayatId: string,
    surahNumber: number,
  ) => AyahTimestamp[] | null;
  /**
   * RFC-019 — optional **coverage signal** companion to
   * `timestampLocalProvider`: the list of surah numbers the bundle covers for
   * a rewayat, or `null` / `[]` for a rewayat with no local coverage.
   *
   * This is what `hasSource` / `hasSurah` consult to gate the follow-along UI —
   * NOT a presence probe against the data provider. Coverage is an **exact
   * allow-list**: a surah counts as locally covered only when this list
   * includes it. Unlike the R2 path, an empty list does NOT mean "all surahs";
   * it means "no local coverage". Keying coverage by rewayat (rather than
   * probing a fixed sentinel surah) is required for **partial-coverage**
   * reciters whose `surah_list` lacks surah 1 — a surah-1 probe would falsely
   * suppress the feature for them.
   *
   * Mirrors the catalog's existing `Rewayat.timestamps_surah_list?: number[]`
   * one-to-one, so the local path answers coverage the same way the R2 path
   * already does. A fork sets this alongside `timestampLocalProvider`; the two
   * must agree (every surah in the list must have data from the provider).
   *
   * Field absent → consumer applies `?? null` at the call site →
   * byte-equivalent to today's behavior. Bayaan ships this unset.
   *
   * Must be synchronous and side-effect-free.
   *
   * See docs/rfcs/019-timestamp-local-provider.md.
   */
  timestampLocalSurahList?: (rewayatId: string) => number[] | null;
  /**
   * @ai Qariah (TECH_DEBT #355): proposed upstream seam, no RFC yet.
   *
   * Optional brand mark at the top of the tablet sidebar
   * (`components/tablet/TabletSidebar.tsx`), shown at 40 x 40 with
   * `resizeMode="contain"`. `light` shows on the light theme, `dark` on the
   * dark theme (`dark` absent → `light`).
   *
   * Field absent → the default `LogoIcon` SVG, byte-equivalent to today's
   * behavior. Bayaan ships this unset.
   *
   * A fork sets it with a getter that `require()`s its images on access:
   * the `app.config.js` Node eval cannot `require()` an image.
   */
  sidebarLogo?: {
    light: ImageSourcePropType;
    dark?: ImageSourcePropType;
  };
  // @ai-start
  /**
   * Apple App Store numeric id (the `id…` segment of the App Store URL).
   * Drives the iOS "Write a Review" link in `utils/reviewUtils.ts`. Android
   * reads `bundleId.android`.
   *
   * Field absent → no iOS review link: `openAppStoreForReview()` opens
   * nothing and Settings hides the "Write a Review" row on iOS. Android keeps
   * its row. Bayaan sets its own listing in `config/branding.js`.
   */
  appStoreId?: string;
  /**
   * Source-code repository URL opened by Settings → "Contribute on GitHub".
   * An AGPL fork sets its own public source here.
   *
   * Field absent → Settings hides the "Contribute on GitHub" row; it never
   * falls back to Bayaan's repository. Bayaan sets its own repository in
   * `config/branding.js`.
   */
  githubUrl?: string;
  /**
   * RFC-025 — optional source for the "update available" card on the Listen
   * tab. It resolves the newest build number that the tenant recommends for
   * each platform (`{ios?: {recommended}, android?: {recommended}}`). When it
   * is higher than the installed build, the card shows, with a link to the
   * store page (`appStoreId` on iOS, `bundleId.android` on Android).
   *
   * Field absent → no check, no request, no card. Bayaan ships this unset.
   * A rejected or slow source (over 3 s) counts as "no update".
   *
   * See docs/rfcs/025-update-available-check.md.
   */
  updateSource?: UpdateSource;
  /**
   * RFC-025 — optional handler for the card's "Update" button, for a tenant
   * that starts the update itself (for example the Play in-app update
   * sheet). It gets the store link of this platform. Resolve true when it
   * handled the update. False, a rejection, or an absent field opens the
   * store link instead. Bayaan ships this unset.
   */
  openUpdate?: (storeUrl: string) => Promise<boolean>;
  /**
   * A fork's own Settings pages: the route name in `app/(tabs)/(d.settings)/`
   * of each page, by the item `type` of the row that opens it. They join
   * `SETTINGS_ROUTE_NAMES`, and the Settings stack declares a screen for
   * each one (the page sets its own title). Field absent → no extra pages.
   */
  settingsRouteNames?: Record<string, string>;
  /**
   * A hook that takes Bayaan's Settings sections and returns the fork's: it
   * may add rows and sections (`leading` puts one above Appearance) and read
   * state (an account, a flag). The phone list and the iPad list both call
   * it through `useSettingsSections`. Field absent → Bayaan's list.
   */
  useSettingsSections?: (sections: SettingsSection[]) => SettingsSection[];
  /**
   * Opens a row that a fork handles itself (a row it added, or a Bayaan row
   * that it opens another way). Returns true when it handled `type`; false
   * leaves the row to `openSettingsItem`. Field absent → Bayaan's handling.
   */
  openSettingsItem?: (type: string) => boolean | Promise<boolean>;
  /**
   * Rendered once by each Settings screen, outside the scrolling list (a
   * fork's confirm sheet that one of its rows opens). Field absent → none.
   * A fork sets it with a getter that `require()`s the component on access.
   */
  settingsOverlayComponent?: ComponentType;
  // @ai-end
}

/** Qariah's catalog config: upstream's fields plus the live catalog URL. */
export interface QariahBrandingCatalogConfig extends BrandingCatalogConfig {
  /** Live catalog URL (`EXPO_PUBLIC_CATALOG_URL`); see services/dataService.ts. */
  liveUrl?: string;
}

/** Qariah-specific extensions on top of upstream's Branding interface. */
export interface QariahBranding extends Branding {
  appName: 'Qariah';
  appSlug: 'qariah';
  urlScheme: 'qariah';
  bundleId: {ios: 'com.qariah.app'; android: 'com.qariah.app'};
  catalog: QariahBrandingCatalogConfig;

  /** Rewrites audio and photo URLs on `legacyHost` to the media-proxy `host`. Off leaves URLs unchanged. */
  audioStreamProxy?: {
    enabled: boolean;
    /** Proxy Worker host, e.g. `media.cdn.example.com`. Undefined → rewrite is a no-op. */
    host?: string;
    /** Legacy public storage host to rewrite from, e.g. `cdn.example.com`. Undefined → no-op. */
    legacyHost?: string;
  };

  /** Universal-link host. Set when DNS + apple-app-site-association are wired. */
  associatedDomain: string | undefined;

  /** Support email for the Settings `mailto:` links. */
  supportEmail: string;

  /** App Store numeric id (the `id######` segment) for the "Write a Review" link. */
  appStoreId: string;

  /** Extra URLs beyond upstream's flat support/terms/privacy/share fields. */
  urls: {
    readonly github: string;
  };

  assets: {
    readonly appIcon: {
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

  /** RFC-011: the number of "Continue Reading" hero cards (1 = one card). Clamped to [1, 10] at read time. */
  continueReadingHistorySize?: number;

  /**
   * The tap on a surah row of a `surah-only` system playlist (#555). `'play'` (upstream) plays the
   * playlist from that surah with the suggested reciter; `'browse-reciters'` opens the reciter list
   * of the surah. Absent → `'play'`. Upstream-shaped: it moves to `Branding` if upstream adopts it.
   */
  systemPlaylistSurahPress?: 'play' | 'browse-reciters';

  /**
   * GitHub #557: when the queue ends (no repeat), play the next surah by the same reciter and rewayah,
   * skipping surahs it does not have, and stop after its last surah. Absent or false: the player stops
   * at the end of the queue (upstream's behavior). Upstream candidate (a `Branding` field, default off).
   */
  continueToNextSurah?: boolean;

  /**
   * TECH_DEBT #390: the update pages (`components/modals/WhatsNewOnboarding`) also show after a
   * patch update (3.2.1 → 3.2.3), so every release can show its release notes. Absent or false:
   * only a minor or major update shows them (upstream's behavior). Upstream candidate (a
   * `Branding` field, default off).
   */
  whatsNewOnPatchUpdate?: boolean;

  /**
   * TECH_DEBT #405: the error screen (`components/ErrorBoundary.tsx`) shows "Reference <first 8
   * characters of the Sentry event id>" under the message, so a tester can quote the exact event.
   * Absent or false: no line (upstream's screen). Upstream candidate (a `Branding` field, default off).
   */
  errorScreenShowsReference?: boolean;

  /**
   * GitHub #731: the file name of the "Share as Image" PNG that `components/share/captureShareCard.ts`
   * writes to the cache directory. The iOS share sheet shows the name as its title, so it must carry
   * the brand of the app. Upstream candidate (a `Branding` field, default `bayaan-share.png`).
   */
  shareImageFileName: string;
}

declare const branding: QariahBranding;
export default branding;
