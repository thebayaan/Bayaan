// @ai-generated
// Qariah (#531, option B): the "Memorize with me" chip and Listen row. A
// reciter shows them only when its catalog entry has the tag
// `memorize-with-me`. The shipped catalog has no tags, so every screen stays
// as it was. Approved mock: planning/ux/531-memorize-with-me/decision.md.
import React from 'react';
import {Text} from 'react-native';
import TestRenderer, {act, type ReactTestRenderer} from 'react-test-renderer';
import {RECITERS, type Reciter} from '@/data/reciterData';
import {
  MEMORIZE_WITH_ME_TAG,
  getMemorizeWithMeReciters,
  isMemorizeWithMe,
} from '@/data/qariahReciterCollections';
import type {Theme} from '@/utils/themeUtils';

const mockTheme = {
  colors: {
    text: '#111111',
    textSecondary: '#666666',
    background: '#ffffff',
  },
  fonts: {regular: 'r', medium: 'm', semiBold: 's'},
};

jest.mock('@/hooks/useTheme', () => ({useTheme: () => ({theme: mockTheme})}));
jest.mock('react-i18next', () => ({
  useTranslation: () => ({
    t: (key: string, opts?: {count?: number}) =>
      opts?.count !== undefined ? `${key}:${opts.count}` : key,
  }),
}));
jest.mock('@/i18n/format', () => ({
  getReciterDisplayName: (r: {name: string}) => r.name,
  getSurahDisplayName: (s: {name: string}) => s.name,
}));
jest.mock('react-native-svg', () => {
  const {View: MockView} = jest.requireActual('react-native');
  const Stub = ({children}: {children?: unknown}) => (
    <MockView>{children as React.ReactNode}</MockView>
  );
  return {__esModule: true, default: Stub, Circle: Stub, Path: Stub};
});
// Stand-in for expo-router's Link. Like the real `asChild` Link, it rejects
// an array style on its child (standing rule, S52).
jest.mock('expo-router', () => {
  const {View: MockView} = jest.requireActual('react-native');
  const MockLink = ({
    children,
    href,
  }: {
    children: {props?: {style?: unknown}};
    href: unknown;
  }) => {
    if (Array.isArray(children?.props?.style)) {
      throw new Error('Link asChild: array style on the child');
    }
    return (
      <MockView testID="profile-link" href={href}>
        {children as unknown as React.ReactNode}
      </MockView>
    );
  };
  MockLink.AppleZoom = ({children}: {children: unknown}) => children;
  return {Link: MockLink, useRouter: () => ({push: jest.fn()})};
});
jest.mock('expo-glass-effect', () => ({
  GlassView: ({children}: {children: unknown}) => children,
}));
jest.mock('@/hooks/useGlassProps', () => ({
  USE_GLASS: false,
  useGlassColorScheme: () => 'light',
}));
jest.mock('@/components/ReciterImage', () => ({ReciterImage: () => null}));
jest.mock('@/components/Icons', () => ({PlayIcon: () => null}));
jest.mock('@expo/vector-icons', () => ({
  Ionicons: () => null,
  MaterialIcons: () => null,
  Feather: () => null,
}));

const theme = mockTheme as unknown as Theme;

function reciter(id: string, tags?: string[]): Reciter {
  return {
    id,
    name: `Qariah ${id}`,
    date: null,
    image_url: null,
    rewayat: [
      {
        id: `${id}-hafs`,
        reciter_id: id,
        name: "Hafs A'n Assem",
        style: 'murattal',
        server: 'https://example.invalid',
        surah_total: 1,
        surah_list: [1],
        source_type: 'test',
        created_at: '2026-01-01',
      },
    ],
    ...(tags ? {tags} : {}),
  };
}

// A test catalog that tags two reciters.
const TEST_CATALOG: Reciter[] = [
  reciter('a', [MEMORIZE_WITH_ME_TAG]),
  reciter('b'),
  reciter('c', ['other-tag', MEMORIZE_WITH_ME_TAG]),
  reciter('d', ['other-tag']),
];

let mounted: ReactTestRenderer | undefined;
function render(
  element: Parameters<typeof TestRenderer.create>[0],
): ReactTestRenderer {
  act(() => {
    mounted = TestRenderer.create(element);
  });
  if (!mounted) throw new Error('not rendered');
  return mounted;
}
afterEach(() => {
  act(() => mounted?.unmount());
  mounted = undefined;
});

function badges(r: ReactTestRenderer) {
  return r.root.findAll(
    n =>
      (n.type as unknown) === 'View' &&
      n.props.testID === 'memorize-with-me-badge',
  );
}
function texts(r: ReactTestRenderer): string[] {
  const text: unknown = Text;
  return r.root
    .findAll(n => n.type === text)
    .map(n => [n.props.children].flat().join(''));
}

