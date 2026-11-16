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
// Two facts drive every number below, and both are easy to get wrong:
//
//   1. UIKit reports landscape horizontal insets SYMMETRICALLY (59/59 on a
//      Dynamic Island phone, 44/44 on a notch phone) whichever side the housing
//      is physically on, so that content does not shift when the device is
//      flipped 180°. `react-native-safe-area-context` passes them through
//      verbatim. There is no iOS configuration that reports `59/0`, so the
//      symmetric cases below are the real ones and the asymmetric case is
//      generality only.
//   2. The insets are honoured on BOTH platforms (TECH_DEBT #377). Android
//      carries the side NAVIGATION BAR (and a cutout) through the same fields,
//      because the reader draws edge to edge, and the bar hides the text under
//      it. That is the `android` block.

import {Platform} from 'react-native';
import {getMushafLayout, getPageLabelOffsets} from '../constants';

// iPhone 15 Pro, landscape — the device in the #349 report.
const W = 852;
const H = 393;
const ISLAND = 59; // Dynamic Island, reported on BOTH sides in landscape.

// iPhone 11 / X-class notch, landscape.
const NOTCH_W = 896;
const NOTCH_H = 414;
const NOTCH = 44;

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
  it('insets the page by the Dynamic Island on both sides (iPhone 15 Pro)', () => {
    const m = getMushafLayout({...baseOpts, insets: insets(ISLAND, ISLAND)});

    // The pager item must stay one full window wide or `getItemLayout` in
    // main.tsx stops snapping.
    expect(m.screenWidth).toBe(W);

    expect(m.pageOffsetX).toBe(ISLAND);
    expect(m.pageWidth).toBe(W - ISLAND * 2); // 734
    expect(m.contentWidth).toBe(726);

    // Confirms this is the landscape branch (it alone sets this).
    expect(m.scrollContainerHeight).toBe(H);
  });

  it('insets the page by the notch on both sides (iPhone 11)', () => {
    const m = getMushafLayout({
      ...baseOpts,
      width: NOTCH_W,
      height: NOTCH_H,
      insets: insets(NOTCH, NOTCH),
    });

    expect(m.screenWidth).toBe(NOTCH_W);
    expect(m.pageOffsetX).toBe(NOTCH);
    expect(m.pageWidth).toBe(NOTCH_W - NOTCH * 2); // 808
    expect(m.contentWidth).toBe(800);
  });

  it('keeps the whole page box inside both safe edges (the actual #349 property)', () => {
    for (const [w, l, r] of [
      [W, ISLAND, ISLAND],
      [NOTCH_W, NOTCH, NOTCH],
      [W, ISLAND, 0], // hypothetical; see the generality test below
    ]) {
      const m = getMushafLayout({
        ...baseOpts,
        width: w,
        insets: insets(l, r),
      });

      // Nothing is drawn left of the left inset...
      expect(m.pageOffsetX).toBeGreaterThanOrEqual(l);
      // ...nor right of the right inset.
      expect(m.pageOffsetX + m.pageWidth).toBeLessThanOrEqual(w - r);
    }
  });

  it('is equivalent to centring whenever the insets are symmetric', () => {
    // Which is to say: on every real iOS device. The per-side math is kept for
    // generality, but it must not drift away from this equivalence.
    for (const [w, i] of [
      [W, ISLAND],
      [NOTCH_W, NOTCH],
    ]) {
      const m = getMushafLayout({...baseOpts, width: w, insets: insets(i, i)});
      expect(m.pageOffsetX).toBe((m.screenWidth - m.pageWidth) / 2);
    }
  });

  it('documents the real font cost on an iPhone 15 Pro', () => {
    // `fontSizeEst = contentWidth * 0.053` drives baseLineHeight and hence the
    // rendered glyph size, so every point of inset is font size. This is the
    // number the owner is deciding on.
    const before = getMushafLayout({...baseOpts, insets: insets(0, 0)});
    const after = getMushafLayout({
      ...baseOpts,
      insets: insets(ISLAND, ISLAND),
    });

    expect(before.contentWidth).toBe(844);
    expect(after.contentWidth).toBe(726);

    // Glyph size: 44.73pt -> 38.48pt.
    expect(before.contentWidth * 0.053).toBeCloseTo(44.73, 2);
    expect(after.contentWidth * 0.053).toBeCloseTo(38.48, 2);

    const lossPct = (1 - after.contentWidth / before.contentWidth) * 100;
    expect(lossPct).toBeCloseTo(14.0, 1);
  });

  it('handles a one-sided inset correctly (generality — NOT observed on iOS)', () => {
    // No iOS device reports this shape; UIKit always mirrors the housing. Kept
    // so the per-side math stays honest, and so the ~7% figure in the ledger is
    // reproducible as the hypothetical it is.
    const before = getMushafLayout({...baseOpts, insets: insets(0, 0)});
    const m = getMushafLayout({...baseOpts, insets: insets(ISLAND, 0)});

    expect(m.pageOffsetX).toBe(ISLAND);
    expect(m.pageWidth).toBe(W - ISLAND); // 793
    expect(m.contentWidth).toBe(785);
    expect((1 - m.contentWidth / before.contentWidth) * 100).toBeCloseTo(
      7.0,
      1,
    );
  });
});

