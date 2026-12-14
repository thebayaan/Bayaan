// @ai-generated
import {
  BUNDLED_SOURCE,
  bundledChapterInfo,
  cachedChapterInfo,
  initialChapterInfo,
  loadChapterInfo,
  parseChapterInfoResponse,
  resetChapterInfoBackoffForTests,
  type ChapterInfoDeps,
  type ChapterInfoStorage,
} from '../chapterInfo';

const DAY = 24 * 60 * 60_000;

function memoryStorage(): ChapterInfoStorage & {values: Map<string, string>} {
  const values = new Map<string, string>();
  return {
    values,
    getString: key => values.get(key),
    set: (key, value) => {
      values.set(key, value);
    },
  };
}

function body(chapterId: number, language = 'en', text = '<p>Themes</p>') {
  return {
    data: {
      chapter_id: chapterId,
      language,
      resource_id: 1030,
      author_name: 'Muhammad al-Tahir ibn Ashur',
      source: 'Adapted from Tafsir Ibn Ashur',
      short_text: '',
      text,
    },
  };
}

function jsonResponse(
  value: unknown,
  status = 200,
  headers: Record<string, string> = {},
): Response {
  return {
    ok: status >= 200 && status < 300,
    status,
    headers: new Headers(headers),
    json: async () => value,
  } as Response;
}

let clock = 1_000_000;
let storage: ReturnType<typeof memoryStorage>;
let fetchImpl: jest.Mock;

function deps(
  overrides: Partial<ChapterInfoDeps> = {},
): Partial<ChapterInfoDeps> {
  return {
    storage,
    fetchImpl: fetchImpl as unknown as typeof fetch,
    now: () => clock,
    apiBase: 'https://api.test',
    apiKey: 'key',
    bundled: () => ({text: '<h2>Name</h2>'}),
    ...overrides,
  };
}

beforeEach(() => {
  clock = 1_000_000;
  storage = memoryStorage();
  fetchImpl = jest.fn();
  resetChapterInfoBackoffForTests();
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});

afterEach(() => {
  jest.restoreAllMocks();
});

