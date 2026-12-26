// @ai-generated
/**
 * Sends one batch to Bayaan's relay, `POST {api}/v1/qf/events` (contract:
 * bayaan-backend docs/qf-analytics.md). The relay adds user_id (from the
 * Bayaan QF session), geo_country, clock_offset_ms and the device fields,
 * and forwards the events to QF. The app holds no QF credentials and never
 * calls QF.
 *
 * One credential per request in `Authorization: Bearer`: the Bayaan QF
 * session for events that happened while signed in, else the Bayaan API key.
 */
import {
  type BoundedFetch,
  boundedJsonRequest,
  boundedRequest,
} from '@/services/network/boundedHttp';
import type {QfEnvelope} from './qfEventQueue';

const TIMEOUT_MS = 10_000;
const MAX_RESPONSE_BYTES = 64 * 1024;
const MAX_RETRY_AFTER_MS = 60 * 60_000;
/** The relay's request limit. */
export const MAX_REQUEST_BYTES = 512 * 1024;

export interface QfEventsRequestBody {
  /** Device time when the request was sent, ms since the epoch. */
  sent_at: number;
  events: QfEnvelope[];
}

export interface QfRejectedEvent {
  index: number;
  field: string;
  code: string;
}

export type QfSendOutcome =
  /** 202: the relay stored the valid events and named the invalid ones. */
  | {kind: 'accepted'; rejected: QfRejectedEvent[]}
  /** 404: analytics is off on this server. */
  | {kind: 'disabled'}
  /** 401/403: the credential was refused (an expired session, a bad key). */
  | {kind: 'unauthorized'}
  /** 413: too large; send fewer events per request. */
  | {kind: 'too_large'}
  /**
   * 400 or another 4xx: the relay will refuse this request again. `field`
   * names the bad envelope field of a 400 (`body`, `sent_at`, `events`).
   */
  | {kind: 'invalid'; status: number; field?: string}
  /** 408, 429, 5xx, timeout or network: keep the events, back off. */
  | {kind: 'retry'; retryAfterMs?: number};

/**
 * `POST /v1/qf/events/opt-out`: drop the events the relay has not delivered
 * yet. With the session, `{}` purges that account's events; with the API
 * key, a guest names the device ID and the event IDs it sent.
 */
export type QfOptOutBody =
  | Record<string, never>
  | {anonymous_id: string; event_ids: string[]};

/** done: 204 (also when nothing matched). retry: transient. failed: final. */
export type QfOptOutOutcome = 'done' | 'retry' | 'failed';

export interface QfTransport {
  /** `credential`: the Bayaan QF session token, or the Bayaan API key. */
  send(
    body: QfEventsRequestBody,
    credential: string,
    signal?: AbortSignal,
  ): Promise<QfSendOutcome>;
  optOut(body: QfOptOutBody, credential: string): Promise<QfOptOutOutcome>;
}

function expoFetch(input: string, init?: RequestInit): Promise<Response> {
  const module = require('expo/fetch') as {fetch: BoundedFetch};
  return module.fetch(input, init);
}

export function eventsUrl(apiUrl: string): string {
  return new URL('/v1/qf/events', `${apiUrl.replace(/\/+$/, '')}/`).toString();
}

export function optOutUrl(apiUrl: string): string {
  return `${eventsUrl(apiUrl)}/opt-out`;
}

function retryAfterMs(response: Response): number | undefined {
  const raw = response.headers.get('retry-after');
  if (!raw) return undefined;
  const seconds = /^\d+$/.test(raw) ? Number(raw) : NaN;
  const delay = Number.isFinite(seconds)
    ? seconds * 1000
    : Date.parse(raw) - Date.now();
  return Number.isFinite(delay) && delay >= 0
    ? Math.min(delay, MAX_RETRY_AFTER_MS)
    : undefined;
}

function errorField(body: unknown): string | undefined {
  if (!body || typeof body !== 'object') return undefined;
  const error = (body as {error?: unknown}).error;
  if (!error || typeof error !== 'object') return undefined;
  const field = (error as {field?: unknown}).field;
  return typeof field === 'string' && /^[a-z_.]{1,64}$/.test(field)
    ? field
    : undefined;
}

function parseRejected(body: unknown): QfRejectedEvent[] {
  if (!body || typeof body !== 'object') return [];
  const rejected = (body as {rejected?: unknown}).rejected;
  if (!Array.isArray(rejected)) return [];
  return rejected.filter(
    (item): item is QfRejectedEvent =>
      !!item &&
      typeof item === 'object' &&
      Number.isInteger((item as QfRejectedEvent).index) &&
      typeof (item as QfRejectedEvent).field === 'string' &&
      typeof (item as QfRejectedEvent).code === 'string',
  );
}

export function createQfTransport(options: {
  apiUrl: string;
  /**
   * `X-Bayaan-Device`: `ios` or `android`, optionally with `/mobile` or
   * `/tablet`. The relay derives the device properties from it.
   */
  getDevice?: () => string | undefined;
  fetchImpl?: BoundedFetch;
  timeoutMs?: number;
}): QfTransport {
  const fetchImpl = options.fetchImpl ?? expoFetch;
  const url = eventsUrl(options.apiUrl);

  function headersFor(credential: string): Record<string, string> {
    const headers: Record<string, string> = {
      Accept: 'application/json',
      'Content-Type': 'application/json',
      Authorization: `Bearer ${credential}`,
    };
    const device = options.getDevice?.();
    if (device) headers['X-Bayaan-Device'] = device;
    return headers;
  }

  return {
    async send(body, credential, signal) {
      const headers = headersFor(credential);
      let response: Response;
      let responseBody: unknown | null;
      try {
        ({response, body: responseBody} = await boundedJsonRequest(
          fetchImpl,
          url,
          {method: 'POST', headers, body: JSON.stringify(body), signal},
          {
            timeoutMs: options.timeoutMs ?? TIMEOUT_MS,
            maxResponseBytes: MAX_RESPONSE_BYTES,
            readErrorBodyStatus: 400,
          },
        ));
      } catch {
        // Timeout, network, or a 2xx whose body can't be read (the relay may
        // have stored it). Resending is safe: the relay de-duplicates by
        // event_id.
        return {kind: 'retry'};
      }
      const {status} = response;
      if (status >= 200 && status < 300) {
        return {kind: 'accepted', rejected: parseRejected(responseBody)};
      }
      if (status === 404) return {kind: 'disabled'};
      if (status === 401 || status === 403) return {kind: 'unauthorized'};
      if (status === 413) return {kind: 'too_large'};
      if (status === 408 || status === 429 || status >= 500) {
        return {kind: 'retry', retryAfterMs: retryAfterMs(response)};
      }
      const field = status === 400 ? errorField(responseBody) : undefined;
      return {kind: 'invalid', status, ...(field ? {field} : {})};
    },

    async optOut(body, credential) {
      let status: number;
      try {
        const response = await boundedRequest(
          fetchImpl,
          optOutUrl(options.apiUrl),
          {
            method: 'POST',
            headers: headersFor(credential),
            body: JSON.stringify(body),
          },
          options.timeoutMs ?? TIMEOUT_MS,
        );
        status = response.status;
        // 204 has no body; an error body is never read.
        void response.body?.cancel().catch(() => undefined);
      } catch {
        return 'retry';
      }
      if (status >= 200 && status < 300) return 'done';
      if (status === 408 || status === 429 || status >= 500) return 'retry';
      return 'failed';
    },
  };
}
