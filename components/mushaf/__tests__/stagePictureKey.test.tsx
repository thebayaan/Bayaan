// @ai
// TECH_DEBT #272: the native rotation stage keeps a snapshot of the whole
// portrait page when a turn leaves portrait, and shows it under the turn's
// snapshot on the turn back, while the new page paints. It may do that only
// when the picture is still the same, so the picture key must change with
// every change that a page shows, and must NOT change with the writes that a
// turn itself makes (the remounted list writes the recent pages).
// The player store module loads the audio service; it is not under test.
jest.mock('expo-audio', () => ({createAudioPlayer: jest.fn()}));
jest.mock('@/services/audio/AudioCoordinator', () => ({
  audioCoordinator: {mushafWillPlay: jest.fn(), sourceDidStop: jest.fn()},
}));

import React from 'react';
import {Text} from 'react-native';
import {act, render} from '@testing-library/react-native';
import {
  pictureFieldsChanged,
  stagePictureKey,
  usePictureRevision,
} from '../stagePictureKey';
import {PICTURE_SOURCES} from '../stagePictureSources';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {useMushafVerseSelectionStore} from '@/store/mushafVerseSelectionStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {useThemeStore} from '@/store/themeStore';

function Probe() {
  return (
    <Text testID="rev">{String(usePictureRevision(PICTURE_SOURCES))}</Text>
  );
}

function revisionAfter(change: () => void): number {
  const root = render(<Probe />);
  const before = Number(root.getByTestId('rev').props.children);
  act(change);
  const after = Number(root.getByTestId('rev').props.children);
  root.unmount();
  return after - before;
}

describe('stagePictureKey', () => {
  it('names the page of the pager, and no picture in the reflow modes', () => {
    expect(stagePictureKey(true, 50, 0)).not.toBe(stagePictureKey(true, 51, 0));
    expect(stagePictureKey(true, 50, 0)).not.toBe(stagePictureKey(true, 50, 1));
    expect(stagePictureKey(true, 50, 3)).toBe(stagePictureKey(true, 50, 3));
    expect(stagePictureKey(false, 50, 0)).toBeNull();
  });
});

describe('pictureFieldsChanged', () => {
  const fn = () => undefined;
  it('compares the fields, not the state object', () => {
    expect(
      pictureFieldsChanged({a: 1, b: 'x', f: fn}, {a: 1, b: 'x', f: fn}),
    ).toBe(false);
    expect(pictureFieldsChanged({a: 2, b: 'x'}, {a: 1, b: 'x'})).toBe(true);
  });
  it('skips functions and the ignored fields', () => {
    expect(pictureFieldsChanged({f: () => 1}, {f: () => 2})).toBe(false);
    expect(pictureFieldsChanged({r: [1]}, {r: [1]}, ['r'])).toBe(false);
  });
});

describe('usePictureRevision', () => {
  it('does not change when a turn writes the recent pages', () => {
    // onViewableItemsChanged of every remounted list calls this.
    expect(
      revisionAfter(() =>
        useMushafSettingsStore.getState().updateActiveChain(3, 50),
      ),
    ).toBe(0);
  });

  it('does not change when the annotations only start a load', () => {
    expect(
      revisionAfter(() => useVerseAnnotationsStore.setState({loading: true})),
    ).toBe(0);
  });

  it('does not change on a player tick that keeps the verse', () => {
    useMushafPlayerStore.setState({
      playbackState: 'playing',
      currentVerseKey: '3:1',
    });
    expect(
      revisionAfter(() => useMushafPlayerStore.setState({currentPage: 50})),
    ).toBe(0);
  });

  it('changes when a reader setting changes', () => {
    const {pageLayout} = useMushafSettingsStore.getState();
    expect(
      revisionAfter(() =>
        useMushafSettingsStore.setState({
          pageLayout: pageLayout === 'book' ? 'fullscreen' : 'book',
        }),
      ),
    ).toBeGreaterThan(0);
  });

  it('changes when the app theme changes', () => {
    const {themeMode} = useThemeStore.getState();
    expect(
      revisionAfter(() =>
        useThemeStore
          .getState()
          .setThemeMode(themeMode === 'dark' ? 'light' : 'dark'),
      ),
    ).toBeGreaterThan(0);
  });

  it('changes when the verse selection changes', () => {
    expect(
      revisionAfter(() =>
        useMushafVerseSelectionStore.getState().selectVerse('3:2', 50),
      ),
    ).toBeGreaterThan(0);
  });

  it('changes when a bookmark or a highlight changes', () => {
    expect(
      revisionAfter(() =>
        useVerseAnnotationsStore.setState({
          highlights: {'3:2': 'yellow' as never},
        }),
      ),
    ).toBeGreaterThan(0);
  });

  it('changes when the player moves to another verse', () => {
    useMushafPlayerStore.setState({
      playbackState: 'playing',
      currentVerseKey: '3:1',
    });
    expect(
      revisionAfter(() =>
        useMushafPlayerStore.setState({currentVerseKey: '3:2'}),
      ),
    ).toBeGreaterThan(0);
  });
});
