// @ai-generated
import React from 'react';
import {Alert, Text, type AlertButton} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import HifzSetupScreen from '@/app/hifz/setup';
import {useHifzStore} from '@/store/hifzStore';
import {DEFAULT_HIFZ_PROFILE} from '@/services/hifz/types';

// Strings come from the app's English resources (test-utils/setupI18n.ts).

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#111111', textSecondary: '#555555', background: '#fff'},
      isDarkMode: false,
    },
  }),
}));

const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => undefined);
let renderer: TestRenderer.ReactTestRenderer | null = null;

function learnFrom(ayah: number): TestRenderer.ReactTestRenderer {
  useHifzStore.setState({
    setUp: true,
    profile: {...DEFAULT_HIFZ_PROFILE, sabaq: {surah: 67, ayah}},
  });
  act(() => {
    renderer = TestRenderer.create(<HifzSetupScreen />);
  });
  return renderer!;
}

function stopLearning(r: TestRenderer.ReactTestRenderer): void {
  const button = r.root.findAll(
    n =>
      typeof n.props.onPress === 'function' &&
      n
        .findAll(m => (m.type as unknown) === Text)
        .some(m => m.props.children === 'Not learning anything new'),
  )[0];
  act(() => button.props.onPress());
}

beforeEach(() => alert.mockClear());
afterEach(() => act(() => renderer?.unmount()));

describe('leaving the lesson', () => {
  it('asks first once part of the surah is learnt', () => {
    const r = learnFrom(12);
    stopLearning(r);
    expect(useHifzStore.getState().profile.sabaq).toEqual({
      surah: 67,
      ayah: 12,
    });
    const buttons = alert.mock.calls[0][2] as AlertButton[];
    act(() => buttons[1].onPress?.());
    expect(useHifzStore.getState().profile.sabaq).toBeNull();
  });

  it('does not ask when nothing would be lost', () => {
    const r = learnFrom(1);
    stopLearning(r);
    expect(alert).not.toHaveBeenCalled();
    expect(useHifzStore.getState().profile.sabaq).toBeNull();
  });
});
