/**
 * AuthContext — single source of truth for sign-in state across the app.
 *
 * Wraps the imperative qfOAuth.ts functions in a React Context that exposes:
 *   - status: 'loading' | 'unauthenticated' | 'authenticated'
 *   - signIn(): triggers the QF OAuth flow, updates status on success
 *   - signOut(): clears stored tokens and the account's local data (M4)
 *
 * On mount, hydrates from SecureStore so a returning user is logged in
 * silently (without re-entering credentials). After mount, it follows the
 * token-refresh events from qfOAuth.ts (M1, TECH_DEBT #244). // @ai
 *
 * Components consume via the useAuth() hook.
 */

import React, {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
} from 'react';
import * as Auth from './qfOAuth';

export type AuthStatus = 'loading' | 'unauthenticated' | 'authenticated';

export interface AuthContextValue {
  status: AuthStatus;
  /** Last error from signIn(), cleared on next attempt. Null when no error. */
  lastError: string | null;
  /**
   * M1 (TECH_DEBT #244) — true when the last token refresh failed with a
   * server error, a 429 or a network error. The tokens are kept and `status`
   * stays 'authenticated'; the next QF call tries the refresh again. // @ai
   */
  tokenRefreshFailed: boolean;
  signIn: () => Promise<void>;
  signOut: () => Promise<void>;
}

const Ctx = createContext<AuthContextValue | undefined>(undefined);

export function AuthProvider({children}: {children: React.ReactNode}) {
  const [status, setStatus] = useState<AuthStatus>('loading');
  const [lastError, setLastError] = useState<string | null>(null);
  const [tokenRefreshFailed, setTokenRefreshFailed] = useState(false); // @ai

  // Hydrate on mount.
  useEffect(() => {
    let cancelled = false;
    Auth.isSignedIn().then(signed => {
      if (cancelled) return;
      setStatus(signed ? 'authenticated' : 'unauthenticated');
    });
    return () => {
      cancelled = true;
    };
  }, []);

  // @ai-start
  // M1 (TECH_DEBT #244) — follow the token refresh after mount. Before this,
  // a refresh that cleared the tokens left the status at 'authenticated'.
  useEffect(
    () =>
      Auth.subscribeAuthEvents(event => {
        if (event.type === 'session-expired') {
          setTokenRefreshFailed(false);
          // While a sign-in or the mount check runs ('loading'), that flow
          // sets the status.
          setStatus(prev => (prev === 'loading' ? prev : 'unauthenticated'));
        } else if (event.type === 'refresh-failed') {
          setTokenRefreshFailed(true);
        } else {
          setTokenRefreshFailed(false);
        }
      }),
    [],
  );
  // @ai-end

  const signIn = useCallback(async () => {
    if (__DEV__) console.log('[auth-trace] signIn:start');
    setLastError(null);
    setTokenRefreshFailed(false); // @ai
    setStatus('loading');
    const result = await Auth.signIn();
    if (__DEV__)
      console.log('[auth-trace] signIn:result', {
        ok: result.ok,
        cancelled: result.cancelled,
        error: result.error,
      });
    if (result.ok) {
      setStatus('authenticated');
      if (__DEV__) console.log('[auth-trace] signIn:status=authenticated');
    } else {
      setStatus('unauthenticated');
      // Cancellation is not an error from the user's perspective.
      if (!result.cancelled && result.error) setLastError(result.error);
      if (__DEV__) console.log('[auth-trace] signIn:status=unauthenticated');
    }
  }, []);

  const signOut = useCallback(async () => {
    await Auth.signOut();
    // Sprint 13 (TECH_DEBT #51) — drop the QF /userinfo cache so the next
    // sign-in re-fetches cleanly without leaking the previous user's email.
    const {clearQfUserInfoCache} =
      await import('@/services/userState/qfUserInfo');
    clearQfUserInfoCache();
    // @ai-start
    // M4 (TECH_DEBT #244) — remove the account's queued writes, QF-linked
    // notes and restore flags, so the next account on the device does not
    // get them. The cleanup reports its own failures to Sentry; the catch
    // keeps the sign-out going if the module cannot load.
    try {
      const {clearAccountDataOnSignOut} =
        await import('@/services/userState/accountCleanup');
      await clearAccountDataOnSignOut();
    } catch (e) {
      if (__DEV__) console.warn('[auth-trace] signOut:cleanup-failed', e);
    }
    // @ai-end
    setTokenRefreshFailed(false); // @ai
    setStatus('unauthenticated');
    setLastError(null);
  }, []);

  const value = useMemo<AuthContextValue>(
    () => ({status, lastError, tokenRefreshFailed, signIn, signOut}),
    [status, lastError, tokenRefreshFailed, signIn, signOut],
  );

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useAuth(): AuthContextValue {
  const ctx = useContext(Ctx);
  if (!ctx) throw new Error('useAuth() must be used inside <AuthProvider>');
  return ctx;
}
