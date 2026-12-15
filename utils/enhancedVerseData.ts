import {QuranData, Verse} from '@/types/quran';
import {
  getBundledTranslation,
  isBundledTranslation,
  setActiveRemoteTranslationCache,
  clearActiveRemoteTranslationCache,
} from '@/utils/translationLookup';
import type {BundledTranslationId} from '@/types/translation';
import {translationDbService} from '@/services/translation/TranslationDbService';
import {DEFAULT_TRANSLATION_ID} from '@/services/translation/translationRemap';
import {notifyEnhancedVersesRebuilt} from '@/utils/enhancedVersesVersion'; // @ai

// Import data with type safety - loaded once at module scope
const quranData = require('@/data/quran.json') as QuranData;

export interface TransliterationVerse {
  t: string;
}

export interface TransliterationData {
  [verseKey: string]: TransliterationVerse;
}

export interface EnhancedVerse extends Verse {
  translation?: string;
  transliteration?: string;
}

const transliterationDataCache =
  require('@/data/transliteration.json') as TransliterationData;

// Pre-index verses by surah at module scope (one-time O(6236) cost, then O(1) per lookup)
const versesBySurah: Record<number, Verse[]> = {};
Object.values(quranData).forEach(verse => {
  (versesBySurah[verse.surah_number] ??= []).push(verse);
});
Object.values(versesBySurah).forEach(arr =>
  arr.sort((a, b) => a.ayah_number - b.ayah_number),
);

// The bundled edition: the default, and the fallback when a download is
// missing or unreadable.
const FALLBACK_TRANSLATION_ID: BundledTranslationId = DEFAULT_TRANSLATION_ID;

// Track which translation is currently indexed, and the download revision
// it was read at (an update of the same edition rebuilds too)
let currentTranslationId: string = FALLBACK_TRANSLATION_ID;
let currentRevision: number | undefined;

// Pre-build enhanced verse arrays with translations at module scope
export const enhancedVersesBySurah: Record<number, EnhancedVerse[]> = {};

function buildEnhancedVersesFromMap(
  translationId: string,
  translationMap: Record<string, string>,
) {
  for (const [surahStr, surahVerses] of Object.entries(versesBySurah)) {
    enhancedVersesBySurah[Number(surahStr)] = surahVerses.map(verse => {
      const verseKey = `${verse.surah_number}:${verse.ayah_number}`;
      return {
        ...verse,
        translation: translationMap[verseKey] ?? '',
        transliteration: transliterationDataCache?.[verseKey]?.t || '',
      };
    });
  }
  currentTranslationId = translationId;
}

function buildBundledEnhancedVerses(translationId: BundledTranslationId) {
  for (const [surahStr, surahVerses] of Object.entries(versesBySurah)) {
    enhancedVersesBySurah[Number(surahStr)] = surahVerses.map(verse => {
      const verseKey = `${verse.surah_number}:${verse.ayah_number}`;
      return {
        ...verse,
        translation: getBundledTranslation(verseKey, translationId),
        transliteration: transliterationDataCache?.[verseKey]?.t || '',
      };
    });
  }
  currentTranslationId = translationId;
}

// Initial build with the default (Clear Quran)
buildBundledEnhancedVerses(FALLBACK_TRANSLATION_ID);

// The download time of the rows read, so a later rebuild can tell whether
// content sync replaced them; undefined when unknown.
async function loadRevision(
  translationId: string,
): Promise<number | undefined> {
  try {
    const downloaded = await translationDbService.getDownloadedTranslations();
    return downloaded.find(item => item.identifier === translationId)
      ?.downloadedAt;
  } catch {
    return undefined;
  }
}

// Footnotes are optional: a failed read keeps the verses and shows no bodies.
async function loadFootnotes(
  translationId: string,
): Promise<Record<string, string>> {
  try {
    return await translationDbService.getFootnotes(translationId);
  } catch {
    return {};
  }
}

// @ai-start
// The rebuild is asked for from more than one place (startup, a settings
// change, the player, content sync replacing an edition's rows), and a
// downloaded translation is read from SQLite before it can be applied. The
// latest request wins, so a slow read that finishes late cannot put an older
// choice back, and a second request for the same read shares it.
let latestRequest = 0;
let pendingRemote: {
  id: string;
  revision: number | undefined;
  request: number;
  promise: Promise<boolean>;
} | null = null;

/** Every rebuild ends here: the screens showing verses follow the count. */
function rebuilt(): true {
  notifyEnhancedVersesRebuilt();
  return true;
}

function rebuildFromFallback(): true {
  clearActiveRemoteTranslationCache();
  buildBundledEnhancedVerses(FALLBACK_TRANSLATION_ID);
  return rebuilt();
}

async function rebuildFromRemote(
  translationId: string,
  request: number,
): Promise<boolean> {
  // Remote translation — load all verses from SQLite into memory
  try {
    const [translationMap, footnotes, revision] = await Promise.all([
      translationDbService.getAllVerses(translationId),
      loadFootnotes(translationId),
      loadRevision(translationId),
    ]);
    if (request !== latestRequest) return false;
    if (Object.keys(translationMap).length === 0) {
      console.warn(
        `[enhancedVerseData] No verses found for ${translationId}, falling back to ${FALLBACK_TRANSLATION_ID}`,
      );
      return rebuildFromFallback();
    }
    currentRevision = revision;
    buildEnhancedVersesFromMap(translationId, translationMap);
    // Populate the sync cache so sheets can look up verses without async
    setActiveRemoteTranslationCache(translationId, translationMap, footnotes);
    return rebuilt();
  } catch (error) {
    if (request !== latestRequest) return false;
    console.warn(
      `[enhancedVerseData] Failed to load remote translation ${translationId}:`,
      error,
    );
    return rebuildFromFallback();
  }
}

/**
 * Rebuild the enhanced verse arrays with a different translation.
 * For bundled translations this is synchronous; for remote ones it loads from SQLite.
 * `revision` (the download time of the edition) rebuilds the same edition
 * after content sync replaced its rows.
 * Returns true if the data was actually rebuilt.
 *
 * Called for the selected translation by
 * services/translation/selectedTranslation (startup and every change), so
 * the data is right on every screen, also when the player is not mounted.
 */
export async function rebuildEnhancedVerses(
  translationId: string,
  revision?: number,
): Promise<boolean> {
  if (
    pendingRemote?.id === translationId &&
    pendingRemote.revision === revision &&
    pendingRemote.request === latestRequest
  ) {
    return pendingRemote.promise;
  }
  const request = ++latestRequest;
  if (
    translationId === currentTranslationId &&
    (revision === undefined || revision === currentRevision)
  )
    return false;
  currentRevision = undefined;

  if (isBundledTranslation(translationId)) {
    clearActiveRemoteTranslationCache();
    buildBundledEnhancedVerses(translationId);
    return rebuilt();
  }

  const promise = rebuildFromRemote(translationId, request);
  pendingRemote = {id: translationId, revision, request, promise};
  try {
    return await promise;
  } finally {
    if (pendingRemote?.promise === promise) pendingRemote = null;
  }
}
// @ai-end
