// @ai-generated
/**
 * The inline QuranReflect card under an ayah: what it shows, that it shows
 * nothing until and unless there is a reflection, that a recycled row never
 * shows the previous ayah's reflection, and that only web links open.
 */
import React from 'react';
import {Linking, StyleSheet, Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import i18n from '@/i18n';
import type {
  CommunityReflection,
  CommunityReflectionsRequestOptions,
} from '@/types/CommunityReflection';

const mockProvider = jest.fn<
  Promise<CommunityReflection[]>,
  [number, number, string?, CommunityReflectionsRequestOptions?]
>();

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
const mockShowSheet = jest.fn((..._args: unknown[]) => Promise.resolve());
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: (...args: unknown[]) => mockShowSheet(...args)},
}));
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
const mockCommentsOpened = jest.fn();
jest.mock('@/services/analytics/qf/qfReflectEvents', () => ({
  qfReflectCommentsOpened: (...args: unknown[]) => mockCommentsOpened(...args),
}));
// The bar is tested on its own; here it only has to be wired up.
jest.mock('@/components/reflections/ReflectionActionBar', () => {
  const {View: MockView} = require('react-native');
  return {
    ReflectionActionBar: (props: Record<string, unknown>) => (
      <MockView testID="action-bar" {...props} />
    ),
  };
});
// @ai-end

import {useReflectionBlocksStore} from '@/store/reflectionBlocksStore'; // @ai
import {createQuranReflectProvider} from '@/services/reflections/quranReflectProvider';
import {ReflectionLinkContext} from '../reflectionLinkAction';
import {
  FETCH_DELAY_MS,
  QuranReflectAyahReflection,
} from '../QuranReflectAyahReflection';

function reflection(
  overrides: Partial<CommunityReflection> = {},
): CommunityReflection {
  return {
    id: '10023',
    author: {name: 'A Siddiqui', handle: 'Asidd', verified: true},
    body: 'Imagine sitting in a room that has no internet connection.',
    likesCount: 142,
    commentsCount: 4,
    publishedAt: '2021-09-11T00:00:00.000Z',
    url: 'https://quranreflect.com/posts/10023',
    language: 'en',
    ...overrides,
  };
}

function deferred() {
  let resolve!: (value: CommunityReflection[]) => void;
  const promise = new Promise<CommunityReflection[]>(r => {
    resolve = r;
  });
  return {promise, resolve};
}

function texts(
  tree: TestRenderer.ReactTestRenderer | TestRenderer.ReactTestInstance,
): string[] {
  const root = 'root' in tree ? tree.root : tree;
  return root
    .findAll(node => node.type === Text)
    .map(node => [node.props.children].flat().join(''));
}

/** Lets the row dwell long enough to ask, then settles the answer. */
async function dwell(ms = FETCH_DELAY_MS) {
  await act(async () => {
    jest.advanceTimersByTime(ms);
  });
}

async function render(surahNumber: number, ayahNumber: number) {
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(
      <QuranReflectAyahReflection
        surahNumber={surahNumber}
        ayahNumber={ayahNumber}
      />,
    );
  });
  await dwell();
  return tree;
}

beforeEach(() => {
  jest.useFakeTimers();
  mockProvider.mockReset();
});

afterEach(() => {
  jest.useRealTimers();
});

it('asks only after the row has stayed for the delay', async () => {
  mockProvider.mockResolvedValue([reflection()]);
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(
      <QuranReflectAyahReflection surahNumber={1} ayahNumber={1} />,
    );
  });
  await dwell(FETCH_DELAY_MS - 1);
  expect(mockProvider).not.toHaveBeenCalled();
  await dwell(1);
  expect(mockProvider).toHaveBeenCalledTimes(1);
  expect(texts(tree)).toContain('A Siddiqui');
});

