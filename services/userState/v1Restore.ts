/**
 * Sprint 11 — Qariah v1 → v2 one-shot restore.
 *
 * After a successful QF sign-in, this module:
 *
 *   1. Fetches the QF userinfo to get the user's email.
 *   2. Computes sha256(normalize(email)) → R2 key.
 *   3. Fetches the pre-extracted v1 migration JSON from R2 public bucket.
 *   4. Validates against QariahUserStateV1Schema (defensive — extractor pre-validates).
 *   5. Returns a RestoreCandidate the UI can show in V1RestoreModal.
 *   6. When the user confirms, mergeIntoLocalStores() unions v1 favorites
 *      into local zustand stores (useFavoriteRecitersStore, useLovedStore,
 *      plus a new lightweight @qariah:v1FavoriteSurahs AsyncStorage key for
 *      plain-surah favorites that have no v2 UI surface yet).
 *
 * Flag `@qariah:v1RestoreDone` is set on success, on skip, on empty-state,
 * and on 404 — so the flow runs exactly once per device. Network errors and
 * schema-validation failures do NOT set the flag, enabling retry from
 * Settings → Your Data.
 *
 * Pure functions (with side effects scoped to AsyncStorage + zustand) — no
 * React. UI lives in `components/auth/V1RestoreModal.tsx`.
 *
 * Sprint 11 (S11.3).
 */

import AsyncStorage from '@react-native-async-storage/async-storage';
import {digestStringAsync, CryptoDigestAlgorithm, CryptoEncoding} from 'expo-crypto';
import {QariahUserStateV1Schema, type QariahUserStateV1} from './schema';
import {fetchQfUserInfo} from './qfUserInfo';
import {useFavoriteRecitersStore} from '@/services/player/store/favoriteRecitersStore';
import {useLovedStore} from '@/services/player/store/lovedStore';
import {RECITERS, type Reciter, type Rewayat} from '@/data/reciterData';

export const V1_RESTORE_FLAG_KEY = '@qariah:v1RestoreDone';
export const V1_FAVORITE_SURAHS_KEY = '@qariah:v1FavoriteSurahs';
const R2_PUBLIC_HOST_FALLBACK = 'pub-df67a0b98f1544aa8e8ba5530478dbd4.r2.dev';

/** sha256(normalize(email)) — normalize = trim + lowercase. */
export async function emailHashKey(email: string): Promise<string> {
  const normalized = email.trim().toLowerCase();
  return digestStringAsync(CryptoDigestAlgorithm.SHA256, normalized, {
    encoding: CryptoEncoding.HEX,
  });
}

function getR2PublicHost(): string {
  // EXPO_PUBLIC_R2_MIGRATION_PUBLIC_HOST is injected at build-time from .env.local.
  // Hardcoded fallback covers the case where the env var didn't make it through.
  return (
    process.env.EXPO_PUBLIC_R2_MIGRATION_PUBLIC_HOST ||
    R2_PUBLIC_HOST_FALLBACK
  );
}

/**
 * The shape returned by checkForV1Restore. The UI uses these counts to populate
 * the V1RestoreModal body copy + decide whether to render the empty-state
 * variant (all counts zero).
 */
export interface RestoreCandidate {
  state: QariahUserStateV1;
  counts: {
    reciters: number;
    surahs: number;
    recitations: number;
    /** Recitations whose reciterSlug is null (can't be merged into lovedStore). */
    recitationsWithoutSlug: number;
  };
  emailHashPreview: string;
}

export type RestoreCheckResult =
  | {kind: 'candidate'; candidate: RestoreCandidate}
  | {kind: 'empty'}
  | {kind: 'not-found'}
  | {kind: 'already-done'}
  | {kind: 'no-auth'}
  | {kind: 'schema-error'; detail: string}
  | {kind: 'network-error'; detail: string};

/**
 * Idempotent entry point — called from UserStateContext on first authenticated
 * mount. Returns a result the UI can render. Side effect: sets the flag for
 * terminal-success kinds (empty / not-found / already-done). Does NOT set the
 * flag for candidate (the user hasn't decided yet) or error kinds (allow retry).
 */
