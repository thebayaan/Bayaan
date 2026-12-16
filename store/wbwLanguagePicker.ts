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
import type {InstalledWbwEdition} from './wbwEditionStore';

// The bundled edition's language (wbw-en.db is QF 59, English).
const BUNDLED_LANGUAGE = 'English';

export interface WbwLanguageRow {
  id: string;
  // The edition's language named in the UI language, or the edition's name
  // when its language is unknown.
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
  // download). Known from the device alone, so the label and the reader
  // agree when the manifest is stale or missing.
  activeId: string;
  activeTitle: string;
  // The UI language first, then by language.
  rows: WbwLanguageRow[];
}

interface Candidate {
  id: string;
  name: string;
  // English display name; null when unknown.
  language: string | null;
  bytes: number | null;
  isAvailable: boolean;
}

function titleOf(item: Candidate, uiLanguage: AppLanguage): string {
  return item.language
    ? getEnglishLanguageDisplayName(item.language, uiLanguage)
    : item.name;
}

export function buildWbwLanguagePicker(input: {
  offered: readonly OfferedContent[] | null;
  installed: readonly InstalledWbwEdition[];
  selectedId: string;
  uiLanguage: AppLanguage;
  formatSize: (bytes: number) => string;
}): WbwLanguagePicker {
  const {offered, installed, selectedId, uiLanguage, formatSize} = input;
  const byId = new Map<string, Candidate>();
  byId.set(DEFAULT_WBW_TRANSLATION_ID, {
    id: DEFAULT_WBW_TRANSLATION_ID,
    name: BUNDLED_LANGUAGE,
    language: BUNDLED_LANGUAGE,
    bytes: null,
    isAvailable: true,
  });
  // The device's editions first: listed and named even when the manifest is
  // missing or no longer offers them.
  for (const edition of installed) {
    if (byId.has(edition.id)) continue;
    byId.set(edition.id, {
      id: edition.id,
      name: edition.name,
      language: contentLanguageName(edition.language) ?? null,
      bytes: null,
      isAvailable: true,
    });
  }
  for (const entry of offered ?? []) {
    if (byId.has(entry.id)) continue;
    byId.set(entry.id, {
      id: entry.id,
      name: entry.meta?.name ?? entry.id,
      language: contentLanguageName(entry.meta?.language) ?? null,
      bytes: entry.bytes ?? null,
      isAvailable: false,
    });
  }
  const candidates = [...byId.values()];
  const perTitle = new Map<string, number>();
  for (const item of candidates) {
    const title = titleOf(item, uiLanguage);
    perTitle.set(title, (perTitle.get(title) ?? 0) + 1);
  }
  const rows = candidates
    .sort(
      (a, b) =>
        compareLanguageGroups(a.language ?? a.name, b.language ?? b.name) ||
        a.name.localeCompare(b.name),
    )
    .map(item => {
      const title = titleOf(item, uiLanguage);
      const shared = (perTitle.get(title) ?? 0) > 1 && item.name !== title;
      const size =
        item.isAvailable || item.bytes === null ? null : formatSize(item.bytes);
      const subtitle = [shared ? item.name : null, size]
        .filter(Boolean)
        .join(' · ');
      return {
        id: item.id,
        title,
        subtitle: subtitle || null,
        isAvailable: item.isAvailable,
      };
    });
  const selected = rows.find(row => row.id === selectedId && row.isAvailable);
  const active =
    selected ?? rows.find(r => r.id === DEFAULT_WBW_TRANSLATION_ID);
  return {
    activeId: active?.id ?? DEFAULT_WBW_TRANSLATION_ID,
    activeTitle:
      active?.title ??
      getEnglishLanguageDisplayName(BUNDLED_LANGUAGE, uiLanguage),
    rows,
  };
}
