// @ai-generated
import * as Linking from 'expo-linking';
import {router} from 'expo-router';
import {navigationRef} from 'expo-router/build/global-state/navigationRef';
import {
  nav,
  renderAppRouter,
  stackSummary,
  tabsCopies,
  unmountAppRouter,
} from '@/test-utils/routerHarness';
import {
  currentTabGroup,
  focusedTabGroup,
  focusedTabLeafRoute,
  hasRootScreen,
  leaveRootScreens,
  openFromTabs,
  openMushaf,
  registerNavigationContainer,
  revealRootScreen,
  screensAboveTabs,
  unregisterNavigationContainer,
  type NavContainer,
} from '@/services/navigation/openFromTabs';
import {reciterProfilePathname} from '@/hooks/useTabReciterPath';

let emitIncomingUrl: ((url: string) => void) | null = null;
jest
  .spyOn(Linking, 'addEventListener')
  .mockImplementation((_type, listener) => {
    emitIncomingUrl = url => listener({url});
    return {remove: () => undefined};
  });

const container = navigationRef as unknown as NavContainer;
const searchReciter = (id: string) =>
  ({pathname: '/(tabs)/(b.search)/reciter/[id]', params: {id}}) as const;
const homeReciter = (id: string) =>
  ({pathname: '/(tabs)/(a.home)/reciter/[id]', params: {id}}) as const;

beforeEach(async () => {
  await renderAppRouter('/');
  registerNavigationContainer(container);
});
afterEach(async () => {
  unregisterNavigationContainer(container);
  await unmountAppRouter();
});

describe('root screens over the tabs', () => {
  it('opens Translations over the Mushaf and goes back to it (tafseer settings)', async () => {
    await nav(() => router.push({pathname: '/mushaf', params: {page: '3'}}));
    await nav(() => router.push('/translations'));
    expect(stackSummary()).toBe(
      '(tabs){*(a.home)[*index]} > mushaf > *translations',
    );
    await nav(() => router.back());
    expect(stackSummary()).toBe('(tabs){*(a.home)[*index]} > *mushaf');
  });

  // The hazard openFromTabs exists for. If expo-router stops stacking a
  // second copy of the tabs, these fail and the workaround can go.
  it('stacks a second copy of the tabs when a tab route is pushed from the Mushaf', async () => {
    await nav(() => router.push('/mushaf'));
    await nav(() => router.push(homeReciter('r1')));
    expect(tabsCopies()).toBe(2);
    expect(stackSummary()).toBe(
      '(tabs){*(a.home)[*index]} > mushaf > *(tabs){*(a.home)[*reciter/[id]]}',
    );
  });

  it('stacks a second copy of the tabs when a tab route is navigated to from the Mushaf', async () => {
    await nav(() => router.push('/mushaf'));
    await nav(() => router.navigate(homeReciter('r1')));
    expect(tabsCopies()).toBe(2);
  });

  it('stacks a second copy of the tabs when the Mushaf is replaced with "/"', async () => {
    await nav(() => router.push('/mushaf'));
    await nav(() => router.replace('/'));
    expect(tabsCopies()).toBe(2);
  });

  it('reports the screens above the tabs, the tab under them, and its leaf route', async () => {
    await nav(() => router.navigate('/(tabs)/(b.search)'));
    await nav(() => router.push(searchReciter('r42')));
    expect(screensAboveTabs(container.getRootState())).toEqual([]);
    await nav(() => router.push('/mushaf'));
    await nav(() => router.push('/translations'));
    const root = container.getRootState();
    expect(screensAboveTabs(root)).toEqual(['mushaf', 'translations']);
    expect(focusedTabGroup(root)).toBe('(b.search)');
    expect(focusedTabLeafRoute(root)).toEqual({
      tab: '(b.search)',
      route: expect.objectContaining({
        name: 'reciter/[id]',
        params: expect.objectContaining({id: 'r42'}),
      }),
    });
  });

  it('leaves nothing to pop when the tabs are showing', async () => {
    expect(leaveRootScreens(container)).toBe(false);
    expect(stackSummary()).toBe('*(tabs){*(a.home)[*index]}');
  });

  it('skips getRootState and dispatch while the container is not ready', () => {
    const getRootState = jest.fn();
    const dispatch = jest.fn();
    const unready: NavContainer = {
      isReady: () => false,
      getRootState,
      dispatch,
    };
    registerNavigationContainer(unready);
    try {
      expect(currentTabGroup()).toBeUndefined();
      expect(leaveRootScreens(unready)).toBe(false);
      expect(revealRootScreen('mushaf', unready)).toBe(false);
      expect(getRootState).not.toHaveBeenCalled();
      expect(dispatch).not.toHaveBeenCalled();
    } finally {
      registerNavigationContainer(container);
    }
  });

  it('unregisterNavigationContainer clears only the matching container', () => {
    const stale: NavContainer = {
      getRootState: jest.fn(),
      dispatch: jest.fn(),
    };
    unregisterNavigationContainer(stale);
    expect(currentTabGroup()).toBe('(a.home)');
    unregisterNavigationContainer(container);
    expect(currentTabGroup()).toBeUndefined();
    registerNavigationContainer(container);
  });

  it('revealRootScreen pops screens above the Mushaf without disturbing the Mushaf', async () => {
    await nav(() => router.push({pathname: '/mushaf', params: {page: '12'}}));
    expect(revealRootScreen('mushaf', container)).toBe(false);
    await nav(() => router.push('/translations'));
    expect(stackSummary()).toBe(
      '(tabs){*(a.home)[*index]} > mushaf > *translations',
    );
    await nav(() => {
      expect(revealRootScreen('mushaf', container)).toBe(true);
    });
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('(tabs){*(a.home)[*index]} > *mushaf');
  });
});

