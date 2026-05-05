# Sprint 4 — User-state sync via QF user-data API

**Opens:** 2026-05-04
**Estimated duration:** ~1 week
**Worktree:** `~/claude/qariah-v2-sprint-4`
**Branch:** `sprint-4-qariah-user-state-sync` → fast-forwards to `qariah-main` at close

> **Continuity note.** Sprint 4 picks up the original Sprint 3 scope unchanged. The detailed scope reasoning, ADR-0002 alignment, and pre-mortem in `planning/sprint-3-plan.md` remain authoritative for the user-state-sync work; this file renumbers stories S3.x → S4.x and refreshes the pre-flight + risks section to reflect post-Sprint-3 reality.

## Goal

Build the user-state sync layer: typed wrappers over QF's user-data API, a local SQLite write-through cache, an offline write queue, and the concept mapping that connects Qariah's product concepts (favorites, last-played, preferences) to QF resources. By close, a signed-in user's state persists across reinstalls via QF — the core restore-on-reinstall promise of v2.

## Pre-flight (done at kickoff, 2026-05-04)

- ✅ `qariah-main..upstream/develop` is empty — zero upstream commits ahead, no pending sync PRs.
- ✅ DIVERGENCE_LEDGER reviewed — no blocking rows for Sprint 4 scope. `services/userState/` is a brand-new directory with zero upstream surface; the auth-gated side-effects in `favoriteRecitersStore.ts` and `storage.ts` were anticipated in the Sprint 3 plan as ⚠️ Partial (upstream-seam-able as opt-in callbacks).
- ✅ Sprint 3 worktree (`~/claude/qariah-v2-sprint-3`) still on disk; will be removed at Sprint 4 close per worktree discipline.
- ✅ Sprint 4 worktree fast-forwarded to `c85ca5f` ("docs(sprint-3): record user-confirmed iOS playback for fixed Safa surahs").
- ✅ R2 audio playback **end-to-end confirmed by user** for previously-broken Safa surahs (55, 56, 57 Qaloon + 29 Susi). The S3.1 fast-verify carry-over is fully closed; this sprint can focus entirely on user-state sync.
- ✅ `services/auth/config.ts` is committed (Sprint 3 fix `950cb57`); `services/auth/` exports `getValidAccessToken()`, `getQfApiBase()`, and the AuthContext expected by S4.1.
- ✅ `node_modules` installed; `.env.local` present (5 lines); `android/local.properties` present.
- ✅ ffmpeg + magic-byte sniffing landed in `scripts/migrate-v3-to-r2.ts`; the Sprint 3 lesson "HEAD-200 is not catalog verification" is encoded as a stretch goal here.

## Stories

> S3.1 (R2 audio fast-verify) was the carry-over from Sprint 2 and was completed in Sprint 3 — uncovered the audio-format bug that pivoted that sprint. It is **not** part of Sprint 4 scope. Sprint 4 starts with what was S3.2 in the preserved plan.

### S4.1 — `services/userState/` — typed QF user-data API wrappers

Build the HTTP client and resource wrappers. Purely additive — new files in a new directory; no Bayaan source touched.

**Divergence class:** Category 2 (Qariah-only). `services/userState/` doesn't exist in Bayaan.

**Key implementation facts (from `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md` + ADR-0002):**

- API bases: `https://apis-prelive.quran.foundation` (dev) / `https://apis.quran.foundation` (prod). Read via `getQfApiBase()` from `services/auth/config.ts` (already exists).
- **Auth headers:** `x-auth-token: <access_token>` + `x-client-id: <client_id>`. **NOT** `Authorization: Bearer`.
- Tokens obtained via `getValidAccessToken()` from `services/auth`.
- Rate limits: undocumented — exponential-backoff retry handled in the write queue (S4.2).

**Subtasks:**

1. **`services/userState/qfApiClient.ts`** — typed HTTP wrapper:
   - `qfGet<T>(path, params?)` — fetches from QF API base; auto-refreshes access token; throws `QfApiError` (typed, includes `status`).
   - `qfPost<T>(path, body)`, `qfPut<T>(path, body)`, `qfDelete(path)` — same pattern.
   - Retries once on 401 (token-refresh race); aborts on 403 / other 4xx.
   - No user-facing state — pure HTTP utility.

