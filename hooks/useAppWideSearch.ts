// @ai-generated
import {useEffect, useMemo, useState} from 'react';
import {adhkarService} from '@/services/adhkar/AdhkarService';
import {useUploadsStore} from '@/store/uploadsStore';
import {getSurahById} from '@/services/dataService';
import {getSurahDisplayName} from '@/i18n/format';
import {rankList} from '@/utils/search/filterList';
import type {SearchField} from '@/utils/search/createSearchIndex';
import type {Dhikr, SuperCategory} from '@/types/adhkar';
import type {CustomReciter, UploadedRecitation} from '@/types/uploads';

const COLLECTION_FIELDS: readonly SearchField<SuperCategory>[] = [
  {get: c => c.title, weight: 3},
  {get: c => c.arabicTitle ?? '', weight: 3},
];

const DHIKR_FIELDS: readonly SearchField<Dhikr>[] = [
  {get: d => d.arabic, weight: 2},
  {get: d => d.transliteration ?? '', weight: 2},
  {get: d => d.translation ?? '', weight: 1},
];

const CUSTOM_RECITER_FIELDS: readonly SearchField<CustomReciter>[] = [
  {get: r => r.name, weight: 3},
];

/** An adhkar collection, or one dhikr or dua inside one. */
export type AdhkarHit =
  | {kind: 'collection'; key: string; collection: SuperCategory}
  | {kind: 'dhikr'; key: string; dhikr: Dhikr; collection: SuperCategory};

/** An uploaded recitation, or a reciter the person added for uploads. */
export type UploadHit =
  | {kind: 'recitation'; key: string; recitation: UploadedRecitation}
  | {
      kind: 'reciter';
      key: string;
      reciter: CustomReciter;
      count: number;
    };

/** Most single adhkar a query lists; collections are always all listed. */
const MAX_DHIKR_HITS = 40;

interface AdhkarIndex {
  collections: SuperCategory[];
  adhkar: Dhikr[];
  /** The collection a dhikr opens in. */
  home: Map<string, SuperCategory>;
}

let adhkarIndex: Promise<AdhkarIndex> | null = null;

/** Every adhkar collection and dhikr, read once and kept. */
function loadAdhkarIndex(): Promise<AdhkarIndex> {
  adhkarIndex ??= Promise.all([
    adhkarService.getAllSuperCategories(),
    adhkarService.getAllAdhkar(),
  ])
    .then(([collections, adhkar]) => {
      const home = new Map<string, SuperCategory>();
      for (const d of adhkar) {
        const c =
          collections.find(s => s.dhikrIds?.includes(d.id)) ??
          collections.find(s => s.categoryIds.includes(d.categoryId));
        if (c) home.set(d.id, c);
      }
      return {collections, adhkar, home};
    })
    .catch(error => {
      adhkarIndex = null;
      throw error;
    });
  return adhkarIndex;
}

function uploadTitle(u: UploadedRecitation): string {
  if (u.title) return u.title;
  const surah = u.surahNumber ? getSurahById(u.surahNumber) : undefined;
  return surah ? getSurahDisplayName(surah) : u.originalFilename;
}

/**
 * The Search tab's results beyond the Quran catalogue: adhkar and duas
 * (collections by name, single adhkar by their Arabic, transliteration or
 * translation) and the person's own uploads (by title, file name, surah or
 * the reciter they added). Nothing is read until `enabled`.
 */
export function useAppWideSearch(
  query: string,
  enabled: boolean,
): {adhkar: AdhkarHit[]; uploads: UploadHit[]} {
  const [index, setIndex] = useState<AdhkarIndex | null>(null);
  useEffect(() => {
    if (!enabled || index) return;
    let live = true;
    loadAdhkarIndex().then(
      loaded => live && setIndex(loaded),
      error => console.error('Adhkar search index failed:', error),
    );
    return () => {
      live = false;
    };
  }, [enabled, index]);

  const recitations = useUploadsStore(s => s.recitations);
  const customReciters = useUploadsStore(s => s.customReciters);
  const uploadsLoading = useUploadsStore(s => s.loading);
  useEffect(() => {
    if (!enabled || !uploadsLoading) return;
    const store = useUploadsStore.getState();
    store.loadRecitations().catch(() => undefined);
    store.loadCustomReciters().catch(() => undefined);
  }, [enabled, uploadsLoading]);

  const q = query.trim();

  const adhkar = useMemo<AdhkarHit[]>(() => {
    if (!index || !q) return [];
    const collections: AdhkarHit[] = rankList(
      index.collections,
      q,
      COLLECTION_FIELDS,
    ).map(c => ({kind: 'collection', key: `c-${c.id}`, collection: c}));
    // Adhkar from a collection the query names come first ("morning"
    // lists the morning adhkar before a salah dhikr that says morning).
    const named = new Set(
      collections.map(h => (h.kind === 'collection' ? h.collection.id : '')),
    );
    const inNamed: AdhkarHit[] = [];
    const seen = new Set<string>();
    for (const d of index.adhkar) {
      if (inNamed.length >= MAX_DHIKR_HITS) break;
      const home = index.home.get(d.id);
      if (!home || !named.has(home.id)) continue;
      seen.add(d.id);
      inNamed.push({kind: 'dhikr', key: `d-${d.id}`, dhikr: d, collection: home});
    }
    const elsewhere: AdhkarHit[] = [];
    if (inNamed.length < MAX_DHIKR_HITS) {
      for (const d of rankList(index.adhkar, q, DHIKR_FIELDS, {
        limit: MAX_DHIKR_HITS,
      })) {
        if (seen.has(d.id)) continue;
        const home = index.home.get(d.id);
        if (!home) continue;
        elsewhere.push({
          kind: 'dhikr',
          key: `d-${d.id}`,
          dhikr: d,
          collection: home,
        });
        if (inNamed.length + elsewhere.length >= MAX_DHIKR_HITS) break;
      }
    }
    return [...collections, ...inNamed, ...elsewhere];
  }, [index, q]);

  const uploads = useMemo<UploadHit[]>(() => {
    if (!q) return [];
    const reciterById = new Map(customReciters.map(r => [r.id, r.name]));
    const reciterHits: UploadHit[] = rankList(
      customReciters,
      q,
      CUSTOM_RECITER_FIELDS,
    ).map(r => ({
      kind: 'reciter',
      key: `r-${r.id}`,
      reciter: r,
      count: recitations.filter(u => u.customReciterId === r.id).length,
    }));
    const recitationFields: readonly SearchField<UploadedRecitation>[] = [
      {get: u => uploadTitle(u), weight: 3},
      {get: u => u.originalFilename, weight: 2},
      {
        get: u => {
          const surah = u.surahNumber ? getSurahById(u.surahNumber) : undefined;
          return [
            surah?.name ?? '',
            surah?.name_arabic ?? '',
            surah?.translated_name_english ?? '',
          ];
        },
        weight: 2,
      },
      {
        get: u =>
          (u.customReciterId ? reciterById.get(u.customReciterId) : '') ?? '',
        weight: 1,
      },
    ];
    const recitationHits: UploadHit[] = rankList(
      recitations,
      q,
      recitationFields,
    ).map(u => ({kind: 'recitation', key: `u-${u.id}`, recitation: u}));
    return [...reciterHits, ...recitationHits];
  }, [q, recitations, customReciters]);

  return {adhkar, uploads};
}

export {uploadTitle};
