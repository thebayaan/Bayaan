// @ai-generated
/**
 * Bayaan's Quran Foundation analytics sink: builds events in the Partner
 * Tracking Standard envelope, keeps them in a persisted queue and sends them
 * to Bayaan's relay. PostHog and Sentry are separate and unchanged.
 *
 * Sending: every 10 seconds, as soon as 20 events are queued, and when the
 * app goes to the background. One request is in flight at a time, so an
 * event is never sent twice at once; a failed request is resent later with
 * the same event IDs and batch fields.
 */
import {
  QF_EVENT_VERSIONS,
  type QfEventName,
  type QfEventProps,
  type QfProperties,
  type QfPropertyValue,
} from './qfEventCatalog';
import {
  currentSessionId,
  getOrCreateAnonymousId,
  resetIdentity,
  sessionExpired,
  startNextPage,
  touchSession,
  type QfKeyValueStorage,
} from './qfIdentity';
import {pageItemId} from './qfRoutes';
import {createQfEventQueue, type QfEnvelope} from './qfEventQueue';
import {createQfOptOutPurge} from './qfOptOutPurge';
import {MAX_REQUEST_BYTES, type QfTransport} from './qfTransport';

export const SEND_AT_QUEUED_EVENTS = 20;
export const SEND_INTERVAL_MS = 10_000;
export const MAX_EVENTS_PER_REQUEST = 25;
export const MAX_BACKOFF_MS = 15 * 60_000;
/** A clock set back by more than this restarts occurred_at from it. */
const CLOCK_ROLLBACK_RESET_MS = 5 * 60_000;
/**
 * Events kept in memory until the saved opt-out choice and the sign-in
 * state (restored at launch) are known.
 */
const MAX_UNDECIDED_EVENTS = 100;

export type QfConsent = 'granted' | 'denied' | 'unknown';

export interface QfSessionCredentials {
  token: string;
  accountId: string;
}

export interface QfAnalyticsDeps {
  storage: QfKeyValueStorage;
  /** null when analytics is off for this build: nothing is recorded. */
  transport: QfTransport | null;
  /** The Bayaan API key: the credential of guest events. */
  apiKey: string;
  /** The analytics opt-out; 'unknown' until its saved value has loaded. */
  getConsent(): QfConsent;
  /**
   * The Bayaan QF account signed in right now, else null; undefined while
   * the saved sign-in is still being restored at launch.
   */
  getSignedInAccountId(): string | null | undefined;
  getSession(): Promise<QfSessionCredentials | null>;
  getLocale(): string;
  buildId: string;
  urlScheme: string;
  now(): number;
  /** Cryptographically random integer from 1 to 2,147,483,647. */
  randomInt(): number;
  uuid(): string;
}

export interface QfAnalyticsClient {
  /** Starts the send timer. Safe to call more than once. */
  start(appActive: boolean): void;
  track<N extends QfEventName>(name: N, props: QfEventProps[N]): void;
  /** A screen was shown; `route` has no IDs (e.g. `home/reciter/[id]`). */
  screenViewed(pathname: string, route: string): void;
  setAppActive(active: boolean): void;
  /**
   * Re-reads the opt-out and the sign-in state: an opt-out clears the
   * queue; events held until both were known are queued.
   */
  consentChanged(): void;
  /** Sends what is queued, as far as the relay lets it. */
  flush(): Promise<void>;
  /** Events are recorded (the build flag is on and the user hasn't opted out). */
  isRecording(): boolean;
  /**
   * Sign-out with analytics off: drops the account's undelivered events on
   * the relay while its session is still valid. Does nothing otherwise.
   */
  purgeAccount(): Promise<void>;
  /** Tests: stop timers. */
  dispose(): void;
}

/** UTF-8 size of a string, rounding a surrogate pair up to 6 bytes. */
function utf8Length(value: string): number {
  let bytes = 0;
  for (let index = 0; index < value.length; index += 1) {
    const code = value.charCodeAt(index);
    bytes += code < 0x80 ? 1 : code < 0x800 ? 2 : 3;
  }
  return bytes;
}

