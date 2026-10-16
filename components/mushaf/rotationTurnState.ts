// @ai — when a rotation turn of the Mushaf reader is ready to show.
//
// The rotation stage (modules/rotation-stage) covers the reader during a
// turn. JS tells it that the new layout is ready when the page the reader was
// on (the target) has painted in the new layout. Any other page that paints
// first (the remounted list mounts neighbours too) does not count. The native
// side then also checks that the target page's view is on screen, waits two
// display frames, and (for a turn to landscape) the end of the UIKit morph.
// A touch ends the turn: the user then drives the list.

export type TurnProgress = {
  token: number;
  orientation: 'portrait' | 'landscape';
  /** The page to show after the turn (a spread's right page on iPad landscape). */
  target: number;
  /** True once the target page has painted in the new layout. */
  painted: boolean;
};

export function startTurn(
  token: number,
  orientation: 'portrait' | 'landscape',
  target: number,
): TurnProgress {
  return {token, orientation, target, painted: false};
}

export function notePainted(turn: TurnProgress, page: number): TurnProgress {
  return page === turn.target && !turn.painted
    ? {...turn, painted: true}
    : turn;
}

export function isTurnReady(turn: TurnProgress): boolean {
  return turn.painted;
}

/**
 * The page the new layout shows for `page`: the right (odd) page of its
 * spread when the new layout shows facing pages, which is the page whose
 * view the stage checks.
 */
export function targetPageFor(page: number, facingPages: boolean): number {
  return facingPages ? Math.floor((page - 1) / 2) * 2 + 1 : page;
}
