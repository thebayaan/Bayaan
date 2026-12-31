// @ai-generated
/**
 * Blocking a QuranReflect author: who counts as blocked (the same author
 * key, or the same username in any case), merging repeated blocks,
 * unblocking, and whose list is in force.
 */
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

import AsyncStorage from '@react-native-async-storage/async-storage';
import {useBayaanAuthStore} from '../bayaanAuthStore';
import {
  blocksOfAccount,
  canBlockAuthor,
  isAuthorBlocked,
  MAX_BLOCKED_AUTHORS,
  setBlocksOfAccount,
  useReflectionBlocksStore,
} from '../reflectionBlocksStore';

const auth = () => useBayaanAuthStore.getState();
const signIn = (accountId: string) =>
  auth().setAuthenticated({accountId, displayName: accountId} as never);
const names = () =>
  useReflectionBlocksStore.getState().blocked.map(entry => entry.name);
const block = (name: string) =>
  useReflectionBlocksStore
    .getState()
    .block({key: `key-${name}`, handle: name, name});

beforeEach(async () => {
  await useReflectionBlocksStore.persist.rehydrate();
  auth().resetForTesting();
  useReflectionBlocksStore.setState({
    owner: null,
    blocked: [],
    kept: {},
    synced: {},
  });
});

describe('reflectionBlocksStore', () => {
  it('matches a blocked username in any case, and the same author key', () => {
    useReflectionBlocksStore
      .getState()
      .block({key: 'k1', handle: 'SomeUser', name: 'Some User'});
    const {blocked} = useReflectionBlocksStore.getState();
    expect(isAuthorBlocked(blocked, {handle: 'someuser'})).toBe(true);
    expect(isAuthorBlocked(blocked, {key: 'k1', handle: 'renamed'})).toBe(true);
    expect(isAuthorBlocked(blocked, {handle: 'other'})).toBe(false);
    expect(isAuthorBlocked(blocked, {key: 'k2', handle: ''})).toBe(false);
  });

  it('matches by author key first: another key under the same username is someone else', () => {
    useReflectionBlocksStore
      .getState()
      .block({key: 'k1', handle: 'SomeUser', name: 'Some User'});
    const {blocked} = useReflectionBlocksStore.getState();
    expect(isAuthorBlocked(blocked, {key: 'k2', handle: 'someuser'})).toBe(
      false,
    );
    // An older answer without keys still matches by username.
    expect(isAuthorBlocked(blocked, {handle: 'SOMEUSER'})).toBe(true);
  });

  it('merges a second block of the same author and learns the key', () => {
    const {block} = useReflectionBlocksStore.getState();
    block({handle: 'someuser', name: 'Some User'});
    block({key: 'k1', handle: 'SomeUser', name: 'Some User'});
    const {blocked} = useReflectionBlocksStore.getState();
    expect(blocked).toHaveLength(1);
    expect(blocked[0]).toMatchObject({key: 'k1', handle: 'someuser'});
  });

  it('never blocks an author it could not recognize again', () => {
    expect(canBlockAuthor({handle: '  '})).toBe(false);
    useReflectionBlocksStore.getState().block({handle: ' ', name: 'Nobody'});
    expect(useReflectionBlocksStore.getState().blocked).toEqual([]);
  });

  it('unblocks only the chosen entry', () => {
    const {block} = useReflectionBlocksStore.getState();
    block({handle: 'first', name: 'First'});
    block({handle: 'second', name: 'Second'});
    const [first] = useReflectionBlocksStore.getState().blocked;
    useReflectionBlocksStore.getState().unblock(first);
    const {blocked} = useReflectionBlocksStore.getState();
    expect(blocked.map(entry => entry.handle)).toEqual(['second']);
    expect(isAuthorBlocked(blocked, {handle: 'first'})).toBe(false);
  });

  it('refuses a new block when the list is full, and still learns a key', () => {
    for (let index = 0; index < MAX_BLOCKED_AUTHORS - 1; index += 1) {
      expect(block(`user${index}`)).toBe(true);
    }
    const {block: add} = useReflectionBlocksStore.getState();
    expect(add({handle: 'last', name: 'Last'})).toBe(true);
    expect(block('onemore')).toBe(false);
    expect(names()).toHaveLength(MAX_BLOCKED_AUTHORS);
    expect(names()).not.toContain('onemore');
    expect(add({key: 'key-last', handle: 'last', name: 'Last'})).toBe(true);
    expect(useReflectionBlocksStore.getState().blocked.at(-1)?.key).toBe(
      'key-last',
    );
  });

  describe('whose list it is', () => {
    it('switches with the account, and never shows one to another', () => {
      signIn('a');
      block('blocked-by-a');
      signIn('b');
      expect(names()).toEqual([]);
      block('blocked-by-b');
      auth().setSignedOut();
      expect(names()).toEqual([]);
      signIn('a');
      expect(names()).toEqual(['blocked-by-a']);
      signIn('b');
      expect(names()).toEqual(['blocked-by-b']);
    });

    it('keeps the blocks made while signed out there, whoever signs in', () => {
      signIn('a');
      block('blocked-by-a');
      auth().setSignedOut();
      block('guest');
      for (const account of ['a', 'b']) {
        signIn(account);
        expect(names()).not.toContain('guest');
        expect(
          blocksOfAccount(account).list.map(entry => entry.name),
        ).not.toContain('guest');
        auth().setSignedOut();
        expect(names()).toEqual(['guest']);
      }
      signIn('a');
      expect(names()).toEqual(['blocked-by-a']);
    });

    it('keeps the list in force while a session is restored or renewed', () => {
      signIn('a');
      block('blocked-by-a');
      auth().setSigningIn();
      expect(names()).toEqual(['blocked-by-a']);
      auth().setInitializing();
      expect(names()).toEqual(['blocked-by-a']);
      auth().setError('sign_in_failed');
      expect(names()).toEqual([]);
    });

    const save = (version: number, state: object) =>
      AsyncStorage.setItem(
        'reflection-blocks-store',
        JSON.stringify({version, state}),
      );
    const old = {handle: 'old', name: 'Old', blockedAt: 5};

    it('moves the list of a version before accounts to the first account, once', async () => {
      await save(1, {blocked: [old]});
      await useReflectionBlocksStore.persist.rehydrate();
      // Until then it stays in force for whoever reads, next to a new block.
      block('guest');
      expect(names()).toEqual(['Old', 'guest']);
      signIn('a');
      expect(blocksOfAccount('a').list).toEqual([old]);
      auth().setSignedOut();
      expect(names()).toEqual(['guest']);
      signIn('b');
      expect(names()).toEqual([]);
    });

    it('drops the synced copies of version 2, and moves nothing of it', async () => {
      const own = {key: 'k', handle: 'own', name: 'Own', blockedAt: 5};
      const copy = {a: {'k:k': '["own","Own",5]'}};
      await save(2, {
        owner: null,
        blocked: [old],
        kept: {a: [own]},
        synced: copy,
        sending: copy,
      });
      await useReflectionBlocksStore.persist.rehydrate();
      expect(blocksOfAccount('a')).toEqual({list: [own], synced: {}});
      signIn('a');
      expect(names()).toEqual(['Own']);
      auth().setSignedOut();
      expect(names()).toEqual(['Old']);
    });

    describe('a block made before the saved lists could be read', () => {
      const saved = {key: 'k', handle: 'saved', name: 'Saved', blockedAt: 5};
      const {persist} = useReflectionBlocksStore;
      // The storage is only written once it was read, so it still has this.
      const read = async (owner: string | null = 'a') => {
        await save(3, {owner, blocked: [saved], kept: {}, synced: {}});
        await persist.rehydrate();
      };
      beforeEach(async () => {
        jest
          .mocked(AsyncStorage.getItem)
          .mockRejectedValueOnce(new Error('locked'));
        const log = jest.spyOn(console, 'error').mockImplementation(() => undefined);
        await persist.rehydrate();
        log.mockRestore();
        expect(persist.hasHydrated()).toBe(false);
      });

      it('stays with the signed-out state, also when an account signs in meanwhile', async () => {
        auth().setSignedOut();
        block('guest');
        auth().setSigningIn();
        signIn('a');
        await read();
        expect(names()).toEqual(['Saved']);
        auth().setSignedOut();
        expect(names()).toEqual(['guest']);
      });

      it('stays with the account that made it, whoever signs in meanwhile', async () => {
        signIn('a');
        block('by-a');
        auth().setSignedOut();
        signIn('b');
        block('by-b');
        await read();
        expect(names()).toEqual(['by-b']);
        expect(blocksOfAccount('a').list.map(entry => entry.name)).toEqual([
          'Saved',
          'by-a',
        ]);
        expect(JSON.stringify(useReflectionBlocksStore.getState())).not.toMatch(
          'madeIn',
        );
      });

      it('leaves the saved signed-out blocks where they are', async () => {
        signIn('a');
        block('by-a');
        await read(null);
        expect(names()).toEqual(['by-a']);
        auth().setSignedOut();
        expect(names()).toEqual(['Saved']);
      });

      it('is of the saved account while its session is being restored or renewed', async () => {
        jest.resetModules();
        // As at a cold start: who is signed in was never known.
        const storage = require('@react-native-async-storage/async-storage');
        storage.getItem.mockRejectedValueOnce(new Error('locked'));
        const log = jest.spyOn(console, 'error').mockImplementation(() => undefined);
        const fresh = require('../reflectionBlocksStore')
          .useReflectionBlocksStore as typeof useReflectionBlocksStore;
        const freshAuth = require('../bayaanAuthStore')
          .useBayaanAuthStore as typeof useBayaanAuthStore;
        await new Promise(resolve => setTimeout(resolve, 0));
        log.mockRestore();
        expect(fresh.persist.hasHydrated()).toBe(false);
        fresh.getState().block({key: 'key-early', handle: 'e', name: 'early'});
        freshAuth.getState().setSigningIn();
        freshAuth.getState().setAuthenticated({accountId: 'a'} as never);
        await storage.setItem(
          'reflection-blocks-store',
          JSON.stringify({
            version: 3,
            state: {owner: 'a', blocked: [saved], kept: {}, synced: {}},
          }),
        );
        await fresh.persist.rehydrate();
        expect(fresh.getState().blocked.map(entry => entry.name)).toEqual([
          'Saved',
          'early',
        ]);
        expect(fresh.getState().kept).toEqual({});
      });
    });

    it('writes the list of an account that is not in force without showing it', () => {
      signIn('b');
      const entry = {key: 'k', handle: 'x', name: 'X', blockedAt: 1};
      setBlocksOfAccount('a', [entry], {'k:k': '["X",1]'});
      expect(names()).toEqual([]);
      expect(blocksOfAccount('a').list).toEqual([entry]);
    });
  });
});
