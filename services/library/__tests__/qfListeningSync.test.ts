// @ai-generated
import {BayaanSettingsApiError} from '@/services/settings/bayaanSettingsApiClient';
import {useAccountListeningStore} from '@/services/library/accountListeningStore';
import {listeningDaysForDisplay} from '@/services/library/qfListeningAdapters';
import {
  addsListeningDays,
  dayNumber,
  dayStart,
  decodeListeningDays,
  encodeListeningDays,
  listeningDaysAt,
  listeningDaysFromDaily,
  listeningDaysSince,
  playCountsFromListeningDays,
  type ListeningDays,
} from '@/services/library/qfListeningDays';
import {
  carryListeningShare,
  claimListeningShare,
  createQfListeningSyncStorage,
  followAuthForListening,
  purgeListeningDays,
  syncListeningDays,
  type ListeningOwner,
  type QfListeningSyncDeps,
} from '@/services/library/qfListeningSync';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';

jest.mock('expo-crypto', () => ({
  randomUUID: () => 'uuid',
  CryptoDigestAlgorithm: {SHA256: 'SHA-256'},
  // A sign-in's hash, readable in tests: 'h:<token>'.
  digestStringAsync: async (_algorithm: string, value: string) => `h:${value}`,
}));
/** This device's daily history, by date (see qfListeningAdapters.ts). */
const mockDaily = new Map<string, Record<string, number>>();
jest.mock('@/services/analytics/LocalAggregationStore', () => ({
  localAggregationStore: {
    getDailyAggregate: (date: string) => {
      const surahs = mockDaily.get(date);
      return surahs ? {date, surahs} : null;
    },
  },
}));

const MINUTE = 60_000;
const DAY = dayNumber('2026-12-14')!;

function days(d: number, entries: [number, number][]): ListeningDays {
  return {d, v: new Map(entries)};
}

