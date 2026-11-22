import {PostHog} from 'posthog-react-native';
import * as Device from 'expo-device';
import {AppState, AppStateStatus} from 'react-native'; // @ai
import {getOrCreateDeviceId} from './deviceId';
import {
  ANALYTICS_EVENTS,
  PlaybackStartedProps,
  PlaybackPausedProps,
  PlaybackResumedProps,
  PlaybackCompletedProps,
  PlaybackSkippedProps,
  PlaybackSeekedProps,
  MeaningfulListenProps,
  RateChangedProps,
  QueueModifiedProps,
  MushafPageOpenedProps,
  MushafPageReadProps,
  MushafSessionEndedProps,
  AdhkarSessionStartedProps,
  AdhkarSessionCompletedProps,
  TasbeehCompletedProps,
  ReciterSelectedProps,
  RewayahChangedProps,
  DownloadStartedProps,
  DownloadCompletedProps,
  PlayRequestedProps, // @ai
  PlaybackFailedProps, // @ai
  DownloadFailedProps, // @ai
  DownloadStalledProps, // @ai
  AmbientToggledProps,
  FavoriteToggledProps,
  PlaylistModifiedProps,
  ShareCreatedProps,
  SearchPerformedProps,
  TranslationViewedProps,
  AppBackgroundedProps,
  RecitationTrackingStartedProps,
  RecitationTrackingLockedProps,
  RecitationTrackingStoppedProps,
  RecitationModelDownloadedProps,
  RecitationTrackingErrorProps,
  RecitationIdentifyStartedProps,
  RecitationIdentifyEndedProps,
} from './events';
import {localAggregationStore} from './LocalAggregationStore';
import {MeaningfulListenTracker} from './MeaningfulListenTracker';
import {ListenSession} from './ListenSession'; // @ai
import {useAnalyticsConsentStore} from '@/store/analyticsConsentStore';

function isAnalyticsEnabled(): boolean {
  return process.env.EXPO_PUBLIC_ANALYTICS_ENABLED !== 'false';
}

/** Drop dev-build and simulator/emulator events, as Sentry's `beforeSend` does (a release sim build has no `__DEV__`). */
const DROP_NON_PROD_INGESTION = __DEV__ || !Device.isDevice;

/**
 * Whether the user currently consents to analytics.
 *
 * Fails CLOSED until the persisted consent store has hydrated: `zustand/persist`
 * loads from AsyncStorage asynchronously, so on a cold launch the in-memory
 * value is the default (`true`) until the stored choice arrives. Returning
 * `false` while un-hydrated guarantees we never emit an event (or identify a
 * person) before the user's saved opt-out is known.
 */
function isConsentGranted(): boolean {
  if (!useAnalyticsConsentStore.persist.hasHydrated()) return false;
  return useAnalyticsConsentStore.getState().analyticsEnabled;
}

class AnalyticsServiceImpl {
  private posthog: PostHog | null = null;
  private deviceId: string = '';
  private enabled: boolean = true;
  private meaningfulListenTracker: MeaningfulListenTracker;
  /** The listening session of the current track. @ai */
  readonly listenSession: ListenSession;
  private sessionStartTime: number = Date.now();
  private sessionListenMs: number = 0;
  // @ai-start
  /**
   * True after a real background, until the next app_opened. A launch that
   * starts in the background counts, so its first `active` sends app_opened.
   */
  private backgrounded = AppState.currentState === 'background';
  // @ai-end
  private readyListeners = new Set<() => void>();
  // @ai Qariah-only. The last setSignedIn() value (`null` before auth resolves), applied again later.
  private signedIn: boolean | null = null;

  constructor() {
    this.meaningfulListenTracker = new MeaningfulListenTracker(
      (props: MeaningfulListenProps) => {
        this.trackMeaningfulListen(props);
      },
    );
    // @ai-start
    this.listenSession = new ListenSession({
      started: props => this.trackPlaybackStarted(props),
      paused: props => this.trackPlaybackPaused(props),
      resumed: props => this.trackPlaybackResumed(props),
      completed: props => this.trackPlaybackCompleted(props),
      skipped: props => this.trackPlaybackSkipped(props),
      listened: (ms, track) => {
        localAggregationStore.addListeningTime(
          localAggregationStore.getToday(),
          ms,
          String(track.surahId),
          track.reciterId,
        );
        this.sessionListenMs += ms;
      },
    });
    // @ai-end
    // Keep the live PostHog instance in lock-step with the consent flag so a
    // caller can never desync the SDK from the store: any change to
    // `analyticsEnabled` (e.g. the Settings → Privacy toggle) pushes straight
    // through to optIn()/optOut().
    useAnalyticsConsentStore.subscribe(state => {
      this.applyConsent(state.analyticsEnabled);
    });
    useAnalyticsConsentStore.persist.onFinishHydration(() => {
      this.notifyIfReady();
    });
  }

