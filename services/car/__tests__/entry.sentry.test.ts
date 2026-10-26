// @ai TECH_DEBT #287: Android Auto can start the headless car root with the
// phone app closed, and that process never loads app/_layout.tsx. entry.ts must
// initialize Sentry before it registers the car root.
import {AppRegistry} from 'react-native';

const mockEvents: string[] = [];

jest.mock('expo-router/entry', () => ({}));
jest.mock('@/services/car/CarRoot', () => ({
  CAR_ROOT_COMPONENT: 'BayaanCarRoot',
  CAR_KEEP_ALIVE_TASK: 'BayaanCarKeepAlive',
  CarRoot: () => null,
  carKeepAliveTask: () => new Promise<void>(() => undefined),
}));
jest.mock('@/services/notifications/backgroundTask', () => ({
  defineQariahCatalogTask: jest.fn(),
}));
jest.mock('@/services/diagnostics/sentryInit', () => ({
  initSentry: () => mockEvents.push('initSentry'),
}));

describe('entry.ts (TECH_DEBT #287)', () => {
  it('initializes Sentry before it registers the headless car root', () => {
    jest
      .spyOn(AppRegistry, 'registerComponent')
      .mockImplementation((name: string) => {
        mockEvents.push(`register:${name}`);
        return name;
      });
    jest.spyOn(AppRegistry, 'registerHeadlessTask').mockImplementation(() => {
      mockEvents.push('headlessTask');
    });

    require('../../../entry');

    expect(mockEvents).toEqual([
      'initSentry',
      'register:BayaanCarRoot',
      'headlessTask',
    ]);
  });
});