describe('listening days', () => {
  it('counts the days each surah got at least a minute of listening', () => {
    const local = listeningDaysFromDaily(
      [
        {date: '2026-10-01', surahs: {'18': 20 * MINUTE, '36': 30_000}},
        {date: '2026-10-03', surahs: {'18': MINUTE, '36': 5 * MINUTE}},
        {date: '2026-10-02', surahs: {'18': 3 * MINUTE}},
      ],
      dayNumber('2026-10-03')!,
    );
    expect(encodeListeningDays(local)).toEqual({
      d: dayNumber('2026-10-03'),
      v: [
        [18, 0b111],
        [36, 0b1],
      ],
    });
    expect(playCountsFromListeningDays(local)).toEqual([
      {surahId: 18, count: 3, lastPlayed: new Date(2026, 9, 3).getTime()},
      {surahId: 36, count: 1, lastPlayed: new Date(2026, 9, 3).getTime()},
    ]);
  });

  it('skips malformed dates, surah ids and days outside the window', () => {
    expect(
      listeningDaysFromDaily(
        [
          {date: 'not-a-date', surahs: {'18': 10 * MINUTE}},
          {date: '2026-02-30', surahs: {'18': 10 * MINUTE}},
          {date: '2026-12-01', surahs: {abc: 10 * MINUTE, '115': 10 * MINUTE}},
          {date: '2026-11-14', surahs: {'18': 10 * MINUTE}},
          {date: '2026-12-15', surahs: {'18': 10 * MINUTE}},
        ],
        DAY,
      ).v.size,
    ).toBe(0);
  });

  it('maps day numbers to local midnight', () => {
    expect(dayStart(DAY)).toBe(new Date(2026, 11, 14).getTime());
  });

  it('merges by absolute day over a window, so nothing is double counted', () => {
    const a = days(DAY, [
      [18, 0b101],
      [36, 1 << 29],
    ]);
    const b = days(DAY - 1, [
      [18, 0b1],
      [67, 1 << 29],
    ]);
    const merged = listeningDaysAt(DAY, a, b);
    // b's day DAY-1 is bit 1 in a's frame; 67's day fell out of the window.
    expect(encodeListeningDays(merged)).toEqual({
      d: DAY,
      v: [
        [18, 0b111],
        [36, 1 << 29],
      ],
    });
    expect(listeningDaysAt(DAY, merged, b)).toEqual(merged);
    expect(listeningDaysAt(DAY, b, a)).toEqual(merged);
  });

  it('finds added days by absolute day, not by when it was written', () => {
    expect(
      addsListeningDays(days(DAY, [[1, 0b10]]), days(DAY - 1, [[1, 1]])),
    ).toBe(false);
    expect(
      addsListeningDays(days(DAY, [[1, 0b11]]), days(DAY - 1, [[1, 1]])),
    ).toBe(true);
    // Fewer days, or only a newer date, adds nothing.
    expect(
      addsListeningDays(days(DAY + 1, [[1, 0b100]]), days(DAY, [[1, 0b11]])),
    ).toBe(false);
    expect(addsListeningDays(days(DAY, []), null)).toBe(false);
  });

  it('keeps only the days from a given day on', () => {
    const all = days(DAY, [
      [1, 0b1011],
      [2, 0b1000],
    ]);
    expect(encodeListeningDays(listeningDaysSince(all, DAY - 1)).v).toEqual([
      [1, 0b11],
    ]);
    expect(listeningDaysSince(all, DAY + 1).v.size).toBe(0);
    expect(listeningDaysSince(all, 0)).toBe(all);
  });

  it('decodes only the exact wire shape', () => {
    const good = {
      d: DAY,
      v: [
        [1, 1],
        [114, 2 ** 30 - 1],
      ],
    };
    expect(encodeListeningDays(decodeListeningDays(good)!)).toEqual(good);
    for (const bad of [
      null,
      [],
      {d: DAY},
      {d: DAY, v: [], extra: 1},
      {d: -1, v: []},
      {d: 1.5, v: []},
      {d: DAY, v: [[0, 1]]},
      {d: DAY, v: [[1, 0]]},
      {d: DAY, v: [[1, 2 ** 30]]},
      {
        d: DAY,
        v: [
          [1, 1],
          [1, 2],
        ],
      },
      {d: DAY, v: [['1', 1]]},
    ]) {
      expect(decodeListeningDays(bad)).toBeUndefined();
    }
  });

  it('fits every surah on every day in about 2 KB', () => {
    const full = days(
      100_000,
      Array.from(
        {length: 114},
        (_, i) => [i + 1, 2 ** 30 - 1] as [number, number],
      ),
    );
    const bytes = JSON.stringify({
      value: encodeListeningDays(full),
      schemaVersion: 1,
    }).length;
    expect(bytes).toBeLessThan(2_200);
  });
});

/** The document's days as absolute `[surah, day]` pairs. */
function absoluteDays(value: unknown): [number, number][] {
  const decoded = decodeListeningDays(value)!;
  const pairs: [number, number][] = [];
  for (const [surah, mask] of decoded.v) {
    for (let back = 0; back < 30; back++) {
      if (mask & (1 << back)) pairs.push([surah, decoded.d - back]);
    }
  }
  return pairs.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
}

/** An in-memory App State `progress` collection shared by devices. */
function server(options: {enabled?: string[]} = {}) {
  let document: {etag: string; value: unknown; readOnly?: boolean} | null =
    null;
  let version = 0;
  const puts: unknown[] = [];
  const api: QfListeningSyncDeps['api'] = {
    getAppStateCollections: async () =>
      options.enabled ?? ['settings', 'progress'],
    listLibrary: async (_token, collection) => {
      expect(collection).toBe('progress');
      return document ? [{key: 'listening', readOnly: false, ...document}] : [];
    },
    putLibrary: async (_token, input) => {
      expect(input).toMatchObject({collection: 'progress', key: 'listening'});
      if ((input.etag ?? null) !== (document?.etag ?? null)) {
        throw new BayaanSettingsApiError(412, 'precondition_failed');
      }
      puts.push(input.value);
      document = {etag: `"e${++version}"`, value: input.value};
      return document.etag;
    },
  };
  return {
    api,
    puts,
    get value() {
      return document?.value;
    },
    set document(next: {etag: string; value: unknown; readOnly?: boolean}) {
      document = next;
    },
  };
}