  async initialize(): Promise<void> {
    this.enabled = isAnalyticsEnabled();
    if (!this.enabled) {
      this.notifyIfReady();
      return;
    }
    this.deviceId = getOrCreateDeviceId();
    this.sessionStartTime = Date.now();
    this.sessionListenMs = 0;
  }

  setPostHogInstance(instance: PostHog): void {
    if (!this.enabled) return;
    this.posthog = instance;
    // `debug_id` (Settings -> Privacy) is a super property, NOT identify(): no person profile.
    instance.register({
      platform: 'mobile',
      ...(this.deviceId ? {debug_id: this.deviceId} : {}),
    });
    // Honor the user's runtime opt-out choice on the fresh instance — but only
    // once the persisted choice has hydrated, so we don't optIn() on the
    // default before a saved opt-out loads. If already hydrated, apply now;
    // otherwise apply on hydration finish.
    const persist = useAnalyticsConsentStore.persist;
    if (persist.hasHydrated()) {
      this.applyConsent(useAnalyticsConsentStore.getState().analyticsEnabled);
      this.notifyIfReady();
    } else {
      const unsub = persist.onFinishHydration(state => {
        unsub();
        this.applyConsent(state.analyticsEnabled);
      });
    }
  }

  /**
   * Whether an event tracked now reaches its final destination: the saved
   * consent choice is known and, when consent is granted, the PostHog instance
   * is attached. With analytics off or consent declined the event is dropped
   * from PostHog by design, so that also counts as ready. Queued events (widget
   * completions) wait for this before they are drained.
   */
  isReadyToCapture(): boolean {
    if (!useAnalyticsConsentStore.persist.hasHydrated()) return false;
    if (!this.enabled || !isConsentGranted()) return true;
    return this.posthog !== null;
  }

  /** Calls `listener` each time `isReadyToCapture()` may have become true. */
  onReadyToCapture(listener: () => void): () => void {
    this.readyListeners.add(listener);
    return () => {
      this.readyListeners.delete(listener);
    };
  }

  private notifyIfReady(): void {
    if (!this.isReadyToCapture()) return;
    this.readyListeners.forEach(listener => listener());
  }

  /**
   * Apply the user's analytics consent choice to the live PostHog instance.
   * `optIn()`/`optOut()` are persisted by the SDK and respected across launches.
   * Call this whenever the Settings → Privacy toggle changes.
   */
  applyConsent(enabled: boolean): void {
    if (!this.posthog) return;
    // Don't swallow rejections silently — failing to apply an opt-out is
    // privacy-sensitive and should at least surface in logs.
    const applied = enabled ? this.posthog.optIn() : this.posthog.optOut();
    void applied.catch((error: unknown) => {
      console.warn('[Analytics] Failed to apply consent choice:', error);
    });
    // @ai Qariah-only. Re-apply `signed_in` when PostHog connects or consent is granted.
    if (enabled) this.applySignedIn();
  }

  /**
   * @ai Qariah-only. Set the `signed_in` super property (AuthTelemetry calls it). Use
   * registerForSession(), NOT register(): a persisted value is stale on the next launch.
   */
  setSignedIn(signedIn: boolean): void {
    this.signedIn = signedIn;
    this.applySignedIn();
  }

  private applySignedIn(): void {
    if (!this.posthog || this.signedIn === null) return;
    // Same fail-closed consent gate as capture().
    if (!isConsentGranted()) return;
    this.posthog.registerForSession({signed_in: this.signedIn});
  }

  private capture(
    event: string,
    properties: Record<string, string | number | boolean | null>,
    timestamp?: Date,
  ): void {
    // Drop dev-build and simulator/emulator events at the single ingestion chokepoint.
    if (DROP_NON_PROD_INGESTION) return;
    // Respect the user's runtime opt-out (Settings → Privacy) in addition to
    // PostHog's own opt-out state — belt-and-suspenders. Fails closed until the
    // consent store has hydrated.
    if (!isConsentGranted()) return;
    if (timestamp) {
      this.posthog?.capture(event, properties, {timestamp});
      return;
    }
    this.posthog?.capture(event, properties);
  }

  /** @ai Qariah-only. Capture an event named outside the shared `events.ts`, through the same gates. */
  captureDiagnosticEvent(
    event: string,
    properties: Record<string, string | number | boolean | null>,
  ): void {
    this.capture(event, properties);
  }

  // --- Listening ---

  trackPlaybackStarted(props: PlaybackStartedProps): void {
    this.capture(ANALYTICS_EVENTS.PLAYBACK_STARTED, {...props});
  }

  trackPlaybackPaused(props: PlaybackPausedProps): void {
    this.capture(ANALYTICS_EVENTS.PLAYBACK_PAUSED, {...props});
  }