2. **`services/userState/collections.ts`** — typed wrappers:
   - `getUserCollections()` → `QfCollection[]`
   - `getDefaultCollection()` → `QfCollection | null` (resource key `__default__`)
   - `createCollection(name)` → `QfCollection`
   - Types: `QfCollection { id, name, bookmarksCount, ... }`

3. **`services/userState/bookmarks.ts`** — typed wrappers:
   - `getBookmarks(collectionId)` → `QfBookmark[]`
   - `addBookmark(collectionId, verseKey)` → `QfBookmark`
   - `deleteBookmark(bookmarkId)` — void
   - Types: `QfBookmark { id, collectionId, verseKey, ayah, surahNumber, ... }`

4. **`services/userState/readingSessions.ts`** — typed wrappers:
   - `upsertReadingSession(session)` → `QfReadingSession` (create or update)
   - `getLatestReadingSession()` → `QfReadingSession | null`
   - Types: `QfReadingSession { id, reciterId, surahNumber, ayahNumber, timestamp, ... }`

5. **`services/userState/preferences.ts`** — typed wrappers:
   - `getPreference<T>(key)` → `T | null`
   - `setPreference<T>(key, value)` — void (JSON-serializes for non-string values)
   - Qariah preference keys: `qariah:favoriteReciterIds`, `qariah:defaultReciter`, `qariah:theme`, `qariah:defaultRewayah`.
   - Types: `QfPreference { key, value: string }`

6. **`services/userState/index.ts`** — barrel export.

**ACs:**
- `services/userState/` directory exists with the 6 files above.
- `tsc --noEmit` clean.
- `qfApiClient.ts` has a unit-testable shape (pure async functions, no React).

---

### S4.2 — Local SQLite write-through cache + offline write queue

`expo-sqlite` is already present (`~55.0.10`). Bayaan's `services/database/DatabaseService.ts` establishes the pattern: `openDatabaseAsync`, WAL mode, `withTransactionAsync`.

New database file: **`userState.db`** — kept separate from `playlists.db` to avoid schema entanglement.

**Subtasks:**

1. **`services/userState/db.ts`** — SQLite schema + migration:

   ```sql
   -- meta: schema version (added day-one to avoid retrofit pain — Sprint 3 plan risk)
   CREATE TABLE IF NOT EXISTS meta (
     key   TEXT PRIMARY KEY,
     value TEXT NOT NULL
   );

   -- sync_queue: offline writes waiting to be sent to QF
   CREATE TABLE IF NOT EXISTS sync_queue (
     id          TEXT PRIMARY KEY,
     resource    TEXT NOT NULL,   -- 'bookmark' | 'collection' | 'reading_session' | 'preference'
     operation   TEXT NOT NULL,   -- 'create' | 'update' | 'delete'
     payload     TEXT NOT NULL,   -- JSON string
     created_at  INTEGER NOT NULL,
     attempts    INTEGER NOT NULL DEFAULT 0,
     last_error  TEXT
   );

   -- cache_bookmarks: local mirror of QF bookmarks
   CREATE TABLE IF NOT EXISTS cache_bookmarks (
     id            TEXT PRIMARY KEY,
     collection_id TEXT,
     verse_key     TEXT NOT NULL,
     surah_number  INTEGER NOT NULL,
     ayah_number   INTEGER NOT NULL,
     synced_at     INTEGER NOT NULL
   );

   -- cache_reading_sessions: local mirror of QF reading sessions
   CREATE TABLE IF NOT EXISTS cache_reading_sessions (
     id           TEXT PRIMARY KEY,
     reciter_id   TEXT,
     surah_number INTEGER,
     ayah_number  INTEGER,
     updated_at   INTEGER NOT NULL
   );

   -- cache_preferences: local mirror of QF preferences
   CREATE TABLE IF NOT EXISTS cache_preferences (
     key       TEXT PRIMARY KEY,
     value     TEXT NOT NULL,
     synced_at INTEGER NOT NULL
   );
   ```

   Functions:
   - `initUserStateDb()` — opens + migrates; writes `schema_version=1` into `meta` on first run.
   - `enqueueWrite(op)` — insert into `sync_queue`.
   - `dequeueWrites(limit?)` — read pending rows.
   - `markWriteComplete(id)` / `markWriteFailed(id, error)` — update status.
   - `getCachedBookmarks()`, `upsertCachedBookmark(b)`, `deleteCachedBookmark(id)` — cache reads/writes.
   - `getCachedPreference(key)`, `upsertCachedPreference(key, value)` — preferences cache.
   - `getCachedReadingSession()`, `upsertCachedReadingSession(s)` — reading-session cache.