// @ai-start TECH_DEBT #377
describe('getMushafLayout — Android side navigation bar (#377)', () => {
  const original = Platform.OS;
  afterEach(() => {
    Platform.OS = original;
  });

  // Pixel 3 in landscape: a 2160 x 1080 px screen at 2.75 px/dp. The 2-button
  // or 3-button navigation bar is 132 px (48 dp) on the side. The bar is
  // translucent and the reader draws edge to edge, so the bar hid the first
  // word of a line (Mushaf + Horizontal) and the verse menu and the juz label
  // (List + Horizontal).
  const PIXEL3_W = 2160 / 2.75;
  const PIXEL3_H = 1080 / 2.75;
  const pixel3 = {...baseOpts, width: PIXEL3_W, height: PIXEL3_H};
  const STATUS = 24;

  it('keeps the page clear of a navigation bar on the right (rotation 90)', () => {
    Platform.OS = 'android';
    const m = getMushafLayout({...pixel3, insets: insets(0, NAV_BAR)});

    // The pager item stays one full window wide, so paging does not change.
    expect(m.screenWidth).toBe(PIXEL3_W);
    expect(m.pageOffsetX).toBe(0);
    expect(m.pageOffsetX + m.pageWidth).toBe(PIXEL3_W - NAV_BAR);
    expect(m.scrollContainerHeight).toBe(PIXEL3_H);
  });

  it('keeps the page clear of a navigation bar on the left (rotation 270)', () => {
    Platform.OS = 'android';
    const left = getMushafLayout({...pixel3, insets: insets(NAV_BAR, 0)});
    const right = getMushafLayout({...pixel3, insets: insets(0, NAV_BAR)});

    expect(left.pageOffsetX).toBe(NAV_BAR);
    expect(left.pageOffsetX + left.pageWidth).toBe(PIXEL3_W);
    // The same reading width in both directions.
    expect(left.pageWidth).toBe(right.pageWidth);
    expect(left.contentWidth).toBe(right.contentWidth);
  });

  it('documents the font cost of the navigation bar on a Pixel 3', () => {
    Platform.OS = 'android';
    const before = getMushafLayout({...pixel3, insets: insets(0, 0)});
    const after = getMushafLayout({...pixel3, insets: insets(0, NAV_BAR)});

    expect(after.contentWidth).toBeCloseTo(before.contentWidth - NAV_BAR, 6);
    // The glyphs follow contentWidth: about 6% smaller, and every word shows.
    const lossPct = (1 - after.contentWidth / before.contentWidth) * 100;
    expect(lossPct).toBeCloseTo(6.2, 1);
  });

  it('does not move the page on gesture navigation (no side inset)', () => {
    Platform.OS = 'android';
    // Gesture navigation keeps its handle at the bottom in landscape.
    const m = getMushafLayout({
      ...pixel3,
      insets: {top: STATUS, bottom: 16, left: 0, right: 0},
    });
    expect(m.pageOffsetX).toBe(0);
    expect(m.pageWidth).toBe(PIXEL3_W);
  });

  it('gives the same metrics on Android and iOS for the same insets', () => {
    Platform.OS = 'android';
    const android = getMushafLayout({...baseOpts, insets: insets(0, NAV_BAR)});
    Platform.OS = 'ios';
    const ios = getMushafLayout({...baseOpts, insets: insets(0, NAV_BAR)});
    expect(android).toEqual(ios);
  });

  it('leaves Android portrait unchanged', () => {
    Platform.OS = 'android';
    const portrait = {...pixel3, width: PIXEL3_H, height: PIXEL3_W};
    const withSide = getMushafLayout({
      ...portrait,
      insets: {top: STATUS, bottom: NAV_BAR, left: NAV_BAR, right: NAV_BAR},
    });
    const without = getMushafLayout({
      ...portrait,
      insets: {top: STATUS, bottom: NAV_BAR, left: 0, right: 0},
    });
    expect(withSide).toEqual(without);
    expect(withSide.pageOffsetX).toBe(0);
    expect(withSide.pageWidth).toBe(PIXEL3_H);
  });
});
// @ai-end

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

    expect(
      getMushafLayout({...portrait, insets: insets(ISLAND, ISLAND)}),
    ).toEqual(getMushafLayout({...portrait, insets: insets(0, 0)}));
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
      expect(
        getMushafLayout({...opts, insets: insets(ISLAND, ISLAND)}),
      ).toEqual(getMushafLayout({...opts, insets: insets(0, 0)}));
    }
  });
});