it('waits while the row is off screen and asks once it has been visible for the delay', async () => {
  mockProvider.mockResolvedValue([reflection()]);
  const card = (isVisible: boolean) => (
    <QuranReflectAyahReflection
      surahNumber={1}
      ayahNumber={1}
      isVisible={isVisible}
    />
  );
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(card(false));
  });
  // Drawn ahead of the reader: never asks, however long it stays mounted.
  await dwell(10_000);
  expect(mockProvider).not.toHaveBeenCalled();

  // Scrolled into view, then away before the wait ends: still nothing.
  await act(async () => {
    tree.update(card(true));
  });
  await dwell(FETCH_DELAY_MS - 100);
  await act(async () => {
    tree.update(card(false));
  });
  await dwell(FETCH_DELAY_MS);
  expect(mockProvider).not.toHaveBeenCalled();

  // On screen for the whole wait: asks once.
  await act(async () => {
    tree.update(card(true));
  });
  await dwell();
  expect(mockProvider).toHaveBeenCalledTimes(1);
  expect(texts(tree)).toContain('A Siddiqui');

  // Leaving and coming back keeps the answer and asks nothing more.
  await act(async () => {
    tree.update(card(false));
  });
  await act(async () => {
    tree.update(card(true));
  });
  await dwell();
  expect(mockProvider).toHaveBeenCalledTimes(1);
  expect(texts(tree)).toContain('A Siddiqui');
});

it('sends nothing for rows scrolled past or recycled within the delay', async () => {
  mockProvider.mockResolvedValue([reflection()]);
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(
      <QuranReflectAyahReflection surahNumber={2} ayahNumber={1} />,
    );
  });
  for (let ayah = 2; ayah <= 5; ayah += 1) {
    await dwell(100);
    await act(async () => {
      tree.update(
        <QuranReflectAyahReflection surahNumber={2} ayahNumber={ayah} />,
      );
    });
  }
  await dwell(100);
  await act(async () => {
    tree.unmount();
  });
  await dwell(FETCH_DELAY_MS);
  expect(mockProvider).not.toHaveBeenCalled();
});

it('shows the top reflection with its author and a QuranReflect link', async () => {
  mockProvider.mockResolvedValue([
    reflection(),
    reflection({id: '2', body: 'Second'}),
  ]);
  const tree = await render(1, 1);

  expect(mockProvider).toHaveBeenCalledWith(1, 1, 'en', {
    signal: expect.any(AbortSignal),
  });
  expect(texts(tree)).toEqual([
    'Reflection',
    'Imagine sitting in a room that has no internet connection.',
    'A Siddiqui',
    'Read on QuranReflect',
  ]);
  const heading = tree.root.findByProps({children: 'Reflection'});
  expect(StyleSheet.flatten(heading.props.style).textTransform).toBeUndefined();
  const link = tree.root.findByProps({accessibilityRole: 'link'});
  expect(link.props.accessibilityLabel).toBe(
    "Open A Siddiqui's reflection on QuranReflect",
  );

  const card = tree.root.findByProps({accessible: false});
  const openURL = jest.spyOn(Linking, 'openURL').mockResolvedValue(undefined);
  act(() => {
    link.props.onPress();
  });
  act(() => {
    card.props.onPress();
  });
  expect(openURL).toHaveBeenNthCalledWith(
    1,
    'https://quranreflect.com/posts/10023',
  );
  expect(openURL).toHaveBeenNthCalledWith(
    2,
    'https://quranreflect.com/posts/10023',
  );
  openURL.mockRestore();
});

it('labels a lesson, for sight and for screen readers', async () => {
  mockProvider.mockResolvedValue([reflection({type: 'lesson'})]);
  const tree = await render(1, 1);

  expect(texts(tree)).toEqual([
    'Lesson',
    'Imagine sitting in a room that has no internet connection.',
    'A Siddiqui',
    'Read on QuranReflect',
  ]);
  const chip = tree.root.findByProps({children: 'Lesson'});
  expect(StyleSheet.flatten(chip.props.style).textTransform).toBeUndefined();
  expect(
    tree.root.findByProps({accessibilityRole: 'link'}).props.accessibilityLabel,
  ).toBe("Open A Siddiqui's lesson on QuranReflect");
});

it('leaves the excerpt and author readable by screen readers', async () => {
  mockProvider.mockResolvedValue([reflection()]);
  const tree = await render(1, 1);

  // The card is a tap target only; it does not fold its text into one label.
  const card = tree.root.findByProps({accessible: false});
  expect(card.props.accessibilityLabel).toBeUndefined();
  expect(texts(card)).toContain(
    'Imagine sitting in a room that has no internet connection.',
  );
  // The only labelled control is the link, and it holds just its own text.
  const link = tree.root.findByProps({accessibilityRole: 'link'});
  expect(texts(link)).toEqual(['Read on QuranReflect']);
  expect(
    tree.root.findAll(
      node =>
        typeof node.type === 'string' &&
        node.props.accessibilityLabel !== undefined,
    ),
  ).toHaveLength(1);
});