describe('the memorize-with-me tag', () => {
  it('selects only the tagged reciters', () => {
    expect(getMemorizeWithMeReciters(TEST_CATALOG).map(r => r.id)).toEqual([
      'a',
      'c',
    ]);
  });

  it('treats a missing or malformed tags field as no tag', () => {
    expect(isMemorizeWithMe(reciter('x'))).toBe(false);
    expect(isMemorizeWithMe({tags: null})).toBe(false);
    expect(
      isMemorizeWithMe({tags: 'memorize-with-me' as unknown as string[]}),
    ).toBe(false);
    expect(isMemorizeWithMe(undefined)).toBe(false);
  });

  it('selects no reciter from the shipped catalog (it has no tags yet)', () => {
    const shipped: Reciter[] = require('../../assets/data/catalog.json');
    expect(getMemorizeWithMeReciters(shipped)).toEqual([]);
  });
});

describe('BrowseReciterCard', () => {
  // Loaded after the mocks above.
  const {BrowseReciterCard} = require('@/components/browse/BrowseReciterCard');
  const card = (r: Reciter, props: Record<string, unknown> = {}) => (
    <BrowseReciterCard
      reciter={r}
      onPress={jest.fn()}
      width={120}
      height={140}
      theme={theme}
      {...props}
    />
  );

  it('shows the small chip on the caption line for a tagged reciter (Listen row)', () => {
    const r = render(card(TEST_CATALOG[0]));
    const found = badges(r);
    expect(found).toHaveLength(1);
    expect(found[0].props.accessibilityLabel).toBe('a11y.memorize');
    expect(texts(r)).not.toContain('badges.memorize');
  });

  it('shows the labelled chip on its own line in the Browse grid', () => {
    const r = render(card(TEST_CATALOG[2], {badgeLine: true}));
    expect(badges(r)).toHaveLength(1);
    expect(texts(r)).toContain('badges.memorize');
  });

  it('adds the tag to the label of a choice card', () => {
    const r = render(card(TEST_CATALOG[0], {linkToProfile: false}));
    const button = r.root.find(
      n =>
        n.props.accessibilityRole === 'button' &&
        typeof n.props.onPress === 'function',
    );
    expect(button.props.accessibilityLabel).toBe(
      'Qariah a, qariah:a11y.memorize',
    );
  });

  it('renders an untagged reciter as before', () => {
    for (const badgeLine of [false, true]) {
      const r = render(card(TEST_CATALOG[1], {badgeLine}));
      expect(badges(r)).toHaveLength(0);
      expect(texts(r)).toEqual(['Qariah b', 'Hafs']);
      act(() => mounted?.unmount());
    }
  });
});

describe('ReciterItem', () => {
  const {ReciterItem} = require('@/components/ReciterItem');

  it('shows the labelled chip for a tagged reciter only', () => {
    const tagged = render(
      <ReciterItem item={TEST_CATALOG[0]} onPress={jest.fn()} />,
    );
    expect(badges(tagged)).toHaveLength(1);
    expect(texts(tagged)).toContain('badges.memorize');
    act(() => mounted?.unmount());

    const plain = render(
      <ReciterItem item={TEST_CATALOG[1]} onPress={jest.fn()} />,
    );
    expect(badges(plain)).toHaveLength(0);
  });
});

