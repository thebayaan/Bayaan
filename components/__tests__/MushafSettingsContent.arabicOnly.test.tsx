// @ai-generated
// Qariah (#680): the "Arabic text only" switch is the first control of Mushaf
// Settings. It hides the translation, the transliteration and word by word in
// one tap, and in the reader's page view (Arabic only by design) it is on and
// disabled.
import React from 'react';
import {Switch} from 'react-native';
import {act, fireEvent, render, screen} from '@testing-library/react-native';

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

const SWITCH = 'mushaf-arabic-only-switch';

function aids() {
  const {showTranslation, showTransliteration, showWBW} =
    useMushafSettingsStore.getState();
  return {showTranslation, showTransliteration, showWBW};
}

beforeEach(() => {
  // The English defaults: the translation shows, the other aids do not.
  useMushafSettingsStore.setState({
    showTranslation: true,
    showTransliteration: false,
    showWBW: false,
    viewMode: 'list',
  });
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

  act(() => {
    fireEvent(screen.getByTestId(SWITCH), 'valueChange', true);
  });

  expect(aids()).toEqual({
    showTranslation: false,
    showTransliteration: false,
    showWBW: false,
  });
  expect(screen.getByTestId(SWITCH).props.value).toBe(true);
});

it('shows the translation again when the user turns it off', () => {
  setArabicOnly(true);
  render(<MushafSettingsContent context="mushaf" />);
  expect(screen.getByTestId(SWITCH).props.value).toBe(true);

  act(() => {
    fireEvent(screen.getByTestId(SWITCH), 'valueChange', false);
  });

  expect(aids()).toEqual({
    showTranslation: true,
    showTransliteration: false,
    showWBW: false,
  });
  expect(screen.getByTestId(SWITCH).props.value).toBe(false);
});

it("is on and disabled in the reader's page view, which shows Arabic only", () => {
  useMushafSettingsStore.setState({viewMode: 'mushaf'});
  render(<MushafSettingsContent context="mushaf" />);

  const control = screen.getByTestId(SWITCH);
  expect(control.props.value).toBe(true);
  expect(control.props.disabled).toBe(true);
});

it('follows the reading aids in Settings, whatever the view type', () => {
  useMushafSettingsStore.setState({viewMode: 'mushaf'});
  render(<MushafSettingsContent />);

  const control = screen.getByTestId(SWITCH);
  expect(control.props.value).toBe(false);
  expect(control.props.disabled).toBeFalsy();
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
