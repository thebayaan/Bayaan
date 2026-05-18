/**
 * QF OAuth2 + user-data API configuration.
 *
 * Reads from EXPO_PUBLIC_QF_* env vars; falls back to the public dev (prelive)
 * client id for development. The default client id is committed to source — it
 * is a public client (PKCE replaces client_secret; no secret is ever used or
 * committed).
 *
 * To switch environments:
 *   - Set EXPO_PUBLIC_QF_ENV=production in .env.local for prod builds.
 *   - Set EXPO_PUBLIC_QF_CLIENT_ID=<prod-id> once fresh creds are obtained
 *     from developers@quran.com (Sprint 5).
 *
 * Source for endpoints: archived api-v2 qf.config.ts (quran-core Sprint 10).
 * Auth server: Ory Hydra at oauth2.quran.foundation / prelive-oauth2.quran.foundation.
 * API base: apis.quran.foundation / apis-prelive.quran.foundation.
 */

export type QfEnv = 'prelive' | 'production';

const ENV_CONFIG: Record<QfEnv, {authBaseUrl: string; apiBaseUrl: string}> = {
  prelive: {
    authBaseUrl: 'https://prelive-oauth2.quran.foundation',
    apiBaseUrl: 'https://apis-prelive.quran.foundation',
  },
  production: {
    authBaseUrl: 'https://oauth2.quran.foundation',
    apiBaseUrl: 'https://apis.quran.foundation',
  },
};

/**
 * Public dev client id from the archived api-v2 QF integration.
 * Safe to commit — PKCE replaces client_secret; no secret is needed.
 * Sprint 5: replace with fresh production credentials.
 */
const DEFAULT_CLIENT_ID = '184475da-e69c-460b-97f1-843c2fc86d26';

/**
 * Callback scheme registered with the QF dev OAuth client.
 * Must match the redirect URI registered at auth.quran.foundation.
 * Sprint 5: replace with 'qariah:/quranoauth2redirect' once prod creds
 * register a qariah:// redirect.
 */
const DEFAULT_REDIRECT_URI = 'com.qariah.app:/quranoauth2redirect';

/**
 * OAuth2 scopes needed for user-data sync.
 *
 * Per QF user-APIs quickstart, scopes are bare resource names — `preference`,
 * `reading_session`, etc. — not the dotted child names listed on the scopes
 * reference page (those describe permissions a parent scope grants, not
 * requestable strings; requesting `preference.read` returns
 * `invalid_scope: ... not allowed to request scope 'preference.read'`).
 *
 * Sprint 5 S5.1 finding: the original list (Sprint 4) omitted `preference`
 * entirely, so /preferences calls 403'd post-auth even though sign-in succeeded.
 *
 * Source: https://api-docs.quran.foundation/docs/tutorials/oidc/user-apis-quickstart/
 */
const DEFAULT_SCOPES = [
  'openid',
  'offline_access',
  'user',
  'preference',
  'reading_session',
  'collection',
  'bookmark',
  'goal',
  'streak',
  // Sprint 18 — local notes + QF Notes sync + publish-to-QuranReflect.
  // Per S5.1 standing rule, request the bare parent scope (`note`), not
  // dotted children. `note` grants read/create/update/delete/publish.
  'note',
  // Sprint 18 — required for the unpublish flow. Unpublishing a note is
  // implemented as DELETE /v1/posts/{postId} on the quranReflect service
  // (per the QF SDK operation catalog: `quranReflect.v1.posts.delete`).
  // Bare parent scope is `post` for the same reason as above.
  'post',
];

export interface QfOAuthConfig {
  env: QfEnv;
  clientId: string;
  /**
   * QF dev OAuth client `184475da-...` is registered as a CONFIDENTIAL client
   * at Hydra — token exchange + refresh require `client_secret` in addition to
   * PKCE. Pure-PKCE-without-secret returns `invalid_client` (401). Set
   * `EXPO_PUBLIC_QF_CLIENT_SECRET` to enable confidential-client auth. Leave
   * empty for public-client OAuth (when prod creds register a public client).
   * Sprint 5 (S5.1) finding — verified end-to-end on iOS sim against prelive.
   */
  clientSecret: string | null;
  redirectUri: string;
  scopes: string[];
  endpoints: {
    /** Ory Hydra authorization endpoint. */
    authorize: string;
    /** Ory Hydra token endpoint (code exchange + refresh). */
    token: string;
  };
}

export function getQfOAuthConfig(): QfOAuthConfig {
  const envRaw = process.env.EXPO_PUBLIC_QF_ENV;
  const env: QfEnv = envRaw === 'production' ? 'production' : 'prelive';
  const envCfg = ENV_CONFIG[env];

  const clientId = process.env.EXPO_PUBLIC_QF_CLIENT_ID || DEFAULT_CLIENT_ID;
  const clientSecret = process.env.EXPO_PUBLIC_QF_CLIENT_SECRET || null;
  const redirectUri = process.env.EXPO_PUBLIC_QF_REDIRECT_URI || DEFAULT_REDIRECT_URI;

  return {
    env,
    clientId,
    clientSecret,
    redirectUri,
    scopes: DEFAULT_SCOPES,
    endpoints: {
      authorize: `${envCfg.authBaseUrl}/oauth2/auth`,
      token: `${envCfg.authBaseUrl}/oauth2/token`,
    },
  };
}

/**
 * Base URL for QF user-data API requests.
 * Used by services/userState/ HTTP wrappers.
 * Headers required: x-auth-token (access token), x-client-id (client id).
 */
export function getQfApiBase(): string {
  const envRaw = process.env.EXPO_PUBLIC_QF_ENV;
  const env: QfEnv = envRaw === 'production' ? 'production' : 'prelive';
  return ENV_CONFIG[env].apiBaseUrl;
}
