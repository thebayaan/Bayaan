# Sprint 3 — User-state sync via QF user-data API

**Opens:** 2026-05-04
**Estimated duration:** ~1 week
**Worktree:** `~/claude/qariah-v2-sprint-3`
**Branch:** `sprint-3-qariah-user-state-sync` → fast-forwards to `qariah-main` at close

## Goal

Build the user-state sync layer: typed wrappers over QF's user-data API, a local SQLite write-through cache, an offline write queue, and the concept mapping that connects Qariah's product concepts (favorites, last-played, preferences) to QF resources. By close, a signed-in user's state persists across reinstalls via QF — the core restore-on-reinstall promise of v2.

## Pre-flight (done at kickoff)

- ✅ Upstream `upstream/develop` is at `qariah-main` — zero commits ahead; no pending sync PRs
- ✅ DIVERGENCE_LEDGER reviewed — no blocking rows for Sprint 3 scope
- ✅ Sprint 2 worktree removed; only `~/claude/qariah-v2` canonical checkout remains
- ✅ Missing `services/auth/config.ts` recovered (Sprint 2 gap) — committed with the sprint plan
- ✅ `tsc --noEmit` clean after config.ts fix (pre-existing `app.config.ts` type quirks excluded)
- ⚠️ R2 audio playback not yet end-to-end confirmed by user — fast-verify as first task of S3.1

## Stories

### S3.1 — R2 audio fast-verify (carry-over close-out, ≤ 1 hour)

The migration ran and 245/245 HEAD-200 verified, but the user hasn't confirmed actual audio playback. Fast-verify at sprint kickoff:

1. `npm run ios` in `~/claude/qariah-v2-sprint-3`
2. Navigate to any surah from Zaynab Talha or Muna Abdifatar
3. Tap play — confirm audio streams from `pub-7672860e80264854b543f2298b587464.r2.dev`
4. If broken: diagnose URL resolution path in `services/dataService.ts` → `getAllReciters()` → `catalog.json` server URLs

**ACs:**
- Audio plays on at least one surah from at least one reciter
- Network request to `r2.dev` visible in Metro (or system network tab)

No code changes expected. If broken, fix goes in this sprint before S3.2.

---

### S3.2 — `services/userState/` — typed QF user-data API wrappers

Build the HTTP client and resource wrappers. Purely additive — new files in a new directory; no Bayaan source touched.

**Divergence class:** Category 2 (Qariah-only). `services/userState/` doesn't exist in Bayaan.

**Key implementation facts (from archived api-v2 + ADR-0002):**
- API bases: `https://apis-prelive.quran.foundation` (dev) / `https://apis.quran.foundation` (prod)
- Auth headers: `x-auth-token: <access_token>` + `x-client-id: <client_id>` (NOT `Authorization: Bearer`)
- Tokens obtained via `getValidAccessToken()` from `services/auth`
- Rate limits: undocumented — use exponential-backoff retry in the write queue (S3.3)

**Subtasks:**

1. **`services/userState/qfApiClient.ts`** — typed HTTP wrapper:
   - `qfGet<T>(path, params?)` — fetches from QF API base; auto-refreshes access token; throws `QfApiError` (typed, includes `status`)
   - `qfPost<T>(path, body)`, `qfPut<T>(path, body)`, `qfDelete(path)` — same pattern
   - Retries once on 401 (token refresh race); aborts on 403 / 4xx
   - No user-facing state — pure HTTP utility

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
   - Qariah preference keys: `qariah:defaultReciter` (slug string), `qariah:theme` (string), `qariah:defaultRewayah` (string)
   - Types: `QfPreference { key, value: string }`

6. **`services/userState/index.ts`** — barrel export

**ACs:**
- `services/userState/` directory exists with the 6 files above
- `tsc --noEmit` clean
- `qfApiClient.ts` has a unit-testable shape (pure async functions, no React)

---

### S3.3 — Local SQLite write-through cache + offline write queue

`expo-sqlite` is already present (`~55.0.10`). Bayaan's `services/database/DatabaseService.ts` establishes the pattern: `openDatabaseAsync`, WAL mode, `withTransactionAsync`.

New database file: `userState.db` — kept separate from `playlists.db` to avoid schema entanglement.

**Subtasks:**