// The Listen tab: only the rows that this feature touches are on.
jest.mock('@/config/branding', () => ({
  __esModule: true,
  default: {
    homeRowConfig: [
      {id: 'newly-added-recitations', enabled: true},
      {id: 'memorize-with-me', enabled: true},
    ],
    listenTabTopComponent: undefined,
  },
}));
jest.mock('@/components/browse/BrowseReciterCard', () => {
  const actual = jest.requireActual('@/components/browse/BrowseReciterCard');
  const {View: MockView} = jest.requireActual('react-native');
  return {
    ...actual,
    BrowseReciterCard: (props: {reciter: Reciter}) =>
      (globalThis as {mockListenCards?: boolean}).mockListenCards ? (
        <MockView testID={`listen-card-${props.reciter.id}`} />
      ) : (
        <actual.BrowseReciterCard {...props} />
      ),
  };
});
jest.mock('@/components/listen/RtlRowFlatList', () => {
  const {View: MockView} = jest.requireActual('react-native');
  const {Fragment: MockFragment} = jest.requireActual('react');
  return {
    RtlRowFlatList: ({
      data,
      renderItem,
    }: {
      data: unknown[];
      renderItem: (info: {item: unknown; index: number}) => React.ReactNode;
    }) => (
      <MockView>
        {data.map((item, index) => (
          <MockFragment key={index}>{renderItem({item, index})}</MockFragment>
        ))}
      </MockView>
    ),
  };
});
jest.mock('@/components/listen/NewlyAddedRecitationsRow', () => ({
  NewlyAddedRecitationsRow: () => null,
}));
jest.mock('@/components/listen/FollowAlongRecitationsRow', () => ({
  FollowAlongRecitationsRow: () => null,
  useFollowAlongRecitations: () => [],
}));
jest.mock('@/components/hero/RecitersHero', () => ({RecitersHero: () => null}));
jest.mock('@/components/cards/CircularReciterCard', () => ({
  CircularReciterCard: () => null,
}));
jest.mock('@/components/cards/RecentReciterCard', () => ({
  RecentReciterCard: () => null,
}));
jest.mock('@/components/cards/PlaylistCard', () => ({
  PlaylistCard: () => null,
}));
jest.mock('@/components/cards/RewayatCard', () => () => null);
jest.mock('@/components/cards/CountryCard', () => () => null);
jest.mock('@/components/adhkar/AdhkarBentoCard', () => ({
  AdhkarBentoCard: () => null,
}));
jest.mock('@/components/adhkar/AdhkarNowPlayingCard', () => ({
  ADHKAR_TILE_GAP: 0,
  ADHKAR_TILE_WIDTH: 0,
  AdhkarNowPlayingCard: () => null,
  useHasAdhkarSession: () => false,
}));
jest.mock('@/hooks/useFavoriteReciters', () => ({
  useFavoriteReciters: () => ({favoriteReciters: []}),
}));
jest.mock('@/hooks/useLoved', () => ({useLoved: () => ({lovedTracks: []})}));
jest.mock('@/hooks/useContentReadyWatchdog', () => ({
  useContentReadyWatchdog: () => undefined,
}));
jest.mock('@/services/player/store/recentlyPlayedStore', () => {
  const store = (select: (s: unknown) => unknown) => select({recentTracks: []});
  store.getState = () => ({clearRecentTracks: () => undefined});
  return {useRecentlyPlayedStore: store};
});
jest.mock('@/services/player/store/downloadStore', () => ({
  useDownloadStore: (select: (s: unknown) => unknown) =>
    select({downloads: []}),
}));
jest.mock('@/hooks/usePlaylists', () => ({
  usePlaylists: () => ({playlists: []}),
}));
jest.mock('@/hooks/useSettings', () => ({
  useSettings: () => ({
    incrementRecitersViewOpenCount: () => undefined,
    shouldShowNewToQuran: () => false,
  }),
}));
jest.mock('@/hooks/useFollowAlong', () => ({
  useReciterFollowAlong: () => false,
}));
jest.mock('@/hooks/useBottomInset', () => ({useBottomInset: () => 0}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('@/store/adhkarStore', () => ({
  useAdhkarStore: (select: (s: unknown) => unknown) =>
    select({mainSuperCategories: [], superCategoriesLoaded: true}),
}));
jest.mock('@/store/timestampStore', () => ({
  useTimestampStore: (select: (s: unknown) => unknown) =>
    select({registryLoaded: false}),
}));
jest.mock('@/store/reciterStore', () => ({
  useReciterStore: (select: (s: unknown) => unknown) =>
    select({isInitialized: true}),
}));
jest.mock('@/data/rewayatCollections', () => ({getAllRewayatTypes: () => []}));
jest.mock('@/data/countryCollections', () => ({getAllCountries: () => []}));
jest.mock('@/services/diagnostics/bootMarks', () => ({
  bootMark: () => undefined,
}));
jest.mock('@/hooks/useLiteFirstScreen', () => ({
  LITE_FIRST_SCREEN_ROWS: 2,
  useLiteFirstScreenOnly: () => false,
}));
jest.mock('@/hooks/useResponsive', () => ({
  useResponsive: () => ({isTablet: false, width: 360}),
}));

describe('the Listen tab (RecitersView)', () => {
  const RecitersView = require('@/components/RecitersView').default;
  const saved = [...RECITERS];

  function fill(reciters: Reciter[]) {
    RECITERS.splice(0, RECITERS.length, ...reciters);
  }
  beforeAll(() => {
    (globalThis as {mockListenCards?: boolean}).mockListenCards = true;
  });
  afterAll(() => {
    (globalThis as {mockListenCards?: boolean}).mockListenCards = false;
    fill(saved);
  });

  it('shows the "Memorize with me" row with the 2 tagged qariahs', () => {
    fill(TEST_CATALOG);
    const r = render(<RecitersView onReciterPress={jest.fn()} />);
    expect(texts(r)).toContain('qariah:badges.memorize');
    const cards = r.root
      .findAll(
        n =>
          (n.type as unknown) === 'View' &&
          String(n.props.testID ?? '').startsWith('listen-card-'),
      )
      .map(n => n.props.testID)
      .sort();
    expect(cards).toEqual(['listen-card-a', 'listen-card-c']);
  });

  it('hides the row while no qariah has the tag', () => {
    fill([reciter('b'), reciter('d', ['other-tag'])]);
    const r = render(<RecitersView onReciterPress={jest.fn()} />);
    expect(texts(r)).not.toContain('qariah:badges.memorize');
  });
});
