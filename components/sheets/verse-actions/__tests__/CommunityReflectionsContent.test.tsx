// @ai-generated
/**
 * The Community Reflections popup: opening it asks the provider past any
 * failure backoff, a failure offers Retry, and each reflection is read as
 * text with a separate labelled link. A provider that lists posts by type
 * gets a tab for reflections and one for lessons.
 */
import React from 'react';
import {Alert, Linking, StyleSheet, Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import type {
  CommunityReflection,
  CommunityReflectionsProvider,
  CommunityReflectionsRequestOptions,
} from '@/types/CommunityReflection';

const mockProvider: jest.Mock<
  Promise<CommunityReflection[]>,
  [number, number, string?, CommunityReflectionsRequestOptions?]
> & {listByType?: CommunityReflectionsProvider['listByType']} = jest.fn();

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
// @ai-start
let mockAvailable = false;
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('@/hooks/useReflectionInteractionsAvailable', () => ({
  useReflectionInteractionsAvailable: () => mockAvailable,
}));
const mockCommentsOpened = jest.fn();
jest.mock('@/services/analytics/qf/qfReflectEvents', () => ({
  qfReflectCommentsOpened: (...args: unknown[]) => mockCommentsOpened(...args),
}));
const mockContentTime = jest.fn();
jest.mock('@/hooks/useQfContentTime', () => ({
  useQfContentTime: (content: unknown) => mockContentTime(content),
  useSheetFront: () => () => true,
}));
// The native segmented control, as plain buttons.
jest.mock('@/components/TabSelector', () => {
  const {Pressable: MockPressable, Text: MockText} = require('react-native');
  return {
    __esModule: true,
    default: ({
      options,
      selectedOption,
      onSelect,
      getLabel,
    }: {
      options: string[];
      selectedOption: string;
      onSelect: (option: string) => void;
      getLabel: (option: string) => string;
    }) =>
      options.map(option => (
        <MockPressable
          key={option}
          testID="tab"
          accessibilityState={{selected: option === selectedOption}}
          onPress={() => onSelect(option)}>
          <MockText>{getLabel(option)}</MockText>
        </MockPressable>
      )),
  };
});
// The views below are tested on their own; here they only have to be
// reachable from the list.
jest.mock('@/components/reflections/ReflectionActionBar', () => {
  const {View: MockView} = require('react-native');
  return {
    ReflectionActionBar: (props: Record<string, unknown>) => (
      <MockView testID="action-bar" {...props} />
    ),
  };
});
jest.mock('@/components/reflections/ReflectionComments', () => {
  const {View: MockView} = require('react-native');
  return {
    ReflectionComments: (props: Record<string, unknown>) => (
      <MockView testID="comments" {...props} />
    ),
  };
});
jest.mock('@/components/reflections/ReflectionReportForm', () => {
  const {View: MockView} = require('react-native');
  return {
    ReflectionReportForm: (props: Record<string, unknown>) => (
      <MockView testID="report" {...props} />
    ),
  };
});
jest.mock('@/components/reflections/WriteReflectionForm', () => {
  const {View: MockView} = require('react-native');
  return {
    WriteReflectionForm: (props: Record<string, unknown>) => (
      <MockView testID="write" {...props} />
    ),
  };
});
// @ai-end

import {signIn} from '@/test-utils/reflectionForms'; // @ai
import {useReflectionBlocksStore} from '@/store/reflectionBlocksStore'; // @ai
import {useReflectionDraftsStore} from '@/store/reflectionDraftsStore'; // @ai
import {SheetBackContext, useSheetBackStack} from '../../sheetBack'; // @ai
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

let rendered: TestRenderer.ReactTestRenderer[] = [];

async function render() {
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(
      <CommunityReflectionsContent surahNumber={1} ayahNumber={1} />,
    );
  });
  rendered.push(tree);
  return tree;
}

afterEach(() => {
  act(() => rendered.forEach(tree => tree.unmount()));
  rendered = [];
});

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

