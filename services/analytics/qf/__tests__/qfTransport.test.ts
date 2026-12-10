// @ai-generated
import {createQfTransport, eventsUrl} from '../qfTransport';

function response(
  status: number,
  body: unknown = null,
  headers: Record<string, string> = {},
): Response {
  const text = body === null ? '' : JSON.stringify(body);
  const bytes = new TextEncoder().encode(text);
  return {
    ok: status >= 200 && status < 300,
    status,
    headers: new Headers({
      'content-length': String(bytes.length),
      ...headers,
    }),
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

const body = {sent_at: 1793610342381, events: []};

function setup(reply: () => Promise<Response>, device?: string) {
  const fetchImpl = jest.fn((_url: string, _init?: RequestInit) => reply());
  const transport = createQfTransport({
    apiUrl: 'https://api.example.test/',
    fetchImpl,
    getDevice: () => device,
  });
  return {transport, fetchImpl};
}

describe('QF events transport', () => {
  it('posts to /v1/qf/events with one bearer credential and the device', async () => {
    const {transport, fetchImpl} = setup(
      async () => response(202, {accepted: 0, rejected: [], batch_id: 'b'}),
      'ios/tablet',
    );
    await transport.send(body, 'byn_key');
    expect(fetchImpl.mock.calls[0][0]).toBe(
      'https://api.example.test/v1/qf/events',
    );
    const init = fetchImpl.mock.calls[0][1]!;
    expect(init.method).toBe('POST');
    expect(JSON.parse(String(init.body))).toEqual(body);
    expect(init.headers).toEqual({
      Accept: 'application/json',
      'Content-Type': 'application/json',
      Authorization: 'Bearer byn_key',
      'X-Bayaan-Device': 'ios/tablet',
    });
  });

  it('leaves the device header out when there is none', async () => {
    const {transport, fetchImpl} = setup(async () =>
      response(202, {accepted: 0, rejected: [], batch_id: 'b'}),
    );
    await transport.send(body, 'session');
    expect(fetchImpl.mock.calls[0][1]!.headers).not.toHaveProperty(
      'X-Bayaan-Device',
    );
  });

  it('reads the 202 receipt', async () => {
    const rejected = [{index: 1, field: 'name', code: 'unknown_event'}];
    const {transport} = setup(async () =>
      response(202, {accepted: 1, rejected, batch_id: 'b'}),
    );
    await expect(transport.send(body, 'byn_key')).resolves.toEqual({
      kind: 'accepted',
      rejected,
    });
  });

  it('maps 404 to disabled', async () => {
    const {transport} = setup(async () => response(404));
    await expect(transport.send(body, 'byn_key')).resolves.toEqual({
      kind: 'disabled',
    });
  });

  it('maps 429 to retry with Retry-After', async () => {
    const {transport} = setup(async () =>
      response(429, null, {'retry-after': '30'}),
    );
    await expect(transport.send(body, 'byn_key')).resolves.toEqual({
      kind: 'retry',
      retryAfterMs: 30_000,
    });
  });

  it('maps 5xx, 408 and network failures to retry', async () => {
    for (const status of [500, 503, 408]) {
      const {transport} = setup(async () => response(status));
      await expect(transport.send(body, 'byn_key')).resolves.toMatchObject({
        kind: 'retry',
      });
    }
    const {transport} = setup(() => Promise.reject(new TypeError('offline')));
    await expect(transport.send(body, 'byn_key')).resolves.toEqual({
      kind: 'retry',
    });
  });

  it('maps 401/403 to unauthorized and other 4xx to invalid', async () => {
    for (const status of [401, 403]) {
      const {transport} = setup(async () => response(status));
      await expect(transport.send(body, 'x')).resolves.toEqual({
        kind: 'unauthorized',
      });
    }
    const {transport} = setup(async () => response(422));
    await expect(transport.send(body, 'byn_key')).resolves.toEqual({
      kind: 'invalid',
      status: 422,
    });
  });

  it('names the bad envelope field of a 400', async () => {
    const {transport} = setup(async () =>
      response(400, {
        error: {code: 'QF_EVENTS_INVALID', message: 'x', field: 'sent_at'},
      }),
    );
    await expect(transport.send(body, 'byn_key')).resolves.toEqual({
      kind: 'invalid',
      status: 400,
      field: 'sent_at',
    });
  });

  it('maps 413 to too_large and 503 to retry with Retry-After', async () => {
    const tooLarge = setup(async () => response(413));
    await expect(tooLarge.transport.send(body, 'byn_key')).resolves.toEqual({
      kind: 'too_large',
    });
    const unavailable = setup(async () =>
      response(503, null, {'retry-after': '30'}),
    );
    await expect(unavailable.transport.send(body, 'byn_key')).resolves.toEqual({
      kind: 'retry',
      retryAfterMs: 30_000,
    });
  });

  it('joins the path onto an origin', () => {
    expect(eventsUrl('https://api.thebayaan.com')).toBe(
      'https://api.thebayaan.com/v1/qf/events',
    );
  });
});
