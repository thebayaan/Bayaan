// @ai-generated
/**
 * The client for QuranReflect actions through the Bayaan backend: what it
 * sends, how backend failures map to the codes the UI acts on (a missing
 * scope versus any other 403), and that a refused session is forgotten.
 */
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

import {
  createReflectionInteractions,
  ReflectActionError,
} from '../reflectionInteractions';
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

function setup(response: Response | (() => Promise<Response>)) {
  const fetchImpl = jest.fn((_url: string, _init?: RequestInit) =>
    typeof response === 'function' ? response() : Promise.resolve(response),
  );
  const onSessionRefused = jest.fn();
  const api = createReflectionInteractions({
    fetchImpl,
    resolveBase: () => 'https://api.bayaan.test',
    getSession: async () => session,
    onSessionRefused,
  });
  return {api, fetchImpl, onSessionRefused};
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

  it('asks for liked state in one request and keeps only booleans', async () => {
    const {api, fetchImpl} = setup(
      jsonResponse({liked: {'1': true, '2': false, '3': 'yes'}}),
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
      author: {id: 'u1', name: 'A', handle: 'a', verified: false},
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

  it('writes a reflection on a verse and returns its id', async () => {
    const {api, fetchImpl} = setup(jsonResponse({post: {id: '555'}}, 201));
    await expect(
      api.createReflection('2:255', 'A reflection long enough'),
    ).resolves.toEqual({id: '555'});
    expect(JSON.parse(String(fetchImpl.mock.calls[0][1]?.body))).toEqual({
      verseKey: '2:255',
      body: 'A reflection long enough',
    });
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
    const error = await failure(api.addComment('10023', 'Salam'));
    expect(error.code).toBe('forbidden');
    expect(error.needsSignIn).toBe(false);
  });

  it('forgets a session the backend refuses', async () => {
    const {api, onSessionRefused} = setup(jsonResponse({}, 401));
    const error = await failure(api.deleteComment('c1'));
    expect(error.code).toBe('signed_out');
    expect(onSessionRefused).toHaveBeenCalledWith(session);
  });

  it.each([
    [404, 'not_found'],
    [429, 'rate_limited'],
    [400, 'rejected'],
    [503, 'unavailable'],
  ])('maps HTTP %i to %s', async (status, code) => {
    const {api} = setup(jsonResponse({}, status));
    expect((await failure(api.setLiked('1', true))).code).toBe(code);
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
});
