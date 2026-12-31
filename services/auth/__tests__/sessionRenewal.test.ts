// @ai-generated
/**
 * Renewing a signed-in reader's session: another account is refused and
 * signed out unsaved, a cancel changes nothing, and a callback that took the
 * session over puts it back when it fails. The whole flow, through the real
 * service and the callback route, is in bayaanAuthService.test.ts and
 * app/oauth/__tests__/callback.test.tsx.
 */
jest.mock('@/i18n', () => ({
  __esModule: true,
  default: {t: (key: string) => key},
}));
jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));

import {Alert} from 'react-native';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {showToast} from '@/utils/toastUtils';
import {
  renewSession,
  takeOverRenewedSession,
  takeOverSignIn,
} from '../sessionRenewal';

const reader = {accountId: 'account-1', name: 'Reader'};
const session = (token: string, accountId = 'account-1') => ({
  token,
  expiresAt: 1,
  profile: {accountId},
});
/** What bayaanAuthService rejects with, by code. */
const authError = (code: string) => Object.assign(new Error(code), {code});
const auth = () => useBayaanAuthStore.getState();
const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => undefined);

beforeEach(() => {
  jest.clearAllMocks();
  auth().resetForTesting();
});

describe('renewSession', () => {
  it('keeps the reader signed in while it runs, and takes the new session', async () => {
    auth().setAuthenticated(reader);
    const signIn = jest.fn(async () => {
      expect(auth().status).toBe('authenticated');
      return {profile: {...reader, name: 'New name'}};
    });
    await expect(renewSession('account-1', signIn)).resolves.toBe(true);
    expect(signIn).toHaveBeenCalledWith({keepAccountId: 'account-1'});
    expect(auth().profile?.name).toBe('New name');
  });

  it('tells the reader about another account, and keeps theirs', async () => {
    auth().setAuthenticated(reader);
    const signIn = () => Promise.reject(authError('account_mismatch'));
    await expect(renewSession('account-1', signIn)).resolves.toBe(false);
    expect(alert).toHaveBeenCalledTimes(1);
    expect(showToast).not.toHaveBeenCalled();
    expect(auth()).toMatchObject({status: 'authenticated', profile: reader});
  });

  it.each([
    ['access_denied', 0],
    ['superseded', 0],
    ['network_error', 1],
  ])('leaves the session as it was after %s', async (code, toasts) => {
    auth().setAuthenticated(reader);
    const signIn = () => Promise.reject(authError(code));
    await expect(renewSession('account-1', signIn)).resolves.toBe(false);
    expect(showToast).toHaveBeenCalledTimes(toasts);
    expect(alert).not.toHaveBeenCalled();
    expect(auth()).toMatchObject({status: 'authenticated', profile: reader});
  });

  it('does not sign a reader in again who signed out meanwhile', async () => {
    auth().setAuthenticated(reader);
    const signIn = async () => {
      auth().setSignedOut();
      return {profile: reader};
    };
    await expect(renewSession('account-1', signIn)).resolves.toBe(false);
    expect(auth().status).toBe('signed_out');
  });
});

