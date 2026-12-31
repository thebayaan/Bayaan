import {boundedJsonRequest} from '../boundedHttp';

describe('boundedJsonRequest', () => {
  it('fails closed when a successful response has no readable body stream', async () => {
    const text = jest.fn(() => Promise.resolve('{"ok":true}'));
    const fetchImpl = jest.fn().mockResolvedValue({
      ok: true,
      status: 200,
      headers: new Headers(),
      body: null,
      text,
    } as unknown as Response);

    await expect(
      boundedJsonRequest(
        fetchImpl,
        'https://api.example.test/data',
        {},
        {timeoutMs: 100, maxResponseBytes: 1024},
      ),
    ).rejects.toMatchObject({code: 'response_too_large'});
    expect(text).not.toHaveBeenCalled();
  });

  // @ai-start
  it('reads the error body of every listed status, and only those', async () => {
    const respond = (status: number) =>
      new Response(JSON.stringify({error: {code: `E${status}`}}), {status});
    const fetchImpl = jest
      .fn()
      .mockImplementation((url: string) =>
        Promise.resolve(respond(Number(url.split('/').pop()))),
      );
    const read = (status: number) =>
      boundedJsonRequest(
        fetchImpl,
        `https://api.example.test/${status}`,
        {},
        {
          timeoutMs: 100,
          maxResponseBytes: 1024,
          readErrorBodyStatus: [401, 409],
        },
      ).then(result => result.body);
    await expect(read(401)).resolves.toEqual({error: {code: 'E401'}});
    await expect(read(409)).resolves.toEqual({error: {code: 'E409'}});
    await expect(read(500)).resolves.toBeNull();
  });
  // @ai-end
});
