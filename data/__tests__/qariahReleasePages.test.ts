// @ai-generated
// Qariah (Sprint 48, S48.8, Task 18): the update pages of the next release, as
// the What's New onboarding filters them (utils/versionUtils.ts).
import i18n from 'i18next';
import ioniconsGlyphs from '@expo/vector-icons/build/vendor/react-native-vector-icons/glyphmaps/Ionicons.json';
import {getOnboardingPages} from '../onboardingPages';
import {
  getQariahReleasePages,
  QARIAH_RELEASE_PAGES_VERSION,
} from '../qariahReleasePages';
import {filterPagesByVersion, isMinorOrMajorUpdate} from '@/utils/versionUtils';
import en from '@/i18n/locales/en/qariah.json';
import ar from '@/i18n/locales/ar/qariah.json';

const RELEASE_IDS = [
  'qariah-3-3-arabic',
  'qariah-3-3-widgets',
  'qariah-3-3-recitations',
];

const ids = (pages: {id: string}[]) => pages.map(page => page.id);

describe('the Qariah release pages', () => {
  it('are draft pages for 3.3.0, shown only after an upgrade', () => {
    expect(QARIAH_RELEASE_PAGES_VERSION).toBe('3.3.0');
    for (const page of getQariahReleasePages()) {
      expect({id: page.id, updateOnly: page.updateOnly}).toEqual({
        id: page.id,
        updateOnly: true,
      });
      expect(page.minVersion).toBe(QARIAH_RELEASE_PAGES_VERSION);
    }
  });

  it('are in the onboarding page list, after the tour pages', () => {
    const all = ids(getOnboardingPages());
    expect(all.slice(-RELEASE_IDS.length)).toEqual(RELEASE_IDS);
    expect(new Set(all).size).toBe(all.length);
  });

  it('show after an upgrade from production 3.2.1', () => {
    expect(ids(filterPagesByVersion(getOnboardingPages(), '3.2.1'))).toEqual(
      RELEASE_IDS,
    );
    // The onboarding shows pages only for a minor or major upgrade.
    expect(isMinorOrMajorUpdate('3.2.1', QARIAH_RELEASE_PAGES_VERSION)).toBe(
      true,
    );
    // An internal beta (3.2.2 over 3.2.1) is a patch: no pages.
    expect(isMinorOrMajorUpdate('3.2.1', '3.2.2')).toBe(false);
  });

  it('show after an upgrade from an older 3.x version', () => {
    expect(ids(filterPagesByVersion(getOnboardingPages(), '3.1.8'))).toEqual(
      RELEASE_IDS,
    );
  });

  it('do not show again after the user saw 3.3.0', () => {
    expect(filterPagesByVersion(getOnboardingPages(), '3.3.0')).toEqual([]);
  });

  it('are left out of the first-launch tour of a fresh install', () => {
    const tour = ids(filterPagesByVersion(getOnboardingPages(), null));
    expect(tour.length).toBeGreaterThan(0);
    for (const id of RELEASE_IDS) expect(tour).not.toContain(id);
  });

  it('use Ionicons names and no custom icon', () => {
    for (const page of getQariahReleasePages()) {
      expect({id: page.id, isCustomIcon: page.isCustomIcon}).toEqual({
        id: page.id,
        isCustomIcon: undefined,
      });
      expect({icon: page.icon, known: page.icon in ioniconsGlyphs}).toEqual({
        icon: page.icon,
        known: true,
      });
    }
  });

  it('name Settings › Notifications only outside the notifications holdout', () => {
    const recitations = (holdout: boolean) =>
      getQariahReleasePages(holdout).find(
        page => page.id === 'qariah-3-3-recitations',
      )?.description ?? '';
    expect(recitations(false)).toBe(en.onboarding.release_3_3.recitationsBody);
    expect(recitations(false)).toContain('Settings › Notifications');
    expect(recitations(true)).toBe(
      en.onboarding.release_3_3.recitationsBodyHoldout,
    );
    expect(recitations(true)).not.toMatch(/notification/i);
  });

  it('have English and Arabic text', () => {
    const keys = Object.keys(en.onboarding.release_3_3);
    expect(keys.sort()).toEqual(Object.keys(ar.onboarding.release_3_3).sort());
    for (const key of keys) {
      const english = (en.onboarding.release_3_3 as Record<string, string>)[
        key
      ];
      const arabic = (ar.onboarding.release_3_3 as Record<string, string>)[key];
      expect({key, english: english.length > 0}).toEqual({key, english: true});
      expect({key, arabic: /[\u0600-\u06FF]/.test(arabic)}).toEqual({
        key,
        arabic: true,
      });
    }
  });

  it('read their text in the app language', async () => {
    await i18n.changeLanguage('ar');
    try {
      const [arabic] = getQariahReleasePages(false);
      expect(arabic.title).toBe(ar.onboarding.release_3_3.arabicTitle);
      expect(arabic.description).toBe(ar.onboarding.release_3_3.arabicBody);
    } finally {
      await i18n.changeLanguage('en');
    }
  });
});