1. **`services/userState/db.ts`** — SQLite schema + migration:

   ```sql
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
   - `initUserStateDb()` — opens + migrates
   - `enqueueWrite(op)` — insert into sync_queue
   - `dequeueWrites(limit?)` — read pending rows
   - `markWriteComplete(id)` / `markWriteFailed(id, error)` — update status
   - `getCachedBookmarks()`, `upsertCachedBookmark(b)`, `deleteCachedBookmark(id)` — cache reads/writes
   - `getCachedPreference(key)`, `upsertCachedPreference(key, value)` — preferences cache
   - `getCachedReadingSession()`, `upsertCachedReadingSession(s)` — reading session cache

2. **`services/userState/syncQueue.ts`** — offline sync runner:
   - `flushSyncQueue()` — dequeues pending writes, calls QF, marks complete/failed; retries up to 3× with exponential backoff (200ms → 800ms → 3200ms); last-write-wins conflict policy
   - `scheduleSyncFlush()` — call on app foreground + auth state change; debounced 2s
   - Called by `UserStateContext` (S3.4) when connectivity changes or user signs in

**ACs:**
- `userState.db` is created and tables exist after `initUserStateDb()` is called
- Enqueue → flush round-trip works for bookmark create/delete in isolation (manual test)
- If QF returns 429 or 5xx, the row is re-enqueued with incremented `attempts`; after 3 failures, write is marked `failed` and skipped

---

### S3.4 — Concept mapping: wire QF sync into existing stores

Map Qariah's product concepts onto QF resources. This is the story that touches Bayaan source — minimal diffs, in existing Qariah-diverged files only.

**Upstream-first check result:** All concept mapping hooks into `services/player/store/favoriteRecitersStore.ts` and `services/player/utils/storage.ts` — both are Bayaan-inherited files. Changes must be multi-tenant–safe:
- Add an **optional QF sync side-effect** after the existing local write. If `useAuth().status !== 'authenticated'`, the side-effect is a no-op.
- No behavior change for unauthenticated users.

**Subtasks:**

1. **`services/userState/UserStateContext.tsx`** — React context:
   - Provides `{isReady, syncNow()}` 
   - On mount: if `status === 'authenticated'` → pull from QF → merge into local cache → call `scheduleSyncFlush()`
   - On connectivity restore (NetInfo): call `scheduleSyncFlush()`
   - On `status` change to `authenticated`: pull + merge

2. **Favorite reciters → QF `preferences`:**
   - In `favoriteRecitersStore.ts`: after `addFavoriteReciter` / `removeFavoriteReciter`, if authenticated call `enqueueWrite({resource: 'preference', key: 'qariah:favoriteReciterIds', value: JSON.stringify(state.favoriteReciterIds)})`.
   - On first load after sign-in: read `qariah:favoriteReciterIds` preference from cache → seed the Zustand store.

3. **Last-played → QF `reading_session`:**
   - `services/player/utils/storage.ts` keys `@bayaan/last_track` and `@bayaan/last_position` hold the current last-played track and position.
   - After a significant playback event (track change or app backgrounding), if authenticated: call `enqueueWrite({resource: 'reading_session', reciterId, surahNumber, ayahNumber, timestamp})`.
   - On first load after sign-in: pull `getLatestReadingSession()` from cache → restore into player store if local state is empty.

4. **Default reciter / theme → QF `preferences`:**
   - Wire `StorageManager.set('@bayaan/default_reciter', ...)` side-effect → `enqueueWrite({resource: 'preference', key: 'qariah:defaultReciter', value})`.
   - Wire theme change side-effect similarly.
   - On first load after sign-in: seed local values from QF preferences if local is empty.

5. **Wire `UserStateProvider` into `app/_layout.tsx`** alongside `AuthProvider`:
   - Add `<UserStateProvider>` as a child of `<AuthProvider>` — needs auth status.

**Multi-tenant upstream impact:**
- `favoriteRecitersStore.ts`: adds an `// @ai` import of `enqueueWrite` inside the `addFavoriteReciter` / `removeFavoriteReciter` callbacks, gated behind `isAuthenticated()`. If this pattern is ever upstream-able, the gate is the seam.
- `storage.ts`: adds a post-write hook gated behind auth check. Same upstream-seam pattern.
- No behavior change for unauthenticated users — Bayaan's behavior is preserved.

**ACs:**
- `UserStateProvider` renders without errors (even when unauthenticated)
- Favoriting a reciter enqueues a write to `sync_queue` (verified via SQLite inspector or console log)
- Playback end enqueues a `reading_session` write
- On sign-in, QF preferences are pulled and seeded into local state
- `tsc --noEmit` clean

---

### S3.5 — api-v2 → QF migration shim (one-shot import for existing users)

