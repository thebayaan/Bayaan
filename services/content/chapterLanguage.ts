import {getLocales} from 'expo-localization';
import {currentLanguage, getLanguagePreference} from '@/i18n/language';

// The UI currently ships only en and ar. In System mode the preferred
// device language can have introductions before it has a translated UI.
// Resolve once per session, like currentLanguage, for both install and read.
function resolveChapterLanguages(): string[] {
  try {
    if (getLanguagePreference() === 'system') {
      const codes = getLocales().flatMap(locale => locale.languageCode ?? []);
      return [...new Set([...codes, currentLanguage])];
    }
  } catch {
    // Native locale data unavailable: use the resolved UI language.
  }
  return [currentLanguage];
}

export const chapterLanguages = resolveChapterLanguages();
