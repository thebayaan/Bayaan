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
// @ai-start
import {createQfContentTime, type QfContentTime} from './qfContentTime';
import {createQfSegmentTime, type QfSegmentTime} from './qfSegmentTime';
import {mushafRangeOf} from './mushafTimings';
// @ai-end

export interface AnalyticsDependencies {
  client: Omit<QfAnalyticsDeps, 'getConsent' | 'getSignedInAccountId'>;
  reader: Omit<QfReadingTimerDeps, 'track'>;
  getPlaybackRate(): number;
  rangeOf?: QfListeningDeps['rangeOf']; // @ai
  getMushafPlaybackRate?(): number; // @ai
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
// @ai-start
let content: QfContentTime = {
  show: () => 0,
  update: noop,
  hide: noop,
  setAppActive: noop,
  flush: noop,
  reset: noop,
};
const noSegment = {
  start: noop,
  stop: noop,
  progress: noop,
  checkpoint: noop,
  reset: noop,
};
let adhkarListening: QfSegmentTime<'adhkar_listening_time'> = noSegment;
/** The mushaf reader's own audio bar: listening time only. */
let mushafListening: QfListening | null = null;
let practice: QfSegmentTime<'recitation_practice_time'> = noSegment;
/** The time trackers that run while something plays or listens. */
const segments = () => [adhkarListening, practice];
const listeners = () =>
  mushafListening ? [listening, mushafListening] : [listening];
// @ai-end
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
  /** Reading time outside the mushaf reader (study screens, adhkar). */
  get content() {
    return content; // @ai
  },
  // @ai-start
  /** Adhkar audio listening time. */
  get adhkarListening() {
    return adhkarListening;
  },
  /** Recitation practice time (the microphone listening). */
  get practice() {
    return practice;
  },
  /** Listening time of the mushaf reader's audio bar; null before start. */
  get mushafListening() {
    return mushafListening;
  },
  // @ai-end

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
        player: 'main', // @ai
      });
      // @ai-start
      mushafListening = createQfListening({
        track,
        getPlaybackRate: deps.getMushafPlaybackRate ?? (() => 1),
        rangeOf: mushafRangeOf,
        flush: () => void Promise.resolve().then(qfAnalytics.flush),
        now: deps.client.now,
        player: 'mushaf',
      });
      // @ai-end
      reading.setAppActive(active);
      // @ai-start
      content = createQfContentTime({track});
      content.setAppActive(active);
      const segmentDeps = {
        track,
        now: deps.client.now,
        flush: () => void Promise.resolve().then(qfAnalytics.flush),
      };
      adhkarListening = createQfSegmentTime(
        'adhkar_listening_time',
        segmentDeps,
      );
      practice = createQfSegmentTime('recitation_practice_time', segmentDeps);
      // @ai-end

      let lastConsent = consent();
      function handleConsentChange() {
        const current = consent();
        if (current === 'denied' || lastConsent === 'denied') {
          guarded(reading.reset);
          for (const each of listeners()) guarded(each.reset); // @ai
          guarded(content.reset); // @ai
          for (const segment of segments()) guarded(segment.reset); // @ai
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
            qfAnalytics.checkpointAll(); // @ai
            for (const each of listeners()) guarded(each.reset); // @ai
            guarded(reading.reset);
            guarded(content.reset); // @ai
            for (const segment of segments()) guarded(segment.reset); // @ai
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
    guarded(content.setAppActive, active); // @ai
    if (state === 'background') {
      guarded(reading.flush);
      for (const each of listeners()) guarded(each.checkpoint); // @ai
      for (const segment of segments()) guarded(segment.checkpoint); // @ai
      void qfAnalytics.flush();
    }
  },

  screenViewed(pathname: string, route: string): void {
    // Credit reading to the previous screen before changing the route.
    guarded(reading.flush);
    guarded(content.flush); // @ai
    if (client) guarded(client.screenViewed, pathname, route);
  },

  async flush(): Promise<void> {
    if (client) await guarded(client.flush);
  },

  // @ai-start
  /**
   * Send the time every tracker has counted so far under the current owner,
   * and keep counting. Sign-out calls it while the session is still valid.
   */
  checkpointAll(): void {
    for (const each of listeners()) guarded(each.checkpoint);
    guarded(reading.flush);
    guarded(content.flush);
    for (const segment of segments()) guarded(segment.checkpoint);
  },
  // @ai-end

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
