// @ai-generated
/**
 * App-layer wiring for RFC-024 unified search.
 *
 * Keeps `utils/search/unified/` pure (zero React, stores, or native modules)
 * while assembling the live `SearchContext` from Bayaan's catalog, downloads,
 * favorites, timestamps, playlists, passage themes, and `branding.search`.
 */
import branding from '@/config/branding';
import {SURAHS} from '@/data/surahData';
import type {Reciter} from '@/data/reciterData';
import {getReciterCollection} from '@/data/reciterCollections';
import {getSystemPlaylists} from '@/data/systemPlaylists';
import quranThemesEn from '@/data/quran-themes.json';
import quranThemesAr from '@/data/quran-themes.ar.json';
import i18n from '@/i18n';
import type {ShownVerses} from '@/components/mushaf/mushafSearchVerses';
import {HAFS_SHOWN} from '@/utils/search/references';
import {
  buildFilterRegistry,
  buildRecitationUnits,
  COLLECTION_FILTER_KEYS,
  type CollectionSearchEntry,
  type FilterRegistry,
  type QuranThemeEntry,
  type SearchContext,
} from '@/utils/search/unified';
import {quranSearchDataService} from './QuranSearchDataService';

let cachedRegistry: FilterRegistry | null = null;

/** Singleton FilterRegistry derived from `branding.search` and `branding.searchFilters`. */
export function getSearchFilterRegistry(): FilterRegistry {
  cachedRegistry ??= buildFilterRegistry({
    search: branding.search,
    searchFilters: branding.searchFilters,
  });
  return cachedRegistry;
}

/** Lazily materialized passage themes for the active language ('ar' or 'en'). */
const themesCache: {en?: QuranThemeEntry[]; ar?: QuranThemeEntry[]} = {};

export function getQuranThemes(language: string): readonly QuranThemeEntry[] {
  const isAr = language.startsWith('ar');
  if (isAr) {
    if (!themesCache.ar) {
      const arMap = (quranThemesAr as {themes: Record<string, string>}).themes;
      themesCache.ar = (
        quranThemesEn as {themes: QuranThemeEntry[]}
      ).themes.map(entry => ({
        ...entry,
        theme: arMap[entry.verseKeyFrom] ?? entry.theme,
      }));
    }
    return themesCache.ar;
  }
  if (!themesCache.en) {
    themesCache.en = (quranThemesEn as {themes: QuranThemeEntry[]}).themes;
  }
  return themesCache.en;
}

const HOME_COLLECTION_IDS = [
  'featured',
  'bayaan-originals',
  'tajweed',
  'memorization',
  'beginner-friendly',
] as const;

export interface BuildSearchContextInput {
  reciters: readonly Reciter[];
  favoriteReciterIds: ReadonlySet<string>;
  downloads: readonly {
    reciterId: string;
    surahId: string;
    rewayatId?: string;
    status: string;
  }[];
  userPlaylists: readonly {
    id: string;
    name: string;
    description?: string;
    itemCount: number;
  }[];
  shownVerses?: ShownVerses;
  language?: string;
  includeQuranSearch?: boolean;
}

/**
 * Builds a complete `SearchContext` snapshot for one unified search session.
 */
export function buildAppSearchContext(
  input: BuildSearchContextInput,
): SearchContext {
  const registry = getSearchFilterRegistry();
  const units = buildRecitationUnits(input.reciters, registry.rewayaAliases);
  const language = input.language ?? i18n.language ?? 'en';

  const downloadedReciterIds = new Set<string>();
  const downloadedUnitSurahs = new Set<string>();
  for (const d of input.downloads) {
    if (d.status !== 'completed') continue;
    downloadedReciterIds.add(d.reciterId);
    if (d.rewayatId && d.surahId) {
      downloadedUnitSurahs.add(`${d.rewayatId}:${Number(d.surahId)}`);
    }
  }

  const followAlongUnitSurahs = new Set<string>();
  for (const unit of units) {
    const localList = branding.timestampLocalSurahList?.(unit.id);
    const covered =
      localList ?? unit.rewayat.timestamps_surah_list ?? undefined;
    if (covered && covered.length > 0) {
      for (const sid of covered) {
        followAlongUnitSurahs.add(`${unit.id}:${sid}`);
      }
    }
  }

  const reciterCollections: Record<string, ReadonlySet<string>> = {};
  for (const id of HOME_COLLECTION_IDS) {
    const members = getReciterCollection(id);
    if (members.length > 0) {
      reciterCollections[id] = new Set(members.map(r => r.id));
    }
  }

  const systemPlaylists = getSystemPlaylists();
  const collections: CollectionSearchEntry[] = [
    ...systemPlaylists.map<CollectionSearchEntry>(p => ({
      id: p.id,
      type: 'system-playlist',
      title: p.title,
      subtitle: p.subtitle,
      description: p.description,
      itemCount: p.items.length,
    })),
    ...HOME_COLLECTION_IDS.filter(
      id => reciterCollections[id]?.size,
    ).map<CollectionSearchEntry>(id => ({
      id: `reciter-collection:${id}`,
      type: 'reciter-collection',
      title: i18n.t((COLLECTION_FILTER_KEYS[id] ?? id) as never, {
        defaultValue: id,
      }),
      itemCount: reciterCollections[id]?.size,
      collectionFilterId: id,
    })),
    ...input.userPlaylists.map<CollectionSearchEntry>(p => ({
      id: p.id,
      type: 'user-playlist',
      title: p.name,
      description: p.description,
      itemCount: p.itemCount,
    })),
  ];

  return {
    surahs: SURAHS,
    reciters: input.reciters,
    units,
    favoriteReciterIds: input.favoriteReciterIds,
    downloadedReciterIds,
    downloadedUnitSurahs,
    followAlongUnitSurahs,
    reciterCollections,
    collections,
    themes: getQuranThemes(language),
    shownVerses: input.shownVerses ?? HAFS_SHOWN,
    searchQuran:
      input.includeQuranSearch !== false
        ? query => quranSearchDataService.search(query)
        : undefined,
    registry,
    rewayaAliases: registry.rewayaAliases,
    rewayaLabelKeys: registry.rewayaLabelKeys,
  };
}
