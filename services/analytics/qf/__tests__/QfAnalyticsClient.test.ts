// @ai-generated
import {
  createQfAnalyticsClient,
  SEND_AT_QUEUED_EVENTS,
  SEND_INTERVAL_MS,
  type QfAnalyticsDeps,
  type QfConsent,
} from '../QfAnalyticsClient';
import type {QfEventsRequestBody, QfSendOutcome} from '../qfTransport';
import {QF_RELAY_FIELDS} from '../qfEventCatalog';
import {ANONYMOUS_ID_PATTERN} from '../qfIdentity';
import {memoryStorage} from '@/test-utils/qfMemoryStorage';

const T0 = Date.parse('2026-11-02T09:15:42.381Z');
const API_KEY = 'byn_test_key';

interface Sent {
  body: QfEventsRequestBody;
  /** The events as serialized when the request went out. */
  json: string;
  credential: string;
}

function setup(
  options: {
    map?: Map<string, string>;
    consent?: QfConsent;
    outcomes?: QfSendOutcome[];
    transport?: boolean;
  } = {},
) {
  let now = T0;
  let consent: QfConsent = options.consent ?? 'granted';
  let account: string | null | undefined = null;
  let session: {token: string; accountId: string} | null = null;
  const outcomes = [...(options.outcomes ?? [])];
  const sent: Sent[] = [];
  let release: (() => void) | null = null;
  let hold = false;
  let id = 0;
  const send = jest.fn(
    async (
      body: QfEventsRequestBody,
      credential: string,
      signal?: AbortSignal,
    ) => {
      expect(signal?.aborted).toBe(false);
      sent.push({body, json: JSON.stringify(body.events), credential});
      if (hold) await new Promise<void>(resolve => (release = resolve));
      return outcomes.shift() ?? {kind: 'accepted' as const, rejected: []};
    },
  );
  const storage = memoryStorage(options.map);
  const deps: QfAnalyticsDeps = {
    storage,
    transport: options.transport === false ? null : {send},
    apiKey: API_KEY,
    getConsent: () => consent,
    getSignedInAccountId: () => account,
    getSession: async () => session,
    getLocale: () => 'en',
    buildId: '2.4.0+1312.a1b2c3d',
    urlScheme: 'bayaan',
    now: () => now,
    randomInt: () => 1384729145,
    uuid: () =>
      `5b0c4e1a-2f7d-4c1e-9a65-${String((id += 1)).padStart(12, '0')}`,
  };
  const client = createQfAnalyticsClient(deps);
  return {
    client,
    send,
    sent,
    storage,
    advance: (ms: number) => {
      now += ms;
    },
    setConsent: (value: QfConsent) => {
      consent = value;
      client.consentChanged();
    },
    signIn: (accountId: string, token: string) => {
      account = accountId;
      session = {accountId, token};
    },
    signOut: () => {
      account = null;
      session = null;
    },
    /** The saved sign-in is being restored at launch. */
    restoring: () => {
      account = undefined;
    },
    holdRequests: () => {
      hold = true;
    },
    releaseRequest: () => {
      hold = false;
      release?.();
    },
  };
}

async function settle() {
  for (let i = 0; i < 10; i += 1) await Promise.resolve();
}

beforeEach(() => jest.useFakeTimers());
afterEach(() => jest.useRealTimers());

