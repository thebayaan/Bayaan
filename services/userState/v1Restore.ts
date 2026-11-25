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
 * Flag `@qariah:v1RestoreDone:<account hash>` is set on success, on skip, on
 * empty-state, and on 404 — so the flow runs once per QF account on this
 * device (TECH_DEBT #244 M4; the flag was device-wide before, so a second
 * account never got its own check). Sign-out keeps the flag. Network errors
 * and schema-validation failures do NOT set the flag, enabling retry from
 * Settings → Your Data. // @ai
 *
 * Pure functions (with side effects scoped to AsyncStorage + zustand) — no
 * React. UI lives in `components/auth/V1RestoreModal.tsx`.
 *
 * Sprint 11 (S11.3).
 */

import AsyncStorage from '@react-native-async-storage/async-storage';
import {
  digestStringAsync,
  CryptoDigestAlgorithm,
  CryptoEncoding,
} from 'expo-crypto';
import {QariahUserStateV1Schema, type QariahUserStateV1} from './schema';
import {fetchQfUserInfo} from './qfUserInfo';
// @ai-start
import {
  V1_RESTORE_DONE_BASE_KEY,
  accountFlagKey,
  currentAccountFlagKey,
} from './accountKeys';
import {ensureAccountVerified} from './accountCleanup';
import {enqueueFavoritesSync} from './syncBus';
// @ai-end
import {useFavoriteRecitersStore} from '@/services/player/store/favoriteRecitersStore';
import {useLovedStore} from '@/services/player/store/lovedStore';
import {RECITERS, type Reciter, type Rewayat} from '@/data/reciterData';
// @ai-start
import {
  persistWriteMark,
  persistWriteSince,
  type PersistWriteOutcome,
} from '@/services/storage/hydrationGuardedStorage';

/**
 * TECH_DEBT #216 — the longest time the merge waits for a store write to
 * reach disk. A healthy write takes milliseconds. The limit stops a write
 * that never settles from holding the restore modal on "Restoring…". A write
 * that is not confirmed in this time counts as lost.
 */
export const PERSIST_CONFIRM_TIMEOUT_MS = 10_000;

/** A persisted zustand store: the part of its `persist` API this file uses. */
interface PersistedStore {
  persist: {getOptions: () => {name?: string}};
}

/**
 * Start a write confirmation for a persisted store. Call it BEFORE the
 * `set()` calls. The returned function waits for the last write after the
 * mark and resolves `true` only when that write reached disk.
 *
 * No write after the mark resolves `false`: the caller changed the store, so
 * a missing write means the change did not go through the guarded storage.
 */
function beginWriteConfirmation(store: PersistedStore): () => Promise<boolean> {
  const name = store.persist.getOptions().name;
  if (!name) return () => Promise.resolve(false);
  const mark = persistWriteMark(name);
  return async () => {
    const outcome = persistWriteSince(name, mark);
    if (!outcome) return false;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const timeout = new Promise<PersistWriteOutcome | 'timeout'>(resolve => {
      timer = setTimeout(() => resolve('timeout'), PERSIST_CONFIRM_TIMEOUT_MS);
    });
    try {
      return (await Promise.race([outcome, timeout])) === 'written';
    } finally {
      if (timer) clearTimeout(timer);
    }
  };
}
// @ai-end

// @ai-start
/**
 * Bulk-adds favourite reciters with ONE favourites push at the end (Sprint 13,
 * TECH_DEBT #52). With `addFavoriteReciter` in a loop, each added reciter
 * would push its own list. The sync queue keeps only the latest list, but the
 * burst was wasteful and noisy in Sentry breadcrumbs. Divergence batch C3
 * (PLY-S8) moved it here from the inherited favourites store.
 *
 * Returns the count of reciters newly added (it skips reciters that are
 * already favourites, and repeats in `reciters`).
 */
function addFavoriteRecitersBatch(reciters: Reciter[]): number {
  let nextIds: string[] | null = null;
  let added = 0;
  useFavoriteRecitersStore.setState(state => {
    const existing = new Set(state.favoriteReciterIds);
    const now = Date.now();
    const additions: typeof state.favoriteReciters = {};
    const addedIds: string[] = [];
    for (const r of reciters) {
      if (existing.has(r.id)) continue;
      existing.add(r.id);
      additions[r.id] = {...r, favoritedAt: now};
      addedIds.push(r.id);
    }
    if (addedIds.length === 0) return state;
    added = addedIds.length;
    nextIds = [...state.favoriteReciterIds, ...addedIds];
    return {
      favoriteReciterIds: nextIds,
      favoriteReciters: {...state.favoriteReciters, ...additions},
    };
  });
  if (nextIds) enqueueFavoritesSync(nextIds);
  return added;
}
// @ai-end

