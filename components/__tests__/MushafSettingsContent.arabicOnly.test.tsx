// @ai-generated
// Qariah (#680): the "Arabic text only" switch is the first control of Mushaf
// Settings. It hides the translation, the transliteration and word by word in
// one tap, and turning it off gives back the aids that the user had. In the
// reader's page view (Arabic only by design) it is on and disabled, and a
// line under it says why.
import React from 'react';
import {Switch} from 'react-native';
import {act, fireEvent, render, screen} from '@testing-library/react-native';

// Jest renders for iOS, where the sheet's switches are NativeSwitch (a
// SwiftUI toggle, #1058). Render the React Native fallback of NativeSwitch, so
// these tests read and drive the switch through its props.
jest.mock('@/components/native/NativeSwitch', () =>
  jest.requireActual('@/components/native/NativeSwitch.tsx'),
);

// The recitation settings row pulls in the ONNX model chain (upstream recitation).
jest.mock('@/services/recitation/RecitationTrackingService', () => ({
  recitationModelOnPhone: jest.fn(() => Promise.resolve(false)),
  removeRecitationModel: jest.fn(() => Promise.resolve()),
  stopRecitationTracking: jest.fn(),
}));
jest.mock('@/services/recitation/RecitationLogDatabase', () => ({
  recitationLogDatabase: {},
}));
jest.mock('@/hooks/useTheme', () => {
  // Every theme color is the same; the test reads only props and the store.
  const colors = new Proxy({}, {get: () => '#222222'});
  return {
    useTheme: () => ({
      theme: {isDarkMode: false, colors},
      themeMode: 'light',
    }),
  };
});
jest.mock('@/components/Icons', () => new Proxy({}, {get: () => () => null}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText',
  () => () => null,
);
jest.mock('@/components/utils/FormattedText', () => () => null);
jest.mock('@/store/tajweedStore', () => ({
  useTajweedStore: () => ({indexedTajweedData: null, isLoading: true}),
}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {initialized: false},
}));
jest.mock('@/hooks/useMushafFontMgr', () => ({
  useMushafFontMgr: () => null,
}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {initialized: false},
}));
jest.mock('@/components/sheets/rewayahSelection', () => ({
  chooseMushafRenderer: jest.fn(),
  chooseMushafRewayah: jest.fn(),
}));

import {MushafSettingsContent} from '../MushafSettingsContent';
import {
  setArabicOnly,
  showsArabicOnly,
} from '@/components/mushaf/ArabicOnlySwitch';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useArabicOnlyStore} from '@/store/arabicOnlyStore';

const SWITCH = 'mushaf-arabic-only-switch';
const PAGE_VIEW_HELP = 'mushaf-arabic-only-page-view-help';
const PAGE_VIEW_TEXT =
  'The Mushaf view shows the Arabic text only. Choose List to see the translation.';

function aids() {
  const {showTranslation, showTransliteration, showWBW} =
    useMushafSettingsStore.getState();
  return {showTranslation, showTransliteration, showWBW};
}

function flip(on: boolean): void {
  act(() => {
    fireEvent(screen.getByTestId(SWITCH), 'valueChange', on);
  });
}

beforeEach(() => {
  // The English defaults: the translation shows, the other aids do not.
  useMushafSettingsStore.setState({
    showTranslation: true,
    showTransliteration: false,
    showWBW: false,
    viewMode: 'list',
  });
  useArabicOnlyStore.setState({savedAids: null});
});

it('is the first switch of the sheet, with its visible title as its label', () => {
  render(<MushafSettingsContent context="mushaf" />);

  const control = screen.getByTestId(SWITCH);
  expect(control.props.accessibilityLabel).toBe('Arabic text only');
  expect(screen.getByText('Arabic text only')).toBeTruthy();
  expect(screen.UNSAFE_getAllByType(Switch)[0].props.testID).toBe(SWITCH);
});

it('hides every reading aid in one tap in the full player', () => {
  useMushafSettingsStore.setState({showTransliteration: true, showWBW: true});
  render(<MushafSettingsContent context="player" />);
  expect(screen.getByTestId(SWITCH).props.value).toBe(false);

  flip(true);

  expect(aids()).toEqual({
    showTranslation: false,
    showTransliteration: false,
    showWBW: false,
  });
  expect(screen.getByTestId(SWITCH).props.value).toBe(true);
});