export async function checkForV1Restore(): Promise<RestoreCheckResult> {
  const flag = await AsyncStorage.getItem(V1_RESTORE_FLAG_KEY).catch(() => null);
  if (flag) return {kind: 'already-done'};

  let userInfo;
  try {
    userInfo = await fetchQfUserInfo();
  } catch (e) {
    const detail = e instanceof Error ? e.message : 'unknown';
    return {kind: 'network-error', detail: `userinfo: ${detail}`};
  }
  if (!userInfo) return {kind: 'no-auth'};

  const hash = await emailHashKey(userInfo.email);
  const url = `https://${getR2PublicHost()}/migrations/v1/${hash}.json`;

  let res: Response;
  try {
    res = await fetch(url, {method: 'GET'});
  } catch (e) {
    const detail = e instanceof Error ? e.message : 'network';
    return {kind: 'network-error', detail: `r2 fetch: ${detail}`};
  }

  if (res.status === 404) {
    await AsyncStorage.setItem(V1_RESTORE_FLAG_KEY, '1').catch(() => {});
    return {kind: 'not-found'};
  }
  if (!res.ok) {
    return {kind: 'network-error', detail: `r2 ${res.status}`};
  }

  let json: unknown;
  try {
    json = await res.json();
  } catch (e) {
    return {kind: 'schema-error', detail: 'invalid JSON in R2 response'};
  }

  const parsed = QariahUserStateV1Schema.safeParse(json);
  if (!parsed.success) {
    const detail = parsed.error.issues
      .slice(0, 3)
      .map((i) => `${i.path.join('.') || '<root>'}: ${i.message}`)
      .join('; ');
    return {kind: 'schema-error', detail};
  }

  const data = parsed.data;
  const recitationsWithoutSlug = data.favorites.recitations.filter(
    (r) => !r.reciterSlug,
  ).length;
  const total =
    data.favorites.reciters.length +
    data.favorites.surahs.length +
    data.favorites.recitations.length;

  if (total === 0) {
    await AsyncStorage.setItem(V1_RESTORE_FLAG_KEY, '1').catch(() => {});
    return {kind: 'empty'};
  }

  return {
    kind: 'candidate',
    candidate: {
      state: data,
      counts: {
        reciters: data.favorites.reciters.length,
        surahs: data.favorites.surahs.length,
        recitations: data.favorites.recitations.length,
        recitationsWithoutSlug,
      },
      emailHashPreview: hash.slice(0, 8),
    },
  };
}

/**
 * Merge a v1 RestoreCandidate into local zustand stores + AsyncStorage.
 *
 * Strategy: **union, never delete**. Existing local entries win on conflict
 * (preserving local `favoritedAt` timestamps); v1 entries that don't conflict
 * are added.
 *
 * Returns merged-count breakdown so the UI can show a confirmation toast.
 *
 * Sets `@qariah:v1RestoreDone = '1'` on success.
 */
export interface RestoreMergeResult {
  recitersAdded: number;
  recitationsAdded: number;
  surahsAdded: number;
  recitersSkippedNoSlug: number;
  recitationsSkippedNoSlug: number;
  /** Sprint 13 — distinct from NoSlug: the v1 row had a slug but no surah number. */
  recitationsSkippedNoSurah: number;
  recitationsSkippedNoReciter: number;
  recitationsSkippedNoRewayat: number;
}

