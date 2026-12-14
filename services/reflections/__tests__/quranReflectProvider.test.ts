import {
  createQuranReflectProvider,
  reflectionLanguages,
} from '../quranReflectProvider';

jest.mock('@/config/branding', () => ({__esModule: true, default: {}}));
jest.mock('@/i18n/language', () => ({currentLanguage: 'ar'}));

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

function respond(body: unknown, status = 200): Promise<Response> {
  return Promise.resolve(
    new Response(typeof body === 'string' ? body : JSON.stringify(body), {
      status,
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
      data: {reflections, page: 1, pages: 1, total: reflections.length},
    });

describe('reflectionLanguages', () => {
  it("puts the reader's language first, then English", () => {
    expect(reflectionLanguages('ur')).toEqual(['ur', 'en']);
    expect(reflectionLanguages('en-GB')).toEqual(['en']);
    expect(reflectionLanguages('pt_BR')).toEqual(['pt', 'en']);
  });

  it('uses the app language by default and drops unsupported ones', () => {
    expect(reflectionLanguages()).toEqual(['ar', 'en']);
    expect(reflectionLanguages('am')).toEqual(['en']);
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
      lang: 'ar,en',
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

  it('drops entries without the fields the UI reads', async () => {
    const {provider} = setup([
      page([reflection, {...reflection, id: 7}, {...reflection, author: null}]),
    ]);
    await expect(provider(1, 1)).resolves.toEqual([reflection]);
  });

  it('rejects on HTTP errors and malformed bodies, and does not cache them', async () => {
    const {provider, fetchImpl} = setup([
      () => respond({error: {code: 'QF_UNAVAILABLE'}}, 503),
      () => respond('not json'),
      () => respond({data: {items: []}}),
      page(),
    ]);
    await expect(provider(1, 1)).rejects.toThrow('reflections_503');
    await expect(provider(1, 1)).rejects.toThrow('reflections_malformed');
    await expect(provider(1, 1)).rejects.toThrow('reflections_malformed');
    await expect(provider(1, 1)).resolves.toEqual([reflection]);
    expect(fetchImpl).toHaveBeenCalledTimes(4);
  });

  it('rejects without a backend address', async () => {
    const provider = createQuranReflectProvider({resolveBase: () => null});
    await expect(provider(1, 1)).rejects.toThrow('reflections_unconfigured');
  });
});