it('gives back the transliteration that the user had (M1)', () => {
  useMushafSettingsStore.setState({showTransliteration: true});
  render(<MushafSettingsContent context="mushaf" />);

  flip(true);
  expect(showsArabicOnly(aids())).toBe(true);
  flip(false);

  expect(aids()).toEqual({
    showTranslation: true,
    showTransliteration: true,
    showWBW: false,
  });
  expect(screen.getByTestId(SWITCH).props.value).toBe(false);
  expect(useArabicOnlyStore.getState().savedAids).toBeNull();
});

it('gives an Arabic-UI user back word by word, and no translation they never chose', () => {
  // The Arabic UI shows no English reading aid by default.
  useMushafSettingsStore.setState({showTranslation: false, showWBW: true});
  render(<MushafSettingsContent context="player" />);

  flip(true);
  flip(false);

  expect(aids()).toEqual({
    showTranslation: false,
    showTransliteration: false,
    showWBW: true,
  });
});

it('shows the translation when an Arabic-UI user with nothing saved turns it off', () => {
  // The Arabic-UI defaults: no reading aid, so the switch is on, and nothing
  // is saved because the user never turned it on.
  useMushafSettingsStore.setState({showTranslation: false});
  render(<MushafSettingsContent context="player" />);
  expect(screen.getByTestId(SWITCH).props.value).toBe(true);

  flip(false);

  expect(aids()).toEqual({
    showTranslation: true,
    showTransliteration: false,
    showWBW: false,
  });
  expect(screen.getByTestId(SWITCH).props.value).toBe(false);
});

it('keeps one saved set for every place that opens the sheet', () => {
  useMushafSettingsStore.setState({showWBW: true});
  const player = render(<MushafSettingsContent context="player" />);
  flip(true);
  player.unmount();

  // The saved set is in the persisted store, not in the component.
  expect(useArabicOnlyStore.getState().savedAids).toEqual({
    showTranslation: true,
    showTransliteration: false,
    showWBW: true,
  });

  render(<MushafSettingsContent />);
  flip(false);
  expect(aids()).toEqual({
    showTranslation: true,
    showTransliteration: false,
    showWBW: true,
  });
});

it('does not save over the set when it is turned on twice', () => {
  useMushafSettingsStore.setState({showTransliteration: true});
  setArabicOnly(true);
  setArabicOnly(true);
  setArabicOnly(false);

  expect(aids().showTransliteration).toBe(true);
});

it("is on and disabled in the reader's page view, and says why", () => {
  useMushafSettingsStore.setState({viewMode: 'mushaf'});
  render(<MushafSettingsContent context="mushaf" />);

  const control = screen.getByTestId(SWITCH);
  expect(control.props.value).toBe(true);
  expect(control.props.disabled).toBe(true);
  expect(control.props.accessibilityHint).toBe(PAGE_VIEW_TEXT);
  expect(screen.getByTestId(PAGE_VIEW_HELP)).toHaveTextContent(PAGE_VIEW_TEXT);
});

it('shows no page-view line in list view', () => {
  render(<MushafSettingsContent context="mushaf" />);

  expect(screen.getByTestId(SWITCH).props.accessibilityHint).toBeUndefined();
  expect(screen.queryByTestId(PAGE_VIEW_HELP)).toBeNull();
});

it('follows the reading aids in Settings, whatever the view type', () => {
  useMushafSettingsStore.setState({viewMode: 'mushaf'});
  render(<MushafSettingsContent />);

  const control = screen.getByTestId(SWITCH);
  expect(control.props.value).toBe(false);
  expect(control.props.disabled).toBeFalsy();
  expect(screen.queryByTestId(PAGE_VIEW_HELP)).toBeNull();
});

it('counts word by word and transliteration as reading aids', () => {
  const none = {
    showTranslation: false,
    showTransliteration: false,
    showWBW: false,
  };
  expect(showsArabicOnly(none)).toBe(true);
  expect(showsArabicOnly({...none, showTranslation: true})).toBe(false);
  expect(showsArabicOnly({...none, showTransliteration: true})).toBe(false);
  expect(showsArabicOnly({...none, showWBW: true})).toBe(false);
});