describe('QF analytics envelope', () => {
  it('carries the API fields and the context properties, never relay fields', async () => {
    const t = setup();
    t.client.start(true);
    t.client.screenViewed('/reciter/abc', 'home/reciter/[id]');
    t.advance(1500);
    t.client.track('share_clicked', {content_type: 'verse', item_id: '2:255'});
    await t.client.flush();

    const [first, second] = t.sent[0].body.events;
    expect(first).toMatchObject({
      name: 'page_view',
      version: 1,
      occurred_at: '2026-11-02T09:15:42.381Z',
      session_id: String(Math.floor(T0 / 1000)),
      properties: {
        page_location: 'bayaan://home/reciter/[id]',
        locale: 'en',
        build_id: '2.4.0+1312.a1b2c3d',
        session_number: 1,
        batch_page_id: 1,
        batch_ordering_id: 1,
        batch_event_index: 1,
        engagement_time_msec: 0,
      },
    });
    expect(first.anonymous_id).toMatch(ANONYMOUS_ID_PATTERN);
    expect(first.event_id).toMatch(
      /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/,
    );
    expect(second.occurred_at).toMatch(/\.\d{3}Z$/);
    expect(second.properties).toMatchObject({
      content_type: 'verse',
      item_id: '2:255',
      batch_event_index: 2,
      engagement_time_msec: 1500,
    });
    for (const event of t.sent[0].body.events) {
      for (const field of QF_RELAY_FIELDS) {
        expect(event).not.toHaveProperty(field);
        expect(event.properties).not.toHaveProperty(field);
      }
      expect(Object.keys(event.properties).length).toBeLessThanOrEqual(50);
    }
    expect(t.sent[0].body.sent_at).toBe(T0 + 1500);
  });

  it('gives every event its own, strictly increasing millisecond', async () => {
    const t = setup();
    t.client.track('sign_in', {method: 'quran_foundation'});
    t.client.track('sign_out', {method: 'quran_foundation'});
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    const times = t.sent[0].body.events.map(e => Date.parse(e.occurred_at));
    expect(times).toEqual([T0, T0 + 1, T0 + 2]);
  });

  it('leaves out properties that do not apply', async () => {
    const t = setup();
    t.client.track('share', {content_type: 'surah', item_id: undefined});
    await t.client.flush();
    expect(t.sent[0].body.events[0].properties).not.toHaveProperty('item_id');
  });

  it('counts a new page per path shown, once per path', async () => {
    const t = setup();
    t.client.screenViewed('/', 'home');
    t.client.screenViewed('/', 'home'); // a second mount
    t.client.screenViewed('/reciter/a', 'home/reciter/[id]');
    t.client.screenViewed('/reciter/b', 'home/reciter/[id]');
    await t.client.flush();
    expect(t.sent[0].body.events.map(e => e.properties.batch_page_id)).toEqual([
      1, 2, 3,
    ]);
  });

  it('replays the current content once on return only after session expiry', async () => {
    const t = setup();
    t.client.start(true);
    t.client.screenViewed('/reciter/abc', 'home/reciter/[id]');
    t.client.setAppActive(false);
    t.advance(29 * 60_000);
    t.client.track('share_clicked', {content_type: 'verse'});
    t.advance(60_000);
    t.client.setAppActive(true);
    t.client.setAppActive(false);
    t.advance(30 * 60_000);
    t.client.setAppActive(true);
    t.client.setAppActive(true);
    t.client.screenViewed('/reciter/abc', 'home/reciter/[id]');
    await t.client.flush();
    const pages = t.sent[0].body.events.filter(e => e.name === 'page_view');
    expect(
      pages.map(e => [
        e.properties.session_number,
        e.properties.batch_page_id,
        e.properties.item_id,
      ]),
    ).toEqual([
      [1, 1, 'abc'],
      [2, 1, 'abc'],
    ]);
  });

  it('excludes background time from engagement_time_msec', async () => {
    const t = setup();
    t.client.start(true);
    t.client.screenViewed('/', 'home');
    t.advance(5_000);
    t.client.setAppActive(false);
    t.advance(60_000);
    t.client.setAppActive(true);
    t.advance(5_000);
    t.client.track('share_clicked', {content_type: 'surah'});
    await t.client.flush();
    expect(t.sent[0].body.events[1].properties.engagement_time_msec).toBe(
      10_000,
    );
  });

  it('starts a new session after 30 minutes without events', async () => {
    const t = setup();
    t.client.track('sign_in', {method: 'quran_foundation'});
    t.advance(30 * 60_000);
    t.client.track('sign_out', {method: 'quran_foundation'});
    await t.client.flush();
    await t.client.flush();
    const events = t.sent.flatMap(s => s.body.events);
    expect(events[1].session_id).not.toBe(events[0].session_id);
    expect(events[1].properties.session_number).toBe(2);
    expect(events[1].properties.engagement_time_msec).toBe(0);
  });
});