// @ai-start
/** The rendered stand-ins with this testID (host nodes only). */
function hosts(tree: TestRenderer.ReactTestRenderer, testID: string) {
  return tree.root.findAll(
    node => typeof node.type === 'string' && node.props.testID === testID,
  );
}

describe('likes, comments, reports, writing and blocking', () => {
  beforeEach(() => {
    mockAvailable = true;
    act(() => useReflectionBlocksStore.setState({blocked: []}));
  });
  afterEach(() => {
    mockAvailable = false;
  });

  function pressText(tree: TestRenderer.ReactTestRenderer, label: string) {
    let node: TestRenderer.ReactTestInstance | null = tree.root.find(
      child => child.type === Text && child.props.children === label,
    );
    while (node && typeof node.props.onPress !== 'function') {
      node = node.parent;
    }
    node!.props.onPress();
  }

  it('hides reflections by blocked authors from the list and the count', async () => {
    act(() =>
      useReflectionBlocksStore.setState({
        blocked: [{handle: 'asidd', name: 'A Siddiqui', blockedAt: 1}],
      }),
    );
    mockProvider.mockResolvedValue([
      reflection,
      {
        ...reflection,
        id: '2',
        body: 'Kept',
        author: {name: 'B', handle: 'b', verified: false},
      },
    ]);
    const tree = await render();
    expect(texts(tree.root)).toContain('Kept');
    expect(texts(tree.root)).not.toContain(reflection.body);
    expect(hosts(tree, 'action-bar')).toHaveLength(1);
  });

  it('opens a reflection comments from its bar, and goes back', async () => {
    mockProvider.mockResolvedValue([reflection]);
    const tree = await render();
    await act(async () => {
      hosts(tree, 'action-bar')[0].props.onOpenComments();
    });
    expect(hosts(tree, 'comments')[0].props.postId).toBe(reflection.id);
    expect(mockCommentsOpened).toHaveBeenCalledWith(reflection);
    await act(async () => pressText(tree, 'Reflections'));
    expect(hosts(tree, 'comments')).toHaveLength(0);
    expect(hosts(tree, 'action-bar')).toHaveLength(1);
  });

  describe('back', () => {
    /** Renders inside a sheet's back stack, as VerseActionsSheet does. */
    async function renderInSheet() {
      const sheet: {stack?: ReturnType<typeof useSheetBackStack>} = {};
      function Sheet() {
        const stack = useSheetBackStack();
        sheet.stack = stack;
        return (
          <SheetBackContext.Provider value={stack}>
            <CommunityReflectionsContent surahNumber={1} ayahNumber={1} />
          </SheetBackContext.Provider>
        );
      }
      let tree!: TestRenderer.ReactTestRenderer;
      await act(async () => {
        tree = TestRenderer.create(<Sheet />);
      });
      rendered.push(tree);
      return {tree, back: () => sheet.stack!.handle(), stack: sheet.stack!};
    }

    afterEach(() => {
      jest.mocked(Alert.alert).mockRestore?.();
    });

    it('steps back to the list, and leaves the list to the sheet', async () => {
      mockProvider.mockResolvedValue([reflection]);
      const {tree, back} = await renderInSheet();
      await act(async () => {
        hosts(tree, 'action-bar')[0].props.onOpenComments();
      });
      let handled = false;
      await act(async () => {
        handled = back();
      });
      expect(handled).toBe(true);
      expect(hosts(tree, 'comments')).toHaveLength(0);
      expect(hosts(tree, 'action-bar')).toHaveLength(1);
      // On the list, the sheet itself steps back.
      expect(back()).toBe(false);
    });

    it('asks before a back press throws a draft away', async () => {
      const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
      mockProvider.mockResolvedValue([]);
      const {tree, back} = await renderInSheet();
      await act(async () => pressText(tree, 'Write a reflection'));
      await act(async () => {
        hosts(tree, 'write')[0].props.onDirtyChange(true);
      });
      await act(async () => {
        expect(back()).toBe(true);
      });
      // Still writing until the reader confirms.
      expect(hosts(tree, 'write')).toHaveLength(1);
      expect(alert).toHaveBeenCalledTimes(1);
      const buttons = alert.mock.calls[0][2]!;
      expect(buttons.map(button => button.text)).toEqual([
        'Keep editing',
        'Discard',
      ]);
      await act(async () => {
        buttons[1].onPress!();
      });
      expect(hosts(tree, 'write')).toHaveLength(0);
    });

    // @ai-start
    it('removes the saved draft only once the reader discards it', async () => {
      const alert = jest
        .spyOn(Alert, 'alert')
        .mockImplementation(() => undefined);
      act(() => signIn('account-1'));
      const drafts = useReflectionDraftsStore;
      const typed = () => drafts.getState().drafts['account-1']?.['1:1']?.text;
      drafts.setState({drafts: {}});
      drafts.getState().write('account-1', '1:1', 'A draft');
      mockProvider.mockResolvedValue([reflection]);
      const {tree, back, stack} = await renderInSheet();
      // Discarding a comment leaves the reflection being written alone.
      await act(async () => {
        hosts(tree, 'action-bar')[0].props.onOpenComments();
      });
      await act(async () => {
        hosts(tree, 'comments')[0].props.onDirtyChange(true);
      });
      act(() => stack.discardDrafts());
      expect(typed()).toBe('A draft');
      await act(async () => {
        hosts(tree, 'comments')[0].props.onDirtyChange(false);
      });
      await act(async () => {
        back();
      });
      // Back out of the form, and Discard.
      await act(async () => pressText(tree, 'Write a reflection'));
      await act(async () => {
        hosts(tree, 'write')[0].props.onDirtyChange(true);
      });
      await act(async () => {
        back();
      });
      expect(typed()).toBe('A draft');
      await act(async () => {
        alert.mock.calls[0][2]![1].onPress!();
      });
      expect(typed()).toBeUndefined();
      // Closing the whole sheet over it does the same.
      drafts.getState().write('account-1', '1:1', 'Another');
      await act(async () => pressText(tree, 'Write a reflection'));
      await act(async () => {
        hosts(tree, 'write')[0].props.onDirtyChange(true);
      });
      act(() => stack.discardDrafts());
      expect(typed()).toBeUndefined();
    });
    // @ai-end

    // @ai-start
    it('the row back asks an inner view first, as every Back does', async () => {
      mockProvider.mockResolvedValue([reflection]);
      const {tree, stack} = await renderInSheet();
      await act(async () => {
        hosts(tree, 'action-bar')[0].props.onOpenComments();
      });
      // The comments' report form takes the back press (ReflectionComments).
      const reportBack = jest.fn(() => true);
      const unregister = stack.register(reportBack);
      await act(async () => pressText(tree, 'Reflections'));
      expect(reportBack).toHaveBeenCalledTimes(1);
      expect(hosts(tree, 'comments')).toHaveLength(1);
      unregister();
      await act(async () => pressText(tree, 'Reflections'));
      expect(hosts(tree, 'comments')).toHaveLength(0);
    });

    it('tells the sheet about a draft, so a swipe can ask first', async () => {
      mockProvider.mockResolvedValue([]);
      const {tree, stack} = await renderInSheet();
      expect(stack.hasDraft()).toBe(false);
      await act(async () => pressText(tree, 'Write a reflection'));
      expect(stack.hasDraft()).toBe(false);
      await act(async () => {
        hosts(tree, 'write')[0].props.onDirtyChange(true);
      });
      expect(stack.hasDraft()).toBe(true);
    });
    // @ai-end

    it('the row back asks too', async () => {
      const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
      mockProvider.mockResolvedValue([reflection]);
      const tree = await render();
      await act(async () => {
        hosts(tree, 'action-bar')[0].props.onOpenComments();
      });
      await act(async () => {
        hosts(tree, 'comments')[0].props.onDirtyChange(true);
      });
      await act(async () => pressText(tree, 'Reflections'));
      expect(alert).toHaveBeenCalledTimes(1);
      expect(hosts(tree, 'comments')).toHaveLength(1);
    });
  });

  it('opens the report form from the bar', async () => {
    mockProvider.mockResolvedValue([reflection]);
    const tree = await render();
    await act(async () => {
      hosts(tree, 'action-bar')[0].props.onReport();
    });
    expect(hosts(tree, 'report')[0].props.postId).toBe(reflection.id);
  });

  it('counts reading time only while the list shows', async () => {
    mockProvider.mockResolvedValue([reflection]);
    const tree = await render();
    expect(mockContentTime.mock.lastCall![0]).not.toBeNull();
    await act(async () => {
      tree.root.findByProps({testID: 'action-bar'}).props.onReport();
    });
    expect(mockContentTime.mock.lastCall![0]).toBeNull();
    await act(async () => {
      tree.root.findByProps({testID: 'report'}).props.onDone();
    });
    expect(mockContentTime.mock.lastCall![0]).not.toBeNull();
  });

  it('offers Write a reflection on an ayah without reflections', async () => {
    mockProvider.mockResolvedValue([]);
    const tree = await render();
    await act(async () => pressText(tree, 'Write a reflection'));
    expect(hosts(tree, 'write')[0].props.verseKey).toBe('1:1');
  });

  it('offers no writing without Quran ID sync', async () => {
    mockAvailable = false;
    mockProvider.mockResolvedValue([]);
    const tree = await render();
    expect(texts(tree.root)).not.toContain('Write a reflection');
  });
});
// @ai-end

