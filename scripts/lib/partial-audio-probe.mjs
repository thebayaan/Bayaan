// @ai-start
/**
 * The probe logic of scripts/audit-partial-audio-paths.mjs (TECH_DEBT #224).
 *
 * The audit sends a HEAD request for the audio file of each partial
 * recitation, at two keys, and puts the row in a bucket. The first version
 * sent 20 requests at once. The CDN answered 429, and the script read each
 * 429 as "the file is absent". On 2026-09-23 it reported `suffixedOnly: 0` and
 * `neither: 215`, when the true state was `suffixedOnly: 2` and
 * `neither: 0`. That is a false all-clear, and the audit is the trigger gate
 * for TECH_DEBT #70.
 *
 * The rule of this module: a status that does not show whether the file
 * exists is UNKNOWN. It is never "absent". A row with an UNKNOWN probe is an
 * UNKNOWN row, and the audit exits non-zero while one row stays UNKNOWN.
 *
 * Statuses:
 *   - 2xx                       the file is present
 *   - 404, 410                  the file is absent
 *   - 429, 5xx, 408, 425, or a
 *     network error or timeout  not a clear answer: retry, then UNKNOWN
 *   - any other status          not a clear answer: UNKNOWN, no retry
 *
 * This module has no side effects. `fetch` and `sleep` are parameters, so the
 * tests need no network.
 */
/* global AbortSignal -- the Node 18+ global, for the time limit of each request */

/** Requests at one time. The CDN answers 429 above about 5 requests per second. */
export const CONCURRENCY = 4;
/** Wait after each row in a worker, in ms. */
export const PACE_MS = 250;
/** Tries for one URL, the first try included. */
export const MAX_TRIES = 4;
/** Wait after the first failed try, in ms. It doubles after each failed try. */
export const RETRY_BASE_MS = 1000;
/** The longest wait between two tries, in ms. It also limits Retry-After. */
export const MAX_RETRY_DELAY_MS = 60_000;
/** Time limit of one request, in ms. */
export const PROBE_TIMEOUT_MS = 30_000;

/** The result buckets of a row. */
export const BUCKETS = [
  'bothExist',
  'unsuffixedOnly',
  'suffixedOnly',
  'neither',
  'unknown',
];

const defaultSleep = ms => new Promise(resolve => setTimeout(resolve, ms));

/**
 * What an HTTP status says about the file.
 * @param {number} status the HTTP status, or 0 for a network error
 * @returns {'present' | 'absent' | 'retry' | 'unknown'} `retry` means a new
 *   try can give a clear answer. `unknown` means that it cannot.
 */
export function classifyStatus(status) {
  if (status >= 200 && status < 300) return 'present';
  if (status === 404 || status === 410) return 'absent';
  if (
    status === 0 ||
    status === 408 ||
    status === 425 ||
    status === 429 ||
    status >= 500
  ) {
    return 'retry';
  }
  return 'unknown';
}

/**
 * The wait in ms that a Retry-After header asks for.
 * @param {string | null | undefined} value the header: seconds, or an HTTP date
 * @param {number} [nowMs] the time now, for an HTTP date
 * @returns {number | null} null when the header is missing or not valid
 */
export function parseRetryAfter(value, nowMs = Date.now()) {
  if (value === null || value === undefined) return null;
  const text = String(value).trim();
  if (text === '') return null;
  if (/^\d+$/.test(text)) return Number(text) * 1000;
  const at = Date.parse(text);
  if (Number.isNaN(at)) return null;
  return Math.max(0, at - nowMs);
}

/**
 * The wait in ms before the next try. Retry-After wins when it is valid.
 * Without it, the wait doubles: `baseMs`, 2 x `baseMs`, 4 x `baseMs`. The
 * result never exceeds `maxMs`.
 * @param {object} options
 * @param {number} options.attempt the number of the try that failed, from 1
 * @param {string | null} [options.retryAfter] the Retry-After header
 * @param {number} [options.nowMs] the time now, for an HTTP date
 * @param {number} [options.baseMs]
 * @param {number} [options.maxMs]
 */
export function retryDelayMs({
  attempt,
  retryAfter = null,
  nowMs = Date.now(),
  baseMs = RETRY_BASE_MS,
  maxMs = MAX_RETRY_DELAY_MS,
}) {
  const asked = parseRetryAfter(retryAfter, nowMs);
  const delay = asked !== null ? asked : baseMs * 2 ** (attempt - 1);
  return Math.min(delay, maxMs);
}

/**
 * HEAD one URL. Retry while the answer is 429, 5xx, 408, 425 or a network
 * error, with a wait that doubles and honours Retry-After.
 * @param {string} url
 * @param {object} [options]
 * @param {typeof fetch} [options.fetchImpl] a fake in tests
 * @param {(ms: number) => Promise<void>} [options.sleep] a fake in tests
 * @param {() => number} [options.now]
 * @param {number} [options.maxTries]
 * @param {number} [options.baseMs]
 * @param {number} [options.maxDelayMs]
 * @param {number} [options.timeoutMs]
 * @returns {Promise<{state: 'present' | 'absent' | 'unknown', status: number, tries: number}>}
 *   `status` is the last HTTP status, or 0 for a network error. `state` is
 *   `unknown` when no clear answer came in `maxTries` tries.
 */