function memoryStore() {
  const map = new Map<string, string>();
  return {
    map,
    getItem: async (key: string) => map.get(key) ?? null,
    setItem: async (key: string, value: string) => void map.set(key, value),
    removeItem: async (key: string) => void map.delete(key),
    getAllKeys: async () => [...map.keys()],
  };
}

/**
 * A device with its own listening days. By default sign-in 's1' of 'acct'
 * claimed it long ago, so all of them are its own; pass null for a device
 * never claimed.
 */
function device(
  api: QfListeningSyncDeps['api'],
  own: ListeningDays,
  today = DAY,
  owner: ListeningOwner | null = {accountId: 'acct', signIn: 's1', since: 0},
) {
  const published: (ListeningDays | null)[] = [];
  const store = memoryStore();
  if (owner) store.map.set('qf-listening-owner-v1', JSON.stringify(owner));
  let local = own;
  const deps: QfListeningSyncDeps = {
    api,
    storage: createQfListeningSyncStorage(store),
    today: () => today,
    readLocal: () => local,
    publish: (_account, value) => void published.push(value),
  };
  return {
    store,
    storage: deps.storage,
    published,
    setLocal: (next: ListeningDays) => void (local = next),
    setToday: (next: number) => void (today = next),
    owner: () => JSON.parse(store.map.get('qf-listening-owner-v1')!),
    // As syncAccountLibrary runs it: claim once, then sync with `since`.
    sync: async (accountId = 'acct', signIn = 's1', isUiCurrent = () => true) =>
      syncListeningDays(deps, {
        accountId,
        sessionToken: 't',
        isCurrent: () => true,
        isUiCurrent,
        since: await claimListeningShare(
          deps.storage,
          {accountId, signIn},
          today,
        ),
      }),
  };
}

