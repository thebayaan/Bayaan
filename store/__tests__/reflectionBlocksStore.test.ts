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

    it('moves the blocks made while signed out to the next account only', () => {
      signIn('a');
      block('both');
      auth().setSignedOut();
      block('guest');
      block('both');
      expect(names()).toEqual(['guest', 'both']);
      signIn('a');
      expect(names()).toEqual(['both', 'guest']);
      auth().setSignedOut();
      expect(names()).toEqual([]);
      signIn('b');
      expect(names()).toEqual([]);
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

    it('gives the list of a version before accounts to the account signed in', async () => {
      const entry = {handle: 'old', name: 'Old', blockedAt: 5};
      await AsyncStorage.setItem(
        'reflection-blocks-store',
        JSON.stringify({version: 1, state: {blocked: [entry]}}),
      );
      await useReflectionBlocksStore.persist.rehydrate();
      // Until the session is restored it stays in force for whoever reads.
      expect(names()).toEqual(['Old']);
      signIn('a');
      expect(blocksOfAccount('a').list).toEqual([entry]);
      auth().setSignedOut();
      expect(names()).toEqual([]);
    });

    it('keeps a block made before the saved lists could be read', async () => {
      const entry = {key: 'k', handle: 'saved', name: 'Saved', blockedAt: 5};
      signIn('a');
      useReflectionBlocksStore.setState({
        owner: null,
        blocked: [{handle: 'early', name: 'Early', blockedAt: 9}],
      });
      await AsyncStorage.setItem(
        'reflection-blocks-store',
        JSON.stringify({
          version: 2,
          state: {owner: 'a', blocked: [entry], kept: {}, synced: {}},
        }),
      );
      await useReflectionBlocksStore.persist.rehydrate();
      expect(names()).toEqual(['Saved', 'Early']);
      expect(useReflectionBlocksStore.getState().kept).toEqual({});
    });

    it('writes the list of an account that is not in force without showing it', () => {
      signIn('b');
      const entry = {key: 'k', handle: 'x', name: 'X', blockedAt: 1};
      setBlocksOfAccount('a', [entry], {'k:k': '["x","X",1]'});
      expect(names()).toEqual([]);
      expect(blocksOfAccount('a').list).toEqual([entry]);
    });
  });
});