// TECH_DEBT #373 (issue #910): the switch can change before the saved set
// hydrates. The stored blob holds `savedAids: null`, so zustand's merge keeps
// the stored null over a save made before the read came back, and the replay
// of #457 adds no key. The switch must wait for the hydration.
describe('before the saved set hydrates (TECH_DEBT #373)', () => {
  const {guardedJSONStorage} = jest.requireActual(
    '@/services/storage/hydrationGuardedStorage',
  ) as typeof import('@/services/storage/hydrationGuardedStorage');

  /** A storage whose read resolves only when the test calls `finish()`. */
  function slowStorage(stored: string | null) {
    let finish: () => void = () => undefined;
    const disk = new Map<string, string>();
    const base = {
      getItem: (name: string) =>
        new Promise<string | null>(resolve => {
          finish = () => resolve(disk.get(name) ?? stored);
        }),
      setItem: async (name: string, value: string) => {
        disk.set(name, value);
      },
      removeItem: async (name: string) => {
        disk.delete(name);
      },
    };
    return {base, finish: () => finish(), disk};
  }

  const STORED_NULL = JSON.stringify({state: {savedAids: null}, version: 1});

  async function startSlowHydration(stored: string | null) {
    const slow = slowStorage(stored);
    useArabicOnlyStore.persist.setOptions({
      storage: guardedJSONStorage('qariah-arabic-only-store', slow.base),
    });
    const done = useArabicOnlyStore.persist.rehydrate();
    expect(useArabicOnlyStore.persist.hasHydrated()).toBe(false);
    return {
      ...slow,
      finish: async () => {
        slow.finish();
        await done;
      },
    };
  }

  it('gives back the transliteration when the switch turns on before the hydration', async () => {
    useMushafSettingsStore.setState({showTransliteration: true});
    const slow = await startSlowHydration(STORED_NULL);

    setArabicOnly(true);
    expect(showsArabicOnly(aids())).toBe(true);
    await slow.finish();
    setArabicOnly(false);

    expect(aids()).toEqual({
      showTranslation: true,
      showTransliteration: true,
      showWBW: false,
    });
  });

  it('gives back the saved set when the switch turns off before the hydration', async () => {
    // The user turned the switch on in an earlier session.
    useMushafSettingsStore.setState({showTranslation: false});
    const saved = {
      showTranslation: true,
      showTransliteration: true,
      showWBW: false,
    };
    const slow = await startSlowHydration(
      JSON.stringify({state: {savedAids: saved}, version: 1}),
    );

    setArabicOnly(false);
    await slow.finish();

    expect(aids()).toEqual(saved);
    expect(useArabicOnlyStore.getState().savedAids).toBeNull();
  });

  it('keeps the last choice after on, off, on before the hydration', async () => {
    useMushafSettingsStore.setState({showTransliteration: true});
    const slow = await startSlowHydration(STORED_NULL);

    setArabicOnly(true);
    setArabicOnly(false);
    expect(aids().showTransliteration).toBe(true);
    setArabicOnly(true);
    await slow.finish();

    expect(showsArabicOnly(aids())).toBe(true);
    setArabicOnly(false);
    expect(aids()).toEqual({
      showTranslation: true,
      showTransliteration: true,
      showWBW: false,
    });
  });

  it('shows the aids at once when the switch turns off before the read', async () => {
    useMushafSettingsStore.setState({showTransliteration: true});
    await startSlowHydration(STORED_NULL);

    setArabicOnly(true);
    setArabicOnly(false);

    // The read has not come back (it can fail); the aids show already.
    expect(aids()).toEqual({
      showTranslation: true,
      showTransliteration: true,
      showWBW: false,
    });
  });

  it('keeps the aids after two fast taps off', async () => {
    useMushafSettingsStore.setState({showTransliteration: true});
    const slow = await startSlowHydration(STORED_NULL);
    setArabicOnly(true);
    await slow.finish();

    setArabicOnly(false);
    setArabicOnly(false);

    expect(aids()).toEqual({
      showTranslation: true,
      showTransliteration: true,
      showWBW: false,
    });
  });
});
