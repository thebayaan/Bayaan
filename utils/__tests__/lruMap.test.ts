import {LruMap} from '../lruMap';

describe('LruMap', () => {
  it('bounds cache size under sustained insertions', () => {
    const cache = new LruMap<number, string>(10);
    for (let i = 0; i < 200; i++) {
      cache.set(i, `v-${i}`);
    }
    expect(cache.size).toBe(10);
    expect(cache.has(0)).toBe(false);
    expect(cache.has(189)).toBe(false);
    expect(cache.has(190)).toBe(true);
    expect(cache.get(199)).toBe('v-199');
  });

  it('promotes entries on get and evicts the least recently used entry', () => {
    const evicted: Array<[number, string]> = [];
    const cache = new LruMap<string, number>(3, (v, k) => evicted.push([v, k]));

    cache.set('a', 1);
    cache.set('b', 2);
    cache.set('c', 3);

    // Access 'a' so 'b' becomes least recently used.
    expect(cache.get('a')).toBe(1);
    cache.set('d', 4);

    expect(cache.has('b')).toBe(false);
    expect(cache.has('a')).toBe(true);
    expect(cache.has('c')).toBe(true);
    expect(cache.has('d')).toBe(true);
    expect(evicted).toEqual([[2, 'b']]);
  });

  it('reads without promoting on peek', () => {
    const cache = new LruMap<string, number>(2);
    cache.set('a', 1);
    cache.set('b', 2);

    expect(cache.peek('a')).toBe(1);
    cache.set('c', 3);

    expect(cache.has('a')).toBe(false);
    expect(cache.has('b')).toBe(true);
    expect(cache.has('c')).toBe(true);
  });

  it('updates an existing key in place without triggering eviction', () => {
    const onEvict = jest.fn();
    const cache = new LruMap<string, number>(2, onEvict);
    cache.set('a', 1);
    cache.set('b', 2);
    cache.set('a', 10);

    expect(cache.size).toBe(2);
    expect(cache.get('a')).toBe(10);
    expect(onEvict).not.toHaveBeenCalled();

    cache.set('c', 3);
    expect(onEvict).toHaveBeenCalledWith(2, 'b');
  });

  it('preserves null and undefined values distinctly from misses', () => {
    const cache = new LruMap<string, string | null | undefined>(4);
    cache.set('n', null);
    cache.set('u', undefined);

    expect(cache.has('n')).toBe(true);
    expect(cache.get('n')).toBeNull();
    expect(cache.has('u')).toBe(true);
    expect(cache.get('u')).toBeUndefined();
    expect(cache.has('missing')).toBe(false);
    expect(cache.get('missing')).toBeUndefined();
  });

  it('supports delete and clear', () => {
    const cache = new LruMap<string, number>(3);
    cache.set('a', 1);
    cache.set('b', 2);

    expect(cache.delete('a')).toBe(true);
    expect(cache.delete('a')).toBe(false);
    expect(cache.size).toBe(1);

    cache.clear();
    expect(cache.size).toBe(0);
    expect(cache.has('b')).toBe(false);
  });
});
