// @ai-generated
/**
 * Turning analytics off also drops the events Bayaan's relay has not
 * delivered to Quran Foundation yet: `POST /v1/qf/events/opt-out`
 * (bayaan-backend docs/qf-analytics.md, "Opt-out").
 *
 * - Signed in: `{}` with the session purges that account's events on every
 *   device. It needs a live session, so sign-out with analytics off calls it
 *   before the session is revoked.
 * - Guest: the API key is shared, so the relay purges only events the device
 *   names by ID, under its device ID. The app therefore keeps the IDs (and
 *   nothing else) of the events it sent with the API key in the last 7 days,
 *   separate from the queue, which an opt-out clears. An ID is kept from the
 *   moment its request goes out, so a request the opt-out cut off is named
 *   too.
 *
 * Best effort: nothing here blocks the UI. Guest purges are saved and retried
 * with back-off, also after a restart. The account purge is retried while the
 * app runs and analytics stays off; opting back in cancels it, since it would
 * also drop the new events.
 */
import type {QfSessionCredentials} from './QfAnalyticsClient';
import type {QfKeyValueStorage} from './qfIdentity';
import type {QfOptOutBody, QfTransport} from './qfTransport';

export const SENT_ID_RETENTION_MS = 7 * 24 * 60 * 60 * 1000;
export const MAX_SENT_IDS = 5_000;
/** The relay's limit of event IDs per guest purge. */
export const MAX_IDS_PER_PURGE = 500;
export const PURGE_RETRY_MS = 30_000;
const MAX_PURGE_RETRY_MS = 15 * 60_000;
/** Tries of the account purge at sign-out, which has a deadline anyway. */
const SIGN_OUT_ATTEMPTS = 2;
const SIGN_OUT_RETRY_MS = 1_000;

const SENT_KEY = 'sent_guest_ids';
const PENDING_KEY = 'opt_out_purges';

/** Event ID, device ID, first sent (ms). */
type SentId = [string, string, number];

interface GuestPurge {
  anonymous_id: string;
  event_ids: string[];
  /** When the opt-out happened (ms). */
  at: number;
}

function load<T>(
  storage: QfKeyValueStorage,
  key: string,
  valid: (item: unknown) => item is T,
): T[] {
  try {
    const parsed: unknown = JSON.parse(storage.getString(key) ?? '[]');
    return Array.isArray(parsed) ? parsed.filter(valid) : [];
  } catch {
    return [];
  }
}

function save(storage: QfKeyValueStorage, key: string, items: unknown[]) {
  if (items.length === 0) storage.remove(key);
  else storage.set(key, JSON.stringify(items));
}

const isSentId = (item: unknown): item is SentId =>
  Array.isArray(item) &&
  item.length === 3 &&
  typeof item[0] === 'string' &&
  typeof item[1] === 'string' &&
  Number.isFinite(item[2]);

const isGuestPurge = (item: unknown): item is GuestPurge => {
  if (!item || typeof item !== 'object') return false;
  const purge = item as Partial<GuestPurge>;
  return (
    typeof purge.anonymous_id === 'string' &&
    Array.isArray(purge.event_ids) &&
    purge.event_ids.length > 0 &&
    purge.event_ids.every(id => typeof id === 'string') &&
    Number.isFinite(purge.at)
  );
};

export interface QfOptOutPurgeDeps {
  storage: QfKeyValueStorage;
  transport: QfTransport;
  apiKey: string;
  getSession(): Promise<QfSessionCredentials | null>;
  now(): number;
}

export interface QfOptOutPurge {
  /** A request with the API key is about to carry these events. */
  sentAsGuest(events: {event_id: string; anonymous_id: string}[]): void;
  /**
   * Analytics was turned off. `account`: signed in at that moment (undefined
   * while the sign-in is restoring). Runs once `settled` has (the request
   * the opt-out cut off), so the purge comes after it.
   */
  optedOut(
    account: string | null | undefined,
    settled?: Promise<unknown>,
  ): void;
  /** Analytics was turned back on: the account purge must not go now. */
  optedIn(): void;
  /** Sign-out with analytics off: purge the account while its session lives. */
  purgeAccount(): Promise<void>;
  /** Sends guest purges saved by an earlier launch. */
  start(): void;
  dispose(): void;
}

