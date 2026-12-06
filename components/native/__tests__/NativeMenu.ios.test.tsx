// @ai-generated
import React from 'react';
import {StyleSheet, View} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import {NativeMenu} from '../NativeMenu.ios';
import {listRowContextMenusEnabled} from '../nativeMenus';
import type {NativeMenuEntry} from '../menuTypes';

const mockHost = jest.fn(({children}: {children?: React.ReactNode}) => (
  <>{children}</>
));
const mockRNHostView = jest.fn(({children}: {children?: React.ReactNode}) => (
  <>{children}</>
));
const mockMenu = jest.fn(
  ({
    label,
    children,
  }: {
    label?: React.ReactNode;
    children?: React.ReactNode;
  }) => (
    <>
      {label}
      {children}
    </>
  ),
);
const mockContextMenu = Object.assign(
  jest.fn(({children}: {children?: React.ReactNode}) => <>{children}</>),
  {
    Trigger: ({children}: {children?: React.ReactNode}) => <>{children}</>,
    Items: ({children}: {children?: React.ReactNode}) => <>{children}</>,
  },
);

jest.mock('@expo/ui/swift-ui', () => ({
  Button: () => null,
  ContextMenu: Object.assign(
    (props: {children?: React.ReactNode}) => mockContextMenu(props),
    {
      Trigger: ({children}: {children?: React.ReactNode}) => <>{children}</>,
      Items: ({children}: {children?: React.ReactNode}) => <>{children}</>,
    },
  ),
  Host: (props: Record<string, unknown>) => mockHost(props),
  Menu: (props: Record<string, unknown>) => mockMenu(props),
  RNHostView: (props: Record<string, unknown>) => mockRNHostView(props),
  Section: ({children}: {children?: React.ReactNode}) => <>{children}</>,
  Toggle: () => null,
}));

jest.mock('@expo/ui/swift-ui/modifiers', () => ({
  accessibilityLabel: (label: string) => ({type: 'a11y', label}),
  disabled: (value: boolean) => ({type: 'disabled', value}),
  tint: (color: string) => ({type: 'tint', color}),
}));

jest.mock('../useNativeTheme', () => ({
  useNativeTheme: () => ({
    colorScheme: 'light',
    layoutDirection: 'leftToRight',
    tint: '#000000',
    trackOn: '#000000',
    trackOff: '#cccccc',
    sliderTrack: '#cccccc',
    text: '#000000',
    error: '#ff0000',
  }),
}));

const entries: NativeMenuEntry[] = [
  {id: 'queue', title: 'Add to queue', systemImage: 'text.badge.plus'},
];

beforeEach(() => {
  mockHost.mockClear();
  mockRNHostView.mockClear();
  mockMenu.mockClear();
  mockContextMenu.mockClear();
});

describe('NativeMenu (iOS) host sizing contract (#529)', () => {
  it('keeps listRowContextMenusEnabled off so inline list rows do not mount matchContents hosts', () => {
    expect(listRowContextMenusEnabled).toBe(false);
  });

  it('disables matchContents and fills parent for overlay ••• menus', () => {
    act(() => {
      TestRenderer.create(
        <NativeMenu
          entries={entries}
          onSelect={jest.fn()}
          layout="overlay"
          accessibilityLabel="More options">
          <View />
        </NativeMenu>,
      );
    });

    expect(mockMenu).toHaveBeenCalledTimes(1);
    expect(mockContextMenu).not.toHaveBeenCalled();

    const hostProps = mockHost.mock.calls[0][0] as {
      matchContents: unknown;
      style: unknown;
    };
    const rnHostProps = mockRNHostView.mock.calls[0][0] as {
      matchContents: unknown;
    };

    // Overlay menus must not participate in SwiftUI -> Yoga setStyleSize sizing.
    expect(hostProps.matchContents).toBe(false);
    expect(rnHostProps.matchContents).toBe(false);
    expect(StyleSheet.flatten(hostProps.style as object)).toMatchObject({
      position: 'absolute',
      left: 0,
      right: 0,
      top: 0,
      bottom: 0,
    });
  });

  it('uses vertical matchContents for longPress row/card context menus', () => {
    act(() => {
      TestRenderer.create(
        <NativeMenu entries={entries} onSelect={jest.fn()} trigger="longPress">
          <View />
        </NativeMenu>,
      );
    });

    expect(mockContextMenu).toHaveBeenCalledTimes(1);
    expect(mockMenu).not.toHaveBeenCalled();

    const hostProps = mockHost.mock.calls[0][0] as {matchContents: unknown};
    const rnHostProps = mockRNHostView.mock.calls[0][0] as {
      matchContents: unknown;
    };
    expect(hostProps.matchContents).toEqual({vertical: true});
    expect(rnHostProps.matchContents).toEqual({vertical: true});
  });

  it('uses matchContents=true for wrapped tap menus', () => {
    act(() => {
      TestRenderer.create(
        <NativeMenu entries={entries} onSelect={jest.fn()}>
          <View />
        </NativeMenu>,
      );
    });

    expect(mockMenu).toHaveBeenCalledTimes(1);
    const hostProps = mockHost.mock.calls[0][0] as {matchContents: unknown};
    const rnHostProps = mockRNHostView.mock.calls[0][0] as {
      matchContents: unknown;
    };
    expect(hostProps.matchContents).toBe(true);
    expect(rnHostProps.matchContents).toBe(true);
  });
});
