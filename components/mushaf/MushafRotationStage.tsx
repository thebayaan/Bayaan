// @ai — keeps the Mushaf page coherent while iOS rotates the interface.
//
// On iOS, UIKit animates the screen bounds from the old size to the new size
// over about 300 ms. The reader sizes its pages in JS from the window size,
// and Skia draws them asynchronously, so without help the final page sits in
// a frame that is still changing size: a cropped page, a page beside empty
// space, or two pages side by side (and a blank frame while the list
// remounts for #258). The native stage (modules/rotation-stage)
// covers the reader with the old frame and moves both the old frame and the
// new content in step with the UIKit animation. This component tells the
// stage where the page text sits before and after the turn, and when the new
// layout has painted. On Android and web the stage is a plain View.
import React, {
  createContext,
  useContext,
  useEffect,
  useMemo,
  useRef,
} from 'react';
import {View, type ColorValue} from 'react-native';
import {
  isRotationStageAvailable,
  RotationStage,
  type RotationStageHandle,
} from '@/modules/rotation-stage';
import {runAfterPendingDraws} from '@/utils/skiaDeferredDispose';
import type {MushafLayoutMetrics} from './constants';
import {stageMapping, type StageGeometry} from './rotationStageGeometry';

export type RotationStageNotes = {
  /**
   * True while a turn waits for its first paint. A page that the turn
   * remounts can skip its reveal gate: the stage covers it until it paints.
   */
  isTurning: () => boolean;
  /** A page has drawn its text (SkiaPage or QCFPage `onReady`). */
  notePagePainted: (page: number) => void;
  /** The phone-landscape page scroller of `page` scrolled to `y`. */
  noteScrollY: (page: number, y: number) => void;
};

// Outside a stage (tests, other screens) the notes do nothing.
const NO_NOTES: RotationStageNotes = {
  isTurning: () => false,
  notePagePainted: () => undefined,
  noteScrollY: () => undefined,
};

const StageNotesContext = createContext<RotationStageNotes>(NO_NOTES);

export function useMushafRotationStage(): RotationStageNotes {
  return useContext(StageNotesContext);
}

type Turn = {token: number; from: StageGeometry};
type ActiveTurn = {token: number; orientation: 'portrait' | 'landscape'};

/** A turn that never paints stops waiting after this time (the native cover has its own timeout). */
const TURN_WAIT_MS = 1500;
/**
 * List and continuous modes report no per-page paint. Their rows draw their
 * Arabic with Skia, over the frames after the remount. Wait at least this
 * long, then for an idle JS thread (no row left to render), then for the
 * draws already queued (the barrier in `markPainted`).
 */
const UNPAGED_SETTLE_MS = 150;
const UNPAGED_IDLE_TIMEOUT_MS = 600;

/** Calls `fn` when the JS thread is idle, or after `timeout` ms at most. */
function whenIdle(fn: () => void, timeout: number): () => void {
  if (typeof requestIdleCallback === 'function') {
    const id = requestIdleCallback(fn, {timeout});
    return () => cancelIdleCallback(id);
  }
  const id = setTimeout(fn, 0);
  return () => clearTimeout(id);
}

type Props = {
  orientation: 'portrait' | 'landscape';
  metrics: MushafLayoutMetrics;
  currentPage: number;
  /** The horizontal paged reader with one page per item. */
  paged: boolean;
  isBookLayout: boolean;
  backdropColor: ColorValue;
  children: React.ReactNode;
};

let turnCounter = 0;

export function MushafRotationStage({
  orientation,
  metrics,
  currentPage,
  paged,
  isBookLayout,
  backdropColor,
  children,
}: Props) {
  const stageRef = useRef<RotationStageHandle>(null);
  const scrollRef = useRef({page: 0, y: 0});
  const geometry: StageGeometry = {
    orientation,
    metrics,
    page: currentPage,
    paged,
    isBookLayout,
    scrollY: scrollRef.current.page === currentPage ? scrollRef.current.y : 0,
  };

  // The geometry of the last commit. A turn starts from it.
  const committedRef = useRef<StageGeometry | null>(null);
  useEffect(() => {
    committedRef.current = geometry;
  });

  const turn = useMemo<Turn | null>(() => {
    const from = committedRef.current;
    if (!from || from.orientation === orientation) return null;
    turnCounter += 1;
    return {token: turnCounter, from};
    // A turn is a change of orientation; the committed geometry only feeds it.
  }, [orientation]);

  // The turn that waits for its first paint. Set during render, because the
  // pages that this render remounts read `isTurning()` as they mount.
  const activeRef = useRef<ActiveTurn | null>(null);
  const startedTokenRef = useRef(0);
  if (turn && turn.token !== startedTokenRef.current) {
    startedTokenRef.current = turn.token;
    activeRef.current = {token: turn.token, orientation};
  }
  const currentPageRef = useRef(currentPage);
  currentPageRef.current = currentPage;

  // The new page scroller starts at the top.
  const mapping = turn
    ? stageMapping(turn.token, turn.from, {...geometry, scrollY: 0})
    : null;

  const notes = useMemo<RotationStageNotes>(() => {
    const markPainted = () => {
      const active = activeRef.current;
      if (!active) return;
      activeRef.current = null;
      // The page text has registered, but Skia queues its draw only after
      // this report. A macrotask lets Skia queue the draw; the UI queue
      // barrier then waits until the draw has run. The native stage waits
      // two more frames before it uncovers the page.
      setTimeout(() => {
        runAfterPendingDraws(() => {
          stageRef.current?.markPainted(active.token, active.orientation);
        });
      }, 0);
    };
    return {
      // Only the native stage covers the remounted pages. Without it
      // (Android, web) a page keeps its reveal gate, as before.
      isTurning: () => isRotationStageAvailable && activeRef.current !== null,
      notePagePainted: page => {
        if (page === currentPageRef.current) markPainted();
      },
      noteScrollY: (page, y) => {
        scrollRef.current = {page, y};
      },
    };
  }, []);

  useEffect(() => {
    if (!turn) return;
    let cancelIdle: (() => void) | undefined;
    const settle = paged
      ? undefined
      : setTimeout(() => {
          cancelIdle = whenIdle(
            () => notes.notePagePainted(currentPageRef.current),
            UNPAGED_IDLE_TIMEOUT_MS,
          );
        }, UNPAGED_SETTLE_MS);
    const timer = setTimeout(() => {
      if (activeRef.current?.token === turn.token) activeRef.current = null;
    }, TURN_WAIT_MS);
    return () => {
      clearTimeout(settle);
      cancelIdle?.();
      clearTimeout(timer);
    };
  }, [turn, paged, notes]);

  return (
    <StageNotesContext.Provider value={notes}>
      <RotationStage
        ref={stageRef}
        style={{flex: 1}}
        mapping={mapping}
        backdropColor={backdropColor}>
        {/* The stage transforms its direct child. A plain wrapper keeps the
            transform off the list, whose `inverted` prop owns its own. */}
        <View style={{flex: 1}} collapsable={false}>
          {children}
        </View>
      </RotationStage>
    </StageNotesContext.Provider>
  );
}
