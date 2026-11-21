// @ai-generated
// The JSON update source and the Qariah source (app-update.json, dev override).
import {createJsonUpdateSource} from '../jsonUpdateSource';
import {
  APP_UPDATE_FILE,
  appUpdateUrl,
  devOverrideManifest,
} from '../qariahUpdateSource';

function fakeFetch(body: unknown, ok = true) {
  return jest.fn(async () => ({
    ok,
    json: async () => body,
  })) as unknown as typeof fetch & jest.Mock;
}

describe('createJsonUpdateSource', () => {
  it('reads the update field', async () => {
    const fetchFn = fakeFetch({
      update: {ios: {recommended: 3774}, android: {recommended: 4924}},
      other: 1,
    });
    const source = createJsonUpdateSource({
      url: 'https://cdn.example.com/catalog/app-update.json',
      fetchFn,
    });
    await expect(source()).resolves.toEqual({
      ios: {recommended: 3774},
      android: {recommended: 4924},
    });
    expect(fetchFn).toHaveBeenCalledWith(
      'https://cdn.example.com/catalog/app-update.json',
      expect.objectContaining({cache: 'no-store'}),
    );
  });

  it('gives null for no url, an HTTP error, no field or a throw', async () => {
    expect(await createJsonUpdateSource({url: undefined})()).toBeNull();
    expect(
      await createJsonUpdateSource({url: 'u', fetchFn: fakeFetch({}, false)})(),
    ).toBeNull();
    expect(
      await createJsonUpdateSource({
        url: 'u',
        fetchFn: fakeFetch({version: 3}),
      })(),
    ).toBeNull();
    const throwing = jest.fn(async () => {
      throw new Error('offline');
    }) as unknown as typeof fetch;
    expect(
      await createJsonUpdateSource({url: 'u', fetchFn: throwing})(),
    ).toBeNull();
  });

  it('reads a url function on each call', async () => {
    const url = jest.fn(() => 'u');
    const source = createJsonUpdateSource({url, fetchFn: fakeFetch({})});
    await source();
    await source();
    expect(url).toHaveBeenCalledTimes(2);
  });
});

describe('qariahUpdateSource helpers', () => {
  it('puts app-update.json beside catalog-version.json', () => {
    expect(
      appUpdateUrl('https://cdn.example.com/catalog/catalog-version.json'),
    ).toBe(`https://cdn.example.com/catalog/${APP_UPDATE_FILE}`);
    expect(appUpdateUrl(undefined)).toBeNull();
    expect(appUpdateUrl('not a url')).toBeNull();
  });

  it('applies the test override only in a development build', () => {
    expect(devOverrideManifest(true, '9999')).toEqual({
      ios: {recommended: 9999},
      android: {recommended: 9999},
    });
    expect(devOverrideManifest(false, '9999')).toBeNull();
    expect(devOverrideManifest(true, undefined)).toBeNull();
    expect(devOverrideManifest(true, 'abc')).toBeNull();
  });
});