/** Base key; the flag itself is per account (`accountKeys.ts`). // @ai */
export const V1_RESTORE_FLAG_KEY = V1_RESTORE_DONE_BASE_KEY;
export const V1_FAVORITE_SURAHS_KEY = '@qariah:v1FavoriteSurahs';
const R2_PUBLIC_HOST_FALLBACK = '';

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
    process.env.EXPO_PUBLIC_R2_MIGRATION_PUBLIC_HOST || R2_PUBLIC_HOST_FALLBACK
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

/**
 * Closed-set, analytics-safe failure code for the two error arms.
 *
 * Assigned at each construction site (where the branch is known exactly) rather
 * than sniffed out of `detail` downstream — string-sniffing an error message is
 * fragile and would silently mis-bucket the moment a message changes.
 *
 * This exists because `detail` is NOT safe to emit to analytics: the
 * `r2 fetch` arm interpolates a fetch error message that can embed the request
 * URL, whose path segment is sha256(email) — the direct lookup key into the
 * public migration bucket — and Zod issue text can echo received values.
 * `detail` stays for Sentry + dev logs; `reason` is what telemetry carries.
 */
export type V1RestoreFailureReason =
  | 'userinfo-failed'
  /** M4 — the account-switch cleanup failed; the check stays open. // @ai */
  | 'account-check-failed'
  | 'r2-fetch-failed'
  | 'r2-http-error'
  | 'invalid-json'
  | 'schema-invalid';

/**
 * First 8 hex chars of the sha256(email) lookup key, carried on every arm
 * reached AFTER the hash is computed.
 *
 * Purpose: answer "which blob did we actually look at?" without a manual
 * bucket fetch. A support report of "I had favorites but it found nothing"
 * lands on the `not-found` arm, where the only useful question is whether we
 * looked under the right key — so the preview matters most on the arms that
 * carry no counts at all.
 *
 * Safe to emit: 8 hex chars is 32 of the key's 256 bits, leaving 2^224
 * candidates, so it cannot be turned back into a bucket path. It is a
 * correlation ID — enough to compare against a hash you compute yourself from
 * a known address, not enough to enumerate anyone else's. Never emit the full
 * hash: that IS the path into a public bucket.
 */
export type EmailHashPreview = string;

export type RestoreCheckResult =
  | {
      kind: 'candidate';
      candidate: RestoreCandidate;
      emailHashPreview: EmailHashPreview;
    }
  | {kind: 'empty'; emailHashPreview: EmailHashPreview}
  | {kind: 'not-found'; emailHashPreview: EmailHashPreview}
  // Both arms below return before the hash exists on the `userinfo-failed`
  // path, hence optional rather than required.
  | {kind: 'already-done'}
  | {kind: 'no-auth'}
  | {
      kind: 'schema-error';
      detail: string;
      reason: V1RestoreFailureReason;
      emailHashPreview?: EmailHashPreview;
    }
  | {
      kind: 'network-error';
      detail: string;
      reason: V1RestoreFailureReason;
      /** Present only for `r2-http-error`. Safe to emit (a bare status code). */
      httpStatus?: number;
      emailHashPreview?: EmailHashPreview;
    };

/**
 * Idempotent entry point — called from UserStateContext on first authenticated
 * mount. Returns a result the UI can render. Side effect: sets the flag for
 * terminal-success kinds (empty / not-found / already-done). Does NOT set the
 * flag for candidate (the user hasn't decided yet) or error kinds (allow retry).
 */