export function createQfOptOutPurge(deps: QfOptOutPurgeDeps): QfOptOutPurge {
  const {storage, transport} = deps;
  let sent: SentId[] | null = null;
  /**
   * The account the pending purge is for; undefined: the one the sign-in
   * being restored turns out to be (bound at its first session lookup).
   */
  let account: {id: string | undefined} | null = null;
  let running = false;
  /** run() was called while running: go again when it ends. */
  let again = false;
  let timer: ReturnType<typeof setTimeout> | null = null;
  let failures = 0;
  let disposed = false;

  function sentIds(): SentId[] {
    const cutoff = deps.now() - SENT_ID_RETENTION_MS;
    sent ??= load(storage, SENT_KEY, isSentId);
    sent = sent.filter(([, , at]) => at > cutoff);
    return sent;
  }

  function schedule(): void {
    if (disposed || timer !== null) return;
    failures += 1;
    const delay = Math.min(
      MAX_PURGE_RETRY_MS,
      PURGE_RETRY_MS * 2 ** (failures - 1),
    );
    timer = setTimeout(() => {
      timer = null;
      void run();
    }, delay);
  }

  async function purgeAccountOnce(): Promise<'done' | 'retry'> {
    const target = account;
    if (!target) return 'done';
    const session = await deps.getSession().catch(() => null);
    if (account !== target) return 'done';
    // Without that account's session nothing can purge its events.
    if (
      !session ||
      (target.id !== undefined && session.accountId !== target.id)
    ) {
      account = null;
      return 'done';
    }
    // @ai-start
    // Opted out while the sign-in was restoring: the account restored is
    // the one that opted out, and a retry never purges a later one.
    target.id = session.accountId;
    // @ai-end
    const outcome = await transport.optOut({}, session.token);
    if (outcome === 'retry') return 'retry';
    if (account === target) account = null;
    return 'done';
  }

  async function run(): Promise<void> {
    if (disposed) return;
    if (running) {
      again = true;
      return;
    }
    running = true;
    again = false;
    try {
      const cutoff = deps.now() - SENT_ID_RETENTION_MS;
      let pending = load(storage, PENDING_KEY, isGuestPurge).filter(
        purge => purge.at > cutoff,
      );
      while (pending.length > 0) {
        const [purge] = pending;
        const body: QfOptOutBody = {
          anonymous_id: purge.anonymous_id,
          event_ids: purge.event_ids,
        };
        const outcome = await transport.optOut(body, deps.apiKey);
        if (outcome === 'retry') {
          // @ai-start
          // Re-read, not `pending`: an opt-out during the request may have
          // added purges, and their IDs are gone from the sent list.
          save(
            storage,
            PENDING_KEY,
            load(storage, PENDING_KEY, isGuestPurge).filter(
              other => other.at > cutoff,
            ),
          );
          // @ai-end
          schedule();
          return;
        }
        // Re-read: an opt-out meanwhile may have added purges.
        pending = load(storage, PENDING_KEY, isGuestPurge).filter(
          other =>
            other.at > cutoff &&
            !(
              other.anonymous_id === purge.anonymous_id &&
              other.event_ids[0] === purge.event_ids[0] &&
              other.at === purge.at
            ),
        );
        save(storage, PENDING_KEY, pending);
      }
      save(storage, PENDING_KEY, pending);
      if ((await purgeAccountOnce()) === 'retry') {
        schedule();
        return;
      }
      failures = 0;
    } catch (error) {
      if (__DEV__) console.warn('[QfAnalytics] Opt-out purge failed', error);
      schedule();
    } finally {
      running = false;
      if (again && timer === null) void run();
    }
  }

  return {
    sentAsGuest(events) {
      const ids = sentIds();
      const known = new Set(ids.map(([id]) => id));
      const now = deps.now();
      for (const {event_id, anonymous_id} of events) {
        if (!known.has(event_id)) ids.push([event_id, anonymous_id, now]);
      }
      if (ids.length > MAX_SENT_IDS) ids.splice(0, ids.length - MAX_SENT_IDS);
      save(storage, SENT_KEY, ids);
    },

    optedOut(signedIn, settled) {
      const byDevice = new Map<string, string[]>();
      for (const [id, anonymousId] of sentIds()) {
        const list = byDevice.get(anonymousId) ?? [];
        list.push(id);
        byDevice.set(anonymousId, list);
      }
      const now = deps.now();
      const pending = load(storage, PENDING_KEY, isGuestPurge);
      for (const [anonymousId, ids] of byDevice) {
        for (let index = 0; index < ids.length; index += MAX_IDS_PER_PURGE) {
          pending.push({
            anonymous_id: anonymousId,
            event_ids: ids.slice(index, index + MAX_IDS_PER_PURGE),
            at: now,
          });
        }
      }
      save(storage, PENDING_KEY, pending);
      sent = [];
      storage.remove(SENT_KEY);
      if (signedIn !== null) account = {id: signedIn};
      failures = 0;
      if (timer !== null) clearTimeout(timer);
      timer = null;
      void Promise.resolve(settled)
        .catch(() => undefined)
        .then(run);
    },

    optedIn() {
      account = null;
    },

    // @ai-start
    async purgeAccount() {
      // The account signing out, bound now: a purge left after a failed
      // sign-out attempt must not go with a later account's session.
      const session = await deps.getSession().catch(() => null);
      if (!session) return;
      const target = {id: session.accountId};
      account = target;
      try {
        for (let attempt = 1; attempt <= SIGN_OUT_ATTEMPTS; attempt += 1) {
          if ((await purgeAccountOnce()) === 'done') return;
          if (attempt < SIGN_OUT_ATTEMPTS)
            await new Promise(resolve =>
              setTimeout(resolve, SIGN_OUT_RETRY_MS),
            );
        }
      } finally {
        // Its session is revoked next: nothing can purge it afterwards.
        if (account === target) account = null;
      }
    },
    // @ai-end

    start() {
      void run();
    },

    dispose() {
      disposed = true;
      if (timer !== null) clearTimeout(timer);
      timer = null;
    },
  };
}