2. **`services/userState/syncQueue.ts`** — offline sync runner:
   - `flushSyncQueue()` — dequeues pending writes, calls QF, marks complete/failed; retries up to 3× with exponential backoff (200 ms → 800 ms → 3200 ms); last-write-wins conflict policy.
   - `scheduleSyncFlush()` — call on app foreground + auth state change; debounced 2 s.
   - Called by `UserStateContext` (S4.3) when connectivity changes or the user signs in.

**ACs:**
- `userState.db` is created and tables exist after `initUserStateDb()` is called.
- Enqueue → flush round-trip works for bookmark create/delete in isolation (manual test).
- If QF returns 429 or 5xx, the row is re-enqueued with incremented `attempts`; after 3 failures, write is marked `failed` and skipped.

---

### S4.3 — Concept mapping: wire QF sync into existing stores

Map Qariah's product concepts onto QF resources. This is the story that touches Bayaan source — minimal diffs, in existing Qariah-diverged files only.

**Upstream-first check result:** All concept-mapping hooks land in `services/player/store/favoriteRecitersStore.ts` and `services/player/utils/storage.ts` — both Bayaan-inherited files. Changes must be multi-tenant–safe:
- Add an **optional QF sync side-effect** after the existing local write. If `useAuth().status !== 'authenticated'`, the side-effect is a no-op.
- No behavior change for unauthenticated users.

**Subtasks:**

1. **`services/userState/UserStateContext.tsx`** — React context:
   - Provides `{isReady, syncNow()}`.
   - On mount: if `status === 'authenticated'` → pull from QF → merge into local cache → call `scheduleSyncFlush()`.
   - On connectivity restore (NetInfo): call `scheduleSyncFlush()`.
   - On `status` change to `authenticated`: pull + merge.

2. **Favorite reciters → QF `preferences` key `qariah:favoriteReciterIds`:**
   - In `favoriteRecitersStore.ts`: after `addFavoriteReciter` / `removeFavoriteReciter`, if authenticated call `enqueueWrite({resource: 'preference', key: 'qariah:favoriteReciterIds', value: JSON.stringify(state.favoriteReciterIds)})`.
   - On first load after sign-in: read `qariah:favoriteReciterIds` preference from cache → seed the Zustand store.

3. **Last-played → QF `reading_session`:**
   - `services/player/utils/storage.ts` keys `@bayaan/last_track` and `@bayaan/last_position` hold the current last-played track and position.
   - After a significant playback event (track change or app backgrounding), if authenticated: call `enqueueWrite({resource: 'reading_session', reciterId, surahNumber, ayahNumber, timestamp})`.
   - On first load after sign-in: pull `getLatestReadingSession()` from cache → restore into player store if local state is empty.

4. **Default reciter / theme → QF `preferences`:**
   - Wire `StorageManager.set('@bayaan/default_reciter', ...)` side-effect → `enqueueWrite({resource: 'preference', key: 'qariah:defaultReciter', value})`.
   - Wire theme change side-effect similarly (key `qariah:theme`).
   - On first load after sign-in: seed local values from QF preferences if local is empty.

5. **Wire `UserStateProvider` into `app/_layout.tsx`** alongside `AuthProvider`:
   - Add `<UserStateProvider>` as a child of `<AuthProvider>` — needs auth status.

**Multi-tenant upstream impact:**
- `favoriteRecitersStore.ts`: adds an `// @ai` import of `enqueueWrite` inside the `addFavoriteReciter` / `removeFavoriteReciter` callbacks, gated behind `isAuthenticated()`. If this pattern is ever upstream-able, the gate is the seam.
- `storage.ts`: adds a post-write hook gated behind auth check. Same upstream-seam pattern.
- No behavior change for unauthenticated users — Bayaan's behavior is preserved.

