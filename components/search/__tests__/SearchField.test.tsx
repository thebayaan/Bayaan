// @ai-generated
/**
 * Behaviour tests for the single shared `SearchField` component
 * (search-guidelines §2.2 B2/B3/B5, §3.2).
 */
import React from 'react';
import {Keyboard, Text, TextInput} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import {SearchField} from '../SearchField';

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: true,
      colors: {
        text: '#ffffff',
        textSecondary: '#aaaaaa',
        background: '#000000',
      },
      fonts: {
        regular: 'Manrope-Regular',
        medium: 'Manrope-Medium',
        semiBold: 'Manrope-SemiBold',
        bold: 'Manrope-Bold',
      },
    },
  }),
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/components/ActionIcons', () => ({SearchIcon: () => null}));

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

function findInput(r: TestRenderer.ReactTestRenderer) {
  const inputType: unknown = TextInput;
  return r.root.find(n => n.type === inputType);
}

function allTexts(r: TestRenderer.ReactTestRenderer): unknown[] {
  const textType: unknown = Text;
  return r.root.findAll(n => n.type === textType).map(n => n.props.children);
}

let renderer: TestRenderer.ReactTestRenderer | null = null;
let errorSpy: jest.SpyInstance;

beforeEach(() => {
  errorSpy = jest.spyOn(console, 'error').mockImplementation(() => undefined);
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
  errorSpy.mockRestore();
});

describe('SearchField', () => {
  it('sets B3 keyboard and input props (no autocorrect, lowercase, search return, themed keyboard)', () => {
    act(() => {
      renderer = TestRenderer.create(
        <SearchField
          value=""
          onChangeText={jest.fn()}
          placeholder="Search surahs"
        />,
      );
    });
    const input = findInput(renderer!);
    expect(input.props.autoCorrect).toBe(false);
    expect(input.props.autoCapitalize).toBe('none');
    expect(input.props.returnKeyType).toBe('search');
    expect(input.props.keyboardAppearance).toBe('dark');
    expect(input.props.clearButtonMode).toBe('never');
    expect(input.props.placeholder).toBe('Search surahs');
  });

  it('omits the Cancel button on always-visible fields (no onCancel prop)', () => {
    act(() => {
      renderer = TestRenderer.create(
        <SearchField value="yaseen" onChangeText={jest.fn()} />,
      );
    });
    const cancels = renderer!.root.findAll(
      n => n.props.testID === 'search-field-cancel',
    );
    expect(cancels).toHaveLength(0);
  });

  it('keeps local text responsive during fast typing before parent value catches up (B2)', () => {
    const onChangeText = jest.fn();
    act(() => {
      renderer = TestRenderer.create(
        <SearchField value="" onChangeText={onChangeText} />,
      );
    });
    const input = findInput(renderer!);
    act(() => {
      input.props.onChangeText('yas');
      input.props.onChangeText('yaseen');
    });
    expect(onChangeText).toHaveBeenLastCalledWith('yaseen');
    expect(findInput(renderer!).props.value).toBe('yaseen');
  });

  it('Clear (×) empties text and keeps focus without calling onCancel (B5)', () => {
    const onChangeText = jest.fn();
    const onCancel = jest.fn();
    const fieldRef =
      React.createRef<import('react-native').TextInputInstance>();
    act(() => {
      renderer = TestRenderer.create(
        <SearchField
          ref={fieldRef}
          value="yaseen"
          onChangeText={onChangeText}
          onCancel={onCancel}
        />,
      );
    });

    const focusSpy = jest
      .spyOn(fieldRef.current!, 'focus')
      .mockImplementation(() => undefined);

    try {
      const clearBtn = renderer!.root.find(
        n =>
          n.props.testID === 'search-field-clear' && typeof n.type !== 'string',
      );
      jest.useFakeTimers();
      act(() => {
        clearBtn.props.onPress();
      });
      // @ai: the field empties at once; the screen hears it one tick later.
      expect(findInput(renderer!).props.value).toBe('');
      expect(onChangeText).not.toHaveBeenCalled();
      act(() => {
        jest.runAllTimers();
      });
      expect(onChangeText).toHaveBeenCalledWith('');
      expect(onCancel).not.toHaveBeenCalled();
      expect(focusSpy).toHaveBeenCalledTimes(1);
      expect(findInput(renderer!).props.value).toBe('');
    } finally {
      jest.useRealTimers();
      focusSpy.mockRestore();
    }
  });

  it('Cancel empties text, blurs, dismisses keyboard, and calls onCancel (B5)', () => {
    const onChangeText = jest.fn();
    const onCancel = jest.fn();
    const fieldRef =
      React.createRef<import('react-native').TextInputInstance>();
    const dismissSpy = jest
      .spyOn(Keyboard, 'dismiss')
      .mockImplementation(() => undefined);

    act(() => {
      renderer = TestRenderer.create(
        <SearchField
          ref={fieldRef}
          value="husary"
          onChangeText={onChangeText}
          onCancel={onCancel}
        />,
      );
    });

    const blurSpy = jest
      .spyOn(fieldRef.current!, 'blur')
      .mockImplementation(() => undefined);

    try {
      const cancelBtn = renderer!.root.find(
        n =>
          n.props.testID === 'search-field-cancel' &&
          typeof n.type !== 'string',
      );
      act(() => {
        cancelBtn.props.onPress();
      });

      expect(onChangeText).toHaveBeenCalledWith('');
      expect(blurSpy).toHaveBeenCalledTimes(1);
      expect(dismissSpy).toHaveBeenCalledTimes(1);
      expect(onCancel).toHaveBeenCalledTimes(1);
      expect(findInput(renderer!).props.value).toBe('');
    } finally {
      blurSpy.mockRestore();
      dismissSpy.mockRestore();
    }
  });

  it('renders resultLabel below the field when provided (U4)', () => {
    act(() => {
      renderer = TestRenderer.create(
        <SearchField
          value="baqarah"
          onChangeText={jest.fn()}
          resultLabel="3 of 24"
        />,
      );
    });
    const labels = allTexts(renderer!);
    expect(labels).toContain('3 of 24');
  });
});
