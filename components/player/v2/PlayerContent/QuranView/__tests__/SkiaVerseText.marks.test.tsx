// @ai-generated
/**
 * The tint and the marks SkiaVerseText draws under given characters: a marked
 * part is tinted once more and has a line in the color of the text, so that it
 * is not told apart by color alone. Placeholder text.
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

type Shape = {
  x: number;
  y: number;
  width: number;
  height: number;
  color: string;
};
const mockShapes: Record<'tint' | 'line', Shape[]> = {tint: [], line: []};

jest.mock('@shopify/react-native-skia', () => {
  const Children = ({children}: {children?: unknown}) => children ?? null;
  return {
    Canvas: Children,
    Group: Children,
    Paragraph: () => null,
    RoundedRect: (shape: Shape) => {
      mockShapes.tint.push(shape);
      return null;
    },
    Rect: (shape: Shape) => {
      mockShapes.line.push(shape);
      return null;
    },
    Skia: {
      Color: (c: string) => c,
      ParagraphBuilder: {
        Make: () => ({
          pushStyle: () => undefined,
          pop: () => undefined,
          addText: () => undefined,
          build: () => ({
            layout: () => undefined,
            getHeight: () => 40,
            // Ten wide a character, on one line.
            getRectsForRange: (start: number, end: number) => {
              if (start > 90) throw new Error('out of range');
              return [
                {x: start * 10, y: 0, width: (end - start) * 10, height: 40},
              ];
            },
            dispose: () => undefined,
          }),
        }),
      },
    },
    TextHeightBehavior: {DisableAll: 0},
    TextDirection: {RTL: 0},
  };
});
jest.mock('@/utils/skiaTextWeight', () => ({
  createTextStrokePaint: () => undefined,
  getArabicTextWeightStrokeWidth: () => 0,
}));
jest.mock('@/hooks/useRewayahWords', () => ({
  useRewayahWords: () => ({words: [], status: 'ready'}),
}));
jest.mock('@/services/mushaf/AllahNameHighlightService', () => ({
  getTextAllahNameCharMap: () => null,
}));

import SkiaVerseText from '../SkiaVerseText';
import type {SkTypefaceFontProvider} from '@shopify/react-native-skia';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

type Marks = Pick<
  React.ComponentProps<typeof SkiaVerseText>,
  'highlightRanges' | 'markRanges' | 'highlightColor'
>;

function draw(props: Marks) {
  mockShapes.tint = [];
  mockShapes.line = [];
  let out: TestRenderer.ReactTestRenderer | null = null;
  act(() => {
    out = TestRenderer.create(
      <SkiaVerseText
        text="abc def ghi"
        fontMgr={{} as SkTypefaceFontProvider}
        fontFamily="DigitalKhattV2"
        fontSize={20}
        textColor="#111111"
        showTajweed={false}
        width={320}
        indexedTajweedData={null}
        {...props}
      />,
    );
  });
  act(() => out!.unmount());
  return mockShapes;
}

it('marks characters with a second tint and a line in the color of the text', () => {
  const {tint, line} = draw({
    highlightRanges: [{start: 0, end: 10}],
    markRanges: [{start: 4, end: 6}],
    highlightColor: 'tint',
  });
  expect(tint).toMatchObject([
    {x: 0, width: 110, color: 'tint'},
    {x: 40, width: 30, color: 'tint'},
  ]);
  expect(line).toMatchObject([{x: 40, width: 30, color: '#111111'}]);
  // At the bottom of the word.
  expect(line[0].y + line[0].height).toBe(tint[1].y + tint[1].height);
  expect(line[0].height).toBeLessThan(5);
});

it('draws only the tint without marks, and nothing without either', () => {
  const only = draw({
    highlightRanges: [{start: 0, end: 2}],
    highlightColor: 'tint',
  });
  expect([only.tint.length, only.line.length]).toEqual([1, 0]);
  const none = draw({});
  expect([none.tint.length, none.line.length]).toEqual([0, 0]);
});

it('draws the other marks when one is out of range', () => {
  const {line} = draw({
    markRanges: [
      {start: 95, end: 99},
      {start: 0, end: 2},
    ],
    highlightColor: 'tint',
  });
  expect(line).toMatchObject([{x: 0, width: 30}]);
});
