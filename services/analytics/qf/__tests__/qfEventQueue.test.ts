// @ai-generated
import {
  createQfEventQueue,
  MAX_EVENT_AGE_MS,
  MAX_QUEUED_EVENTS,
  type QfEnvelope,
} from '../qfEventQueue';
import {memoryStorage} from '@/test-utils/qfMemoryStorage';

const T0 = Date.parse('2026-11-02T09:00:00.000Z');

function event(n: number, overrides: Partial<QfEnvelope> = {}): QfEnvelope {
  return {
    event_id: `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`,
    name: 'page_view',
    version: 1,
    occurred_at: new Date(T0 + n).toISOString(),
    anonymous_id: '1384729145.1791640874',
    session_id: String(T0 / 1000),
    properties: {batch_page_id: 1},
    ...overrides,
  };
}

describe('QF event queue', () => {
  it('persists events and reloads them after a restart, in order', () => {
    const map = new Map<string, string>();
    const queue = createQfEventQueue(memoryStorage(map), () => T0);
    queue.enqueue(event(2), null);
    queue.enqueue(event(1), 'acct');
    const reloaded = createQfEventQueue(memoryStorage(map), () => T0);
    expect(reloaded.size()).toBe(2);
    // Sorted by occurred_at; the account run stops at the guest event.
    expect(reloaded.peekBatch(25).map(r => r.event.event_id)).toEqual([
      event(1).event_id,
    ]);
  });

  it('does not replay a legacy dev build ID in a release', () => {
    const storage = memoryStorage();
    const queue = createQfEventQueue(storage, () => T0);
    queue.enqueue(event(1, {properties: {build_id: 'dev'}}), null);
    const original = __DEV__;
    try {
      (global as unknown as {__DEV__: boolean}).__DEV__ = false;
      expect(createQfEventQueue(storage, () => T0).size()).toBe(0);
    } finally {
      (global as unknown as {__DEV__: boolean}).__DEV__ = original;
    }
  });

  it('keeps at most 5,000 events, dropping the oldest', () => {
    expect(MAX_QUEUED_EVENTS).toBe(5_000);
    const storage = memoryStorage();
    const queue = createQfEventQueue(storage, () => T0);
    for (let n = 1; n <= MAX_QUEUED_EVENTS + 3; n += 1) {
      queue.enqueue(event(n), null);
    }
    expect(queue.size()).toBe(MAX_QUEUED_EVENTS);
    expect(queue.peekBatch(1)[0].event.event_id).toBe(event(4).event_id);
    expect(storage.getAllKeys().filter(k => k.startsWith('q:'))).toHaveLength(
      MAX_QUEUED_EVENTS,
    );
  });

  it('drops events older than 7 days, on load and before sending', () => {
    let now = T0;
    const map = new Map<string, string>();
    const queue = createQfEventQueue(memoryStorage(map), () => now);
    queue.enqueue(event(1), null);
    now = T0 + MAX_EVENT_AGE_MS + 10;
    expect(queue.peekBatch(25)).toEqual([]);
    expect(queue.size()).toBe(0);
    queue.enqueue(event(2, {occurred_at: new Date(T0).toISOString()}), null);
    expect(createQfEventQueue(memoryStorage(map), () => now).size()).toBe(0);
  });

  it('drops malformed records on load', () => {
    const map = new Map([
      ['q:bad', '{not json'],
      ['q:other', JSON.stringify({seq: 1, account: null, event: event(1)})],
    ]);
    const queue = createQfEventQueue(memoryStorage(map), () => T0);
    expect(queue.size()).toBe(0);
    expect(map.size).toBe(0);
  });

  it('groups a request by account and caps it', () => {
    const queue = createQfEventQueue(memoryStorage(), () => T0);
    for (let n = 1; n <= 30; n += 1) queue.enqueue(event(n), null);
    queue.enqueue(event(31), 'acct');
    expect(queue.peekBatch(25)).toHaveLength(25);
    queue.remove(queue.peekBatch(25).map(r => r.event.event_id));
    const rest = queue.peekBatch(25);
    expect(rest).toHaveLength(5);
    expect(rest.every(r => r.account === null)).toBe(true);
  });

  it('fixes batch fields on first send and keeps them on every resend', () => {
    const map = new Map<string, string>();
    const queue = createQfEventQueue(memoryStorage(map), () => T0);
    for (let n = 1; n <= 3; n += 1) {
      queue.enqueue(event(n, {properties: {batch_page_id: 2}}), null);
    }
    const first = queue.peekBatch(25);
    queue.freeze(first);
    const sent = JSON.stringify(first.map(r => r.event));
    expect(first.map(r => r.event.properties)).toEqual([
      {batch_page_id: 2, batch_ordering_id: 1, batch_event_index: 1},
      {batch_page_id: 2, batch_ordering_id: 1, batch_event_index: 2},
      {batch_page_id: 2, batch_ordering_id: 1, batch_event_index: 3},
    ]);

    // A resend after a restart is byte-identical.
    const reloaded = createQfEventQueue(memoryStorage(map), () => T0);
    const again = reloaded.peekBatch(25);
    reloaded.freeze(again);
    expect(JSON.stringify(again.map(r => r.event))).toBe(sent);

    // The page's next request gets the next number.
    reloaded.enqueue(event(4, {properties: {batch_page_id: 2}}), null);
    reloaded.remove(again.map(r => r.event.event_id));
    const next = reloaded.peekBatch(25);
    reloaded.freeze(next);
    expect(next[0].event.properties).toMatchObject({
      batch_ordering_id: 2,
      batch_event_index: 1,
    });
  });

  it('detaches the account and clears events and request counters on opt-out', () => {
    const storage = memoryStorage();
    const queue = createQfEventQueue(storage, () => T0);
    queue.enqueue(event(1), 'acct');
    queue.freeze(queue.peekBatch(25));
    queue.detachAccount([event(1).event_id]);
    expect(queue.peekBatch(25)[0].account).toBeNull();
    queue.clear();
    expect(queue.size()).toBe(0);
    expect(storage.getAllKeys().filter(k => k.startsWith('q:'))).toEqual([]);
    expect(storage.getAllKeys()).toEqual([]);
  });

  it('prunes request counters of sessions with nothing queued', () => {
    const storage = memoryStorage();
    const queue = createQfEventQueue(storage, () => T0);
    queue.enqueue(event(1, {session_id: '111'}), null);
    queue.freeze(queue.peekBatch(25));
    queue.remove([event(1).event_id]);
    queue.enqueue(event(2, {session_id: '222'}), null);
    queue.freeze(queue.peekBatch(25));
    queue.pruneCounters('333');
    expect(storage.getAllKeys().filter(k => k.startsWith('o:'))).toEqual([
      'o:222:1',
    ]);
  });
});