// ---------------------------------------------------------------------------
// #475 — page labels clipped by the screen edge
// ---------------------------------------------------------------------------
//
// `getPageLabelOffsets` places the surah / juz labels at
// `paddingTop - SURAH_JUZ_LABEL_OFFSET` and the page number either at
// `paddingBottom - PAGE_NUMBER_LABEL_OFFSET` (fullscreen) or centred in the
// bottom gutter (book layout, the DEFAULT `pageLayout`). Both are measured
// inward from the page edge, so a gutter shallower than the offset yields a
// NEGATIVE position and the screen edge cuts the label in half.
//
// The gutters that feed them are derived from `headerHeight` / `toolbarHeight`,
// and `main.tsx` passes 0 for BOTH on iOS 26+ because the glass chrome lives
// outside the page. On the iPhone16,1 in the #475 report that left a 29pt
// bottom gutter and the page number landed at `29 - 35 = -6`; an iOS 26 iPad
// reaches `32 - 35 = -3` the same way. `PAGE_LABEL_BAND` is the floor that
// stops both.
describe('getPageLabelOffsets — labels stay on the page (#475)', () => {
  // `main.tsx` passes 0 for both heights when `USE_GLASS` is true (iOS 26+),
  // and 60 otherwise. Those are the only two regimes that exist.
  const CHROME = [0, 60];
  // Plausible vertical safe-area shapes: none, a home indicator, a rotated
  // notch, and an iPad's small inset.
  const TOPS = [0, 8, 21, 44];
  const BOTTOMS = [0, 8, 21, 34];

  const shapes = (width: number, height: number, isTablet: boolean) => {
    const out = [];
    for (const chrome of CHROME) {
      for (const top of TOPS) {
        for (const bottom of BOTTOMS) {
          out.push({
            width,
            height,
            isTablet,
            headerHeight: chrome,
            toolbarHeight: chrome,
            insets: {top, bottom, left: ISLAND, right: ISLAND},
          });
        }
      }
    }
    return out;
  };

  const expectOnPage = (opts: ReturnType<typeof shapes>[number]) => {
    const m = getMushafLayout(opts);

    for (const isBookLayout of [true, false]) {
      const {labelTop, pageNumberBottom} = getPageLabelOffsets(m, {
        isBookLayout,
        insetTop: opts.insets.top,
      });
      const where = `${JSON.stringify(opts.insets)} chrome=${opts.headerHeight} book=${isBookLayout}`;

      expect([where, labelTop >= 0]).toEqual([where, true]);
      expect([where, pageNumberBottom >= 0]).toEqual([where, true]);
    }
  };

  it('phone landscape — every inset shape, both page layouts', () => {
    for (const opts of shapes(W, H, false)) expectOnPage(opts);
  });

  it('phone portrait — every inset shape, both page layouts', () => {
    for (const opts of shapes(H, W, false)) expectOnPage(opts);
  });

  it('tablet, both orientations — every inset shape, both page layouts', () => {
    for (const opts of shapes(1366, 1024, true)) expectOnPage(opts);
    for (const opts of shapes(1024, 1366, true)) expectOnPage(opts);
  });

  it('leaves the non-glass gutters untouched — they already clear the band', () => {
    const nonGlass = {
      width: W,
      height: H,
      isTablet: false,
      headerHeight: 60,
      toolbarHeight: 60,
      insets: insets(ISLAND, ISLAND),
    };
    const m = getMushafLayout(nonGlass);

    // @ai-start Qariah (TECH_DEBT #382): the top gutter holds the label band
    // below the header (60 + 0 + PAGE_LABEL_BAND); it was 60 + 0 + 12.
    expect(m.paddingTop).toBe(112);
    // @ai-end
    // 60 + 21 + 8 — the pre-#475 arithmetic verbatim.
    expect(m.paddingBottom).toBe(89);
  });

  it('does not move a glyph — only the gutters deepen', () => {
    const glass = {
      width: W,
      height: H,
      isTablet: false,
      headerHeight: 0,
      toolbarHeight: 0,
      insets: insets(ISLAND, ISLAND),
    };
    const nonGlass = {...glass, headerHeight: 60, toolbarHeight: 60};
    const m = getMushafLayout(glass);

    // fontSize and baseLineHeight come from contentWidth, never from the
    // gutters, so deepening a gutter must not shift any text.
    expect(m.contentWidth).toBe(getMushafLayout(nonGlass).contentWidth);
    expect(m.baseLineHeight).toBe(getMushafLayout(nonGlass).baseLineHeight);
    // The page already scrolls, so the extra gutter costs nothing.
    expect(m.screenHeight).toBeGreaterThan(H);
    expect(m.scrollContainerHeight).toBe(H);
  });
});
