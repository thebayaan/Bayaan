// @ai-generated
/**
 * Bayaan wires its own RFC-018 provider and inline component, so the
 * community-reflections toggle, inline card and action-sheet row are on.
 * Both load on first read, not while config/branding.js is evaluated, and
 * that read leaves plain values behind.
 */
const mockProvider = jest.fn();
const MockComponent = () => null;
let providerLoaded = false;
let mockConfigured = true;
let componentLoaded = false;

jest.mock('@/services/reflections/quranReflectProvider', () => {
  providerLoaded = true;
  return {
    quranReflectProvider: mockProvider,
    isQuranReflectConfigured: () => mockConfigured,
  };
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

it('resolves each slot once, to a plain value', () => {
  const descriptor = (name: string) =>
    Object.getOwnPropertyDescriptor(branding, name);
  expect(descriptor('communityReflectionsProvider')).toMatchObject({
    value: mockProvider,
  });
  expect(descriptor('ayahCommunityReflectionsComponent')).toMatchObject({
    value: MockComponent,
  });
  expect(descriptor('communityReflectionsProvider')?.get).toBeUndefined();
});

it('turns the slots off when no backend is configured', () => {
  mockConfigured = false;
  jest.isolateModules(() => {
    // CommonJS: the module object is the branding itself.
    const fresh = require('@/config/branding') as typeof branding;
    expect(fresh.communityReflectionsProvider).toBeUndefined();
    expect(fresh.ayahCommunityReflectionsComponent).toBeUndefined();
  });
  mockConfigured = true;
});
