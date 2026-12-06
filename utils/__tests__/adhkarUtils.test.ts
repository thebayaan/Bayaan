// @ai-generated
jest.mock(
  'expo-sqlite',
  () => require('@/test-utils/mockExpoSqlite').expoSqliteModule,
);

import i18n from '@/i18n';
import {SHIPPED_LANGUAGES} from '@/i18n/languages';
import {loadLanguageResources} from '@/i18n/resources';
import {SUPER_CATEGORIES} from '@/services/database/AdhkarDatabaseService';
import {
  getSuperCategoryDisplayTitle,
  shortenCategoryTitle,
} from '../adhkarUtils';

describe('adhkar super-category localization', () => {
  afterEach(async () => {
    await i18n.changeLanguage('en');
  });

  it('defines all 29 super-category titles in content:adhkarSuperCategories across all 20 shipped languages', () => {
    expect(SUPER_CATEGORIES).toHaveLength(29);
    const expectedIds = SUPER_CATEGORIES.map(cat => cat.id);

    for (const lang of SHIPPED_LANGUAGES) {
      const content = loadLanguageResources(lang).content as {
        adhkarSuperCategories?: Record<string, string>;
      };
      const titles = content.adhkarSuperCategories;
      expect(titles).toBeDefined();
      expect(Object.keys(titles ?? {})).toEqual(expectedIds);
      for (const id of expectedIds) {
        expect(titles?.[id]?.trim().length).toBeGreaterThan(0);
      }
    }
  });

  it('preserves English titles and human Arabic titles verbatim from SUPER_CATEGORIES', () => {
    const enTitles = (
      loadLanguageResources('en').content as {
        adhkarSuperCategories: Record<string, string>;
      }
    ).adhkarSuperCategories;
    const arTitles = (
      loadLanguageResources('ar').content as {
        adhkarSuperCategories: Record<string, string>;
      }
    ).adhkarSuperCategories;

    for (const cat of SUPER_CATEGORIES) {
      expect(enTitles[cat.id]).toBe(cat.title);
      expect(arTitles[cat.id]).toBe(cat.arabic_title);
    }
  });

  it('resolves getSuperCategoryDisplayTitle in every shipped language', async () => {
    const morning = SUPER_CATEGORIES.find(cat => cat.id === 'morning-adhkar');
    const ruqyah = SUPER_CATEGORIES.find(cat => cat.id === 'ruqyah-illness');
    if (!morning || !ruqyah) {
      throw new Error('Expected morning-adhkar and ruqyah-illness fixtures');
    }

    for (const lang of SHIPPED_LANGUAGES) {
      const content = loadLanguageResources(lang).content as {
        adhkarSuperCategories: Record<string, string>;
      };
      // Register resource bundle on the shared Jest i18n instance before switching
      if (!i18n.hasResourceBundle(lang, 'content')) {
        i18n.addResourceBundle(lang, 'content', content);
      }
      await i18n.changeLanguage(lang);

      expect(
        getSuperCategoryDisplayTitle({
          id: morning.id,
          title: morning.title,
          arabicTitle: morning.arabic_title,
        }),
      ).toBe(content.adhkarSuperCategories[morning.id]);

      expect(
        getSuperCategoryDisplayTitle({
          id: ruqyah.id,
          title: ruqyah.title,
          arabicTitle: ruqyah.arabic_title,
        }),
      ).toBe(content.adhkarSuperCategories[ruqyah.id]);
    }
  });

  it('falls back cleanly when id is omitted or unmapped', () => {
    expect(
      getSuperCategoryDisplayTitle({
        title: 'Custom Collection',
        arabicTitle: 'مجموعة مخصصة',
      }),
    ).toBe('Custom Collection');

    expect(
      getSuperCategoryDisplayTitle({
        id: 'unknown-super-category',
        title: 'Fallback Title',
        arabicTitle: null,
      }),
    ).toBe('Fallback Title');
  });

  it('keeps shortenCategoryTitle resolving localized short titles', () => {
    expect(shortenCategoryTitle('What to say before sleeping')).toBe(
      'Before Sleep',
    );
  });
});
