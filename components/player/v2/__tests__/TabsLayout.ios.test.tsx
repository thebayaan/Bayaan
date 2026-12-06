// @ai-generated
/**
 * Regression tests for the iOS 26+ NativeTabs RTL + BottomAccessory + Search
 * tab contract in `app/(tabs)/_layout.tsx` (PR #524 investigation).
 *
 * The layout lives in `app/`, so its tests live here to avoid Expo Router
 * treating the test file as a route.
 */
import type React from 'react';
import {StyleSheet} from 'react-native';

type TriggerProps = {
  name: string;
  role?: string;
  contentStyle?: Record<string, unknown>;
  children?: React.ReactNode;
};

type NativeTabsProps = {
  unstable_nativeProps?: {
    direction?: 'ltr' | 'rtl';
    ios?: Record<string, unknown>;
  };
  minimizeBehavior?: string;
  children?: React.ReactNode;
};

type JsTabsProps = {
  screenOptions?: Record<string, unknown>;
  children?: React.ReactNode;
};

const state = {
  isRTL: true,
  useGlass: true,
  isTablet: false,
  tracks: [{id: 'r1-1', reciterName: 'Reciter'}],
  currentIndex: 0,
};

let capturedNativeTabsProps: NativeTabsProps | null = null;
let capturedTriggers: TriggerProps[] = [];
let capturedJsTabsProps: JsTabsProps | null = null;
let bottomAccessoryMounts = 0;
let miniPlayerMounts = 0;
let floatingPlayerMounts = 0;

function resetMocks(overrides: Partial<typeof state> = {}) {
  Object.assign(state, {
    isRTL: true,
    useGlass: true,
    isTablet: false,
    tracks: [{id: 'r1-1', reciterName: 'Reciter'}],
    currentIndex: 0,
    ...overrides,
  });
  capturedNativeTabsProps = null;
  capturedTriggers = [];
  capturedJsTabsProps = null;
  bottomAccessoryMounts = 0;
  miniPlayerMounts = 0;
  floatingPlayerMounts = 0;
}

function renderTabsLayout() {
  let outerViewStyle: unknown = null;

  jest.isolateModules(() => {
    const IsolatedReact = require('react') as typeof React;
    const IsolatedTestRenderer = require('react-test-renderer');
    const {View: IsolatedView} = require('react-native');

    jest.doMock('@/hooks/useTheme', () => ({
      useTheme: () => ({
        isDarkMode: false,
        theme: {colors: {text: '#111111', background: '#ffffff'}},
      }),
    }));
    jest.doMock('expo-status-bar', () => ({
      StatusBar: function MockStatusBar() {
        return null;
      },
    }));
    jest.doMock('react-i18next', () => ({
      useTranslation: () => ({t: (key: string) => key}),
    }));
    jest.doMock('@/hooks/useGlassProps', () => ({
      USE_GLASS: state.useGlass,
    }));
    jest.doMock('@/hooks/useResponsive', () => ({
      useResponsive: () => ({isTablet: state.isTablet}),
    }));
    jest.doMock('@/utils/rtl', () => {
      const appDirection = state.isRTL ? 'rtl' : 'ltr';
      return {
        isRTL: state.isRTL,
        appDirection,
        appLayoutDirection: {direction: appDirection},
        forceLTR: {direction: 'ltr'},
      };
    });
    jest.doMock('@/services/player/store/playerStore', () => ({
      usePlayerStore: (
        selector: (s: {
          queue: {tracks: typeof state.tracks; currentIndex: number};
        }) => unknown,
      ) =>
        selector({
          queue: {tracks: state.tracks, currentIndex: state.currentIndex},
        }),
    }));
    jest.doMock('@/components/player/v2/MiniPlayer', () => ({
      MiniPlayer: function MockMiniPlayer() {
        miniPlayerMounts += 1;
        return null;
      },
    }));
    jest.doMock('@/components/player/v2/FloatingPlayer', () => ({
      FloatingPlayer: function MockFloatingPlayer() {
        floatingPlayerMounts += 1;
        return null;
      },
    }));
    jest.doMock('@/components/BottomTabBar', () => ({
      __esModule: true,
      default: function MockBottomTabBar() {
        return null;
      },
    }));
    jest.doMock('@/components/tablet/TabletSidebar', () => ({
      TabletSidebar: function MockTabletSidebar() {
        return null;
      },
    }));
    jest.doMock('expo-router/js-tabs', () => {
      function MockJsTabs(props: JsTabsProps) {
        capturedJsTabsProps = props;
        return IsolatedReact.createElement(
          IsolatedReact.Fragment,
          null,
          props.children,
        );
      }
      function MockJsTabsScreen() {
        return null;
      }
      MockJsTabs.Screen = MockJsTabsScreen;
      return {Tabs: MockJsTabs};
    });
    jest.doMock('expo-router/unstable-native-tabs', () => {
      function MockTriggerIcon() {
        return null;
      }
      function MockTriggerLabel() {
        return null;
      }
      function MockTrigger(props: TriggerProps) {
        capturedTriggers.push(props);
        return IsolatedReact.createElement(
          IsolatedReact.Fragment,
          null,
          props.children,
        );
      }
      const Trigger = Object.assign(MockTrigger, {
        Icon: MockTriggerIcon,
        Label: MockTriggerLabel,
      });
      function MockBottomAccessory({children}: {children?: React.ReactNode}) {
        bottomAccessoryMounts += 1;
        return IsolatedReact.createElement(
          IsolatedReact.Fragment,
          null,
          children,
        );
      }
      function MockNativeTabs(props: NativeTabsProps) {
        capturedNativeTabsProps = props;
        return IsolatedReact.createElement(
          IsolatedReact.Fragment,
          null,
          props.children,
        );
      }
      const NativeTabs = Object.assign(MockNativeTabs, {
        Trigger,
        BottomAccessory: MockBottomAccessory,
      });
      return {NativeTabs};
    });

    const TabsLayout = require('@/app/(tabs)/_layout').default;
    const holder: {
      current: {
        root: {findAllByType: (t: unknown) => {props: {style?: unknown}}[]};
      } | null;
    } = {current: null};
    IsolatedTestRenderer.act(() => {
      holder.current = IsolatedTestRenderer.create(
        IsolatedReact.createElement(TabsLayout),
      );
    });
    const views = holder.current?.root.findAllByType(IsolatedView) ?? [];
    outerViewStyle = views[0]?.props.style ?? null;
  });

  return {outerViewStyle};
}