describe('openFromTabs', () => {
  it('opens a reciter from the Mushaf in the tab under it', async () => {
    await nav(() => router.navigate('/(tabs)/(b.search)'));
    await nav(() => router.push('/mushaf'));
    const tab = focusedTabGroup(container.getRootState());
    await nav(() =>
      openFromTabs({
        pathname: reciterProfilePathname(['(tabs)', tab ?? '']),
        params: {id: 'r1'},
      }),
    );
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe(
      '*(tabs){(a.home)[*index], *(b.search)[index, *reciter/[id]]}',
    );
  });

  it('opens a route in a tab not visited yet with the tab home beneath it', async () => {
    await nav(() => router.push('/mushaf'));
    await nav(() => router.push('/translations'));
    await nav(() => openFromTabs('/collection/uploads'));
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe(
      '*(tabs){(a.home)[*index], *(c.collection)[index, *collection/uploads]}',
    );
  });

  it('pushes as usual when no root screen is open', async () => {
    await nav(() => router.navigate('/(tabs)/(b.search)'));
    await nav(() => router.push(searchReciter('r0')));
    await nav(() => openFromTabs(searchReciter('r1')));
    expect(stackSummary()).toBe(
      '*(tabs){(a.home)[*index], *(b.search)[index, reciter/[id], *reciter/[id]]}',
    );
  });

  it('openMushaf dismisses back to an existing Mushaf (keeping the same instance) instead of remounting', async () => {
    await nav(() => router.push({pathname: '/mushaf', params: {page: '3'}}));
    const initialMushafKey =
      navigationRef.getRootState()?.routes[0]?.state?.routes[1]?.key;
    expect(initialMushafKey).toBeDefined();
    expect(hasRootScreen('mushaf', container)).toBe(true);

    await nav(() => router.push('/translations'));
    await nav(() =>
      openMushaf({surah: '2', ayah: '255', playerOptions: '1'}, container),
    );
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('(tabs){*(a.home)[*index]} > *mushaf');
    const updatedMushaf =
      navigationRef.getRootState()?.routes[0]?.state?.routes[1];
    expect(updatedMushaf?.key).toBe(initialMushafKey);
    expect(updatedMushaf?.params).toMatchObject({
      surah: '2',
      ayah: '255',
      playerOptions: '1',
    });
  });

  it('openMushaf pushes one Mushaf when none is open', async () => {
    expect(hasRootScreen('mushaf', container)).toBe(false);
    await nav(() =>
      openMushaf({surah: '2', ayah: '255', playerOptions: '1'}, container),
    );
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('(tabs){*(a.home)[*index]} > *mushaf');
  });

  it('handles a cold launch directly to the Mushaf', async () => {
    await unmountAppRouter();
    await renderAppRouter('/mushaf?page=50');
    registerNavigationContainer(container);
    expect(focusedTabGroup({routes: [{name: '(tabs)'}]})).toBeUndefined();
    expect(focusedTabLeafRoute({routes: [{name: '(tabs)'}]})).toBeUndefined();
    await nav(() => openFromTabs(homeReciter('r1')));
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('*(tabs){*(a.home)[index, *reciter/[id]]}');
  });

  // app/reciter/[slug]/[surah].tsx: the link route steps off first, then
  // opens the profile, in the same tick.
  it('opens a reciter link over the Mushaf in the tabs', async () => {
    await nav(() => router.push('/mushaf'));
    await nav(() => router.navigate('/reciter/some-slug/2'));
    await nav(() => {
      navigationRef.goBack();
      openFromTabs(homeReciter('r1'));
    });
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('*(tabs){*(a.home)[index, *reciter/[id]]}');
  });

  it('opens a reciter link over the tabs cleanly when goBack and openFromTabs run in the same tick', async () => {
    await nav(() => router.navigate('/reciter/some-slug/2'));
    await nav(() => {
      navigationRef.goBack();
      openFromTabs(homeReciter('r1'));
    });
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('*(tabs){*(a.home)[index, *reciter/[id]]}');
  });

  it('leaves a link route before opening its target', async () => {
    await nav(() => router.push('/mushaf'));
    await nav(() => router.navigate('/reciter/some-slug/2'));
    await nav(() => openFromTabs(homeReciter('r1')));
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('*(tabs){*(a.home)[index, *reciter/[id]]}');
  });
});

