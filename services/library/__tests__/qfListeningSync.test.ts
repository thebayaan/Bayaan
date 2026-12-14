// @ai-generated
import {BayaanSettingsApiError} from '@/services/settings/bayaanSettingsApiClient';
import {
  clearAccountListeningOnSignOut,
  useAccountListeningStore,
} from '@/services/library/accountListeningStore';
import {
  dayNumber,
  dayStart,
  decodeListeningDays,
  encodeListeningDays,
  listeningDaysFromDaily,
  listeningDaysSince,
  mergeListeningDays,
  playCountsFromListeningDays,
  sameListeningDays,
  type ListeningDays,
} from '@/services/library/qfListeningDays';
import {
  createQfListeningSyncStorage,
  purgeListeningDays,
  syncListeningDays,
  type QfListeningSyncDeps,
} from '@/services/library/qfListeningSync';

jest.mock('expo-crypto', () => ({randomUUID: () => 'uuid'}));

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

  it('merges by union over the newer window, so nothing is double counted', () => {
    const a = days(DAY, [
      [18, 0b101],
      [36, 1 << 29],
    ]);
    const b = days(DAY - 1, [
      [18, 0b1],
      [67, 1 << 29],
    ]);
    const merged = mergeListeningDays(a, b);
    // b's day DAY-1 is bit 1 in a's frame; 67's day fell out of the window.
    expect(encodeListeningDays(merged)).toEqual({
      d: DAY,
      v: [
        [18, 0b111],
        [36, 1 << 29],
      ],
    });
    expect(mergeListeningDays(merged, b)).toEqual(merged);
    expect(mergeListeningDays(b, a)).toEqual(merged);
  });

  it('compares the days, not when the document was written', () => {
    expect(
      sameListeningDays(days(DAY, [[1, 0b10]]), days(DAY - 1, [[1, 1]])),
    ).toBe(true);
    expect(
      sameListeningDays(days(DAY, [[1, 0b11]]), days(DAY - 1, [[1, 1]])),
    ).toBe(false);
    expect(sameListeningDays(days(DAY, []), null)).toBe(true);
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

function device(
  api: QfListeningSyncDeps['api'],
  own: ListeningDays,
  today = DAY,
) {
  const published: (ListeningDays | null)[] = [];
  const store = memoryStore();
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
    published,
    setLocal: (next: ListeningDays) => void (local = next),
    sync: (accountId = 'acct') =>
      syncListeningDays(deps, {
        accountId,
        sessionToken: 't',
        isCurrent: () => true,
      }),
  };
}

describe('syncListeningDays', () => {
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
    expect(await b.sync()).toEqual({rerun: true, unavailable: false});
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

  it('leaves a document from a fast clock alone and reads it as of today', async () => {
    const qf = server();
    qf.document = {
      etag: '"future"',
      value: {
        d: DAY + 5,
        v: [
          [9, 0b100000],
          [10, 0b1],
        ],
      },
    };
    const a = device(qf.api, days(DAY, [[1, 1]]));
    expect(await a.sync()).toEqual({rerun: false, unavailable: false});
    expect(qf.puts).toEqual([]);
    // Surah 9's day is DAY (bit 5 of the fast document); 10's is in the future.
    expect(encodeListeningDays(a.published.at(-1)!)).toEqual({
      d: DAY,
      v: [[9, 1]],
    });
  });

  it.each([2, 5, 400])(
    'two devices %i days apart stop writing after one round each',
    async skew => {
      const qf = server();
      const fast = device(qf.api, days(DAY + skew, [[1, 1]]), DAY + skew);
      const right = device(qf.api, days(DAY, [[2, 1]]), DAY);
      for (let round = 0; round < 3; round++) {
        await right.sync();
        await fast.sync();
      }
      const settled = qf.puts.length;
      expect(settled).toBeLessThanOrEqual(2);
      for (let round = 0; round < 3; round++) {
        await right.sync();
        await fast.sync();
      }
      expect(qf.puts).toHaveLength(settled);
    },
  );

  it('keeps a whole sync round going when the BFF refuses play counts', async () => {
    const qf = server();
    qf.api.putLibrary = async () => {
      throw new BayaanSettingsApiError(400, 'QF_SETTINGS_REJECTED');
    };
    const warn = jest.spyOn(console, 'warn').mockImplementation(() => {});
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

  it("does not put one account's listening into another account", async () => {
    const qf = server();
    const shared = device(qf.api, days(DAY, [[1, 0b110]]));
    await shared.sync('first');
    // The first account to sync takes the device's history.
    expect(qf.value).toEqual({d: DAY, v: [[1, 0b110]]});

    const other = server();
    const switched = device(other.api, days(DAY, []));
    switched.store.map.set(
      'qf-listening-owner-v1',
      JSON.stringify({accountId: 'first', since: 0}),
    );
    switched.setLocal(days(DAY, [[1, 0b111]]));
    await switched.sync('second');
    // Everything up to and including the switch day stays off the account.
    expect(other.puts).toEqual([]);
    expect(
      JSON.parse(switched.store.map.get('qf-listening-owner-v1')!),
    ).toEqual({
      accountId: 'second',
      since: DAY + 1,
    });
  });

  it('records the owner before QF enables play counts', async () => {
    const qf = server({enabled: ['settings']});
    const a = device(qf.api, days(DAY, [[1, 1]]));
    expect(await a.sync('first')).toEqual({rerun: false, unavailable: true});
    expect(JSON.parse(a.store.map.get('qf-listening-owner-v1')!)).toEqual({
      accountId: 'first',
      since: 0,
    });
  });

  it.each<[string, string, string]>([
    ['another account’s settings state', 'qf-settings-sync-v1:other', '{}'],
    [
      'library sync state from an older build',
      'qf-library-sync-v1:acct:library',
      '{}',
    ],
    [
      'another account owning the settings device context',
      'qf-settings-device-context-v1',
      JSON.stringify({ownerAccountId: 'other'}),
    ],
    [
      'an unreadable settings device context',
      'qf-settings-device-context-v1',
      '{bad',
    ],
  ])('gives only new days when it finds %s', async (_name, key, value) => {
    const qf = server();
    const a = device(qf.api, days(DAY, [[1, 0b11]]));
    a.store.map.set(key, value);
    await a.sync('acct');
    expect(qf.puts).toEqual([]);
    expect(JSON.parse(a.store.map.get('qf-listening-owner-v1')!)).toEqual({
      accountId: 'acct',
      since: DAY + 1,
    });
  });

  it('gives a fresh device its whole history, despite its own settings state', async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, [[1, 0b11]]));
    a.store.map.set('qf-settings-sync-v1:acct', '{}');
    a.store.map.set(
      'qf-settings-device-context-v1',
      JSON.stringify({ownerAccountId: 'acct'}),
    );
    await a.sync('acct');
    expect(qf.value).toEqual({d: DAY, v: [[1, 0b11]]});
  });

  it('treats an unreadable owner as another account', async () => {
    const qf = server();
    const a = device(qf.api, days(DAY, [[1, 1]]));
    a.store.map.set('qf-listening-owner-v1', '{bad');
    await a.sync();
    expect(qf.puts).toEqual([]);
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

describe('signing out', () => {
  afterEach(() => {
    useAccountListeningStore.setState({accountId: null, days: null});
  });

  it('stops showing the account on every sign-out path', () => {
    let state = {status: 'authenticated', profile: {accountId: 'a'}};
    const listeners: ((next: typeof state) => void)[] = [];
    const auth = {
      getState: () => state,
      subscribe: (listener: (next: typeof state) => void) => {
        listeners.push(listener);
        return () => undefined;
      },
    };
    const set = (next: {
      status: string;
      profile: {accountId: string} | null;
    }) => {
      state = next as typeof state;
      listeners.forEach(listener => listener(state));
    };
    clearAccountListeningOnSignOut(auth);
    const shown = days(DAY, [[1, 1]]);

    for (const next of [
      {status: 'signed_out', profile: null},
      {status: 'error', profile: null},
      {status: 'authenticated', profile: {accountId: 'b'}},
    ]) {
      useAccountListeningStore.setState({accountId: 'a', days: shown});
      set({status: 'authenticated', profile: {accountId: 'a'}});
      expect(useAccountListeningStore.getState().days).toBe(shown);
      set(next);
      expect(useAccountListeningStore.getState()).toEqual({
        accountId: null,
        days: null,
      });
    }
  });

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
