// @ai
/**
 * TECH_DEBT #247 — the native main-thread watchdog stops while the app is in
 * the background and starts again when the app comes back. It never starts
 * from the AppState listener when startMainThreadWatchdog() did not run (the
 * cohort gate or the kill switch said no).
 */

let mockFlagOn = true;
jest.mock('@/config/qariahFeatureFlags', () => ({
  isQariahFeatureEnabled: () => mockFlagOn,
}));

jest.mock('@sentry/react-native', () => ({
  setTag: jest.fn(),
  setContext: jest.fn(),
  addBreadcrumb: jest.fn(),
  captureMessage: jest.fn(),
  flush: () => Promise.resolve(true),
}));

const mockSetEnabled = jest.fn();
jest.mock('../../../modules/qariah-anr-watchdog', () => ({
  setMainThreadWatchdogEnabled: (...a: unknown[]) => mockSetEnabled(...a),
  addMainThreadStallListener: () => ({remove: jest.fn()}),
}));

jest.mock('../mainThreadStallCount', () => ({
  persistMainThreadStallCount: jest.fn(),
  startMainThreadStallRecord: jest.fn(),
}));

jest.mock('expo-device', () => ({}));
jest.mock('expo-file-system', () => ({}));

type DiagnosticsModule = typeof import('../diagnostics');
type ChangeListener = (state: string) => void;

/** A fresh diagnostics module (`enableDiagnostics` is first-call-wins). It
 *  returns the module and the AppState listeners that it adds. */
function load(): {mod: DiagnosticsModule; listeners: ChangeListener[]} {
  const listeners: ChangeListener[] = [];
  // The module can read react-native from the isolated registry or from the
  // main one (Babel interop reads it at call time), so set up both.
  const prepare = (rn: typeof import('react-native')): void => {
    Object.defineProperty(rn.AppState, 'currentState', {
      value: 'active',
      configurable: true,
      writable: true,
    });
    Object.defineProperty(rn.Platform, 'OS', {
      value: 'android',
      configurable: true,
      writable: true,
    });
    jest
      .spyOn(rn.AppState, 'addEventListener')
      .mockImplementation((_type: unknown, fn: unknown) => {
        listeners.push(fn as ChangeListener);
        return {remove: jest.fn()} as never;
      });
  };
  prepare(require('react-native'));
  let mod: DiagnosticsModule | undefined;
  jest.isolateModules(() => {
    prepare(require('react-native'));
    mod = require('../diagnostics') as DiagnosticsModule;
  });
  if (!mod) throw new Error('diagnostics module failed to load');
  return {mod, listeners};
}

function emit(listeners: ChangeListener[], state: string): void {
  for (const fn of listeners) fn(state);
}

beforeEach(() => {
  jest.restoreAllMocks();
  jest.clearAllMocks();
  mockFlagOn = true;
});

describe('main-thread watchdog in the background (TECH_DEBT #247)', () => {
  it('stops on background and starts again on active', () => {
    const {mod, listeners} = load();
    mod.enableDiagnostics({sampleRate: 0});
    expect(mockSetEnabled.mock.calls).toEqual([[true, 1000, 4000]]);

    emit(listeners, 'background');
    expect(mockSetEnabled).toHaveBeenLastCalledWith(false, 1000, 4000);

    emit(listeners, 'active');
    expect(mockSetEnabled).toHaveBeenLastCalledWith(true, 1000, 4000);
    expect(mockSetEnabled).toHaveBeenCalledTimes(3);
  });

  it('does not stop the watchdog on inactive (a dialog or the app switcher)', () => {
    const {mod, listeners} = load();
    mod.enableDiagnostics({sampleRate: 0});
    mockSetEnabled.mockClear();

    emit(listeners, 'inactive');
    expect(mockSetEnabled).not.toHaveBeenCalled();
  });

  it('never starts the watchdog on active when the watchdog is off', () => {
    mockFlagOn = false;
    const {mod, listeners} = load();
    mod.enableDiagnostics({sampleRate: 0});
    expect(listeners.length).toBeGreaterThan(0);

    emit(listeners, 'background');
    emit(listeners, 'active');
    expect(mockSetEnabled).not.toHaveBeenCalled();
  });

  it('never starts the watchdog when the remote kill switch is off', () => {
    const {mod, listeners} = load();
    mod.enableDiagnostics({sampleRate: 0, mainThreadWatchdog: false});

    emit(listeners, 'active');
    expect(mockSetEnabled).not.toHaveBeenCalled();
  });
});
