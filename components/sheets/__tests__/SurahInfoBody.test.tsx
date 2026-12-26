// @ai-generated
import React from 'react';
import {Text as NativeText} from 'react-native';
import Html from 'react-native-render-html';
import TestRenderer, {act} from 'react-test-renderer';

import {useChapterInfo} from '@/hooks/useChapterInfo';
import {SurahInfoBody} from '../SurahInfoBody';

import {moderateScale} from '@/utils/scale';
jest.mock('../AdaptiveActionSheet', () => ({useSheetWidth: () => 400}));
jest.mock('@/hooks/useChapterInfo', () => ({useChapterInfo: jest.fn()}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#111111', textSecondary: '#666666', primary: '#009999'},
    },
  }),
}));
jest.mock('@/utils/rtl', () => ({appDirection: 'ltr'}));
jest.mock('react-native-render-html', () => ({
  __esModule: true,
  defaultSystemFonts: [],
  default: () => null,
}));

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

// The test renderer ships its own React element types.
type RendererType = Parameters<TestRenderer.ReactTestInstance['findByType']>[0];
const Text = NativeText as unknown as RendererType;
const RenderHtml = Html as unknown as RendererType;
const mockChapterInfo = jest.mocked(useChapterInfo);
const fallback = {
  text: '<h2>Name</h2>',
  source: 'Sayyid Abul Ala Maududi (English) via Quran Foundation',
  direction: 'ltr',
} as const;

async function render(info: ReturnType<typeof useChapterInfo>) {
  mockChapterInfo.mockReturnValue(info);
  let renderer!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    renderer = TestRenderer.create(
      <SurahInfoBody surahId={29} contentWidth={300} />,
    );
  });
  return renderer;
}

test('shows the local HTML and the full fallback credit immediately', async () => {
  const {root} = await render(fallback);
  expect(mockChapterInfo).toHaveBeenCalledWith(29);
  expect(root.findByType(RenderHtml).props).toMatchObject({
    contentWidth: 300,
    source: {html: '<div dir="ltr"><h2>Name</h2></div>'},
    tagsStyles: {div: {writingDirection: 'ltr', textAlign: 'left'}},
  });
  expect(root.findByType(Text).props.children).toBe(
    `Source: ${fallback.source}`,
  );
});

test('updates text, direction and credit together when the edition changes', async () => {
  const renderer = await render(fallback);
  mockChapterInfo.mockReturnValue({
    text: '<p>العنكبوت</p>',
    source: 'ابن عاشور',
    direction: 'rtl',
  });
  await act(async () => {
    renderer.update(<SurahInfoBody surahId={29} />);
  });
  expect(renderer.root.findByType(RenderHtml).props).toMatchObject({
    contentWidth: 400 - moderateScale(72),
    source: {html: '<div dir="rtl"><p>العنكبوت</p></div>'},
    tagsStyles: {div: {writingDirection: 'rtl', textAlign: 'right'}},
  });
  expect(renderer.root.findByType(Text).props.children).toBe(
    'Source: ابن عاشور',
  );
});

test('omits the credit line when the source is empty', async () => {
  const {root} = await render({...fallback, source: ''});
  expect(root.findByType(RenderHtml).props.source.html).toContain(
    fallback.text,
  );
  expect(root.findAllByType(Text)).toHaveLength(0);
});

test('renders nothing when no introduction is available', async () => {
  expect((await render(null)).toJSON()).toBeNull();
});

test('indents lists on the content start side, against the app direction', async () => {
  const {root} = await render({...fallback, direction: 'rtl'});
  // App LTR, content RTL: React Native leaves paddingRight on the right.
  expect(root.findByType(RenderHtml).props.tagsStyles.ul).toMatchObject({
    paddingLeft: 0,
    paddingRight: expect.any(Number),
  });
});
