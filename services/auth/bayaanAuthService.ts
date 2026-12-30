import * as WebBrowser from 'expo-web-browser';
import * as Crypto from 'expo-crypto';
import branding from '@/config/branding';
import {bayaanAuthConfig} from '@/config/bayaanAuth';
import type {BayaanOpaqueSession} from '@/types/bayaan-auth';
import {
  BayaanBffClient,
  BayaanBffError,
  parseExpiresAt,
} from './bayaanBffClient';
import {
  clearBayaanSession,
  clearPendingBayaanAuthState,
  getBayaanSession,
  getPendingBayaanAuthState,
  saveBayaanSession,
  savePendingBayaanAuthState,
  type PendingBayaanAuthState,
} from './bayaanSessionStorage';

export type BayaanAuthErrorCode =
  | 'disabled'
  | 'missing_state'
  | 'expired_state'
  | 'state_mismatch'
  | 'malformed_callback'
  | 'forbidden_callback_artifact'
  | 'access_denied'
  // Sign-out or a newer attempt cut this one short; not a user cancel.
  | 'superseded'
  | 'oauth_failed'
  | 'handoff_invalid'
  | 'network_error'
  // @ai: a sign-in meant to renew one account's session came back as
  // another account; the new session was revoked and never saved.
  | 'account_mismatch';

export class BayaanAuthError extends Error {
  constructor(
    public readonly code: BayaanAuthErrorCode,
    message: string,
    _details?: unknown,
  ) {
    super(message);
    this.name = 'BayaanAuthError';
  }
}

/** A sign-in that renewed one account's session (see signIn). */
export interface BayaanSessionRenewal {
  accountId: string;
  previousToken: string;
  token: string;
}

interface BayaanAuthServiceOptions {
  apiUrl?: string;
  enabled?: boolean;
  client?: BayaanBffClient;
  openAuthSessionAsync?: (
    url: string,
    redirectUrl: string,
    options: WebBrowser.AuthSessionOpenOptions,
  ) => Promise<unknown>;
  now?: () => number;
  urlScheme?: string;
  /**
   * Called before a renewed session of the same account replaces the stored
   * one, so state keyed by the session (the listening claim) can follow it
   * to the new token first. A failure here never stops the sign-in.
   */
  onSessionRenewed?: (renewal: BayaanSessionRenewal) => Promise<void>;
}

function parseCallback(url: string, scheme: string): URL {
  let callback: URL;
  try {
    callback = new URL(url);
  } catch {
    throw new BayaanAuthError('malformed_callback', 'Invalid auth callback');
  }
  if (
    callback.hash ||
    [
      'access_token',
      'refresh_token',
      'id_token',
      'code',
      'deviceVerifier',
    ].some(key => callback.searchParams.has(key))
  ) {
    throw new BayaanAuthError(
      'forbidden_callback_artifact',
      'Unsafe auth callback',
    );
  }
  if (
    callback.protocol !== `${scheme}:` ||
    callback.hostname !== 'oauth' ||
    callback.pathname !== '/callback'
  ) {
    throw new BayaanAuthError('malformed_callback', 'Invalid auth callback');
  }
  return callback;
}

