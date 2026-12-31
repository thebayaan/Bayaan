// @ai-generated
/**
 * The Community Reflections popup: opening it asks the provider past any
 * failure backoff, a failure offers Retry, and each reflection is read as
 * text with a separate labelled link.
 */
import React from 'react';
import {Alert, Linking, StyleSheet, Text} from 'react-native';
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
