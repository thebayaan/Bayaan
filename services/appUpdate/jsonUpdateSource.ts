// @ai-generated
// Qariah (Sprint 55): an `UpdateSource` (RFC-025) that reads the `update` field of a small JSON document:
//
//   {"update": {"ios": {"recommended": 3774}, "android": {"recommended": 4924}}}
//
// The document can be a file of its own, or any JSON that the app already
// polls (other fields are ignored). The publisher sets
// `update.<platform>.recommended` only when a production rollout of that
// platform reaches 100%, so the app never asks a person to update to a build
// that the store does not give them yet.
//
// One small GET, no cache. No URL, no `update` field, or any failure: `null`
// (no update).
import type {UpdateInfo, UpdateSource} from '@/services/updateCheck';

export const UPDATE_SOURCE_TIMEOUT_MS = 5_000;

export interface JsonUpdateSourceOptions {
  /** The document URL, or a function that gives it on each call. */
  url: string | null | undefined | (() => string | null | undefined);
  fetchFn?: typeof fetch;
  timeoutMs?: number;
}

export function createJsonUpdateSource(
  options: JsonUpdateSourceOptions,
): UpdateSource {
  return async (): Promise<UpdateInfo | null> => {
    const url = typeof options.url === 'function' ? options.url() : options.url;
    if (!url) return null;
    const controller = new AbortController();
    const timer = setTimeout(
      () => controller.abort(),
      options.timeoutMs ?? UPDATE_SOURCE_TIMEOUT_MS,
    );
    try {
      const res = await (options.fetchFn ?? fetch)(url, {
        cache: 'no-store',
        signal: controller.signal,
      });
      if (!res.ok) return null;
      const body = (await res.json()) as {update?: unknown} | null;
      const update = body?.update;
      // `checkForUpdate` (services/updateCheck.ts) checks each value.
      return update && typeof update === 'object' && !Array.isArray(update)
        ? (update as UpdateInfo)
        : null;
    } catch {
      return null;
    } finally {
      clearTimeout(timer);
    }
  };
}
