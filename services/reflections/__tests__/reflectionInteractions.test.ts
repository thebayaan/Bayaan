// @ai-generated
/**
 * The client for QuranReflect actions through the Bayaan backend: what it
 * sends, how backend failures map to the codes the UI acts on (a missing
 * scope versus any other 403, an invalid session versus a refusal
 * upstream, a timeout, a write still in progress), and that only an invalid
 * session met by an action is forgotten.
 */
let mockProvider: {quranReflectActions?: boolean} | undefined;
jest.mock('@/config/bayaanAuth', () => ({
  bayaanAuthConfig: {apiUrl: 'https://api.bayaan.test', qfSyncEnabled: true},
}));
jest.mock('@/services/auth/bayaanAuthService', () => ({
  bayaanAuthService: {revokeSession: jest.fn()},
}));
jest.mock('@/services/auth/bayaanSessionStorage', () => ({
  getBayaanSession: jest.fn(),
}));
jest.mock('@/store/bayaanAuthStore', () => ({
  useBayaanAuthStore: {getState: () => ({setSignedOut: jest.fn()})},
}));
jest.mock('@/config/branding', () => ({
  __esModule: true,
  default: {
    get communityReflectionsProvider() {
      return mockProvider;
    },
  },
}));

import {
  createReflectionInteractions,
  likedLookupTimeoutMs,
  ReflectActionError,
  reflectionInteractionsAvailable,
  writeMayHaveLanded,
} from '../reflectionInteractions';
import {useReflectCapabilityStore} from '../reflectionCapability';
import type {BayaanOpaqueSession} from '@/types/bayaan-auth';

const session = {
  token: 'bayaan-session-token',
  profile: {accountId: 'account-1', email: 'r@example.test', name: 'R'},
} as unknown as BayaanOpaqueSession;

function jsonResponse(body: unknown, status = 200) {
  const text = JSON.stringify(body);
  const bytes = new TextEncoder().encode(text);
  return {
    ok: status >= 200 && status < 300,
    status,
    headers: new Headers({'content-length': String(bytes.byteLength)}),
    body: new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(bytes);
        controller.close();
      },
    }),
    text: () => Promise.resolve(text),
    json: () => Promise.resolve(body),
  } as Response;
}

function setup(
  response: Response | (() => Promise<Response>),
  timeoutMs?: number,
) {
  const fetchImpl = jest.fn((_url: string, _init?: RequestInit) =>
    typeof response === 'function' ? response() : Promise.resolve(response),
  );
  const onSessionRefused = jest.fn();
  const api = createReflectionInteractions({
    fetchImpl,
    resolveBase: () => 'https://api.bayaan.test',
    getSession: async () => session,
    onSessionRefused,
    ...(timeoutMs ? {timeoutMs} : {}),
  });
  return {api, fetchImpl, onSessionRefused};
}

function headers(init: RequestInit | undefined): Record<string, string> {
  return init?.headers as Record<string, string>;
}

async function failure(promise: Promise<unknown>): Promise<ReflectActionError> {
  try {
    await promise;
  } catch (error) {
    expect(error).toBeInstanceOf(ReflectActionError);
    return error as ReflectActionError;
  }
  throw new Error('expected a failure');
}

/** One of the reader's own reflections, as the backend sends it. */
const mine = {
  id: '41234',
  body: 'A reflection of mine',
  ranges: [{surah: 2, from: 255, to: 257}],
  visibility: 'public',
  status: 'under_review',
  language: 'en',
  likesCount: 3,
  commentsCount: 1,
  createdAt: '2026-12-01T00:00:00.000Z',
  updatedAt: '2026-12-02T00:00:00.000Z',
};