describe('QF analytics gating', () => {
  it('records nothing without a transport (flag off or no Bayaan API)', async () => {
    const t = setup({transport: false});
    t.client.start(true);
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    expect(t.client.isRecording()).toBe(false);
    expect(t.storage.getAllKeys()).toEqual([]);
  });

  it('records nothing after an opt-out', async () => {
    const t = setup({consent: 'denied'});
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    expect(t.send).not.toHaveBeenCalled();
    expect(t.storage.getAllKeys().filter(k => k.startsWith('q:'))).toEqual([]);
  });

  it('holds events until the saved choice loads, then keeps or drops them', async () => {
    const granted = setup({consent: 'unknown'});
    granted.client.track('sign_in', {method: 'quran_foundation'});
    await granted.client.flush();
    expect(granted.send).not.toHaveBeenCalled();
    granted.setConsent('granted');
    await granted.client.flush();
    expect(granted.sent[0].body.events).toHaveLength(1);

    const denied = setup({consent: 'unknown'});
    denied.client.track('sign_in', {method: 'quran_foundation'});
    denied.setConsent('denied');
    denied.setConsent('granted');
    await denied.client.flush();
    expect(denied.send).not.toHaveBeenCalled();
  });

  it('clears the queue and stops sending on opt-out', async () => {
    const t = setup({outcomes: [{kind: 'retry'}]});
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    expect(t.send).toHaveBeenCalledTimes(1);
    t.setConsent('denied');
    expect(t.storage.getAllKeys().filter(k => k.startsWith('q:'))).toEqual([]);
    t.advance(60 * 60_000);
    await t.client.flush();
    t.setConsent('granted');
    await t.client.flush();
    expect(t.send).toHaveBeenCalledTimes(1);
  });

  it('delivers after opting back in despite a background flush while opted out', async () => {
    const t = setup();
    t.client.start(true);
    t.setConsent('denied');
    t.client.setAppActive(false);
    await t.client.flush();
    expect(t.send).not.toHaveBeenCalled();

    t.client.setAppActive(true);
    t.setConsent('granted');
    t.client.screenViewed('/settings', 'settings');
    await t.client.flush();
    expect(t.sent).toHaveLength(1);
    expect(t.sent[0].body.events.map(e => e.name)).toEqual(['page_view']);
  });

  it('holds events until the saved sign-in is restored, then files them under it', async () => {
    const t = setup();
    t.restoring();
    t.client.track('share_clicked', {content_type: 'verse', item_id: '2:255'});
    await t.client.flush();
    expect(t.send).not.toHaveBeenCalled();
    t.signIn('acc-1', 'session-token');
    t.client.consentChanged();
    await t.client.flush();
    expect(t.sent).toHaveLength(1);
    expect(t.sent[0].credential).toBe('session-token');

    const guest = setup();
    guest.restoring();
    guest.client.track('share_clicked', {content_type: 'verse'});
    guest.signOut();
    guest.client.consentChanged();
    await guest.client.flush();
    expect(guest.sent[0].credential).toBe(API_KEY);
  });

  it('rotates identity and starts a fresh session after opting back in', async () => {
    const t = setup();
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    t.advance(2000);
    t.setConsent('denied');
    expect(t.storage.getString('session')).toBeUndefined();
    expect(t.storage.getString('anonymous_id')).not.toBe(
      t.sent[0].body.events[0].anonymous_id,
    );
    t.setConsent('granted');
    t.client.track('sign_out', {method: 'quran_foundation'});
    await t.client.flush();
    expect(
      t.sent.map(s => s.body.events[0].properties.batch_ordering_id),
    ).toEqual([1, 1]);
    expect(t.sent[1].body.events[0].session_id).not.toBe(
      t.sent[0].body.events[0].session_id,
    );
  });

  it('aborts in-flight requests and ignores late results even after opt-in', async () => {
    const t = setup({outcomes: [{kind: 'disabled'}]});
    t.holdRequests();
    t.client.track('sign_in', {method: 'quran_foundation'});
    const pending = t.client.flush();
    t.setConsent('denied');
    expect(t.send.mock.calls[0][2]?.aborted).toBe(true);
    t.setConsent('granted');
    t.releaseRequest();
    await pending;
    t.client.track('sign_out', {method: 'quran_foundation'});
    await t.client.flush();
    expect(t.sent).toHaveLength(2);
    expect(t.sent[1].body.events.map(e => e.name)).toEqual(['sign_out']);
  });

  it('sends and saves nothing when the opt-out comes while the session loads', async () => {
    const t = setup();
    t.signIn('acc-1', 'session-token');
    t.client.track('sign_out', {method: 'quran_foundation'});
    const flushing = t.client.flush();
    t.setConsent('denied');
    t.setConsent('granted');
    await flushing;
    expect(t.send).not.toHaveBeenCalled();
    expect(t.storage.getAllKeys().filter(k => k.startsWith('q:'))).toEqual([]);
  });
});