Existing Flutter prod users have state in api-v2 (favorites, last-played, preferences synced via api-v2's QF OAuth proxy). On first sign-in with Qariah v2, run a one-shot import.

Per the backend plan: "Same QF identity — v2 first-launch sign-in seeds local DB from QF user-store." In other words: api-v2 already wrote the user's favorites and last-played TO QF user-data API. We just need to READ from QF on first sign-in — S3.4 already does this via `UserStateContext`'s on-mount pull.

**However:** any user state that api-v2 stored locally (not yet synced to QF) won't be in QF. The shim handles this edge case:

1. **`services/userState/migrationShim.ts`:**
   - Reads `@bayaan/last_track` + `@bayaan/last_position` from AsyncStorage (existing local state from any prior Qariah build on the same device)
   - Reads `useFavoriteRecitersStore` Zustand persisted state (key: `favorite-reciters-storage`)
   - If QF has NO reading session for this user + local has a last-played track → enqueue a `reading_session` write
   - If QF has NO favorites/preferences + local has favorites → enqueue a `preference` write for `qariah:favoriteReciterIds`
   - Marks migration complete in AsyncStorage key `@qariah:v2migrationDone` — never runs twice
   - Called once from `UserStateContext` on first `authenticated` mount if migration flag is absent

**ACs:**
- `runMigrationShimIfNeeded()` is idempotent (second call is a no-op)
- On first sign-in on a device with existing local state, the local favorites + last-played are enqueued to QF
- `@qariah:v2migrationDone` is written after migration completes

---

### S3.6 — Sprint 0 retro carry-overs (fold in if capacity allows)

From the Sprint 0 + Sprint 2 retro action item list — all blocking previous sprint closes:

1. **`npm` script env-prefix** — add `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` to the `prebuild` script in `package.json` so CocoaPods encoding is set even when running `npm run prebuild` directly.
2. **`android/local.properties` bootstrap** — add a `postinstall` script that writes `sdk.dir=$HOME/Library/Android/sdk` to `android/local.properties` if it's absent.
3. **`scripts/wait-for-app-launch.sh`** — simple polling script that reads `adb logcat` for "App is ready" or "Expo Go is ready" to auto-detect boot-gate success without manually watching the simulator.

None of these are blocking sprint scope, but they would save time in S3.6 boot-gate and future sprints. Attempt after S3.5 if time allows.

---

### S3.7 — Boot-gate + post-sprint close

1. iOS: `npm run ios` in `~/claude/qariah-v2-sprint-3`; verify sign-in flow → tabs → audio plays → tap favorite → verify SQLite enqueue (Metro log)
2. Android: `npm run android`; same verification
3. Run `qariah-post-sprint` skill steps (retro, ledger update, branding-conformance verify, memory update, CLAUDE.md update)

**ACs:**
- Both platforms build + launch past splash
- Onboarding → sign-in → tabs flow works
- At minimum: favoriting a reciter triggers a sync_queue INSERT (verifiable in Metro logs)
- `tsc --noEmit` clean
- Branding-conformance lint GREEN

---

## Divergences planned (will land in DIVERGENCE_LEDGER.md at close)

| Area | Divergence | Upstream-able? |
|---|---|---|
| `services/userState/` (new directory, 7+ files) | QF user-data API wrappers + SQLite cache + sync queue | ❌ No — Qariah-only |
| `app/_layout.tsx` `<UserStateProvider>` injection | New provider added alongside `<AuthProvider>` | ⚠️ Partial — same opt-in seam pattern as AuthProvider |
| `services/player/store/favoriteRecitersStore.ts` | Auth-gated QF sync side-effect after favorite write | ⚠️ Partial — side-effect is upstream-seam-able as opt-in callback |
| `services/player/utils/storage.ts` | Auth-gated QF sync side-effect after last-played write | ⚠️ Partial — same |
| `package.json` postinstall script (if S3.6 lands) | `android/local.properties` bootstrap | ✅ Yes — Bayaan would benefit too |

## Upstream PRs queued

- **`package.json` postinstall bootstrap** (if S3.6 lands): extract the `android/local.properties` bootstrap as a standalone PR to `thebayaan/Bayaan`. Bayaan maintainers lose nothing and their Android contributors gain automatic `local.properties`.

## Boot-gate verification plan

- **Cadence:** end of S3.2 (typecheck only), end of S3.4 (partial smoke: sync_queue shows writes), S3.7 (full boot-gate both platforms + sign-in flow).
- **Acceptance:** both platforms launch past splash; sign-in flow completes; favoriting a reciter logs a sync_queue INSERT; theme preference round-trips through QF preferences.
- **Capture:** screenshots at `/tmp/qariah-boot-gate-screenshots/sprint-3-{platform}.png`.

## Risks / pre-mortem

- **QF prelive user-data API may have schema drift.** The archived api-v2 code was written against an older QF API version. Endpoint paths, response envelopes, and field names may differ. Mitigation: treat Sprint 3 S3.2 as exploratory — write against the documented API (`api-docs.quran.foundation`) and verify response shapes against live endpoints before typing them.
- **QF API rate limits are undocumented.** Mitigation: exponential backoff in sync queue + max 3 attempts. Empirical testing during sprint.
- **`x-auth-token` vs `Authorization: Bearer` header.** Confirmed from archived api-v2: QF user-data API uses `x-auth-token`. If the prelive API has changed this, the client wrapper needs updating.
- **SQLite schema migration strategy.** If `userState.db` tables need changes in future sprints, we need a migration runner. Mitigation: add schema version to a `meta` table in `db.ts` from day one — cheap to add now, expensive to retrofit.
- **Sprint 0 carry-overs may be more work than estimated.** S3.6 is "if capacity allows" for a reason — fold into S3.7 if the main stories run long.

## Definition of done

- All S3.1–S3.5 ACs pass
- DIVERGENCE_LEDGER updated for all Sprint 3 divergences
- Branding-conformance CI lint GREEN
- `tsc --noEmit` clean
- Boot-gate evidence captured for both iOS + Android
- `qariah-post-sprint` skill steps executed
- Sprint 3 retro at `planning/retro-sprint-3.md`
- Memory + CLAUDE.md updated for Sprint 4 readiness
