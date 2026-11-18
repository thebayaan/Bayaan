function availableOn(os: 'ios' | 'android', flag = true): boolean {
  let available = false;
  jest.isolateModules(() => {
    jest.doMock('react-native', () => ({Platform: {OS: os}}));
    // @ai Qariah: the recitation feature flag gates it too.
    jest.doMock('@/config/featureFlags', () => ({
      isFeatureEnabled: () => flag,
    }));
    available = (
      require('../recitationAvailability') as {RECITATION_AVAILABLE: boolean}
    ).RECITATION_AVAILABLE;
  });
  jest.dontMock('react-native');
  jest.dontMock('@/config/featureFlags');
  return available;
}

describe('RECITATION_AVAILABLE', () => {
  it('is on for iOS', () => {
    expect(availableOn('ios')).toBe(true);
  });

  it('is off for Android until a device pass', () => {
    expect(availableOn('android')).toBe(false);
  });

  it('is off when the recitation flag is off (Qariah)', () => {
    expect(availableOn('ios', false)).toBe(false);
  });
});