export function createBayaanAuthService(
  options: BayaanAuthServiceOptions = {},
) {
  const apiUrl = options.apiUrl ?? bayaanAuthConfig.apiUrl;
  const enabled = options.enabled ?? Boolean(apiUrl);
  const client = options.client ?? new BayaanBffClient(apiUrl);
  const openBrowser =
    options.openAuthSessionAsync ?? WebBrowser.openAuthSessionAsync;
  const now = options.now ?? Date.now;
  const scheme = options.urlScheme ?? branding.urlScheme;
  // One epoch invalidates every asynchronous owner; one queue serializes ALL
  // SecureStore access (including reads that may delete invalid storage).
  let epoch = 0;
  let storageQueue: Promise<unknown> = Promise.resolve();
  let signInPromise: Promise<BayaanOpaqueSession> | null = null;
  let logoutPromise: Promise<void> | null = null;
  // undefined means only the initial cold-start proof may be read from disk.
  // Once consumed/cancelled, null remains authoritative even if deletion fails.
  let pending: PendingBayaanAuthState | null | undefined;
  let exchange: {
    state: string;
    epoch: number;
    promise: Promise<BayaanOpaqueSession>;
  } | null = null;

  function storage<T>(task: () => Promise<T>): Promise<T> {
    const result = storageQueue.then(task, task);
    storageQueue = result.then(
      () => undefined,
      () => undefined,
    );
    return result;
  }
  function assertCurrent(owner: number): void {
    if (owner !== epoch || logoutPromise) {
      throw new BayaanAuthError('superseded', 'Sign-in was interrupted');
    }
  }
  function authError(error: unknown): BayaanAuthError {
    if (error instanceof BayaanAuthError) return error;
    return new BayaanAuthError(
      error instanceof BayaanBffError && error.code === 'handoff_invalid'
        ? 'handoff_invalid'
        : 'network_error',
      'Sign-in failed',
    );
  }
  // A backend exchange may finish after cancellation, before it ever reaches
  // SecureStore. Revoke that token too, not just a token found during logout.
  async function exchangeSession(
    handoff: string,
    proof: PendingBayaanAuthState,
    owner: number,
  ): Promise<BayaanOpaqueSession> {
    let session: BayaanOpaqueSession | undefined;
    let saved = false;
    try {
      await storage(async () => {
        assertCurrent(owner);
        await clearPendingBayaanAuthState();
        assertCurrent(owner);
      });
      session = await client.completeAuth(
        handoff,
        proof.state,
        proof.deviceVerifier,
      );
      assertCurrent(owner);
      // @ai-start
      // Renewing one account's session must not switch accounts: the old
      // account's data would stay on the device under the new one. The
      // account comes from the stored proof, so this holds for a callback
      // handled after a cold start too.
      if (
        proof.keepAccountId !== undefined &&
        session.profile.accountId !== proof.keepAccountId
      ) {
        await client.logout(session.token).catch(() => undefined);
        throw new BayaanAuthError(
          'account_mismatch',
          'Signed in with a different account',
        );
      }
      let replacedToken: string | null = null;
      if (proof.keepAccountId !== undefined) {
        const previous = await storage(getBayaanSession).catch(() => null);
        assertCurrent(owner);
        if (
          previous &&
          previous.profile.accountId === session.profile.accountId &&
          previous.token !== session.token
        ) {
          replacedToken = previous.token;
          const renewed = options.onSessionRenewed;
          if (renewed) {
            const renewal = {
              accountId: session.profile.accountId,
              previousToken: previous.token,
              token: session.token,
            };
            await Promise.resolve()
              .then(() => renewed(renewal))
              .catch(() => undefined);
            assertCurrent(owner);
          }
        }
      }
      // @ai-end
      await storage(async () => {
        assertCurrent(owner);
        await saveBayaanSession(session!);
        saved = true;
        // @ai-start
        // The session this one replaced is no longer on the device, so sign
        // it out on the backend. Here, not in the caller: a cold start or a
        // newer attempt leaves no caller to do it. Not waited for, and a
        // failure never fails the renewal.
        if (replacedToken !== null)
          client.logout(replacedToken).catch(() => undefined);
        // @ai-end
        assertCurrent(owner);
      });
      assertCurrent(owner);
      return session;
    } catch (error) {
      if (session && !saved && owner !== epoch)
        await client.logout(session.token).catch(() => undefined);
      // Do not clear an existing authenticated session for an invalid handoff.
      throw authError(error);
    }
  }

  const service = {
    /**
     * @ai: with `keepAccountId`, a sign-in that comes back as any other
     * account fails with `account_mismatch` and changes nothing on the
     * device (renewing a session, e.g. for new scopes). Once the renewed
     * session is saved, the one it replaced is signed out on the backend.
     */
    signIn(
      signInOptions: {keepAccountId?: string} = {},
    ): Promise<BayaanOpaqueSession> {
      if (logoutPromise)
        return Promise.reject(
          new BayaanAuthError('superseded', 'Sign-in was interrupted'),
        );
      if (signInPromise) return signInPromise;
      const owner = ++epoch;
      pending = null;
      exchange = null;
      const keepAccountId = signInOptions.keepAccountId; // @ai
      const promise = Promise.resolve().then(async () => {
        try {
          if (!enabled)
            throw new BayaanAuthError('disabled', 'QF sign-in is unavailable');
          const bytes = await Crypto.getRandomBytesAsync(32);
          const deviceVerifier = Array.from(bytes, byte =>
            byte.toString(16).padStart(2, '0'),
          ).join('');
          const challenge = await Crypto.digestStringAsync(
            Crypto.CryptoDigestAlgorithm.SHA256,
            deviceVerifier,
          );
          const start = await client.startAuth(challenge);
          assertCurrent(owner);
          const expiresAt = parseExpiresAt(start.expiresAt);
          if (expiresAt === undefined)
            throw new BayaanAuthError('network_error', 'Invalid auth response');
          await storage(async () => {
            assertCurrent(owner);
            pending = {
              state: start.state,
              deviceVerifier,
              expiresAt,
              ...(keepAccountId ? {keepAccountId} : {}), // @ai
            };
            await savePendingBayaanAuthState(pending);
            assertCurrent(owner);
          });
          // iOS: a private browser session per sign-in, so QF login cookies
          // from a signed-out account are never reused.
          const result = await openBrowser(
            start.authorizationUrl,
            `${scheme}://oauth/callback`,
            {preferEphemeralSession: true},
          );
          assertCurrent(owner);
          // Android can dismiss while the router's matching exchange is active.
          const delivered = exchange as typeof exchange;
          if (delivered?.state === start.state && delivered.epoch === owner)
            return await delivered.promise;
          if (
            result &&
            typeof result === 'object' &&
            'type' in result &&
            result.type === 'success' &&
            'url' in result &&
            typeof result.url === 'string'
          ) {
            return await service.handleCallbackUrl(result.url);
          }
          const cancelled =
            result &&
            typeof result === 'object' &&
            'type' in result &&
            (result.type === 'cancel' || result.type === 'dismiss');
          throw new BayaanAuthError(
            cancelled ? 'access_denied' : 'network_error',
            cancelled ? 'Sign-in was cancelled' : 'Sign-in failed',
          );
        } catch (error) {
          if (owner === epoch) {
            pending = null;
            exchange = null;
            ++epoch; // Revoke BEFORE a possibly failing/held storage cleanup.
            await storage(clearPendingBayaanAuthState);
          }
          throw authError(error);
        } finally {
          if (signInPromise === promise) signInPromise = null;
        }
      });
      signInPromise = promise;
      return promise;
    },

    async handleCallbackUrl(
      url: string,
      onAccepted?: () => void,
    ): Promise<BayaanOpaqueSession> {
      if (!enabled)
        throw new BayaanAuthError('disabled', 'QF sign-in is unavailable');
      const owner = epoch;
      assertCurrent(owner);
      const callback = parseCallback(url, scheme);
      const state = callback.searchParams.get('state');
      if (!state)
        throw new BayaanAuthError(
          'malformed_callback',
          'Invalid auth callback',
        );
      // Only preparation is queued; returning a wrapper avoids joining network
      // exchange inside the storage queue. Dedupe is by state, never by URL.
      const prepared = await storage(async () => {
        if (exchange?.state === state && exchange.epoch === epoch)
          return exchange;
        assertCurrent(owner);
        if (pending === undefined) {
          const stored = await getPendingBayaanAuthState();
          assertCurrent(owner);
          pending = stored;
        }
        if (!pending)
          throw new BayaanAuthError('missing_state', 'Missing sign-in state');
        if (pending.state !== state)
          throw new BayaanAuthError('state_mismatch', 'Sign-in state mismatch');
        const proof = pending;
        pending = null; // Retire matched proof before any await, even on failure.
        const callbackOwner = signInPromise ? owner : ++epoch;
        onAccepted?.();
        const complete = async () => {
          if (
            proof.expiresAt <= now() ||
            callback.searchParams.has('error') ||
            !callback.searchParams.get('handoff')
          ) {
            await storage(clearPendingBayaanAuthState);
            assertCurrent(callbackOwner);
            if (proof.expiresAt <= now())
              throw new BayaanAuthError(
                'expired_state',
                'Sign-in state expired',
              );
            const denied =
              callback.searchParams.get('error') === 'access_denied';
            throw new BayaanAuthError(
              callback.searchParams.has('error')
                ? denied
                  ? 'access_denied'
                  : 'oauth_failed'
                : 'malformed_callback',
              denied ? 'Sign-in was cancelled' : 'Sign-in failed',
            );
          }
          return exchangeSession(
            callback.searchParams.get('handoff')!,
            proof,
            callbackOwner,
          );
        };
        // Start after the preparation queue entry has settled.
        exchange = {
          state,
          epoch: callbackOwner,
          promise: Promise.resolve().then(complete),
        };
        return exchange;
      });
      const session = await prepared.promise;
      assertCurrent(prepared.epoch);
      return session;
    },

    /**
     * @ai: the stored session, without asking the backend: what a sign-in
     * that failed (cancelled, expired, another account, ...) leaves in place,
     * so the reader stays signed in as before.
     */
    async storedSession(): Promise<BayaanOpaqueSession | null> {
      if (!enabled || logoutPromise) return null;
      const owner = epoch;
      const stored = await storage(getBayaanSession).catch(() => null);
      return owner === epoch && !logoutPromise ? stored : null;
    },

    async restore(
      onStored?: (session: BayaanOpaqueSession) => void,
    ): Promise<BayaanOpaqueSession | null> {
      if (!enabled || logoutPromise || signInPromise || exchange) return null;
      const owner = ++epoch;
      const current = () => owner === epoch && !logoutPromise;
      const stored = await storage(() =>
        current() ? getBayaanSession() : Promise.resolve(null),
      );
      if (!stored || !current()) return null;
      onStored?.(stored); // UI can install this unexpired account without network.
      try {
        const fresh = await client.getSession(stored.token);
        if (!current()) return null;
        const session = {...fresh, token: stored.token};
        await storage(async () => {
          if (current()) await saveBayaanSession(session);
        });
        // A matched cold-start callback queued behind a held save supersedes
        // this restore before either caller may publish its UI result.
        await storageQueue;
        return current() ? session : null;
      } catch (error) {
        if (!current()) return null;
        if (
          error instanceof BayaanBffError &&
          error.code === 'session_revoked'
        ) {
          await storage(async () => {
            if (current()) await clearBayaanSession();
          });
          return null;
        }
        return current() && stored.expiresAt > now() ? stored : null;
      }
    },

    async revokeSession(
      accountId: string,
      sessionToken: string,
      onRevoked: () => void,
    ): Promise<void> {
      const owner = epoch;
      await storage(async () => {
        if (owner !== epoch || logoutPromise) return;
        const stored = await getBayaanSession();
        if (
          owner !== epoch ||
          logoutPromise ||
          (stored !== null &&
            (stored.token !== sessionToken ||
              stored.profile.accountId !== accountId))
        )
          return;
        // A late 401 from account A must never delete account B's session or
        // publish signed-out UI over a newer sign-in. Use the existing queue.
        const revokedEpoch = ++epoch;
        pending = null;
        exchange = null;
        try {
          await clearBayaanSession();
          await clearPendingBayaanAuthState();
        } finally {
          if (epoch === revokedEpoch) onRevoked();
        }
      });
    },

    logout(): Promise<void> {
      if (logoutPromise) return logoutPromise;
      ++epoch;
      pending = null;
      signInPromise = null; // Never wait for a browser to close.
      const activeExchange = exchange;
      exchange = null;
      const promise = Promise.resolve().then(async () => {
        let firstError: unknown;
        const attempt = async (task: () => Promise<unknown>) => {
          try {
            await task();
          } catch (error) {
            firstError ??= error;
          }
        };
        try {
          await attempt(() => storage(clearPendingBayaanAuthState));
          // Cancellation makes the exchange discard/revoke its result. Drain
          // it even when pending deletion failed, before final session cleanup.
          await activeExchange?.promise.catch(() => undefined);
          await attempt(() =>
            storage(async () => {
              const stored = await getBayaanSession();
              if (stored) await client.logout(stored.token);
            }),
          );
          await attempt(() => storage(clearBayaanSession));
          await attempt(() => storage(clearPendingBayaanAuthState));
          if (firstError) throw firstError;
        } finally {
          if (logoutPromise === promise) logoutPromise = null;
        }
      });
      logoutPromise = promise;
      return promise;
    },
  };
  return service;
}

export const bayaanAuthService = createBayaanAuthService({
  apiUrl: bayaanAuthConfig.apiUrl,
  enabled: bayaanAuthConfig.qfSyncEnabled,
  // @ai-start
  // A renewal keeps the device's listening claim (qfListeningSync.ts).
  // Loaded on use: the library modules reach into the player and stores.
  onSessionRenewed: renewal => {
    const listening =
      require('@/services/library/qfListeningSync') as typeof import('@/services/library/qfListeningSync');
    return listening.carryListeningShare(
      listening.qfListeningSyncStorage,
      renewal,
    );
  },
  // @ai-end
});
