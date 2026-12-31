// @ai-generated
/**
 * The blocked authors of an account on its devices: the document's exact
 * shape, how two devices' lists come together, and what happens with an older
 * backend, a full list, a sign-out and another account.
 */
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
let mockUuid = 0;
jest.mock('expo-crypto', () => ({randomUUID: () => `uuid-${(mockUuid += 1)}`}));

import {BayaanSettingsApiError} from '@/services/settings/bayaanSettingsApiClient';
import {
  useReflectionBlocksStore,
  type BlockedAuthor,
} from '@/store/reflectionBlocksStore';
import {
  purgeSyncedBlocks,
  syncBlockedAuthors,
  type QfBlockedAuthorsApi,
} from '../qfBlockedAuthorsSync';

const ACCOUNT = 'account-1';
/** An author key as the backend sends it: 43 characters. */
const authorKey = (name: string) => name.padEnd(43, '_');
const author = (name: string, blockedAt = 1): BlockedAuthor => ({
  key: authorKey(name),
  handle: name,
  name: `Name of ${name}`,
  blockedAt,
});

/** The backend's rules for the document (contract of bayaan-backend #68). */
function accepts(body: string): boolean {
  const {schemaVersion, value} = JSON.parse(body);
  const entries = Object.entries(value.blockedAuthors);
  return (
    schemaVersion === 1 &&
    entries.length <= 100 &&
    entries.every(
      ([key, entry]) =>
        /^k:[A-Za-z0-9_-]{43}$/.test(key) &&
        Array.isArray(entry) &&
        entry.length === 2 &&
        typeof entry[0] === 'string' &&
        Buffer.byteLength(JSON.stringify(entry[0])) - 2 <= 48 &&
        Number.isInteger(entry[1]) &&
        entry[1] >= 0,
    )
  );
}

function server() {
  let stored: {value: Record<string, unknown>; etag: string} | null = null;
  let version = 0;
  const write = (value: Record<string, unknown>) => {
    version += 1;
    stored = {value, etag: `"${version}"`};
    return stored.etag;
  };
  const api = {
    getDocument: jest.fn(async () =>
      stored ? {key: 'reflections' as const, ...stored, readOnly: false} : null,
    ),
    putDocument: jest.fn(async (_token, input) => {
      if (input.etag !== stored?.etag) {
        throw new BayaanSettingsApiError(412, 'QF_SETTINGS_CONFLICT');
      }
      if (!accepts(input.body)) {
        throw new BayaanSettingsApiError(400, 'QF_SETTINGS_REJECTED');
      }
      return write(JSON.parse(input.body).value);
    }),
  } satisfies QfBlockedAuthorsApi;
  return {
    api,
    write,
    value: () => stored?.value,
    names: () =>
      Object.values(
        (stored?.value.blockedAuthors ?? {}) as Record<string, string[]>,
      )
        .map(entry => entry[0].replace('Name of ', ''))
        .sort(),
  };
}

type Data = Pick<
  ReturnType<typeof useReflectionBlocksStore.getState>,
  'owner' | 'blocked' | 'kept' | 'synced' | 'sending'
>;
const store = () => useReflectionBlocksStore.getState();
const EMPTY: Data = {
  owner: ACCOUNT,
  blocked: [],
  kept: {},
  synced: {},
  sending: {},
};

/** One phone's saved lists: the store holds one phone at a time. */
function phone(initial: Partial<Data> = {}) {
  let data: Data = {...EMPTY, ...initial};
  return {
    use: async <T>(work: () => T | Promise<T>): Promise<T> => {
      useReflectionBlocksStore.setState(data);
      const result = await work();
      const {owner, blocked, kept, synced, sending} = store();
      data = {owner, blocked, kept, synced, sending};
      return result;
    },
    names: () =>
      data.blocked.map(entry => entry.name.replace('Name of ', '')).sort(),
    data: () => data,
  };
}

const sync = (api: QfBlockedAuthorsApi, accountId = ACCOUNT) =>
  syncBlockedAuthors(api, {
    accountId,
    sessionToken: 'token',
    isCurrent: () => true,
    isUiCurrent: () => true,
  });

