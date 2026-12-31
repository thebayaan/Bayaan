const mockHandleCallbackUrl = jest.fn();
const mockRestore = jest.fn();
const mockStoredSession = jest.fn();
const mockReplace = jest.fn();
const mockBack = jest.fn();
const mockCanGoBack = jest.fn(() => true);
const mockUseLocalSearchParams = jest.fn();
const mockUseLinkingURL = jest.fn();

jest.mock('expo-linking', () => ({
  useLinkingURL: () => mockUseLinkingURL(),
}));

jest.mock('expo-router', () => ({
  useLocalSearchParams: () => mockUseLocalSearchParams(),
  useRouter: () => ({
    replace: mockReplace,
    back: mockBack,
    canGoBack: mockCanGoBack,
  }),
}));

jest.mock('@/services/auth/bayaanAuthService', () => ({
  BayaanAuthError: class BayaanAuthError extends Error {
    code: string;

    constructor(mockCode: string, message: string) {
      super(message);
      this.code = mockCode;
      this.name = 'BayaanAuthError';
    }
  },
  bayaanAuthService: {
    restore: () => mockRestore(),
    storedSession: () => mockStoredSession(),
    handleCallbackUrl: (...args: unknown[]) => mockHandleCallbackUrl(...args),
  },
}));

jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));

import React from 'react';
import {Alert} from 'react-native';
import renderer, {act} from 'react-test-renderer';
import OAuthCallbackScreen from '../callback';
import {BayaanAuthProvider} from '@/providers/BayaanAuthProvider';
import {beginInAppSignIn} from '@/services/auth/authReturnTarget';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {showToast} from '@/utils/toastUtils';

const mockAlert = jest.spyOn(Alert, 'alert');

beforeEach(() => {
  mockRestore.mockReset();
  mockStoredSession.mockReset();
  mockStoredSession.mockResolvedValue(null);
  jest.mocked(showToast).mockReset();
  mockAlert.mockReset();
  mockAlert.mockImplementation(() => undefined);
  mockHandleCallbackUrl.mockReset();
  mockHandleCallbackUrl.mockResolvedValue({
    profile: {accountId: 'account-1'},
  });
  mockReplace.mockReset();
  mockBack.mockReset();
  mockCanGoBack.mockReset();
  mockCanGoBack.mockReturnValue(true);
  mockUseLocalSearchParams.mockReset();
  mockUseLinkingURL.mockReset();
  mockUseLinkingURL.mockReturnValue(null);
  useBayaanAuthStore.getState().resetForTesting();
});

