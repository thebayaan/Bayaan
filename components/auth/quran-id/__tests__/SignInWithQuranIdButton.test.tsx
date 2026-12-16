// @ai-generated
const mockTheme = {isDarkMode: false};
const mockMotion = {reduced: false};

jest.mock('react-native-reanimated', () => ({
  useReducedMotion: () => mockMotion.reduced,
}));

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: mockTheme.isDarkMode,
      colors: {text: '#111111', background: '#FFFFFF'},
    },
    isDarkMode: mockTheme.isDarkMode,
  }),
}));

import React from 'react';
import {StyleSheet} from 'react-native';
import Svg, {Path} from 'react-native-svg';
import renderer, {act} from 'react-test-renderer';
import {SignInWithQuranIdButton} from '../SignInWithQuranIdButton';
import {QuranIdMark} from '../QuranIdMark';
import {QURAN_ID_ART} from '../quranIdArt';
import type {QuranIdButtonSize, QuranIdButtonVariant} from '../quranIdTokens';

type Props = React.ComponentProps<typeof SignInWithQuranIdButton>;

async function render(props: Partial<Props> = {}) {
  let tree!: renderer.ReactTestRenderer;
  await act(async () => {
    tree = renderer.create(
      <SignInWithQuranIdButton onPress={jest.fn()} {...props} />,
    );
  });
  return tree;
}

// @types/react-test-renderer bundles its own @types/react, so findByType
// rejects these component types; compare them directly instead.
function allOfType(root: renderer.ReactTestInstance, type: unknown) {
  return root.findAll(node => (node.type as unknown) === type);
}

function oneOfType(root: renderer.ReactTestInstance, type: unknown) {
  const [node, ...rest] = allOfType(root, type);
  if (!node || rest.length) throw new Error('Expected exactly one instance');
  return node;
}

// Pressable is memoised, so find it by its props rather than its type.
function pressable(tree: renderer.ReactTestRenderer) {
  const [button] = tree.root.findAll(
    node =>
      node.props.testID === 'sign-in-with-quran-id' &&
      typeof node.props.onPress === 'function',
  );
  if (!button) throw new Error('Expected the Pressable');
  return button;
}

// The pill's background is the artwork's first path.
function pillFill(tree: renderer.ReactTestRenderer) {
  return allOfType(tree.root, Path)[0].props.fill;
}

function pathData(tree: renderer.ReactTestRenderer) {
  return allOfType(tree.root, Path).map(path => path.props.d);
}

// The view that carries the artwork's opacity and press transform.
function artWrapper(tree: renderer.ReactTestRenderer) {
  return tree.root.findByProps({testID: 'sign-in-with-quran-id-art'});
}

// Pressable renders its children for the pressed state it is given.
async function renderPressed(tree: renderer.ReactTestRenderer) {
  const children = pressable(tree).props.children as (state: {
    pressed: boolean;
    hovered: boolean;
  }) => React.ReactElement;
  let pressed!: renderer.ReactTestRenderer;
  await act(async () => {
    pressed = renderer.create(<>{children({pressed: true, hovered: false})}</>);
  });
  return pressed;
}

beforeEach(() => {
  mockTheme.isDarkMode = false;
});