export async function checkForV1Restore(): Promise<RestoreCheckResult> {
  // @ai-start
  // M4 (TECH_DEBT #244) — the flag is per account. The account check also
  // removes a previous account's QF-linked data before this account's
  // restore runs. With a stored account and no open check, it needs no
  // network, as the old device-wide flag did.
  const account = await ensureAccountVerified();
  if (account.kind === 'no-auth') return {kind: 'no-auth'};
  if (account.kind === 'error') {
    return {
      kind: 'network-error',
      detail: `account check: ${account.detail}`,
      reason:
        account.stage === 'userinfo'
          ? 'userinfo-failed'
          : 'account-check-failed',
    };
  }
  const flagKey = accountFlagKey(V1_RESTORE_FLAG_KEY, account.accountHash);
  const flag = await AsyncStorage.getItem(flagKey).catch(() => null);
  if (flag) return {kind: 'already-done'};
  // @ai-end

  let userInfo;
  try {
    userInfo = await fetchQfUserInfo();
  } catch (e) {
    const detail = e instanceof Error ? e.message : 'unknown';
    return {
      kind: 'network-error',
      detail: `userinfo: ${detail}`,
      reason: 'userinfo-failed',
    };
  }
  if (!userInfo) return {kind: 'no-auth'};

  const hash = await emailHashKey(userInfo.email);
  const url = `https://${getR2PublicHost()}/migrations/v1/${hash}.json`;
  // Derived once here so every arm below reports the SAME key it looked under.
  // Recomputing per-arm would risk the two drifting apart, which would defeat
  // the whole point of the field.
  const emailHashPreview = hash.slice(0, 8);

  let res: Response;
  try {
    res = await fetch(url, {method: 'GET'});
  } catch (e) {
    const detail = e instanceof Error ? e.message : 'network';
    return {
      kind: 'network-error',
      detail: `r2 fetch: ${detail}`,
      reason: 'r2-fetch-failed',
      emailHashPreview,
    };
  }

  if (res.status === 404) {
    await AsyncStorage.setItem(flagKey, '1').catch(() => undefined); // @ai
    return {kind: 'not-found', emailHashPreview};
  }
  if (!res.ok) {
    return {
      kind: 'network-error',
      detail: `r2 ${res.status}`,
      reason: 'r2-http-error',
      httpStatus: res.status,
      emailHashPreview,
    };
  }

  let json: unknown;
  try {
    json = await res.json();
  } catch (e) {
    return {
      kind: 'schema-error',
      detail: 'invalid JSON in R2 response',
      reason: 'invalid-json',
      emailHashPreview,
    };
  }

  const parsed = QariahUserStateV1Schema.safeParse(json);
  if (!parsed.success) {
    const detail = parsed.error.issues
      .slice(0, 3)
      .map(i => `${i.path.join('.') || '<root>'}: ${i.message}`)
      .join('; ');
    return {
      kind: 'schema-error',
      detail,
      reason: 'schema-invalid',
      emailHashPreview,
    };
  }

  const data = parsed.data;
  const recitationsWithoutSlug = data.favorites.recitations.filter(
    r => !r.reciterSlug,
  ).length;
  const total =
    data.favorites.reciters.length +
    data.favorites.surahs.length +
    data.favorites.recitations.length;

  if (total === 0) {
    await AsyncStorage.setItem(flagKey, '1').catch(() => undefined); // @ai
    return {kind: 'empty', emailHashPreview};
  }

  return {
    kind: 'candidate',
    emailHashPreview,
    candidate: {
      state: data,
      counts: {
        reciters: data.favorites.reciters.length,
        surahs: data.favorites.surahs.length,
        recitations: data.favorites.recitations.length,
        recitationsWithoutSlug,
      },
      emailHashPreview,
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
 * Sets the stored account's v1-restore flag to '1' on success (M4). // @ai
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
  /**
   * The v1 item resolved to a real v2 target the user ALREADY has locally.
   *
   * Neither added nor skipped — so before #388 these rows fell through the
   * ledger entirely, and a benign re-run (every offered item already in the
   * stores) produced `restored === 0` with all-zero skips. That is the exact
   * shape of the silent-catastrophic-failure alarm in V1RestoreModal, which
   * fired at `level: 'error'` on a perfectly healthy merge. Counting them is
   * what lets the alarm tell the two apart.
   */
  recitersAlreadyPresent: number;
  recitationsAlreadyPresent: number;
  surahsAlreadyPresent: number;
  /**
   * #394 — plain-surah rows an AsyncStorage failure lost.
   *
   * The sidecar surah branch is the one class whose merge is a single
   * all-or-nothing write, and `AsyncStorage.setItem` really does throw in
   * production: QARIAHV2-20 is a device-out-of-storage class live on both
   * platforms (iOS `NSCocoaErrorDomain 640`, Android `SQLITE_FULL`). The
   * branch used to raise `surahsAdded` inside the loop, BEFORE that write, so
   * a full device produced `restored > 0` for rows that never reached disk —
   * a success toast over lost data, and invisible to the `v1-restore-zero-merge`
   * alarm, which only looks at `restored === 0`.
   *
   * `surahsAdded` now counts only what a successful write made true, and the
   * rows the failure lost land here instead of vanishing. That keeps the
   * per-class ledger reconciling:
   *
   *     surahsAdded + surahsAlreadyPresent + surahsLostToWriteError
   *       === candidate surahs
   *
   * A failed READ classifies nothing, so every offered row counts as lost. A
   * failed WRITE loses only the additions — the already-present rows came FROM
   * disk and are still there.
   *
   * The reciter and recitation classes have their own fields below
   * (TECH_DEBT #216).
   */
  surahsLostToWriteError: number;
  /**
   * TECH_DEBT #216 — reciter favorites that the store write did not save.
   *
   * The reciter merge is an in-memory `set()`. zustand then writes the store
   * to disk with `void setItem()`, and on a full device (QARIAHV2-20) that
   * write fails. The merge now waits for a write confirmation from the
   * guarded storage. `recitersAdded` counts the additions only when the write
   * reached disk; otherwise the additions land here:
   *
   *     recitersAdded + recitersSkippedNoSlug + recitersAlreadyPresent
   *       + recitersLostToWriteError === candidate reciters
   *
   * The in-session state still holds the additions, but the next launch
   * reads the disk, so the user does not keep them.
   */
  recitersLostToWriteError: number;
  /** TECH_DEBT #216 — the same as `recitersLostToWriteError`, for `lovedStore`. */
  recitationsLostToWriteError: number;
}

/** The sum of the three `*LostToWriteError` fields. // @ai */
export function lostToWriteErrorTotal(result: RestoreMergeResult): number {
  return (
    result.recitersLostToWriteError +
    result.recitationsLostToWriteError +
    result.surahsLostToWriteError
  );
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
    recitersAlreadyPresent: 0,
    recitationsAlreadyPresent: 0,
    surahsAlreadyPresent: 0,
    surahsLostToWriteError: 0,
    recitersLostToWriteError: 0,
    recitationsLostToWriteError: 0,
  };

  // 1. Reciter favorites — look up v2 Reciter by slug, then add via the
  // batch method so the QF favorites-sync queue gets ONE enqueue with the
  // final list rather than N enqueues (Sprint 13, TECH_DEBT #52).
  const favStore = useFavoriteRecitersStore.getState();
  const recitersToAdd: Reciter[] = [];
  const queuedReciterIds = new Set<string>();
  for (const v1r of state.favorites.reciters) {
    const reciter = findReciter(v1r.slug, v1r.name);
    if (!reciter) {
      result.recitersSkippedNoSlug++;
      continue;
    }
    // Already a favorite, or a second v1 row that resolved to the SAME v2
    // reciter — the batch drops both cases, so they are counted here rather
    // than falling through unaccounted.
    if (
      favStore.isFavoriteReciter(reciter.id) ||
      queuedReciterIds.has(reciter.id)
    ) {
      result.recitersAlreadyPresent++;
      continue;
    }
    queuedReciterIds.add(reciter.id);
    recitersToAdd.push(reciter);
  }
  // #216 — provisional until the store write is confirmed (see below).
  const confirmReciters = beginWriteConfirmation(useFavoriteRecitersStore);
  const pendingRecitersAdded = addFavoriteRecitersBatch(recitersToAdd);

  // 2. Recitation favorites — map (slug, surahNumber, rewayah-name) into lovedStore.
  const loved = useLovedStore.getState();
  // #216 — the same provisional count as the reciters above.
  const confirmRecitations = beginWriteConfirmation(useLovedStore);
  let pendingRecitationsAdded = 0;
  for (const rec of state.favorites.recitations) {
    if (rec.surahNumber === null) {
      // Sprint 13 — was incorrectly bucketed under recitationsSkippedNoSlug
      // (review caught the mismatch — slug is present here, surah is the
      // missing field). Schema allows null; extractor filters; defensive
      // guard.
      result.recitationsSkippedNoSurah++;
      continue;
    }
    // Sprint 17 — null reciterSlug + intact reciterName is common (the v1
    // extractor sometimes failed to map legacyReciterId → slug). Pass both
    // to the resolver so the name-fallback can recover those rows.
    const reciter = findReciter(rec.reciterSlug, rec.reciterName);
    if (!reciter) {
      if (!rec.reciterSlug) result.recitationsSkippedNoSlug++;
      else result.recitationsSkippedNoReciter++;
      continue;
    }
    const rewayat = findRewayatByName(reciter, rec.rewayah);
    if (!rewayat) {
      result.recitationsSkippedNoRewayat++;
      continue;
    }
    const surahId = String(rec.surahNumber);
    if (loved.isLovedWithRewayat(reciter.id, surahId, rewayat.id)) {
      result.recitationsAlreadyPresent++; // already loved locally
      continue;
    }
    loved.toggleLoved(reciter.id, surahId, rewayat.id);
    pendingRecitationsAdded++;
  }

  // #216 — the counts are true only when the store write reached disk. Each
  // write is a whole-store snapshot, so the last write after the mark carries
  // every addition. Wait for both stores together.
  const [recitersSaved, recitationsSaved] = await Promise.all([
    pendingRecitersAdded > 0 ? confirmReciters() : Promise.resolve(true),
    pendingRecitationsAdded > 0 ? confirmRecitations() : Promise.resolve(true),
  ]);
  if (recitersSaved) result.recitersAdded = pendingRecitersAdded;
  else result.recitersLostToWriteError = pendingRecitersAdded;
  if (recitationsSaved) result.recitationsAdded = pendingRecitationsAdded;
  else result.recitationsLostToWriteError = pendingRecitationsAdded;

  // 3. Plain surah favorites — no v2 UI; persist them to a sidecar AsyncStorage
  // key so future UI work can surface them without re-running the migration.
  if (state.favorites.surahs.length > 0) {
    // #394 — provisional counts. They are NOT written into `result` until the
    // single `setItem` that makes them true has landed. Counting inside the
    // loop (as this branch used to) claims rows the `catch` below may be about
    // to lose, and because `restored` is a sum of the three `*Added` fields, a
    // lost surah write then hides behind `restored > 0`.
    let pendingAdded = 0;
    let pendingAlreadyPresent = 0;
    // The read + parse either classified the offered rows or it did not. On a
    // failure that distinction is the difference between "we lost the
    // additions" and "we could not tell what we had".
    let readSucceeded = false;
    try {
      const existingRaw = await AsyncStorage.getItem(V1_FAVORITE_SURAHS_KEY);
      const parsed: unknown = existingRaw ? JSON.parse(existingRaw) : [];
      // A sidecar value that parses but is NOT an array (`null`, `5`,
      // `{"a":1}`) is corrupt: it holds no rows to preserve. Coerce it to an
      // empty list so the offered surahs are written OVER it, rather than
      // letting `.map` throw below and reporting them as lost — the user keeps
      // their surahs either way, and nothing real is overwritten.
      const existing: Array<{surahNumber: number; addedAt: string}> =
        Array.isArray(parsed) ? parsed : [];
      const have = new Set(existing.map(e => e.surahNumber));
      // Only now is the read genuinely classified. Setting this before the
      // Set is built would let a residual throw (a row that is not an object,
      // e.g. `[null]`) take the "write threw" branch with pendingAdded still
      // 0, which reports the loss as zero and hides it from the alarm.
      readSucceeded = true;
      for (const s of state.favorites.surahs) {
        if (have.has(s.surahNumber)) {
          pendingAlreadyPresent++; // already in the sidecar key
          continue;
        }
        // Mark it seen: a SECOND v1 row for the same surah must count as
        // already-present, not push a duplicate into the sidecar. The reciter
        // branch above does the same with `queuedReciterIds`; the recitation
        // branch gets it for free because `isLovedWithRewayat` re-reads live
        // store state.
        have.add(s.surahNumber);
        existing.push(s);
        pendingAdded++;
      }
      await AsyncStorage.setItem(
        V1_FAVORITE_SURAHS_KEY,
        JSON.stringify(existing),
      );
      // The write landed. Only now are the counts true.
      result.surahsAdded = pendingAdded;
      result.surahsAlreadyPresent = pendingAlreadyPresent;
    } catch {
      // AsyncStorage is full or corrupt (QARIAHV2-20). The reciter and
      // recitation favorites already merged, so don't fail the whole restore —
      // but don't claim the surahs either. `surahsAdded` stays 0 and the loss
      // is reported, so telemetry and the alarm can both see it.
      if (readSucceeded) {
        // The write threw. The already-present rows came FROM disk and are
        // still there; only the additions are lost.
        result.surahsAlreadyPresent = pendingAlreadyPresent;
        result.surahsLostToWriteError = pendingAdded;
      } else {
        // The read threw, so nothing was classified — every offered row is
        // unaccounted for.
        result.surahsLostToWriteError = state.favorites.surahs.length;
      }
    }
  }

  // Mark the migration done (for the stored account; M4). // @ai
  await markV1RestoreDone();
  return result;
}

// @ai-start
/**
 * M4 — set the done flag of the stored account. Before the first account
 * check on this build (for example an import while signed out), this is the
 * device-wide key, which the first account to sign in takes over.
 */
async function markV1RestoreDone(): Promise<void> {
  const flagKey = await currentAccountFlagKey(V1_RESTORE_FLAG_KEY);
  await AsyncStorage.setItem(flagKey, '1').catch(() => undefined);
}
// @ai-end

/** Mark the migration done WITHOUT merging (user tapped Skip). */
export async function skipV1Restore(): Promise<void> {
  await markV1RestoreDone(); // @ai
}

/** Clear the done-flag — used by Settings → Your Data → "Retry restore". */
export async function clearV1RestoreFlag(): Promise<void> {
  const flagKey = await currentAccountFlagKey(V1_RESTORE_FLAG_KEY); // @ai
  await AsyncStorage.removeItem(flagKey).catch(() => undefined); // @ai
}

/** Has the flag been set already for the stored account? */
export async function isV1RestoreDone(): Promise<boolean> {
  const flagKey = await currentAccountFlagKey(V1_RESTORE_FLAG_KEY); // @ai
  const flag = await AsyncStorage.getItem(flagKey).catch(() => null);
  return flag === '1';
}

// ── Helpers ────────────────────────────────────────────────────────────────

/**
 * Sprint 17 user test surfaced: 63/67 catalog reciters have empty `slug`
 * fields after the Sprint-16 ops-console rewrites. v1 favorites store
 * reciters by their original kebab-case slug (`safa-ghoulem`, etc.), so
 * `RECITERS.find(r => r.slug === slug)` returns undefined for nearly
 * every match and v1-restore silently filters everything out.
 *
 * Defence: when the exact slug match fails, fall back to deriving a slug
 * from `Reciter.name` (`Safa Ghoulem` → `safa-ghoulem`) and matching on
 * that. This is robust against the catalog data drift and matches the
 * canonical slug shape the v1 extractor used. The proper long-term fix
 * is to backfill the catalog slugs (and have the ops console always
 * write them), tracked as a follow-up.
 */
function nameToSlug(name: string): string {
  return name
    .toLowerCase()
    .trim()
    .replace(/['’]/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
}

/**
 * Locate a v2 catalog reciter from a v1 (slug, name) pair. Both fields can be
 * unreliable independently — catalog slugs are empty for ~63/67 rows after the
 * Sprint-16 ops-console rewrites; v1 slugs sometimes truncate the full name
 * (`muna-abdifatar` instead of `muna-abdifatar-abdifarah`); some v1
 * recitations carry `reciterSlug: null` while keeping the reciter name intact.
 *
 * Resolution order:
 *   1. Exact slug match (cheapest, correct for the 4/67 rows with slugs).
 *   2. nameToSlug(catalog.name) === v1 slug — catches the catalog-slug-drift
 *      case for `safa-ghoulem`-style v1 slugs.
 *   3. nameToSlug(v1.name) === nameToSlug(catalog.name) — catches v1
 *      slug-truncation (`muna-abdifatar` → matches "Muna Abdifatar Abdifarah")
 *      AND the null-slug-but-name-present case.
 */
function findReciter(
  slug: string | null | undefined,
  name?: string | null,
): Reciter | undefined {
  if (slug) {
    const direct = RECITERS.find(r => r.slug === slug);
    if (direct) return direct;
    const byCatalogName = RECITERS.find(r => nameToSlug(r.name ?? '') === slug);
    if (byCatalogName) return byCatalogName;
  }
  if (name) {
    const v1NameSlug = nameToSlug(name);
    if (v1NameSlug) {
      return RECITERS.find(r => nameToSlug(r.name ?? '') === v1NameSlug);
    }
  }
  return undefined;
}

function findRewayatByName(
  reciter: Reciter,
  name: string,
): Rewayat | undefined {
  // Sprint 17 user test: v1 recitations sometimes carry `rewayah: ''` — the
  // earlier v1 schema didn't always pin a narration. Treat empty/missing as
  // "use the reciter's first rewayat" so the recitation still lands instead
  // of being silently dropped to recitationsSkippedNoRewayat.
  if (!name || !name.trim()) {
    return reciter.rewayat[0];
  }
  // Try exact match first, then case-insensitive fallback (v1 has casual casing).
  return (
    reciter.rewayat.find(r => r.name === name) ??
    reciter.rewayat.find(r => r.name.toLowerCase() === name.toLowerCase()) ??
    reciter.rewayat[0]
  );
}