describe('OAuth callback route', () => {
  it('processes the native current link synchronously', async () => {
    mockUseLinkingURL.mockReturnValue('current-callback');

    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
      await Promise.resolve();
    });

    expect(mockHandleCallbackUrl).toHaveBeenCalledTimes(1);
  });

  it('waits for a callback URL after an initial null and authenticates exactly once', async () => {
    const callbackUrl =
      'bayaan://oauth/callback?handoff=handoff-123&state=state-123';
    mockUseLinkingURL.mockReturnValueOnce(null).mockReturnValue(callbackUrl);

    let tree: renderer.ReactTestRenderer;
    await act(async () => {
      tree = renderer.create(<OAuthCallbackScreen />);
      await Promise.resolve();
    });

    expect(mockHandleCallbackUrl).not.toHaveBeenCalled();
    expect(mockReplace).not.toHaveBeenCalled();
    expect(useBayaanAuthStore.getState().status).toBe('initializing');

    await act(async () => {
      tree.update(<OAuthCallbackScreen />);
      await Promise.resolve();
    });

    await act(async () => {
      tree.update(<OAuthCallbackScreen />);
      await Promise.resolve();
    });

    expect(mockHandleCallbackUrl).toHaveBeenCalledTimes(1);
    expect(mockHandleCallbackUrl).toHaveBeenCalledWith(
      callbackUrl,
      expect.any(Function),
    );
    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      profile: {accountId: 'account-1'},
      errorCode: null,
    });
    expect(mockReplace).toHaveBeenCalledTimes(1);
    expect(mockReplace).toHaveBeenCalledWith('/(tabs)/(d.settings)');
  });

  it('passes the original inbound URL to callback validation without rebuilding it from params', async () => {
    const originalUrl =
      'bayaan://quran/1?handoff=handoff-123&state=state-123#access_token=secret';
    mockUseLinkingURL.mockReturnValue(originalUrl);
    mockUseLocalSearchParams.mockReturnValue({
      handoff: 'handoff-123',
      state: 'state-123',
    });
    mockHandleCallbackUrl.mockRejectedValueOnce(new Error('invalid route'));

    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
      await Promise.resolve();
    });

    expect(mockHandleCallbackUrl).toHaveBeenCalledWith(
      originalUrl,
      expect.any(Function),
    );
  });

  it('leaves a signed-in user untouched when a callback fails', async () => {
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-1'});
    mockUseLinkingURL.mockReturnValue(
      'bayaan://oauth/callback?handoff=forged&state=attacker-state',
    );
    const {BayaanAuthError} = jest.requireMock(
      '@/services/auth/bayaanAuthService',
    );
    mockHandleCallbackUrl.mockRejectedValueOnce(
      new BayaanAuthError('state_mismatch', 'Sign-in state mismatch'),
    );

    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
      await Promise.resolve();
    });

    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      profile: {accountId: 'account-1'},
      errorCode: null,
    });
    expect(mockReplace).toHaveBeenCalledWith('/(tabs)/(d.settings)');
  });

  it('reports a failed callback when not signed in', async () => {
    mockUseLinkingURL.mockReturnValue(
      'bayaan://oauth/callback?handoff=forged&state=attacker-state',
    );
    const {BayaanAuthError} = jest.requireMock(
      '@/services/auth/bayaanAuthService',
    );
    mockHandleCallbackUrl.mockRejectedValueOnce(
      new BayaanAuthError('state_mismatch', 'Sign-in state mismatch'),
    );

    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
      await Promise.resolve();
    });

    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'error',
      errorCode: 'state_mismatch',
    });
  });

  // @ai-start
  it('keeps the previous account when a cold-start renewal came back as another', async () => {
    mockUseLinkingURL.mockReturnValue(
      'bayaan://oauth/callback?handoff=handoff&state=state-A',
    );
    const {BayaanAuthError} = jest.requireMock(
      '@/services/auth/bayaanAuthService',
    );
    mockHandleCallbackUrl.mockRejectedValueOnce(
      new BayaanAuthError('account_mismatch', 'Signed in with another account'),
    );
    mockStoredSession.mockResolvedValueOnce({
      token: 'reader-session',
      expiresAt: Date.now() + 60_000,
      profile: {accountId: 'account-A'},
    });

    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
      await Promise.resolve();
    });

    expect(mockAlert).toHaveBeenCalledTimes(1);
    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      profile: {accountId: 'account-A'},
      errorCode: null,
    });
    expect(mockReplace).toHaveBeenCalledWith('/(tabs)/(d.settings)');
  });

  /** A callback that fails with `code` while a session is stored. */
  async function failWithStoredSession(code: string, accepted = true) {
    mockUseLinkingURL.mockReturnValue(
      'bayaan://oauth/callback?handoff=handoff&state=state-A',
    );
    const {BayaanAuthError} = jest.requireMock(
      '@/services/auth/bayaanAuthService',
    );
    mockHandleCallbackUrl.mockImplementationOnce(
      async (_url: string, onAccepted: () => void) => {
        if (accepted) onAccepted();
        throw new BayaanAuthError(code, 'Sign-in failed');
      },
    );
    mockStoredSession.mockResolvedValue({
      token: 'reader-session',
      expiresAt: Date.now() + 60_000,
      profile: {accountId: 'account-A'},
    });
    const changes: string[] = [];
    const stop = useBayaanAuthStore.subscribe((state, previous) => {
      if (state.status !== previous.status)
        changes.push(`${previous.status} > ${state.status}`);
    });
    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
      await Promise.resolve();
    });
    stop();
    return changes;
  }

  it.each([
    ['access_denied', true, 0],
    ['expired_state', true, 1],
    ['network_error', true, 1],
    ['oauth_failed', true, 1],
    ['handoff_invalid', true, 1],
    // A used or forged link: no sign-in of this reader failed.
    ['missing_state', false, 0],
    ['state_mismatch', false, 0],
  ])(
    'puts the stored session back when a cold-start callback ends in %s',
    async (code, accepted, toasts) => {
      const changes = await failWithStoredSession(code, accepted);

      expect(useBayaanAuthStore.getState()).toMatchObject({
        status: 'authenticated',
        profile: {accountId: 'account-A'},
        errorCode: null,
      });
      expect(showToast).toHaveBeenCalledTimes(toasts);
      expect(mockAlert).not.toHaveBeenCalled();
      // This change is counted as a sign-in, and nobody signed in.
      expect(changes).not.toContain('signing_in > authenticated');
      expect(mockReplace).toHaveBeenCalledWith('/(tabs)/(d.settings)');
    },
  );

  it('puts back a session restored before the callback was accepted', async () => {
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-A'});
    await failWithStoredSession('network_error');
    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      profile: {accountId: 'account-A'},
    });
  });

  it.each([true, false])(
    'never signs a signed-out reader in to a session left on the device (accepted: %s)',
    async accepted => {
      useBayaanAuthStore.getState().setSignedOut();
      await failWithStoredSession('missing_state', accepted);
      expect(useBayaanAuthStore.getState()).toMatchObject({
        status: 'error',
        profile: null,
        errorCode: 'missing_state',
      });
    },
  );
  // @ai-end

  it('returns a cancelled sign-in to Settings signed out, with no error', async () => {
    mockUseLinkingURL.mockReturnValue(
      'bayaan://oauth/callback?error=access_denied&state=state-A',
    );
    const {BayaanAuthError} = jest.requireMock(
      '@/services/auth/bayaanAuthService',
    );
    mockHandleCallbackUrl.mockRejectedValueOnce(
      new BayaanAuthError('access_denied', 'Sign-in was cancelled'),
    );

    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
      await Promise.resolve();
    });

    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'signed_out',
      errorCode: null,
    });
    expect(mockReplace).toHaveBeenCalledWith('/(tabs)/(d.settings)');
  });

  it.each(['success', 'error'])(
    'ignores obsolete callback %s after shared ownership changes',
    async result => {
      let resolve!: (value: unknown) => void;
      let reject!: (error: unknown) => void;
      mockHandleCallbackUrl.mockImplementationOnce(
        () =>
          new Promise((resolvePromise, rejectPromise) => {
            resolve = resolvePromise;
            reject = rejectPromise;
          }),
      );
      mockUseLinkingURL.mockReturnValue('old-callback');
      let tree!: renderer.ReactTestRenderer;
      await act(async () => {
        tree = renderer.create(<OAuthCallbackScreen />);
      });
      await act(async () => {
        useBayaanAuthStore.getState().setSignedOut();
        const attempt = useBayaanAuthStore.getState().setSigningIn();
        useBayaanAuthStore
          .getState()
          .setAuthenticated({accountId: 'account-B'}, attempt);
        if (result === 'success') resolve({profile: {accountId: 'account-A'}});
        else reject(new Error('old callback failed'));
      });
      expect(useBayaanAuthStore.getState()).toMatchObject({
        status: 'authenticated',
        profile: {accountId: 'account-B'},
        errorCode: null,
      });
      expect(mockReplace).not.toHaveBeenCalled();
      await act(async () => tree.unmount());
    },
  );

  it('lets a cold-start callback supersede a pending provider restore', async () => {
    let resolveRestore!: (value: unknown) => void;
    mockRestore.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          resolveRestore = resolve;
        }),
    );
    let provider!: renderer.ReactTestRenderer;
    let callback!: renderer.ReactTestRenderer;
    await act(async () => {
      provider = renderer.create(
        <BayaanAuthProvider>{null}</BayaanAuthProvider>,
      );
    });
    const restoreAttempt = useBayaanAuthStore.getState().authAttempt;
    mockUseLinkingURL.mockReturnValue('cold-callback');
    await act(async () => {
      callback = renderer.create(<OAuthCallbackScreen />);
    });
    expect(useBayaanAuthStore.getState().authAttempt).toBeGreaterThan(
      restoreAttempt,
    );
    await act(async () => {
      resolveRestore({profile: {accountId: 'old-account'}});
    });
    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      profile: {accountId: 'account-1'},
      errorCode: null,
    });
    await act(async () => {
      callback.unmount();
      provider.unmount();
    });
  });

  it('keeps cold-start callback ownership when child effects run before the provider', async () => {
    mockUseLinkingURL.mockReturnValue('cold-callback');
    mockRestore.mockResolvedValueOnce(null);
    let tree!: renderer.ReactTestRenderer;
    await act(async () => {
      tree = renderer.create(
        <BayaanAuthProvider>
          <OAuthCallbackScreen />
        </BayaanAuthProvider>,
      );
    });
    expect(mockRestore).not.toHaveBeenCalled();
    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      profile: {accountId: 'account-1'},
    });
    await act(async () => tree.unmount());
  });

  it('fails closed after a bounded wait when no callback URL arrives', async () => {
    jest.useFakeTimers();
    try {
      mockUseLinkingURL.mockReturnValue(null);
      mockUseLocalSearchParams.mockReturnValue({
        handoff: 'handoff-123',
        state: 'state-123',
      });

      await act(async () => {
        renderer.create(<OAuthCallbackScreen />);
        await Promise.resolve();
      });

      expect(mockHandleCallbackUrl).not.toHaveBeenCalled();
      expect(mockReplace).not.toHaveBeenCalled();
      expect(useBayaanAuthStore.getState().status).toBe('initializing');

      await act(async () => {
        await jest.advanceTimersByTimeAsync(5_000);
      });

      expect(mockHandleCallbackUrl).not.toHaveBeenCalled();
      expect(useBayaanAuthStore.getState()).toMatchObject({
        status: 'error',
        errorCode: 'malformed_callback',
      });
      expect(mockReplace).toHaveBeenCalledTimes(1);
      expect(mockReplace).toHaveBeenCalledWith('/(tabs)/(d.settings)');
    } finally {
      jest.useRealTimers();
    }
  });
});

