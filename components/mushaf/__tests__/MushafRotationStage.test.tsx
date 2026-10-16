// @ai
// MushafRotationStage tells the native rotation stage (iOS) where the page
// text sits before and after a turn, and when the new layout has painted.
// The native side is mocked here; these tests hold the JS state machine:
//   - a turn starts only when the orientation changes;
//   - pages that the turn remounts see `isTurning()` as they mount, so they
//     skip their reveal gate (the stage covers them);
//   - the first paint of the current page reports the turn once;
//   - list and continuous modes report on their own;
//   - a turn that never paints stops waiting.
import React, {useState} from 'react';
import {render, act} from '@testing-library/react-native';
import {getMushafLayout} from '../constants';
import {
  MushafRotationStage,
  useMushafRotationStage,
  type RotationStageNotes,
} from '../MushafRotationStage';

const mockMarkPainted = jest.fn();
let mockStageAvailable = true;
const mockStageProps: Array<Record<string, unknown>> = [];

jest.mock('@/modules/rotation-stage', () => {
  const ReactActual = jest.requireActual('react');
  const {View} = jest.requireActual('react-native');
  return {
    get isRotationStageAvailable() {
      return mockStageAvailable;
    },
    RotationStage: ReactActual.forwardRef(
      (props: Record<string, unknown>, ref: unknown) => {
        ReactActual.useImperativeHandle(ref, () => ({
          markPainted: mockMarkPainted,
        }));
        mockStageProps.push(props);
        return ReactActual.createElement(
          View,
          {testID: 'stage'},
          props.children,
        );
      },
    ),
  };
});

// The real helper waits for the UI-thread draw queue; run at once here.
jest.mock('@/utils/skiaDeferredDispose', () => ({
  runAfterPendingDraws: (fn: () => void) => fn(),
}));

/** The stage reports after a macrotask (see `markPainted`). */
function flushReport() {
  act(() => {
    jest.advanceTimersByTime(0);
  });
}

const PORTRAIT = getMushafLayout({
  width: 402,
  height: 874,
  insets: {top: 62, bottom: 34, left: 0, right: 0},
  toolbarHeight: 60,
  headerHeight: 60,
  isTablet: false,
});
const LANDSCAPE = getMushafLayout({
  width: 874,
  height: 402,
  insets: {top: 0, bottom: 21, left: 62, right: 62},
  toolbarHeight: 60,
  headerHeight: 60,
  isTablet: false,
});

/** Stands in for a page: records what it saw as it mounted. */
let probeNotes: RotationStageNotes | null = null;
const mountedTurning: boolean[] = [];
function Probe() {
  const notes = useMushafRotationStage();
  probeNotes = notes;
  useState(() => {
    mountedTurning.push(notes.isTurning());
    return null;
  });
  return null;
}

function stage(
  orientation: 'portrait' | 'landscape',
  over: {paged?: boolean; currentPage?: number} = {},
) {
  return (
    <MushafRotationStage
      orientation={orientation}
      metrics={orientation === 'portrait' ? PORTRAIT : LANDSCAPE}
      currentPage={over.currentPage ?? 50}
      paged={over.paged ?? true}
      isBookLayout
      backdropColor="#eee">
      {/* Keyed on orientation, as main.tsx keys the list (#258). */}
      <Probe key={orientation} />
    </MushafRotationStage>
  );
}

function lastMapping() {
  return mockStageProps[mockStageProps.length - 1].mapping as {
    token: number;
    orientation: string;
  } | null;
}

beforeEach(() => {
  jest.useFakeTimers();
  mockStageAvailable = true;
  mockMarkPainted.mockClear();
  mockStageProps.length = 0;
  mountedTurning.length = 0;
  probeNotes = null;
});

afterEach(() => {
  jest.useRealTimers();
});

it('sends no mapping until the orientation changes', () => {
  const view = render(stage('portrait'));
  view.rerender(stage('portrait', {currentPage: 51}));
  expect(lastMapping()).toBeNull();
  expect(mountedTurning).toEqual([false]);
});

it('starts a turn on an orientation change, and the remounted page sees it', () => {
  const view = render(stage('portrait'));
  view.rerender(stage('landscape'));

  const mapping = lastMapping();
  expect(mapping).not.toBeNull();
  expect(mapping?.orientation).toBe('landscape');
  // The first page mounted outside a turn; the remounted one inside it.
  expect(mountedTurning).toEqual([false, true]);
  expect(mockMarkPainted).not.toHaveBeenCalled();
});

it('reports the first paint of the current page once, then ends the turn', () => {
  const view = render(stage('portrait'));
  view.rerender(stage('landscape'));
  const token = lastMapping()?.token;

  act(() => probeNotes?.notePagePainted(51)); // a neighbour page
  flushReport();
  expect(mockMarkPainted).not.toHaveBeenCalled();

  act(() => probeNotes?.notePagePainted(50));
  // Nothing goes to the native stage before the pending draws have run.
  expect(mockMarkPainted).not.toHaveBeenCalled();
  flushReport();
  expect(mockMarkPainted).toHaveBeenCalledTimes(1);
  expect(mockMarkPainted).toHaveBeenCalledWith(token, 'landscape');
  expect(probeNotes?.isTurning()).toBe(false);

  act(() => probeNotes?.notePagePainted(50));
  flushReport();
  expect(mockMarkPainted).toHaveBeenCalledTimes(1);
});

it('gives every turn a new token, also for a turn back', () => {
  const view = render(stage('portrait'));
  view.rerender(stage('landscape'));
  const first = lastMapping()?.token ?? 0;
  view.rerender(stage('portrait'));
  const second = lastMapping();
  expect(second?.orientation).toBe('portrait');
  expect(second?.token).toBeGreaterThan(first);
});

it('reports list and continuous modes after a settle, without a page report', () => {
  const view = render(stage('portrait', {paged: false}));
  view.rerender(stage('landscape', {paged: false}));
  flushReport();
  // Their Skia rows draw over the frames after the remount: not yet.
  expect(mockMarkPainted).not.toHaveBeenCalled();
  act(() => {
    jest.advanceTimersByTime(150);
  });
  // The idle wait (at most its timeout), then the macrotask before the
  // draw barrier.
  act(() => {
    jest.advanceTimersByTime(600);
  });
  flushReport();
  expect(mockMarkPainted).toHaveBeenCalledTimes(1);
  expect(mockMarkPainted).toHaveBeenCalledWith(
    lastMapping()?.token,
    'landscape',
  );
});

it('stops waiting when a turn never paints', () => {
  const view = render(stage('portrait'));
  view.rerender(stage('landscape'));
  expect(probeNotes?.isTurning()).toBe(true);
  act(() => {
    jest.advanceTimersByTime(1500);
  });
  expect(probeNotes?.isTurning()).toBe(false);
  // A late paint no longer reports.
  act(() => probeNotes?.notePagePainted(50));
  flushReport();
  expect(mockMarkPainted).not.toHaveBeenCalled();
});

it('keeps the reveal gate where no native stage exists (Android, web)', () => {
  mockStageAvailable = false;
  const view = render(stage('portrait'));
  view.rerender(stage('landscape'));
  // Nothing covers the remounted page, so it must wait for its own paint.
  expect(mountedTurning).toEqual([false, false]);
});
