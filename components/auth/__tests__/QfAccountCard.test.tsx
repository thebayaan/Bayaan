const mockOpenBrowserAsync = jest.fn();
const mockDismissBrowser = jest.fn();
const mockSecureStore = new Map<string, string>();
const mockUseLinkingURL = jest.fn();
const mockReplace = jest.fn();

// Icon fonts can't load in Jest (SDK 58's expo-font has no asset registry here).
jest.mock(
  '@expo/vector-icons',
  () =>
    new Proxy(
      {},
      {get: (_target, name) => (name === '__esModule' ? false : () => null)},
    ),
);
jest.mock('expo-linking', () => ({
  useLinkingURL: () => mockUseLinkingURL(),
}));

jest.mock('expo-router', () => ({
  useRouter: () => ({replace: mockReplace}),
}));

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

jest.mock('expo-web-browser', () => ({
  openAuthSessionAsync: (...args: unknown[]) => mockOpenBrowserAsync(...args),
  dismissBrowser: () => mockDismissBrowser(),
}));

jest.mock('expo-crypto', () => ({
  getRandomBytesAsync: async () => new Uint8Array(32).fill(1),
  CryptoDigestAlgorithm: {SHA256: 'SHA-256'},
  digestStringAsync: async () => 'a'.repeat(64),
}));

jest.mock('expo-secure-store', () => ({
  getItemAsync: jest.fn((key: string) =>
    Promise.resolve(mockSecureStore.get(key) ?? null),
  ),
  setItemAsync: jest.fn((key: string, value: string) => {
    mockSecureStore.set(key, value);
    return Promise.resolve();
  }),
  deleteItemAsync: jest.fn((key: string) => {
    mockSecureStore.delete(key);
    return Promise.resolve();
  }),
}));

jest.mock('expo/fetch', () => ({
  fetch: (...args: unknown[]) =>
    (global.fetch as (...values: unknown[]) => unknown)(...args),
}));

jest.mock('@/services/library/qfAccountLibrary', () => ({
  purgeAccountLibrary: jest.fn(async () => undefined),
}));

jest.mock('@/services/settings/qfSettingsSyncLifecycle', () => ({
  qfSettingsSyncLifecycle: {stop: jest.fn(async () => undefined)},
}));

const mockActivityEvents: string[] = [];
jest.mock('@/services/analytics/qf', () => ({
  qfAnalytics: {
    listening: {checkpoint: () => mockActivityEvents.push('checkpoint')},
    track: (name: string) => mockActivityEvents.push(name),
    flush: async () => mockActivityEvents.push('analytics:flush'),
  },
}));
jest.mock('@/services/sync/qfActivityDayTracker', () => ({
  qfActivityDayTracker: {
    flush: jest.fn(async () => {
      mockActivityEvents.push('activity:flush');
    }),
    clearAccount: jest.fn((accountId: string) => {
      mockActivityEvents.push(`activity:clear:${accountId}`);
    }),
  },
}));

jest.mock('@/config/bayaanAuth', () => ({
  bayaanAuthConfig: {
    apiUrl: 'https://api-prelive.thebayaan.com',
    qfSyncEnabled: true,
  },
}));

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {
        background: '#FFFFFF',
        error: '#FF0000',
        text: '#111111',
        textSecondary: '#555555',
      },
    },
  }),
}));

jest.mock('react-native-reanimated', () => ({
  useReducedMotion: () => false,
}));

import React from 'react';
import renderer, {act} from 'react-test-renderer';
import {Alert} from 'react-native';
import {QfAccountCard} from '../QfAccountCard';
import {QfSyncStatusRow} from '../QfSyncStatusRow';
import {useQfSyncStore} from '@/store/qfSyncStore';
import OAuthCallbackScreen from '@/app/oauth/callback';
import {
  bayaanAuthService,
  createBayaanAuthService,
} from '@/services/auth/bayaanAuthService';
import {
  getBayaanSession,
  getPendingBayaanAuthState,
  saveBayaanSession,
  savePendingBayaanAuthState,
} from '@/services/auth/bayaanSessionStorage';
import {BayaanAuthProvider} from '@/providers/BayaanAuthProvider';
import {qfAnalytics} from '@/services/analytics/qf';
import {purgeAccountLibrary} from '@/services/library/qfAccountLibrary';
import {qfSyncLifecycle} from '@/services/sync/qfSyncLifecycle';
import {qfSyncDatabaseService} from '@/services/sync/qfSyncDatabaseService';
import {qfSettingsSyncLifecycle} from '@/services/settings/qfSettingsSyncLifecycle';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';

