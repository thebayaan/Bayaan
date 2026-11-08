// @ai-generated
// Sprint 52 Task 6: on a tablet the Continue Reading cards take their width
// from the measured pane, not from the window; on a tablet with history and a
// resumable track the carousel and Continue Listening share one row. A phone
// keeps the window width and the early return.
import React from 'react';
import {StyleSheet, View} from 'react-native';
import {act, fireEvent, render} from '@testing-library/react-native';

let mockIsTablet = true;
let mockResumable = true;

jest.mock('@/hooks/useResponsive', () => ({
  useResponsive: () => ({isTablet: mockIsTablet}),
}));
jest.mock('expo-router', () => ({useFocusEffect: () => undefined}));
jest.mock('react-i18next', () => ({
  useTranslation: () => ({t: (k: string) => k}),
}));
jest.mock('@/services/mushaf/MushafSessionStore', () => ({
  mushafSessionStore: {
    getLastReadPage: () => 50,
    getRecentPages: () => [
      {page: 50, openedAt: Date.now() - 60_000},
      {page: 2, openedAt: Date.now() - 120_000},
    ],
  },
}));
jest.mock('../HeroSection', () => ({
  HeroSection: ({mainHero}: {mainHero: React.ReactNode}) => mainHero,
}));
jest.mock('../SurahsHero', () => {
  const {View: MockView} = require('react-native');
  return {
    SurahHeroSection: ({style}: {style: object}) => (
      <MockView testID="carousel-card" style={style} />
    ),
  };
});
jest.mock('../ContinueListeningHero', () => {
  const {View: MockView} = require('react-native');
  return {
    ContinueListeningHero: () => <MockView testID="continue-listening" />,
    findResumableIndex: () => (mockResumable ? 0 : -1),
  };
});
jest.mock('@/services/player/store/recentlyPlayedStore', () => ({
  useRecentlyPlayedStore: (select: (s: unknown) => unknown) =>
    select({recentTracks: []}),
}));
jest.mock('../continueReadingHistorySize', () => ({
  resolveContinueReadingHistorySize: () => 5,
}));

import {RecentReadingCarousel} from '../RecentReadingCarousel';
import {ContinueReadingHero} from '../ContinueReadingHero';

const widths = (r: ReturnType<typeof render>) =>
  r
    .getAllByTestId('carousel-card')
    .map(c => StyleSheet.flatten(c.props.style).width as number);

describe('Continue Reading on a tablet', () => {
  beforeEach(() => {
    mockIsTablet = true;
    mockResumable = true;
  });

  it('derives the card width from the measured width (700)', () => {
    const r = render(<RecentReadingCarousel historySize={5} />);
    const wrapper = r.UNSAFE_getAllByType(View).find(v => v.props.onLayout);
    act(() => {
      fireEvent(wrapper as never, 'layout', {
        nativeEvent: {layout: {width: 700}},
      });
    });
    expect(widths(r)).toEqual([546, 546]); // 700 x 0.78
  });

  it('shows the carousel and Continue Listening in one row', () => {
    const r = render(<ContinueReadingHero />);
    expect(r.getAllByTestId('carousel-card').length).toBe(2);
    expect(r.getByTestId('continue-listening')).toBeTruthy();
  });

  it('keeps the early return on a phone', () => {
    mockIsTablet = false;
    mockResumable = false;
    const r = render(<ContinueReadingHero />);
    expect(r.getAllByTestId('carousel-card').length).toBe(2);
    expect(r.queryByTestId('continue-listening')).toBeNull();
  });

  it('ignores a measured width on a phone', () => {
    mockIsTablet = false;
    const r = render(<RecentReadingCarousel historySize={5} />);
    const before = widths(r);
    const wrapper = r.UNSAFE_getAllByType(View).find(v => v.props.onLayout);
    act(() => {
      fireEvent(wrapper as never, 'layout', {
        nativeEvent: {layout: {width: 700}},
      });
    });
    expect(widths(r)).toEqual(before);
  });
});