  trackPlaybackResumed(props: PlaybackResumedProps): void {
    this.capture(ANALYTICS_EVENTS.PLAYBACK_RESUMED, {...props});
  }

  trackPlaybackCompleted(props: PlaybackCompletedProps): void {
    this.capture(ANALYTICS_EVENTS.PLAYBACK_COMPLETED, {...props});
  }

  trackPlaybackSkipped(props: PlaybackSkippedProps): void {
    this.capture(ANALYTICS_EVENTS.PLAYBACK_SKIPPED, {...props});
  }

  trackPlaybackSeeked(props: PlaybackSeekedProps): void {
    this.capture(ANALYTICS_EVENTS.PLAYBACK_SEEKED, {...props});
  }

  trackMeaningfulListen(props: MeaningfulListenProps): void {
    this.capture(ANALYTICS_EVENTS.MEANINGFUL_LISTEN, {...props});
    localAggregationStore.incrementMeaningfulListens(
      localAggregationStore.getToday(),
    );
    localAggregationStore.markSurahCompleted(String(props.surah_id));
  }

  trackRateChanged(props: RateChangedProps): void {
    this.capture(ANALYTICS_EVENTS.RATE_CHANGED, {...props});
  }

  trackQueueModified(props: QueueModifiedProps): void {
    this.capture(ANALYTICS_EVENTS.QUEUE_MODIFIED, {...props});
  }

  // --- Mushaf ---

  trackMushafPageOpened(props: MushafPageOpenedProps): void {
    this.capture(ANALYTICS_EVENTS.MUSHAF_PAGE_OPENED, {...props});
  }

  trackMushafPageRead(props: MushafPageReadProps): void {
    this.capture(ANALYTICS_EVENTS.MUSHAF_PAGE_READ, {...props});
    localAggregationStore.addPagesRead(localAggregationStore.getToday(), 1);
  }

  trackMushafSessionEnded(props: MushafSessionEndedProps): void {
    this.capture(ANALYTICS_EVENTS.MUSHAF_SESSION_ENDED, {...props});
    localAggregationStore.addPagesOpened(
      localAggregationStore.getToday(),
      props.pages_opened,
    );
  }

  // --- Adhkar ---

  trackAdhkarSessionStarted(props: AdhkarSessionStartedProps): void {
    this.capture(ANALYTICS_EVENTS.ADHKAR_SESSION_STARTED, {...props});
  }

  /** `completedAt` dates a completion made earlier (a queued widget event). */
  trackAdhkarSessionCompleted(
    props: AdhkarSessionCompletedProps,
    completedAt?: Date,
  ): void {
    this.capture(
      ANALYTICS_EVENTS.ADHKAR_SESSION_COMPLETED,
      {...props},
      completedAt,
    );
    localAggregationStore.incrementAdhkarSessions(
      completedAt
        ? localAggregationStore.dayKey(completedAt)
        : localAggregationStore.getToday(),
    );
  }

  trackTasbeehCompleted(props: TasbeehCompletedProps): void {
    this.capture(ANALYTICS_EVENTS.TASBEEH_COMPLETED, {...props});
    localAggregationStore.addTasbeehCount(
      localAggregationStore.getToday(),
      props.count,
    );
  }

  // --- Feature Usage ---

  trackReciterSelected(props: ReciterSelectedProps): void {
    this.capture(ANALYTICS_EVENTS.RECITER_SELECTED, {...props});
  }

  trackRewayahChanged(props: RewayahChangedProps): void {
    this.capture(ANALYTICS_EVENTS.REWAYAH_CHANGED, {...props});
  }

  trackDownloadStarted(props: DownloadStartedProps): void {
    this.capture(ANALYTICS_EVENTS.DOWNLOAD_STARTED, {...props});
  }

  trackDownloadCompleted(props: DownloadCompletedProps): void {
    this.capture(ANALYTICS_EVENTS.DOWNLOAD_COMPLETED, {...props});
  }

  // @ai-start Why a play or a download did not work (failureTelemetry.ts calls these).
  trackPlayRequested(props: PlayRequestedProps): void {
    this.capture(ANALYTICS_EVENTS.PLAY_REQUESTED, {...props});
  }

  trackPlaybackFailed(props: PlaybackFailedProps): void {
    this.capture(ANALYTICS_EVENTS.PLAYBACK_FAILED, {...props});
  }

  trackDownloadFailed(props: DownloadFailedProps): void {
    this.capture(ANALYTICS_EVENTS.DOWNLOAD_FAILED, {...props});
  }

  trackDownloadStalled(props: DownloadStalledProps): void {
    this.capture(ANALYTICS_EVENTS.DOWNLOAD_STALLED, {...props});
  }
  // @ai-end

