// @ai-generated
// #1058: on iOS the "Arabic text only" switch must not be React Native's
// Switch. Its iOS view (RCTSwitchComponentView) sends a deferred UISwitch
// change without a null check of its event emitter, and the app crashed when
// the sheet unmounted the switch first (Sentry QARIAHV2-8T). The switch is a
// NativeSwitch (a SwiftUI toggle) on iOS, like the other switches of the sheet.
import React from 'react';
import {Platform, Switch} from 'react-native';
import {render, screen} from '@testing-library/react-native';

jest.mock('react-i18next', () => ({
  useTranslation: () => ({t: (key: string) => key}),
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({theme: {colors: {text: '#000000'}, isDarkMode: false}}),
}));

import {ArabicOnlySwitch} from '@/components/mushaf/ArabicOnlySwitch';

const styles = {
  card: {},
  optionRow: {},
  optionLabel: {},
  switchStyle: {},
  helperText: {},
};
const trackColor = {false: '#eeeeee', true: '#555555'};

it('renders a native toggle, not the React Native Switch, on iOS', () => {
  expect(Platform.OS).toBe('ios');
  render(<ArabicOnlySwitch styles={styles} trackColor={trackColor} />);

  expect(screen.UNSAFE_queryAllByType(Switch)).toHaveLength(0);
  expect(screen.getByTestId('mushaf-arabic-only-switch')).toBeTruthy();
});
