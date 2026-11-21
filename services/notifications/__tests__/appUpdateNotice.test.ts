// @ai-generated
// Qariah (Sprint 55): the "Update available" notice, once for each
// recommended build.
import {
  APP_UPDATE_NOTIFIED_BUILD_KEY,
  appUpdateCandidate,
  appUpdateNoticeCandidate,
  backgroundAppUpdateCandidate,
  readNotifiedBuild,
  recommendedBuildOf,
  recordPostedAppUpdate,
} from '../appUpdateNotice';
import {resolveTapAction} from '../tapRouter';
import type {KeyValueStorage} from '../types';

jest.mock('expo-application', () => ({nativeBuildVersion: '3763'}));

function memoryStorage(initial: Record<string, string> = {}) {
  const values = new Map(Object.entries(initial));
  const storage: KeyValueStorage & {values: Map<string, string>} = {
    values,
    getString: key => values.get(key),
    set: (key, value) => {
      values.set(key, value);
    },
    remove: key => {
      values.delete(key);
    },
    isAvailable: () => true,
  };
  return storage;
}

const AVAILABLE = {updateAvailable: true, recommended: 4924};

describe('appUpdateCandidate', () => {
  it('is a whats_new notice that opens the store', () => {
    expect(appUpdateCandidate(4924)).toEqual({
      type: 'whats_new',
      title: {key: 'qariah:notifications.appUpdate.title'},
      body: {key: 'qariah:notifications.appUpdate.body'},
      target: {kind: 'app_update'},
      dedupeKey: 'app_update:4924',
      coveredKeys: [],
    });
  });

  it('resolves to the store action on a tap', () => {
    const lookup = {byId: () => undefined, bySlug: () => undefined};
    expect(resolveTapAction({kind: 'app_update'}, lookup)).toEqual({
      kind: 'store',
    });
  });
});

describe('appUpdateNoticeCandidate', () => {
  it('gives a candidate for a new recommended build', () => {
    expect(
      appUpdateNoticeCandidate(AVAILABLE, memoryStorage())?.dedupeKey,
    ).toBe('app_update:4924');
  });

  it('gives none when this build (or a newer one) already had a notice', () => {
    for (const notified of ['4924', '5000']) {
      const storage = memoryStorage({
        [APP_UPDATE_NOTIFIED_BUILD_KEY]: notified,
      });
      expect(appUpdateNoticeCandidate(AVAILABLE, storage)).toBeNull();
    }
  });

  it('gives a candidate when a newer build follows an older notice', () => {
    const storage = memoryStorage({[APP_UPDATE_NOTIFIED_BUILD_KEY]: '4500'});
    expect(appUpdateNoticeCandidate(AVAILABLE, storage)).not.toBeNull();
  });

  it('gives none with no update, or when the record cannot be read', () => {
    expect(
      appUpdateNoticeCandidate(
        {updateAvailable: false, recommended: 4924},
        memoryStorage(),
      ),
    ).toBeNull();
    const unavailable: KeyValueStorage = {
      getString: () => undefined,
      set: () => undefined,
      remove: () => undefined,
      isAvailable: () => false,
    };
    expect(readNotifiedBuild(unavailable)).toBeUndefined();
    expect(appUpdateNoticeCandidate(AVAILABLE, unavailable)).toBeNull();
  });
});

describe('recordPostedAppUpdate', () => {
  it('records the build only when this notice posted', () => {
    const storage = memoryStorage();
    const candidate = appUpdateCandidate(4924);
    expect(recordPostedAppUpdate(candidate, null, storage)).toBe(false);
    expect(
      recordPostedAppUpdate(candidate, appUpdateCandidate(1), storage),
    ).toBe(false);
    expect(storage.values.size).toBe(0);
    expect(recordPostedAppUpdate(candidate, candidate, storage)).toBe(true);
    expect(storage.values.get(APP_UPDATE_NOTIFIED_BUILD_KEY)).toBe('4924');
  });
});

describe('recommendedBuildOf', () => {
  it('reads a positive integer of the platform only', () => {
    expect(recommendedBuildOf({android: {recommended: 4924}}, 'android')).toBe(
      4924,
    );
    expect(
      recommendedBuildOf({android: {recommended: 4924}}, 'ios'),
    ).toBeNull();
    expect(recommendedBuildOf({ios: {recommended: '3774'}}, 'ios')).toBeNull();
    expect(recommendedBuildOf(null, 'ios')).toBeNull();
  });
});

describe('backgroundAppUpdateCandidate', () => {
  it('asks the source and compares with the running build', async () => {
    const candidate = await backgroundAppUpdateCandidate({
      source: async () => ({android: {recommended: 4924}}),
      storage: memoryStorage(),
      platform: 'android',
    });
    expect(candidate?.dedupeKey).toBe('app_update:4924');
  });

  it('gives none for an older or equal recommendation, or no source', async () => {
    expect(
      await backgroundAppUpdateCandidate({
        source: async () => ({android: {recommended: 3763}}),
        storage: memoryStorage(),
        platform: 'android',
      }),
    ).toBeNull();
    expect(
      await backgroundAppUpdateCandidate({
        source: undefined,
        storage: memoryStorage(),
        platform: 'android',
      }),
    ).toBeNull();
    expect(
      await backgroundAppUpdateCandidate({
        source: async () => {
          throw new Error('offline');
        },
        storage: memoryStorage(),
        platform: 'android',
      }),
    ).toBeNull();
  });
});
