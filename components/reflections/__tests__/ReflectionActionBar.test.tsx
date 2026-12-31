// @ai-generated
/**
 * The bar under a reflection: inside a verse row (one element to VoiceOver)
 * it offers like, comments and more as actions of the row; it waits while
 * the session is being restored; and the reader's own reflection offers
 * neither Report nor Block.
 */
import React from 'react';
import {Alert, type AlertButton} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import type {CommunityReflection} from '@/types/CommunityReflection';

const mockToggle = jest.fn();
let mockLike = {
  liked: false,
  count: 3,
  available: true,
  pending: false,
  toggle: mockToggle,
};
let mockOwn: boolean | null = false;

jest.mock('@/hooks/useReflectionLike', () => ({
  useReflectionLike: () => mockLike,
}));
jest.mock('@/services/reflections/ownAuthor', () => ({
  useIsOwnReflection: () => mockOwn,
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
jest.mock('@/components/Icons', () => ({HeartIcon: () => null}));
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

import {
  ReflectionLinkContext,
  type ReflectionLink,
} from '@/components/mushaf/reflectionLinkAction';
import {
  MAX_BLOCKED_AUTHORS,
  useReflectionBlocksStore,
} from '@/store/reflectionBlocksStore';
import {ReflectionActionBar} from '../ReflectionActionBar';

const reflection: CommunityReflection = {
  id: '41234',
  author: {
    key: 'author-key',
    name: 'A Siddiqui',
    handle: 'asidd',
    verified: true,
  },
  body: 'A reflection',
  likesCount: 3,
  commentsCount: 2,
  publishedAt: '2026-12-01T00:00:00.000Z',
  url: 'https://quranreflect.com/posts/41234',
  language: 'en',
};

const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => undefined);
const mounted: TestRenderer.ReactTestRenderer[] = [];

beforeEach(() => {
  jest.clearAllMocks();
  mockLike = {
    liked: false,
    count: 3,
    available: true,
    pending: false,
    toggle: mockToggle,
  };
  mockOwn = false;
  act(() => useReflectionBlocksStore.setState({blocked: []}));
});

afterEach(() => {
  act(() => mounted.splice(0).forEach(tree => tree.unmount()));
});

async function renderBar(
  options: {rowActionsVerseKey?: string; register?: jest.Mock} = {},
) {
  const onOpenComments = jest.fn();
  const onReport = jest.fn();
  const bar = (
    <ReflectionActionBar
      reflection={reflection}
      onOpenComments={onOpenComments}
      onReport={onReport}
      surface="quran_reader"
      rowActionsVerseKey={options.rowActionsVerseKey}
    />
  );
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(
      options.register ? (
        <ReflectionLinkContext.Provider value={options.register}>
          {bar}
        </ReflectionLinkContext.Provider>
      ) : (
        bar
      ),
    );
  });
  mounted.push(tree);
  return {tree, onOpenComments, onReport};
}

function button(tree: TestRenderer.ReactTestRenderer, label: string) {
  return tree.root.find(
    node =>
      typeof node.props.onPress === 'function' &&
      node.props.accessibilityLabel === label,
  );
}

function menuButtons(): string[] {
  const buttons = alert.mock.calls.at(-1)?.[2] ?? [];
  return buttons.map(item => String(item.text));
}