// @ai-start
// The card's one button: the Quran ID sign-in button by its testID when the
// card is signed out, otherwise its only press handler (sign-out, retry).
function findButton(screen: renderer.ReactTestRenderer) {
  const [signIn] = screen.root.findAll(
    node =>
      node.props.testID === 'sign-in-with-quran-id' &&
      typeof node.props.onPress === 'function',
  );
  return (
    signIn ?? screen.root.find(node => typeof node.props.onPress === 'function')
  );
}
// @ai-end

function jsonResponse(body: unknown, status = 200) {
  const text = JSON.stringify(body);
  const bytes = new TextEncoder().encode(text);
  return {
    ok: status >= 200 && status < 300,
    status,
    headers: new Headers({'content-length': String(Buffer.byteLength(text))}),
    body: new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(bytes);
        controller.close();
      },
    }),
    text: () => Promise.resolve(text),
    json: () => Promise.resolve(body),
  } as Response;
}

beforeEach(async () => {
  jest.restoreAllMocks();
  // Sign-out purges the account's SQLite rows; no database exists here.
  jest
    .spyOn(qfSyncDatabaseService, 'purgeAccountData')
    .mockResolvedValue(undefined);
  jest.spyOn(qfSyncDatabaseService, 'getOutboxEntries').mockResolvedValue([]);
  mockUseLinkingURL.mockReset();
  mockReplace.mockReset();
  mockSecureStore.clear();
  await bayaanAuthService.logout();
  mockOpenBrowserAsync.mockReset();
  mockDismissBrowser.mockReset();
  mockSecureStore.clear();
  await act(async () => {
    useBayaanAuthStore.getState().resetForTesting();
    useBayaanAuthStore.getState().setSignedOut();
  });
  global.fetch = jest.fn();
});