describe('TabsLayout iOS 26 NativeTabs + RTL BottomAccessory contract', () => {
  it('keeps NativeTabs in an LTR Yoga container with RTL native direction and native BottomAccessory in Arabic', () => {
    resetMocks({isRTL: true, useGlass: true, isTablet: false});
    const {outerViewStyle} = renderTabsLayout();

    expect(StyleSheet.flatten(outerViewStyle as never)).toMatchObject({
      flex: 1,
      direction: 'ltr',
    });

    expect(capturedNativeTabsProps?.unstable_nativeProps).toEqual({
      direction: 'rtl',
    });
    expect(
      capturedNativeTabsProps?.unstable_nativeProps?.ios?.bottomAccessoryHidden,
    ).toBeUndefined();
    expect(capturedNativeTabsProps?.minimizeBehavior).toBe('onScrollDown');

    expect(bottomAccessoryMounts).toBe(1);
    expect(miniPlayerMounts).toBe(1);
    expect(floatingPlayerMounts).toBe(0);

    const searchTrigger = capturedTriggers.find(t => t.name === '(b.search)');
    expect(searchTrigger).toBeDefined();
    expect(searchTrigger?.role).toBe('search');
    expect(capturedTriggers).toHaveLength(5);
    for (const trigger of capturedTriggers) {
      expect(trigger.contentStyle).toMatchObject({direction: 'rtl'});
    }
  });

  it('passes LTR direction in English while keeping UISearchTab role and native BottomAccessory', () => {
    resetMocks({isRTL: false, useGlass: true, isTablet: false});
    renderTabsLayout();

    expect(capturedNativeTabsProps?.unstable_nativeProps).toEqual({
      direction: 'ltr',
    });
    expect(bottomAccessoryMounts).toBe(1);
    expect(miniPlayerMounts).toBe(1);
    expect(floatingPlayerMounts).toBe(0);

    const searchTrigger = capturedTriggers.find(t => t.name === '(b.search)');
    expect(searchTrigger?.role).toBe('search');
    for (const trigger of capturedTriggers) {
      expect(trigger.contentStyle).toMatchObject({direction: 'ltr'});
    }
  });

  it('omits NativeTabs.BottomAccessory when the queue is empty or currentIndex is out of bounds', () => {
    resetMocks({isRTL: true, useGlass: true, tracks: [], currentIndex: 0});
    renderTabsLayout();
    expect(bottomAccessoryMounts).toBe(0);
    expect(miniPlayerMounts).toBe(0);
    expect(floatingPlayerMounts).toBe(0);

    resetMocks({
      isRTL: true,
      useGlass: true,
      tracks: [{id: 'r1-1', reciterName: 'Reciter'}],
      currentIndex: 3,
    });
    renderTabsLayout();
    expect(bottomAccessoryMounts).toBe(0);
    expect(miniPlayerMounts).toBe(0);
  });

  it('uses JS Tabs and FloatingPlayer when Liquid Glass is unavailable', () => {
    resetMocks({isRTL: true, useGlass: false, isTablet: false});
    renderTabsLayout();

    expect(capturedNativeTabsProps).toBeNull();
    expect(capturedJsTabsProps).not.toBeNull();
    expect(bottomAccessoryMounts).toBe(0);
    expect(floatingPlayerMounts).toBe(1);
  });

  it('uses TabletTabs sidebar shell on tablets without NativeTabs or FloatingPlayer', () => {
    resetMocks({isRTL: true, useGlass: true, isTablet: true});
    renderTabsLayout();

    expect(capturedNativeTabsProps).toBeNull();
    expect(capturedJsTabsProps?.screenOptions).toMatchObject({
      tabBarPosition: 'right',
      sceneStyle: {direction: 'rtl'},
    });
    expect(bottomAccessoryMounts).toBe(0);
    expect(floatingPlayerMounts).toBe(0);
  });
});
