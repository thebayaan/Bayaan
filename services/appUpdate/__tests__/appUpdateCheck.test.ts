// @ai-generated
// The generic update check: the manifest parse, the build compare, the store
// links and the check itself.
import {
  checkAppUpdate,
  isUpdateAvailable,
  parseBuildNumber,
  parseUpdateManifest,
} from '../appUpdateCheck';
import {getStoreLinks} from '../storeLinks';

const IDS = {
  appStoreId: '1594917787',
  bundleId: {ios: 'com.example.app', android: 'com.example.app'},
};

describe('parseBuildNumber', () => {
  it.each([
    [4924, 4924],
    ['3774', 3774],
    [' 3774 ', 3774],
    [0, null],
    [-1, null],
    [1.5, null],
    ['3.2.5', null],
    ['', null],
    [null, null],
    [undefined, null],
  ])('%p → %p', (input, expected) => {
    expect(parseBuildNumber(input)).toBe(expected);
  });
});

describe('parseUpdateManifest', () => {
  it('keeps the valid platforms', () => {
    expect(
      parseUpdateManifest({
        ios: {recommended: 3774},
        android: {recommended: '4924'},
      }),
    ).toEqual({ios: {recommended: 3774}, android: {recommended: 4924}});
  });

  it('keeps an explicit null and drops a bad value', () => {
    expect(
      parseUpdateManifest({
        ios: {recommended: null},
        android: {recommended: 'x'},
      }),
    ).toEqual({ios: {recommended: null}});
  });

  it('ignores a `required` field (no blocking mode)', () => {
    expect(parseUpdateManifest({ios: {recommended: 10, required: 9}})).toEqual({
      ios: {recommended: 10},
    });
  });

  it.each([null, undefined, 'x', 3, []])('%p → null', raw => {
    expect(parseUpdateManifest(raw)).toBeNull();
  });
});

describe('isUpdateAvailable', () => {
  it('is true only when the recommended build is newer', () => {
    expect(isUpdateAvailable(4924, 3763)).toBe(true);
    expect(isUpdateAvailable(4924, 4924)).toBe(false);
    expect(isUpdateAvailable(3763, 4924)).toBe(false);
    expect(isUpdateAvailable(null, 3763)).toBe(false);
    expect(isUpdateAvailable(4924, null)).toBe(false);
  });
});

describe('getStoreLinks', () => {
  it('gives the App Store app, then the web page, on iOS', () => {
    expect(getStoreLinks('ios', IDS)).toEqual([
      'itms-apps://apps.apple.com/app/id1594917787',
      'https://apps.apple.com/app/id1594917787',
    ]);
  });

  it('gives the Play Store app, then the web page, on Android', () => {
    expect(getStoreLinks('android', IDS)).toEqual([
      'market://details?id=com.example.app',
      'https://play.google.com/store/apps/details?id=com.example.app',
    ]);
  });

  it('gives nothing on iOS without a numeric App Store id', () => {
    expect(getStoreLinks('ios', {...IDS, appStoreId: undefined})).toEqual([]);
    expect(getStoreLinks('ios', {...IDS, appStoreId: 'abc'})).toEqual([]);
  });

  it('reads the ids from config/branding by default', () => {
    const branding = jest.requireActual('@/config/branding');
    expect(getStoreLinks('android')[0]).toBe(
      `market://details?id=${branding.bundleId.android}`,
    );
    expect(getStoreLinks('ios')[0]).toBe(
      `itms-apps://apps.apple.com/app/id${branding.appStoreId}`,
    );
  });
});

describe('checkAppUpdate', () => {
  const opts = {
    platform: 'android' as const,
    currentBuild: 3763,
    storeIds: IDS,
  };

  it('reports an update when the recommended build is newer', async () => {
    const result = await checkAppUpdate(
      async () => ({android: {recommended: 4924}, ios: {recommended: 1}}),
      opts,
    );
    expect(result).toEqual({
      updateAvailable: true,
      storeUrl: 'market://details?id=com.example.app',
      recommended: 4924,
    });
  });

  it('reads only the running platform', async () => {
    const result = await checkAppUpdate(
      async () => ({ios: {recommended: 9999}}),
      opts,
    );
    expect(result.updateAvailable).toBe(false);
    expect(result.recommended).toBeNull();
  });

  it('fails open on a throw, null or no source', async () => {
    for (const source of [
      async () => {
        throw new Error('offline');
      },
      async () => null,
      undefined,
    ]) {
      const result = await checkAppUpdate(source, opts);
      expect(result.updateAvailable).toBe(false);
    }
  });

  it('shows no update when no store page exists', async () => {
    const result = await checkAppUpdate(
      async () => ({ios: {recommended: 9999}}),
      {platform: 'ios', currentBuild: 1, storeIds: {...IDS, appStoreId: ''}},
    );
    expect(result).toEqual({
      updateAvailable: false,
      storeUrl: null,
      recommended: 9999,
    });
  });
});