  trackAmbientToggled(props: AmbientToggledProps): void {
    this.capture(ANALYTICS_EVENTS.AMBIENT_TOGGLED, {...props});
  }

  trackFavoriteToggled(props: FavoriteToggledProps): void {
    this.capture(ANALYTICS_EVENTS.FAVORITE_TOGGLED, {...props});
  }

  trackPlaylistModified(props: PlaylistModifiedProps): void {
    this.capture(ANALYTICS_EVENTS.PLAYLIST_MODIFIED, {...props});
  }

  trackShareCreated(props: ShareCreatedProps): void {
    this.capture(ANALYTICS_EVENTS.SHARE_CREATED, {...props});
  }

  trackSearchPerformed(props: SearchPerformedProps): void {
    this.capture(ANALYTICS_EVENTS.SEARCH_PERFORMED, {...props});
  }

  trackTranslationViewed(props: TranslationViewedProps): void {
    this.capture(ANALYTICS_EVENTS.TRANSLATION_VIEWED, {...props});
  }

  // --- Lifecycle ---

  trackAppOpened(): void {
    this.backgrounded = false; // @ai
    this.sessionStartTime = Date.now();
    this.sessionListenMs = 0;
    this.capture(ANALYTICS_EVENTS.APP_OPENED, {});
  }

  // @ai-start
  /**
   * The mount's app_opened. While the app is in the background (a CarPlay
   * launch), it sends nothing, and the first `active` sends app_opened.
   */
  trackAppOpenedOnMount(): void {
    if (AppState.currentState === 'background') return;
    this.trackAppOpened();
  }

  /**
   * The AppState listener for app_backgrounded and app_opened. Only
   * `background` is a background. iOS reports `inactive` while the app is
   * still on screen (Control Center, the notification list, the app switcher,
   * a system alert) and on the way to `background`, so `inactive` sends
   * nothing. The mount sends the first app_opened, unless it comes while the
   * app is in the background.
   */
  handleAppStateChange(state: AppStateStatus): void {
    if (state === 'background') {
      if (this.backgrounded) return;
      this.backgrounded = true;
      this.trackAppBackgrounded();
    } else if (state === 'active' && this.backgrounded) {
      this.trackAppOpened();
    }
  }
  // @ai-end

  trackAppBackgrounded(): void {
    const props: AppBackgroundedProps = {
      session_duration_ms: Date.now() - this.sessionStartTime,
      total_listen_ms: this.sessionListenMs,
    };
    this.capture(ANALYTICS_EVENTS.APP_BACKGROUNDED, {...props});
  }

  // --- Identity ---

  identifyUser(userId: string): void {
    // identify() creates a person profile server-side (more sensitive than a
    // generic event), so it must honor the same opt-out / hydration gate.
    if (!isConsentGranted()) return;
    this.posthog?.identify(userId);
  }

  // --- Recitation follow-along ---

  trackRecitationTrackingStarted(props: RecitationTrackingStartedProps): void {
    this.capture(ANALYTICS_EVENTS.RECITATION_TRACKING_STARTED, {...props});
  }

  trackRecitationTrackingLocked(props: RecitationTrackingLockedProps): void {
    this.capture(ANALYTICS_EVENTS.RECITATION_TRACKING_LOCKED, {...props});
  }

  trackRecitationTrackingStopped(props: RecitationTrackingStoppedProps): void {
    this.capture(ANALYTICS_EVENTS.RECITATION_TRACKING_STOPPED, {...props});
  }

  trackRecitationModelDownloaded(props: RecitationModelDownloadedProps): void {
    this.capture(ANALYTICS_EVENTS.RECITATION_MODEL_DOWNLOADED, {...props});
  }

  trackRecitationTrackingError(props: RecitationTrackingErrorProps): void {
    this.capture(ANALYTICS_EVENTS.RECITATION_TRACKING_ERROR, {...props});
  }

  // --- Which ayah? ---

  trackRecitationIdentifyStarted(props: RecitationIdentifyStartedProps): void {
    this.capture(ANALYTICS_EVENTS.RECITATION_IDENTIFY_STARTED, {...props});
  }

  trackRecitationIdentifyEnded(props: RecitationIdentifyEndedProps): void {
    this.capture(ANALYTICS_EVENTS.RECITATION_IDENTIFY_ENDED, {...props});
  }

  // --- Helpers ---

  updatePlaybackProgress(positionMs: number): void {
    this.meaningfulListenTracker.updateProgress(positionMs);
  }

  setTrackDuration(
    totalDurationMs: number,
    surahId: number,
    reciterId: string,
    reciterName: string,
    rewayahId: string,
  ): void {
    this.meaningfulListenTracker.startTracking({
      totalDurationMs,
      surahId,
      reciterId,
      reciterName,
      rewayahId,
    });
  }
}

export const analyticsService = new AnalyticsServiceImpl();
