// @ai-generated
/**
 * The Community Reflections popup: opening it asks the provider past any
 * failure backoff, a failure offers Retry, and each reflection is read as
 * text with a separate labelled link.
 */
import React from 'react';
import {Linking, StyleSheet, Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import type {
  CommunityReflection,
  CommunityReflectionsRequestOptions,
} from '@/types/CommunityReflection';

const mockProvider = jest.fn<
  Promise<CommunityReflection[]>,
  [number, number, string?, CommunityReflectionsRequestOptions?]
>();

jest.mock('../sheetGestures');
jest.mock('@/config/branding', () => ({
  __esModule: true,
  default: {
    get communityReflectionsProvider() {
      return mockProvider;
    },
  },
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {
        text: '#111111',
        textSecondary: '#555555',
        textTertiary: '#777777',
        background: '#ffffff',
      },
    },
  }),
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));

import {CommunityReflectionsContent} from '../CommunityReflectionsContent';

const reflection: CommunityReflection = {
  id: '10023',
  author: {name: 'A Siddiqui', handle: 'Asidd', verified: true},
  body: 'Imagine sitting in a room that has no internet connection.',
  likesCount: 142,
  commentsCount: 4,
  publishedAt: '2021-09-11T00:00:00.000Z',
  url: 'https://quranreflect.com/posts/10023',
  language: 'en',
};

function texts(node: TestRenderer.ReactTestInstance): string[] {
  return node
    .findAll(child => child.type === Text)
    .map(child => [child.props.children].flat().join(''));
}

async function render() {
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(
      <CommunityReflectionsContent surahNumber={1} ayahNumber={1} />,
    );
  });
  return tree;
}

beforeEach(() => {
  mockProvider.mockReset();
});

it('asks past the pause in the app language, and retries on request', async () => {
  mockProvider
    .mockRejectedValueOnce(new Error('Reflections 503'))
    .mockResolvedValueOnce([reflection]);
  const tree = await render();

  expect(mockProvider).toHaveBeenCalledWith(1, 1, 'en', {refresh: true});
  expect(texts(tree.root)).toEqual([
    '1:1',
    "Couldn't load reflections.",
    'Try again',
  ]);

  const retry = tree.root.findByProps({accessibilityRole: 'button'});
  await act(async () => {
    retry.props.onPress();
  });
  expect(mockProvider).toHaveBeenCalledTimes(2);
  expect(mockProvider).toHaveBeenLastCalledWith(1, 1, 'en', {refresh: true});
  expect(texts(tree.root)).toContain(reflection.body);
});

it('says so, without Try again, when asking again cannot help', async () => {
  mockProvider.mockRejectedValueOnce(
    Object.assign(new Error('Reflections 401'), {final: true}),
  );
  const tree = await render();

  expect(texts(tree.root)).toEqual([
    '1:1',
    "Reflections aren't available right now.",
  ]);
  expect(tree.root.findAllByProps({accessibilityRole: 'button'})).toEqual([]);
});

it('reads each reflection as text, with a separate labelled link', async () => {
  mockProvider.mockResolvedValue([reflection]);
  const tree = await render();

  const card = tree.root.findByProps({accessible: false});
  expect(card.props.accessibilityLabel).toBeUndefined();
  expect(texts(card)).toEqual(
    expect.arrayContaining(['A Siddiqui', reflection.body]),
  );
  const link = tree.root.findByProps({accessibilityRole: 'link'});
  expect(link.props.accessibilityLabel).toBe("Open A Siddiqui's reflection");
  expect(texts(link)).toEqual(['Open reflection']);

  const openURL = jest.spyOn(Linking, 'openURL').mockResolvedValue(undefined);
  act(() => {
    link.props.onPress();
  });
  act(() => {
    card.props.onPress();
  });
  expect(openURL).toHaveBeenCalledTimes(2);
  expect(openURL).toHaveBeenCalledWith(reflection.url);
  openURL.mockRestore();
});

it('labels lessons only, for sight and for screen readers', async () => {
  mockProvider.mockResolvedValue([
    reflection,
    {
      ...reflection,
      id: '12858',
      author: {...reflection.author, name: 'J Yousef'},
      type: 'lesson',
    },
  ]);
  const tree = await render();

  // One label, in the lesson's row (rows render in order, author first).
  const shown = texts(tree.root);
  expect(shown.filter(text => text === 'Lesson')).toHaveLength(1);
  const chip = tree.root.findByProps({children: 'Lesson'});
  expect(StyleSheet.flatten(chip.props.style).textTransform).toBeUndefined();
  expect(shown.indexOf('Lesson')).toBeGreaterThan(shown.indexOf('J Yousef'));
  expect(shown.indexOf('J Yousef')).toBeGreaterThan(
    shown.indexOf('Open reflection'),
  );
  const linkLabels = tree.root
    .findAllByProps({accessibilityRole: 'link'})
    .map(node => node.props.accessibilityLabel);
  expect([...new Set(linkLabels)]).toEqual([
    "Open A Siddiqui's reflection",
    "Open J Yousef's lesson",
  ]);
});

it('offers no link for a reflection without a web address', async () => {
  mockProvider.mockResolvedValue([
    {...reflection, url: 'intent://quranreflect.com/posts/10023'},
  ]);
  const tree = await render();
  expect(tree.root.findAllByProps({accessibilityRole: 'link'})).toHaveLength(0);
  expect(tree.root.findByProps({accessible: false}).props.disabled).toBe(true);
});

it('offers no link for an http address, like the inline card', async () => {
  mockProvider.mockResolvedValue([
    {...reflection, url: 'http://quranreflect.com/posts/10023'},
  ]);
  const tree = await render();
  expect(tree.root.findAllByProps({accessibilityRole: 'link'})).toHaveLength(0);
  expect(tree.root.findByProps({accessible: false}).props.disabled).toBe(true);
});