describe('QF analytics sending', () => {
  it('sends at 20 queued events and otherwise every 10 seconds', async () => {
    const t = setup();
    t.client.start(true);
    for (let n = 1; n < SEND_AT_QUEUED_EVENTS; n += 1) {
      t.client.track('sign_in', {method: 'quran_foundation'});
    }
    await settle();
    expect(t.send).not.toHaveBeenCalled();
    t.client.track('sign_in', {method: 'quran_foundation'});
    await settle();
    expect(t.send).toHaveBeenCalledTimes(1);
    expect(t.sent[0].body.events).toHaveLength(SEND_AT_QUEUED_EVENTS);

    t.client.track('sign_out', {method: 'quran_foundation'});
    jest.advanceTimersByTime(SEND_INTERVAL_MS);
    await settle();
    expect(t.send).toHaveBeenCalledTimes(2);
  });

  it('starts once however many times it is started', async () => {
    const t = setup();
    t.client.start(true);
    t.client.start(true);
    t.client.track('sign_in', {method: 'quran_foundation'});
    t.client.track('sign_out', {method: 'quran_foundation'});
    jest.advanceTimersByTime(SEND_INTERVAL_MS);
    await settle();
    expect(t.send).toHaveBeenCalledTimes(1);
  });

  it('never sends an in-flight event twice', async () => {
    const t = setup();
    t.client.track('sign_in', {method: 'quran_foundation'});
    t.holdRequests();
    const first = t.client.flush();
    const second = t.client.flush();
    await settle();
    expect(t.send).toHaveBeenCalledTimes(1);
    t.releaseRequest();
    await Promise.all([first, second]);
    await t.client.flush();
    expect(t.send).toHaveBeenCalledTimes(1);
  });

  it('stops for this launch on 404 and keeps the queue', async () => {
    const map = new Map<string, string>();
    const t = setup({map, outcomes: [{kind: 'disabled'}]});
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    t.advance(60 * 60_000);
    t.client.track('sign_out', {method: 'quran_foundation'});
    await t.client.flush();
    expect(t.send).toHaveBeenCalledTimes(1);

    const nextLaunch = setup({map});
    await nextLaunch.client.flush();
    expect(nextLaunch.sent[0].body.events.map(e => e.name)).toEqual([
      'sign_in',
      'sign_out',
    ]);
  });

  it('backs off on 429 and resends byte-identical events', async () => {
    const t = setup({outcomes: [{kind: 'retry', retryAfterMs: 30_000}]});
    t.client.track('sign_in', {method: 'quran_foundation'});
    t.client.track('sign_out', {method: 'quran_foundation'});
    await t.client.flush();
    t.advance(20_000);
    await t.client.flush();
    expect(t.send).toHaveBeenCalledTimes(1);
    t.advance(10_000);
    await t.client.flush();
    expect(t.send).toHaveBeenCalledTimes(2);
    expect(t.sent[1].json).toBe(t.sent[0].json);
  });

  it('resends identical events after a restart', async () => {
    const map = new Map<string, string>();
    const t = setup({map, outcomes: [{kind: 'retry'}]});
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    const restarted = setup({map});
    await restarted.client.flush();
    expect(restarted.sent[0].json).toBe(t.sent[0].json);
  });

  it('splits a batch the relay finds too large, then drops a lone one', async () => {
    const t = setup({
      outcomes: [
        {kind: 'too_large'},
        {kind: 'accepted', rejected: []},
        {kind: 'too_large'},
        {kind: 'too_large'},
      ],
    });
    for (let n = 0; n < 4; n += 1) {
      t.client.track('sign_in', {method: 'quran_foundation'});
    }
    await t.client.flush();
    // 4 too large → 2 delivered; 2 too large → 1 too large alone (dropped)
    // → the last one delivered.
    expect(t.sent.map(s => s.body.events.length)).toEqual([4, 2, 2, 1, 1]);
    // The first half kept its batch fields when it was resent.
    expect(JSON.parse(t.sent[1].json)).toEqual(
      JSON.parse(t.sent[0].json).slice(0, 2),
    );
    expect(JSON.parse(t.sent[4].json)[0].event_id).toBe(
      JSON.parse(t.sent[0].json)[3].event_id,
    );
    await t.client.flush();
    expect(t.send).toHaveBeenCalledTimes(5);
  });

  it('drops events the relay rejected, duplicates included', async () => {
    const t = setup({
      outcomes: [
        {
          kind: 'accepted',
          rejected: [{index: 0, field: 'event_id', code: 'duplicate'}],
        },
      ],
    });
    t.client.track('sign_in', {method: 'quran_foundation'});
    t.client.track('sign_out', {method: 'quran_foundation'});
    await t.client.flush();
    await t.client.flush();
    expect(t.send).toHaveBeenCalledTimes(1);
  });

  it('drops a batch the relay refuses as a whole', async () => {
    const t = setup({outcomes: [{kind: 'invalid', status: 422}]});
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    await t.client.flush();
    expect(t.send).toHaveBeenCalledTimes(1);
  });
});