beforeEach(async () => {
  await useReflectionBlocksStore.persist.rehydrate();
  useReflectionBlocksStore.setState(EMPTY);
});

describe('syncBlockedAuthors', () => {
  it('creates the list in the shape the backend takes', async () => {
    const {api} = server();
    const one = phone({blocked: [author('aisha', 1798740000000)]});
    expect(await one.use(() => sync(api))).toEqual({
      rerun: false,
      unavailable: false,
    });
    const {body, ...request} = api.putDocument.mock.calls[0][1];
    expect(JSON.parse(body)).toEqual({
      schemaVersion: 1,
      value: {
        blockedAuthors: {
          [`k:${authorKey('aisha')}`]: ['Name of aisha', 1798740000000],
        },
      },
    });
    // No `etag`: written only if the account has no list yet.
    expect(request).toEqual({
      key: 'reflections',
      idempotencyKey: expect.any(String),
    });
  });

  it('writes nothing for an account and a device without blocks', async () => {
    const {api} = server();
    await phone().use(() => sync(api));
    expect(api.putDocument).not.toHaveBeenCalled();
  });

  it('joins the two lists on the first sync, then settles', async () => {
    const {api, names} = server();
    const one = phone({blocked: [author('one')]});
    const two = phone({blocked: [author('two')]});
    await one.use(() => sync(api));
    await two.use(() => sync(api));
    await one.use(() => sync(api));
    expect(names()).toEqual(['one', 'two']);
    expect(one.names()).toEqual(['one', 'two']);
    expect(two.names()).toEqual(['one', 'two']);
    api.putDocument.mockClear();
    await one.use(() => sync(api));
    await two.use(() => sync(api));
    expect(api.putDocument).not.toHaveBeenCalled();
  });

  it('keeps a block on one phone and an unblock on the other', async () => {
    const {api, names} = server();
    const one = phone({blocked: [author('stays'), author('goes')]});
    const two = phone();
    await one.use(() => sync(api));
    await two.use(() => sync(api));
    // Both offline.
    await one.use(() => {
      store().unblock(author('goes'));
    });
    await two.use(() => {
      store().block(author('new'));
    });
    await two.use(() => sync(api));
    await one.use(() => sync(api));
    await two.use(() => sync(api));
    expect(names()).toEqual(['new', 'stays']);
    expect(one.names()).toEqual(['new', 'stays']);
    expect(two.names()).toEqual(['new', 'stays']);
  });

  it('merges again when the other phone wrote in between', async () => {
    const {api, names, write, value} = server();
    const one = phone({blocked: [author('one'), author('both')]});
    await one.use(() => sync(api));
    await one.use(() => {
      store().block(author('mine'));
    });
    api.getDocument.mockImplementationOnce(async () => {
      const stale = {
        key: 'reflections' as const,
        value: value()!,
        etag: '"1"',
        readOnly: false,
      };
      // The other phone unblocks "both" right after this read.
      write({
        blockedAuthors: {[`k:${authorKey('one')}`]: ['Name of one', 1]},
      });
      return stale;
    });
    expect(await one.use(() => sync(api))).toMatchObject({rerun: true});
    await one.use(() => sync(api));
    expect(names()).toEqual(['mine', 'one']);
    expect(one.names()).toEqual(['mine', 'one']);
  });

  it('keeps a block made while the list is being sent', async () => {
    const {api, names} = server();
    const one = phone({blocked: [author('one')]});
    const put = api.putDocument.getMockImplementation()!;
    api.putDocument.mockImplementationOnce(async (token, input) => {
      store().block(author('meanwhile'));
      return put(token, input);
    });
    await one.use(() => sync(api));
    expect(one.names()).toEqual(['meanwhile', 'one']);
    expect(names()).toEqual(['one']);
    await one.use(() => sync(api));
    expect(names()).toEqual(['meanwhile', 'one']);
  });

  it.each([true, false])(
    'keeps an unblock made after the answer to the block was lost (saved: %s)',
    async saved => {
      const {api, names} = server();
      const one = phone({blocked: [author('one')]});
      await one.use(() => sync(api));
      const put = api.putDocument.getMockImplementation()!;
      api.putDocument.mockImplementationOnce(async (token, input) => {
        if (saved) await put(token, input);
        throw new TypeError('timeout');
      });
      await one.use(async () => {
        store().block(author('mistake'));
        await expect(sync(api)).rejects.toThrow('timeout');
        store().unblock(
          store().blocked.find(entry => entry.handle === 'mistake')!,
        );
        await sync(api);
      });
      expect(one.names()).toEqual(['one']);
      expect(names()).toEqual(['one']);
      expect(one.data().sending).toEqual({});
    },
  );

  it('writes the list again when the account has none any more', async () => {
    const {api} = server();
    const one = phone({blocked: [author('one')]});
    await one.use(() => sync(api));
    const empty = server();
    await one.use(() => sync(empty.api));
    expect(one.names()).toEqual(['one']);
    expect(empty.names()).toEqual(['one']);
  });

  it('cuts a name to what an entry takes, and keeps it whole on the phone', async () => {
    const {api, value} = server();
    const long = {
      ...author('long'),
      name: 'محمد 😀 '.repeat(20),
      blockedAt: 5.4,
    };
    const one = phone({blocked: [long]});
    await one.use(() => sync(api));
    const [entry] = Object.values(
      value()!.blockedAuthors as Record<string, [string, number]>,
    );
    expect(long.name.startsWith(entry[0])).toBe(true);
    expect(entry[0]).not.toMatch(/[\uD800-\uDBFF]$/);
    expect(entry[0].length).toBeGreaterThan(20);
    expect(one.data().blocked[0].name).toBe(long.name);
    api.putDocument.mockClear();
    await one.use(() => sync(api));
    expect(api.putDocument).not.toHaveBeenCalled();
  });

  it('unblocks on both phones an author whose name was cut after a space', async () => {
    const {api, names} = server();
    const long = {...author('long'), name: `${'a'.repeat(47)} second`};
    const one = phone({blocked: [long]});
    const two = phone();
    await one.use(() => sync(api));
    await two.use(() => sync(api));
    await one.use(() => {
      store().unblock(store().blocked[0]);
    });
    await one.use(() => sync(api));
    await two.use(() => sync(api));
    expect(names()).toEqual([]);
    expect(two.names()).toEqual([]);
  });

  it('never sends a username, also when it stands in for the name', async () => {
    const {api, value} = server();
    const one = phone({
      blocked: [
        {...author('named'), handle: 'secret_1'},
        {...author('blank'), handle: 'secret_2', name: ' '},
        {...author('fallback'), handle: 'secret_3', name: 'Secret_3'},
      ],
    });
    const two = phone();
    await one.use(() => sync(api));
    await two.use(() => sync(api));
    expect(value()!.blockedAuthors).toEqual({
      [`k:${authorKey('named')}`]: ['Name of named', 1],
      [`k:${authorKey('blank')}`]: ['', 1],
      [`k:${authorKey('fallback')}`]: ['', 1],
    });
    for (const [, {body}] of api.putDocument.mock.calls) {
      expect(body).not.toMatch(/secret/i);
    }
    expect(JSON.stringify(two.data())).not.toMatch(/secret/i);
    // The phone that blocked keeps it, and nothing is left to send.
    expect(JSON.stringify(one.data().blocked)).toMatch(/secret_2/);
    api.putDocument.mockClear();
    await one.use(() => sync(api));
    await two.use(() => sync(api));
    expect(api.putDocument).not.toHaveBeenCalled();
  });

  it('stays under the size of a document with the longest entries', async () => {
    const {api} = server();
    const long = Array.from({length: 100}, (_, index) => ({
      ...author(`long${index}`, 1798740000000),
      name: '"'.repeat(99),
    }));
    await phone({blocked: long}).use(() => sync(api));
    const {body} = api.putDocument.mock.calls[0][1];
    expect(Buffer.byteLength(body)).toBeLessThan(12_000);
  });

  describe('an entry this version can not read', () => {
    const key = (name: string) => `k:${authorKey(name)}`;
    it.each([
      ['of three parts', ['one', 'Name of one', 1]],
      ['without a time', ['Name of one']],
      ['of another kind', {name: 'Name of one'}],
    ])('removes no block of the device (%s)', async (_name, unreadable) => {
      const {api, write, value} = server();
      const one = phone({blocked: [author('one')]});
      await one.use(() => sync(api));
      write({
        blockedAuthors: {[key('one')]: unreadable, [key('two')]: unreadable},
      });
      api.putDocument.mockClear();
      await one.use(() => sync(api));
      expect(one.names()).toEqual(['one']);
      expect(api.putDocument).not.toHaveBeenCalled();
      await one.use(() => {
        store().block(author('new'));
      });
      await one.use(() => sync(api));
      expect(value()!.blockedAuthors).toEqual({
        [key('one')]: ['Name of one', 1],
        [key('new')]: ['Name of new', expect.any(Number)],
      });
      expect(one.names()).toEqual(['new', 'one']);
    });

    it.each([[{}], [{blockedAuthors: []}], [{blockedAuthors: 'x'}]])(
      'removes no block when the document has no list it can read: %j',
      async value => {
        const {api, write, names} = server();
        const one = phone({blocked: [author('one')]});
        await one.use(() => sync(api));
        write(value);
        await one.use(() => sync(api));
        expect(one.names()).toEqual(['one']);
        expect(names()).toEqual(['one']);
      },
    );

    it('still unblocks an author whose entry it can not read', async () => {
      const {api, write, value} = server();
      const one = phone({blocked: [author('one')]});
      await one.use(() => sync(api));
      write({blockedAuthors: {[key('one')]: ['one', 'Name of one', 1]}});
      await one.use(() => {
        store().unblock(store().blocked[0]);
      });
      await one.use(() => sync(api));
      expect(one.names()).toEqual([]);
      expect(value()!.blockedAuthors).toEqual({});
    });
  });

  it('keeps a block without a usable key on the phone until it has one', async () => {
    const {api, names} = server();
    const keyless = {handle: 'old', name: 'Old name', blockedAt: 1};
    const one = phone({blocked: [author('one'), keyless]});
    await one.use(() => sync(api));
    expect(names()).toEqual(['one']);
    expect(one.names()).toEqual(['Old name', 'one']);
    await one.use(() => {
      store().block({...author('old'), name: 'Old name'});
    });
    await one.use(() => sync(api));
    expect(names()).toEqual(['Old name', 'one']);
  });

  it('keeps the 100 newest when two phones together have more', async () => {
    const {api, names} = server();
    const many = (prefix: string, from: number) =>
      Array.from({length: 60}, (_, index) =>
        author(`${prefix}${index}`, from + index),
      );
    const one = phone({blocked: many('older', 0)});
    const two = phone({blocked: many('newer', 1000)});
    await one.use(() => sync(api));
    await two.use(() => sync(api));
    await one.use(() => sync(api));
    expect(names()).toHaveLength(100);
    expect(names()).not.toContain('older19');
    expect(names()).toContain('older20');
    expect(one.names()).toEqual(names());
    expect(two.names()).toEqual(names());
  });

  it('keeps the list on the phone while the backend does not know it', async () => {
    const {api, names} = server();
    const rejected = new BayaanSettingsApiError(400, 'QF_SETTINGS_REJECTED');
    const one = phone({blocked: [author('one')]});
    api.getDocument.mockRejectedValueOnce(rejected);
    expect(await one.use(() => sync(api))).toEqual({
      rerun: false,
      unavailable: true,
    });
    api.putDocument.mockRejectedValueOnce(rejected);
    expect(await one.use(() => sync(api))).toMatchObject({unavailable: true});
    expect(one.names()).toEqual(['one']);
    // Updated since.
    await one.use(() => sync(api));
    expect(names()).toEqual(['one']);
  });

  it('leaves a newer schema alone, and keeps a field it does not know', async () => {
    const {api, write, value} = server();
    const one = phone({blocked: [author('one')]});
    write({blockedAuthors: {}, later: [1]});
    api.getDocument.mockResolvedValueOnce({
      key: 'reflections',
      value: {},
      etag: '"1"',
      readOnly: true,
    });
    await one.use(() => sync(api));
    expect(api.putDocument).not.toHaveBeenCalled();
    expect(one.names()).toEqual(['one']);
    await one.use(() => sync(api));
    expect(value()).toMatchObject({later: [1]});
  });

  it('reports a revoked session and an outage to the lifecycle', async () => {
    const {api} = server();
    api.getDocument.mockRejectedValueOnce(
      new BayaanSettingsApiError(401, 'QF_SESSION_INVALID'),
    );
    await expect(sync(api)).rejects.toMatchObject({code: 'session_revoked'});
    api.getDocument.mockRejectedValueOnce(
      new BayaanSettingsApiError(503, 'unavailable'),
    );
    await expect(sync(api)).rejects.toMatchObject({
      code: 'service_unavailable',
    });
  });

  it('changes nothing when the account changed during the request', async () => {
    const {api, write} = server();
    write({
      blockedAuthors: {[`k:${authorKey('one')}`]: ['One', 1]},
    });
    await syncBlockedAuthors(api, {
      accountId: ACCOUNT,
      sessionToken: 'token',
      isCurrent: () => false,
      isUiCurrent: () => false,
    });
    expect(store().blocked).toEqual([]);
  });
});