describe('loadChapterInfo', () => {
  test('fetches through the backend with the API key and keeps the result', async () => {
    fetchImpl.mockResolvedValue(jsonResponse(body(2, 'ar')));
    const info = await loadChapterInfo(2, 'ar', deps());

    expect(fetchImpl).toHaveBeenCalledWith(
      'https://api.test/v1/qf/chapters/2/info?language=ar',
      expect.objectContaining({headers: {Authorization: 'Bearer key'}}),
    );
    expect(info).toEqual({
      chapterId: 2,
      language: 'ar',
      html: '<p>Themes</p>',
      source: 'Adapted from Tafsir Ibn Ashur',
      origin: 'quran-foundation',
    });
    expect(cachedChapterInfo(2, 'ar', {storage})).toEqual(info);
  });

  test('uses a device copy younger than a week without asking again', async () => {
    fetchImpl.mockResolvedValue(jsonResponse(body(2)));
    await loadChapterInfo(2, 'en', deps());
    clock += 7 * DAY - 1;
    await loadChapterInfo(2, 'en', deps());
    expect(fetchImpl).toHaveBeenCalledTimes(1);

    clock += 1;
    fetchImpl.mockResolvedValue(jsonResponse(body(2, 'en', '<p>new</p>')));
    expect((await loadChapterInfo(2, 'en', deps()))?.html).toBe('<p>new</p>');
    expect(fetchImpl).toHaveBeenCalledTimes(2);
  });

  test('keeps languages apart', async () => {
    fetchImpl
      .mockResolvedValueOnce(jsonResponse(body(1, 'en')))
      .mockResolvedValueOnce(jsonResponse(body(1, 'ar', '<p>عربي</p>')));
    await loadChapterInfo(1, 'en', deps());
    await loadChapterInfo(1, 'ar', deps());
    expect(cachedChapterInfo(1, 'en', {storage})?.html).toBe('<p>Themes</p>');
    expect(cachedChapterInfo(1, 'ar', {storage})?.html).toBe('<p>عربي</p>');
  });

  test('falls back to an old device copy when the backend fails', async () => {
    fetchImpl.mockResolvedValueOnce(jsonResponse(body(1)));
    await loadChapterInfo(1, 'en', deps());
    clock += 30 * DAY;
    fetchImpl.mockRejectedValueOnce(new Error('offline'));
    const info = await loadChapterInfo(1, 'en', deps());
    expect(info?.origin).toBe('quran-foundation');
    expect(info?.html).toBe('<p>Themes</p>');
  });

  test('falls back to the bundled English text, and backs off after a failure', async () => {
    fetchImpl.mockResolvedValue(
      jsonResponse({error: {code: 'QF_CHAPTER_INFO_DISABLED'}}, 503),
    );
    const bundled = {
      chapterId: 1,
      language: 'en',
      html: '<h2>Name</h2>',
      source: BUNDLED_SOURCE,
      origin: 'bundled',
    };
    expect(await loadChapterInfo(1, 'ar', deps())).toEqual(bundled);
    expect(await loadChapterInfo(1, 'ar', deps())).toEqual(bundled);
    expect(fetchImpl).toHaveBeenCalledTimes(1);

    clock += 5 * 60_000;
    fetchImpl.mockResolvedValue(jsonResponse(body(1, 'ar')));
    expect((await loadChapterInfo(1, 'ar', deps()))?.origin).toBe(
      'quran-foundation',
    );
  });

  test('treats a malformed body or another chapter as a failure', async () => {
    fetchImpl.mockResolvedValueOnce(jsonResponse(body(2)));
    expect((await loadChapterInfo(1, 'en', deps()))?.origin).toBe('bundled');
    expect(storage.values.size).toBe(0);
  });

  test('uses the bundled text without a configured backend', async () => {
    expect(
      (await loadChapterInfo(1, 'en', deps({apiBase: null})))?.origin,
    ).toBe('bundled');
    expect((await loadChapterInfo(1, 'en', deps({apiKey: null})))?.origin).toBe(
      'bundled',
    );
    expect(fetchImpl).not.toHaveBeenCalled();
  });

  test('ignores corrupt or outdated device entries', async () => {
    storage.set('1:en', '{not json');
    storage.set('2:en', JSON.stringify({v: 0, fetchedAt: clock, info: {}}));
    expect(cachedChapterInfo(1, 'en', {storage})).toBeNull();
    expect(cachedChapterInfo(2, 'en', {storage})).toBeNull();
    fetchImpl.mockResolvedValue(jsonResponse(body(1)));
    expect((await loadChapterInfo(1, 'en', deps()))?.origin).toBe(
      'quran-foundation',
    );
  });

  test('returns null for an unknown chapter without fetching', async () => {
    expect(await loadChapterInfo(0, 'en', deps())).toBeNull();
    expect(await loadChapterInfo(115, 'en', deps())).toBeNull();
    expect(cachedChapterInfo(115, 'en', {storage})).toBeNull();
    expect(fetchImpl).not.toHaveBeenCalled();
  });
});

describe('bundled and parsed info', () => {
  test('the bundled file covers all 114 surahs', () => {
    for (let id = 1; id <= 114; id++) {
      expect(bundledChapterInfo(id)?.html).toBeTruthy();
    }
    expect(bundledChapterInfo(115)).toBeNull();
    expect(bundledChapterInfo(2, {bundled: () => undefined})).toBeNull();
  });

  test('a blank source is dropped', () => {
    const parsed = parseChapterInfoResponse(
      {data: {...body(3).data, source: '  '}},
      3,
    );
    expect(parsed?.source).toBeNull();
    expect(parseChapterInfoResponse(null, 3)).toBeNull();
    expect(
      parseChapterInfoResponse({data: {...body(3).data, text: ''}}, 3),
    ).toBeNull();
  });
});

