// @ai-generated
/**
 * Where the reader stands: a page, the page edition that numbers it, and the
 * verse that keeps a converted page exact. When the served edition changes
 * (IndoPak's own pages and a Madani font), the reader converts its position
 * by decision 2: the selected verse, else the verse playing, else the kept
 * anchor, else the page that holds most of the shown page's words. The anchor
 * is kept until a page turn, so switching back lands on the page the reader
 * left.
 *
 * Pure: main.tsx reads the stores and passes their values, so the rule is
 * tested without rendering a reader.
 */
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {convertPage, pageOfVerse} from '@/services/mushaf/pageEditions';
import {sameSpread} from './spreadPage';

export type ReaderPosition = {
  /** A page of `edition`. */
  page: number;
  edition: PageEdition;
  /** The Hafs key ('S:A') the page was converted by, or null. */
  anchor: string | null;
};

/** What a switch can keep in view, read from the stores. */
export type LiveVerses = {
  /** The page the selection is on, or null. */
  selectedPage: number | null;
  /** The Hafs key of the first selected verse, or null. */
  selectedHafsKey: string | null;
  /** The Hafs key of the verse playing or being recited, or null. */
  playingKey: string | null;
};

/** Where a reader opened on `page` of `edition` stands in `served`. */
export function openPosition(
  page: number,
  edition: PageEdition,
  anchor: string | null,
  served: PageEdition,
): ReaderPosition {
  if (edition === served) return {page, edition, anchor};
  const converted = convertPage(page, edition, served, anchor);
  return {page: converted.page, edition: served, anchor: converted.anchor};
}

/** Decision 2: the position in `served`, by the live anchor, else the kept
 *  anchor, else the page that holds most of the page's words. */
export function convertPosition(
  pos: ReaderPosition,
  served: PageEdition,
  liveAnchor: string | null,
): ReaderPosition {
  const converted = convertPage(
    pos.page,
    pos.edition,
    served,
    liveAnchor ?? pos.anchor ?? undefined,
  );
  return {page: converted.page, edition: served, anchor: converted.anchor};
}

/** The selected verse when the selection is on the page, else the verse
 *  playing or recited when it is on the page, else null. With `spreads`
 *  (two facing pages shown), on the page means on either page of its
 *  spread. */
export function liveAnchorOn(
  pos: ReaderPosition,
  live: LiveVerses,
  spreads = false,
): string | null {
  const shown = (page: number | null | undefined): boolean =>
    page != null && (spreads ? sameSpread(page, pos.page) : page === pos.page);
  if (shown(live.selectedPage) && live.selectedHafsKey) {
    return live.selectedHafsKey;
  }
  if (live.playingKey && shown(pageOfVerse(live.playingKey, pos.edition))) {
    return live.playingKey;
  }
  return null;
}
