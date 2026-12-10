// @ai-generated
/**
 * The app's one Quran Foundation analytics instance and its wiring to the
 * opt-out, the QF sign-in state, AppState, the mushaf reader and the player.
 * See docs/analytics/qf-event-dictionary.md for what is sent.
 */
import {AppState, Platform, type AppStateStatus} from 'react-native';
import * as Crypto from 'expo-crypto';
import {createMMKV} from 'react-native-mmkv';
import branding from '@/config/branding';
import {bayaanAuthConfig} from '@/config/bayaanAuth';
import {useAnalyticsConsentStore} from '@/store/analyticsConsentStore';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {readVersionInfo} from '@/utils/appVersion';
import {readQfAnalyticsConfig} from './qfAnalyticsConfig';
import {
  createQfAnalyticsClient,
  type QfAnalyticsClient,
  type QfConsent,
  type QfSessionCredentials,
} from './QfAnalyticsClient';
import {createQfListening, type QfListening} from './qfListening';
import {createQfReadingTimer, type QfReadingTimer} from './qfReadingTimer';
import {MAX_RANDOM} from './qfIdentity';
import {createQfTransport} from './qfTransport';
import type {QfEventName, QfEventProps} from './qfEventCatalog';

const config = readQfAnalyticsConfig(
  {
    EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED:
      process.env.EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED,
    EXPO_PUBLIC_ANALYTICS_ENABLED: process.env.EXPO_PUBLIC_ANALYTICS_ENABLED,
    EXPO_PUBLIC_BAYAAN_API_KEY: process.env.EXPO_PUBLIC_BAYAAN_API_KEY,
  },
  // Optional chaining: test doubles of the config module may omit it.
  bayaanAuthConfig?.apiUrl ?? '',
);

function consent(): QfConsent {
  if (!useAnalyticsConsentStore.persist.hasHydrated()) return 'unknown';
  return useAnalyticsConsentStore.getState().analyticsEnabled
    ? 'granted'
    : 'denied';
}

/** undefined while the saved sign-in is restored at launch. */
function signedInAccountId(): string | null | undefined {
  const {status, profile} = useBayaanAuthStore.getState();
  if (status === 'initializing') return undefined;
  return status === 'authenticated' && profile ? profile.accountId : null;
}

async function session(): Promise<QfSessionCredentials | null> {
  const {getBayaanSession} =
    require('@/services/auth/bayaanSessionStorage') as typeof import('@/services/auth/bayaanSessionStorage');
  const stored = await getBayaanSession();
  if (!stored || stored.expiresAt <= Date.now()) return null;
  return {token: stored.token, accountId: stored.profile.accountId};
}

function locale(): string {
  const i18n = (require('@/i18n') as typeof import('@/i18n')).default;
  return i18n.language || 'en';
}

/** `<version>+<build>[.<git short hash>]`, e.g. `2.4.0+1312.a1b2c3d`. */
function buildId(): string {
  const info = readVersionInfo();
  if (!info) return 'dev';
  const hash = info.gitHash ? `.${info.gitHash.slice(0, 7)}` : '';
  return `${info.semanticVersion}+${info.buildNumber}${hash}`;
}

/** `X-Bayaan-Device`: `ios/tablet`, `android/mobile` … */
function device(): string | undefined {
  if (Platform.OS !== 'ios' && Platform.OS !== 'android') return undefined;
  const {getIsTablet} =
    require('@/utils/responsive') as typeof import('@/utils/responsive');
  return `${Platform.OS}/${getIsTablet() ? 'tablet' : 'mobile'}`;
}

function randomInt(): number {
  const bytes = Crypto.getRandomBytes(4);
  const value = new DataView(bytes.buffer, bytes.byteOffset, 4).getUint32(0);
  return (value % MAX_RANDOM) + 1;
}

let clientInstance: QfAnalyticsClient | null = null;

/**
 * Created on first use, so importing this module (every importer of
 * AnalyticsService does) opens no storage while analytics is off.
 */
function client(): QfAnalyticsClient {
  if (clientInstance) return clientInstance;
  const mmkv = createMMKV({id: 'qf-analytics'});
  clientInstance = createQfAnalyticsClient({
    storage: {
      getString: key => mmkv.getString(key),
      set: (key, value) => mmkv.set(key, value),
      remove: key => {
        mmkv.remove(key);
      },
      getAllKeys: () => mmkv.getAllKeys(),
    },
    transport: config.enabled
      ? createQfTransport({apiUrl: config.apiUrl, getDevice: device})
      : null,
    apiKey: config.apiKey,
    getConsent: consent,
    getSignedInAccountId: signedInAccountId,
    getSession: session,
    getLocale: locale,
    buildId: buildId(),
    urlScheme: branding.urlScheme,
    now: Date.now,
    randomInt,
    uuid: () => Crypto.randomUUID(),
  });
  return clientInstance;
}