**ACs:**
- `UserStateProvider` renders without errors (even when unauthenticated).
- Favoriting a reciter enqueues a write to `sync_queue` (verified via SQLite inspector or console log).
- Playback end enqueues a `reading_session` write.
- On sign-in, QF preferences are pulled and seeded into local state.
- `tsc --noEmit` clean.

---

### S4.4 — api-v2 → QF migration shim (one-shot import for existing users)

Existing Flutter prod users have state in api-v2 (favorites, last-played, preferences synced via api-v2's QF OAuth proxy). On first sign-in with Qariah v2, run a one-shot import.

Per `planning/qariah-v2-backend-plan.md`: same QF identity — v2 first-launch sign-in seeds local DB from QF user-store. In other words: api-v2 already wrote the user's favorites and last-played TO QF user-data API. We just need to READ from QF on first sign-in — S4.3 already does this via `UserStateContext`'s on-mount pull.

**However:** any user state that api-v2 stored locally (not yet synced to QF) won't be in QF. The shim handles this edge case:

1. **`services/userState/migrationShim.ts`:**
   - Reads `@bayaan/last_track` + `@bayaan/last_position` from AsyncStorage (existing local state from any prior Qariah build on the same device).
   - Reads `useFavoriteRecitersStore` Zustand persisted state (key: `favorite-reciters-storage`).
   - If QF has NO reading session for this user **and** local has a last-played track → enqueue a `reading_session` write.
   - If QF has NO `qariah:favoriteReciterIds` preference **and** local has favorites → enqueue a `preference` write for `qariah:favoriteReciterIds`.
   - Marks migration complete in AsyncStorage key **`@qariah:v2migrationDone`** — never runs twice.
   - Called once from `UserStateContext` on first `authenticated` mount if the migration flag is absent.

**ACs:**
- `runMigrationShimIfNeeded()` is idempotent (second call is a no-op).
- On first sign-in on a device with existing local state, the local favorites + last-played are enqueued to QF.
- `@qariah:v2migrationDone` is written after migration completes.

---

### S4.5 — Sprint 0 retro carry-overs (fold in if capacity allows)

From the Sprint 0 + Sprint 2 retro action-item list — none are blocking but all save time in future sprints:

1. **`npm` script env-prefix** — add `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` to the `prebuild` script in `package.json` so CocoaPods encoding is set even when running `npm run prebuild` directly.
2. **`android/local.properties` bootstrap** — add a `postinstall` script that writes `sdk.dir=$HOME/Library/Android/sdk` to `android/local.properties` if it's absent.
3. **`scripts/wait-for-app-launch.sh`** — simple polling script that reads `adb logcat` for "App is ready" or "Expo Go is ready" to auto-detect boot-gate success without manually watching the simulator.

Attempt after S4.4 if time allows. Drop into Sprint 5 backlog if not.

**Stretch goal (Sprint 3 lesson):** augment `scripts/verify-catalog-urls.ts` to fetch the first ~64 bytes of each URL and assert magic bytes match the declared content-type (~30 LOC). Sprint 3 closed with: HEAD-200 alone doesn't catch codec mismatches.

---

### S4.6 — Boot-gate + post-sprint close

1. **iOS:** `npm run ios` in `~/claude/qariah-v2-sprint-4`; verify sign-in flow → tabs → audio plays → tap favorite → verify SQLite enqueue (Metro log).
2. **Android:** `npm run android`; same verification. **Critical-path this sprint** (Sprint 3 was content-only and deferred Android verification — Sprint 4 touches code, so Android boot-gate is back on).
3. Run `qariah-post-sprint` skill steps (retro, ledger update, branding-conformance verify, memory update, CLAUDE.md update).

**ACs:**
- Both platforms build + launch past splash.
- Onboarding → sign-in → tabs flow works.
- Favoriting a reciter triggers a `sync_queue` INSERT (verifiable in Metro logs).
- `tsc --noEmit` clean.
- Branding-conformance lint GREEN.

---

## Divergences planned (will land in DIVERGENCE_LEDGER.md at close)

| Area | Divergence | Upstream-able? |
|---|---|---|
| `services/userState/` (new directory, 7+ files) | QF user-data API wrappers + SQLite cache + sync queue | ❌ No — Qariah-only |
| `app/_layout.tsx` `<UserStateProvider>` injection | New provider added alongside `<AuthProvider>` | ⚠️ Partial — same opt-in seam pattern as AuthProvider |
| `services/player/store/favoriteRecitersStore.ts` | Auth-gated QF sync side-effect after favorite write | ⚠️ Partial — side-effect upstream-seam-able as opt-in callback |
| `services/player/utils/storage.ts` | Auth-gated QF sync side-effect after last-played write | ⚠️ Partial — same |
| `package.json` postinstall script (if S4.5 lands) | `android/local.properties` bootstrap | ✅ Yes — Bayaan would benefit too |
| `scripts/verify-catalog-urls.ts` magic-byte sniff (stretch) | First-64-byte content-type check | ❌ No — Qariah-only diagnostic; the tool itself is already a Qariah divergence |

## Upstream PRs queued

- **`package.json` postinstall bootstrap** (if S4.5 lands): extract the `android/local.properties` bootstrap as a standalone PR to `thebayaan/Bayaan`. Bayaan maintainers lose nothing and their Android contributors gain automatic `local.properties`.

## Boot-gate verification plan

- **Cadence:** end of S4.1 (typecheck only), end of S4.3 (partial smoke: `sync_queue` shows writes), S4.6 (full boot-gate both platforms + sign-in flow).
- **Acceptance:** both platforms launch past splash; sign-in flow completes; favoriting a reciter logs a `sync_queue` INSERT; theme preference round-trips through QF preferences.
- **Capture:** screenshots at `/tmp/qariah-boot-gate-screenshots/sprint-4-{platform}.png`.

## Risks / pre-mortem

- **QF prelive user-data API may have schema drift.** The archived api-v2 code was written against an older QF API version. Endpoint paths, response envelopes, and field names may differ. **Mitigation:** treat S4.1 as exploratory — write against the documented API (`api-docs.quran.foundation`) and verify response shapes against live endpoints before typing them. Reference cheat-sheet: `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md`.
- **QF API rate limits are undocumented.** **Mitigation:** exponential backoff (200/800/3200 ms × 3) in sync queue. Empirical testing during sprint.
- **`x-auth-token` vs `Authorization: Bearer` header.** Confirmed from archived api-v2: QF user-data API uses `x-auth-token` + `x-client-id`. If the prelive API has changed this, the client wrapper needs updating.
- **SQLite schema migration strategy.** `meta` table added day-one with `schema_version=1`; future sprints can read this and run idempotent ALTERs.
- **End-to-end OAuth round-trip never tested with a real QF user.** S4.3 sign-in pull is the first time Qariah v2 actually exercises the user-data API against a real signed-in account. Plan for ~1 hour of authentication friction debugging in S4.3.
- **Sprint 0 carry-overs may be more work than estimated.** S4.5 is "if capacity allows" for a reason — fold into S5 backlog if the main stories run long.
- **First-time Android boot-gate since Sprint 2.** Sprint 3 skipped Android (content-only fix). If `local.properties` or `JAVA_HOME` drifted, S4.6 may surface a full-day debug. Sanity-check now: `[ -f android/local.properties ] && java -version` (must be Temurin 21).

## Definition of done

- All S4.1–S4.4 ACs pass (S4.5 is best-effort).
- DIVERGENCE_LEDGER updated for all Sprint 4 divergences.
- Branding-conformance CI lint GREEN.
- `tsc --noEmit` clean.
- Boot-gate evidence captured for both iOS + Android.
- `qariah-post-sprint` skill steps executed.
- Sprint 4 retro at `planning/retro-sprint-4.md`.
- Memory + CLAUDE.md updated for Sprint 5 readiness.

## Reference

- **Authoritative scope source:** `planning/sprint-3-plan.md` — preserved unchanged from when it was originally Sprint 3. This file (`sprint-4-plan.md`) is the renumbered, post-Sprint-3-pivot view; the underlying technical decisions live there.
- **QF API cheat-sheet:** `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md` (endpoint URLs, header conventions, concept mappings, preference keys).
- **Backend / data plan:** `planning/qariah-v2-backend-plan.md`.
- **ADR-0002:** `planning/adr-qariah-0002-auth-and-user-state.md` — auth + user-state architectural decisions.
- **Sprint 3 retro:** `planning/retro-sprint-3.md` — establishes the standing rules carried into this sprint (HEAD-200 ≠ catalog verification; `.gitignore config.ts` rule).
