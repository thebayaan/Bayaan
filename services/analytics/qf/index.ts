import {AppState, type AppStateStatus} from 'react-native';
import {useAnalyticsConsentStore} from '@/store/analyticsConsentStore';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {
  createQfAnalyticsClient,
  type QfAnalyticsClient,
  type QfAnalyticsDeps,
  type QfConsent,
} from './QfAnalyticsClient';
import {createQfListening, type QfListening} from './qfListening';
import {
  createQfReadingTimer,
  type QfReadingTimer,
  type QfReadingTimerDeps,
} from './qfReadingTimer';
import type {QfEventName, QfEventProps} from './qfEventCatalog';

export interface AnalyticsDependencies {
  client: Omit<QfAnalyticsDeps, 'getConsent' | 'getSignedInAccountId'>;
  reader: Omit<QfReadingTimerDeps, 'track'>;
  getPlaybackRate(): number;
}

function consent(): QfConsent {
  if (!useAnalyticsConsentStore.persist.hasHydrated()) return 'unknown';
  return useAnalyticsConsentStore.getState().analyticsEnabled
    ? 'granted'
    : 'denied';
}

function signedInAccountId(): string | null | undefined {
  const {status, profile} = useBayaanAuthStore.getState();
  if (status === 'initializing') return undefined;
  return status === 'authenticated' && profile ? profile.accountId : null;
}

const noop = () => undefined;
let reading: QfReadingTimer = {
  showPages: noop,
  setReaderFocused: noop,
  setAppActive: noop,
  stop: noop,
  flush: noop,
  reset: noop,
};
let listening: QfListening = {
  started: noop,
  paused: noop,
  resumed: noop,
  completed: noop,
  skipped: noop,
  segmentOpened: noop,
  segmentClosed: noop,
  rateChanged: noop,
  checkpoint: noop,
  reset: noop,
};
let client: QfAnalyticsClient | undefined;

// Storage failures must not interrupt playback, navigation or sign-out.
function safely(run: () => void): void {
  try {
    run();
  } catch (error) {
    if (__DEV__) console.warn('[QfAnalytics]', error);
  }
}

function track<N extends QfEventName>(name: N, props: QfEventProps[N]): void {
  safely(() => client?.track(name, props));
}

export const qfAnalytics = {
  track,
  get reading() {
    return reading;
  },
  get listening() {
    return listening;
  },

  start(createDependencies: () => AnalyticsDependencies | null): void {
    if (client) return;
    safely(() => {
      const deps = createDependencies();
      if (!deps) return;
      const instance = createQfAnalyticsClient({
        ...deps.client,
        getConsent: consent,
        getSignedInAccountId: signedInAccountId,
      });
      const active = AppState.currentState === 'active';
      instance.start(active);
      client = instance;
      reading = createQfReadingTimer({
        ...deps.reader,
        track: props => track('quran_reading_time', props),
      });
      listening = createQfListening({
        track,
        getPlaybackRate: deps.getPlaybackRate,
        now: deps.client.now,
      });
      reading.setAppActive(active);

      let lastConsent = consent();
      function handleConsentChange() {
        const current = consent();
        if (current === 'denied' || lastConsent === 'denied') {
          reading.reset();
          listening.reset();
        }
        lastConsent = current;
        safely(instance.consentChanged);
      }
      useAnalyticsConsentStore.subscribe(handleConsentChange);
      useAnalyticsConsentStore.persist.onFinishHydration(handleConsentChange);
      useBayaanAuthStore.subscribe((state, previous) => {
        if (
          previous.status === 'initializing' &&
          state.status !== 'initializing'
        )
          safely(instance.consentChanged);
        if (
          previous.status === 'signing_in' &&
          state.status === 'authenticated'
        ) {
          track('sign_in', {method: 'quran_foundation'});
        }
      });
    });
  },

  handleAppStateChange(state: AppStateStatus): void {
    const active = state === 'active';
    safely(() => client?.setAppActive(active));
    safely(() => reading.setAppActive(active));
    if (state === 'background') {
      safely(reading.flush);
      safely(listening.checkpoint);
      void qfAnalytics.flush();
    }
  },

  screenViewed(pathname: string, route: string): void {
    // Credit reading to the previous screen before changing the route.
    safely(reading.flush);
    safely(() => client?.screenViewed(pathname, route));
  },

  async flush(): Promise<void> {
    try {
      await client?.flush();
    } catch (error) {
      if (__DEV__) console.warn('[QfAnalytics] Flush failed', error);
    }
  },
};
