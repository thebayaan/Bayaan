// @ai
// Unit tests for the phone-landscape display-cutout fix (#349).
//
// On a notched / Dynamic Island iPhone held in landscape the sensor housing
// becomes a *side* edge. `getMushafLayout`'s phone-landscape branch drew the
// page edge-to-edge (`pageWidth = width`), so the outermost glyphs of each line
// were physically covered by the housing. The fix insets the page by the
// left/right safe area while leaving `screenWidth` at the full window width so
// the horizontal pager keeps snapping.
//
// Two properties carry most of the weight here:
//
//   1. The inset is ASYMMETRIC — the housing is on one side only, so taking it
//      off both sides would cost twice the width (see the font-cost test).
//   2. The inset is honoured on iOS ONLY. Android reports the NAVIGATION BAR
//      through the same field because the app draws edge-to-edge, and shrinking
//      the reader by a nav bar would be a pure regression on hardware that has
//      no cutout problem. That is the `android` test below.

import {Platform} from 'react-native';
import {getMushafLayout} from '../constants';

// iPhone 15 Pro, landscape.
const W = 852;
const H = 393;

// iOS reports the housing on ONE side, depending on rotation direction.
const HOUSING = 59;

// Android 3-button navigation bar in landscape, reported through the very same
// `insets.left` / `insets.right` fields.
const NAV_BAR = 48;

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

describe('getMushafLayout — phone landscape display cutout (#349)', () => {
  it('offsets the page past a left-side housing and stops short of the right edge', () => {
    const m = getMushafLayout({...baseOpts, insets: insets(HOUSING, 0)});

    // The pager item must stay one full window wide or `getItemLayout` in
    // main.tsx stops snapping.
    expect(m.screenWidth).toBe(W);

    // Asymmetric: only the housing side is subtracted.
    expect(m.pageOffsetX).toBe(HOUSING);
    expect(m.pageWidth).toBe(W - HOUSING);

    // Confirms this is the landscape branch (it alone sets this).
    expect(m.scrollContainerHeight).toBe(H);
  });

  it('mirrors for the other rotation direction, at the same width', () => {
    const left = getMushafLayout({...baseOpts, insets: insets(HOUSING, 0)});
    const right = getMushafLayout({...baseOpts, insets: insets(0, HOUSING)});

    // Same amount of reading width either way...
    expect(right.pageWidth).toBe(left.pageWidth);
    // ...but the page hugs the opposite edge.
    expect(right.pageOffsetX).toBe(0);
    expect(left.pageOffsetX).toBe(HOUSING);
  });

  it('keeps the whole page box inside both safe edges (the actual #349 property)', () => {
    for (const [l, r] of [
      [HOUSING, 0],
      [0, HOUSING],
      [HOUSING, 21],
    ]) {
      const m = getMushafLayout({...baseOpts, insets: insets(l, r)});

      // Nothing is drawn left of the left inset...
      expect(m.pageOffsetX).toBeGreaterThanOrEqual(l);
      // ...nor right of the right inset.
      expect(m.pageOffsetX + m.pageWidth).toBeLessThanOrEqual(W - r);
    }
  });

  it('documents the font cost of the asymmetric choice', () => {
    // `fontSizeEst = contentWidth * 0.053` drives baseLineHeight and hence the
    // rendered glyph size, so every point of inset is font. Landscape exists in
    // this reader to render LARGER text, which is why the symmetric variant
    // (which would double these numbers) was rejected.
    const before = getMushafLayout({...baseOpts, insets: insets(0, 0)});
    const after = getMushafLayout({...baseOpts, insets: insets(HOUSING, 0)});

    expect(before.contentWidth).toBe(844); // font ≈ 44.7
    expect(after.contentWidth).toBe(785); // font ≈ 41.6

    const lossPct = (1 - after.contentWidth / before.contentWidth) * 100;
    expect(lossPct).toBeCloseTo(7.0, 1);

    // A symmetric inset would have cost ~14.0% (contentWidth 726) instead —
    // twice the price, for a housing that is only ever on one side.
    const symmetricContentWidth = W - HOUSING * 2 - after.paddingHorizontal * 2;
    expect(symmetricContentWidth).toBe(726);
    expect((1 - symmetricContentWidth / before.contentWidth) * 100).toBeCloseTo(
      14.0,
      1,
    );
  });
});

describe('getMushafLayout — Android is never shrunk (regression guard)', () => {
  const original = Platform.OS;
  afterEach(() => {
    Platform.OS = original;
  });

  it('ignores Android navigation-bar insets entirely', () => {
    // The app draws edge-to-edge on Android (translucent status bar +
    // transparent navigationBarColor), so in landscape `insets.left` or
    // `insets.right` is the ~48dp 3-button nav bar — NOT a cutout. Honouring it
    // would shrink the reader for no reason. This is the regression this gate
    // exists to catch; a gesture-navigation device reports 0 and cannot catch
    // it, which is exactly how it slipped through review once.
    Platform.OS = 'android';

    const withNavBar = getMushafLayout({
      ...baseOpts,
      insets: insets(NAV_BAR, 0),
    });
    const withNothing = getMushafLayout({...baseOpts, insets: insets(0, 0)});

    expect(withNavBar).toEqual(withNothing);
    expect(withNavBar.pageWidth).toBe(W);
    expect(withNavBar.pageOffsetX).toBe(0);
  });

  it('still applies the same insets on iOS', () => {
    Platform.OS = 'ios';

    const m = getMushafLayout({...baseOpts, insets: insets(NAV_BAR, 0)});
    expect(m.pageOffsetX).toBe(NAV_BAR);
  });
});

describe('getMushafLayout — no movement where there is no cutout', () => {
  it('phone landscape is unchanged (pre-fix behaviour)', () => {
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
