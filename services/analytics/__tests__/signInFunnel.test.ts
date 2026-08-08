/**
 * The sign-in funnel is derived from AuthContext state transitions rather than
 * from calls inside `signIn()` (see AuthTelemetry's header for why). That makes
 * the derivation the only place a bug can hide, so it is tested exhaustively
 * here as a pure function — no rendering, no mocks, no jest-env dependence.
 *
 * The success path cannot be exercised on a local device without real QF
 * credentials, so these cases ARE the primary evidence that it is correct.
 */
import {deriveSignInEvent, classifySignInFailure} from '../signInFunnel';

describe('deriveSignInEvent', () => {
  it('emits nothing on first observation — the provider boots in `loading`', () => {
    // Regression guard: without this, every cold start logs a phantom attempt
    // and the funnel's denominator is silently inflated.
    expect(deriveSignInEvent(null, 'loading', null)).toBeNull();
    expect(deriveSignInEvent(null, 'authenticated', null)).toBeNull();
    expect(deriveSignInEvent(null, 'unauthenticated', null)).toBeNull();
  });

  it('emits nothing when the status has not actually changed', () => {
    // The effect also re-runs when `lastError` changes alone.
    expect(deriveSignInEvent('loading', 'loading', null)).toBeNull();
    expect(
      deriveSignInEvent('unauthenticated', 'unauthenticated', 'boom'),
    ).toBeNull();
  });

  it('counts unauthenticated → loading as a started attempt', () => {
    expect(deriveSignInEvent('unauthenticated', 'loading', null)).toEqual({
      type: 'started',
    });
  });

  it('counts loading → authenticated as success', () => {
    expect(deriveSignInEvent('loading', 'authenticated', null)).toEqual({
      type: 'succeeded',
    });
  });

  it('counts loading → unauthenticated WITH an error as a failure', () => {
    expect(
      deriveSignInEvent(
        'loading',
        'unauthenticated',
        'State mismatch (possible CSRF)',
      ),
    ).toEqual({type: 'failed', reason: 'state-mismatch'});
  });

  it('counts loading → unauthenticated WITHOUT an error as abandonment', () => {
    // AuthContext deliberately leaves lastError null when the user dismisses
    // the OAuth browser: `if (!result.cancelled && result.error) setLastError`.
    // This is the migration's most important drop-off.
    expect(deriveSignInEvent('loading', 'unauthenticated', null)).toEqual({
      type: 'abandoned',
    });
  });

  it('ignores sign-out (authenticated → unauthenticated)', () => {
    // Would otherwise be miscounted as an abandoned sign-in.
    expect(
      deriveSignInEvent('authenticated', 'unauthenticated', null),
    ).toBeNull();
  });

  it('ignores a silent re-hydrate to authenticated', () => {
    expect(
      deriveSignInEvent('unauthenticated', 'authenticated', null),
    ).toBeNull();
  });
});

describe('classifySignInFailure', () => {
  it.each([
    ['Auth session ended without success (type=dismiss)', 'session-ended'],
    ['State mismatch (possible CSRF)', 'state-mismatch'],
    ['No code in callback', 'no-code'],
    ['access_denied: The user denied the request', 'oauth-error'],
    ['invalid_grant: bad code', 'oauth-error'],
  ] as const)('maps %s → %s', (input, expected) => {
    expect(classifySignInFailure(input)).toBe(expected);
  });

  it('falls through to `other` rather than leaking an unrecognised message', () => {
    // The whole point of the closed set: qfOAuth's line 209 path surfaces an
    // arbitrary caught exception message, which may embed a URL. It must never
    // reach analytics verbatim.
    expect(
      classifySignInFailure(
        'Network request failed: https://example/x?e=a@b.com',
      ),
    ).toBe('other');
    expect(classifySignInFailure(null)).toBe('other');
  });

  it('only ever returns members of the closed set', () => {
    const allowed = [
      'session-ended',
      'oauth-error',
      'state-mismatch',
      'no-code',
      'other',
    ];
    const samples = [
      null,
      '',
      'anything at all',
      'ACCESS_DENIED',
      'no code in callback',
      '{"weird":"json"}',
    ];
    for (const s of samples) {
      expect(allowed).toContain(classifySignInFailure(s));
    }
  });
});
