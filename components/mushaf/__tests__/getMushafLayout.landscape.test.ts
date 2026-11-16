// @ai
// TECH_DEBT #382 (issue #901): in phone landscape, Mushaf + Horizontal, the
// surah and Juz labels sat behind the non-glass reader header.
//
// Pixel 3, release 3.2.5 (4644), page 50, rotation 1 and 3: the labels were at
// y 181-228 px (66-83 dp) and the header ended at y 267 px (97 dp). The labels
// sit `SURAH_JUZ_LABEL_OFFSET` (30) above `paddingTop`, and the landscape
// `paddingTop` was `header + insetTop + 12`: a gutter too small for them.
// The header was also assumed to be 60 tall; the Pixel 3 header is 73.

import {
  PAGE_LABEL_BAND,
  READER_HEADER_FALLBACK_HEIGHT,
  getMushafLayout,
  getPageLabelOffsets,
  readerHeaderBodyHeight,
} from '../constants';

// Pixel 3 in landscape, in dp (2160 x 1080 px at 2.75).
const W = 2160 / 2.75;
const H = 1080 / 2.75;
const STATUS_BAR = 24;
const NAV_BAR = 48;
// The measured Pixel 3 header: 267 px to its bottom edge, less the status bar.
const PIXEL3_HEADER_BODY = 73;
const LABEL_LINE = 17; // a 12 pt label line

const landscape = (headerHeight: number, insetTop: number) =>
  getMushafLayout({
    width: W,
    height: H,
    isTablet: false,
    headerHeight,
    toolbarHeight: 60,
    insets: {top: insetTop, bottom: 0, left: 0, right: NAV_BAR},
  });

describe('getMushafLayout — phone landscape top inset (#382)', () => {
  it('is the phone-landscape branch', () => {
    expect(
      landscape(PIXEL3_HEADER_BODY, STATUS_BAR).scrollContainerHeight,
    ).toBe(H);
  });

  for (const header of [
    READER_HEADER_FALLBACK_HEIGHT,
    PIXEL3_HEADER_BODY,
    90,
  ]) {
    for (const insetTop of [0, STATUS_BAR, 44]) {
      it(`puts the surah and Juz labels below a ${header} header (top inset ${insetTop})`, () => {
        const m = landscape(header, insetTop);
        const headerBottom = insetTop + header;
        for (const isBookLayout of [true, false]) {
          const {labelTop} = getPageLabelOffsets(m, {isBookLayout, insetTop});
          expect(labelTop).toBeGreaterThanOrEqual(headerBottom);
          // The label line ends above the first line of text.
          expect(labelTop + LABEL_LINE).toBeLessThanOrEqual(m.paddingTop);
        }
      });
    }
  }

  it('keeps the #475 floor for the glass chrome (header 0)', () => {
    const m = landscape(0, STATUS_BAR);
    expect(m.paddingTop).toBe(STATUS_BAR + PAGE_LABEL_BAND);
  });

  it('does not change phone portrait', () => {
    const portrait = (headerHeight: number) =>
      getMushafLayout({
        width: H,
        height: W,
        isTablet: false,
        headerHeight,
        toolbarHeight: 60,
        insets: {top: STATUS_BAR, bottom: 0, left: 0, right: 0},
      });
    expect(portrait(PIXEL3_HEADER_BODY)).toEqual(portrait(60));
  });
});

describe('readerHeaderBodyHeight (#382)', () => {
  it('subtracts the top inset that the header pads by', () => {
    expect(readerHeaderBodyHeight(97, STATUS_BAR)).toBe(PIXEL3_HEADER_BODY);
  });

  it('falls back to the old constant before the header is measured', () => {
    expect(readerHeaderBodyHeight(null, STATUS_BAR)).toBe(
      READER_HEADER_FALLBACK_HEIGHT,
    );
    expect(readerHeaderBodyHeight(0, STATUS_BAR)).toBe(
      READER_HEADER_FALLBACK_HEIGHT,
    );
  });

  it('is never less than the old constant', () => {
    expect(readerHeaderBodyHeight(40, STATUS_BAR)).toBe(
      READER_HEADER_FALLBACK_HEIGHT,
    );
  });
});
