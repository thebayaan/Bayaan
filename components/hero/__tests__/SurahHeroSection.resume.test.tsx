// @ai-generated
/**
 * The surah card's link (SurahHeroSection, SurahsHero.tsx). As "Continue
 * reading" it opens the reader at the last-read page: a page of IndoPak's own
 * pages names its edition, and a Madani page goes as it always did, with the
 * page alone (page-edition decision 1, stock-layout.md). With no page, it opens
 * its surah.
 */
import React from 'react';
import {act, create, type ReactTestRenderer} from 'react-test-renderer';

// The link is under test, not what it draws.
jest.mock('expo-router', () => {
  const Link = ({children}: {children: React.ReactNode}) => children;
  Link.AppleZoom = ({children}: {children: React.ReactNode}) => children;
  return {Link};
});
jest.mock('expo-glass-effect', () => ({GlassView: () => null}));
jest.mock('@/hooks/useGlassProps', () => ({
  USE_GLASS: false,
  useGlassColorScheme: () => 'light',
  useGlassTint: () => undefined,
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({theme: {isDarkMode: false, colors: {}}}),
}));
jest.mock('@/components/Icons', () => ({
  MakkahIcon: () => null,
  MadinahIcon: () => null,
}));
jest.mock('../SurahGradientMesh', () => ({
  MESH_PALETTES: [['#000', '#111', '#222', '#333']],
  SurahGradientMesh: () => null,
}));
jest.mock('../HeroSection', () => ({HeroSection: () => null}));
jest.mock('../SurahOfTheDay', () => ({SurahOfTheDay: () => null}));
jest.mock('@/utils/rtl', () => ({
  latinLetterSpacing: (value: number) => value,
}));
jest.mock('react-i18next', () => ({
  useTranslation: () => ({t: (key: string) => key}),
}));
jest.mock('@/i18n/format', () => ({
  getSurahDisplayName: (surah: {name: string}) => surah.name,
  getSurahMeaning: () => undefined,
  localizeDigits: (value: number) => String(value),
}));

import {Link} from 'expo-router';
import {SURAHS} from '@/data/surahData';
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {SurahHeroSection} from '../SurahsHero';

const AL_IKHLAS = SURAHS[111];

function href(props: {resumePage?: number; resumeEdition?: PageEdition}): {
  pathname: string;
  params: Record<string, string>;
} {
  let renderer!: ReactTestRenderer;
  act(() => {
    renderer = create(<SurahHeroSection surah={AL_IKHLAS} {...props} />);
  });
  return renderer.root.findByType(Link).props.href;
}

describe('SurahHeroSection', () => {
  it('opens a page of IndoPak with its edition', () => {
    expect(href({resumePage: 609, resumeEdition: 'indopak'})).toEqual({
      pathname: '/mushaf',
      params: {page: '609', edition: 'indopak'},
    });
  });

  it.each([['madani' as const], [undefined]])(
    'opens a Madani page (edition %s) with the page alone, as before',
    resumeEdition => {
      const {pathname, params} = href({resumePage: 30, resumeEdition});
      expect(pathname).toBe('/mushaf');
      // toEqual passes an `edition: undefined` too: the keys do not.
      expect(params).toEqual({page: '30'});
      expect(Object.keys(params)).toEqual(['page']);
    },
  );

  it('opens its surah when no page was read', () => {
    expect(href({resumeEdition: 'indopak'})).toEqual({
      pathname: '/mushaf',
      params: {surah: '112'},
    });
  });
});