describe('QF analytics accounts', () => {
  it('sends the session only with events that happened while signed in', async () => {
    const t = setup();
    t.client.track('page_view', {});
    t.signIn('acct-a', 'token-a');
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    expect(t.sent.map(s => [s.body.events[0].name, s.credential])).toEqual([
      ['page_view', API_KEY],
      ['sign_in', 'token-a'],
    ]);
  });

  it('never gives a signed-in event to a later account', async () => {
    const t = setup({outcomes: [{kind: 'retry'}]});
    t.signIn('acct-a', 'token-a');
    t.client.track('sign_out', {method: 'quran_foundation'});
    await t.client.flush();
    t.signOut();
    t.signIn('acct-b', 'token-b');
    t.advance(60 * 60_000);
    await t.client.flush();
    expect(t.sent.map(s => s.credential)).toEqual(['token-a', API_KEY]);
  });

  it('resends the same events with the API key when the session is refused', async () => {
    const t = setup({outcomes: [{kind: 'unauthorized'}]});
    t.signIn('acct-a', 'token-a');
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    expect(t.sent.map(s => s.credential)).toEqual(['token-a', API_KEY]);
    expect(t.sent[1].json).toBe(t.sent[0].json);
  });

  it('stops for this launch when the API key is refused', async () => {
    const t = setup({outcomes: [{kind: 'unauthorized'}]});
    t.client.track('sign_in', {method: 'quran_foundation'});
    await t.client.flush();
    t.advance(60 * 60_000);
    await t.client.flush();
    expect(t.send).toHaveBeenCalledTimes(1);
  });
});
