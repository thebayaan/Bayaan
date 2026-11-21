// @ai-generated
// Opens the update: the Android in-app sheet first, then the store links.
import {openStoreUpdate} from '../openStoreUpdate';

const IDS = {
  appStoreId: '123',
  bundleId: {ios: 'com.example.app', android: 'com.example.app'},
};

function inApp(
  info: {updateAvailable: boolean; flexibleAllowed?: boolean},
  started = true,
) {
  const module = {
    checkForUpdate: jest.fn(async () => info),
    startUpdate: jest.fn(async () => started),
  };
  return module;
}

describe('openStoreUpdate', () => {
  it('starts a flexible in-app update on Android when Play has one', async () => {
    const module = inApp({updateAvailable: true, flexibleAllowed: true});
    const openURL = jest.fn(async () => undefined);
    await expect(
      openStoreUpdate({
        platform: 'android',
        storeIds: IDS,
        openURL,
        inAppUpdates: () => module,
      }),
    ).resolves.toBe('in_app');
    expect(module.startUpdate).toHaveBeenCalledWith(false);
    expect(openURL).not.toHaveBeenCalled();
  });

  it('opens the Play Store when Play has no update for this person', async () => {
    const module = inApp({updateAvailable: false});
    const openURL = jest.fn(async () => undefined);
    await expect(
      openStoreUpdate({
        platform: 'android',
        storeIds: IDS,
        openURL,
        inAppUpdates: () => module,
      }),
    ).resolves.toBe('store');
    expect(module.startUpdate).not.toHaveBeenCalled();
    expect(openURL).toHaveBeenCalledWith('market://details?id=com.example.app');
  });

  it('falls back to the web page when no store app opens', async () => {
    const openURL = jest
      .fn()
      .mockRejectedValueOnce(new Error('no handler'))
      .mockResolvedValueOnce(undefined);
    await expect(
      openStoreUpdate({
        platform: 'android',
        storeIds: IDS,
        openURL,
        inAppUpdates: () => null,
      }),
    ).resolves.toBe('store');
    expect(openURL).toHaveBeenLastCalledWith(
      'https://play.google.com/store/apps/details?id=com.example.app',
    );
  });

  it('opens the store when the in-app module throws', async () => {
    const openURL = jest.fn(async () => undefined);
    await expect(
      openStoreUpdate({
        platform: 'android',
        storeIds: IDS,
        openURL,
        inAppUpdates: () => ({
          checkForUpdate: async () => {
            throw new Error('no Play services');
          },
          startUpdate: async () => true,
        }),
      }),
    ).resolves.toBe('store');
  });

  it('opens the App Store on iOS and never asks the in-app module', async () => {
    const module = inApp({updateAvailable: true, flexibleAllowed: true});
    const openURL = jest.fn(async () => undefined);
    await expect(
      openStoreUpdate({
        platform: 'ios',
        storeIds: IDS,
        openURL,
        inAppUpdates: () => module,
      }),
    ).resolves.toBe('store');
    expect(module.checkForUpdate).not.toHaveBeenCalled();
    expect(openURL).toHaveBeenCalledWith(
      'itms-apps://apps.apple.com/app/id123',
    );
  });

  it('reports failed when nothing opens', async () => {
    await expect(
      openStoreUpdate({
        platform: 'ios',
        storeIds: IDS,
        openURL: async () => {
          throw new Error('no');
        },
      }),
    ).resolves.toBe('failed');
  });
});