it('renders nothing while loading, for an ayah without reflections, or on failure', async () => {
  const pending = deferred();
  mockProvider.mockReturnValueOnce(pending.promise);
  const loading = await render(2, 255);
  expect(loading.toJSON()).toBeNull();

  mockProvider.mockResolvedValueOnce([]);
  expect((await render(2, 256)).toJSON()).toBeNull();

  mockProvider.mockRejectedValueOnce(new Error('reflections_503'));
  expect((await render(2, 257)).toJSON()).toBeNull();
});

function visibleCard(ayahNumber: number, isVisible: boolean) {
  return (
    <QuranReflectAyahReflection
      surahNumber={1}
      ayahNumber={ayahNumber}
      isVisible={isVisible}
    />
  );
}

/** The row leaves the screen and comes back for a full wait. */
async function scrollAwayAndBack(
  tree: TestRenderer.ReactTestRenderer,
  ayahNumber: number,
) {
  await act(async () => {
    tree.update(visibleCard(ayahNumber, false));
  });
  await act(async () => {
    tree.update(visibleCard(ayahNumber, true));
  });
  await dwell();
}

it('asks again on the next visible wait after a failure', async () => {
  mockProvider
    .mockRejectedValueOnce(new Error('Reflections 503'))
    .mockResolvedValueOnce([reflection()]);
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(visibleCard(1, true));
  });
  await dwell();
  expect(tree.toJSON()).toBeNull();
  expect(mockProvider).toHaveBeenCalledTimes(1);

  await scrollAwayAndBack(tree, 1);
  expect(mockProvider).toHaveBeenCalledTimes(2);
  expect(texts(tree)).toContain('A Siddiqui');
});

it('does not retry on its own while the row stays on screen', async () => {
  mockProvider.mockRejectedValue(new Error('Reflections paused'));
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(visibleCard(1, true));
  });
  await dwell();
  await dwell(60_000);
  expect(mockProvider).toHaveBeenCalledTimes(1);
  expect(tree.toJSON()).toBeNull();
  act(() => tree.unmount());
});

it('asks again in the new language after a language change', async () => {
  mockProvider.mockResolvedValue([reflection()]);
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(visibleCard(1, true));
  });
  await dwell();
  expect(mockProvider).toHaveBeenLastCalledWith(1, 1, 'en', {
    signal: expect.any(AbortSignal),
  });

  mockProvider.mockResolvedValue([reflection({body: 'بالعربية'})]);
  try {
    await act(async () => {
      await i18n.changeLanguage('ar');
    });
    // Until the new answer lands, the old language's reflection is gone.
    expect(tree.toJSON()).toBeNull();
    await dwell();
    expect(mockProvider).toHaveBeenLastCalledWith(1, 1, 'ar', {
      signal: expect.any(AbortSignal),
    });
    expect(texts(tree)).toContain('بالعربية');
  } finally {
    await act(async () => {
      await i18n.changeLanguage('en');
    });
  }
});

it('does not ask again after an empty answer', async () => {
  mockProvider.mockResolvedValue([]);
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(visibleCard(1, true));
  });
  await dwell();
  await scrollAwayAndBack(tree, 1);
  expect(mockProvider).toHaveBeenCalledTimes(1);
  expect(tree.toJSON()).toBeNull();
});

it('retries after the pause, and shows what the popup fetched meanwhile', async () => {
  const clock = {now: 0};
  const responses: Array<() => Response> = [
    // Ayah 1:1, inline: busy, pause every request for 60 s.
    () =>
      new Response(JSON.stringify({error: {code: 'QF_RATE_LIMITED'}}), {
        status: 503,
        headers: {'Retry-After': '60'},
      }),
    // Ayah 1:1, from the popup during the pause.
    () =>
      new Response(
        JSON.stringify({data: {reflections: [reflection({body: 'Popup'})]}}),
      ),
    // Ayah 1:2, inline once the pause is over.
    () =>
      new Response(
        JSON.stringify({data: {reflections: [reflection({body: 'Later'})]}}),
      ),
  ];
  const fetchImpl = jest.fn(async () => {
    const next = responses.shift();
    if (!next) throw new Error('unexpected request');
    return next();
  });
  const provider = createQuranReflectProvider({
    fetchImpl,
    now: () => clock.now,
    resolveBase: () => 'https://api.bayaan.test',
    apiKey: () => 'key',
  });
  mockProvider.mockImplementation((surah, ayah, locale, options) =>
    provider(surah, ayah, locale, options),
  );

  let first!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    first = TestRenderer.create(visibleCard(1, true));
  });
  await dwell();
  expect(first.toJSON()).toBeNull();

  // Another row during the pause: rejected without a request, unanswered.
  let second!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    second = TestRenderer.create(visibleCard(2, true));
  });
  await dwell();
  expect(second.toJSON()).toBeNull();
  expect(fetchImpl).toHaveBeenCalledTimes(1);

  // The reader opens the popup on 1:1; its answer is cached.
  await act(async () => {
    await provider(1, 1, undefined, {refresh: true});
  });
  await scrollAwayAndBack(first, 1);
  expect(texts(first)).toContain('Popup');
  expect(fetchImpl).toHaveBeenCalledTimes(2);

  // After the pause, the next visible wait on 1:2 asks and shows it.
  clock.now = 60_001;
  await scrollAwayAndBack(second, 2);
  expect(texts(second)).toContain('Later');
  expect(fetchImpl).toHaveBeenCalledTimes(3);
});

