// @ai — the page draw report of the rotation stage (TECH_DEBT #272).
//
// When a turn leaves portrait, the native stage keeps a snapshot of the
// portrait page. A turn back to portrait shows it under the turn's snapshot
// until the new page has painted. The stage may show it only while it is
// still a true picture of the page. So the page tells the stage each time it
// draws again, for any reason (a highlight, a bookmark, the selection, the
// player's verse, the theme, the font, the verse units, the text, the safe
// area, the text size), and the stage drops the snapshot at once.
//
// The signal is the output, not a list of inputs: a commit of the page view
// (DKPageView in main.tsx) or of its renderer (SkiaPage, QCFPage). Every
// change of the page picture passes through one of these commits: the Canvas
// children of the renderers read no store, context or other external value
// (pageDrawReport.test.ts holds this). Three commits do not count: the mount
// (the page draws for the first time), the reveal (the page view shows the
// page that has just painted) and a commit with a new page frame (a new size
// or safe area: the commit of a turn, which the turn's own cover hides).
import {useCallback, useLayoutEffect, useRef} from 'react';
import type {EdgeInsets} from 'react-native-safe-area-context';
import type {MushafLayoutMetrics} from './constants';
import {useMushafRotationStage} from './MushafRotationStage';

/**
 * The frame of a page view: its size and its safe area. A turn changes it.
 */
export function pageFrameKey(
  metrics: MushafLayoutMetrics,
  insets: EdgeInsets,
): string {
  const {top, right, bottom, left} = insets;
  return `${JSON.stringify(metrics)}|${top},${right},${bottom},${left}`;
}

/**
 * For the page view of `page`: reports its own commits and gives the
 * `onDraw` callback for its renderer. `ready` is the page view's reveal state
 * (true once the renderer has painted). `frame` is the page view's frame
 * (pageFrameKey). Neither the page view nor its renderer, which renders again
 * in the same commit, reports the reveal commit or a commit with a new frame.
 */
export function usePageDrawReport(
  page: number,
  ready: boolean,
  frame: string,
): () => void {
  const stage = useMushafRotationStage();
  // `ready` and `frame` at the last commit of the page view. During a
  // render, a ready page that was not ready at the last commit is the reveal
  // commit, and a frame that is not the last committed one is a turn commit.
  const committedRef = useRef({ready, frame});
  const skipRef = useRef(false);
  skipRef.current =
    (ready && !committedRef.current.ready) ||
    frame !== committedRef.current.frame;

  const report = useCallback(() => {
    if (!skipRef.current) stage.notePageDrawn(page);
  }, [stage, page]);

  // Children run their layout effects first: the renderer reports before
  // this effect ends the skipped commit.
  const mountedRef = useRef(false);
  useLayoutEffect(() => {
    if (mountedRef.current) report();
    mountedRef.current = true;
    committedRef.current = {ready, frame};
    skipRef.current = false;
  });
  return report;
}