describe('warm deep links over the Mushaf', () => {
  const realLinkOverrides = {
    'mushaf/[page]': require('../../../app/mushaf/[page]'),
    'quran/[surah]': require('../../../app/quran/[surah]'),
    'quran/[surah]/[ayah]': require('../../../app/quran/[surah]/[ayah]'),
    '+not-found': require('../../../app/+not-found'),
  };

  it('keeps one Mushaf and one tabs copy for reader links and query links', async () => {
    await unmountAppRouter();
    await renderAppRouter('/', realLinkOverrides);
    registerNavigationContainer(container);
    await nav(() => router.push({pathname: '/mushaf', params: {page: '50'}}));
    await nav(() => router.push('/translations'));

    await nav(() => emitIncomingUrl?.('bayaan://mushaf?page=100'));
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('(tabs){*(a.home)[*index]} > *mushaf');

    await nav(() => emitIncomingUrl?.('bayaan://mushaf/60'));
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('(tabs){*(a.home)[*index]} > *mushaf');

    await nav(() => emitIncomingUrl?.('bayaan://quran/2/255'));
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('(tabs){*(a.home)[*index]} > *mushaf');
  });

  it('returns to the existing tabs (never a second copy) for warm widget links', async () => {
    await nav(() => router.push('/mushaf'));
    await nav(() => emitIncomingUrl?.('bayaan://reciter/r1'));
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe('*(tabs){*(a.home)[index, *reciter/[id]]}');

    await nav(() => router.push('/mushaf'));
    await nav(() => emitIncomingUrl?.('bayaan://adhkar'));
    expect(tabsCopies()).toBe(1);
    expect(stackSummary()).toBe(
      '*(tabs){*(a.home)[index, reciter/[id], *adhkar[*index]]}',
    );
  });

  it('pops an unknown link back to the Mushaf without stacking a second tabs copy', async () => {
    jest.useFakeTimers();
    try {
      await unmountAppRouter();
      await renderAppRouter('/', realLinkOverrides);
      registerNavigationContainer(container);
      await nav(() => router.push('/mushaf'));
      await nav(() => emitIncomingUrl?.('bayaan://not-a-real-route'));
      await nav(() => jest.advanceTimersByTime(32));
      expect(tabsCopies()).toBe(1);
      expect(stackSummary()).toBe('(tabs){*(a.home)[*index]} > *mushaf');
    } finally {
      jest.useRealTimers();
    }
  });
});

describe('Settings', () => {
  it('keeps Settings pages in the Settings tab', async () => {
    await nav(() => router.navigate('/(tabs)/(d.settings)'));
    await nav(() => router.push('/(d.settings)/translations'));
    expect(stackSummary()).toBe(
      '*(tabs){(a.home)[*index], *(d.settings)[index, *translations]}',
    );
  });

  it('swaps the page beside the list on iPad (dismissAll, then push)', async () => {
    await nav(() => router.navigate('/(tabs)/(d.settings)'));
    await nav(() => router.push('/(d.settings)/storage'));
    await nav(() => {
      router.dismissAll();
      router.push('/(d.settings)/about');
    });
    expect(stackSummary()).toBe(
      '*(tabs){(a.home)[*index], *(d.settings)[index, *about]}',
    );
  });
});