describe('takeOverRenewedSession', () => {
  function steps(stored: ReturnType<typeof session> | null) {
    return {
      readStored: jest.fn(async () => stored),
      signOut: jest.fn(async () => undefined),
      assertCurrent: jest.fn(),
      onSessionRenewed: jest.fn(async () => undefined),
    };
  }

  it("signs another account's session out and refuses it, without touching the stored one", async () => {
    const given = steps(session('old'));
    await expect(
      takeOverRenewedSession(session('new', 'account-2'), 'account-1', given),
    ).resolves.toEqual({mismatch: true});
    expect(given.signOut.mock.calls).toEqual([['new']]);
    expect(given.readStored).not.toHaveBeenCalled();
    expect(given.onSessionRenewed).not.toHaveBeenCalled();
  });

  it('refuses another account even when signing it out fails', async () => {
    const given = steps(session('old'));
    given.signOut.mockRejectedValue(new Error('offline'));
    await expect(
      takeOverRenewedSession(session('new', 'account-2'), 'account-1', given),
    ).resolves.toEqual({mismatch: true});
  });

  it('names the session it replaces, and passes on what is keyed by it', async () => {
    const given = steps(session('old'));
    given.onSessionRenewed.mockRejectedValue(new Error('storage failed'));
    await expect(
      takeOverRenewedSession(session('new'), 'account-1', given),
    ).resolves.toEqual({mismatch: false, replacedToken: 'old'});
    expect(given.onSessionRenewed).toHaveBeenCalledWith({
      accountId: 'account-1',
      previousToken: 'old',
      token: 'new',
    });
    // The replaced one is signed out later, once the new one is saved.
    expect(given.signOut).not.toHaveBeenCalled();
  });

  it.each([
    ['none is stored', null],
    ['the same one is stored', session('new')],
    ["another account's is stored", session('old', 'account-2')],
  ])('replaces nothing when %s', async (_name, stored) => {
    const given = steps(stored);
    await expect(
      takeOverRenewedSession(session('new'), 'account-1', given),
    ).resolves.toEqual({mismatch: false, replacedToken: null});
    expect(given.onSessionRenewed).not.toHaveBeenCalled();
  });

  it('stops when a sign-out superseded it', async () => {
    const given = steps(session('old'));
    given.assertCurrent.mockImplementation(() => {
      throw authError('superseded');
    });
    await expect(
      takeOverRenewedSession(session('new'), 'account-1', given),
    ).rejects.toMatchObject({code: 'superseded'});
    expect(given.onSessionRenewed).not.toHaveBeenCalled();
  });
});

describe('takeOverSignIn', () => {
  const storedSession = jest.fn();
  const reportFailure = jest.fn();
  const start = (inApp = false) =>
    takeOverSignIn({inApp, storedSession, reportFailure});

  beforeEach(() => {
    storedSession.mockResolvedValue({profile: reader});
  });

  it('puts the session back when the reader cancelled a renewal', async () => {
    const signIn = start(); // A cold start: the session was being restored.
    expect(auth().status).toBe('signing_in');
    signIn.accept();
    await signIn.fail('access_denied');
    expect(auth()).toMatchObject({status: 'authenticated', profile: reader});
    expect(showToast).not.toHaveBeenCalled();
    expect(reportFailure).not.toHaveBeenCalled();
  });

  it('puts it back and says the sign-in failed, once it was accepted', async () => {
    auth().setAuthenticated(reader);
    const signIn = start();
    signIn.accept();
    expect(auth().status).toBe('signing_in');
    await signIn.fail('network_error');
    expect(auth()).toMatchObject({status: 'authenticated', profile: reader});
    expect(showToast).toHaveBeenCalledTimes(1);
  });

  it('puts it back and names the reason when another account came back', async () => {
    const signIn = start();
    signIn.accept();
    await signIn.fail('account_mismatch');
    expect(alert).toHaveBeenCalledTimes(1);
    expect(showToast).not.toHaveBeenCalled();
    expect(auth()).toMatchObject({status: 'authenticated', profile: reader});
  });

  it('reports the failure when no session is stored', async () => {
    storedSession.mockResolvedValue(null);
    const signIn = start();
    await signIn.fail('network_error');
    expect(reportFailure).toHaveBeenCalledWith(
      'network_error',
      auth().authAttempt,
    );
  });

  it('never signs a signed-out reader in to a session left on the device', async () => {
    auth().setSignedOut();
    const signIn = start();
    signIn.accept();
    await signIn.fail('network_error');
    expect(storedSession).not.toHaveBeenCalled();
    expect(reportFailure).toHaveBeenCalledTimes(1);
  });

  it('leaves the attempt, and the notice, to an in-app sign-in', async () => {
    auth().setAuthenticated(reader);
    const attempt = auth().invalidateAttempt();
    const signIn = start(true);
    signIn.accept();
    expect(auth()).toMatchObject({
      status: 'authenticated',
      authAttempt: attempt,
    });
    await signIn.fail('account_mismatch');
    expect(alert).not.toHaveBeenCalled();
    expect(storedSession).not.toHaveBeenCalled();
  });

  it('puts nothing back once a newer sign-in or sign-out took over', async () => {
    const signIn = start();
    storedSession.mockImplementation(async () => {
      auth().setSignedOut();
      return {profile: reader};
    });
    await signIn.fail('network_error');
    expect(auth().status).toBe('signed_out');
    expect(signIn.isCurrent()).toBe(false);
    expect(reportFailure).not.toHaveBeenCalled();
  });
});
