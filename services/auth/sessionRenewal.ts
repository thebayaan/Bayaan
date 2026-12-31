// @ai-generated
/**
 * Renewing a session: a reader who is signed in signs in again, to give
 * Bayaan permissions their session does not have yet (posting and commenting
 * on QuranReflect). Everything special about it is here; a plain sign-in
 * uses none of it. It goes when the backend can add permissions to a session
 * in place.
 *
 * 1. `renewSession` starts it, from the screen that needs the permission.
 *    The reader stays signed in throughout, so a cancel changes nothing.
 * 2. `takeOverRenewedSession` runs inside bayaanAuthService once Quran ID
 *    answered, before the new session is saved. Quran ID may be signed in as
 *    someone else in the browser: another account's session is signed out
 *    and refused, as saving it would leave the old account's data on the
 *    device under the new one. The account to keep is stored with the
 *    pending sign-in, so this also holds when the app was killed meanwhile.
 * 3. `takeOverSignIn` is for the callback route (Android, and any cold
 *    start), where a callback supersedes the session on the device or its
 *    restore at startup. When it fails, that session is put back.
 *
 * What is keyed by the session itself (the listening claim) follows it to
 * the new token through bayaanAuthService's `onSessionRenewed`.
 */
import {Alert} from 'react-native';
import i18n from '@/i18n';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import type {BayaanAuthProfile, BayaanOpaqueSession} from '@/types/bayaan-auth';
import {showToast} from '@/utils/toastUtils';

/** A sign-in that renewed one account's session. */
export interface BayaanSessionRenewal {
  accountId: string;
  previousToken: string;
  token: string;
}

/** A BayaanAuthError's code. Not by class: its module imports this one. */
function errorCode(error: unknown): unknown {
  return error instanceof Error && 'code' in error ? error.code : undefined;
}

/** That other session was revoked and never saved: this one still holds. */
function tellAccountMismatch(): void {
  Alert.alert(
    i18n.t('sheets:reflectionActions.accountMismatchTitle'),
    i18n.t('sheets:reflectionActions.accountMismatchMessage'),
  );
}

/**
 * Whether a sign-in ended without having failed: the reader cancelled it, or
 * a newer attempt won.
 */
export function signInEndedQuietly(code: unknown): boolean {
  return code === 'access_denied' || code === 'superseded';
}

function tellSignInFailed(): void {
  showToast(i18n.t('settings:qfAccount.signInFailed'), undefined, 'error');
}

/**
 * Signs `accountId`, who is signed in, in again with `signIn`; resolves true
 * once the new session is in place, and tells the reader why otherwise.
 */
export async function renewSession(
  accountId: string,
  signIn: (options: {
    keepAccountId: string;
  }) => Promise<{profile: BayaanAuthProfile}>,
): Promise<boolean> {
  // Own an attempt without leaving the signed-in state the reader is in.
  const attempt = useBayaanAuthStore.getState().invalidateAttempt();
  try {
    const session = await signIn({keepAccountId: accountId});
    useBayaanAuthStore.getState().setAuthenticated(session.profile, attempt);
    return useBayaanAuthStore.getState().authAttempt === attempt;
  } catch (error) {
    const code = errorCode(error);
    if (code === 'account_mismatch') tellAccountMismatch();
    else if (!signInEndedQuietly(code)) tellSignInFailed();
    return false;
  }
}

interface RenewalSteps {
  /** The session stored on the device now. */
  readStored: () => Promise<BayaanOpaqueSession | null>;
  /** Signs a session out on the backend. */
  signOut: (token: string) => Promise<unknown>;
  /** Throws once a sign-out or a newer sign-in superseded this one. */
  assertCurrent: () => void;
  onSessionRenewed?: (renewal: BayaanSessionRenewal) => Promise<void>;
}

/**
 * Checks a session that came back from a sign-in meant to renew
 * `keepAccountId`'s, before it is saved. `mismatch`: it is another
 * account's, and was signed out. Else `replacedToken` is the session it
 * replaces, to be signed out once the new one is saved; null when there is
 * none (the stored one is gone, or already the same).
 */
