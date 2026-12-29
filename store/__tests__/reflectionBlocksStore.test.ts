// @ai-generated
/**
 * Blocking a QuranReflect author on this device: who counts as blocked
 * (the same user id, or the same username in any case), merging repeated
 * blocks, and unblocking.
 */
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

import {
  canBlockAuthor,
  isAuthorBlocked,
  useReflectionBlocksStore,
} from '../reflectionBlocksStore';

beforeEach(() => {
  useReflectionBlocksStore.setState({blocked: []});
});

describe('reflectionBlocksStore', () => {
  it('matches a blocked username in any case, and the same user id', () => {
    useReflectionBlocksStore
      .getState()
      .block({id: 'u1', handle: 'SomeUser', name: 'Some User'});
    const {blocked} = useReflectionBlocksStore.getState();
    expect(isAuthorBlocked(blocked, {handle: 'someuser'})).toBe(true);
    expect(isAuthorBlocked(blocked, {id: 'u1', handle: 'renamed'})).toBe(true);
    expect(isAuthorBlocked(blocked, {handle: 'other'})).toBe(false);
    expect(isAuthorBlocked(blocked, {id: 'u2', handle: ''})).toBe(false);
  });

  it('merges a second block of the same author and learns the id', () => {
    const {block} = useReflectionBlocksStore.getState();
    block({handle: 'someuser', name: 'Some User'});
    block({id: 'u1', handle: 'SomeUser', name: 'Some User'});
    const {blocked} = useReflectionBlocksStore.getState();
    expect(blocked).toHaveLength(1);
    expect(blocked[0]).toMatchObject({id: 'u1', handle: 'someuser'});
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
});
