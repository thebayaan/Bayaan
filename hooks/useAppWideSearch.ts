// @ai-generated
import {useEffect, useMemo, useState} from 'react';
import {adhkarService} from '@/services/adhkar/AdhkarService';
import {useUploadsStore} from '@/store/uploadsStore';
import {getSurahById} from '@/services/dataService';
import {getSurahDisplayName} from '@/i18n/format';
import {matchesQuery} from '@/utils/collectionSearch';
import type {Dhikr, SuperCategory} from '@/types/adhkar';
import type {CustomReciter, UploadedRecitation} from '@/types/uploads';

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
    const collections: AdhkarHit[] = index.collections
      .filter(c => matchesQuery(q, [c.title, c.arabicTitle]))
      .map(c => ({kind: 'collection', key: `c-${c.id}`, collection: c}));
    // Adhkar from a collection the query names come first ("morning"
    // lists the morning adhkar before a salah dhikr that says morning).
    const named = new Set(
      collections.map(h => (h.kind === 'collection' ? h.collection.id : '')),
    );
    const inNamed: AdhkarHit[] = [];
    const elsewhere: AdhkarHit[] = [];
    for (const d of index.adhkar) {
      if (inNamed.length >= MAX_DHIKR_HITS) break;
      const home = index.home.get(d.id);
      if (!home) continue;
      const inCollection = named.has(home.id);
      if (
        inCollection ||
        matchesQuery(q, [d.arabic, d.transliteration, d.translation])
      ) {
        if (!inCollection && elsewhere.length >= MAX_DHIKR_HITS) continue;
        (inCollection ? inNamed : elsewhere).push({
          kind: 'dhikr',
          key: `d-${d.id}`,
          dhikr: d,
          collection: home,
        });
      }
    }
    const single = [...inNamed, ...elsewhere].slice(0, MAX_DHIKR_HITS);
    return [...collections, ...single];
  }, [index, q]);

  const uploads = useMemo<UploadHit[]>(() => {
    if (!q) return [];
    const reciterHits: UploadHit[] = customReciters
      .filter(r => matchesQuery(q, [r.name]))
      .map(r => ({
        kind: 'reciter',
        key: `r-${r.id}`,
        reciter: r,
        count: recitations.filter(u => u.customReciterId === r.id).length,
      }));
    const recitationHits: UploadHit[] = recitations
      .filter(u => {
        const surah = u.surahNumber ? getSurahById(u.surahNumber) : undefined;
        const reciter = u.customReciterId
          ? customReciters.find(r => r.id === u.customReciterId)?.name
          : undefined;
        return matchesQuery(q, [
          uploadTitle(u),
          u.originalFilename,
          surah?.name,
          surah?.name_arabic,
          surah?.translated_name_english,
          reciter,
        ]);
      })
      .map(u => ({kind: 'recitation', key: `u-${u.id}`, recitation: u}));
    return [...reciterHits, ...recitationHits];
  }, [q, recitations, customReciters]);

  return {adhkar, uploads};
}

export {uploadTitle};
