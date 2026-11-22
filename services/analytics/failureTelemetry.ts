// @ai
// services/analytics/failureTelemetry.ts
// --------------------------------------
// Why a play or a download did not work. Report-only: nothing here changes
// what the player or the download does, and every entry point catches its own
// errors.
//
//   play_requested    the user (or the queue) asked for audio
//   playback_failed   a load of that audio failed or timed out
//   download_failed   a surah download ended in an error
//   download_stalled  a download received no byte in DOWNLOAD_STALL_MS
//
// PRIVACY: an event carries the host of a URL, never the URL (a signed URL
// holds a token in its query). Error text goes through scrubErrorText(),
// which cuts every URL to its scheme and host and every file path to its
// file name. No user id and no free text from the user.
//
// VOLUME: each event has a per-process cap. A queue of failing tracks or a
// failing "download all" stops at the cap instead of flooding the project.
// play_requested and playback_failed carry `play_seq`, a per-process count of
// play requests that continues past the cap, so the failure rate per play is
// correct in a long session too.

import {analyticsService} from './AnalyticsService';
import type {AudioSourceKind, PlaybackFailedProps} from './events';
import {useNetworkStore} from '@/store/networkStore';

/** Per-process caps. */
export const FAILURE_TELEMETRY_CAPS = {
  playRequested: 500,
  playbackFailed: 20,
  downloadFailed: 20,
  downloadStalled: 5,
  probe: 3,
} as const;

/** A download with no byte after this long sends download_stalled once. */
export const DOWNLOAD_STALL_MS = 30000;

/** The HEAD probe gives up after this long. */
export const PROBE_TIMEOUT_MS = 4000;

/**
 * The failure stages that can have an HTTP cause, so only these send the HEAD
 * probe. no_player, late_error, load_threw and play_threw do not use the cap.
 */
const PROBE_STAGES: ReadonlySet<PlaybackFailedProps['stage']> = new Set([
  'load_error',
  'load_timeout',
]);

const MAX_ERROR_TEXT = 200;

type CapKey = keyof typeof FAILURE_TELEMETRY_CAPS;
const spent: Record<CapKey, number> = {
  playRequested: 0,
  playbackFailed: 0,
  downloadFailed: 0,
  downloadStalled: 0,
  probe: 0,
};

/** The play requests in this process, also the ones past the cap. */
let playSeq = 0;

function spend(key: CapKey): boolean {
  if (spent[key] >= FAILURE_TELEMETRY_CAPS[key]) return false;
  spent[key] += 1;
  return true;
}

/** The track that a URL plays, as far as the caller knows it. */
export interface FailureTrackInfo {
  reciterId: string | null;
  rewayahId: string | null;
  surahId: number | null;
  isUserUpload: boolean;
}

type TrackLookup = (url: string) => FailureTrackInfo | null;
let trackLookup: TrackLookup | null = null;

/**
 * The player store registers how to find the track for a URL, so that a
 * failure in the audio service (which knows only the URL) names the track.
 */
export function setFailureTrackLookup(lookup: TrackLookup | null): void {
  trackLookup = lookup;
}

function trackFor(url: string): FailureTrackInfo {
  try {
    const found = trackLookup?.(url);
    if (found) return found;
  } catch {
    // fall through to the empty track
  }
  return {reciterId: null, rewayahId: null, surahId: null, isUserUpload: false};
}

/** True when the device says it is online. Unknown counts as online. */
function networkOnline(): boolean {
  try {
    return useNetworkStore.getState().isOnline !== false;
  } catch {
    return true;
  }
}

/** A file on the device, or a stream from a server. */
export function sourceKind(url: string): AudioSourceKind {
  return url.startsWith('file://') || url.startsWith('/')
    ? 'local_file'
    : 'stream';
}

