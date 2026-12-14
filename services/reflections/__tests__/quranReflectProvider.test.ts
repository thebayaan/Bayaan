// @ai-generated
import {
  createQuranReflectProvider,
  isQuranReflectConfigured,
  reflectionLanguage,
} from '../quranReflectProvider';

jest.mock('@/config/branding', () => ({__esModule: true, default: {}}));
jest.mock('@/i18n/language', () => ({currentLanguage: 'ar'}));
const mockAuthConfig = {apiUrl: 'https://bff.bayaan.test/'};
jest.mock('@/config/bayaanAuth', () => ({
  get bayaanAuthConfig() {
    return mockAuthConfig;
  },
}));

const reflection = {
  id: '39454',
  author: {name: 'Khalisa M.', handle: 'theniyyahjournal', verified: false},
  body: 'When I came across this verse',
  likesCount: 30,
  commentsCount: 0,
  publishedAt: '2025-08-08T00:00:00.000Z',
  url: 'https://quranreflect.com/posts/39454',
  language: 'en',
};

function respond(
  body: unknown,
  status = 200,
  headers: Record<string, string> = {},
): Promise<Response> {
  return Promise.resolve(
    new Response(typeof body === 'string' ? body : JSON.stringify(body), {
      status,
      headers,
    }),
  );
}

function setup(responses: Array<() => Promise<Response>>, clock = {now: 0}) {
  const fetchImpl = jest.fn((_url: string, _init?: RequestInit) => {
    const next = responses.shift();
    if (!next) throw new Error('unexpected request');
    return next();
  });
  const provider = createQuranReflectProvider({
    fetchImpl: fetchImpl as unknown as typeof fetch,
    now: () => clock.now,
    resolveBase: () => 'https://api.bayaan.test',
    apiKey: () => 'key',
  });
  return {provider, fetchImpl, clock};
}

const page =
  (reflections: unknown[] = [reflection]) =>
  () =>
    respond({
      data: {
        reflections,
        language: 'en',
        page: 1,
        pages: 1,
        total: reflections.length,
      },
    });

const failure =
  (status: number, code = 'QF_UNAVAILABLE', headers = {}) =>
  () =>
    respond({error: {code, message: 'x'}}, status, headers);

describe('reflectionLanguage', () => {
  it("asks for the reader's language only", () => {
    expect(reflectionLanguage('ur')).toBe('ur');
    expect(reflectionLanguage('en-GB')).toBe('en');
    expect(reflectionLanguage('pt_BR')).toBe('pt');
  });

  it('uses the app language by default and English for unsupported ones', () => {
    expect(reflectionLanguage()).toBe('ar');
    expect(reflectionLanguage('am')).toBe('en');
  });
});

