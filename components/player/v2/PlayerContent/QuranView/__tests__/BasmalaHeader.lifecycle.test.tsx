/**
 * Regression tests for GitHub #482: ensures multiple simultaneously mounted
 * `BasmalaHeader` instances (e.g. Player tab mounted behind Mushaf reading
 * views, or surahs with distinct basmala text) own independent SkParagraphs
 * and never dispose another mounted instance's live paragraphs during render
 * or unmount.
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

interface TrackedParagraph {
  id: number;
  text: string;
  disposed: boolean;
}

const mockSkiaState = {
  nextId: 1,
  builders: [] as Array<{disposed: boolean}>,
  paints: [] as Array<{disposed: boolean; colorSets: number}>,
  paragraphs: [] as TrackedParagraph[],
  deferredDisposed: [] as unknown[],
};

jest.mock('@shopify/react-native-skia', () => {
  const makeBuilder = () => {
    const bState = {disposed: false};
    mockSkiaState.builders.push(bState);
    let text = '';
    const builder: Record<string, jest.Mock> = {
      pushStyle: jest.fn(() => builder),
      pop: jest.fn(() => builder),
      addText: jest.fn((chunk: string) => {
        text += chunk;
        return builder;
      }),
      build: jest.fn(() => {
        const record: TrackedParagraph = {
          id: mockSkiaState.nextId++,
          text,
          disposed: false,
        };
        mockSkiaState.paragraphs.push(record);
        return {
          __id: record.id,
          layout: jest.fn(),
          getLongestLine: jest.fn(() => 180),
          getHeight: jest.fn(() => 40),
          dispose: jest.fn(() => {
            record.disposed = true;
          }),
        };
      }),
      dispose: jest.fn(() => {
        bState.disposed = true;
      }),
    };
    return builder;
  };
  return {
    Canvas: 'Canvas',
    Paragraph: 'Paragraph',
    PaintStyle: {Stroke: 1},
    StrokeCap: {Round: 1},
    StrokeJoin: {Round: 1},
    TextHeightBehavior: {DisableAll: 3},
    TextDirection: {RTL: 0, LTR: 1},
    Skia: {
      Color: (c: string) => c,
      ParagraphBuilder: {Make: jest.fn(() => makeBuilder())},
      Paint: jest.fn(() => {
        const state = {disposed: false, colorSets: 0};
        mockSkiaState.paints.push(state);
        return {
          setAntiAlias: jest.fn(),
          setColor: jest.fn(() => {
            state.colorSets += 1;
          }),
          setStyle: jest.fn(),
          setStrokeWidth: jest.fn(),
          setStrokeCap: jest.fn(),
          setStrokeJoin: jest.fn(),
          dispose: jest.fn(() => {
            state.disposed = true;
          }),
        };
      }),
    },
  };
});

jest.mock('@/utils/skiaDeferredDispose', () => ({
  disposeAfterPendingDraws: (objects: ReadonlyArray<unknown>) => {
    for (const obj of objects) {
      if (obj != null) mockSkiaState.deferredDisposed.push(obj);
    }
  },
}));

jest.mock('@/services/mushaf/RewayahBasmalaService', () => ({
  BASMALLAH_TEXT: 'بِسْمِ ٱللَّهِ',
  rewayahBasmalaService: {
    getText: (_rewayah: string, surahNumber?: number) =>
      surahNumber === 15 ? 'بِسْمِ ٱللَّهِ (١٥)' : 'بِسْمِ ٱللَّهِ',
  },
}));

jest.mock('@/services/mushaf/AllahNameHighlightService', () => ({
  getTextAllahNameCharMap: () => new Set<number>([7, 8, 9]),
}));

jest.mock('@/services/mushaf/DigitalKhattVerseTajweedService', () => ({
  getBasmalaTajweedMap: () => null,
}));

jest.mock('@/store/mushafSettingsStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useMushafSettingsStore: create(() => ({rewayah: 'hafs'})),
  };
});

import BasmalaHeader from '../BasmalaHeader';

describe('BasmalaHeader multi-instance disposal lifecycle (#482)', () => {
  beforeEach(() => {
    mockSkiaState.nextId = 1;
    mockSkiaState.builders.length = 0;
    mockSkiaState.paints.length = 0;
    mockSkiaState.paragraphs.length = 0;
    mockSkiaState.deferredDisposed.length = 0;
  });

  it('keeps two simultaneously mounted instances isolated and disposes only on own update/unmount', () => {
    const fontMgr = {} as never;
    const baseProps = {
      visible: true,
      textColor: '#111111',
      showTajweed: false,
      fontMgr,
      dkFontFamily: 'DigitalKhattV2',
      indexedTajweedData: null,
      arabicTextWeight: 'bold' as const,
      showAllahNameHighlight: true,
      allahNameHighlightColor: '#0088ff',
    };

    let treeA!: TestRenderer.ReactTestRenderer;
    let treeB!: TestRenderer.ReactTestRenderer;

    // Mount instance A (e.g. Player tab, width 340, surah 2)
    act(() => {
      treeA = TestRenderer.create(
        <BasmalaHeader {...baseProps} width={340} surahNumber={2} />,
      );
    });

    const paragraphsA = treeA.root
      .findAll(n => (n.type as unknown) === 'Paragraph')
      .map(n => n.props.paragraph);
    expect(paragraphsA).toHaveLength(2); // stroke + fill
    expect(mockSkiaState.deferredDisposed).toHaveLength(0);

    // Mount instance B (e.g. Mushaf ReadingPageView, different width & surah text)
    act(() => {
      treeB = TestRenderer.create(
        <BasmalaHeader {...baseProps} width={380} surahNumber={15} />,
      );
    });

    const paragraphsB = treeB.root
      .findAll(n => (n.type as unknown) === 'Paragraph')
      .map(n => n.props.paragraph);
    expect(paragraphsB).toHaveLength(2);

    // Mounting B must NEVER dispose A's live paragraphs during render!
    expect(mockSkiaState.deferredDisposed).toHaveLength(0);

    // Every builder and stroke paint was disposed synchronously in finally
    expect(mockSkiaState.builders).toHaveLength(4);
    expect(mockSkiaState.builders.every(b => b.disposed)).toBe(true);
    expect(mockSkiaState.paints).toHaveLength(2);
    expect(mockSkiaState.paints.every(p => p.disposed)).toBe(true);

    // Unmounting B defer-disposes ONLY B's paragraphs; A's stay live
    act(() => treeB.unmount());
    expect(mockSkiaState.deferredDisposed).toHaveLength(2);
    for (const p of paragraphsB) {
      expect(mockSkiaState.deferredDisposed).toContain(p);
    }
    for (const p of paragraphsA) {
      expect(mockSkiaState.deferredDisposed).not.toContain(p);
    }

    // Unmounting A defer-disposes A's paragraphs
    act(() => treeA.unmount());
    expect(mockSkiaState.deferredDisposed).toHaveLength(4);
    for (const p of paragraphsA) {
      expect(mockSkiaState.deferredDisposed).toContain(p);
    }
  });
});
