// @ai-generated
// The word-by-word meanings language picker model: which editions to list,
// in what order and with what labels. Pure, so the settings row only lays
// the result out.
import type {OfferedContent} from '@/services/content/contentSync';
import {contentLanguageName} from '@/services/content/contentLanguage';
import {DEFAULT_WBW_TRANSLATION_ID} from '@/services/wbw/wbwEditions';
import type {AppLanguage} from '@/i18n/languages';
import {
  compareLanguageGroups,
  getEnglishLanguageDisplayName,
} from '@/i18n/languageNames';

// The bundled edition's language (wbw-en.db is QF 59, English).
const BUNDLED_LANGUAGE = 'English';

export interface WbwLanguageRow {
  id: string;
  // The edition's language, named in the UI language.
  title: string;
  // The edition name when two editions share a language, then the download
  // size for one not on the device; null when there is nothing to add.
  subtitle: string | null;
  // Bundled or installed: choosing it shows at once, offline too.
  isAvailable: boolean;
}

export interface WbwLanguagePicker {
  // The edition the reader shows: the selection when it is on the device,
  // else the bundled English (a selection from another device waits for its
  // download).
  activeId: string;
  activeTitle: string;
  // The bundled English first when the UI is English, then by language.
  rows: WbwLanguageRow[];
}

interface Candidate {
  id: string;
  name: string;
  language: string;
  bytes: number | null;
  isAvailable: boolean;
}

export function buildWbwLanguagePicker(input: {
  offered: readonly OfferedContent[] | null;
  installedIds: ReadonlySet<string>;
  selectedId: string;
  uiLanguage: AppLanguage;
  formatSize: (bytes: number) => string;
}): WbwLanguagePicker {
  const {offered, installedIds, selectedId, uiLanguage, formatSize} = input;
  const candidates: Candidate[] = [
    {
      id: DEFAULT_WBW_TRANSLATION_ID,
      name: BUNDLED_LANGUAGE,
      language: BUNDLED_LANGUAGE,
      bytes: null,
      isAvailable: true,
    },
  ];
  for (const entry of offered ?? []) {
    if (entry.id === DEFAULT_WBW_TRANSLATION_ID) continue;
    const language = contentLanguageName(entry.meta?.language);
    if (!language) continue;
    candidates.push({
      id: entry.id,
      name: entry.meta?.name ?? language,
      language,
      bytes: entry.bytes ?? null,
      isAvailable: installedIds.has(entry.id),
    });
  }
  const perLanguage = new Map<string, number>();
  for (const item of candidates)
    perLanguage.set(item.language, (perLanguage.get(item.language) ?? 0) + 1);

  const rows = candidates
    .sort(
      (a, b) =>
        compareLanguageGroups(a.language, b.language, uiLanguage) ||
        a.name.localeCompare(b.name),
    )
    .map(item => {
      const shared = (perLanguage.get(item.language) ?? 0) > 1;
      const size =
        item.isAvailable || item.bytes === null ? null : formatSize(item.bytes);
      const subtitle = [shared ? item.name : null, size]
        .filter(Boolean)
        .join(' · ');
      return {
        id: item.id,
        title: getEnglishLanguageDisplayName(item.language, uiLanguage),
        subtitle: subtitle || null,
        isAvailable: item.isAvailable,
      };
    });
  const selected = rows.find(row => row.id === selectedId && row.isAvailable);
  const active =
    selected ?? rows.find(row => row.id === DEFAULT_WBW_TRANSLATION_ID);
  return {
    activeId: active?.id ?? DEFAULT_WBW_TRANSLATION_ID,
    activeTitle:
      active?.title ??
      getEnglishLanguageDisplayName(BUNDLED_LANGUAGE, uiLanguage),
    rows,
  };
}