describe('QfAccountCard', () => {
  it.each(['retry', 'conflict'] as const)(
    'routes the %s Retry button through the explicit lifecycle recovery path',
    async status => {
      const retry = jest
        .spyOn(qfSyncLifecycle, 'retryNow')
        .mockImplementation(() => undefined);
      useQfSyncStore.getState().resetForTesting();
      useQfSyncStore.setState({status});
      let row!: renderer.ReactTestRenderer;
      await act(async () => {
        row = renderer.create(<QfSyncStatusRow />);
      });
      await act(async () => {
        findButton(row).props.onPress();
      });
      expect(retry).toHaveBeenCalledTimes(1);
      expect(useQfSyncStore.getState().syncRequestId).toBe(0);
      await act(async () => row.unmount());
      useQfSyncStore.getState().resetForTesting();
    },
  );
  it.each(['offline revocation', 'secure cleanup'])(
    'handles logout rejection from %s without leaking a press-handler rejection',
    async reason => {
      jest.spyOn(qfSyncLifecycle, 'stop').mockResolvedValue();
      jest
        .spyOn(bayaanAuthService, 'logout')
        .mockRejectedValueOnce(new Error(reason));
      useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-A'});
      let card!: renderer.ReactTestRenderer;
      await act(async () => {
        card = renderer.create(<QfAccountCard />);
      });
      await act(async () => {
        await expect(findButton(card).props.onPress()).resolves.toBeUndefined();
      });
      expect(useBayaanAuthStore.getState().status).toBe('signed_out');
      expect(qfSettingsSyncLifecycle.stop).toHaveBeenCalledWith(true);
      await act(async () => card.unmount());
    },
  );
  it.each(['success', 'revoked'])(
    'keeps cold-start callback B in real provider/store/storage after delayed restore %s',
    async result => {
      await saveBayaanSession({
        token: 'session-A',
        expiresAt: Date.now() + 3_600_000,
        profile: {accountId: 'account-A'},
      });
      await savePendingBayaanAuthState({
        state: 'cold-state',
        deviceVerifier: '01'.repeat(32),
        expiresAt: Date.now() + 300_000,
      });
      const service = createBayaanAuthService({
        apiUrl: 'https://api-prelive.thebayaan.com',
      });
      jest
        .spyOn(bayaanAuthService, 'restore')
        .mockImplementation(service.restore);
      jest
        .spyOn(bayaanAuthService, 'handleCallbackUrl')
        .mockImplementation(service.handleCallbackUrl);
      let releaseRestore!: (response: Response) => void;
      const restoreReached = new Promise<void>(reached => {
        (global.fetch as jest.Mock).mockImplementationOnce(
          () =>
            new Promise<Response>(resolve => {
              releaseRestore = resolve;
              reached();
            }),
        );
      });
      (global.fetch as jest.Mock).mockResolvedValueOnce(
        jsonResponse({
          sessionToken: 'session-B',
          expiresAt: new Date(Date.now() + 3_600_000).toISOString(),
          profile: {accountId: 'account-B'},
        }),
      );
      useBayaanAuthStore.getState().setInitializing();
      let provider!: renderer.ReactTestRenderer;
      let callback!: renderer.ReactTestRenderer;
      await act(async () => {
        provider = renderer.create(
          <BayaanAuthProvider>{null}</BayaanAuthProvider>,
        );
      });
      await restoreReached;
      mockUseLinkingURL.mockReturnValue(
        'bayaan://oauth/callback?handoff=cold-handoff&state=cold-state',
      );
      await act(async () => {
        callback = renderer.create(<OAuthCallbackScreen />);
      });
      await expect(getBayaanSession()).resolves.toMatchObject({
        token: 'session-B',
      });
      await act(async () => {
        releaseRestore(
          result === 'revoked'
            ? jsonResponse({error: {code: 'UNAUTHORIZED'}}, 401)
            : jsonResponse({
                expiresAt: new Date(Date.now() + 3_600_000).toISOString(),
                profile: {accountId: 'account-A'},
              }),
        );
      });
      expect(useBayaanAuthStore.getState()).toMatchObject({
        status: 'authenticated',
        profile: {accountId: 'account-B'},
        errorCode: null,
      });
      await expect(getBayaanSession()).resolves.toMatchObject({
        token: 'session-B',
        profile: {accountId: 'account-B'},
      });
      expect(global.fetch).toHaveBeenCalledTimes(2);
      expect(mockOpenBrowserAsync).not.toHaveBeenCalled();
      await act(async () => {
        callback.unmount();
        provider.unmount();
      });
    },
  );

  it('returns to a retryable sign-in state when the auth browser is cancelled', async () => {
    (global.fetch as jest.Mock).mockResolvedValueOnce(
      jsonResponse({
        authorizationUrl:
          'https://api-prelive.thebayaan.com/v1/qf/auth/launch?state=state-123',
        state: 'state-123',
        expiresAt: new Date(Date.now() + 300_000).toISOString(),
      }),
    );
    mockOpenBrowserAsync.mockResolvedValueOnce({type: 'cancel'});

    let screen: renderer.ReactTestRenderer | undefined;
    await act(async () => {
      screen = renderer.create(<QfAccountCard />);
    });

    if (!screen) {
      throw new Error('Expected account card to render');
    }

    const renderedScreen = screen;
    const signInButton = findButton(renderedScreen);
    await act(async () => {
      await signInButton.props.onPress();
    });

    // A cancel is not an error: signed out, no message, button ready.
    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'signed_out',
      errorCode: null,
    });
    expect(
      renderedScreen.root.findAllByProps({
        children: 'Could not sign in. Please try again.',
      }),
    ).toHaveLength(0);
    await expect(getPendingBayaanAuthState()).resolves.toBeNull();
    expect(findButton(renderedScreen).props.disabled).toBe(false);
    expect(
      renderedScreen.root.findAllByProps({
        accessibilityLabel: 'Sign in with Quran ID',
      }).length,
    ).toBeGreaterThan(0);
    await act(async () => {
      renderedScreen.unmount();
    });
  });

  it('keeps authenticated state when callback completion causes the browser to dismiss', async () => {
    let resolveBrowser: (result: unknown) => void = () => undefined;
    mockOpenBrowserAsync.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          resolveBrowser = resolve;
        }),
    );
    (global.fetch as jest.Mock)
      .mockResolvedValueOnce(
        jsonResponse({
          authorizationUrl:
            'https://api-prelive.thebayaan.com/v1/qf/auth/launch?state=state-123',
          state: 'state-123',
          expiresAt: new Date(Date.now() + 300_000).toISOString(),
        }),
      )
      .mockResolvedValueOnce(
        jsonResponse({
          sessionToken: 'opaque-bayaan-session',
          expiresAt: new Date(Date.now() + 3_600_000).toISOString(),
          profile: {
            accountId: 'bayaan-account-id',
            email: 'reader@example.test',
            name: 'Reader',
          },
        }),
      );

    let screen: renderer.ReactTestRenderer | undefined;
    await act(async () => {
      screen = renderer.create(<QfAccountCard />);
    });
    if (!screen) {
      throw new Error('Expected account card to render');
    }

    const renderedScreen = screen;
    const signInButton = findButton(renderedScreen);
    let signInPromise: Promise<unknown> = Promise.resolve();
    await act(async () => {
      signInPromise = signInButton.props.onPress();
      await new Promise(resolve => setTimeout(resolve, 0));
    });

    const attempt = useBayaanAuthStore.getState().authAttempt;
    let callback!: renderer.ReactTestRenderer;
    mockUseLinkingURL.mockReturnValue(
      'bayaan://oauth/callback?handoff=handoff-123&state=state-123',
    );
    await act(async () => {
      callback = renderer.create(<OAuthCallbackScreen />);
    });
    expect(useBayaanAuthStore.getState().authAttempt).toBe(attempt);

    await act(async () => callback.unmount());
    resolveBrowser({type: 'dismiss'});
    await act(async () => {
      await signInPromise;
    });

    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      profile: {
        accountId: 'bayaan-account-id',
      },
      errorCode: null,
    });
    await act(async () => {
      renderedScreen.unmount();
    });
  });

  it.each([
    ['cancel', false],
    ['success', true],
  ] as const)(
    'ignores superseded browser %s after router A, logout and login B (remount=%s)',
    async (browserResult, remount) => {
      jest.spyOn(qfSyncLifecycle, 'stop').mockResolvedValue();
      const start = (state: string) =>
        jsonResponse({
          authorizationUrl: `https://api-prelive.thebayaan.com/v1/qf/auth/launch?state=${state}`,
          state,
          expiresAt: new Date(Date.now() + 300_000).toISOString(),
        });
      const session = (accountId: string) =>
        jsonResponse({
          sessionToken: `opaque-${accountId}`,
          expiresAt: new Date(Date.now() + 3_600_000).toISOString(),
          profile: {accountId},
        });
      (global.fetch as jest.Mock)
        .mockResolvedValueOnce(start('state-A'))
        .mockResolvedValueOnce(session('account-A'))
        .mockResolvedValueOnce(jsonResponse({success: true}))
        .mockResolvedValueOnce(start('state-B'))
        .mockResolvedValueOnce(session('account-B'));
      let releaseBrowser!: (result: unknown) => void;
      const browserReached = new Promise<void>(reached => {
        mockOpenBrowserAsync.mockImplementationOnce(
          () =>
            new Promise(resolve => {
              releaseBrowser = resolve;
              reached();
            }),
        );
      });
      let card!: renderer.ReactTestRenderer;
      let callback!: renderer.ReactTestRenderer;
      await act(async () => {
        card = renderer.create(<QfAccountCard />);
      });
      let oldSignIn!: Promise<void>;
      await act(async () => {
        oldSignIn = findButton(card).props.onPress();
        await browserReached;
      });
      mockUseLinkingURL.mockReturnValue(
        'bayaan://oauth/callback?handoff=handoff-A&state=state-A',
      );
      await act(async () => {
        callback = renderer.create(<OAuthCallbackScreen />);
      });
      expect(useBayaanAuthStore.getState()).toMatchObject({
        status: 'authenticated',
        profile: {accountId: 'account-A'},
      });
      await act(async () => {
        await findButton(card).props.onPress();
        callback.unmount();
        if (remount) {
          card.unmount();
          card = renderer.create(<QfAccountCard />);
        }
      });
      mockOpenBrowserAsync.mockResolvedValueOnce({
        type: 'success',
        url: 'bayaan://oauth/callback?handoff=handoff-B&state=state-B',
      });
      await act(async () => {
        await findButton(card).props.onPress();
      });
      const transitions: string[] = [];
      const unsubscribe = useBayaanAuthStore.subscribe(auth => {
        transitions.push(
          `${auth.status}:${auth.profile?.accountId ?? 'guest'}`,
        );
      });
      await act(async () => {
        releaseBrowser({
          type: browserResult,
          url: 'bayaan://oauth/callback?handoff=handoff-A&state=state-A',
        });
        await oldSignIn;
      });
      unsubscribe();
      expect(transitions).toEqual([]); // No bridge transition into guest scope.
      expect(useBayaanAuthStore.getState()).toMatchObject({
        status: 'authenticated',
        profile: {accountId: 'account-B'},
        errorCode: null,
      });
      expect(
        card.root.findAllByProps({children: 'Sign out'}).length,
      ).toBeGreaterThan(0);
      expect(global.fetch).toHaveBeenCalledTimes(5);
      await act(async () => card.unmount());
    },
  );

  it.each(['success', 'error'])(
    'guards a retained card handler even if an obsolete service result is %s',
    async result => {
      let release!: (
        session: Awaited<ReturnType<typeof bayaanAuthService.signIn>>,
      ) => void;
      let reject!: (error: unknown) => void;
      jest.spyOn(bayaanAuthService, 'signIn').mockImplementationOnce(
        () =>
          new Promise((resolve, rejectPromise) => {
            release = resolve;
            reject = rejectPromise;
          }),
      );
      let card!: renderer.ReactTestRenderer;
      await act(async () => {
        card = renderer.create(<QfAccountCard />);
      });
      let oldSignIn!: Promise<void>;
      await act(async () => {
        oldSignIn = findButton(card).props.onPress();
      });
      await act(async () => {
        card.unmount();
        useBayaanAuthStore.getState().setSignedOut();
        const attempt = useBayaanAuthStore.getState().setSigningIn();
        useBayaanAuthStore
          .getState()
          .setAuthenticated({accountId: 'account-B'}, attempt);
        card = renderer.create(<QfAccountCard />);
      });
      await act(async () => {
        if (result === 'success') {
          release({
            token: 'old-opaque-session',
            expiresAt: Date.now() + 3_600_000,
            profile: {accountId: 'account-A'},
          });
        } else reject(new Error('obsolete browser failure'));
        await oldSignIn;
      });
      expect(useBayaanAuthStore.getState()).toMatchObject({
        status: 'authenticated',
        profile: {accountId: 'account-B'},
        errorCode: null,
      });
      await act(async () => card.unmount());
    },
  );

  it('does not let an obsolete sign-out finally overwrite a newer login', async () => {
    jest.spyOn(qfSyncLifecycle, 'stop').mockResolvedValue();
    let releaseLogout!: () => void;
    jest.spyOn(bayaanAuthService, 'logout').mockImplementationOnce(
      () =>
        new Promise<void>(resolve => {
          releaseLogout = resolve;
        }),
    );
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-A'});
    let card!: renderer.ReactTestRenderer;
    await act(async () => {
      card = renderer.create(<QfAccountCard />);
    });
    let signOut!: Promise<void>;
    await act(async () => {
      signOut = findButton(card).props.onPress();
    });
    await act(async () => {
      const attempt = useBayaanAuthStore.getState().setSigningIn();
      useBayaanAuthStore
        .getState()
        .setAuthenticated({accountId: 'account-B'}, attempt);
      releaseLogout();
      await signOut;
    });
    expect(useBayaanAuthStore.getState()).toMatchObject({
      status: 'authenticated',
      profile: {accountId: 'account-B'},
    });
    await act(async () => card.unmount());
  });

  it('checks and purges the original account if sync clears the profile', async () => {
    jest.spyOn(qfSyncLifecycle, 'requestSync').mockReturnValue(undefined);
    jest.spyOn(qfSyncLifecycle, 'waitForIdle').mockImplementation(async () => {
      useBayaanAuthStore.getState().setSignedOut();
    });
    jest.spyOn(qfSyncLifecycle, 'stop').mockResolvedValue();
    jest.spyOn(bayaanAuthService, 'logout').mockResolvedValue();
    jest.mocked(purgeAccountLibrary).mockClear();
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'original'});
    let card!: renderer.ReactTestRenderer;
    await act(async () => {
      card = renderer.create(<QfAccountCard />);
    });
    await act(async () => {
      await findButton(card).props.onPress();
    });
    expect(qfSyncDatabaseService.getOutboxEntries).toHaveBeenCalledWith(
      'original',
    );
    expect(qfSyncDatabaseService.purgeAccountData).toHaveBeenCalledWith(
      'original',
    );
    expect(purgeAccountLibrary).toHaveBeenCalledWith('original');
    await act(async () => card.unmount());
  });

  it('bounds the initial sync and shares the final flush deadline after confirmation', async () => {
    jest.useFakeTimers();
    const request = jest
      .spyOn(qfSyncLifecycle, 'requestSync')
      .mockImplementation(() => undefined);
    const idle = jest
      .spyOn(qfSyncLifecycle, 'waitForIdle')
      .mockReturnValue(new Promise(() => undefined));
    const stop = jest.spyOn(qfSyncLifecycle, 'stop').mockResolvedValue();
    jest.spyOn(bayaanAuthService, 'logout').mockResolvedValue();
    const outbox = jest
      .spyOn(qfSyncDatabaseService, 'getOutboxEntries')
      .mockResolvedValue([{} as never]);
    const alert = jest.spyOn(Alert, 'alert').mockReturnValue(undefined);
    const flush = jest.spyOn(qfAnalytics, 'flush');
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-a'});
    let card!: renderer.ReactTestRenderer;
    try {
      await act(async () => {
        card = renderer.create(<QfAccountCard />);
      });
      let signOut!: Promise<void>;
      await act(async () => {
        signOut = findButton(card).props.onPress();
        jest.advanceTimersByTime(4_999);
      });
      expect(outbox).not.toHaveBeenCalled();
      await act(async () => {
        jest.advanceTimersByTime(1);
      });
      expect(alert).toHaveBeenCalledTimes(1);
      expect(request).toHaveBeenCalledTimes(1);
      await act(async () => {
        alert.mock.calls[0][2]?.[1].onPress?.();
      });
      expect(request).toHaveBeenCalledTimes(2);
      expect(idle).toHaveBeenCalledTimes(2);
      expect(flush).toHaveBeenCalledTimes(1);
      await act(async () => {
        jest.advanceTimersByTime(4_999);
      });
      expect(stop).not.toHaveBeenCalled();
      expect(qfSyncDatabaseService.purgeAccountData).not.toHaveBeenCalled();
      await act(async () => {
        jest.advanceTimersByTime(1);
        await signOut;
      });
      expect(qfSyncDatabaseService.purgeAccountData).toHaveBeenCalledTimes(1);
    } finally {
      jest.useRealTimers();
      await act(async () => card.unmount());
    }
  });

  it.each([
    ['cancels', 0, false],
    ['confirms', 1, true],
  ] as const)(
    'warns about unsynced changes and %s sign-out',
    async (_label, buttonIndex, signedOut) => {
      mockActivityEvents.length = 0;
      const request = jest
        .spyOn(qfSyncLifecycle, 'requestSync')
        .mockImplementation(() => undefined);
      jest.spyOn(qfSyncLifecycle, 'waitForIdle').mockResolvedValue(undefined);
      jest.spyOn(qfSyncLifecycle, 'stop').mockResolvedValue(undefined);
      jest.spyOn(bayaanAuthService, 'logout').mockResolvedValue(undefined);
      jest
        .spyOn(qfSyncDatabaseService, 'getOutboxEntries')
        .mockResolvedValue([{} as never, {} as never]);
      const purge = jest.spyOn(qfSyncDatabaseService, 'purgeAccountData');
      const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {
        mockActivityEvents.push('confirmation');
      });
      useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-a'});

      let screen!: renderer.ReactTestRenderer;
      await act(async () => {
        screen = renderer.create(<QfAccountCard />);
      });
      let signOut!: Promise<void>;
      await act(async () => {
        const {onPress} = findButton(screen).props;
        signOut = onPress();
        onPress();
      });
      expect(request).toHaveBeenCalledTimes(1);
      expect(findButton(screen).props.disabled).toBe(true);
      expect(alert).toHaveBeenCalledTimes(1);
      expect(alert).toHaveBeenCalledWith(
        'Unsynced changes',
        expect.stringContaining("2 changes haven't synced"),
        expect.any(Array),
        expect.any(Object),
      );
      await act(async () => {
        alert.mock.calls[0][2]?.[buttonIndex].onPress?.();
        await signOut;
      });
      expect(request).toHaveBeenCalledTimes(signedOut ? 2 : 1);
      if (!signedOut) expect(findButton(screen).props.disabled).toBe(false);
      expect(useBayaanAuthStore.getState().status).toBe(
        signedOut ? 'signed_out' : 'authenticated',
      );
      expect(mockActivityEvents.slice(0, 3)).toEqual(
        signedOut
          ? ['confirmation', 'checkpoint', 'sign_out']
          : ['confirmation'],
      );
      expect(purge).toHaveBeenCalledTimes(signedOut ? 1 : 0);
      await act(async () => screen.unmount());
    },
  );

  it('still signs out when the listening checkpoint throws', async () => {
    jest.spyOn(qfAnalytics.listening, 'checkpoint').mockImplementation(() => {
      throw new Error('checkpoint failed');
    });
    jest.spyOn(bayaanAuthService, 'logout').mockResolvedValue();
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-a'});
    let screen!: renderer.ReactTestRenderer;
    await act(async () => {
      screen = renderer.create(<QfAccountCard />);
    });
    await act(async () => {
      await findButton(screen).props.onPress();
    });
    expect(useBayaanAuthStore.getState().status).toBe('signed_out');
    await act(async () => screen.unmount());
  });

  it('skips the dialog when a queued edit syncs during the wait, then flushes and signs out', async () => {
    const events = mockActivityEvents;
    events.length = 0;
    jest.spyOn(qfSyncLifecycle, 'requestSync').mockImplementation(() => {
      events.push('requestSync');
    });
    const queued = [{} as never];
    jest.spyOn(qfSyncLifecycle, 'waitForIdle').mockImplementation(async () => {
      await Promise.resolve();
      queued.pop();
      events.push('idle');
    });
    jest
      .spyOn(qfSyncDatabaseService, 'getOutboxEntries')
      .mockImplementation(async () => {
        events.push('outbox');
        return [...queued];
      });
    const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {
      throw new Error('Unexpected sign-out dialog');
    });
    jest.spyOn(qfSyncLifecycle, 'stop').mockImplementation(async () => {
      events.push('stop');
    });
    jest.spyOn(bayaanAuthService, 'logout').mockImplementation(async () => {
      events.push('logout');
    });
    jest
      .spyOn(qfSyncDatabaseService, 'purgeAccountData')
      .mockImplementation(async accountId => {
        events.push(`purge:${accountId}`);
      });
    useBayaanAuthStore.getState().setAuthenticated({
      accountId: 'bayaan-account-id',
    });

    let screen: renderer.ReactTestRenderer | undefined;
    await act(async () => {
      screen = renderer.create(<QfAccountCard />);
    });
    if (!screen) throw new Error('Expected account card to render');

    const renderedScreen = screen;
    await act(async () => {
      await findButton(renderedScreen).props.onPress();
    });

    expect(alert).not.toHaveBeenCalled();
    expect(events).toEqual([
      'requestSync',
      'idle',
      'outbox',
      'checkpoint',
      'sign_out',
      'activity:flush',
      'analytics:flush',
      'stop',
      'logout',
      'activity:clear:bayaan-account-id',
      'purge:bayaan-account-id',
    ]);
    expect(useBayaanAuthStore.getState().status).toBe('signed_out');
    await act(async () => {
      renderedScreen.unmount();
    });
  });
});
