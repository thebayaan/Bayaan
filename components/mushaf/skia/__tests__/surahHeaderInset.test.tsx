// @ai-generated
/**
 * Where SkiaSurahHeader sets a surah title in its line. A title with a line
 * drawn right above it gives up the top 0.08 of its line height to that
 * line's marks, and its frame and its name are set in the rest. A caller may
 * say whether there is such a line (hasLineAbove). Without it, a title has
 * one unless it is at the top of its canvas (yPos 0), as before, so the
 * callers that do not pass it (SkiaPage, QCFPage, the player's SurahDivider)
 * draw exactly as they did. A title on screen follows the prop when only it
 * changes, as on a page of the vertical view that switches family.
 *
 * Skia is a stand-in: the test reads where the header asks it to draw the
 * frame glyph (its baseline, and the middle its squash is about) and the
 * paragraphs of the name. The frame glyph is taller than the line, as the
 * real one is, so it is set at the top of what is left of the line; the
 * name is centred in it.
 */

import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import type {SkFont, SkTypefaceFontProvider} from '@shopify/react-native-skia';

// Shared with the mock factory below (read lazily, after module init).
const mockName = {width: 120, height: 20};

jest.mock('@shopify/react-native-skia', () => {
  const ReactActual = jest.requireActual<typeof import('react')>('react');
  const makeBuilder = () => {
    const builder = {
      pushStyle: () => builder,
      addText: () => builder,
      pop: () => builder,
      build: () => ({
        layout: () => undefined,
        getLongestLine: () => mockName.width,
        getHeight: () => mockName.height,
      }),
    };
    return builder;
  };
  const Group = ({children}: {children?: React.ReactNode}) =>
    ReactActual.createElement(ReactActual.Fragment, null, children);
  return {
    Group,
    Paragraph: () => null,
    Text: () => null,
    BlendMode: {SrcIn: 5},
    Skia: {
      Color: (color: string) => color,
      Point: (x: number, y: number) => ({x, y}),
      Paint: () => ({setColorFilter: () => undefined}),
      ColorFilter: {MakeBlend: () => ({})},
      ParagraphBuilder: {Make: () => makeBuilder()},
    },
  };
});

import {Group, Paragraph, Text} from '@shopify/react-native-skia';
import SkiaSurahHeader from '../SkiaSurahHeader';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const LINE_HEIGHT = 50;
/** The top of a line given up to the line above: 0.08 of its height. */
const INSET = 0.08 * LINE_HEIGHT;
/** The frame glyph's ascent and descent: 60 px, taller than the line. */
const ASCENT = 30;
const DESCENT = 30;

const dividerFont = {
  getGlyphIDs: () => [1],
  getGlyphWidths: () => [300],
  getMetrics: () => ({ascent: -ASCENT, descent: DESCENT}),
} as unknown as SkFont;

type Variant = 'withIcon' | 'withoutIcon';

interface Drawn {
  /** The frame glyph's baseline. */
  frameBaseline: number;
  /** The y its squash is about: the middle of what is left of the line. */
  frameMiddle: number;
  /** The top of each paragraph of the name. */
  nameTops: number[];
}

let renderer: TestRenderer.ReactTestRenderer | undefined;

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = undefined;
});

/** A header in the line at `yPos`. */
function header(
  yPos: number,
  variant: Variant,
  hasLineAbove?: boolean,
): JSX.Element {
  return (
    <SkiaSurahHeader
      dividerFont={dividerFont}
      fontMgr={{} as SkTypefaceFontProvider}
      nameFontSize={20}
      surahNumber={3}
      yPos={yPos}
      pageWidth={300}
      dividerColor="#666666"
      nameColor="#111111"
      lineHeight={LINE_HEIGHT}
      variant={variant}
      hasLineAbove={hasLineAbove}
    />
  );
}

/** Where the header on screen set its parts. */
function partsOnScreen(): Drawn {
  if (!renderer) throw new Error('no renderer');
  const {root} = renderer;
  const squash = root.findAllByType(Group)[0].props as {
    origin: {x: number; y: number};
  };
  return {
    frameBaseline: root.findByType(Text).props.y,
    frameMiddle: squash.origin.y,
    nameTops: root.findAllByType(Paragraph).map(node => node.props.y),
  };
}

/** Draws a new header and reads where it set its parts. */
function draw(yPos: number, variant: Variant, hasLineAbove?: boolean): Drawn {
  act(() => renderer?.unmount());
  act(() => {
    renderer = TestRenderer.create(header(yPos, variant, hasLineAbove));
  });
  return partsOnScreen();
}

/** Draws the header on screen again with new props, and reads where it set
 *  its parts. */
function redraw(yPos: number, variant: Variant, hasLineAbove?: boolean): Drawn {
  act(() => renderer?.update(header(yPos, variant, hasLineAbove)));
  return partsOnScreen();
}

/** Where a header sets its parts in the line at `yPos` when it gives up the
 *  top `inset` px of it. */
function inLine(yPos: number, inset: number, variant: Variant): Drawn {
  const top = yPos + inset;
  const height = LINE_HEIGHT - inset;
  const nameTop = top + (height - mockName.height) / 2;
  return {
    frameBaseline: top + ASCENT,
    frameMiddle: top + height / 2,
    // withoutIcon draws the icon and the name apart, one paragraph each.
    nameTops: variant === 'withIcon' ? [nameTop] : [nameTop, nameTop],
  };
}

describe.each<Variant>(['withIcon', 'withoutIcon'])(
  'SkiaSurahHeader (%s)',
  variant => {
    it('sets a title at the top of its canvas in its whole line when not told of a line above', () => {
      expect(draw(0, variant)).toEqual(inLine(0, 0, variant));
    });

    it('insets a title at the top of its canvas by 0.08 of its line height when told a line is drawn above it', () => {
      const drawn = draw(0, variant, true);
      expect(drawn).toEqual(inLine(0, INSET, variant));
      // The frame glyph is taller than the line: its baseline moves down by
      // the whole inset.
      expect(drawn.frameBaseline - draw(0, variant).frameBaseline).toBeCloseTo(
        0.08 * LINE_HEIGHT,
        12,
      );
    });

    it('insets a title below the top without the prop, as before', () => {
      expect(draw(2 * LINE_HEIGHT, variant)).toEqual(
        inLine(2 * LINE_HEIGHT, INSET, variant),
      );
    });

    it('follows the prop over its place when given it', () => {
      expect(draw(2 * LINE_HEIGHT, variant, false)).toEqual(
        inLine(2 * LINE_HEIGHT, 0, variant),
      );
      expect(draw(0, variant, false)).toEqual(inLine(0, 0, variant));
      expect(draw(2 * LINE_HEIGHT, variant, true)).toEqual(
        inLine(2 * LINE_HEIGHT, INSET, variant),
      );
    });

    it('moves a title on screen when only what it is told of a line above changes', () => {
      draw(0, variant, false);
      expect(redraw(0, variant, true)).toEqual(inLine(0, INSET, variant));
      expect(redraw(0, variant, false)).toEqual(inLine(0, 0, variant));
    });
  },
);
