// @ai
// Unit tests for the phone-landscape horizontal safe-area fix (#349).
//
// On a notched / Dynamic Island iPhone held in landscape, the sensor housing
// becomes a *side* edge. `getMushafLayout`'s phone-landscape branch used to
// draw the page edge-to-edge (`pageWidth = width`), so the outermost glyphs of
// each line were physically covered by the housing. The fix insets the page by
// the horizontal safe area while leaving `screenWidth` at the full window
// width so the horizontal pager keeps snapping.
//
// These tests pin three things:
//   1. The inset is actually applied in phone landscape.
//   2. Nothing moves anywhere the horizontal insets are 0 (portrait, Android,
//      non-notched hardware) or on either iPad branch.
//   3. The `ContinuousMushafView` canvas invariant still holds — this is the
//      reason the inset is symmetric rather than per-side.

import {getMushafLayout, type MushafLayoutMetrics} from '../constants';

// iPhone 15 Pro, landscape.
const W = 852;
const H = 393;

// iOS reports the housing on ONE side depending on rotation direction.
const HOUSING = 59;

const baseOpts = {
  width: W,
  height: H,
  isTablet: false,
  headerHeight: 0,
  toolbarHeight: 0,
};

const insets = (left: number, right: number) => ({
  top: 0,
  bottom: 21,
  left,
  right,
});

/**
 * Mirrors `buildRenderConstants` in `skia/ContinuousMushafView.tsx`. That view
 * renders `<View width={screenWidth}><Canvas width={contentWidth}
 * marginHorizontal={canvasMarginX} /></View>` — a SINGLE margin value applied
 * to both sides — and maps taps back onto the canvas with
 * `canvasX = eventX - canvasMarginX`. Both only work while the canvas box
 * exactly fills the container.
 */
const canvasMarginX = (m: MushafLayoutMetrics) =>
  m.pageOffsetX + (m.pageWidth - m.contentWidth) / 2;

describe('getMushafLayout — phone landscape horizontal safe area (#349)', () => {
  it('insets the page by the housing on both sides, keeping the pager item full-width', () => {
    const m = getMushafLayout({...baseOpts, insets: insets(HOUSING, 0)});

    // The pager item must stay one full window wide or `getItemLayout` in
    // main.tsx stops snapping.
    expect(m.screenWidth).toBe(W);

    // The drawn page is inset on BOTH sides.
    expect(m.pageWidth).toBe(W - HOUSING * 2);
    expect(m.pageOffsetX).toBe(HOUSING);

    // ...and the text box shrinks with it, so no glyph reaches the housing.
    expect(m.contentWidth).toBe(W - HOUSING * 2 - m.paddingHorizontal * 2);

    // Confirms this is the landscape branch (it alone sets this).
    expect(m.scrollContainerHeight).toBe(H);
  });

  it('produces identical metrics for both rotation directions', () => {
    // Rotating the other way moves the housing from `left` to `right`. The
    // reader must not reflow differently depending on which way you turned.
    const rotatedOneWay = getMushafLayout({
      ...baseOpts,
      insets: insets(HOUSING, 0),
    });
    const rotatedTheOther = getMushafLayout({
      ...baseOpts,
      insets: insets(0, HOUSING),
    });

    expect(rotatedOneWay).toEqual(rotatedTheOther);
  });

  it('keeps the continuous-view canvas invariant (why the inset is symmetric)', () => {
    for (const i of [insets(0, 0), insets(HOUSING, 0), insets(0, HOUSING)]) {
      const m = getMushafLayout({...baseOpts, insets: i});
      expect(m.contentWidth + 2 * canvasMarginX(m)).toBeCloseTo(m.screenWidth);
    }
  });
});

describe('getMushafLayout — no movement where horizontal insets are 0', () => {
  it('phone landscape is unchanged (Android / non-notched hardware)', () => {
    const m = getMushafLayout({...baseOpts, insets: insets(0, 0)});

    // Values below are the pre-fix behaviour, derived by hand from the
    // original formula: pageWidth = width, contentWidth = width - 2*padding,
    // fontSizeEst = contentWidth * 0.053, baseLineHeight = fontSizeEst * 2.1.
    expect(m.screenWidth).toBe(852);
    expect(m.pageWidth).toBe(852);
    expect(m.pageOffsetX).toBe(0);
    expect(m.paddingHorizontal).toBe(4); // compact device (height < 700)
    expect(m.contentWidth).toBe(844);
    expect(m.baseLineHeight).toBeCloseTo(844 * 0.053 * 2.1);
    expect(m.scrollContainerHeight).toBe(393);
  });

  it('an absent inset object behaves exactly like zero insets', () => {
    const absent = getMushafLayout({...baseOpts, insets: null});
    const zeroed = getMushafLayout({
      ...baseOpts,
      insets: {top: 0, bottom: 0, left: 0, right: 0},
    });

    expect(absent).toEqual(zeroed);
  });

  it('phone portrait ignores horizontal insets entirely', () => {
    const portrait = {...baseOpts, width: H, height: W};

    expect(getMushafLayout({...portrait, insets: insets(HOUSING, 0)})).toEqual(
      getMushafLayout({...portrait, insets: insets(0, 0)}),
    );
  });

  it('both iPad branches ignore horizontal insets entirely', () => {
    const tabletLandscape = {
      width: 1366,
      height: 1024,
      isTablet: true,
      headerHeight: 0,
      toolbarHeight: 0,
    };
    const tabletPortrait = {...tabletLandscape, width: 1024, height: 1366};

    for (const opts of [tabletLandscape, tabletPortrait]) {
      expect(getMushafLayout({...opts, insets: insets(HOUSING, 0)})).toEqual(
        getMushafLayout({...opts, insets: insets(0, 0)}),
      );
    }
  });
});