/** A tracker whose every method does nothing (analytics off). */
function noop<T extends object>(): T {
  return new Proxy({} as T, {get: () => () => undefined});
}

/**
 * QF analytics never throws into its caller: the player, the reader, a share
 * or sign-out goes on whatever happens here.
 */
function safely(run: () => void): void {
  try {
    run();
  } catch (error) {
    if (__DEV__) console.warn('[QfAnalytics]', error);
  }
}

/** The same object, with every method run through `safely`. */
function guarded<T extends object>(target: T): T {
  const result: Record<string, unknown> = {...(target as object)};
  for (const [key, value] of Object.entries(target)) {
    if (typeof value === 'function')
      result[key] = (...args: unknown[]) => safely(() => value(...args));
  }
  return result as T;
}

function track<N extends QfEventName>(name: N, props: QfEventProps[N]): void {
  if (config.enabled) safely(() => client().track(name, props));
}

const reading: QfReadingTimer = !config.enabled
  ? noop<QfReadingTimer>()
  : guarded(
      createQfReadingTimer({
        track: props => track('quran_reading_time', props),
        getVerseKeysForPage: page => {
          const {mushafVerseMapService} =
            require('@/services/mushaf/MushafVerseMapService') as typeof import('@/services/mushaf/MushafVerseMapService');
          return mushafVerseMapService.getOrderedVerseKeysForPage(page);
        },
        getSettings: () => {
          const {useMushafSettingsStore} =
            require('@/store/mushafSettingsStore') as typeof import('@/store/mushafSettingsStore');
          const settings = useMushafSettingsStore.getState();
          return {
            readingMode:
              settings.viewMode === 'list' ? 'verse-by-verse' : 'arabic',
            rewayahId: settings.rewayah,
            mushafRenderer: settings.mushafRenderer,
          };
        },
      }),
    );

const listening: QfListening = !config.enabled
  ? noop<QfListening>()
  : guarded(
      createQfListening({
        track,
        getPlaybackRate: () => {
          const {usePlayerStore} =
            require('@/services/player/store/playerStore') as typeof import('@/services/player/store/playerStore');
          return usePlayerStore.getState().playback.rate;
        },
        now: Date.now,
      }),
    );

let started = false;

let lastConsent: QfConsent = 'unknown';

function handleConsentChange(): void {
  safely(() => client().consentChanged());
  const current = consent();
  // Time counted while opted out is never sent, also after opting back in.
  if (current === 'denied' || lastConsent === 'denied') {
    reading.reset();
    listening.reset();
  }
  lastConsent = current;
}

export const qfAnalytics = {
  enabled: config.enabled,
  track,
  reading,
  listening,

  /**
   * Starts sending. Idempotent: a second mount of the root layout (or a
   * fast refresh) adds no second timer or subscription.
   */
  start(): void {
    if (started || !config.enabled) return;
    started = true;
    const active = AppState.currentState === 'active';
    safely(() => client().start(active));
    reading.setAppActive(active);
    useAnalyticsConsentStore.subscribe(handleConsentChange);
    useAnalyticsConsentStore.persist.onFinishHydration(handleConsentChange);
    useBayaanAuthStore.subscribe((state, previous) => {
      // Events held while the saved sign-in was restoring take its outcome.
      if (previous.status === 'initializing' && state.status !== 'initializing')
        safely(() => client().consentChanged());
      // Startup restore goes initializing → authenticated: not a sign-in.
      if (
        previous.status === 'signing_in' &&
        state.status === 'authenticated'
      ) {
        track('sign_in', {method: 'quran_foundation'});
      }
    });
  },

  handleAppStateChange(state: AppStateStatus): void {
    if (!started) return;
    const active = state === 'active';
    safely(() => client().setAppActive(active));
    reading.setAppActive(active);
    if (state === 'background') {
      // Pending time first, then the queue.
      reading.flush();
      listening.checkpoint();
      void qfAnalytics.flush();
    }
  },

  screenViewed(pathname: string, route: string): void {
    if (!config.enabled) return;
    // Reading counted on the screen being left goes out under that screen,
    // before the new screen's page_view (the reader's blur comes later).
    reading.flush();
    safely(() => client().screenViewed(pathname, route));
  },

  flush(): Promise<void> {
    if (!config.enabled) return Promise.resolve();
    try {
      return client().flush();
    } catch (error) {
      if (__DEV__) console.warn('[QfAnalytics]', error);
      return Promise.resolve();
    }
  },
};