describe('createQuranReflectProvider', () => {
  it('asks the backend for popular reflections with the API key', async () => {
    const {provider, fetchImpl} = setup([page()]);
    await expect(provider(2, 255)).resolves.toEqual([reflection]);

    const [url, init] = fetchImpl.mock.calls[0];
    const parsed = new URL(url);
    expect(`${parsed.origin}${parsed.pathname}`).toBe(
      'https://api.bayaan.test/v1/qf/reflections',
    );
    expect(Object.fromEntries(parsed.searchParams)).toEqual({
      verse_key: '2:255',
      lang: 'ar',
      sort: 'popular',
      limit: '10',
    });
    expect(init?.headers).toEqual({Authorization: 'Bearer key'});
  });

  it('serves one ayah from cache until the entry expires', async () => {
    const {provider, fetchImpl, clock} = setup([page(), page()]);
    await provider(2, 255);
    await provider(2, 255);
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    clock.now = 5 * 60_000 + 1;
    await provider(2, 255);
    expect(fetchImpl).toHaveBeenCalledTimes(2);
  });

  it('caches per language', async () => {
    const {provider, fetchImpl} = setup([page(), page()]);
    await provider(1, 1);
    await provider(1, 1, 'en');
    expect(fetchImpl).toHaveBeenCalledTimes(2);
  });

  it('shares one request between the inline card and the popup', async () => {
    const {provider, fetchImpl} = setup([page()]);
    const [inline, popup] = await Promise.all([provider(1, 1), provider(1, 1)]);
    expect(inline).toBe(popup);
    expect(fetchImpl).toHaveBeenCalledTimes(1);
  });

  it('keeps lessons and untyped entries, and drops unknown types', async () => {
    const lesson = {...reflection, id: '12858', type: 'lesson'};
    const typed = {...reflection, id: '2', type: 'reflection'};
    const {provider} = setup([
      page([
        reflection,
        lesson,
        typed,
        {...reflection, id: '3', type: 'question'},
        {...reflection, id: '4', type: 2},
      ]),
    ]);
    await expect(provider(1, 1)).resolves.toEqual([reflection, lesson, typed]);
  });

  it('drops entries without the fields the UI reads', async () => {
    const {provider} = setup([
      page([reflection, {...reflection, id: 7}, {...reflection, author: null}]),
    ]);
    await expect(provider(1, 1)).resolves.toEqual([reflection]);
  });

  it('rejects on HTTP errors and malformed bodies', async () => {
    const clock = {now: 0};
    const {provider} = setup(
      [failure(502), () => respond('not json'), () => respond({data: {}})],
      clock,
    );
    await expect(provider(1, 1)).rejects.toThrow('reflections_502');
    clock.now += 60_001;
    await expect(provider(1, 2)).rejects.toThrow('reflections_malformed');
    clock.now += 60_001;
    await expect(provider(1, 3)).rejects.toThrow('reflections_malformed');
  });

  it('keeps a failed ayah failed for a minute, then asks again', async () => {
    const clock = {now: 0};
    const {provider, fetchImpl} = setup([failure(502), page()], clock);
    await expect(provider(1, 1)).rejects.toThrow('reflections_502');
    clock.now = 59_000;
    await expect(provider(1, 1)).rejects.toThrow('reflections_502');
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    clock.now = 60_001;
    await expect(provider(1, 1)).resolves.toEqual([reflection]);
    expect(fetchImpl).toHaveBeenCalledTimes(2);
  });

  it('pauses every ayah after a failure, for Retry-After when given', async () => {
    const clock = {now: 0};
    const {provider, fetchImpl} = setup(
      [
        failure(503, 'QF_RATE_LIMITED', {'Retry-After': '120'}),
        page(),
        () => Promise.reject(new TypeError('Network request failed')),
        page(),
      ],
      clock,
    );
    await expect(provider(1, 1)).rejects.toThrow('reflections_503');
    // Scrolling on while the backend is busy makes no requests.
    for (let ayah = 2; ayah <= 7; ayah += 1) {
      await expect(provider(1, ayah)).rejects.toThrow('reflections_paused');
    }
    clock.now = 119_000;
    await expect(provider(2, 1)).rejects.toThrow('reflections_paused');
    expect(fetchImpl).toHaveBeenCalledTimes(1);

    clock.now = 120_001;
    await expect(provider(2, 1)).resolves.toEqual([reflection]);
    // A failure without Retry-After pauses for 30 seconds.
    await expect(provider(2, 2)).rejects.toThrow('Network request failed');
    clock.now = 150_000;
    await expect(provider(2, 3)).rejects.toThrow('reflections_paused');
    clock.now = 150_002;
    await expect(provider(2, 3)).resolves.toEqual([reflection]);
    expect(fetchImpl).toHaveBeenCalledTimes(4);
  });

  it('says when a passive request can succeed again', async () => {
    const clock = {now: 0};
    const {provider} = setup(
      [failure(503, 'QF_RATE_LIMITED', {'Retry-After': '120'})],
      clock,
    );
    const retryIn = (call: Promise<unknown>) =>
      call.then(
        () => undefined,
        (cause: {retryInMs?: number; final?: boolean}) => [
          cause.retryInMs,
          cause.final,
        ],
      );
    // The ayah's failure lasts a minute, but the pause is longer.
    expect(await retryIn(provider(1, 1))).toEqual([120_000, undefined]);
    clock.now = 20_000;
    expect(await retryIn(provider(1, 1))).toEqual([100_000, undefined]);
    expect(await retryIn(provider(1, 2))).toEqual([100_000, undefined]);
  });

  it('caps a long Retry-After at fifteen minutes', async () => {
    const clock = {now: 0};
    const {provider, fetchImpl} = setup(
      [failure(503, 'QF_UNAVAILABLE', {'Retry-After': '86400'}), page()],
      clock,
    );
    await expect(provider(1, 1)).rejects.toThrow('reflections_503');
    clock.now = 15 * 60_000 + 1;
    await expect(provider(1, 2)).resolves.toEqual([reflection]);
    expect(fetchImpl).toHaveBeenCalledTimes(2);
  });

  it.each([
    ['a refused API key', failure(401, 'UNAUTHORIZED'), 'reflections_401'],
    ['a forbidden key', failure(403, 'FORBIDDEN'), 'reflections_403'],
    [
      'reflections turned off',
      failure(503, 'QF_REFLECTIONS_DISABLED'),
      'reflections_503',
    ],
  ])('stops asking for the session after %s', async (_name, first, message) => {
    const clock = {now: 0};
    const {provider, fetchImpl} = setup([first], clock);
    await expect(provider(1, 1)).rejects.toThrow(message);
    clock.now = 24 * 60 * 60_000;
    await expect(provider(1, 2)).rejects.toMatchObject({message, final: true});
    await expect(provider(1, 1, 'en')).rejects.toThrow(message);
    expect(fetchImpl).toHaveBeenCalledTimes(1);
  });

  it('lets the reader retry at once, past the failure cache and the pause', async () => {
    const clock = {now: 0};
    const {provider, fetchImpl} = setup(
      [
        failure(503, 'QF_RATE_LIMITED', {'Retry-After': '600'}),
        failure(502),
        page(),
      ],
      clock,
    );
    await expect(provider(1, 1)).rejects.toThrow('reflections_503');
    // Passive (inline) requests keep backing off.
    await expect(provider(1, 1)).rejects.toThrow('reflections_503');
    await expect(provider(1, 2)).rejects.toThrow('reflections_paused');
    expect(fetchImpl).toHaveBeenCalledTimes(1);

    // The popup opening, then its Retry button.
    await expect(provider(1, 1, undefined, {refresh: true})).rejects.toThrow(
      'reflections_502',
    );
    await expect(provider(1, 1, undefined, {refresh: true})).resolves.toEqual([
      reflection,
    ]);
    expect(fetchImpl).toHaveBeenCalledTimes(3);
    // A success is shared with the inline card.
    await expect(provider(1, 1)).resolves.toEqual([reflection]);
    expect(fetchImpl).toHaveBeenCalledTimes(3);
  });

  it('still stops for the session on refresh after a refused key', async () => {
    const {provider, fetchImpl} = setup([failure(401, 'UNAUTHORIZED')]);
    await expect(provider(1, 1)).rejects.toThrow('reflections_401');
    await expect(provider(1, 1, undefined, {refresh: true})).rejects.toThrow(
      'reflections_401',
    );
    expect(fetchImpl).toHaveBeenCalledTimes(1);
  });

  it("uses the QF BFF base from the app's auth config", async () => {
    const fetchImpl = jest.fn((_url: string) => page()());
    const provider = createQuranReflectProvider({
      fetchImpl: fetchImpl as unknown as typeof fetch,
      apiKey: () => 'key',
    });
    await provider(2, 255);
    expect(fetchImpl.mock.calls[0][0]).toMatch(
      /^https:\/\/bff\.bayaan\.test\/v1\/qf\/reflections\?/,
    );
  });

  it('rejects without a backend address', async () => {
    mockAuthConfig.apiUrl = '';
    const provider = createQuranReflectProvider();
    await expect(provider(1, 1)).rejects.toMatchObject({
      message: 'reflections_unconfigured',
      final: true,
    });
    expect(isQuranReflectConfigured()).toBe(false);
    mockAuthConfig.apiUrl = 'https://bff.bayaan.test/';
    expect(isQuranReflectConfigured()).toBe(true);
  });
});
