/**
 * Typed HTTP client for the QF user-data API.
 *
 * QF endpoints live at apis.quran.foundation (prod) / apis-prelive.quran.foundation
 * (dev). Auth is two custom headers — NOT Authorization: Bearer:
 *
 *   x-auth-token: <access_token>   (from services/auth getValidAccessToken)
 *   x-client-id: <client_id>       (from services/auth getQfOAuthConfig)
 *
 * On 401, retries once after refreshing the token (covers the "refresh-token
 * race" where the access token expired between getValidAccessToken() and the
 * actual fetch). Other 4xx aborts; 5xx + network errors throw QfApiError so
 * the sync queue can apply exponential-backoff retry policy.
 *
 * Pure async functions — no React, no module-level mutable state.
 *
 * Sprint 4 (S4.1).
 */

import {getValidAccessToken, getQfOAuthConfig, getQfApiBase} from '@/services/auth';

export type QfMethod = 'GET' | 'POST' | 'PUT' | 'DELETE';

export class QfApiError extends Error {
  readonly status: number;
  readonly path: string;
  readonly body: string | null;
  constructor(message: string, status: number, path: string, body: string | null) {
    super(message);
    this.name = 'QfApiError';
    this.status = status;
    this.path = path;
    this.body = body;
  }
}

export class QfAuthRequiredError extends QfApiError {
  constructor(path: string) {
    super('QF auth required (no access token available)', 401, path, null);
    this.name = 'QfAuthRequiredError';
  }
}

interface QfRequestInit {
  method: QfMethod;
  path: string;
  query?: Record<string, string | number | boolean | undefined>;
  body?: unknown;
  /** Internal — set true only by the 401-retry path to avoid infinite loops. */
  _isRetry?: boolean;
}

function buildUrl(path: string, query?: QfRequestInit['query']): string {
  const base = getQfApiBase().replace(/\/+$/, '');
  const normPath = path.startsWith('/') ? path : `/${path}`;
  if (!query) return `${base}${normPath}`;
  const params = new URLSearchParams();
  for (const [k, v] of Object.entries(query)) {
    if (v === undefined) continue;
    params.append(k, String(v));
  }
  const qs = params.toString();
  return qs ? `${base}${normPath}?${qs}` : `${base}${normPath}`;
}

async function authHeaders(): Promise<Record<string, string>> {
  const token = await getValidAccessToken();
  if (!token) {
    // Surfaces as a typed error — callers (sync queue) can choose to keep the
    // op queued until auth is restored rather than mark it failed.
    throw new QfAuthRequiredError('<no-path>');
  }
  const {clientId} = getQfOAuthConfig();
  return {
    'x-auth-token': token,
    'x-client-id': clientId,
  };
}

async function qfRequest<T>(req: QfRequestInit): Promise<T> {
  const url = buildUrl(req.path, req.query);
  const headers: Record<string, string> = {
    Accept: 'application/json',
    ...(await authHeaders()),
  };

  let bodyStr: string | undefined;
  if (req.body !== undefined && req.body !== null) {
    bodyStr = JSON.stringify(req.body);
    headers['Content-Type'] = 'application/json';
  }

  let res: Response;
  try {
    res = await fetch(url, {method: req.method, headers, body: bodyStr});
  } catch (e) {
    // Network error — let the sync queue retry with backoff.
    const msg = e instanceof Error ? e.message : 'unknown network error';
    throw new QfApiError(`Network error: ${msg}`, 0, req.path, null);
  }

  if (res.status === 401 && !req._isRetry) {
    // Force a token refresh by re-fetching getValidAccessToken (which auto-
    // refreshes when expired). If still 401 after retry, give up — likely
    // means the refresh token itself is dead.
    return qfRequest<T>({...req, _isRetry: true});
  }

  // Read the body once (for either success parsing or error context).
  const text = await res.text().catch(() => '');

  if (!res.ok) {
    throw new QfApiError(
      `QF ${req.method} ${req.path} failed (${res.status})`,
      res.status,
      req.path,
      text || null,
    );
  }

  if (!text) return undefined as T;
  try {
    return JSON.parse(text) as T;
  } catch {
    // QF endpoints sometimes return empty bodies on 204-style writes; non-JSON
    // success bodies are unexpected. Surface as typed for visibility.
    throw new QfApiError(
      `QF ${req.method} ${req.path}: response was not valid JSON`,
      res.status,
      req.path,
      text,
    );
  }
}

export function qfGet<T>(
  path: string,
  query?: QfRequestInit['query'],
): Promise<T> {
  return qfRequest<T>({method: 'GET', path, query});
}

export function qfPost<T>(path: string, body?: unknown): Promise<T> {
  return qfRequest<T>({method: 'POST', path, body});
}

export function qfPut<T>(path: string, body?: unknown): Promise<T> {
  return qfRequest<T>({method: 'PUT', path, body});
}

export function qfDelete<T = void>(path: string): Promise<T> {
  return qfRequest<T>({method: 'DELETE', path});
}

/**
 * Classifies a thrown QfApiError as retryable (transient — re-enqueue) vs
 * permanent (give up). Used by the offline sync queue.
 *
 * Retryable: 0 (network), 408, 429, 500, 502, 503, 504.
 * Auth-required (401 after retry): retryable, but the queue should pause
 * until auth is restored rather than burn attempts.
 */
export function isQfErrorRetryable(err: unknown): boolean {
  if (err instanceof QfAuthRequiredError) return true;
  if (!(err instanceof QfApiError)) return false;
  const s = err.status;
  return s === 0 || s === 408 || s === 429 || (s >= 500 && s <= 599);
}
