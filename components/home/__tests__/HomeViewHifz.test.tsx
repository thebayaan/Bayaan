// @ai-generated
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';
import {HomeView} from '../HomeView';

// The redesigned Home has a way into the hifz coach.

jest.mock('@/components/hifz/HifzHomeRow', () => {
  const {View: MockView} = jest.requireActual('react-native');
  return {HifzHomeRow: () => <MockView testID="hifz-row" />};
});
jest.mock('../SurpriseButton', () => ({SurpriseButton: () => null}));
jest.mock('../BayaanNowHero', () => ({BayaanNowHero: () => null}));
jest.mock('../HomeDoors', () => ({HomeDoors: () => null}));
jest.mock('../ContinueListening', () => ({ContinueListening: () => null}));
jest.mock('../YourReciters', () => ({YourReciters: () => null}));
jest.mock('../AyahOfTheDay', () => ({AyahOfTheDay: () => null}));
jest.mock('../FindAVoice', () => ({FindAVoice: () => null}));
jest.mock('../HomeShelves', () => ({
  AdhkarShelf: () => null,
  PlaylistsShelf: () => null,
}));
jest.mock('../homeKit', () => ({SECTION_TOP: 30}));
jest.mock('@/hooks/useBottomInset', () => ({useBottomInset: () => 0}));
jest.mock('@/hooks/useSettings', () => ({
  useSettings: () => ({incrementRecitersViewOpenCount: jest.fn()}),
}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));

it('shows the hifz row on the new Home', () => {
  let r!: TestRenderer.ReactTestRenderer;
  act(() => {
    r = TestRenderer.create(<HomeView />);
  });
  expect(
    r.root.findAll(n => n.props.testID === 'hifz-row').length,
  ).toBeGreaterThan(0);
});