export async function mergeV1IntoLocalStores(
  state: QariahUserStateV1,
): Promise<RestoreMergeResult> {
  const result: RestoreMergeResult = {
    recitersAdded: 0,
    recitationsAdded: 0,
    surahsAdded: 0,
    recitersSkippedNoSlug: 0,
    recitationsSkippedNoSlug: 0,
    recitationsSkippedNoSurah: 0,
    recitationsSkippedNoReciter: 0,
    recitationsSkippedNoRewayat: 0,
  };

  // 1. Reciter favorites — look up v2 Reciter by slug, then add via the
  // batch method so the QF favorites-sync queue gets ONE enqueue with the
  // final list rather than N enqueues (Sprint 13, TECH_DEBT #52).
  const favStore = useFavoriteRecitersStore.getState();
  const recitersToAdd: Reciter[] = [];
  for (const v1r of state.favorites.reciters) {
    if (!v1r.slug) {
      result.recitersSkippedNoSlug++;
      continue;
    }
    const reciter = findReciterBySlug(v1r.slug);
    if (!reciter) {
      result.recitersSkippedNoSlug++;
      continue;
    }
    if (favStore.isFavoriteReciter(reciter.id)) continue; // already a favorite
    recitersToAdd.push(reciter);
  }
  result.recitersAdded = favStore.addFavoriteRecitersBatch(recitersToAdd);

  // 2. Recitation favorites — map (slug, surahNumber, rewayah-name) into lovedStore.
  const loved = useLovedStore.getState();
  for (const rec of state.favorites.recitations) {
    if (!rec.reciterSlug) {
      result.recitationsSkippedNoSlug++;
      continue;
    }
    if (rec.surahNumber === null) {
      // Sprint 13 — was incorrectly bucketed under recitationsSkippedNoSlug
      // (review caught the mismatch — slug is present here, surah is the
      // missing field). Schema allows null; extractor filters; defensive
      // guard.
      result.recitationsSkippedNoSurah++;
      continue;
    }
    const reciter = findReciterBySlug(rec.reciterSlug);
    if (!reciter) {
      result.recitationsSkippedNoReciter++;
      continue;
    }
    const rewayat = findRewayatByName(reciter, rec.rewayah);
    if (!rewayat) {
      result.recitationsSkippedNoRewayat++;
      continue;
    }
    const surahId = String(rec.surahNumber);
    if (loved.isLovedWithRewayat(reciter.id, surahId, rewayat.id)) continue;
    loved.toggleLoved(reciter.id, surahId, rewayat.id);
    result.recitationsAdded++;
  }

  // 3. Plain surah favorites — no v2 UI; persist them to a sidecar AsyncStorage
  // key so future UI work can surface them without re-running the migration.
  if (state.favorites.surahs.length > 0) {
    try {
      const existingRaw = await AsyncStorage.getItem(V1_FAVORITE_SURAHS_KEY);
      const existing: Array<{surahNumber: number; addedAt: string}> = existingRaw
        ? JSON.parse(existingRaw)
        : [];
      const have = new Set(existing.map((e) => e.surahNumber));
      for (const s of state.favorites.surahs) {
        if (have.has(s.surahNumber)) continue;
        existing.push(s);
        result.surahsAdded++;
      }
      await AsyncStorage.setItem(
        V1_FAVORITE_SURAHS_KEY,
        JSON.stringify(existing),
      );
    } catch {
      // If AsyncStorage is full or corrupt, the data is lost — but the user's
      // reciter + recitation favorites already merged successfully. Don't fail.
    }
  }

  // Mark the migration done.
  await AsyncStorage.setItem(V1_RESTORE_FLAG_KEY, '1').catch(() => {});
  return result;
}

/** Mark the migration done WITHOUT merging (user tapped Skip). */
export async function skipV1Restore(): Promise<void> {
  await AsyncStorage.setItem(V1_RESTORE_FLAG_KEY, '1').catch(() => {});
}

/** Clear the done-flag — used by Settings → Your Data → "Retry restore". */
export async function clearV1RestoreFlag(): Promise<void> {
  await AsyncStorage.removeItem(V1_RESTORE_FLAG_KEY).catch(() => {});
}

/** Has the flag been set already on this device? */
export async function isV1RestoreDone(): Promise<boolean> {
  const flag = await AsyncStorage.getItem(V1_RESTORE_FLAG_KEY).catch(() => null);
  return flag === '1';
}

// ── Helpers ────────────────────────────────────────────────────────────────

function findReciterBySlug(slug: string): Reciter | undefined {
  return RECITERS.find((r) => r.slug === slug);
}

function findRewayatByName(
  reciter: Reciter,
  name: string,
): Rewayat | undefined {
  if (!name) return undefined;
  // Try exact match first, then case-insensitive fallback (v1 has casual casing).
  return (
    reciter.rewayat.find((r) => r.name === name) ??
    reciter.rewayat.find((r) => r.name.toLowerCase() === name.toLowerCase())
  );
}

