import {getLocales} from 'expo-localization';
import {currentLanguage, getLanguagePreference} from '@/i18n/language';
import {chapterKeys} from './chapterInfo';

// The UI currently ships only en and ar. In System mode the preferred
// device language can have introductions before it has a translated UI.
// Resolve once per session, like currentLanguage, for both install and read.
function resolveChapterLanguage(): string {
  try {
    if (getLanguagePreference() === 'system') {
      const preferred = getLocales()[0]?.languageCode;
      if (preferred && chapterKeys(preferred).length > 1) return preferred;
    }
  } catch {
    // Native locale data unavailable: use the resolved UI language.
  }
  return currentLanguage;
}

export const chapterLanguage = resolveChapterLanguage();