it("never shows the previous ayah's reflection in a recycled row", async () => {
  const first = deferred();
  const second = deferred();
  mockProvider
    .mockReturnValueOnce(first.promise)
    .mockReturnValueOnce(second.promise);
  const tree = await render(2, 255);

  await act(async () => {
    tree.update(
      <QuranReflectAyahReflection surahNumber={2} ayahNumber={256} />,
    );
  });
  await dwell();
  await act(async () => {
    first.resolve([reflection({body: 'Stale ayah 255'})]);
  });
  expect(tree.toJSON()).toBeNull();

  await act(async () => {
    second.resolve([reflection({body: 'Ayah 256'})]);
  });
  expect(texts(tree)).toContain('Ayah 256');
  expect(texts(tree)).not.toContain('Stale ayah 255');
});

it('opens https links only, not http ones', async () => {
  mockProvider.mockResolvedValue([
    reflection({url: 'http://quranreflect.com/posts/10023'}),
  ]);
  const tree = await render(1, 2);
  expect(tree.root.findAllByProps({accessibilityRole: 'link'})).toHaveLength(0);
  const card = tree.root.findByProps({accessible: false});
  expect(card.props.disabled).toBe(true);
});

it('aborts its request when the row leaves the screen or unmounts', async () => {
  mockProvider.mockReturnValue(new Promise(() => undefined));
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(
      <QuranReflectAyahReflection surahNumber={1} ayahNumber={1} />,
    );
  });
  await dwell();
  const first = mockProvider.mock.calls[0]?.[3]?.signal;
  expect(first?.aborted).toBe(false);
  await act(async () => {
    tree.update(
      <QuranReflectAyahReflection
        surahNumber={1}
        ayahNumber={1}
        isVisible={false}
      />,
    );
  });
  expect(first?.aborted).toBe(true);

  await act(async () => {
    tree.update(<QuranReflectAyahReflection surahNumber={1} ayahNumber={1} />);
  });
  await dwell();
  const second = mockProvider.mock.calls[1]?.[3]?.signal;
  await act(async () => {
    tree.unmount();
  });
  expect(second?.aborted).toBe(true);
});

it('asks again when the pause ends while the row stays on screen', async () => {
  let resume!: () => void;
  const resumed = new Promise<void>(resolve => {
    resume = resolve;
  });
  mockProvider
    .mockRejectedValueOnce(Object.assign(new Error('paused'), {resumed}))
    .mockResolvedValueOnce([reflection({body: 'After the pause'})]);
  const tree = await render(1, 3);
  expect(tree.toJSON()).toBeNull();
  expect(mockProvider).toHaveBeenCalledTimes(1);

  await act(async () => {
    resume();
  });
  await dwell();
  expect(mockProvider).toHaveBeenCalledTimes(2);
  expect(texts(tree)).toContain('After the pause');
});

it('does not ask again after the pause once the row has left the screen', async () => {
  let resume!: () => void;
  const resumed = new Promise<void>(resolve => {
    resume = resolve;
  });
  mockProvider.mockRejectedValueOnce(
    Object.assign(new Error('paused'), {resumed}),
  );
  const tree = await render(1, 4);
  await act(async () => {
    tree.update(
      <QuranReflectAyahReflection
        surahNumber={1}
        ayahNumber={4}
        isVisible={false}
      />,
    );
  });
  await act(async () => {
    resume();
  });
  await dwell();
  expect(mockProvider).toHaveBeenCalledTimes(1);
});

