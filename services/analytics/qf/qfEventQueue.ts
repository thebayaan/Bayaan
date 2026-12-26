// @ai-generated
/**
 * Events waiting for the relay, persisted one storage key per event so a
 * batch that could not be sent is resent with the same event IDs after a
 * restart. At most 5,000 are kept (oldest dropped first) and events older
 * than 7 days are dropped, which the relay would refuse.
 */
import type {QfProperties} from './qfEventCatalog';
import type {QfKeyValueStorage} from './qfIdentity';

export const MAX_QUEUED_EVENTS = 5_000;
export const MAX_EVENT_AGE_MS = 7 * 24 * 60 * 60 * 1000;

const RECORD_PREFIX = 'q:';
const ORDERING_PREFIX = 'o:';
const SEQUENCE_KEY = 'q_seq';

/** One event as the relay receives it. */
export interface QfEnvelope {
  event_id: string;
  name: string;
  version: number;
  occurred_at: string;
  anonymous_id: string;
  session_id: string;
  properties: QfProperties;
}

export interface QfQueuedEvent {
  /** Insertion order, so events of one millisecond keep their order. */
  seq: number;
  /**
   * The Bayaan QF account signed in when the event happened, else null.
   * Kept on the device only: it decides whether the request may carry that
   * account's session, so queued guest events never take an account.
   */
  account: string | null;
  event: QfEnvelope;
}

function isRecord(value: unknown): value is QfQueuedEvent {
  if (!value || typeof value !== 'object') return false;
  const record = value as Partial<QfQueuedEvent>;
  const event = record.event as Partial<QfEnvelope> | undefined;
  return (
    Number.isInteger(record.seq) &&
    (record.account === null || typeof record.account === 'string') &&
    !!event &&
    typeof event.event_id === 'string' &&
    typeof event.name === 'string' &&
    Number.isInteger(event.version) &&
    typeof event.occurred_at === 'string' &&
    Number.isFinite(Date.parse(event.occurred_at)) &&
    typeof event.anonymous_id === 'string' &&
    typeof event.session_id === 'string' &&
    !!event.properties &&
    typeof event.properties === 'object' &&
    !Array.isArray(event.properties)
  );
}

export interface QfEventQueue {
  enqueue(event: QfEnvelope, account: string | null): void;
  /**
   * The oldest events that can share one request: a run of events of the
   * same account (or of guests), at most `max`. Drops stale events first.
   */
  peekBatch(max: number): QfQueuedEvent[];
  /**
   * Sets `batch_ordering_id` and `batch_event_index` on the events sent for
   * the first time and persists them, so every resend is identical.
   */
  freeze(batch: QfQueuedEvent[]): void;
  /** The account's session was refused: send these events as a guest's. */
  detachAccount(ids: readonly string[]): void;
  remove(ids: readonly string[]): void;
  clear(): void;
  size(): number;
  /** Forget request counters of sessions with nothing queued. */
  pruneCounters(currentSessionId: string | null): void;
}