export async function probeWithRetry(
  url,
  {
    fetchImpl = fetch,
    sleep = defaultSleep,
    now = Date.now,
    maxTries = MAX_TRIES,
    baseMs = RETRY_BASE_MS,
    maxDelayMs = MAX_RETRY_DELAY_MS,
    timeoutMs = PROBE_TIMEOUT_MS,
  } = {},
) {
  let status = 0;
  for (let attempt = 1; attempt <= maxTries; attempt++) {
    let retryAfter = null;
    try {
      const res = await fetchImpl(url, {
        method: 'HEAD',
        signal: AbortSignal.timeout(timeoutMs),
      });
      status = res.status;
      retryAfter = res.headers?.get?.('retry-after') ?? null;
    } catch {
      status = 0;
    }
    const kind = classifyStatus(status);
    if (kind === 'present' || kind === 'absent') {
      return {state: kind, status, tries: attempt};
    }
    if (kind === 'unknown') return {state: 'unknown', status, tries: attempt};
    if (attempt < maxTries) {
      await sleep(
        retryDelayMs({
          attempt,
          retryAfter,
          nowMs: now(),
          baseMs,
          maxMs: maxDelayMs,
        }),
      );
    }
  }
  return {state: 'unknown', status, tries: maxTries};
}

/**
 * The bucket of a row, from the state of its two probes.
 *
 * A row is `unknown` when one probe is not clear. That holds even when the
 * other probe finds a file: `bothExist` and `unsuffixedOnly` differ in the
 * probe that is not clear, and `suffixedOnly` is the bucket that TECH_DEBT
 * #70 waits for.
 * @param {'present' | 'absent' | 'unknown'} unsuffixed the legacy key
 * @param {'present' | 'absent' | 'unknown'} suffixed the key with the range
 * @returns {'bothExist' | 'unsuffixedOnly' | 'suffixedOnly' | 'neither' | 'unknown'}
 */
export function classifyRow(unsuffixed, suffixed) {
  const clear = state => state === 'present' || state === 'absent';
  if (!clear(unsuffixed) || !clear(suffixed)) return 'unknown';
  if (unsuffixed === 'present' && suffixed === 'present') return 'bothExist';
  if (unsuffixed === 'present') return 'unsuffixedOnly';
  if (suffixed === 'present') return 'suffixedOnly';
  return 'neither';
}

/** The two keys of a partial row: the legacy key and the key with the range. */
export function rowUrls(row) {
  const surah = String(row.surah).padStart(3, '0');
  return {
    unsuffixed: `${row.server}/${surah}.mp3`,
    suffixed: `${row.server}/${surah}-${row.range.from}-${row.range.to}.mp3`,
  };
}

/**
 * Probe both keys of one row.
 * @param {object} row a partial row: server, surah, range
 * @param {(url: string) => Promise<{state: string, status: number}>} probe
 */
export async function probeRow(row, probe = probeWithRetry) {
  const urls = rowUrls(row);
  const u = await probe(urls.unsuffixed);
  const s = await probe(urls.suffixed);
  return {
    bucket: classifyRow(u.state, s.state),
    row: {...row, statusUnsuffixed: u.status, statusSuffixed: s.status},
  };
}

/**
 * Probe all rows with a small pool of workers.
 * @param {object[]} rows the partial rows
 * @param {object} [options]
 * @param {(url: string) => Promise<{state: string, status: number}>} [options.probe]
 * @param {number} [options.concurrency] workers at one time
 * @param {number} [options.paceMs] wait after each row in a worker
 * @param {(ms: number) => Promise<void>} [options.sleep]
 * @returns {Promise<Record<string, object[]>>} the rows in each bucket
 */
export async function auditRows(
  rows,
  {
    probe = probeWithRetry,
    concurrency = CONCURRENCY,
    paceMs = PACE_MS,
    sleep = defaultSleep,
  } = {},
) {
  const results = Object.fromEntries(BUCKETS.map(b => [b, []]));
  let next = 0;
  const worker = async () => {
    while (next < rows.length) {
      const {bucket, row} = await probeRow(rows[next++], probe);
      results[bucket].push(row);
      if (paceMs > 0) await sleep(paceMs);
    }
  };
  await Promise.all(Array.from({length: concurrency}, worker));
  return results;
}

/**
 * The exit code of the audit, from the bucket counts.
 *   0  no row is broken, and no row is UNKNOWN
 *   1  one row or more is broken (`neither`)
 *   3  no row is broken, but one row or more is UNKNOWN: the audit is not
 *      complete, and a clean result is not shown
 * (Exit code 2 is for a catalog that cannot be read. The script sets it.)
 * @param {{neither: number, unknown: number}} counts
 */
export function exitCodeFor({neither, unknown}) {
  if (neither > 0) return 1;
  if (unknown > 0) return 3;
  return 0;
}
// @ai-end