/** The host of `url` only: 'local' for a file, 'unknown' when there is none. */
export function urlHost(url: string | null | undefined): string {
  if (!url) return 'unknown';
  if (sourceKind(url) === 'local_file') return 'local';
  const match = /^[a-z][a-z0-9+.-]*:\/\/([^/?#@]*@)?([^/?#:]+)/i.exec(url);
  return match ? match[2].toLowerCase() : 'unknown';
}

/**
 * Error text that is safe to send: every URL becomes `scheme://host`, every
 * absolute file path becomes its file name, and the text is at most 200
 * characters.
 */
export function scrubErrorText(text: unknown): string | null {
  if (text === null || text === undefined) return null;
  const raw = typeof text === 'string' ? text : String(text);
  if (raw.length === 0) return null;
  const scrubbed = raw
    .replace(/\bfile:\/\/\S*/gi, match => `file://${fileName(match)}`)
    .replace(
      /\b([a-z][a-z0-9+.-]*):\/\/([^/\s?#@]*@)?([^/\s?#:]+)[^\s"')]*/gi,
      (_m, scheme: string, _auth: string | undefined, host: string) =>
        `${scheme}://${host}`,
    )
    .replace(
      /(^|[\s"'(])(\/[^\s"')]+)/g,
      (_m, lead: string, path: string) => `${lead}${fileName(path)}`,
    )
    .replace(/\s+/g, ' ')
    .trim();
  return scrubbed.length > MAX_ERROR_TEXT
    ? scrubbed.slice(0, MAX_ERROR_TEXT)
    : scrubbed;
}

function fileName(path: string): string {
  const clean = path.replace(/[?#].*$/, '');
  return clean.split('/').filter(Boolean).pop() ?? '';
}

/** An HTTP status in error text ("HTTP 403", "Response code: 429", "status 404"). */
export function httpStatusFromText(text: string | null): number | null {
  if (!text) return null;
  const match =
    /(?:\bHTTP(?:\/\d(?:\.\d)?)?|response code|status(?: code)?)[\s:=]*([1-5]\d\d)\b/i.exec(
      text,
    );
  return match ? Number(match[1]) : null;
}

/** The parts of a thrown value that are safe to send. */
export function errorParts(error: unknown): {
  message: string | null;
  code: string | null;
  domain: string | null;
} {
  if (error === null || error === undefined) {
    return {message: null, code: null, domain: null};
  }
  if (typeof error === 'string') {
    return {message: scrubErrorText(error), code: null, domain: null};
  }
  const e = error as {message?: unknown; code?: unknown; domain?: unknown};
  const asText = (v: unknown): string | null =>
    typeof v === 'string' || typeof v === 'number'
      ? (scrubErrorText(String(v)) ?? null)
      : null;
  return {
    message: scrubErrorText(e.message ?? String(error)),
    code: asText(e.code),
    domain: asText(e.domain),
  };
}

/**
 * One HEAD request to a stream URL that failed, to learn the HTTP status that
 * the player does not report (expo-audio gives only an error text). At most
 * FAILURE_TELEMETRY_CAPS.probe per process; never for a local file; only for
 * a stage in PROBE_STAGES (the caller checks it).
 */
async function probe(
  url: string,
): Promise<{status: number | null; cfMitigated: string | null}> {
  const none = {status: null, cfMitigated: null};
  if (sourceKind(url) !== 'stream' || !/^https?:\/\//i.test(url)) return none;
  if (typeof fetch !== 'function' || !spend('probe')) return none;
  const controller =
    typeof AbortController === 'function' ? new AbortController() : null;
  const timer = setTimeout(() => controller?.abort(), PROBE_TIMEOUT_MS);
  try {
    const response = await fetch(url, {
      method: 'HEAD',
      signal: controller?.signal,
    });
    const cf = response.headers?.get?.('cf-mitigated') ?? null;
    return {status: response.status, cfMitigated: cf ? cf.slice(0, 40) : null};
  } catch {
    return none;
  } finally {
    clearTimeout(timer);
  }
}

// ========== PLAY ==========

/** A play was asked for: the play action, or a load that plays when ready. */
export function reportPlayRequested(
  url: string | null | undefined,
  trigger: 'play' | 'load_and_play',
  heldSource: boolean,
): void {
  try {
    if (!url) return;
    playSeq += 1;
    if (!spend('playRequested')) return;
    const track = trackFor(url);
    analyticsService.trackPlayRequested({
      reciter_id: track.reciterId,
      rewayah_id: track.rewayahId,
      surah_id: track.surahId,
      trigger,
      source: sourceKind(url),
      url_host: urlHost(url),
      held_source: heldSource,
      network_online: networkOnline(),
      play_seq: playSeq,
    });
  } catch {
    // never throw from telemetry
  }
}

export interface PlaybackFailureReport {
  url: string;
  stage: PlaybackFailedProps['stage'];
  /** A thrown value, or the player's error text. */
  error: unknown;
  elapsedMs: number;
}

/**
 * A load failed or timed out. A stream load_error or load_timeout first sends
 * one HEAD probe to learn the HTTP status, so the event goes out after the
 * probe (at most PROBE_TIMEOUT_MS later). The returned promise never rejects.
 */
export async function reportPlaybackFailure(
  report: PlaybackFailureReport,
): Promise<void> {
  try {
    if (!spend('playbackFailed')) return;
    const {url, stage, error, elapsedMs} = report;
    const track = trackFor(url);
    const online = networkOnline();
    const parts = errorParts(error);
    const seq = playSeq;
    const probed = PROBE_STAGES.has(stage)
      ? await probe(url)
      : {status: null, cfMitigated: null};
    analyticsService.trackPlaybackFailed({
      reciter_id: track.reciterId,
      rewayah_id: track.rewayahId,
      surah_id: track.surahId,
      stage,
      source: sourceKind(url),
      url_host: urlHost(url),
      error_message: parts.message,
      error_code: parts.code,
      error_domain: parts.domain,
      http_status: httpStatusFromText(parts.message),
      probe_status: probed.status,
      probe_cf_mitigated: probed.cfMitigated,
      elapsed_ms: Math.max(0, Math.round(elapsedMs)),
      network_online: online,
      is_user_upload: track.isUserUpload,
      play_seq: seq,
    });
  } catch {
    // never throw from telemetry
  }
}

// ========== DOWNLOAD ==========

export interface DownloadFailureReport {
  reciterId: string;
  rewayahId?: string | null;
  surahId: number;
  stage: 'url_lookup' | 'transfer' | 'http_status';
  url: string | null;
  httpStatus: number | null;
  error: unknown;
  bytesReceived: number;
  bytesExpected: number | null;
  elapsedMs: number;
}

/** A surah download ended in an error. */
export function reportDownloadFailed(report: DownloadFailureReport): void {
  try {
    if (!spend('downloadFailed')) return;
    const parts = errorParts(report.error);
    analyticsService.trackDownloadFailed({
      reciter_id: report.reciterId,
      rewayah_id: report.rewayahId || null,
      surah_id: report.surahId,
      stage: report.stage,
      url_host: report.url ? urlHost(report.url) : null,
      http_status: report.httpStatus ?? httpStatusFromText(parts.message),
      error_message: parts.message,
      error_code: parts.code,
      bytes_received: Math.max(0, Math.round(report.bytesReceived)),
      bytes_expected:
        report.bytesExpected !== null && report.bytesExpected > 0
          ? Math.round(report.bytesExpected)
          : null,
      elapsed_ms: Math.max(0, Math.round(report.elapsedMs)),
      network_online: networkOnline(),
    });
  } catch {
    // never throw from telemetry
  }
}

/** A surah download received no byte in DOWNLOAD_STALL_MS. It keeps running. */
export function reportDownloadStalled(report: {
  reciterId: string;
  rewayahId?: string | null;
  surahId: number;
  url: string | null;
  waitedMs: number;
}): void {
  try {
    if (!spend('downloadStalled')) return;
    analyticsService.trackDownloadStalled({
      reciter_id: report.reciterId,
      rewayah_id: report.rewayahId || null,
      surah_id: report.surahId,
      url_host: report.url ? urlHost(report.url) : null,
      waited_ms: Math.max(0, Math.round(report.waitedMs)),
      network_online: networkOnline(),
    });
  } catch {
    // never throw from telemetry
  }
}

/** Test seam: reset the caps and the lookup. */
export function __resetFailureTelemetryForTests(): void {
  (Object.keys(spent) as CapKey[]).forEach(key => {
    spent[key] = 0;
  });
  playSeq = 0;
  trackLookup = null;
}