describe('syncListeningDays', () => {
  it('caches owned listening days without publishing a stale round', async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, [[18, 1]]));
    await a.sync('acct', 's1', () => false);
    expect(a.store.map.get('qf-listening-sync-v1:acct')).toBe(
      JSON.stringify({d: DAY, v: [[18, 1]]}),
    );
    expect(a.published).toEqual([]);
  });

  it('converges two devices on the union of their days', async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, [[18, 0b1]]));
    const b = device(
      qf.api,
      days(DAY, [
        [18, 0b10],
        [36, 0b1],
      ]),
    );
    expect(await a.sync()).toEqual({rerun: false, unavailable: false});
    expect(await b.sync()).toEqual({rerun: false, unavailable: false});
    expect(await a.sync()).toEqual({rerun: false, unavailable: false});
    expect(qf.value).toEqual({
      d: DAY,
      v: [
        [18, 0b11],
        [36, 0b1],
      ],
    });
    // A's last round only read: nothing new to add.
    expect(qf.puts).toHaveLength(2);
    expect(encodeListeningDays(a.published.at(-1)!)).toEqual(qf.value);
  });

  it('settles a 412 on the next round by taking the union again', async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, [[1, 1]]));
    const b = device(qf.api, days(DAY, [[2, 1]]));
    await a.sync();
    qf.document = {etag: '"other"', value: {d: DAY, v: [[3, 1]]}};
    // B read nothing earlier: simulate its stale write by syncing against a
    // document that moves under it.
    const original = qf.api.listLibrary;
    qf.api.listLibrary = async (...args) => {
      const listed = await original(...args);
      qf.document = {
        etag: '"moved"',
        value: {
          d: DAY,
          v: [
            [3, 1],
            [4, 1],
          ],
        },
      };
      return listed;
    };
    b.store.map.set(
      'qf-listening-sync-v1:acct',
      JSON.stringify({d: DAY, v: [[5, 1]]}),
    );
    expect(await b.sync()).toEqual({rerun: true, unavailable: false});
    // The cached copy stays; the remote that lost the race is never shown.
    expect(b.store.map.get('qf-listening-sync-v1:acct')).toBe(
      JSON.stringify({d: DAY, v: [[5, 1]]}),
    );
    expect(b.published).toEqual([]);
    qf.api.listLibrary = original;
    expect(await b.sync()).toEqual({rerun: false, unavailable: false});
    expect(qf.value).toEqual({
      d: DAY,
      v: [
        [2, 1],
        [3, 1],
        [4, 1],
      ],
    });
  });

  it('skips the collection until Quran Foundation enables it', async () => {
    const qf = server({enabled: ['settings', 'library']});
    const a = device(qf.api, days(DAY, [[1, 1]]));
    expect(await a.sync()).toEqual({rerun: false, unavailable: true});
    expect(qf.puts).toEqual([]);
  });

  it('treats an older backend rejecting the collection as unavailable', async () => {
    const qf = server();
    qf.api.listLibrary = async () => {
      throw new BayaanSettingsApiError(403, 'QF_SETTINGS_DISABLED');
    };
    const a = device(qf.api, days(DAY, [[1, 1]]));
    expect(await a.sync()).toEqual({rerun: false, unavailable: true});
  });

  it('never overwrites a document it cannot read', async () => {
    const qf = server();
    qf.document = {etag: '"v2"', value: undefined, readOnly: true};
    const a = device(qf.api, days(DAY, [[1, 1]]));
    await a.sync();
    expect(qf.puts).toEqual([]);
  });

  it("still adds this device's days to a document dated ahead", async () => {
    const qf = server();
    qf.document = {etag: '"ahead"', value: {d: DAY + 5, v: [[9, 1]]}};
    const a = device(qf.api, days(DAY, [[1, 1]]));
    expect(await a.sync()).toEqual({rerun: false, unavailable: false});
    expect(absoluteDays(qf.value)).toEqual([
      [1, DAY],
      [9, DAY + 5],
    ]);
    expect(encodeListeningDays(a.published.at(-1)!)).toEqual(qf.value);
  });

  it("keeps the account's days on a device three days behind", async () => {
    const qf = server();
    qf.document = {
      etag: '"right"',
      value: {
        d: DAY + 3,
        v: [
          [9, 0b1],
          [10, 0b1000],
        ],
      },
    };
    const slow = device(qf.api, days(DAY, [[1, 1]]));
    await slow.sync();
    expect(absoluteDays(qf.value)).toEqual([
      [1, DAY],
      [9, DAY + 3],
      [10, DAY],
    ]);
    // Nothing new on the next round.
    await slow.sync();
    expect(qf.puts).toHaveLength(1);
  });

  it("never moves the document's date backward", async () => {
    const qf = server();
    const right = device(qf.api, days(DAY, [[2, 0b11]]), DAY);
    const fast = device(qf.api, days(DAY + 5, [[1, 1]]), DAY + 5);
    await right.sync();
    await fast.sync();
    await right.sync();
    // Five days ahead, the window still holds both devices' days.
    expect(absoluteDays(qf.value)).toEqual([
      [1, DAY + 5],
      [2, DAY - 1],
      [2, DAY],
    ]);
    expect(decodeListeningDays(qf.value)!.d).toBe(DAY + 5);
    expect(qf.puts).toHaveLength(2);
  });

  it('settles with a device far ahead instead of rewriting forever', async () => {
    const qf = server();
    const right = device(qf.api, days(DAY, [[2, 1]]), DAY);
    const fast = device(qf.api, days(DAY + 400, [[1, 1]]), DAY + 400);
    for (let round = 0; round < 3; round++) {
      await right.sync();
      await fast.sync();
    }
    // The accepted cost: the correct device's days fall out of the window,
    // but it still shows them from its own history.
    expect(absoluteDays(qf.value)).toEqual([[1, DAY + 400]]);
    expect(qf.puts).toHaveLength(2);
  });

  it('does not write when only the date would change', async () => {
    const qf = server();
    qf.document = {etag: '"old"', value: {d: DAY - 3, v: [[9, 1]]}};
    const a = device(qf.api, days(DAY, [[9, 0b1000]]));
    await a.sync();
    expect(qf.puts).toEqual([]);
    expect(encodeListeningDays(a.published.at(-1)!)).toEqual({
      d: DAY,
      v: [[9, 0b1000]],
    });
  });

  it.each([1, 2])(
    'two devices %i days apart stop writing after one round each',
    async skew => {
      const qf = server();
      const fast = device(qf.api, days(DAY + skew, [[1, 1]]), DAY + skew);
      const right = device(qf.api, days(DAY, [[2, 1]]), DAY);
      for (let round = 0; round < 3; round++) {
        await right.sync();
        await fast.sync();
      }
      expect(qf.puts).toHaveLength(2);
      expect(absoluteDays(qf.value)).toEqual([
        [1, DAY + skew],
        [2, DAY],
      ]);
    },
  );

  it('keeps a whole sync round going when the BFF refuses play counts', async () => {
    const qf = server();
    qf.api.putLibrary = async () => {
      throw new BayaanSettingsApiError(400, 'QF_SETTINGS_REJECTED');
    };
    const warn = jest
      .spyOn(console, 'warn')
      .mockImplementation(() => undefined);
    const a = device(qf.api, days(DAY, [[1, 1]]));
    expect(await a.sync()).toEqual({rerun: false, unavailable: false});
    qf.api.listLibrary = async () => {
      throw new BayaanSettingsApiError(422, 'QF_SETTINGS_REJECTED');
    };
    expect(await a.sync()).toEqual({rerun: false, unavailable: false});
    expect(warn).toHaveBeenCalledTimes(2);
    warn.mockRestore();
    qf.api.listLibrary = async () => {
      throw new BayaanSettingsApiError(500, 'upstream');
    };
    await expect(a.sync()).rejects.toThrow();
  });

  it('gives an account only the days after it claims the device', async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, [[1, 0b110]]), DAY, null);
    await a.sync('first');
    // Earlier days and the claim day stay on the device.
    expect(qf.puts).toEqual([]);
    expect(a.owner()).toEqual({
      accountId: 'first',
      signIn: 's1',
      since: DAY + 1,
    });
    expect(a.published.at(-1)).toBeNull();

    a.setToday(DAY + 1);
    a.setLocal(days(DAY + 1, [[1, 0b1101]]));
    await a.sync('first');
    expect(qf.value).toEqual({d: DAY + 1, v: [[1, 0b1]]});
  });

  it("does not put one account's listening into another account", async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, [[1, 0b111]]), DAY, {
      accountId: 'first',
      signIn: 's1',
      since: 0,
    });
    await a.sync('second');
    expect(qf.puts).toEqual([]);
    expect(a.owner()).toEqual({
      accountId: 'second',
      signIn: 's1',
      since: DAY + 1,
    });
  });

  it('records the owner before QF enables play counts', async () => {
    const qf = server({enabled: ['settings']});
    const a = device(qf.api, days(DAY, [[1, 1]]), DAY, null);
    expect(await a.sync('first')).toEqual({rerun: false, unavailable: true});
    expect(a.owner()).toEqual({
      accountId: 'first',
      signIn: 's1',
      since: DAY + 1,
    });
  });

  it('claims the device again after an unreadable owner', async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, [[1, 1]]), DAY, null);
    a.store.map.set('qf-listening-owner-v1', '{bad');
    await a.sync();
    expect(qf.puts).toEqual([]);
    expect(a.owner()).toEqual({
      accountId: 'acct',
      signIn: 's1',
      since: DAY + 1,
    });
  });

  it("clears another account's copy before showing this one", async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, []));
    a.store.map.set(
      'qf-listening-sync-v1:old',
      JSON.stringify({d: DAY, v: [[1, 1]]}),
    );
    await a.sync('acct');
    expect(a.store.map.has('qf-listening-sync-v1:old')).toBe(false);
    expect(a.published[0]).toBeNull();
  });
});