describe('ReflectionActionBar', () => {
  it('offers like, comments and more as actions of the verse row', async () => {
    const register = jest.fn((_link: ReflectionLink) => jest.fn());
    const {onOpenComments} = await renderBar({
      rowActionsVerseKey: '2:255',
      register,
    });
    const links = register.mock.calls.map(([link]) => link);
    expect(links.map(link => [link.kind, link.verseKey, link.label])).toEqual([
      ['like', '2:255', 'Like'],
      ['comments', '2:255', 'Comments'],
      ['more', '2:255', 'More actions'],
    ]);
    links[0].open();
    links[1].open();
    expect(mockToggle).toHaveBeenCalledTimes(1);
    expect(onOpenComments).toHaveBeenCalledTimes(1);
    links[2].open();
    expect(menuButtons()).toEqual(['Report', 'Block A Siddiqui', 'Cancel']);
  });

  it('takes its row actions back when it goes away', async () => {
    const takeBack = jest.fn();
    const register = jest.fn(() => takeBack);
    const {tree} = await renderBar({rowActionsVerseKey: '2:255', register});
    act(() => tree.unmount());
    mounted.splice(mounted.indexOf(tree), 1);
    expect(takeBack).toHaveBeenCalledTimes(3);
  });

  it('offers no row actions outside a verse row (the popup)', async () => {
    const register = jest.fn(() => jest.fn());
    await renderBar({register});
    expect(register).not.toHaveBeenCalled();
  });

  it('waits while the session is being restored', async () => {
    mockLike = {...mockLike, pending: true};
    const register = jest.fn((_link: ReflectionLink) => jest.fn());
    const {tree} = await renderBar({rowActionsVerseKey: '2:255', register});
    expect(button(tree, 'Like').props.disabled).toBe(true);
    expect(button(tree, 'Comments').props.disabled).toBe(true);
    expect(register.mock.calls.map(([link]) => link.kind)).toEqual(['more']);
  });

  it("offers neither Report nor Block on the reader's own reflection", async () => {
    mockOwn = true;
    const {tree} = await renderBar();
    expect(
      tree.root.findAll(
        node =>
          typeof node.props.onPress === 'function' &&
          node.props.accessibilityLabel === 'More actions',
      ),
    ).toEqual([]);
    expect(button(tree, 'Like')).toBeTruthy();
  });

  // @ai-start
  it('offers Report but no Block while own-ness is unknown', async () => {
    mockOwn = null;
    const {tree} = await renderBar();
    await act(async () => button(tree, 'More actions').props.onPress());
    const items = alert.mock.calls.at(-1)?.[2]?.map(item => item.text);
    expect(items).toContain('Report');
    expect(items).not.toContain('Block A Siddiqui');
  });

  it('offers no menu at all where only Block could show and own-ness is unknown', async () => {
    mockOwn = null;
    mockLike = {...mockLike, available: false};
    const {tree} = await renderBar();
    expect(
      tree.root.findAll(
        node =>
          typeof node.props.onPress === 'function' &&
          node.props.accessibilityLabel === 'More actions',
      ),
    ).toEqual([]);
  });
  // @ai-end

  it("blocks by the author's key", async () => {
    const {tree} = await renderBar();
    await act(async () => button(tree, 'More actions').props.onPress());
    const block = alert.mock.calls
      .at(-1)?.[2]
      ?.find(item => item.text === 'Block A Siddiqui');
    act(() => block?.onPress?.());
    // Confirm the block: it carries the author's key.
    const confirm = alert.mock.calls
      .at(-1)?.[2]
      ?.find(item => item.style === 'destructive');
    await act(async () => confirm?.onPress?.());
    expect(useReflectionBlocksStore.getState().blocked).toEqual([
      expect.objectContaining({key: 'author-key', handle: 'asidd'}),
    ]);
  });

  it('says so when the block list is full, and blocks nobody', async () => {
    const full = Array.from({length: MAX_BLOCKED_AUTHORS}, (_, index) => ({
      key: `key-${index}`,
      handle: `user${index}`,
      name: `User ${index}`,
      blockedAt: index,
    }));
    act(() => useReflectionBlocksStore.setState({blocked: full}));
    const {tree} = await renderBar();
    await act(async () => button(tree, 'More actions').props.onPress());
    const press = (match: (item: AlertButton) => boolean) =>
      act(async () => alert.mock.calls.at(-1)?.[2]?.find(match)?.onPress?.());
    await press(item => item.text === 'Block A Siddiqui');
    await press(item => item.style === 'destructive');
    expect(alert).toHaveBeenLastCalledWith(
      'Your block list is full',
      'You can block up to 100 people. Unblock someone in Settings first, then try again.',
    );
    expect(useReflectionBlocksStore.getState().blocked).toBe(full);
  });
});
