// @ai-generated
// Qariah (#920, TECH_DEBT #402, option B): the Arabic honorific stays whole on
// a one-line card name, and the Listen-row card shows "Hafs · ~2010s" only
// when the whole caption fits. The names come from the shipped catalog, so
// the test holds no typed Arabic.
import React from 'react';
import {StyleSheet, Text} from 'react-native';
import TestRenderer, {act, type ReactTestRenderer} from 'react-test-renderer';
import {
  HONORIFIC_FONT_FAMILY,
  QariahReciterName,
} from '@/components/QariahReciterName';
import type {Reciter} from '@/data/reciterData';
import type {Theme} from '@/utils/themeUtils';

jest.mock('react-i18next', () => ({
  useTranslation: () => ({
    t: (key: string, opts?: Record<string, unknown>) => {
      if (key === 'qariah:reciterCard.rewayahWithEra') {
        return `${opts?.rewayah} · ${opts?.era}`;
      }
      return opts?.count !== undefined ? `${key}:${opts.count}` : key;
    },
  }),
}));
jest.mock('@/i18n/format', () => ({
  getReciterDisplayName: (r: {name: string}) => r.name,
}));
// Like the real `asChild` Link, the stand-in rejects an array style on its
// child (standing rule, S52).
jest.mock('expo-router', () => {
  const {View: MockView} = jest.requireActual('react-native');
  const MockLink = ({children}: {children: {props?: {style?: unknown}}}) => {
    if (Array.isArray(children?.props?.style)) {
      throw new Error('Link asChild: array style on the child');
    }
    return (
      <MockView testID="profile-link">
        {children as unknown as React.ReactNode}
      </MockView>
    );
  };
  MockLink.AppleZoom = ({children}: {children: unknown}) => children;
  return {Link: MockLink};
});
jest.mock('expo-glass-effect', () => ({
  GlassView: ({children}: {children: unknown}) => children,
}));
jest.mock('@/hooks/useGlassProps', () => ({
  USE_GLASS: false,
  useGlassColorScheme: () => 'light',
}));
jest.mock('@/components/ReciterImage', () => ({ReciterImage: () => null}));
jest.mock('@/components/badges/FollowAlongBadge', () => ({
  FollowAlongBadge: () => null,
}));
jest.mock('@/components/badges/MemorizeWithMeBadge', () => ({
  MemorizeWithMeBadge: () => null,
}));
jest.mock('@/components/Icons', () => ({PlayIcon: () => null}));

type CatalogEntry = {name: string; name_arabic?: string | null};
const catalog: CatalogEntry[] = require('../../assets/data/catalog.json');
const found = catalog.find(r => r.name.startsWith('Anwar Mansour'));
if (!found) throw new Error('no catalog entry for Anwar Mansour');
const ANWAR: CatalogEntry = found;
const HONORIFIC = ANWAR.name
  .replace('Anwar Mansour', '')
  .replace('(~2010s)', '')
  .trim();

let mounted: ReactTestRenderer | undefined;
function render(
  element: Parameters<typeof TestRenderer.create>[0],
): ReactTestRenderer {
  act(() => {
    mounted = TestRenderer.create(element);
  });
  if (!mounted) throw new Error('not rendered');
  return mounted;
}
afterEach(() => {
  act(() => mounted?.unmount());
  mounted = undefined;
});

function textNodes(r: ReactTestRenderer) {
  const text: unknown = Text;
  return r.root.findAll(n => n.type === text);
}
function textsOf(r: ReactTestRenderer): string[] {
  return textNodes(r).map(n => [n.props.children].flat().join(''));
}

describe('QariahReciterName', () => {
  const nameStyle = {
    fontSize: 11,
    fontFamily: 'Manrope-SemiBold',
    width: 80,
    marginTop: 2,
    textAlign: 'center' as const,
  };

  it('renders a name with no honorific as one Text, as before', () => {
    const r = render(
      <QariahReciterName name="Zaynab Talha" style={nameStyle} />,
    );
    const nodes = textNodes(r);
    expect(nodes).toHaveLength(1);
    expect(nodes[0].props.numberOfLines).toBe(1);
    expect(nodes[0].props.style).toBe(nameStyle);
    expect(textsOf(r)).toEqual(['Zaynab Talha']);
  });

  it('cuts only the name and keeps the honorific whole, with no era note', () => {
    const r = render(<QariahReciterName name={ANWAR.name} style={nameStyle} />);
    expect(textsOf(r)).toEqual(['Anwar Mansour', HONORIFIC]);
    const [base, honorific] = textNodes(r);
    expect(base.props.numberOfLines).toBe(1);
    expect(StyleSheet.flatten(base.props.style).flexShrink).toBe(1);
    const hon = StyleSheet.flatten(honorific.props.style);
    expect(hon.flexShrink).toBe(0);
    expect(hon.fontFamily).toBe(HONORIFIC_FONT_FAMILY);
    expect(hon.letterSpacing).toBe(0);
    expect(hon.fontSize).toBe(11);
    // The layout keys move to the row; the texts keep the glyph style.
    expect(hon.width).toBeUndefined();
    expect(hon.textAlign).toBeUndefined();
  });

  it('splits the Arabic catalog name by the same rule', () => {
    const arabic = ANWAR.name_arabic ?? '';
    const r = render(<QariahReciterName name={arabic} style={nameStyle} />);
    const texts = textsOf(r);
    expect(texts).toHaveLength(2);
    expect(texts[1]).toBe(HONORIFIC);
    expect(arabic.startsWith(texts[0])).toBe(true);
  });

  it('is one accessibility element with the full name when it is its own element', () => {
    const r = render(
      <QariahReciterName name={ANWAR.name} style={nameStyle} ownElement />,
    );
    const row = r.root.find(
      n => (n.type as unknown) === 'View' && n.props.accessible === true,
    );
    expect(row.props.accessibilityLabel).toBe(ANWAR.name);
  });
});

