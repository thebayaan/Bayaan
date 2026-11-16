// @ai Qariah (TECH_DEBT #391) — send each analytics signal once.
//
// Upstream's ListenSession (services/analytics/ListenSession.ts) now owns the
// pause, resume, completion and skip rules and the `background`-only app
// lifecycle that this file once held. Two Qariah rules remain: a run of seeks
// is one `playback_seeked`, and a page that the Mushaf session already opened
// is not a new `mushaf_page_opened` (planning/posthog-event-cut-proposal.md).
//
// The upstream files call them from small `@ai` hooks:
// services/player/store/playerStore.ts and components/mushaf/main.tsx.

import {analyticsService} from './AnalyticsService';
import type {PlaybackSeekedProps} from './events';

// --- One seek for a run of seeks (proposal line 9) ---

/**
 * Seeks closer together than this are one seek: the steps of a slider drag,
 * or a run of taps on the ±15 s buttons (2,289 of the 2,732 seek pairs under
 * 3 s on 2026-11-09 to 11-13 were ±15 s steps).
 */
export const SEEK_RUN_MS = 3000;

let pendingSeek: {
  trackId: string;
  props: PlaybackSeekedProps;
  timer: ReturnType<typeof setTimeout> | null;
} | null = null;

/** Sends the pending `playback_seeked` now, if there is one. */
export function flushPendingSeek(): void {
  if (!pendingSeek) return;
  const {props, timer} = pendingSeek;
  if (timer) clearTimeout(timer);
  pendingSeek = null;
  analyticsService.trackPlaybackSeeked(props);
}

/**
 * Records one seek. The event goes SEEK_RUN_MS after the last seek of a run,
 * with the `from_ms` of the first seek and the `to_ms` of the last. A seek on
 * another track sends the pending event first.
 */
export function noteSeek(trackId: string, props: PlaybackSeekedProps): void {
  if (pendingSeek && pendingSeek.trackId !== trackId) flushPendingSeek();
  if (pendingSeek) {
    if (pendingSeek.timer) clearTimeout(pendingSeek.timer);
    pendingSeek.props = {...pendingSeek.props, to_ms: props.to_ms};
  } else {
    pendingSeek = {trackId, props: {...props}, timer: null};
  }
  pendingSeek.timer = setTimeout(flushPendingSeek, SEEK_RUN_MS);
}

// --- Mushaf pages (proposal line 6) ---

/**
 * True the first time `page` opens in this Mushaf session, and records it.
 * A swipe back to a page that the session already opened is not a new page.
 */
export function firstOpenInSession(opened: Set<number>, page: number): boolean {
  if (opened.has(page)) return false;
  opened.add(page);
  return true;
}
