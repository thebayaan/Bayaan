// @ai-generated
/**
 * Signing in from a QuranReflect action: it owns an auth attempt (so the
 * Android callback route shares it), marks itself as in-app (so the route
 * goes back to it), refuses to switch accounts while renewing a session,
 * waits while the session is restored, and names timeouts and writes still
 * in progress.
 */
const mockSignIn = jest.fn();
const mockResetLikes = jest.fn();
const mockToast = jest.fn();

jest.mock('@/i18n', () => ({
  __esModule: true,
  default: {
    t: (key: string, values?: {count: number}) =>
      values ? `${key} ${values.count}` : key,
  },
}));
jest.mock('@/config/branding', () => ({
  __esModule: true,
  default: {appName: 'Bayaan'},
}));
jest.mock('@/config/bayaanAuth', () => ({
  bayaanAuthConfig: {apiUrl: 'https://api.bayaan.test', qfSyncEnabled: true},
}));
jest.mock('@/services/auth/bayaanAuthService', () => {
  class BayaanAuthError extends Error {
    code: string;

    constructor(mockCode: string) {
      super(mockCode);
      this.code = mockCode;
    }
  }
  return {
    BayaanAuthError,
    bayaanAuthService: {signIn: (...args: unknown[]) => mockSignIn(...args)},
  };
});
jest.mock('@/utils/toastUtils', () => ({
  showToast: (...args: unknown[]) => mockToast(...args),
}));
jest.mock('../reflectionLikes', () => ({
  resetReflectionLikes: () => mockResetLikes(),
}));

import {Alert} from 'react-native';
import {inAppSignInPending} from '@/services/auth/authReturnTarget';
import {BayaanAuthError} from '@/services/auth/bayaanAuthService';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {ReflectActionError} from '../reflectionInteractions';
import {
  promptReflectSignIn,
  showReflectActionFailure,
  signInWithQuranId,
} from '../reflectSignIn';

const reader = {accountId: 'account-1', name: 'Reader'};
const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => undefined);

beforeEach(() => {
  jest.clearAllMocks();
  useBayaanAuthStore.getState().resetForTesting();
});

function signedIn() {
  useBayaanAuthStore.getState().setAuthenticated(reader);
}

describe('signInWithQuranId, signed in (renewing the session)', () => {
  it('owns an attempt the callback route can share, without leaving the signed-in state', async () => {
    signedIn();
    const before = useBayaanAuthStore.getState().authAttempt;
    let during: {status: string; attempt: number; inApp: boolean} | null = null;
    mockSignIn.mockImplementation(async () => {
      const state = useBayaanAuthStore.getState();
      during = {
        status: state.status,
        attempt: state.authAttempt,
        inApp: inAppSignInPending(),
      };
      return {token: 'new-token', profile: reader};
    });
    await expect(signInWithQuranId()).resolves.toBe(true);
    expect(mockSignIn).toHaveBeenCalledWith({keepAccountId: 'account-1'});
    expect(during).toEqual({
      status: 'authenticated',
      attempt: before + 1,
      inApp: true,
    });
    // Owned: the success did not move the attempt the route holds.
    expect(useBayaanAuthStore.getState().authAttempt).toBe(before + 1);
    expect(inAppSignInPending()).toBe(false);
    expect(mockResetLikes).toHaveBeenCalledTimes(1);
  });

  it('refuses another account and keeps the current session', async () => {
    signedIn();
    mockSignIn.mockRejectedValue(
      new BayaanAuthError('account_mismatch', 'Another account'),
    );
    await expect(signInWithQuranId()).resolves.toBe(false);
    expect(alert).toHaveBeenCalledWith(
      'sheets:reflectionActions.accountMismatchTitle',
      'sheets:reflectionActions.accountMismatchMessage',
    );
    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      profile: reader,
    });
    expect(mockToast).not.toHaveBeenCalled();
    expect(inAppSignInPending()).toBe(false);
  });
});

describe('signInWithQuranId, signed out', () => {
  it('owns the attempt it signs in with', async () => {
    useBayaanAuthStore.getState().setSignedOut();
    mockSignIn.mockResolvedValue({token: 'token', profile: reader});
    await expect(signInWithQuranId()).resolves.toBe(true);
    expect(mockSignIn).toHaveBeenCalledWith();
    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      profile: reader,
    });
  });
});

describe('while the session is still being restored', () => {
  it('neither starts a sign-in nor asks to sign in', async () => {
    expect(useBayaanAuthStore.getState().status).toBe('initializing');
    await expect(signInWithQuranId()).resolves.toBe(false);
    await expect(promptReflectSignIn('signed_out')).resolves.toBe(false);
    expect(mockSignIn).not.toHaveBeenCalled();
    expect(alert).not.toHaveBeenCalled();
  });
});

describe('showReflectActionFailure', () => {
  it.each([
    [3_541_000, 'sheets:reflectionActions.rateLimitedFor 60'],
    [20_000, 'sheets:reflectionActions.rateLimitedFor 1'],
    [null, 'sheets:reflectionActions.rateLimited'],
  ])('says when to try again after a rate limit (%s ms)', (ms, message) => {
    showReflectActionFailure(
      new ReflectActionError('rate_limited', 429, ms),
      'Failed',
    );
    expect(mockToast).toHaveBeenLastCalledWith('Failed', message, 'error');
  });

  it('names a timeout', () => {
    showReflectActionFailure(new ReflectActionError('timeout'), 'Failed');
    expect(mockToast).toHaveBeenCalledWith(
      'Failed',
      'sheets:reflectionActions.timedOut',
      'error',
    );
  });

  it('shows a write still in progress as still sending, not as a failure', () => {
    showReflectActionFailure(new ReflectActionError('in_progress'), 'Failed');
    expect(mockToast).toHaveBeenCalledWith(
      'sheets:reflectionActions.stillSendingTitle',
      'sheets:reflectionActions.stillSendingMessage',
      'none',
    );
  });
});
