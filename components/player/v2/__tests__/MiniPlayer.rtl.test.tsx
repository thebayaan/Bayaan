// @ai-generated
/**
 * Regression tests for MiniPlayer's native bottom-accessory layout contract:
 * fills UIKit's fixed accessory frame (`flex: 1`) and restores the app's
 * layout direction inside IOSTabs' `forceLTR` wrapper.
 */
import type React from 'react';
import {StyleSheet} from 'react-native';

function renderMiniPlayer({
  direction,
  stateRestoring = false,
  hasTrack = true,
}: {
  direction: 'rtl' | 'ltr';
  stateRestoring?: boolean;
  hasTrack?: boolean;
}) {
  let capturedGestureRootStyle: unknown = null;
  let capturedRowStyle: Record<string, unknown> | undefined;
  let treeJson: unknown = null;

  jest.isolateModules(() => {
    const IsolatedReact = require('react') as typeof React;
    const IsolatedTestRenderer = require('react-test-renderer');
    const {View: IsolatedView} = require('react-native');

    jest.doMock('react-i18next', () => ({
      useTranslation: () => ({t: (key: string) => key}),
    }));
    jest.doMock('@/hooks/useTheme', () => ({
      useTheme: () => ({
        theme: {colors: {text: '#111111', textSecondary: '#666666'}},
      }),
    }));
    jest.doMock('@/hooks/usePlayerActions', () => ({
      usePlayerActions: () => ({
        play: jest.fn().mockResolvedValue(undefined),
        pause: jest.fn().mockResolvedValue(undefined),
      }),
    }));
    jest.doMock('@/services/player/store/playerStore', () => ({
      usePlayerStore: (
        selector: (s: {
          playback: {state: string};
          queue: {
            tracks: {id: string; reciterName: string}[];
            currentIndex: number;
          };
          loading: {stateRestoring: boolean};
        }) => unknown,
      ) =>
        selector({
          playback: {state: 'paused'},
          queue: {
            tracks: hasTrack ? [{id: 'r1-1', reciterName: 'Reciter'}] : [],
            currentIndex: 0,
          },
          loading: {stateRestoring},
        }),
    }));
    jest.doMock('@/services/player/sheetRef', () => ({
      expandPlayerSheet: jest.fn(),
    }));
    jest.doMock('@/components/player/v2/useMiniPlayerAnchor', () => ({
      useMiniPlayerAnchor: () => ({
        anchorRef: {current: null},
        openGesture: {},
      }),
    }));
    jest.doMock('react-native-gesture-handler', () => ({
      GestureDetector: function MockGestureDetector(props: {
        children?: React.ReactNode;
      }) {
        return props.children ?? null;
      },
      GestureHandlerRootView: function MockGestureHandlerRootView(props: {
        style?: unknown;
      }) {
        capturedGestureRootStyle = props.style;
        return IsolatedReact.createElement(IsolatedView, props);
      },
    }));
    jest.doMock('@/components/Icons', () => ({
      PlayIcon: function MockPlayIcon() {
        return null;
      },
      PauseIcon: function MockPauseIcon() {
        return null;
      },
    }));
    jest.doMock('@/components/LoadingIndicator', () => ({
      LoadingIndicator: function MockLoadingIndicator() {
        return null;
      },
    }));
    jest.doMock('@/components/ReciterImage', () => ({
      ReciterImage: function MockReciterImage() {
        return null;
      },
    }));
    jest.doMock('@/i18n/format', () => ({
      getTrackDisplayTitle: () => 'الفاتحة',
      getTrackArtistDisplay: () => 'مشاري العفاسي',
    }));
    jest.doMock('@/utils/rtl', () => ({
      isRTL: direction === 'rtl',
      appDirection: direction,
      appLayoutDirection: {direction},
      forceLTR: {direction: 'ltr'},
    }));

    const {MiniPlayer} = require('../MiniPlayer');
    const holder: {
      current: {
        toJSON: () => unknown;
        root: {findAllByType: (t: unknown) => {props: {style?: unknown}}[]};
      } | null;
    } = {current: null};
    IsolatedTestRenderer.act(() => {
      holder.current = IsolatedTestRenderer.create(
        IsolatedReact.createElement(MiniPlayer),
      );
    });
    treeJson = holder.current?.toJSON() ?? null;
    const views = holder.current?.root.findAllByType(IsolatedView) ?? [];
    for (const view of views) {
      const flat = StyleSheet.flatten(view.props.style as never) as
        | Record<string, unknown>
        | undefined;
      if (flat?.flexDirection === 'row') {
        capturedRowStyle = flat;
        break;
      }
    }
  });

  return {capturedGestureRootStyle, capturedRowStyle, treeJson};
}

describe('MiniPlayer native BottomAccessory layout direction', () => {
  it('fills the accessory frame and applies RTL direction in Arabic', () => {
    const {capturedGestureRootStyle, capturedRowStyle} = renderMiniPlayer({
      direction: 'rtl',
    });

    expect(StyleSheet.flatten(capturedGestureRootStyle as never)).toMatchObject(
      {flex: 1},
    );
    expect(capturedRowStyle).toMatchObject({
      flex: 1,
      flexDirection: 'row',
      alignItems: 'center',
      direction: 'rtl',
    });
  });

  it('fills the accessory frame and applies LTR direction in English', () => {
    const {capturedGestureRootStyle, capturedRowStyle} = renderMiniPlayer({
      direction: 'ltr',
    });

    expect(StyleSheet.flatten(capturedGestureRootStyle as never)).toMatchObject(
      {flex: 1},
    );
    expect(capturedRowStyle).toMatchObject({
      flex: 1,
      flexDirection: 'row',
      alignItems: 'center',
      direction: 'ltr',
    });
  });

  it('renders nothing while restoring state or without a track', () => {
    expect(
      renderMiniPlayer({direction: 'rtl', stateRestoring: true}).treeJson,
    ).toBeNull();
    expect(
      renderMiniPlayer({direction: 'rtl', hasTrack: false}).treeJson,
    ).toBeNull();
  });
});
