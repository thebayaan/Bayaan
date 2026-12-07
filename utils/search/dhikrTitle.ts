// @ai-generated
import {adhkarCopyText, adhkarTranslationCopyText} from '@/utils/adhkarText';

/** A dhikr's one-line title in the app's language. */
export function dhikrTitle(
  d: {arabic: string; translation: string | null},
  language: string,
): string {
  const text =
    language.startsWith('ar') || !d.translation
      ? adhkarCopyText(d.arabic)
      : adhkarTranslationCopyText(d.translation);
  return text.replace(/\s+/g, ' ').trim();
}
