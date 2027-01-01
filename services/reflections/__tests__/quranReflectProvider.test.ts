// @ai-generated
import {
  createQuranReflectProvider,
  DEFAULT_PAUSE_MS,
  isQuranReflectConfigured,
  MAX_CONCURRENT_REQUESTS,
  reflectionLanguage,
} from '../quranReflectProvider';
import {useReflectCapabilityStore} from '../reflectionCapability';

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
    fetchImpl,
    now: () => clock.now,
    resolveBase: () => 'https://api.bayaan.test',
    apiKey: () => 'key',
  });
  return {provider, fetchImpl, clock};
}

function pageBody(
  reflections: unknown[] = [reflection],
  extra: Record<string, unknown> = {},
): string {
  return JSON.stringify({
    data: {
      reflections,
      language: 'en',
      page: 1,
      pages: 1,
      total: reflections.length,
      ...extra,
    },
  });
}

const page =
  (reflections: unknown[] = [reflection]) =>
  () =>
    respond(pageBody(reflections));

/** Lets pending requests and body reads settle. */
async function flush(): Promise<void> {
  for (let tick = 0; tick < 5; tick += 1) {
    await new Promise(resolve => setTimeout(resolve, 0));
  }
}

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

  it('records whether the backend offers likes, comments and writing', async () => {
    useReflectCapabilityStore.setState({offered: null, off: false});
    const {provider} = setup([
      () => respond(pageBody([reflection], {interactions: true})),
      () => respond(pageBody([reflection])),
    ]);
    await provider(2, 255);
    expect(useReflectCapabilityStore.getState().offered).toBe(true);
    // A backend that does not say so offers none.
    await provider(2, 256);
    expect(useReflectCapabilityStore.getState().offered).toBe(false);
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

  it('lists one type, page by page, apart from the other and from both', async () => {
    const lesson = {...reflection, id: '2', type: 'lesson'};
    const {provider, fetchImpl} = setup([
      () => respond(pageBody([reflection], {pages: 2})),
      () => respond(pageBody([lesson], {pages: 1})),
      () => respond(pageBody([{...reflection, id: '3'}], {page: 2, pages: 2})),
      page([reflection, lesson]),
    ]);
    const list = provider.listByType!;
    const answers = () =>
      Promise.all([
        list(2, 255, 'reflection', 1),
        list(2, 255, 'lesson', 1),
        list(2, 255, 'reflection', 2),
        provider(2, 255),
      ]);
    const first = await answers();
    expect(first).toEqual([
      {reflections: [reflection], more: true, language: 'en'},
      {reflections: [lesson], more: false, language: 'en'},
      {
        reflections: [{...reflection, id: '3'}],
        more: false,
        language: 'en',
      },
      [reflection, lesson],
    ]);
    // All from the cache now, each its own entry.
    expect(await answers()).toEqual(first);
    const asked = fetchImpl.mock.calls.map(([url]) => {
      const params = new URL(url).searchParams;
      return [params.get('type'), params.get('page')];
    });
    expect(asked).toEqual([
      ['reflection', null],
      ['lesson', null],
      ['reflection', '2'],
      [null, null],
    ]);
  });

  it('keeps the types apart when an older backend sends both', async () => {
    const lesson = {...reflection, id: '2', type: 'lesson'};
    const both = page([reflection, lesson]);
    const {provider} = setup([both, both]);
    const list = provider.listByType!;
    expect((await list(1, 1, 'reflection', 1)).reflections).toEqual([
      reflection,
    ]);
    expect((await list(1, 1, 'lesson', 1)).reflections).toEqual([lesson]);
  });

  it("lists a type from the card's answer when that holds every post", async () => {
    const lesson = {...reflection, id: '2', type: 'lesson'};
    const {provider, fetchImpl} = setup([
      page([reflection, lesson]),
      page([reflection]),
      page([lesson]),
      () => respond(pageBody([reflection, lesson], {pages: 2})),
      page([lesson]),
    ]);
    const list = provider.listByType!;
    await provider(1, 1);
    expect((await list(1, 1, 'reflection', 1)).reflections).toEqual([
      reflection,
    ]);
    expect((await list(1, 1, 'lesson', 1)).reflections).toEqual([lesson]);
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    // None of the type there: the backend may have some in English.
    await provider(1, 2);
    expect((await list(1, 2, 'lesson', 1)).reflections).toEqual([lesson]);
    expect(fetchImpl).toHaveBeenCalledTimes(3);
    // The card's page is not all of them.
    await provider(1, 3);
    await list(1, 3, 'lesson', 1);
    expect(fetchImpl).toHaveBeenCalledTimes(5);
  });

  it('asks for no page the backend would refuse', async () => {
    const {provider} = setup([() => respond(pageBody([], {pages: 80}))]);
    await expect(
      provider.listByType!(1, 1, 'reflection', 50),
    ).resolves.toMatchObject({more: false});
  });

  it('drops entries without the fields the UI reads', async () => {
    const {provider} = setup([
      page([reflection, {...reflection, id: 7}, {...reflection, author: null}]),
    ]);
    await expect(provider(1, 1)).resolves.toEqual([reflection]);
  });

  // @ai-start
  it("keeps an author's opaque key, and drops a malformed one", async () => {
    const keyed = {
      ...reflection,
      id: '2',
      author: {...reflection.author, key: 'author-key'},
    };
    const badKey = {
      ...reflection,
      id: '3',
      author: {...reflection.author, key: 42},
    };
    const {provider} = setup([page([reflection, keyed, badKey])]);
    await expect(provider(1, 1)).resolves.toEqual([reflection, keyed]);
  });

  it('says its reflections take QuranReflect actions', () => {
    expect(setup([]).provider.quranReflectActions).toBe(true);
  });
  // @ai-end

  it('rejects on HTTP errors and malformed bodies with typed codes', async () => {
    const clock = {now: 0};
    const {provider} = setup(
      [failure(502), () => respond('not json'), () => respond({data: {}})],
      clock,
    );
    await expect(provider(1, 1)).rejects.toMatchObject({
      name: 'ReflectionsError',
      code: 'unavailable',
      status: 502,
      final: false,
    });
    clock.now += DEFAULT_PAUSE_MS + 1;
    await expect(provider(1, 2)).rejects.toMatchObject({code: 'malformed'});
    clock.now += DEFAULT_PAUSE_MS + 1;
    await expect(provider(1, 3)).rejects.toMatchObject({code: 'malformed'});
  });

  it("caps responses at the backend's 2 MiB feed cap", async () => {
    const {provider} = setup([
      () =>
        respond({data: {reflections: []}}, 200, {
          'Content-Length': String(2 * 1024 * 1024 + 1),
        }),
      () =>
        respond(pageBody(), 200, {
          'Content-Length': String(2 * 1024 * 1024),
        }),
    ]);
    await expect(provider(1, 1)).rejects.toMatchObject({code: 'malformed'});
    await expect(
      provider(1, 1, undefined, {refresh: true}),
    ).resolves.toHaveLength(1);
  });

  it('does not cache a failure: the ayah is asked again after the pause', async () => {
    const clock = {now: 0};
    const {provider, fetchImpl} = setup([failure(502), page()], clock);
    await expect(provider(1, 1)).rejects.toMatchObject({status: 502});
    clock.now = DEFAULT_PAUSE_MS + 1;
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
    await expect(provider(1, 1)).rejects.toMatchObject({
      code: 'unavailable',
      status: 503,
    });
    // Scrolling on while the backend is busy makes no requests.
    for (let ayah = 2; ayah <= 7; ayah += 1) {
      await expect(provider(1, ayah)).rejects.toMatchObject({code: 'paused'});
    }
    clock.now = 119_000;
    await expect(provider(2, 1)).rejects.toMatchObject({code: 'paused'});
    expect(fetchImpl).toHaveBeenCalledTimes(1);

    clock.now = 120_001;
    await expect(provider(2, 1)).resolves.toEqual([reflection]);
    // A failure without Retry-After pauses every inline card for 30 seconds.
    await expect(provider(2, 2)).rejects.toMatchObject({code: 'network'});
    clock.now = 150_000;
    await expect(provider(2, 3)).rejects.toMatchObject({code: 'paused'});
    clock.now = 150_002;
    await expect(provider(2, 3)).resolves.toEqual([reflection]);
    expect(fetchImpl).toHaveBeenCalledTimes(4);
  });

  it('caps a long Retry-After at fifteen minutes', async () => {
    const clock = {now: 0};
    const {provider, fetchImpl} = setup(
      [failure(503, 'QF_UNAVAILABLE', {'Retry-After': '86400'}), page()],
      clock,
    );
    await expect(provider(1, 1)).rejects.toMatchObject({status: 503});
    clock.now = 15 * 60_000 + 1;
    await expect(provider(1, 2)).resolves.toEqual([reflection]);
    expect(fetchImpl).toHaveBeenCalledTimes(2);
  });

  it.each([
    ['a refused API key', failure(401, 'UNAUTHORIZED'), 'refused'],
    ['a forbidden key', failure(403, 'FORBIDDEN'), 'refused'],
    [
      'reflections turned off',
      failure(503, 'QF_REFLECTIONS_DISABLED'),
      'disabled',
    ],
  ])('stops asking for the session after %s', async (_name, first, code) => {
    const clock = {now: 0};
    const {provider, fetchImpl} = setup([first], clock);
    await expect(provider(1, 1)).rejects.toMatchObject({code, final: true});
    clock.now = 24 * 60 * 60_000;
    await expect(provider(1, 2)).rejects.toMatchObject({code, final: true});
    await expect(provider(1, 1, 'en')).rejects.toMatchObject({code});
    expect(fetchImpl).toHaveBeenCalledTimes(1);
  });

  it('lets the reader retry at once, past the pause', async () => {
    const clock = {now: 0};
    const {provider, fetchImpl} = setup(
      [
        failure(503, 'QF_RATE_LIMITED', {'Retry-After': '600'}),
        failure(502),
        page(),
      ],
      clock,
    );
    await expect(provider(1, 1)).rejects.toMatchObject({status: 503});
    // Passive (inline) requests keep backing off.
    await expect(provider(1, 1)).rejects.toMatchObject({code: 'paused'});
    await expect(provider(1, 2)).rejects.toMatchObject({code: 'paused'});
    expect(fetchImpl).toHaveBeenCalledTimes(1);

    // The popup opening, then its Retry button.
    await expect(
      provider(1, 1, undefined, {refresh: true}),
    ).rejects.toMatchObject({status: 502});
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
    await expect(provider(1, 1)).rejects.toMatchObject({code: 'refused'});
    await expect(
      provider(1, 1, undefined, {refresh: true}),
    ).rejects.toMatchObject({code: 'refused'});
    expect(fetchImpl).toHaveBeenCalledTimes(1);
  });

  it('runs at most three requests at once, the reader first', async () => {
    const releases: Array<() => void> = [];
    const order: string[] = [];
    const fetchImpl = jest.fn((url: string) => {
      order.push(new URL(url).searchParams.get('verse_key') ?? '');
      return new Promise<Response>(resolve => {
        releases.push(() => resolve(new Response(pageBody())));
      });
    });
    const provider = createQuranReflectProvider({
      fetchImpl,
      now: () => 0,
      resolveBase: () => 'https://api.bayaan.test',
      apiKey: () => 'key',
    });
    const calls = [1, 2, 3, 4, 5].map(ayah => provider(1, ayah));
    const popup = provider(2, 255, undefined, {refresh: true});
    await flush();
    expect(fetchImpl).toHaveBeenCalledTimes(MAX_CONCURRENT_REQUESTS);

    releases.shift()?.();
    await flush();
    // The popup's request takes the freed slot ahead of the queued cards.
    expect(order).toEqual(['1:1', '1:2', '1:3', '2:255']);
    while (releases.length > 0) {
      releases.shift()?.();
      await flush();
    }
    await expect(Promise.all([...calls, popup])).resolves.toHaveLength(6);
    expect(fetchImpl).toHaveBeenCalledTimes(6);
  });

  it('drops queued passive requests once a failure pauses them', async () => {
    const releases: Array<(response: Response) => void> = [];
    const fetchImpl = jest.fn(
      (_url: string) =>
        new Promise<Response>(resolve => {
          releases.push(resolve);
        }),
    );
    const provider = createQuranReflectProvider({
      fetchImpl,
      now: () => 0,
      resolveBase: () => 'https://api.bayaan.test',
      apiKey: () => 'key',
    });
    const calls = [1, 2, 3, 4, 5].map(ayah =>
      provider(1, ayah).catch((cause: {code?: string}) => cause.code),
    );
    await flush();
    releases.shift()?.(
      new Response(JSON.stringify({error: {code: 'QF_UNAVAILABLE'}}), {
        status: 503,
      }),
    );
    releases.shift()?.(new Response(pageBody()));
    releases.shift()?.(new Response(pageBody()));
    await expect(Promise.all(calls)).resolves.toEqual([
      'unavailable',
      [reflection],
      [reflection],
      'paused',
      'paused',
    ]);
    expect(fetchImpl).toHaveBeenCalledTimes(3);
  });

  it("uses the QF BFF base from the app's auth config", async () => {
    const fetchImpl = jest.fn((_url: string) => page()());
    const provider = createQuranReflectProvider({
      fetchImpl,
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
      code: 'unconfigured',
      final: true,
    });
    expect(isQuranReflectConfigured()).toBe(false);
    mockAuthConfig.apiUrl = 'https://bff.bayaan.test/';
    expect(isQuranReflectConfigured()).toBe(true);
  });

  /** A provider whose requests wait until released, one per call. */
  function heldProvider(clock = {now: 0}) {
    const releases: Array<(response: Response) => void> = [];
    const order: string[] = [];
    const fetchImpl = jest.fn((url: string) => {
      order.push(new URL(url).searchParams.get('verse_key') ?? '');
      return new Promise<Response>(resolve => {
        releases.push(resolve);
      });
    });
    const provider = createQuranReflectProvider({
      fetchImpl,
      now: () => clock.now,
      resolveBase: () => 'https://api.bayaan.test',
      apiKey: () => 'key',
    });
    return {provider, fetchImpl, releases, order, clock};
  }

  it("moves an ayah's queued inline request to the front for the popup, past the pause", async () => {
    const {provider, fetchImpl, releases, order} = heldProvider();
    const running = [1, 2, 3].map(ayah =>
      provider(1, ayah).catch((cause: {code?: string}) => cause.code),
    );
    const queuedCard = provider(1, 4).catch(
      (cause: {code?: string}) => cause.code,
    );
    const otherCard = provider(1, 5).catch(
      (cause: {code?: string}) => cause.code,
    );
    const lastCard = provider(1, 6).catch(
      (cause: {code?: string}) => cause.code,
    );
    await flush();
    expect(fetchImpl).toHaveBeenCalledTimes(MAX_CONCURRENT_REQUESTS);

    // The reader opens 1:6's popup while its card's request is queued last.
    const popup = provider(1, 6, undefined, {refresh: true});
    // A failure pauses passive requests before any slot frees.
    releases.shift()?.(
      new Response(JSON.stringify({error: {code: 'QF_UNAVAILABLE'}}), {
        status: 503,
      }),
    );
    await flush();
    expect(order).toEqual(['1:1', '1:2', '1:3', '1:6']);
    releases.shift()?.(new Response(pageBody()));
    releases.shift()?.(new Response(pageBody()));
    releases.shift()?.(new Response(pageBody()));
    await expect(popup).resolves.toEqual([reflection]);
    await expect(lastCard).resolves.toEqual([reflection]);
    await expect(queuedCard).resolves.toBe('paused');
    await expect(otherCard).resolves.toBe('paused');
    await expect(Promise.all(running)).resolves.toEqual([
      'unavailable',
      [reflection],
      [reflection],
    ]);
    expect(fetchImpl).toHaveBeenCalledTimes(4);
  });

  it('drops a queued inline request once every card asking for it aborts', async () => {
    const {provider, fetchImpl, releases, order} = heldProvider();
    [1, 2, 3].forEach(ayah => {
      provider(1, ayah).catch(() => undefined);
    });
    const first = new AbortController();
    const second = new AbortController();
    const left = provider(1, 4, undefined, {signal: first.signal}).catch(
      (cause: {code?: string}) => cause.code,
    );
    const stillShown = provider(1, 4, undefined, {signal: second.signal});
    const gone = new AbortController();
    const dropped = provider(1, 5, undefined, {signal: gone.signal}).catch(
      (cause: {code?: string}) => cause.code,
    );
    await flush();

    first.abort();
    gone.abort();
    await expect(dropped).resolves.toBe('aborted');
    for (let index = 0; index < 4; index += 1) {
      releases.shift()?.(new Response(pageBody()));
      await flush();
    }
    await expect(stillShown).resolves.toEqual([reflection]);
    await expect(left).resolves.toEqual([reflection]);
    expect(order).toEqual(['1:1', '1:2', '1:3', '1:4']);
    expect(fetchImpl).toHaveBeenCalledTimes(4);
    // An abort is not a failure: nothing is paused.
    releases.length = 0;
    const next = provider(1, 7);
    await flush();
    releases.shift()?.(new Response(pageBody()));
    await expect(next).resolves.toEqual([reflection]);
  });

  it('tells a failed caller when the pause ends, with one shared signal', async () => {
    jest.useFakeTimers();
    try {
      const clock = {now: 0};
      const {provider} = setup([failure(503), page()], clock);
      type Failure = {code?: string; resumed?: Promise<void>};
      const failed = (await provider(1, 1).catch(
        (cause: Failure) => cause,
      )) as Failure;
      const paused = (await provider(1, 2).catch(
        (cause: Failure) => cause,
      )) as Failure;
      expect(paused).toMatchObject({code: 'paused'});
      expect(failed.resumed).toBeInstanceOf(Promise);
      expect(paused.resumed).toBe(failed.resumed);

      let resumed = false;
      void failed.resumed?.then(() => {
        resumed = true;
      });
      clock.now = DEFAULT_PAUSE_MS - 1;
      jest.advanceTimersByTime(DEFAULT_PAUSE_MS - 1);
      await Promise.resolve();
      expect(resumed).toBe(false);
      clock.now = DEFAULT_PAUSE_MS;
      jest.advanceTimersByTime(1);
      await Promise.resolve();
      expect(resumed).toBe(true);
      await expect(provider(1, 2)).resolves.toEqual([reflection]);
    } finally {
      jest.useRealTimers();
    }
  });

  it('starts a fresh request when the popup asks in the tick its last card aborts', async () => {
    const {provider, fetchImpl, releases, order} = heldProvider();
    [1, 2, 3].forEach(ayah => {
      provider(1, ayah).catch(() => undefined);
    });
    const card = new AbortController();
    const dropped = provider(1, 4, undefined, {signal: card.signal}).catch(
      (cause: {code?: string}) => cause.code,
    );
    await flush();

    card.abort();
    const popup = provider(1, 4, undefined, {refresh: true});
    await expect(dropped).resolves.toBe('aborted');
    releases.shift()?.(new Response(pageBody()));
    await flush();
    expect(order).toEqual(['1:1', '1:2', '1:3', '1:4']);
    releases.pop()?.(new Response(pageBody()));
    await expect(popup).resolves.toEqual([reflection]);
    expect(fetchImpl).toHaveBeenCalledTimes(4);
  });
});
