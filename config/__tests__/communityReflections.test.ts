// @ai-generated
/**
 * Bayaan wires its own RFC-018 provider and inline component, so the
 * community-reflections toggle, inline card and action-sheet row are on.
 * Both load on first read, not while config/branding.js is evaluated.
 */
const mockProvider = jest.fn();
const MockComponent = () => null;
let providerLoaded = false;
let componentLoaded = false;

jest.mock('@/services/reflections/quranReflectProvider', () => {
  providerLoaded = true;
  return {quranReflectProvider: mockProvider};
});
jest.mock('@/components/mushaf/QuranReflectAyahReflection', () => {
  componentLoaded = true;
  return {QuranReflectAyahReflection: MockComponent};
});

import branding from '@/config/branding';

it('loads the QuranReflect provider and inline component on first read', () => {
  expect(providerLoaded).toBe(false);
  expect(componentLoaded).toBe(false);
  expect(branding.communityReflectionsProvider).toBe(mockProvider);
  expect(branding.ayahCommunityReflectionsComponent).toBe(MockComponent);
});
