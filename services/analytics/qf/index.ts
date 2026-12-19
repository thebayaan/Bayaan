import {AppState, type AppStateStatus} from 'react-native';
import {useAnalyticsConsentStore} from '@/store/analyticsConsentStore';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {
  createQfAnalyticsClient,
  type QfAnalyticsClient,
  type QfAnalyticsDeps,
  type QfConsent,
} from './QfAnalyticsClient';
import {guarded} from './guarded';
// @ai-start
import {
  createQfListening,
  type QfListening,
  type QfListeningDeps,
} from './qfListening';
// @ai-end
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
  rangeOf?: QfListeningDeps['rangeOf']; // @ai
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
  // @ai-start
  progress: noop,
  seeked: noop,
  // @ai-end
  checkpoint: noop,
  reset: noop,
};
let client: QfAnalyticsClient | undefined;

function track<N extends QfEventName>(name: N, props: QfEventProps[N]): void {
  if (client) guarded(client.track, name, props);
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
    guarded(() => {
      const deps = createDependencies();
      if (!deps) return;
      let account = signedInAccountId();
      const instance = createQfAnalyticsClient({
        ...deps.client,
        getConsent: consent,
        getSignedInAccountId: () => account,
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
        // @ai-start
        rangeOf: deps.rangeOf,
        // After the current call stack, so an action event that follows
        // the listening time (a pause, a skip) goes in the same request.
        flush: () => void Promise.resolve().then(qfAnalytics.flush),
        // @ai-end
        now: deps.client.now,
      });
      reading.setAppActive(active);

      let lastConsent = consent();
      function handleConsentChange() {
        const current = consent();
        if (current === 'denied' || lastConsent === 'denied') {
          guarded(reading.reset);
          guarded(listening.reset);
        }
        lastConsent = current;
        guarded(instance.consentChanged);
      }
      useAnalyticsConsentStore.subscribe(handleConsentChange);
      useAnalyticsConsentStore.persist.onFinishHydration(handleConsentChange);
      useBayaanAuthStore.subscribe((state, previous) => {
        const next = signedInAccountId();
        if (account !== next) {
          // Close time under its original owner before switching attribution.
          // During session restoration the owner is still undecided.
          if (account !== undefined) {
            guarded(listening.checkpoint);
            guarded(reading.flush);
            guarded(listening.reset);
            guarded(reading.reset);
          }
          account = next;
        }
        if (
          previous.status === 'initializing' &&
          state.status !== 'initializing'
        )
          guarded(instance.consentChanged);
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
    if (client) guarded(client.setAppActive, active);
    guarded(reading.setAppActive, active);
    if (state === 'background') {
      guarded(reading.flush);
      guarded(listening.checkpoint);
      void qfAnalytics.flush();
    }
  },

  screenViewed(pathname: string, route: string): void {
    // Credit reading to the previous screen before changing the route.
    guarded(reading.flush);
    if (client) guarded(client.screenViewed, pathname, route);
  },

  async flush(): Promise<void> {
    if (client) await guarded(client.flush);
  },

  // @ai-start
  /**
   * Call before revoking the session at sign-out: with analytics off, the
   * relay drops the account's undelivered events. Never rejects.
   */
  async purgeAccount(): Promise<void> {
    if (client) await guarded(client.purgeAccount);
  },
  // @ai-end
};
