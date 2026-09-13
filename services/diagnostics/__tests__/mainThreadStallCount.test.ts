// @ai
/**
 * #217 review — the stall count of one process must reach the next cold start
 * once, must not be overwritten by the new process before it is reported, and
 * must fail closed.
 */

const mockStorage = new Map<string, string>();
let mockInitThrows = false;
let mockGetThrows = false;
jest.mock('react-native-mmkv', () => ({
  createMMKV: () => {
    if (mockInitThrows) throw new Error('no app-group container');
    return {
      getString: (k: string) => {
        if (mockGetThrows) throw new Error('read failed');
        return mockStorage.get(k);
      },
      set: (k: string, v: string) => {
        mockStorage.set(k, v);
      },
      remove: (k: string) => mockStorage.delete(k),
    };
  },
}));

import {
  persistMainThreadStallCount,
  takePreviousProcessMainThreadStalls,
  __resetMainThreadStallCountForTests,
} from '../mainThreadStallCount';

const KEY = 'diag:main-thread-stalls:last-process';

/** A new process: module state resets, the stored value stays. */
function newProcess(): void {
  __resetMainThreadStallCountForTests();
}

beforeEach(() => {
  mockStorage.clear();
  mockInitThrows = false;
  mockGetThrows = false;
  newProcess();
});

describe('mainThreadStallCount', () => {
  it('carries the last count of a process to the next process, once', () => {
    persistMainThreadStallCount(1);
    persistMainThreadStallCount(3);
    newProcess();
    expect(takePreviousProcessMainThreadStalls()).toBe(3);
    expect(takePreviousProcessMainThreadStalls()).toBeNull();
    expect(mockStorage.has(KEY)).toBe(false);
  });

  it('returns null when the previous process had no stall', () => {
    expect(takePreviousProcessMainThreadStalls()).toBeNull();
  });

  it('does not let a stall of the new process overwrite the unreported count', () => {
    persistMainThreadStallCount(4);
    newProcess();
    // The new process stalls before cold_start_began is sent.
    persistMainThreadStallCount(1);
    expect(takePreviousProcessMainThreadStalls()).toBe(4);
    // The new process's own count waits for the process after it.
    newProcess();
    expect(takePreviousProcessMainThreadStalls()).toBe(1);
  });

  it('ignores a corrupt stored value', () => {
    mockStorage.set(KEY, 'not a number');
    expect(takePreviousProcessMainThreadStalls()).toBeNull();
    expect(mockStorage.has(KEY)).toBe(false);
  });

  it('fails closed, and never throws, when the store cannot be opened', () => {
    mockInitThrows = true;
    expect(() => persistMainThreadStallCount(2)).not.toThrow();
    expect(takePreviousProcessMainThreadStalls()).toBeNull();
  });

  it('fails closed, and never throws, when the read throws', () => {
    mockStorage.set(KEY, '5');
    mockGetThrows = true;
    expect(() => takePreviousProcessMainThreadStalls()).not.toThrow();
    expect(takePreviousProcessMainThreadStalls()).toBeNull();
  });
});