// @ai-start
describe('OAuth callback route after an in-app sign-in', () => {
  let ended: (() => void) | null = null;
  afterEach(() => {
    ended?.();
    ended = null;
  });

  it('goes back to the screen the sign-in started on', async () => {
    const attempt = useBayaanAuthStore.getState().setSigningIn();
    ended = beginInAppSignIn();
    mockUseLinkingURL.mockReturnValue('in-app-callback');
    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
    });
    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      authAttempt: attempt,
    });
    expect(mockBack).toHaveBeenCalledTimes(1);
    expect(mockReplace).not.toHaveBeenCalled();
  });

  it('lands in Settings when there is nothing to go back to', async () => {
    useBayaanAuthStore.getState().setSigningIn();
    ended = beginInAppSignIn();
    mockCanGoBack.mockReturnValue(false);
    mockUseLinkingURL.mockReturnValue('in-app-callback');
    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
    });
    expect(mockBack).not.toHaveBeenCalled();
    expect(mockReplace).toHaveBeenCalledWith('/(tabs)/(d.settings)');
  });

  it('shares a signed-in renewal attempt instead of taking it over', async () => {
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-1'});
    // The renewal owns an attempt without leaving the signed-in state.
    const attempt = useBayaanAuthStore.getState().invalidateAttempt();
    ended = beginInAppSignIn();
    const seen: string[] = [];
    mockHandleCallbackUrl.mockImplementationOnce(
      async (_url: string, onAccepted: () => void) => {
        onAccepted();
        seen.push(useBayaanAuthStore.getState().status);
        return {profile: {accountId: 'account-1'}};
      },
    );
    mockUseLinkingURL.mockReturnValue('in-app-callback');
    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
    });
    expect(seen).toEqual(['authenticated']);
    // The in-app sign-in's own success, with its attempt, still applies.
    expect(useBayaanAuthStore.getState().authAttempt).toBe(attempt);
    expect(mockBack).toHaveBeenCalledTimes(1);
  });

  it('still lands in Settings for a sign-in started there', async () => {
    useBayaanAuthStore.getState().setSigningIn();
    mockUseLinkingURL.mockReturnValue('settings-callback');
    await act(async () => {
      renderer.create(<OAuthCallbackScreen />);
    });
    expect(mockBack).not.toHaveBeenCalled();
    expect(mockReplace).toHaveBeenCalledWith('/(tabs)/(d.settings)');
  });
});
// @ai-end
