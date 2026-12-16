import {isQfTranslationId} from '@/services/translation/translationRemap';
import {
  DEFAULT_WBW_TRANSLATION_ID,
  WBW_TRANSLITERATION_KEY,
  isWbwTranslationId,
} from '@/services/wbw/wbwEditions'; // @ai
import type {ContentKind, Manifest} from '@/types/content';
import {
  installResource,
  removeResource,
  networkAllowsAutoInstall,
  retryIsDue,
  type EngineDeps,
} from './contentEngine';
import {keyFor} from './contentKeys';
import {
  chapterKeys,
  chapterOffers,
  languageOf,
  supportsChapters,
  type CachedManifest,
} from './chapterInfo';
import {storedChapterKeys} from './chapterInfoInstaller';
import {reportInstall} from './installActivity';

// The manifest lists the key as active and is not paused (the kill switch).
export function manifestOffers(manifest: Manifest, key: string): boolean {
  if (manifest.paused) return false;
  return manifest.resources.some(
    item => item.key === key && item.status === 'active',
  );
}

// settled: a copy exists or the user removed it, so nothing was done.
// pending: an attempt failed now or earlier and waits out its backoff.
export type InstallOnceOutcome = 'settled' | 'pending' | 'installed';

/**
 * Installs one key the engine chose (not the user), over any network. Its row
 * settles it for good: an installed copy, a legacy copy (the check replaces
 * it), or a user removal. A failed attempt leaves a placeholder row with a
 * backoff, which the next call waits out, so this never loops.
 */
export async function installOnce(
  deps: EngineDeps,
  key: string,
  kind: ContentKind,
): Promise<InstallOnceOutcome> {
  const row = await deps.registry.get(key);
  if (row && (row.user_removed || row.legacy || row.version > 0))
    return 'settled';
  if (row && !retryIsDue(row.next_retry_at, deps.now())) return 'pending';
  await reportInstall(key, () => installResource(deps, key, kind, 'auto'));
  const installed = await deps.registry.get(key);
  return installed && installed.version > 0 ? 'installed' : 'pending';
}

/**
 * The selected translation installs once when it is a QF id the manifest
 * offers and has no copy: a "saheeh" selection remapped to QF 20, or an
 * edition chosen on another device. Null when the rule does not apply.
 */
export async function installSelectedTranslation(
  deps: EngineDeps,
  selectedId: string,
  manifest: Manifest | null,
): Promise<InstallOnceOutcome | null> {
  if (!deps.installers.translation || !isQfTranslationId(selectedId))
    return null;
  const key = keyFor('translation', selectedId);
  if (!manifest || !manifestOffers(manifest, key)) return null;
  return installOnce(deps, key, 'translation');
}

// @ai-start
/**
 * For a reader who uses word by word: the transliteration and a chosen
 * meanings edition other than English each install once when the manifest
 * offers them; after that the check keeps them current. English (59) never
 * installs: the bundled wbw-en.db is the same text. An edition over the
 * engine's Wi-Fi threshold waits for Wi-Fi, like any engine-chosen update.
 * Until then, and offline, the reader shows the bundled words.
 */
export async function installSelectedWordByWord(
  deps: EngineDeps,
  selectedId: string,
  manifest: Manifest | null,
): Promise<void> {
  if (!manifest) return;
  const wanted: Array<[string, ContentKind]> = [];
  if (
    deps.installers.wbw_translation &&
    isWbwTranslationId(selectedId) &&
    selectedId !== DEFAULT_WBW_TRANSLATION_ID
  )
    wanted.push([keyFor('wbw_translation', selectedId), 'wbw_translation']);
  if (deps.installers.wbw_transliteration)
    wanted.push([WBW_TRANSLITERATION_KEY, 'wbw_transliteration']);
  await installOffered(deps, manifest, wanted);
}

export async function installChapterInfos(
  deps: EngineDeps,
  languages: readonly string[],
  manifest: CachedManifest | null,
) {
  if (
    !manifest ||
    !deps.installers.chapter_info ||
    manifest.paused ||
    !supportsChapters(manifest)
  )
    return;
  const offers = chapterOffers(manifest);
  const wanted = chapterKeys(languages, offers);
  await installOffered(
    deps,
    manifest,
    wanted.map(key => [key, 'chapter_info']),
  );
  // A deferred download or failure placeholder is not a replacement.
  const rows = (await deps.registry.list()).filter(
    row => row.kind === 'chapter_info',
  );
  const installed = new Set(
    rows
      .filter(row => row.version > 0 && !row.user_removed)
      .map(row => row.key),
  );
  const keep = new Set(wanted);
  if (wanted.some(key => !installed.has(key))) {
    const replaced = offers
      .filter(({key}) => wanted.includes(key) && installed.has(key))
      .map(languageOf);
    const readable = [...offers, ...(manifest.chapterFallbacks ?? [])].filter(
      item => !replaced.includes(languageOf(item)),
    );
    for (const key of chapterKeys(languages, readable, 'read')) keep.add(key);
  }
  const stored = new Set([
    ...(await storedChapterKeys()),
    ...rows.map(row => row.key),
  ]);
  let failure: unknown;
  for (const key of stored) {
    if (keep.has(key)) continue;
    try {
      await removeResource(deps, key, 'reconcile');
    } catch (error) {
      failure ??= error;
    }
  }
  if (failure) throw failure;
}

async function installOffered(
  deps: EngineDeps,
  manifest: Manifest,
  wanted: Array<[string, ContentKind]>,
) {
  for (const [key, kind] of wanted) {
    if (!manifestOffers(manifest, key)) continue;
    const bytes = manifest.resources.find(item => item.key === key)?.bytes;
    if (!(await networkAllowsAutoInstall(bytes, deps.isOnWifi))) continue;
    await installOnce(deps, key, kind);
  }
}
// @ai-end
