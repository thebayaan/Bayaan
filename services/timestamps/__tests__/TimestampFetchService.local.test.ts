/**
 * RFC-019 local-timestamp seam — Bucket A standing regression test.
 *
 * Sprint 41 adopted upstream's `branding.timestampLocalProvider` +
 * `branding.timestampLocalSurahList` pair (Bayaan #305), retiring the
 * hand-patched `'local'` source branch `TimestampFetchService` carried since
 * Sprint 8. That branch was silently dropped once before (Sprint 26's
 * wholesale absorption; restored via 93821ea) — this suite pins the behavior
 * so a future wholesale take of the service OR an accidental unwiring of the
 * branding pair fails CI instead of silently emptying the Mushaf Player
 * Settings reciter dropdown.
 *
 * `config/branding.js` is CJS whose RFC-019 fields lazy-`require()` the
 * bundled registry at call time (Sprint 24 rule #2), so importing it here is
 * safe in the jest/node env.
 */
import branding from '@/config/branding';
import type {AyahTimestamp} from '@/types/timestamps';
import {timestampFetchService} from '../TimestampFetchService';
import {timestampDatabaseService} from '../TimestampDatabaseService';

// The SQLite cache pulls in expo-sqlite (native); replace it with a recording
// fake so `fetchAndCache`'s 'local' write path is observable in jest.
jest.mock('../TimestampDatabaseService', () => ({
  timestampDatabaseService: {
    writeTimestamps: jest.fn().mockResolvedValue(undefined),
  },
}));

// Zaynab Talha — Hafs A'n Assem. The one bundled-timings rewayat
// (assets/data/timings/index.ts): 114 surahs, 6,234 ayat.
const ZAYNAB_REWAYAT_ID = 'f543c610-837d-5fc5-825f-0b51752aa3a4';
const UNKNOWN_REWAYAT_ID = '00000000-0000-0000-0000-000000000000';

const mockedWrite = timestampDatabaseService.writeTimestamps as jest.Mock;

// Bind the optional seam pair once; the first assertion below turns a missing
// wiring into a named failure instead of a TypeError mid-suite.
const provider = branding.timestampLocalProvider;
const surahList = branding.timestampLocalSurahList;

function requireProvider(): NonNullable<typeof provider> {
  if (!provider) throw new Error('branding.timestampLocalProvider not wired');
  return provider;
}

function requireSurahList(): NonNullable<typeof surahList> {
  if (!surahList) {
    throw new Error('branding.timestampLocalSurahList not wired');
  }
  return surahList;
}

describe('RFC-019 branding seam (timestampLocalProvider + timestampLocalSurahList)', () => {
  it('branding wires both fields as functions', () => {
    expect(typeof provider).toBe('function');
    expect(typeof surahList).toBe('function');
  });

  it("coverage list reports all 114 surahs for Zaynab's rewayat", () => {
    const list = requireSurahList()(ZAYNAB_REWAYAT_ID) ?? [];
    expect(list).toHaveLength(114);
    // Exact allow-list semantics: every surah 1–114 present, ascending.
    expect(list[0]).toBe(1);
    expect(list[113]).toBe(114);
    expect(new Set(list).size).toBe(114);
  });

  it('provider resolves >0 well-shaped timestamps for surah 1', () => {
    const timings = requireProvider()(ZAYNAB_REWAYAT_ID, 1) ?? [];
    expect(timings.length).toBeGreaterThan(0);
    // Same first-element shape contract TimestampFetchService validates.
    const first: AyahTimestamp = timings[0];
    expect(typeof first.surahNumber).toBe('number');
    expect(typeof first.ayahNumber).toBe('number');
    expect(typeof first.timestampFrom).toBe('number');
    expect(typeof first.timestampTo).toBe('number');
    expect(typeof first.durationMs).toBe('number');
  });

  it('coverage list and provider agree (RFC-019 contract: every listed surah has data)', () => {
    const list = requireSurahList()(ZAYNAB_REWAYAT_ID) ?? [];
    expect(list.length).toBeGreaterThan(0);
    for (const surah of list) {
      const timings = requireProvider()(ZAYNAB_REWAYAT_ID, surah);
      expect(timings && timings.length > 0).toBe(true);
    }
  });

  it('reports no local coverage for an unknown rewayat', () => {
    expect(requireSurahList()(UNKNOWN_REWAYAT_ID)).toBeNull();
    expect(requireProvider()(UNKNOWN_REWAYAT_ID, 1)).toBeNull();
  });
});

describe('TimestampFetchService through the RFC-019 seam', () => {
  beforeEach(() => {
    mockedWrite.mockClear();
    // Any network fetch on the local path is a regression — fail loudly.
    global.fetch = jest.fn(() =>
      Promise.reject(new Error('unexpected network fetch on local path')),
    ) as unknown as typeof fetch;
  });

  it("hasSource is true for Zaynab's rewayat (gates the Mushaf Player Settings reciter dropdown — mushafPlayerStore.computeAvailableReciters)", () => {
    expect(timestampFetchService.hasSource(ZAYNAB_REWAYAT_ID)).toBe(true);
  });

  it('hasSource is false for a rewayat with neither local nor R2 coverage', () => {
    expect(timestampFetchService.hasSource(UNKNOWN_REWAYAT_ID)).toBe(false);
  });

  it('hasSurah answers from the exact local allow-list', () => {
    expect(timestampFetchService.hasSurah(ZAYNAB_REWAYAT_ID, 1)).toBe(true);
    expect(timestampFetchService.hasSurah(ZAYNAB_REWAYAT_ID, 114)).toBe(true);
    expect(timestampFetchService.hasSurah(ZAYNAB_REWAYAT_ID, 115)).toBe(false);
  });

  it("fetchAndCache resolves surah 1 from the bundle, caches it as source 'local', and never touches the network", async () => {
    const result = await timestampFetchService.fetchAndCache(
      ZAYNAB_REWAYAT_ID,
      1,
    );

    expect(result).not.toBeNull();
    const timings = result ?? [];
    expect(timings.length).toBeGreaterThan(0);
    expect(timings[0].surahNumber).toBe(1);

    expect(mockedWrite).toHaveBeenCalledTimes(1);
    const [rewayatId, surahNumber, written, source] = mockedWrite.mock
      .calls[0] as [string, number, unknown[], string];
    expect(rewayatId).toBe(ZAYNAB_REWAYAT_ID);
    expect(surahNumber).toBe(1);
    expect(written).toBe(result);
    expect(source).toBe('local');

    expect(global.fetch).not.toHaveBeenCalled();
  });

  it('fetchAndCache returns null (no cache write, no fetch) for a rewayat with no coverage anywhere', async () => {
    const result = await timestampFetchService.fetchAndCache(
      UNKNOWN_REWAYAT_ID,
      1,
    );
    expect(result).toBeNull();
    expect(mockedWrite).not.toHaveBeenCalled();
    expect(global.fetch).not.toHaveBeenCalled();
  });
});
