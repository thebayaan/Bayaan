// @ai-generated
// Qariah (Sprint 55): branding.openUpdate — the Play flexible in-app update.
import {qariahOpenUpdate} from '../qariahOpenUpdate';

function module(info: {updateAvailable: boolean; flexibleAllowed?: boolean}) {
  return {
    checkForUpdate: jest.fn(async () => info),
    startUpdate: jest.fn(async () => true),
  };
}

describe('qariahOpenUpdate', () => {
  it('starts a flexible update when Play has one', async () => {
    const m = module({updateAvailable: true, flexibleAllowed: true});
    await expect(
      qariahOpenUpdate({os: 'android', load: () => m}),
    ).resolves.toBe(true);
    expect(m.startUpdate).toHaveBeenCalledWith(false);
  });

  it('hands over to the store link when Play has no update', async () => {
    const m = module({updateAvailable: false});
    await expect(
      qariahOpenUpdate({os: 'android', load: () => m}),
    ).resolves.toBe(false);
    expect(m.startUpdate).not.toHaveBeenCalled();
  });

  it('hands over when flexible updates are not allowed', async () => {
    const m = module({updateAvailable: true, flexibleAllowed: false});
    await expect(
      qariahOpenUpdate({os: 'android', load: () => m}),
    ).resolves.toBe(false);
  });

  it('hands over with no module, on a throw, and on iOS', async () => {
    await expect(
      qariahOpenUpdate({os: 'android', load: () => null}),
    ).resolves.toBe(false);
    await expect(
      qariahOpenUpdate({
        os: 'android',
        load: () => ({
          checkForUpdate: async () => {
            throw new Error('no Play services');
          },
          startUpdate: async () => true,
        }),
      }),
    ).resolves.toBe(false);
    const m = module({updateAvailable: true, flexibleAllowed: true});
    await expect(qariahOpenUpdate({os: 'ios', load: () => m})).resolves.toBe(
      false,
    );
    expect(m.checkForUpdate).not.toHaveBeenCalled();
  });
});