it('does not open a link that is not a web link', async () => {
  mockProvider.mockResolvedValue([
    reflection({url: 'intent://quranreflect.com/posts/10023'}),
  ]);
  const tree = await render(1, 2);
  expect(tree.root.findAllByProps({accessibilityRole: 'link'})).toHaveLength(0);
  expect(texts(tree)).not.toContain('Read on QuranReflect');
  const card = tree.root.findByProps({accessible: false});
  expect(card.props.disabled).toBe(true);
  const openURL = jest.spyOn(Linking, 'openURL').mockResolvedValue(undefined);
  act(() => {
    card.props.onPress();
  });
  expect(openURL).not.toHaveBeenCalled();
  openURL.mockRestore();
});

it('hands its link to the verse row, for VoiceOver, while it shows one', async () => {
  mockProvider.mockResolvedValue([reflection({type: 'lesson'})]);
  const unregister = jest.fn();
  const register = jest.fn(() => unregister);
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(
      <ReflectionLinkContext.Provider value={register}>
        <QuranReflectAyahReflection surahNumber={1} ayahNumber={1} />
      </ReflectionLinkContext.Provider>,
    );
  });
  expect(register).not.toHaveBeenCalled();
  await dwell();
  expect(register).toHaveBeenCalledTimes(1);
  const [link] = register.mock.calls[0] as unknown as [
    {verseKey: string; label: string; open: () => void},
  ];
  expect(link.verseKey).toBe('1:1');
  expect(link.label).toBe("Open A Siddiqui's lesson on QuranReflect");
  const openURL = jest.spyOn(Linking, 'openURL').mockResolvedValue(undefined);
  act(() => link.open());
  expect(openURL).toHaveBeenCalledWith(reflection().url);
  openURL.mockRestore();
  act(() => tree.unmount());
  expect(unregister).toHaveBeenCalledTimes(1);
});

// @ai-start
/** The rendered stand-ins with this testID (host nodes only). */
function hosts(tree: TestRenderer.ReactTestRenderer, testID: string) {
  return tree.root.findAll(
    node => typeof node.type === 'string' && node.props.testID === testID,
  );
}

describe('blocking and actions', () => {
  beforeEach(() => {
    act(() => useReflectionBlocksStore.setState({blocked: []}));
    mockShowSheet.mockClear();
  });

  it("skips a blocked author's reflection and shows the next one", async () => {
    act(() =>
      useReflectionBlocksStore.setState({
        blocked: [{handle: 'asidd', name: 'A Siddiqui', blockedAt: 1}],
      }),
    );
    mockProvider.mockResolvedValue([
      reflection(),
      reflection({
        id: '2',
        body: 'Second',
        author: {name: 'B', handle: 'b', verified: false},
      }),
    ]);
    const tree = await render(1, 1);
    expect(texts(tree)).toContain('Second');
    expect(texts(tree)).not.toContain(reflection().body);
  });

  it('shows nothing when every author is blocked, and returns on unblock', async () => {
    act(() =>
      useReflectionBlocksStore.setState({
        blocked: [{handle: 'Asidd', name: 'A Siddiqui', blockedAt: 1}],
      }),
    );
    mockProvider.mockResolvedValue([reflection()]);
    const tree = await render(1, 1);
    expect(tree.toJSON()).toBeNull();
    await act(async () => {
      useReflectionBlocksStore.setState({blocked: []});
    });
    expect(texts(tree)).toContain(reflection().body);
  });

  it('opens comments and the report form in the reflection sheet', async () => {
    mockProvider.mockResolvedValue([reflection()]);
    const tree = await render(1, 1);
    const bar = hosts(tree, 'action-bar')[0];
    expect(bar.props.compact).toBe(true);
    expect(bar.props.surface).toBe('quran_reader');
    // Its buttons are offered as actions of the verse row (VoiceOver).
    expect(bar.props.rowActionsVerseKey).toBe('1:1');
    await act(async () => {
      bar.props.onOpenComments();
      bar.props.onReport();
    });
    // Only opening the comments is an event.
    expect(mockCommentsOpened).toHaveBeenCalledTimes(1);
    expect(mockCommentsOpened).toHaveBeenCalledWith(reflection());
    expect(mockShowSheet).toHaveBeenNthCalledWith(1, 'reflection', {
      payload: {reflection: reflection(), mode: 'comments'},
    });
    expect(mockShowSheet).toHaveBeenNthCalledWith(2, 'reflection', {
      payload: {reflection: reflection(), mode: 'report'},
    });
  });
});
// @ai-end