export function createQfEventQueue(
  storage: QfKeyValueStorage,
  now: () => number,
): QfEventQueue {
  const records: QfQueuedEvent[] = [];
  let sequence = Number(storage.getString(SEQUENCE_KEY) ?? 0) || 0;

  const keyOf = (id: string) => `${RECORD_PREFIX}${id}`;
  const save = (record: QfQueuedEvent) =>
    storage.set(keyOf(record.event.event_id), JSON.stringify(record));
  const isFresh = (record: QfQueuedEvent) =>
    now() - Date.parse(record.event.occurred_at) <= MAX_EVENT_AGE_MS;

  function drop(index: number): void {
    const [record] = records.splice(index, 1);
    storage.remove(keyOf(record.event.event_id));
  }

  function sort(): void {
    records.sort(
      (a, b) =>
        Date.parse(a.event.occurred_at) - Date.parse(b.event.occurred_at) ||
        a.seq - b.seq,
    );
  }

  function trim(): void {
    while (records.length > MAX_QUEUED_EVENTS) drop(0);
  }

  function dropStale(): void {
    for (let index = records.length - 1; index >= 0; index -= 1) {
      if (!isFresh(records[index])) drop(index);
    }
  }

  // Load what an earlier launch left; malformed or stale records go.
  for (const key of storage.getAllKeys()) {
    if (!key.startsWith(RECORD_PREFIX)) continue;
    let parsed: unknown = null;
    try {
      parsed = JSON.parse(storage.getString(key) ?? 'null');
    } catch {
      parsed = null;
    }
    if (
      !isRecord(parsed) ||
      (!__DEV__ && parsed.event.properties.build_id === 'dev') ||
      key !== keyOf(parsed.event.event_id) ||
      !isFresh(parsed)
    ) {
      storage.remove(key);
      continue;
    }
    records.push(parsed);
    sequence = Math.max(sequence, parsed.seq);
  }
  sort();
  trim();

  function nextOrderingId(sessionId: string, pageId: number): number {
    const key = `${ORDERING_PREFIX}${sessionId}:${pageId}`;
    const next = (Number(storage.getString(key) ?? 0) || 0) + 1;
    storage.set(key, String(next));
    return next;
  }

  return {
    enqueue(event, account) {
      sequence += 1;
      storage.set(SEQUENCE_KEY, String(sequence));
      const record = {seq: sequence, account, event};
      const previous = records[records.length - 1];
      records.push(record);
      save(record);
      // Normally already chronological, even for thousands of offline events.
      if (
        previous &&
        Date.parse(previous.event.occurred_at) > Date.parse(event.occurred_at)
      )
        sort();
      trim();
    },

    peekBatch(max) {
      dropStale();
      const first = records[0];
      if (!first) return [];
      const batch: QfQueuedEvent[] = [];
      for (const record of records) {
        if (batch.length >= max || record.account !== first.account) break;
        batch.push(record);
      }
      return batch;
    },

    freeze(batch) {
      // A record cleared or dropped since it was peeked is never saved back.
      const queued = new Set(records);
      const unassigned = batch.filter(
        record =>
          queued.has(record) &&
          record.event.properties.batch_ordering_id === undefined,
      );
      if (unassigned.length === 0) return;
      // One request number per page of the session in this request, and
      // each event's position among that page's events in it.
      const pages = new Map<string, {orderingId: number; count: number}>();
      for (const record of unassigned) {
        const {session_id: sessionId, properties} = record.event;
        const pageId = Number(properties.batch_page_id) || 1;
        const pageKey = `${sessionId}:${pageId}`;
        let page = pages.get(pageKey);
        if (!page) {
          page = {orderingId: nextOrderingId(sessionId, pageId), count: 0};
          pages.set(pageKey, page);
        }
        page.count += 1;
        properties.batch_ordering_id = page.orderingId;
        properties.batch_event_index = page.count;
        save(record);
      }
    },

    detachAccount(ids) {
      const set = new Set(ids);
      for (const record of records) {
        if (!set.has(record.event.event_id)) continue;
        record.account = null;
        save(record);
      }
    },

    remove(ids) {
      const set = new Set(ids);
      for (let index = records.length - 1; index >= 0; index -= 1) {
        if (set.has(records[index].event.event_id)) drop(index);
      }
    },

    clear() {
      records.length = 0;
      sequence = 0;
      storage.remove(SEQUENCE_KEY);
      for (const key of storage.getAllKeys()) {
        if (key.startsWith(RECORD_PREFIX) || key.startsWith(ORDERING_PREFIX))
          storage.remove(key);
      }
    },

    size: () => records.length,

    pruneCounters(currentSessionId) {
      const keep = new Set(records.map(record => record.event.session_id));
      if (currentSessionId) keep.add(currentSessionId);
      for (const key of storage.getAllKeys()) {
        if (!key.startsWith(ORDERING_PREFIX)) continue;
        const sessionId = key.slice(ORDERING_PREFIX.length).split(':')[0];
        if (!keep.has(sessionId)) storage.remove(key);
      }
    },
  };
}