// @ai-start
describe('the Reflections and Lessons tabs', () => {
  const listByType = jest.fn<
    ReturnType<NonNullable<CommunityReflectionsProvider['listByType']>>,
    Parameters<NonNullable<CommunityReflectionsProvider['listByType']>>
  >();

  const post = (
    id: string,
    type: 'reflection' | 'lesson' = 'reflection',
  ): CommunityReflection => ({
    ...reflection,
    id,
    type,
    body: `${type} ${id}`,
    author: {name: `Author ${id}`, handle: `h${id}`, verified: false},
  });

  /** Answers each type's pages; a missing page fails. */
  function serve(
    pages: Record<'reflection' | 'lesson', CommunityReflection[][]>,
  ) {
    listByType.mockImplementation(async (_surah, _ayah, type, page) => {
      const reflections = pages[type][page - 1];
      if (!reflections) throw new Error('Reflections 503');
      return {reflections, more: page < pages[type].length};
    });
  }

  beforeEach(() => {
    listByType.mockReset();
    mockProvider.listByType = listByType;
    act(() => useReflectionBlocksStore.setState({blocked: []}));
  });
  afterEach(() => {
    mockProvider.listByType = undefined;
  });

  /** What the reader sees: not the lists kept behind the one in front. */
  function seen(tree: TestRenderer.ReactTestRenderer) {
    return tree.root
      .findAll(node => node.type === Text)
      .filter(node => {
        for (let up = node.parent; up; up = up.parent) {
          if (up.props.accessibilityElementsHidden === true) return false;
        }
        return true;
      });
  }
  const seenTexts = (tree: TestRenderer.ReactTestRenderer) =>
    seen(tree).map(node => [node.props.children].flat().join(''));

  async function press(tree: TestRenderer.ReactTestRenderer, label: string) {
    let node: TestRenderer.ReactTestInstance | null =
      seen(tree).find(text => text.props.children === label) ?? null;
    while (node && typeof node.props.onPress !== 'function') node = node.parent;
    if (!node) throw new Error(`no "${label}" to press`);
    const {onPress} = node.props;
    await act(async () => onPress());
  }

  it('opens on Reflections and asks for lessons only when their tab opens', async () => {
    serve({reflection: [[post('1')]], lesson: [[post('2', 'lesson')]]});
    const tree = await render();
    expect(seenTexts(tree)).toEqual([
      '1:1',
      'Reflections',
      'Lessons',
      '1 reflection',
      'Author 1',
      'reflection 1',
      'Open reflection',
    ]);
    expect(listByType.mock.calls).toEqual([
      [1, 1, 'reflection', 1, 'en', {refresh: true}],
    ]);

    await press(tree, 'Lessons');
    // No "Lesson" label on a post here: the tab says it.
    expect(seenTexts(tree)).toEqual([
      '1:1',
      'Reflections',
      'Lessons',
      '1 lesson',
      'Author 2',
      'lesson 2',
      'Open lesson',
    ]);
    await press(tree, 'Reflections');
    await press(tree, 'Lessons');
    expect(listByType).toHaveBeenCalledTimes(2);
    expect(mockProvider).not.toHaveBeenCalled();
  });

  it('pages each tab on its own and keeps what it loaded', async () => {
    serve({
      reflection: [
        [post('1'), post('2')],
        [post('2'), post('3')],
      ],
      lesson: [[post('4', 'lesson')], [post('5', 'lesson')]],
    });
    const tree = await render();
    await press(tree, 'Show more');
    // Listed once, although the second page repeats it.
    expect(seenTexts(tree).filter(text => /^reflection/.test(text))).toEqual([
      'reflection 1',
      'reflection 2',
      'reflection 3',
    ]);
    expect(seenTexts(tree)).not.toContain('Show more');

    await press(tree, 'Lessons');
    expect(seenTexts(tree)).toContain('Show more');
    expect(seenTexts(tree)).not.toContain('lesson 5');
    await press(tree, 'Reflections');
    expect(seenTexts(tree)).toContain('3 reflections');
    expect(listByType).toHaveBeenCalledTimes(3);
  });

  it("asks for later pages in the first page's language", async () => {
    listByType
      .mockResolvedValueOnce({
        reflections: [post('1')],
        more: true,
        language: 'ar',
      })
      .mockResolvedValueOnce({reflections: [post('2')], more: false});
    const tree = await render();
    await press(tree, 'Show more');
    expect(listByType.mock.calls.map(call => [call[3], call[4]])).toEqual([
      [1, 'en'],
      [2, 'ar'],
    ]);
  });

  it('looks likes up only for the posts in front', async () => {
    serve({reflection: [[post('1')]], lesson: [[post('2', 'lesson')]]});
    const tree = await render();
    const inFront = () =>
      Object.fromEntries(
        hosts(tree, 'action-bar').map(bar => [
          bar.props.reflection.id,
          bar.props.inFront,
        ]),
      );
    expect(inFront()).toEqual({1: true});
    await press(tree, 'Lessons');
    expect(inFront()).toEqual({1: false, 2: true});
    await act(async () => {
      hosts(tree, 'action-bar')
        .find(bar => bar.props.reflection.id === '2')!
        .props.onOpenComments();
    });
    expect(inFront()).toEqual({1: false, 2: false});
  });

  it('shows a failed page under its own list, and tries it again', async () => {
    const pages = {
      reflection: [[post('1')]],
      lesson: [[post('2', 'lesson')]],
    };
    serve(pages);
    listByType.mockResolvedValueOnce({reflections: [post('1')], more: true});
    const tree = await render();
    await press(tree, 'Show more');
    expect(seenTexts(tree)).toEqual(
      expect.arrayContaining(['reflection 1', "Couldn't load reflections."]),
    );
    await press(tree, 'Lessons');
    expect(seenTexts(tree)).toContain('lesson 2');
    expect(seenTexts(tree)).not.toContain('Try again');

    await press(tree, 'Reflections');
    pages.reflection.push([post('3')]);
    await press(tree, 'Try again');
    expect(seenTexts(tree)).toContain('reflection 3');
    expect(seenTexts(tree)).not.toContain("Couldn't load reflections.");
  });

  it('fails and retries one tab without touching the other', async () => {
    const pages = {
      reflection: [[post('1')]],
      lesson: [] as CommunityReflection[][],
    };
    serve(pages);
    const tree = await render();
    await press(tree, 'Lessons');
    expect(seenTexts(tree)).toContain("Couldn't load lessons.");
    await press(tree, 'Reflections');
    expect(seenTexts(tree)).toContain('reflection 1');

    await press(tree, 'Lessons');
    pages.lesson.push([post('2', 'lesson')]);
    await press(tree, 'Try again');
    expect(seenTexts(tree)).toContain('lesson 2');
    expect(
      listByType.mock.calls.filter(call => call[2] === 'reflection'),
    ).toHaveLength(1);
  });

  it('says a tab is empty and offers the other one, without switching', async () => {
    serve({reflection: [[]], lesson: [[post('2', 'lesson')]]});
    const tree = await render();
    expect(seenTexts(tree)).toEqual([
      '1:1',
      'Reflections',
      'Lessons',
      'No reflections yet',
      'See lessons',
    ]);
    await press(tree, 'See lessons');
    expect(seenTexts(tree)).toContain('lesson 2');
    expect(
      hosts(tree, 'tab').map(tab => tab.props.accessibilityState.selected),
    ).toEqual([false, true]);
  });

  it('offers the next page when every post of a page is by a blocked author', async () => {
    act(() =>
      useReflectionBlocksStore.setState({
        blocked: [{handle: 'h1', name: 'Author 1', blockedAt: 1}],
      }),
    );
    serve({reflection: [[post('1')], [post('2')]], lesson: [[]]});
    const tree = await render();
    expect(seenTexts(tree)).not.toContain('No reflections yet');
    await press(tree, 'Show more');
    expect(seenTexts(tree)).toContain('reflection 2');
  });

  it('labels a lesson on its comments, and goes back to the same lessons', async () => {
    serve({
      reflection: [[post('1')]],
      lesson: [[post('2', 'lesson')], [post('3', 'lesson')]],
    });
    const tree = await render();
    await press(tree, 'Lessons');
    await press(tree, 'Show more');
    await act(async () => {
      tree.root
        .findAllByProps({testID: 'action-bar'})
        .find(bar => bar.props.reflection.id === '3')!
        .props.onOpenComments();
    });
    expect(hosts(tree, 'comments')[0].props.postId).toBe('3');
    expect(seenTexts(tree)).toContain('Lesson');
    // The row back, named after the tab it returns to.
    await press(tree, 'Lessons');
    expect(hosts(tree, 'comments')).toHaveLength(0);
    expect(seenTexts(tree)).toEqual(
      expect.arrayContaining(['lesson 2', 'lesson 3']),
    );
    expect(listByType).toHaveBeenCalledTimes(3);
  });

  it('offers writing in both tabs', async () => {
    mockAvailable = true;
    serve({reflection: [[post('1')]], lesson: [[]]});
    const tree = await render();
    expect(seenTexts(tree)).toContain('Write a reflection');
    await press(tree, 'Lessons');
    await press(tree, 'Write a reflection');
    expect(hosts(tree, 'write')[0].props.verseKey).toBe('1:1');
    mockAvailable = false;
  });

  it('counts the time in each tab for its own kind, and none in an empty one', async () => {
    serve({reflection: [[post('1')]], lesson: [[post('2', 'lesson')]]});
    const tree = await render();
    const counted = () => mockContentTime.mock.lastCall![0];
    expect(counted()).toEqual({
      name: 'reflections_reading_time',
      props: {ayah_key: '1:1', languages: ['en']},
    });
    await press(tree, 'Lessons');
    expect(counted()).toEqual({
      name: 'lessons_reading_time',
      props: {ayah_key: '1:1', languages: ['en']},
    });
    await press(tree, 'Reflections');
    expect(counted().name).toBe('reflections_reading_time');

    serve({reflection: [[]], lesson: [[]]});
    await render();
    expect(counted()).toBeNull();
  });

  it('keeps one list for a provider that does not list by type', async () => {
    mockProvider.listByType = undefined;
    mockProvider.mockResolvedValue([post('1'), post('2', 'lesson')]);
    const tree = await render();
    expect(hosts(tree, 'tab')).toHaveLength(0);
    expect(seenTexts(tree)).toEqual(
      expect.arrayContaining(['reflection 1', 'lesson 2', 'Lesson']),
    );
  });
});
// @ai-end