describe('SignInWithQuranIdButton', () => {
  it('is a button named "Sign in with Quran ID" showing the green kit artwork', async () => {
    const tree = await render();
    const button = pressable(tree);
    expect(button.props.accessibilityRole).toBe('button');
    expect(button.props.accessibilityLabel).toBe('Sign in with Quran ID');
    expect(button.props.accessibilityLanguage).toBe('en');
    expect(button.props.accessibilityState).toEqual({
      disabled: false,
      busy: false,
    });
    expect(pathData(tree)).toEqual(
      QURAN_ID_ART.buttonGreen.paths.map(path => path.d),
    );
    expect(pillFill(tree)).toBe('#1BDAA5');
  });

  it.each([
    ['green', '#1BDAA5'],
    ['dark', '#003223'],
    ['white', 'white'],
    ['black', '#0A0B0D'],
  ] as const)('renders the %s variant from the kit', async (variant, fill) => {
    const tree = await render({variant});
    expect(pillFill(tree)).toBe(fill);
  });

  it.each([
    ['green', '#1BDAA5'],
    ['dark', '#1BDAA5'],
    ['white', 'white'],
    ['black', 'white'],
  ] as const)(
    'in dark mode shows %s as the variant the kit allows on dark surfaces',
    async (variant: QuranIdButtonVariant, fill) => {
      mockTheme.isDarkMode = true;
      const tree = await render({variant});
      expect(pillFill(tree)).toBe(fill);
    },
  );

  it.each([
    ['lg', 48, 0],
    ['md', 40, 2],
    ['sm', 32, 6],
  ] as const)(
    'scales the %s size to %ipt and pads the tap target to 44pt',
    async (size: QuranIdButtonSize, height, padding) => {
      const tree = await render({size});
      const svg = oneOfType(tree.root, Svg);
      expect(svg.props.height).toBe(height);
      expect(svg.props.width).toBeCloseTo((height * 237) / 48);
      const style = StyleSheet.flatten(pressable(tree).props.style);
      expect(style.paddingVertical).toBe(padding);
      expect(height + padding * 2).toBeGreaterThanOrEqual(44);
    },
  );

  it('calls onPress', async () => {
    const onPress = jest.fn();
    const tree = await render({onPress});
    await act(async () => {
      pressable(tree).props.onPress();
    });
    expect(onPress).toHaveBeenCalledTimes(1);
  });

  it('dims and disables the button when disabled', async () => {
    const tree = await render({disabled: true});
    const button = pressable(tree);
    expect(button.props.disabled).toBe(true);
    expect(button.props.accessibilityState).toEqual({
      disabled: true,
      busy: false,
    });
    const art = artWrapper(tree);
    expect(StyleSheet.flatten(art.props.style).opacity).toBe(0.5);
    expect(
      tree.root.findAllByProps({testID: 'sign-in-with-quran-id-loading'}),
    ).toHaveLength(0);
  });

  it('shows a spinner beside the dimmed pill while loading', async () => {
    const tree = await render({loading: true});
    const button = pressable(tree);
    expect(button.props.disabled).toBe(true);
    expect(button.props.accessibilityState).toEqual({
      disabled: true,
      busy: true,
    });
    expect(
      tree.root.findAllByProps({testID: 'sign-in-with-quran-id-loading'}),
    ).not.toHaveLength(0);
    // The label stays readable: the artwork is dimmed, not replaced.
    expect(pathData(tree)).toHaveLength(QURAN_ID_ART.buttonGreen.paths.length);
  });

  it('darkens and slightly shrinks the pill while pressed', async () => {
    const tree = await render({size: 'md'});
    const pressed = await renderPressed(tree);
    const overlay = pressed.root.findByProps({
      testID: 'sign-in-with-quran-id-pressed',
    });
    const overlayStyle = StyleSheet.flatten(overlay.props.style);
    expect(overlayStyle.backgroundColor).toBe('rgba(0, 0, 0, 0.12)');
    expect(overlayStyle.borderRadius).toBe(20);
    const art = artWrapper(pressed);
    expect(StyleSheet.flatten(art.props.style).transform).toEqual([
      {scale: 0.985},
    ]);
  });

  it('darkens the pill without shrinking it when reduce motion is on', async () => {
    mockMotion.reduced = true;
    try {
      const pressed = await renderPressed(await render({size: 'md'}));
      expect(
        pressed.root.findAllByProps({testID: 'sign-in-with-quran-id-pressed'}),
      ).not.toHaveLength(0);
      expect(
        StyleSheet.flatten(artWrapper(pressed).props.style)?.transform,
      ).toBeUndefined();
    } finally {
      mockMotion.reduced = false;
    }
  });

  it.each([
    ['lg', 24, 24],
    ['md', 20, 18],
    ['sm', 16, 10],
  ] as const)(
    'keeps half the %s pill height clear on every side',
    async (size, clear, vertical) => {
      const style = StyleSheet.flatten(
        pressable(await render({size})).props.style,
      );
      // The tap padding inside the button counts towards the clear space.
      expect(style.marginVertical + style.paddingVertical).toBe(clear);
      expect(style.marginVertical).toBe(vertical);
      expect(style.marginHorizontal).toBe(clear);
    },
  );

  it('keeps the spinner outside the clear space of half the pill height', async () => {
    const tree = await render({size: 'md', loading: true});
    const [spinner] = tree.root.findAll(
      node =>
        node.props.testID === 'sign-in-with-quran-id-loading' &&
        node.props.style !== undefined,
    );
    expect(StyleSheet.flatten(spinner.props.style).marginLeft).toBe(20);
  });

  it.each([
    [false, '#0B7557'],
    [true, '#1BDAA5'],
  ] as const)(
    'draws a 3pt focus ring 3pt outside the pill on keyboard focus (dark mode %s)',
    async (isDarkMode, color) => {
      mockTheme.isDarkMode = isDarkMode;
      const tree = await render({size: 'md'});
      const ring = () =>
        tree.root.findAllByProps({testID: 'sign-in-with-quran-id-focus-ring'});
      expect(ring()).toHaveLength(0);
      await act(async () => {
        pressable(tree).props.onFocus();
      });
      const style = StyleSheet.flatten(ring()[0].props.style);
      expect(style).toMatchObject({
        position: 'absolute',
        borderWidth: 3,
        borderColor: color,
        top: -6,
        left: -6,
        borderRadius: 26,
      });
      await act(async () => {
        pressable(tree).props.onBlur();
      });
      expect(ring()).toHaveLength(0);
    },
  );

  it('shows no pressed state while loading', async () => {
    const tree = await render({loading: true});
    const pressed = await renderPressed(tree);
    expect(
      pressed.root.findAllByProps({testID: 'sign-in-with-quran-id-pressed'}),
    ).toHaveLength(0);
  });
});

describe('QuranIdMark', () => {
  it('draws the kit mark at the given size, hidden from screen readers', async () => {
    let tree!: renderer.ReactTestRenderer;
    await act(async () => {
      tree = renderer.create(<QuranIdMark size={20} />);
    });
    const svg = oneOfType(tree.root, Svg);
    expect(svg.props.width).toBe(20);
    expect(svg.props.height).toBe(20);
    expect(pathData(tree)).toEqual(QURAN_ID_ART.mark.paths.map(path => path.d));
    const wrapper = tree.root.findByProps({testID: 'quran-id-mark'});
    expect(wrapper.props.accessibilityElementsHidden).toBe(true);
    expect(wrapper.props.importantForAccessibility).toBe('no-hide-descendants');
  });
});
