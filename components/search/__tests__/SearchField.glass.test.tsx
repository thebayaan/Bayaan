// @ai-generated
/**
 * On iOS 26 glass, SearchField draws a glass capsule and closes with a round
 * glass ✕ instead of the word "Cancel" (search-guidelines U1c).
 */
import React from 'react';
import {Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import {SearchField} from '../SearchField';

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: false,
      colors: {text: '#000000', textSecondary: '#666666'},
      fonts: {medium: 'Manrope-Medium', semiBold: 'Manrope-SemiBold'},
    },
  }),
}));
jest.mock('@/hooks/useGlassProps', () => ({
  USE_GLASS: true,
  useGlassColorScheme: () => 'light',
  useGlassTint: () => 'rgba(0,0,0,0)',
}));
jest.mock('expo-glass-effect', () => ({GlassView: 'GlassView'}));
jest.mock('@expo/vector-icons', () => ({Feather: 'Feather'}));
jest.mock('@/components/ActionIcons', () => ({SearchIcon: () => null}));

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

describe('SearchField on glass', () => {
  it('uses a glass capsule and a round ✕ for Cancel', () => {
    const onCancel = jest.fn();
    let renderer!: TestRenderer.ReactTestRenderer;
    act(() => {
      renderer = TestRenderer.create(
        <SearchField value="" onChangeText={jest.fn()} onCancel={onCancel} />,
      );
    });

    // One glass capsule for the field and one for the ✕.
    expect(renderer.root.findAllByType('GlassView' as never)).toHaveLength(2);

    const cancel = renderer.root.find(
      n =>
        n.props.testID === 'search-field-cancel' && typeof n.type !== 'string',
    );
    expect(cancel.props.accessibilityLabel).toBeTruthy();
    expect(
      cancel.findAllByType('Feather' as never).map(n => n.props.name),
    ).toEqual(['x']);
    const textType: unknown = Text;
    expect(cancel.findAll(n => n.type === textType)).toHaveLength(0);

    act(() => cancel.props.onPress());
    expect(onCancel).toHaveBeenCalledTimes(1);
    act(() => renderer.unmount());
  });

  it('draws no ✕ on always-visible fields', () => {
    let renderer!: TestRenderer.ReactTestRenderer;
    act(() => {
      renderer = TestRenderer.create(
        <SearchField value="" onChangeText={jest.fn()} />,
      );
    });
    expect(renderer.root.findAllByType('GlassView' as never)).toHaveLength(1);
    expect(
      renderer.root.findAll(n => n.props.testID === 'search-field-cancel'),
    ).toHaveLength(0);
    act(() => renderer.unmount());
  });
});