describe('leaving the account', () => {
  it('removes what the account has a copy of on sign-out, and gets it back', async () => {
    const {api} = server();
    const keyless = {handle: 'old', name: 'old', blockedAt: 1};
    const one = phone({blocked: [author('synced'), keyless]});
    await one.use(() => sync(api));
    await one.use(() => {
      store().block(author('unsent'));
      purgeSyncedBlocks(ACCOUNT);
    });
    expect(one.names()).toEqual(['old', 'unsent']);
    expect(one.data().synced).toEqual({});
    await one.use(() => sync(api));
    expect(one.names()).toEqual(['old', 'synced', 'unsent']);
  });

  it('keeps an unblock that did not sync before the sign-out', async () => {
    const {api, names} = server();
    const one = phone({blocked: [author('stays'), author('goes')]});
    await one.use(() => sync(api));
    await one.use(() => {
      store().unblock(author('goes'));
      purgeSyncedBlocks(ACCOUNT);
      // Purging again (another account's rounds do) changes nothing.
      const purged = store();
      purgeSyncedBlocks(ACCOUNT);
      expect(store()).toBe(purged);
    });
    expect(one.names()).toEqual([]);
    expect(Object.keys(one.data().synced[ACCOUNT])).toEqual([
      `k:${authorKey('goes')}`,
    ]);
    await one.use(() => sync(api));
    expect(one.names()).toEqual(['stays']);
    expect(names()).toEqual(['stays']);
  });

  it('keeps an unblock made after a sign-out, of a block whose answer was lost', async () => {
    const {api, names} = server();
    const one = phone({blocked: [author('stays')]});
    await one.use(() => sync(api));
    const put = api.putDocument.getMockImplementation()!;
    api.putDocument.mockImplementationOnce(async (token, input) => {
      await put(token, input);
      throw new TypeError('timeout');
    });
    await one.use(async () => {
      store().block(author('mistake'));
      await expect(sync(api)).rejects.toThrow('timeout');
      purgeSyncedBlocks(ACCOUNT);
      expect(store().blocked.map(entry => entry.handle)).toEqual(['mistake']);
      // Signed in again, before the first round.
      store().unblock(store().blocked[0]);
      await sync(api);
    });
    expect(one.names()).toEqual(['stays']);
    expect(names()).toEqual(['stays']);
  });

  it("never sends one account's blocks to another, and drops its synced ones", async () => {
    const {api, names} = server();
    const first = server();
    const one = phone({blocked: [author('of-first')]});
    await one.use(() => sync(first.api));
    // Its session expired, and another account signed in.
    await one.use(() => {
      store().block(author('unsent'));
      const {blocked, synced} = store();
      useReflectionBlocksStore.setState({
        owner: 'account-2',
        blocked: [author('of-second')],
        kept: {[ACCOUNT]: blocked},
        synced,
      });
    });
    await one.use(() => sync(api, 'account-2'));
    expect(names()).toEqual(['of-second']);
    expect(one.names()).toEqual(['of-second']);
    expect(one.data().kept[ACCOUNT].map(entry => entry.handle)).toEqual([
      'unsent',
    ]);
    expect(Object.keys(one.data().synced)).toEqual(['account-2']);
  });
});