describe('signing in and out', () => {
  function signIn(accountId: string) {
    useBayaanAuthStore.setState({
      status: 'authenticated',
      profile: {accountId} as never,
    });
  }
  const signOut = () =>
    useBayaanAuthStore.setState({status: 'signed_out', profile: null});
  const settle = () => new Promise(resolve => setTimeout(resolve, 0));
  const unsubscribers: (() => void)[] = [];

  afterEach(() => {
    unsubscribers.splice(0).forEach(unsubscribe => unsubscribe());
    useAccountListeningStore.setState({accountId: null, days: null});
    useBayaanAuthStore.getState().resetForTesting();
    mockDaily.clear();
  });

  it("doesn't upload days played while signed out, even to the same account", async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, [[1, 1]]));
    await a.sync();
    expect(absoluteDays(qf.value)).toEqual([[1, DAY]]);

    // Signing out cleans nothing up: the old sign-in's claim stays stored, as
    // if removing it had failed.
    signOut();
    await settle();
    expect(a.owner()).toEqual({accountId: 'acct', signIn: 's1', since: 0});
    // Someone listens the next day while nobody is signed in.
    a.setToday(DAY + 1);
    a.setLocal(
      days(DAY + 1, [
        [1, 0b11],
        [2, 1],
      ]),
    );
    // The same account signs in again the day after.
    a.setToday(DAY + 2);
    a.setLocal(
      days(DAY + 2, [
        [1, 0b110],
        [2, 0b10],
      ]),
    );
    // The new sign-in claims the device afresh.
    await a.sync('acct', 's2');
    expect(absoluteDays(qf.value)).toEqual([[1, DAY]]);
    expect(a.owner()).toEqual({
      accountId: 'acct',
      signIn: 's2',
      since: DAY + 3,
    });
  });

  // @ai-start
  describe('renewing the same sign-in for new scopes', () => {
    it("keeps the claim, so the day's unsynced listening still syncs", async () => {
      const qf = server();
      // Session t1 claimed the device long ago; the reader listens today,
      // then signs in again for new scopes before the next round.
      const a = device(qf.api, days(DAY, [[1, 1]]), DAY, {
        accountId: 'acct',
        signIn: 'h:t1',
        since: 0,
      });
      await carryListeningShare(a.storage, {
        accountId: 'acct',
        previousToken: 't1',
        token: 't2',
      });
      await a.sync('acct', 'h:t2');
      expect(absoluteDays(qf.value)).toEqual([[1, DAY]]);
      expect(a.owner()).toEqual({accountId: 'acct', signIn: 'h:t2', since: 0});
    });

    it('keeps the claim for a round with the old session in between', async () => {
      const qf = server();
      const a = device(qf.api, days(DAY, [[1, 1]]), DAY, {
        accountId: 'acct',
        signIn: 'h:t1',
        since: 0,
      });
      await carryListeningShare(a.storage, {
        accountId: 'acct',
        previousToken: 't1',
        token: 't2',
      });
      await a.sync('acct', 'h:t1');
      expect(a.owner()).toEqual({
        accountId: 'acct',
        signIn: 'h:t1',
        since: 0,
        renewedTo: 'h:t2',
      });
      await a.sync('acct', 'h:t2');
      expect(a.owner()).toEqual({accountId: 'acct', signIn: 'h:t2', since: 0});
      expect(absoluteDays(qf.value)).toEqual([[1, DAY]]);
    });

    it.each([2, 3])(
      'keeps the claim through %i renewals before a round',
      async renewals => {
        const qf = server();
        const a = device(qf.api, days(DAY, [[1, 1]]), DAY, {
          accountId: 'acct',
          signIn: 'h:t0',
          since: 0,
        });
        for (let i = 1; i <= renewals; i++) {
          await carryListeningShare(a.storage, {
            accountId: 'acct',
            previousToken: `t${i - 1}`,
            token: `t${i}`,
          });
        }
        // A round that started with the session just replaced keeps it too.
        await a.sync('acct', `h:t${renewals - 1}`);
        expect(a.owner()).toMatchObject({since: 0});
        await a.sync('acct', `h:t${renewals}`);
        expect(absoluteDays(qf.value)).toEqual([[1, DAY]]);
        expect(a.owner()).toEqual({
          accountId: 'acct',
          signIn: `h:t${renewals}`,
          since: 0,
        });
      },
    );

    it("leaves another account's or another sign-in's claim alone", async () => {
      const qf = server();
      const owner = {accountId: 'acct', signIn: 'h:t1', since: 0};
      const a = device(qf.api, days(DAY, []), DAY, owner);
      await carryListeningShare(a.storage, {
        accountId: 'other',
        previousToken: 't1',
        token: 't2',
      });
      await carryListeningShare(a.storage, {
        accountId: 'acct',
        previousToken: 't9',
        token: 't2',
      });
      expect(a.owner()).toEqual(owner);
      // Without a renewal, a new session claims the device afresh.
      await a.sync('acct', 'h:t2');
      expect(a.owner()).toEqual({
        accountId: 'acct',
        signIn: 'h:t2',
        since: DAY + 1,
      });
    });
  });
  // @ai-end

  it('keeps its share when the same sign-in syncs again', async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, []), DAY, null);
    await a.sync('acct', 's1');
    a.setToday(DAY + 1);
    a.setLocal(days(DAY + 1, [[1, 1]]));
    // An app restart keeps the sign-in, and with it the claim.
    await a.sync('acct', 's1');
    expect(absoluteDays(qf.value)).toEqual([[1, DAY + 1]]);
  });

  it("shows the account's synced copy on sign-in, before any network round", async () => {
    const store = memoryStore();
    store.map.set(
      'qf-listening-sync-v1:acct',
      JSON.stringify({d: DAY, v: [[9, 1]]}),
    );
    const published: unknown[] = [];
    unsubscribers.push(
      followAuthForListening(useBayaanAuthStore, {
        storage: createQfListeningSyncStorage(store),
        publish: (account, value) =>
          void published.push([account, value && encodeListeningDays(value)]),
      }),
    );
    signIn('acct');
    await settle();
    expect(published).toEqual([['acct', {d: DAY, v: [[9, 1]]}]]);
  });

  it("counts the account's days only while it is the signed-in account", () => {
    mockDaily.set('2026-12-14', {1: 2 * MINUTE});
    const now = new Date(2026, 11, 14);
    useAccountListeningStore.setState({
      accountId: 'a',
      days: days(DAY, [[9, 0b10]]),
    });
    signIn('a');
    expect(encodeListeningDays(listeningDaysForDisplay(now))).toEqual({
      d: DAY,
      v: [
        [1, 1],
        [9, 0b10],
      ],
    });
    signIn('b');
    expect(encodeListeningDays(listeningDaysForDisplay(now))).toEqual({
      d: DAY,
      v: [[1, 1]],
    });
    signOut();
    expect(encodeListeningDays(listeningDaysForDisplay(now))).toEqual({
      d: DAY,
      v: [[1, 1]],
    });
  });

  it("shows this device's days at today, even under a document dated ahead", () => {
    mockDaily.set('2026-12-14', {1: 2 * MINUTE});
    useAccountListeningStore.setState({
      accountId: 'a',
      days: days(DAY + 40, [[9, 1]]),
    });
    signIn('a');
    const shown = listeningDaysForDisplay(new Date(2026, 11, 14));
    expect(encodeListeningDays(shown)).toEqual({d: DAY, v: [[1, 1]]});
  });

  it.each(['listening', 'library'])(
    'purges both on sign-out even if the %s purge fails',
    async failing => {
      const purged: string[] = [];
      const purge = (name: string) => async () => {
        purged.push(name);
        if (name === failing) throw new Error(name);
      };
      await jest.isolateModulesAsync(async () => {
        jest.doMock('@/services/library/qfLibrarySync', () => ({
          purgeSyncedLibrary: purge('library'),
        }));
        jest.doMock('@/services/library/qfListeningSync', () => ({
          ...jest.requireActual('@/services/library/qfListeningSync'),
          purgeListeningDays: purge('listening'),
        }));
        jest.doMock('@/services/library/qfListeningAdapters', () => ({
          todayDayNumber: () => DAY,
          readLocalListeningDays: () => days(DAY, []),
        }));
        jest.doMock('@/services/library/qfLibraryAdapters', () => ({
          createLibraryAdapter: () => ({}),
          createPlaylistsAdapter: () => ({}),
          createAdhkarAdapter: () => ({}),
        }));
        const {purgeAccountLibrary} =
          require('@/services/library/qfAccountLibrary') as typeof import('@/services/library/qfAccountLibrary');
        await expect(purgeAccountLibrary('a')).rejects.toThrow(failing);
      });
      expect(purged.sort()).toEqual(['library', 'listening']);
    },
  );

  it('stops showing the account even if forgetting its copy fails', async () => {
    const published: unknown[] = [];
    const storage = createQfListeningSyncStorage(memoryStore());
    storage.save = async () => {
      throw new Error('disk full');
    };
    await expect(
      purgeListeningDays(
        {storage, publish: (...args) => void published.push(args)},
        'a',
      ),
    ).rejects.toThrow('disk full');
    expect(published).toEqual([[null, null]]);
  });
});
