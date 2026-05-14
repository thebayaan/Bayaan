/**
 * Sprint 4 → Sprint 13 — tombstoned.
 *
 * Originally (Sprint 4, S4.4) this module seeded the QF user-data API with
 * local favorites + reading session on first authenticated mount. The seed
 * was a one-shot bridge between pre-Sprint-4 local-only installs and the
 * (deferred-then-cancelled) api-v2-backed sync model.
 *
 * Sprint 11 (D1) changed the identity story entirely: api-v2 has no
 * passwords, sync is deferred to a future Cloudflare Worker (D2), and
 * Sprint 11's `v1Restore.ts` covers the only real migration path (R2-keyed
 * v1 → v2 one-shot restore). The original seed has had no effect since
 * the QF api-v2 sync was paused.
 *
 * Sprint 13 (TECH_DEBT #50) — body removed. The exported `MIGRATION_FLAG_KEY`
 * stays as a tombstone constant so future migration logic doesn't reuse the
 * AsyncStorage key, and `runMigrationShimIfNeeded` stays as a no-op export
 * so any out-of-tree caller fails open. UserStateContext no longer invokes it.
 *
 * Do NOT re-enable without a corresponding D2 design — the Sprint 4 shape
 * predates the canonical `QariahUserStateV1` schema and would corrupt the
 * post-Sprint-11 invariants.
 */

import AsyncStorage from '@react-native-async-storage/async-storage';

/**
 * Tombstone — reserved AsyncStorage key. Sprint 4's old shim used to
 * write '1' here after a successful seed. The key is never read or
 * written in Sprint 13+; reserved here to prevent future logic from
 * reusing it.
 */
export const MIGRATION_FLAG_KEY = '@qariah:v2migrationDone';

/**
 * No-op. Originally seeded QF api-v2 from local stores on first auth;
 * Sprint 13 removed the body — the seed served no purpose post-Sprint-11.
 */
export async function runMigrationShimIfNeeded(): Promise<void> {
  /* tombstoned — see file header */
}

/**
 * Test-only — clears the (now-unused) flag.
 * Kept for backwards-compat with any test fixture that may have referenced
 * it. New tests should not depend on this symbol.
 *
 * @internal
 */
export async function _clearMigrationFlag(): Promise<void> {
  await AsyncStorage.removeItem(MIGRATION_FLAG_KEY);
}
