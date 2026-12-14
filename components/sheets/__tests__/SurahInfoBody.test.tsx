// @ai-generated
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';

import {SurahInfoBody} from '../SurahInfoBody';
import type {ChapterInfo} from '@/services/chapterInfo/chapterInfo';

// Strings come from the app's English resources (test-utils/setupI18n.ts).

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {colors: {text: '#111111', textSecondary: '#666666'}},
  }),
}));
jest.mock('react-native-render-html', () => {
  const {Text: MockText} = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: ({source}: {source: {html: string}}) => (
      <MockText testID="html">{source.html}</MockText>
    ),
  };
});

let mockCached: ChapterInfo | null = null;
let mockLoad: () => Promise<ChapterInfo | null>;
jest.mock('@/services/chapterInfo/chapterInfo', () => ({
  cachedChapterInfo: () => mockCached,
  loadChapterInfo: () => mockLoad(),
}));

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const fromQuranFoundation: ChapterInfo = {
  chapterId: 103,
  language: 'en',
  html: '<p>Themes</p>',
  source: 'Adapted from Tafsir Ibn Ashur',
  origin: 'quran-foundation',
};

/** The text of every rendered Text, in order. */
function texts(renderer: TestRenderer.ReactTestRenderer): string[] {
  const out: string[] = [];
  const walk = (
    node: TestRenderer.ReactTestRendererJSON | string | null,
  ): void => {
    if (!node || typeof node === 'string') return;
    if (node.type === 'Text') {
      out.push((node.children ?? []).join(''));
      return;
    }
    (node.children ?? []).forEach(walk);
  };
  const json = renderer.toJSON();
  (Array.isArray(json) ? json : [json]).forEach(walk);
  return out;
}

async function render(surahId: number | undefined) {
  let renderer!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    renderer = TestRenderer.create(
      <SurahInfoBody
        surahId={surahId}
        contentWidth={300}
        tagsStyles={{}}
        htmlProps={{}}
      />,
    );
  });
  return renderer;
}

beforeEach(() => {
  mockCached = null;
  mockLoad = async () => fromQuranFoundation;
});

test('shows the loaded introduction with its source', async () => {
  const renderer = await render(103);
  expect(texts(renderer)).toEqual([
    '<div><p>Themes</p></div>',
    'Source: Adapted from Tafsir Ibn Ashur',
  ]);
});

test('shows a spinner until the first introduction arrives', async () => {
  let resolve: (info: ChapterInfo | null) => void = () => undefined;
  mockLoad = () => new Promise(done => (resolve = done));
  const renderer = await render(103);
  expect(
    renderer.root.findAllByProps({testID: 'surah-info-loading'}),
  ).not.toHaveLength(0);
  await act(async () => resolve(fromQuranFoundation));
  expect(
    renderer.root.findAllByProps({testID: 'surah-info-loading'}),
  ).toHaveLength(0);
  expect(texts(renderer)).toContain('<div><p>Themes</p></div>');
});

test('shows the device copy at once while refreshing', async () => {
  mockCached = {...fromQuranFoundation, html: '<p>Kept</p>'};
  mockLoad = () => new Promise(() => undefined);
  const renderer = await render(103);
  expect(texts(renderer)[0]).toBe('<div><p>Kept</p></div>');
});

test('omits the source line when there is none, and renders nothing without a surah', async () => {
  mockLoad = async () => ({...fromQuranFoundation, source: null});
  expect(texts(await render(103))).toEqual(['<div><p>Themes</p></div>']);
  expect((await render(undefined)).toJSON()).toBeNull();
});