export async function takeOverRenewedSession(
  session: BayaanOpaqueSession,
  keepAccountId: string,
  {readStored, signOut, assertCurrent, onSessionRenewed}: RenewalSteps,
): Promise<{mismatch: true} | {mismatch: false; replacedToken: string | null}> {
  const {accountId} = session.profile;
  if (accountId !== keepAccountId) {
    await signOut(session.token).catch(() => undefined);
    return {mismatch: true};
  }
  const previous = await readStored().catch(() => null);
  assertCurrent();
  if (
    !previous ||
    previous.profile.accountId !== accountId ||
    previous.token === session.token
  ) {
    return {mismatch: false, replacedToken: null};
  }
  if (onSessionRenewed) {
    // Its failure never stops the sign-in.
    await Promise.resolve()
      .then(() =>
        onSessionRenewed({
          accountId,
          previousToken: previous.token,
          token: session.token,
        }),
      )
      .catch(() => undefined);
    assertCurrent();
  }
  return {mismatch: false, replacedToken: previous.token};
}

export interface CallbackSignIn {
  /** Call once the callback answers a sign-in started on this device. */
  accept: () => void;
  /** Whether no newer sign-in or sign-out took its place. */
  isCurrent: () => boolean;
  succeed: (profile: BayaanAuthProfile) => void;
  /**
   * Puts the session back that this sign-in took over, or, when there is
   * none, reports the failure.
   */
  fail: (code: string) => Promise<void>;
}

interface CallbackSignInOptions {
  /**
   * An in-app sign-in started it: that one owns the attempt this callback
   * shares, and tells the reader itself when it fails.
   */
  inApp: boolean;
  storedSession: () => Promise<{profile: BayaanAuthProfile} | null>;
  reportFailure: (code: string, attempt: number) => void;
}

/** The auth attempt of a sign-in callback, from its link to its outcome. */
export function takeOverSignIn({
  inApp,
  storedSession,
  reportFailure,
}: CallbackSignInOptions): CallbackSignIn {
  const atStart = useBayaanAuthStore.getState();
  // Whether it superseded a session or its restore. Never after a sign-out:
  // what is still stored then is not to be signed in.
  let tookOver = atStart.status === 'initializing';
  // Whether it answers a sign-in started on this device.
  let accepted = false;
  // A cold-start callback supersedes the restore at startup.
  let attempt = tookOver ? atStart.setSigningIn() : atStart.authAttempt;
  const isCurrent = () => attempt === useBayaanAuthStore.getState().authAttempt;

  return {
    accept: () => {
      accepted = true;
      const auth = useBayaanAuthStore.getState();
      if (!inApp && isCurrent() && auth.status !== 'signing_in') {
        tookOver = auth.status === 'authenticated';
        // Only a verified pending state may supersede optimistic restore.
        attempt = auth.setSigningIn();
      }
    },
    isCurrent,
    succeed: profile =>
      useBayaanAuthStore.getState().setAuthenticated(profile, attempt),
    fail: async failure => {
      let code = failure;
      if (!inApp && code === 'account_mismatch') {
        tellAccountMismatch();
        code = 'access_denied'; // Told here, it needs no error on top.
      }
      // Often a renewal the app was restarted during (Android can kill it
      // while the browser is open).
      const stored = tookOver ? await storedSession().catch(() => null) : null;
      if (!isCurrent()) return;
      if (!stored) {
        reportFailure(code, attempt);
        return;
      }
      const auth = useBayaanAuthStore.getState();
      // Restored, not signed in: `signing_in` to `authenticated` is counted
      // as a sign-in (qfAnalytics).
      auth.setAuthenticated(stored.profile, auth.setInitializing());
      // Told only of a sign-in they started: a used or forged link that
      // opened the app is none.
      if (accepted && !signInEndedQuietly(code)) tellSignInFailed();
    },
  };
}
