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
  // An English lead-in ("It is also from the Sunnah to recite … after each
  // prayer:") names when to say it, not the dhikr; the title starts after.
  const flat = text.replace(/\s+/g, ' ').trim();
  const lead = /^[^:]{12,}?:\s/.exec(flat);
  const rest = lead ? flat.slice(lead[0].length).trim() : '';
  return rest.length > 0 && !/[\u0600-\u06FF]/.test(flat) ? rest : flat;
}