function definedProperties(props: object): QfProperties {
  const result: QfProperties = {};
  for (const [key, value] of Object.entries(props)) {
    // A property that does not apply is left out, never null (§3.4).
    if (value !== undefined && value !== null)
      result[key] = value as QfPropertyValue;
  }
  return result;
}

export function createQfAnalyticsClient(
  deps: QfAnalyticsDeps,
): QfAnalyticsClient {
  const {transport} = deps;
  const queue = transport ? createQfEventQueue(deps.storage, deps.now) : null;
  const purge = transport
    ? createQfOptOutPurge({
        storage: deps.storage,
        transport,
        apiKey: deps.apiKey,
        getSession: deps.getSession,
        now: deps.now,
      })
    : null;
  let started = false;
  let timer: ReturnType<typeof setInterval> | null = null;
  let lastOccurredMs = -Infinity;
  let location = `${deps.urlScheme}://`;
  let lastPathname: string | null = null;
  let itemId: string | undefined;
  let engagedMs = 0;
  let activeSince: number | null = null;
  /** `account` undefined: the sign-in was still being restored. */
  const undecided: {event: QfEnvelope; account: string | null | undefined}[] =
    [];
  let inFlight: Promise<void> | null = null;
  let requests = new AbortController();
  let failures = 0;
  let nextAttemptAt = 0;
  /** Halved on each 413, back to the maximum after a delivery. */
  let maxPerRequest = MAX_EVENTS_PER_REQUEST;
  /** The relay answered 404 (analytics off there): wait for the next launch. */
  let disabledForLaunch = false;
  // @ai-start
  /**
   * The consent consentChanged last saw. Only turning analytics off (from
   * 'granted') purges: a launch with it already off, whose saved choice
   * loads as 'unknown' and then 'denied', must not purge again.
   */
  let lastConsent = deps.getConsent();
  // @ai-end

  /** Strictly increasing milliseconds within this process (§4.4). */
  function stamp(): number {
    const now = deps.now();
    const ms =
      lastOccurredMs - now > CLOCK_ROLLBACK_RESET_MS
        ? now
        : Math.max(now, lastOccurredMs + 1);
    lastOccurredMs = ms;
    return ms;
  }

  /** Foreground milliseconds since the previous event on this screen. */
  function takeEngagement(): number {
    const now = deps.now();
    const ms = engagedMs + (activeSince === null ? 0 : now - activeSince);
    engagedMs = 0;
    if (activeSince !== null) activeSince = now;
    return Math.max(0, Math.round(ms));
  }

  function build(name: QfEventName, props: object): QfEnvelope {
    const nowMs = stamp();
    const session = touchSession(deps.storage, nowMs);
    const isPageView = name === 'page_view';
    const pageId =
      isPageView && !session.isNew
        ? startNextPage(deps.storage)
        : session.pageId;
    const engagement = takeEngagement();
    return {
      event_id: deps.uuid(),
      name,
      version: QF_EVENT_VERSIONS[name],
      occurred_at: new Date(nowMs).toISOString(),
      anonymous_id: getOrCreateAnonymousId(deps.storage, nowMs, deps.randomInt),
      session_id: session.sessionId,
      properties: {
        ...definedProperties(props),
        page_location: location,
        locale: deps.getLocale(),
        build_id: deps.buildId,
        session_number: session.sessionNumber,
        batch_page_id: pageId,
        // The first event of a screen (or of a session) carries 0.
        engagement_time_msec: isPageView || session.isNew ? 0 : engagement,
      },
    };
  }

  function enqueue(event: QfEnvelope, account: string | null): void {
    if (!queue) return;
    queue.enqueue(event, account);
    if (queue.size() >= SEND_AT_QUEUED_EVENTS) void flush();
  }

  function canSend(): boolean {
    return (
      !!queue &&
      !!transport &&
      !disabledForLaunch &&
      deps.getConsent() === 'granted' &&
      deps.now() >= nextAttemptAt
    );
  }

  function backOff(retryAfterMs?: number): void {
    failures += 1;
    const delay = Math.min(
      MAX_BACKOFF_MS,
      SEND_INTERVAL_MS * 2 ** (failures - 1),
    );
    nextAttemptAt = deps.now() + Math.max(delay, retryAfterMs ?? 0);
  }

  /** The leading events whose request body stays under the relay's limit. */
  function withinRequestLimit<T extends {event: QfEnvelope}>(batch: T[]): T[] {
    // Room for sent_at and the batch fields set on first send.
    let bytes = 64;
    const fitting: T[] = [];
    for (const record of batch) {
      bytes += utf8Length(JSON.stringify(record.event)) + 96;
      if (fitting.length > 0 && bytes > MAX_REQUEST_BYTES) break;
      fitting.push(record);
    }
    return fitting;
  }

  async function sendQueued(signal: AbortSignal): Promise<void> {
    while (canSend() && queue && transport) {
      const batch = withinRequestLimit(queue.peekBatch(maxPerRequest));
      if (batch.length === 0) {
        queue.pruneCounters(currentSessionId(deps.storage));
        return;
      }
      // Signed-in events go with the session of the account they happened
      // under, guest events with the API key: one credential per request,
      // and a later account never takes earlier events (§4.2). Without that
      // session (signed out meanwhile) they are delivered as a guest's.
      const account = batch[0].account;
      let sessionToken: string | null = null;
      if (account) {
        const session = await deps.getSession().catch(() => null);
        // An opt-out meanwhile cleared the queue: send nothing more.
        if (signal.aborted || !canSend()) return;
        if (session?.accountId === account) sessionToken = session.token;
      }
      queue.freeze(batch);
      const ids = batch.map(record => record.event.event_id);
      // Kept for a guest purge before the request goes out.
      if (!sessionToken) purge?.sentAsGuest(batch.map(record => record.event));
      const outcome = await transport.send(
        {sent_at: deps.now(), events: batch.map(record => record.event)},
        sessionToken ?? deps.apiKey,
        signal,
      );
      // A late response cannot affect the queue after a new opt-in.
      if (signal.aborted) return;
      switch (outcome.kind) {
        case 'accepted':
          // Rejected events (`duplicate` included, which the relay already
          // holds) will never be accepted as they are: they go too.
          if (__DEV__ && outcome.rejected.length > 0)
            console.warn(
              '[QfAnalytics] Relay rejected events',
              outcome.rejected.map(r => `${r.field}:${r.code}`),
            );
          queue.remove(ids);
          failures = 0;
          nextAttemptAt = 0;
          maxPerRequest = MAX_EVENTS_PER_REQUEST;
          break;
        case 'invalid':
          // The relay refuses this request as a whole; resending can't help.
          // Only the field name is logged, never values.
          if (__DEV__)
            console.warn(
              '[QfAnalytics] Relay refused a batch',
              outcome.status,
              outcome.field ?? '',
            );
          queue.remove(ids);
          break;
        case 'too_large':
          if (batch.length === 1) {
            queue.remove(ids);
            break;
          }
          maxPerRequest = Math.max(1, Math.floor(batch.length / 2));
          break;
        case 'unauthorized':
          if (sessionToken) {
            // The session expired: resend the same events with the API key.
            queue.detachAccount(ids);
            break;
          }
          // The API key itself was refused: wait for the next launch.
          disabledForLaunch = true;
          return;
        case 'disabled':
          disabledForLaunch = true;
          return;
        case 'retry':
          backOff(outcome.retryAfterMs);
          return;
      }
    }
  }

  function flush(): Promise<void> {
    const {signal} = requests;
    try {
      if (signal.aborted || !canSend()) return Promise.resolve();
    } catch (error) {
      // The periodic sender also calls flush directly, outside the facade.
      if (__DEV__) console.warn('[QfAnalytics] Send check failed', error);
      return Promise.resolve();
    }
    if (inFlight) return inFlight;
    inFlight = sendQueued(signal)
      .catch(error => {
        if (signal.aborted) return;
        if (__DEV__) console.warn('[QfAnalytics] Send failed', error);
        backOff();
      })
      .finally(() => {
        if (!signal.aborted) inFlight = null;
      });
    return inFlight;
  }

  function setAppActive(active: boolean): void {
    const now = deps.now();
    if (active && activeSince === null) {
      activeSince = now;
      if (lastPathname !== null && sessionExpired(deps.storage, now))
        track('page_view', {item_id: itemId});
    }
    if (!active && activeSince !== null) {
      engagedMs += Math.max(0, now - activeSince);
      activeSince = null;
    }
  }

  function consentChanged(): void {
    const consent = deps.getConsent();
    const turnedOff = lastConsent === 'granted' && consent === 'denied'; // @ai
    lastConsent = consent; // @ai
    if (consent === 'denied') {
      if (!queue || requests.signal.aborted) return;
      const cutOff = inFlight;
      requests.abort();
      inFlight = null;
      undecided.length = 0;
      failures = nextAttemptAt = 0;
      maxPerRequest = MAX_EVENTS_PER_REQUEST;
      lastPathname = null;
      queue.clear();
      resetIdentity(deps.storage, deps.now(), deps.randomInt);
      if (turnedOff)
        purge?.optedOut(deps.getSignedInAccountId(), cutOff ?? undefined); // @ai
      return;
    }
    if (consent !== 'granted') return;
    if (requests.signal.aborted) {
      requests = new AbortController();
      inFlight = null;
      purge?.optedIn();
    }
    if (undecided.length === 0) return;
    const current = deps.getSignedInAccountId();
    // Held while the sign-in was restoring: they wait for its outcome.
    if (current === undefined && undecided.some(e => e.account === undefined))
      return;
    for (const {event, account} of undecided.splice(0)) {
      enqueue(event, account === undefined ? (current ?? null) : account);
    }
  }

  function track<N extends QfEventName>(name: N, props: QfEventProps[N]) {
    if (!queue) return;
    const consent = deps.getConsent();
    if (consent === 'denied') return;
    const event = build(name, props);
    // Signed in or not is decided when the event happens (§4.2).
    const account = deps.getSignedInAccountId();
    if (consent === 'unknown' || account === undefined) {
      undecided.push({event, account});
      if (undecided.length > MAX_UNDECIDED_EVENTS) undecided.shift();
      return;
    }
    if (undecided.length > 0) consentChanged();
    enqueue(event, account);
  }

  return {
    start(appActive) {
      if (started || !queue) return;
      started = true;
      if (deps.getConsent() !== 'denied')
        getOrCreateAnonymousId(deps.storage, deps.now(), deps.randomInt);
      setAppActive(appActive);
      consentChanged();
      timer = setInterval(() => {
        if (queue.size() > 0) void flush();
      }, SEND_INTERVAL_MS);
      purge?.start();
      if (queue.size() > 0) void flush();
    },

    track,

    screenViewed(pathname, route) {
      // A screen mounted twice, or re-rendered, is one page view.
      if (pathname === lastPathname) return;
      lastPathname = pathname;
      location = `${deps.urlScheme}://${route}`;
      itemId = pageItemId(pathname, route);
      track('page_view', {item_id: itemId});
    },

    setAppActive,
    consentChanged,
    flush,

    isRecording: () => !!queue && deps.getConsent() !== 'denied',

    async purgeAccount() {
      if (purge && deps.getConsent() === 'denied') await purge.purgeAccount();
    },

    dispose() {
      if (timer !== null) clearInterval(timer);
      timer = null;
      started = false;
      purge?.dispose();
    },
  };
}