describe('reflectionInteractions', () => {
  it('sends a like as PUT with the session token', async () => {
    const {api, fetchImpl} = setup(jsonResponse({liked: true}));
    await expect(api.setLiked('10023', true)).resolves.toBe(true);
    const [url, init] = fetchImpl.mock.calls[0];
    expect(url).toBe('https://api.bayaan.test/v1/qf/reflect/posts/10023/like');
    expect(init?.method).toBe('PUT');
    expect(JSON.parse(String(init?.body))).toEqual({liked: true});
    expect((init?.headers as Record<string, string>).Authorization).toBe(
      'Bearer bayaan-session-token',
    );
  });

  it('asks for liked state in one request; a failed lookup (null) stays unknown', async () => {
    const {api, fetchImpl} = setup(
      jsonResponse({liked: {'1': true, '2': false, '3': null}}),
    );
    await expect(api.getLiked(['1', '2', '3'])).resolves.toEqual({
      '1': true,
      '2': false,
    });
    expect(fetchImpl.mock.calls[0][0]).toBe(
      'https://api.bayaan.test/v1/qf/reflect/posts/liked?ids=1,2,3',
    );
  });

  it('drops malformed comments from a page', async () => {
    const good = {
      id: 'c1',
      postId: '10023',
      body: 'JazakAllah khair',
      createdAt: '2026-12-01T00:00:00.000Z',
      likesCount: 0,
      isOwn: false,
      author: {key: 'k1', name: 'A', handle: 'a', verified: false},
    };
    const {api, fetchImpl} = setup(
      jsonResponse({
        comments: [good, {id: 'c2'}],
        page: 1,
        pages: 2,
        total: 21,
      }),
    );
    await expect(api.listComments('10023')).resolves.toEqual({
      comments: [good],
      page: 1,
      pages: 2,
      total: 21,
    });
    expect(fetchImpl.mock.calls[0][0]).toContain(
      '/posts/10023/comments?page=1&limit=20',
    );
  });

  it('treats a post with no comments, or a deleted one (pages 0), as nothing more to load', async () => {
    const {api} = setup(
      jsonResponse({comments: [], page: 0, pages: 0, total: 0}),
    );
    await expect(api.listComments('10023')).resolves.toEqual({
      comments: [],
      page: 1,
      pages: 0,
      total: 0,
    });
  });

  it('writes a reflection on a verse with its Idempotency-Key and returns its id', async () => {
    const {api, fetchImpl} = setup(jsonResponse({post: {id: '555'}}, 201));
    await expect(
      api.createReflection('2:255', 'A reflection long enough', 'key-1'),
    ).resolves.toEqual({id: '555'});
    const [url, init] = fetchImpl.mock.calls[0];
    expect(url).toBe('https://api.bayaan.test/v1/qf/reflect/posts');
    expect(headers(init)['Idempotency-Key']).toBe('key-1');
    expect(JSON.parse(String(init?.body))).toEqual({
      verseKey: '2:255',
      body: 'A reflection long enough',
    });
  });

  it('counts a saved reflection without an id as posted', async () => {
    const {api} = setup(jsonResponse({post: {id: null}}, 201));
    await expect(
      api.createReflection('2:255', 'A reflection long enough', 'key-1'),
    ).resolves.toEqual({id: null});
  });

  it('sends a comment with its Idempotency-Key', async () => {
    const {api, fetchImpl} = setup(jsonResponse({comment: null}, 201));
    await expect(api.addComment('10023', 'Salam', 'key-2')).resolves.toBe(null);
    const [url, init] = fetchImpl.mock.calls[0];
    expect(url).toBe('https://api.bayaan.test/v1/qf/reflect/comments');
    expect(headers(init)['Idempotency-Key']).toBe('key-2');
  });

  it('names a comment an earlier try had posted, of which only the id is known', async () => {
    const {api} = setup(jsonResponse({comment: {id: '9'}}, 201));
    await expect(api.addComment('10023', 'Salam', 'key-2')).resolves.toEqual({
      id: '9',
    });
  });

  it('maps a write still in progress to in_progress, and never a 409 to rejected', async () => {
    const progress = setup(
      jsonResponse({error: {code: 'QF_REFLECT_IN_PROGRESS'}}, 409),
    );
    expect(
      (await failure(progress.api.addComment('1', 'Salam', 'key-3'))).code,
    ).toBe('in_progress');
    const unknown = setup(
      jsonResponse({error: {code: 'QF_REFLECT_OUTCOME_UNKNOWN'}}, 409),
    );
    expect(
      (await failure(unknown.api.createReflection('1:1', 'A text', 'k'))).code,
    ).toBe('outcome_unknown');
    // An unknown 409 may hold a saved write too: it never unlocks the text.
    const other = setup(jsonResponse({error: {code: 'OTHER'}}, 409));
    expect((await failure(other.api.addComment('1', 'Salam', 'k'))).code).toBe(
      'outcome_unknown',
    );
  });

  it('maps a report QuranReflect refused to rejected', async () => {
    const {api} = setup(
      jsonResponse({error: {code: 'QF_REFLECT_REJECTED'}}, 422),
    );
    expect(
      (await failure(api.reportReflection('10023', 'offensive'))).code,
    ).toBe('rejected');
  });

  it('deletes a comment only when QuranReflect says it was removed', async () => {
    const removed = setup(jsonResponse({removed: true}));
    await expect(removed.api.deleteComment('c1')).resolves.toBeUndefined();
    const kept = setup(jsonResponse({removed: false}));
    expect((await failure(kept.api.deleteComment('c1'))).code).toBe(
      'unavailable',
    );
  });

  it("reads a page of the reader's own reflections, without malformed ones", async () => {
    const elsewhere = {
      ...mine,
      id: '41235',
      ranges: [],
      visibility: 'members',
      status: 'published',
      language: '',
      editable: false,
    };
    const {api, fetchImpl} = setup(
      jsonResponse({
        posts: [
          mine,
          elsewhere,
          {...mine, status: 'draft'},
          {...mine, editable: 'no'},
          {...mine, visibility: 'private'},
          {...mine, ranges: [{surah: 2}]},
          {id: '41236'},
        ],
        page: 2,
        pages: 3,
        total: 41,
      }),
    );
    await expect(api.getMyReflections(2)).resolves.toEqual({
      reflections: [mine, elsewhere],
      pages: 3,
    });
    expect(fetchImpl.mock.calls[0][0]).toBe(
      'https://api.bayaan.test/v1/qf/reflect/posts/mine?page=2&limit=10',
    );
  });

  it('edits a reflection by its text alone, with no key', async () => {
    const edited = {...mine, body: 'Edited text'};
    const {api, fetchImpl} = setup(jsonResponse({post: edited}));
    await expect(api.updateReflection('41234', 'Edited text')).resolves.toEqual(
      edited,
    );
    const [url, init] = fetchImpl.mock.calls[0];
    expect(url).toBe('https://api.bayaan.test/v1/qf/reflect/posts/41234');
    expect(init?.method).toBe('PATCH');
    expect(JSON.parse(String(init?.body))).toEqual({body: 'Edited text'});
    expect(headers(init)).not.toHaveProperty('Idempotency-Key');
  });

  it('edits a comment by its text, with no key', async () => {
    const edited = {
      id: '9001',
      postId: '10023',
      body: 'Edited',
      createdAt: '2026-12-01T00:00:00.000Z',
      likesCount: 0,
      isOwn: true,
      formatted: false,
      author: {name: 'A', handle: 'a', verified: false},
    };
    const {api, fetchImpl} = setup(jsonResponse({comment: edited}));
    await expect(api.updateComment('9001', 'Edited')).resolves.toEqual(edited);
    const [url, init] = fetchImpl.mock.calls[0];
    expect(url).toBe('https://api.bayaan.test/v1/qf/reflect/comments/9001');
    expect(init?.method).toBe('PATCH');
    expect(JSON.parse(String(init?.body))).toEqual({body: 'Edited'});
    expect(headers(init)).not.toHaveProperty('Idempotency-Key');
  });

  it('counts an edit saved but not readable as saved (null)', async () => {
    const post = setup(jsonResponse({post: null}));
    await expect(post.api.updateReflection('1', 'Edited')).resolves.toBeNull();
    const comment = setup(jsonResponse({comment: null}));
    await expect(comment.api.updateComment('1', 'Edited')).resolves.toBeNull();
  });

  it('tells an edit of a deleted reflection, or by someone else, apart', async () => {
    const gone = setup(
      jsonResponse({error: {code: 'QF_REFLECT_NOT_FOUND'}}, 404),
    );
    expect((await failure(gone.api.updateReflection('1', 'x'))).code).toBe(
      'not_found',
    );
    const notOwner = setup(
      jsonResponse({error: {code: 'QF_REFLECT_FORBIDDEN'}}, 403),
    );
    expect((await failure(notOwner.api.updateReflection('1', 'x'))).code).toBe(
      'forbidden',
    );
  });

  it('deletes a reflection only when QuranReflect says it was deleted', async () => {
    const deleted = setup(jsonResponse({deleted: true}));
    await expect(
      deleted.api.deleteReflection('41234'),
    ).resolves.toBeUndefined();
    const [url, init] = deleted.fetchImpl.mock.calls[0];
    expect(url).toBe('https://api.bayaan.test/v1/qf/reflect/posts/41234');
    expect(init?.method).toBe('DELETE');
    const kept = setup(jsonResponse({deleted: false}));
    expect((await failure(kept.api.deleteReflection('41234'))).code).toBe(
      'unavailable',
    );
  });

  it("reads the reader's own author key", async () => {
    const {api, fetchImpl} = setup(jsonResponse({key: 'own-key'}));
    await expect(api.getOwnAuthorKey()).resolves.toBe('own-key');
    expect(fetchImpl.mock.calls[0][0]).toBe(
      'https://api.bayaan.test/v1/qf/reflect/me',
    );
  });

  it('sends a report note only when there is one', async () => {
    const {api, fetchImpl} = setup(() =>
      Promise.resolve(jsonResponse({reported: true})),
    );
    await api.reportReflection('10023', 'offensive', '   ');
    await api.reportReflection('10023', 'other', ' Spam link here ');
    expect(JSON.parse(String(fetchImpl.mock.calls[0][1]?.body))).toEqual({
      reason: 'offensive',
    });
    expect(JSON.parse(String(fetchImpl.mock.calls[1][1]?.body))).toEqual({
      reason: 'other',
      comment: 'Spam link here',
    });
  });

  it('reports a comment on its own route', async () => {
    const {api, fetchImpl} = setup(() =>
      Promise.resolve(jsonResponse({reported: true})),
    );
    await api.reportComment('1767000000000123', 'inappropriate', '   ');
    await api.reportComment('9', 'other', ' Spam link here ');
    expect(fetchImpl.mock.calls[0][0]).toBe(
      'https://api.bayaan.test/v1/qf/reflect/comments/1767000000000123/report',
    );
    expect(fetchImpl.mock.calls[0][1]?.method).toBe('POST');
    expect(JSON.parse(String(fetchImpl.mock.calls[0][1]?.body))).toEqual({
      reason: 'inappropriate',
    });
    expect(JSON.parse(String(fetchImpl.mock.calls[1][1]?.body))).toEqual({
      reason: 'other',
      comment: 'Spam link here',
    });
  });

  it('maps a missing scope to scope_required, which asks to sign in', async () => {
    const {api, onSessionRefused} = setup(
      jsonResponse({error: {code: 'QF_REFLECT_SCOPE_REQUIRED'}}, 403),
    );
    const error = await failure(api.setLiked('10023', true));
    expect(error.code).toBe('scope_required');
    expect(error.needsSignIn).toBe(true);
    expect(onSessionRefused).not.toHaveBeenCalled();
  });

  it('maps any other 403 to forbidden, which signing in cannot fix', async () => {
    const {api} = setup(
      jsonResponse({error: {code: 'QF_REFLECT_FORBIDDEN'}}, 403),
    );
    const error = await failure(api.addComment('10023', 'Salam', 'key-4'));
    expect(error.code).toBe('forbidden');
    expect(error.needsSignIn).toBe(false);
  });

  it('forgets a session the backend calls invalid, on an action', async () => {
    const {api, onSessionRefused} = setup(
      jsonResponse({error: {code: 'QF_REFLECT_SESSION_INVALID'}}, 401),
    );
    const error = await failure(api.deleteComment('c1'));
    expect(error.code).toBe('signed_out');
    expect(onSessionRefused).toHaveBeenCalledWith(session);
  });

  it('never forgets the session from a passive liked lookup', async () => {
    const {api, onSessionRefused} = setup(
      jsonResponse({error: {code: 'QF_REFLECT_SESSION_INVALID'}}, 401),
    );
    expect((await failure(api.getLiked(['1']))).code).toBe('signed_out');
    expect(onSessionRefused).not.toHaveBeenCalled();
  });

  it('treats QuranReflect refusing the token as a failed action, not a sign-out', async () => {
    const {api, onSessionRefused} = setup(
      jsonResponse({error: {code: 'QF_REFLECT_UNAUTHORIZED'}}, 401),
    );
    const error = await failure(api.setLiked('1', true));
    expect(error.code).toBe('unavailable');
    expect(error.needsSignIn).toBe(false);
    expect(onSessionRefused).not.toHaveBeenCalled();
  });

  it('fails as timeout, apart from offline, when no answer comes in time', async () => {
    const {api} = setup(() => new Promise<Response>(() => undefined), 20);
    expect((await failure(api.setLiked('1', true))).code).toBe('timeout');
  });

  it.each([
    [429, 'rate_limited'],
    [400, 'rejected'],
    [503, 'unavailable'],
  ])('maps HTTP %i to %s', async (status, code) => {
    const {api} = setup(jsonResponse({}, status));
    expect((await failure(api.setLiked('1', true))).code).toBe(code);
  });

  it.each([
    ['3541', 3_541_000],
    [null, null],
    ['soon', null],
  ])(
    'reads how long a rate limit lasts (Retry-After: %s)',
    async (after, ms) => {
      const response = jsonResponse(
        {error: {code: 'QF_REFLECT_RATE_LIMITED'}},
        429,
      );
      if (after) response.headers.set('retry-after', after);
      const {api} = setup(response);
      const error = await failure(api.addComment('1', 'Salam', 'key'));
      expect(error).toMatchObject({code: 'rate_limited', retryAfterMs: ms});
    },
  );

  it('maps an item QuranReflect does not know to not_found', async () => {
    const {api} = setup(
      jsonResponse({error: {code: 'QF_REFLECT_NOT_FOUND'}}, 404),
    );
    expect((await failure(api.setLiked('1', true))).code).toBe('not_found');
    expect(useReflectCapabilityStore.getState().off).toBe(false);
  });

  it.each([
    ['interactions turned off', 503, {error: {code: 'QF_REFLECT_DISABLED'}}],
    ['a backend without the routes', 404, {error: {code: 'NOT_FOUND'}}],
  ])('hides the actions for the session after %s', async (_, status, body) => {
    useReflectCapabilityStore.setState({offered: true, off: false});
    const {api} = setup(jsonResponse(body, status));
    expect((await failure(api.getLiked(['1']))).code).toBe('disabled');
    expect(useReflectCapabilityStore.getState().off).toBe(true);
    useReflectCapabilityStore.setState({offered: null, off: false});
  });

  it("waits longer than the backend's worst case for a liked lookup", () => {
    // A refresh and one round of calls, twice (a 401 retries), plus margin.
    expect(likedLookupTimeoutMs(1)).toBe(39_000);
    // Ten posts, three at a time: four rounds.
    expect(likedLookupTimeoutMs(10)).toBe(87_000);
  });

  it('fails as signed_out without a session, sending nothing', async () => {
    const fetchImpl = jest.fn();
    const api = createReflectionInteractions({
      fetchImpl,
      resolveBase: () => 'https://api.bayaan.test',
      getSession: async () => null,
    });
    expect((await failure(api.setLiked('1', true))).code).toBe('signed_out');
    expect(fetchImpl).not.toHaveBeenCalled();
  });

  it('fails as network when the request does not complete', async () => {
    const {api} = setup(() => Promise.reject(new TypeError('offline')));
    expect((await failure(api.setLiked('1', true))).code).toBe('network');
  });

  it('fails as unavailable on a malformed answer', async () => {
    const {api} = setup(jsonResponse({liked: 'yes'}));
    expect((await failure(api.setLiked('1', true))).code).toBe('unavailable');
  });

  it("offers the actions only for Bayaan's QuranReflect provider", () => {
    mockProvider = {quranReflectActions: true};
    expect(reflectionInteractionsAvailable()).toBe(true);
    mockProvider = {};
    expect(reflectionInteractionsAvailable()).toBe(false);
    mockProvider = undefined;
    expect(reflectionInteractionsAvailable()).toBe(false);
  });
});

describe('writeMayHaveLanded', () => {
  it('counts every answer that may hide a saved write, a 409 included', () => {
    for (const code of [
      'timeout',
      'network',
      'in_progress',
      'outcome_unknown',
    ] as const) {
      expect(writeMayHaveLanded(new ReflectActionError(code, 409))).toBe(true);
    }
    expect(writeMayHaveLanded(new ReflectActionError('unavailable', 503))).toBe(
      true,
    );
    expect(writeMayHaveLanded(new ReflectActionError('unavailable', 401))).toBe(
      false,
    );
    expect(writeMayHaveLanded(new ReflectActionError('rejected', 400))).toBe(
      false,
    );
  });
});