describe('failures', () => {
  const ok = (id: number) => jsonResponse(body(id));

  test('a 404 only holds back that chapter and language', async () => {
    fetchImpl.mockResolvedValueOnce(jsonResponse({}, 404));
    expect((await loadChapterInfo(1, 'en', deps()))?.origin).toBe('bundled');
    fetchImpl.mockResolvedValueOnce(ok(2));
    expect((await loadChapterInfo(2, 'en', deps()))?.origin).toBe(
      'quran-foundation',
    );
    await loadChapterInfo(1, 'en', deps());
    expect(fetchImpl).toHaveBeenCalledTimes(2);

    clock += 30 * 60_000;
    fetchImpl.mockResolvedValueOnce(ok(1));
    expect((await loadChapterInfo(1, 'en', deps()))?.origin).toBe(
      'quran-foundation',
    );
  });

  test('a malformed answer only holds back that chapter', async () => {
    fetchImpl
      .mockResolvedValueOnce({
        ok: true,
        status: 200,
        headers: new Headers(),
        json: async () => {
          throw new Error('bad json');
        },
      } as unknown as Response)
      .mockResolvedValueOnce(ok(3));
    expect((await loadChapterInfo(1, 'en', deps()))?.origin).toBe('bundled');
    expect((await loadChapterInfo(3, 'en', deps()))?.origin).toBe(
      'quran-foundation',
    );
  });

  test('a network failure holds back every chapter for five minutes', async () => {
    fetchImpl.mockRejectedValueOnce(new TypeError('Network request failed'));
    await loadChapterInfo(1, 'en', deps());
    clock += 5 * 60_000 - 1;
    expect((await loadChapterInfo(2, 'en', deps()))?.origin).toBe('bundled');
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    clock += 1;
    fetchImpl.mockResolvedValueOnce(ok(2));
    expect((await loadChapterInfo(2, 'en', deps()))?.origin).toBe(
      'quran-foundation',
    );
  });

  test('a 503 honours Retry-After for every chapter', async () => {
    fetchImpl.mockResolvedValueOnce(
      jsonResponse({}, 503, {'Retry-After': '1200'}),
    );
    await loadChapterInfo(1, 'en', deps());
    clock += 20 * 60_000 - 1;
    await loadChapterInfo(2, 'en', deps());
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    clock += 1;
    fetchImpl.mockResolvedValueOnce(ok(2));
    expect((await loadChapterInfo(2, 'en', deps()))?.origin).toBe(
      'quran-foundation',
    );
  });

  test('a failing cache write still returns the answer, without backing off', async () => {
    const failingWrites: ChapterInfoStorage = {
      getString: () => undefined,
      set: () => {
        throw new Error('disk full');
      },
    };
    fetchImpl.mockResolvedValueOnce(ok(1)).mockResolvedValueOnce(ok(2));
    expect(
      (await loadChapterInfo(1, 'en', deps({storage: failingWrites})))?.origin,
    ).toBe('quran-foundation');
    expect(
      (await loadChapterInfo(2, 'en', deps({storage: failingWrites})))?.origin,
    ).toBe('quran-foundation');
  });

  test('a failing cache read is a miss, not an error', async () => {
    const failingReads: ChapterInfoStorage = {
      getString: () => {
        throw new Error('mmkv');
      },
      set: () => undefined,
    };
    expect(cachedChapterInfo(1, 'en', {storage: failingReads})).toBeNull();
    fetchImpl.mockResolvedValueOnce(ok(1));
    expect(
      (await loadChapterInfo(1, 'en', deps({storage: failingReads})))?.origin,
    ).toBe('quran-foundation');
    fetchImpl.mockRejectedValueOnce(new Error('offline'));
    resetChapterInfoBackoffForTests();
    expect(
      (await loadChapterInfo(1, 'en', deps({storage: failingReads})))?.origin,
    ).toBe('bundled');
  });
});

describe('initialChapterInfo', () => {
  test('is the bundled English text before anything was fetched', () => {
    expect(initialChapterInfo(103, 'ar')).toMatchObject({
      chapterId: 103,
      language: 'en',
      source: BUNDLED_SOURCE,
      origin: 'bundled',
    });
    expect(initialChapterInfo(115, 'en')).toBeNull();
  });
});
