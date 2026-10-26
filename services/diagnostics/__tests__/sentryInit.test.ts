// @ai TECH_DEBT #287: one Sentry.init per process, with upstream's options and
// Qariah's options spread last. entry.ts (both roots) and app/_layout.tsx call it.

const mockInit = jest.fn();
jest.mock('@sentry/react-native', () => ({
  init: (options: unknown) => mockInit(options),
}));

const mockScope = jest.fn();
jest.mock('@/services/diagnostics/qariahSentryOptions', () => ({
  qariahSentryOptions: () => ({
    release: 'com.qariah.app@3.2.2+3600',
    tracesSampleRate: 0.2,
    maxBreadcrumbs: 150,
  }),
  initQariahSentryScope: () => mockScope(),
}));

jest.mock('expo-constants', () => ({
  __esModule: true,
  default: {
    expoConfig: {
      ios: {bundleIdentifier: 'com.example.app'},
      extra: {version: {semanticVersion: '3.2.2', buildNumber: 3600}},
    },
  },
}));

type InitSentry = () => void;

/** A fresh copy of the module, so each test starts uninitialized. */
function loadInitSentry(): InitSentry {
  let initSentry: InitSentry | undefined;
  jest.isolateModules(() => {
    initSentry = (require('../sentryInit') as {initSentry: InitSentry})
      .initSentry;
  });
  if (!initSentry) throw new Error('sentryInit did not load');
  return initSentry;
}

describe('initSentry (TECH_DEBT #287)', () => {
  const env = process.env;

  beforeEach(() => {
    jest.clearAllMocks();
    process.env = {...env, EXPO_PUBLIC_SENTRY_DSN: 'https://dsn.example/1'};
    delete process.env.EXPO_PUBLIC_ANALYTICS_ENABLED;
  });
  afterAll(() => {
    process.env = env;
  });

  it('initializes Sentry once per process, then sets up the Qariah scope', () => {
    const initSentry = loadInitSentry();

    initSentry();
    initSentry();

    expect(mockInit).toHaveBeenCalledTimes(1);
    expect(mockScope).toHaveBeenCalledTimes(1);
    expect(mockInit.mock.invocationCallOrder[0]).toBeLessThan(
      mockScope.mock.invocationCallOrder[0],
    );
  });

  it('passes upstream options, with the Qariah options last', () => {
    loadInitSentry()();

    expect(mockInit).toHaveBeenCalledWith({
      dsn: 'https://dsn.example/1',
      tracesSampleRate: 0.2,
      enableAutoSessionTracking: true,
      // The Qariah release wins over upstream's `com.example.app@3.2.2+3600`.
      release: 'com.qariah.app@3.2.2+3600',
      dist: '3600',
      maxBreadcrumbs: 150,
    });
  });

  it('does nothing when analytics is off', () => {
    process.env.EXPO_PUBLIC_ANALYTICS_ENABLED = 'false';
    const initSentry = loadInitSentry();

    initSentry();

    expect(mockInit).not.toHaveBeenCalled();
    expect(mockScope).not.toHaveBeenCalled();
  });
});
