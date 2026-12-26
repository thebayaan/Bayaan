// @ai-generated
// Guards patches/@shopify+flash-list+2.3.2.patch.
//
// A list mounts with `initialScrollIndex` far down (the Mushaf's List view on
// page 233). Until the rows are measured FlashList estimates them, and each
// progressive render moves the target row. FlashList 2.3 recomputes only the
// rows up to the target, so the rows after it keep their old places, the
// layout is out of order, and the search for the visible rows can return rows
// far from the target. The patch recomputes all the rows. These tests drive
// FlashList's RecyclerViewManager without React, as the list does during its
// first layout.
import {readFileSync} from 'fs';
import {dirname, join} from 'path';

// The file that Metro bundles ("main": "dist/index.js").
const DIST = join(
  dirname(require.resolve('@shopify/flash-list/package.json')),
  'dist',
  'recyclerview',
  'RecyclerViewManager.js',
);

const {RecyclerViewManager} = require(DIST) as {
  RecyclerViewManager: new (props: Record<string, unknown>) => Manager;
};

type Layout = {x: number; y: number; width: number; height: number};
type Manager = {
  firstItemOffset: number;
  updateLayoutParams: (
    windowSize: {width: number; height: number},
    firstItemOffset: number,
  ) => void;
  modifyChildrenLayout: (
    layoutInfo: {index: number; dimensions: {width: number; height: number}}[],
    dataLength: number,
  ) => boolean;
  computeVisibleIndices: () => {toArray: () => number[]};
  getLayout: (index: number) => Layout;
  getAbsoluteLastScrollOffset: () => number;
  getIsFirstLayoutComplete: () => boolean;
};

const WIDTH = 392;
const WINDOW = {width: WIDTH, height: 700};
const COUNT = 600;
const TARGET = 300;
const HEADER_OFFSET = 97; // the list's top padding

function newList(): Manager {
  const data = Array.from({length: COUNT}, (_, i) => i);
  const manager = new RecyclerViewManager({
    data,
    keyExtractor: (item: number) => String(item),
    renderItem: () => null,
    initialScrollIndex: TARGET,
  });
  manager.updateLayoutParams(WINDOW, HEADER_OFFSET);
  return manager;
}

/** One progressive render: the rows on screen are measured at `height`. */
function measureVisible(manager: Manager, height: number, rows = 99): void {
  const visible = manager.computeVisibleIndices().toArray().slice(0, rows);
  manager.modifyChildrenLayout(
    visible.map(index => ({index, dimensions: {width: WIDTH, height}})),
    COUNT,
  );
}

describe('FlashList initial scroll offset', () => {
  it('keeps its scroll offset on the target row while the estimates change', () => {
    const list = newList();
    // First render: every row has FlashList's default estimate.
    list.modifyChildrenLayout([], COUNT);
    // One row is measured in each progressive render, so the first layout is
    // not complete yet. The rows are much taller than the estimate (a verse
    // row with its translation), then shorter.
    for (const height of [640, 560, 420]) {
      measureVisible(list, height, 1);
      expect(list.getIsFirstLayoutComplete()).toBe(false);
      const target = list.getLayout(TARGET).y;
      expect(list.getAbsoluteLastScrollOffset()).toBe(target + HEADER_OFFSET);
    }
  });

  it('puts the target row on screen in the first layout', () => {
    const list = newList();
    list.modifyChildrenLayout([], COUNT);
    for (let i = 0; i < 6 && !list.getIsFirstLayoutComplete(); i += 1) {
      measureVisible(list, 640);
    }
    expect(list.getIsFirstLayoutComplete()).toBe(true);
    expect(list.computeVisibleIndices().toArray()).toContain(TARGET);
  });

  it('is the patched FlashList build', () => {
    // A clear message when `npx patch-package` did not run.
    const source = readFileSync(DIST, 'utf8');
    if (source.includes('recomputeLayouts(0, initialScrollIndex)')) {
      throw new Error(
        'FlashList recomputes only the rows up to the target. Run ' +
          '`npx patch-package`: patches/@shopify+flash-list+2.3.2.patch is not applied.',
      );
    }
  });
});
