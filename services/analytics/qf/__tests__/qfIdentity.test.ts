// @ai-generated
import {
  ANONYMOUS_ID_PATTERN,
  createAnonymousId,
  getOrCreateAnonymousId,
  MAX_RANDOM,
  startNextPage,
  touchSession,
} from '../qfIdentity';
import {memoryStorage} from '@/test-utils/qfMemoryStorage';

const MON_0900 = Date.parse('2026-11-02T09:00:00.000Z');
const MIN = 60_000;

describe('anonymous_id', () => {
  it('has the <random>.<first-launch seconds> format', () => {
    expect(createAnonymousId(MON_0900 + 381, 1384729145)).toBe(
      `1384729145.${MON_0900 / 1000}`,
    );
    expect(createAnonymousId(MON_0900, 1)).toMatch(ANONYMOUS_ID_PATTERN);
    expect(createAnonymousId(MON_0900, MAX_RANDOM)).toMatch(
      ANONYMOUS_ID_PATTERN,
    );
  });

  it('refuses a random part outside 1..2147483647', () => {
    expect(() => createAnonymousId(MON_0900, 0)).toThrow();
    expect(() => createAnonymousId(MON_0900, MAX_RANDOM + 1)).toThrow();
    expect(() => createAnonymousId(MON_0900, 1.5)).toThrow();
  });

  it('is created once and kept across launches and days', () => {
    const storage = memoryStorage();
    const random = jest.fn(() => 42);
    const first = getOrCreateAnonymousId(storage, MON_0900, random);
    const nextDay = getOrCreateAnonymousId(
      memoryStorage(storage.map),
      MON_0900 + 24 * 60 * MIN,
      random,
    );
    expect(nextDay).toBe(first);
    expect(random).toHaveBeenCalledTimes(1);
  });

  it('replaces a malformed stored value', () => {
    const storage = memoryStorage(new Map([['anonymous_id', 'garbage']]));
    expect(getOrCreateAnonymousId(storage, MON_0900, () => 7)).toBe(
      `7.${MON_0900 / 1000}`,
    );
  });
});

describe('sessions', () => {
  it('follows the 30-minute gap rule of the standard (§4.3 table)', () => {
    const storage = memoryStorage();
    const at = (ms: number) => touchSession(storage, ms);
    const first = at(MON_0900);
    expect(first).toEqual({
      sessionId: String(MON_0900 / 1000),
      sessionNumber: 1,
      pageId: 1,
      isNew: true,
    });
    expect(at(MON_0900 + 20 * MIN).sessionId).toBe(first.sessionId);
    // 29 minutes after the previous event: same session.
    expect(at(MON_0900 + 49 * MIN).sessionId).toBe(first.sessionId);
    // 41 minutes: a new session, number 2.
    const second = at(MON_0900 + 90 * MIN);
    expect(second.sessionId).toBe(String((MON_0900 + 90 * MIN) / 1000));
    expect(second.sessionNumber).toBe(2);
    expect(second.isNew).toBe(true);
  });

  it('keeps one session for an event every 20 minutes for 3 hours', () => {
    const storage = memoryStorage();
    const ids = new Set<string>();
    for (let minute = 0; minute <= 180; minute += 20) {
      ids.add(touchSession(storage, MON_0900 + minute * MIN).sessionId);
    }
    expect(ids.size).toBe(1);
  });

  it('ends a session at exactly 30 minutes, not at 29:59', () => {
    const storage = memoryStorage();
    touchSession(storage, MON_0900);
    expect(touchSession(storage, MON_0900 + 30 * MIN - 1000).isNew).toBe(false);
    const rolled = touchSession(storage, MON_0900 + 60 * MIN - 1000);
    expect(rolled.isNew).toBe(true);
    expect(rolled.sessionNumber).toBe(2);
  });

  it('survives a restart and counts background time toward the gap', () => {
    const map = new Map<string, string>();
    touchSession(memoryStorage(map), MON_0900);
    const afterRestart = touchSession(memoryStorage(map), MON_0900 + 10 * MIN);
    expect(afterRestart.isNew).toBe(false);
    const nextDay = touchSession(memoryStorage(map), MON_0900 + 24 * 60 * MIN);
    expect(nextDay.isNew).toBe(true);
    expect(nextDay.sessionNumber).toBe(2);
  });

  it('numbers pages within a session and restarts them with a new one', () => {
    const storage = memoryStorage();
    expect(touchSession(storage, MON_0900).pageId).toBe(1);
    expect(startNextPage(storage)).toBe(2);
    expect(touchSession(storage, MON_0900 + MIN).pageId).toBe(2);
    expect(touchSession(storage, MON_0900 + 40 * MIN).pageId).toBe(1);
  });
});