describe('BrowseReciterCard (option B caption)', () => {
  const {BrowseReciterCard} = require('@/components/browse/BrowseReciterCard');
  const theme = {
    colors: {text: '#111111', textSecondary: '#666666', background: '#fff'},
  } as unknown as Theme;
  const reciter = (name: string, rewayat = ["Hafs A'n Assem"]): Reciter =>
    ({
      id: 'r1',
      name,
      image_url: null,
      rewayat: rewayat.map((n, i) => ({id: `rw${i}`, name: n})),
    }) as unknown as Reciter;
  const card = (r: Reciter, props: Record<string, unknown> = {}) => (
    <BrowseReciterCard
      reciter={r}
      onPress={jest.fn()}
      width={120}
      height={140}
      theme={theme}
      {...props}
    />
  );
  const measure = (r: ReactTestRenderer) =>
    r.root.findAll(
      n =>
        (n.type as unknown) === 'Text' && n.props.testID === 'caption-measure',
    );
  const layout = (r: ReactTestRenderer, lines: number) =>
    act(() => {
      measure(r)[0].props.onTextLayout({
        nativeEvent: {lines: Array.from({length: lines}, () => ({}))},
      });
    });
  const visibleCaption = (r: ReactTestRenderer) =>
    textNodes(r)
      .filter(n => n.props.testID !== 'caption-measure')
      .map(n => [n.props.children].flat().join(''))
      .pop();
  const linkButton = (r: ReactTestRenderer) =>
    r.root.findAll(
      n => n.props.accessibilityRole === 'button' && typeof n.type !== 'string',
    )[0];

  it('shows the rewayah alone until the long caption is measured', () => {
    const r = render(card(reciter(ANWAR.name)));
    expect(visibleCaption(r)).toBe('Hafs');
    expect(measure(r)).toHaveLength(1);
    expect(textsOf(r)).toContain('Hafs · ~2010s');
  });

  it('shows "Hafs · ~2010s" when the whole caption fits on one line', () => {
    const r = render(card(reciter(ANWAR.name)));
    layout(r, 1);
    expect(visibleCaption(r)).toBe('Hafs · ~2010s');
    expect(linkButton(r).props.accessibilityLabel).toBe(
      `${ANWAR.name}, Hafs · ~2010s`,
    );
  });

  it('keeps the rewayah alone when the caption needs two lines', () => {
    const r = render(card(reciter(ANWAR.name, ['Hafs', 'Warsh', 'Qalon'])));
    layout(r, 2);
    expect(visibleCaption(r)).toBe('reciterCard.rewayatAvailable:3');
  });

  it('shows the honorific whole on the name line', () => {
    const r = render(card(reciter(ANWAR.name)));
    expect(textsOf(r).slice(0, 2)).toEqual(['Anwar Mansour', HONORIFIC]);
  });

  it('draws a name with no honorific as before, with no measure text', () => {
    const r = render(card(reciter('Zaynab Talha')));
    expect(measure(r)).toHaveLength(0);
    expect(textsOf(r)).toEqual(['Zaynab Talha', 'Hafs']);
    expect(linkButton(r).props.accessibilityLabel).toBe('Zaynab Talha, Hafs');
  });

  it('shows no era note when a badge shares the caption line', () => {
    const r = render(card(reciter(ANWAR.name), {showFollowAlong: true}));
    expect(measure(r)).toHaveLength(0);
    expect(visibleCaption(r)).toBe('Hafs');
  });

  it('keeps "Follow along" in the label of a linked card', () => {
    const r = render(card(reciter('Zaynab Talha'), {showFollowAlong: true}));
    expect(linkButton(r).props.accessibilityLabel).toBe(
      'Zaynab Talha, Hafs, collection:followAlongBadge',
    );
  });
});
