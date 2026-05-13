# Sprint 11 — User data migration (Shape D1) + canonical backup story

**Date kicked off:** 2026-05-11
**Status:** DRAFT — awaiting confirmation on the precondition (new private R2 bucket) before worktree setup
**Worktree (planned):** `~/claude/qariah-v2-sprint-11` off `qariah-main`
**Architecture:** **Shape D1** — offline MongoDB → R2 migration + client-side restore + existing api-v2 `/favourites` for ongoing favorites + local-only prefs/last-played. **Shape D2 (Cloudflare Worker for full server-side state) queued as Sprint 12 fast-follow.**
**Investigation:** `planning/sprint-11-investigation.md` — design decisions + tradeoffs.

---

## Goal (one sentence)

Re-enable QF sign-in in v2.0, restore v1 users' favorites via a one-shot offline `MongoDB → R2 → client` migration that touches zero lines of api-v2, and ship a portable JSON export/import so future re-platforms never require this archaeology again.

## Why Shape D1 over Shape A

Shape A (server-side migration via modifying api-v2's `quranLogin` + adding `/user/client-state`) was the initial recommendation. After the regression-risk discussion:

- **Touching api-v2's critical sign-in path is the highest-risk change in this sprint.** Even with a careful PR, the chance of breaking v1 prod sign-ins (which still serves ~all real users today) is non-zero.
- **The offline migration is reviewable in a sandbox.** We can extract, eyeball, re-extract, fix bugs, re-upload — none of which is possible with server-side reconciliation that runs in the critical path on first attempt.
- **What we lose by going D1:** server-side persistence of preferences + last-played across reinstalls. Acceptable — these are easily re-set (theme) or auto-regenerate (last-played starts populating on first play). The high-value data (favorites) DOES persist because it goes through api-v2's existing `/favourites` collection.
- **D2 is the future-proofing answer** for preferences + last-played; queued as Sprint 12 fast-follow, scoped as a small Cloudflare Worker (~100 LOC) over R2.

## Context (don't lose)

**Sprint 10 closed 2026-05-10** with v3.1.0/872 on TestFlight. v2 currently ships in Option-A mode (no sign-in UI). Sprint 4-5 plumbing for `services/auth/` + `services/userState/` is idle but mounted in `app/_layout.tsx`.

**Upstream is 32 commits ahead** with PR #233 (QCF v2 mushaf) as the dominant inheritance. No `chore/upstream-sync-*` PR open. **S11.0 absorbs this as a first task.**

**Where user data lives today:**

```
v1 Flutter app  ──►  api-v2 /favourites + Apple/Google/FB/TikTok social auth
                     MongoDB at api.qariah.app
                     User._id  ←→  Favourite{user, type, data}

v2.0 TestFlight 872  ──►  Local AsyncStorage only (no sign-in, no sync)
                          Favorites in zustand-persist 'player-favorite-reciters-storage'
                          Last-played in zustand-persist 'player-recently-played-storage'
                          Prefs in 'player-prefs' / various keys
```

**Where it lives after Sprint 11 (D1):**

```
v2 app sign-in flow:
  1. POST api-v2 /auth/local/quran  →  { Qariah JWT, user }   [UNCHANGED endpoint]
  2. Fetch R2 migrations/v1/{sha256(email)}.json              [NEW, optional, 404 = first-time user]
  3. If 200: prompt restore  →  write to api-v2 /favourites + local state
  4. Ongoing: favorites via api-v2 /favourites; prefs + last-played local-only
  5. Settings → "Your data" → Export/Import JSON (canonical schema)
```

## Preconditions

| # | Precondition | Status |
|---|---|---|
| 1 | `.env.db` exists with `MONGO_URL` for api-v2 prod | ✅ verified 2026-05-11 |
| 2 | `.env.local` has `CF_ACCT_ID` + `CF_ACCESS_ID` + `CF_SECRET_KEY` for R2 | ✅ verified |
| 3 | **New private R2 bucket `qariah-user-migration` created** | ❌ pending — must be created before S11.1 |
| 4 | Add `CF_MIGRATION_BUCKET=qariah-user-migration` to `.env.local` | ❌ pending |
| 5 | Confirm direct read connection works from this machine | ✅ verified 2026-05-11 (1.5s connect from local; reads work; see "Verified production numbers" below) |
| 6 | API key for `expo-document-picker` available (no auth needed; it's a stock Expo module — install only) | ✅ implicit |

## Verified production numbers (2026-05-11)

Read-only smoke test against `qariah-prod` DB on `qariah-prod-db-e6b8b989.mongo.ondigitalocean.com`. **Real counts — these size the migration:**

| Metric | Value |
|---|---|
| Total users | 52,819 |
| **Users with ≥1 favourite (the migration set)** | **1,566 (~3% of users)** |
| Total favourites documents | 8,060 |
| Avg favourites per active user | ~5.1 |
| Users by social_media_type | Google 35,723 · Apple 12,261 · quran 3,665 · TikTok 554 · FB 525 · null 91 |
| **Apple hide-my-email users (overall)** | **6,684 (12.7% of users with email)** |

**Implications:**
- Migration extractor will run in **seconds**, not hours. R2 upload of ~1,566 JSON files (~1 KB each) is trivially fast.
- The `quran` social_media_type slice (3,665 users) is **100% migratable** by email — they authenticated via QF natively on v1.
- The Apple-relay tail percentage WITHIN the favourite-having subset needs precise counting in S11.1 (the extractor's manifest output will report it).

**Collections inventory** (from smoke test):
```
recitationstyles  recitations         users             stat counties
default           favourites          badges            qf_oauth_states
old_rs            recitationstatistics  suwars          staticfiles
```

**`recitationstatistics`** — worth a one-time inspection in S11.1 before extractor runs. The Sprint-11 investigation concluded v1 had no playback-resume state, but this collection name suggests per-user play data may exist. If it does AND it's per-user, the canonical schema's `lastPlayed` / `recentlyPlayed` fields can be populated for migrated users.

## Scope summary

| # | Story | Effort | Touch |
|---|---|---|---|
| S11.0 | Upstream sync absorption (PR #233 QCF v2 mushaf + #249 + #250 + #252) | 0.5–1d | merge + conflict resolve |
| S11.1 | Offline migration extractor: MongoDB → R2 | 1.5d | new script |
| S11.2 | Client `qariahApiClient.ts` — rebase off QF user-data API, target api-v2 `/favourites` only | 0.5d | services/userState/ |
| S11.3 | Client restore flow on first post-sign-in mount | 0.5d | services/userState/migrationShim.ts |
| S11.4 | Re-enable sign-in step in onboarding + listing copy revert | 0.25d | onboarding + listings |
| S11.5 | Settings → "Your data" Export/Import UI | 1d | app/(tabs)/(d.settings)/data.tsx + serializer |
| S11.6 | Canonical schema doc `planning/qariah-user-state-schema.md` | 0.25d | docs |
| S11.7 | E2E QA on iOS + Android | 1d | manual + sim |
| S11.8 | Boot-gate + TestFlight 3.2.0/N + retro | 0.5d | both platforms |
| **Total** | | **~5.5–6 days** | |

Two off-ramps:
- If S11.0 conflicts spiral past 1.5 days: defer PR #233 to Sprint 12, take the inheritance debt as a known carry.
- If the migration extractor surfaces unexpected MongoDB shapes: ship S11.4–S11.6 (sign-in re-enable + export/import + schema doc) as a "no-v1-data" interim and defer the restore loop to Sprint 12.

---

## Story details

### S11.0 — Upstream sync absorption

**32 commits ahead.** Headliner: PR #233 (`feature/qcf-v2-mushaf`) — many sub-merges, QCF mushaf rendering, sand/amber themes, layout mem cache. Smaller: #249 (RFC-006 audio characterization tests), #250 (Sentry archive softening), #252 (showFollowAlong cards — landed clean from omar-zarka fork).

**Plan:**
1. First commit on the sprint branch: `git merge upstream/develop`.
2. Resolve conflicts. Likely surfaces: `services/dataService.ts`, `store/mushafSettingsStore.ts`, `store/timestampStore.ts`, `package.json`, any QCF mushaf component overlapping with Qariah's mushaf customizations.
3. Boot-gate verify on iOS + Android before any S11.1 work.
4. Ledger rows for any new Qariah-side adaptation.

### S11.1 — Offline migration extractor

**New script:** `scripts/extract-v1-migration.ts`. Streams from api-v2's MongoDB (read-only connection via `MONGO_URL` in `.env.db`), joins users + favourites, normalizes emails, emits one canonical `QariahUserStateV1` JSON per legacy user, uploads to R2.

**Steps:**

1. **Connection.** MongoDB driver direct — NOT mongodump (avoid taking a full snapshot). Use `readPreference=secondary` if api-v2's replica set has secondaries. Mark the script with a banner: "READ-ONLY; this script must NEVER write to MongoDB."

2. **Extract.** For each User document with `social_media_type ∈ {'Apple', 'Google', 'FB', 'Tiktok', 'quran'}`:
   - Query `Favourite[]` where `user = User._id`.
   - Group favorites by `type` (UsersEntity / SurahEntity / RecitationsEntity / MushafEntity).
   - Map to canonical schema (`QariahUserStateV1` — see S11.6).
   - Skip users with zero favorites (no data to migrate; sign-in produces empty restore prompt = silent).

3. **Email reconciliation.** Multiple legacy User documents may share an email (Apple + Google sign-in with same address). Merge them: union of favorites; latest `updatedAt` wins on profile fields. Track and report collisions.

4. **R2 keying.** `migrations/v1/{sha256(normalize(email))}.json`. Normalize: lowercase + trim. Document the hash function and salt (no salt — email-only — accept the implication that knowing an email lets you fetch the file; data is low-sensitivity favorites only).

5. **Upload.** PUT to `qariah-user-migration` bucket. Content-Type `application/json`. Skip if R2 file already exists (idempotent — re-run safe).

6. **Manifest.** Write `migrations/v1/_manifest.json` with:
   - `extractedAt: ISO8601`
   - `totalLegacyUsers: N`
   - `usersWithFavorites: N`
   - `usersUploaded: N`
   - `emailCollisions: N` (counts of users with shared normalized emails)
   - `appleRelayUsers: N` (users with `@privaterelay.appleid.com` — flagged as unmigratable via email; need manual import)
   - `extractorVersion: 'v1.0.0'`
   - **No PII** in the manifest — just counts.

7. **Spot-check.** Print 10 random sample JSONs to stdout (redacted to non-PII fields) for eyeball review before final upload. Add a `--dry-run` flag that does everything except R2 PUT.

8. **Verification script:** `scripts/verify-v1-migration.ts` — pick N random R2 keys, fetch, validate against `QariahUserStateV1` zod schema, print summary.

**Files to create:**
- `scripts/extract-v1-migration.ts` (~250 LOC)
- `scripts/verify-v1-migration.ts` (~80 LOC)
- `scripts/lib/qariahUserState.zod.ts` (schema validator, shared with client)

**Standing rule:** ALL extraction work is read-only against MongoDB; NEVER calls api-v2 endpoints; NEVER mutates anything outside the new `qariah-user-migration` R2 bucket.

### S11.2 — Client `qariahApiClient.ts`

Rebase `services/userState/qfApiClient.ts` → `qariahApiClient.ts` targeting api-v2 instead of QF user-data API.

**Changes:**
- Base URL: `https://api.qariah.app` (configurable via branding).
- Auth: `Authorization: Bearer <Qariah JWT>` (replaces QF's `x-auth-token` + `x-client-id` pair).
- On 401: hit api-v2 `/auth/local/quran/refresh` with the expired-but-still-signed JWT (per api-v2's `quranRefresh` endpoint behavior — accepts expired tokens, verifies signature, refreshes QF server-side).
- Resource modules:
  - `favorites.ts` — `POST /favourites`, `GET /favourites?userId&limit&page`, `DELETE /favourites/:id` (api-v2 polymorphic favorites)
  - DELETE `bookmarks.ts`, `collections.ts`, `readingSessions.ts`, `preferences.ts` (QF-specific concepts — not used by D1)
  - Keep `db.ts`, `syncQueue.ts`, `syncBus.ts` (cache + queue infrastructure — works regardless of backend)
  - Update `UserStateContext.tsx` to only mount favorites pull

**Files modified:**
- Rename `services/userState/qfApiClient.ts` → `qariahApiClient.ts` + rewire
- New: `services/userState/favorites.ts`
- Delete: `services/userState/bookmarks.ts`, `collections.ts`, `readingSessions.ts`, `preferences.ts` (D2 will reintroduce reading-sessions + preferences via the Worker)
- Update: `services/userState/index.ts` (public API trim)
- Update: `services/userState/migrationShim.ts` (see S11.3)
- Update: `services/userState/UserStateContext.tsx` (only favorites in scope)

### S11.3 — Client restore flow on first post-sign-in mount

**Trigger:** on sign-in success in `services/auth/AuthContext.tsx`, post-token-store, before the first `UserStateContext` pull.

**Logic:**
```typescript
async function runV1MigrationIfNeeded(jwt: QariahJwt): Promise<void> {
  if (await AsyncStorage.getItem('@qariah:v1RestoreDone')) return;  // idempotent

  const emailHash = sha256(jwt.email.trim().toLowerCase());
  const url = `https://qariah-user-migration.${CF_ACCT_ID}.r2.cloudflarestorage.com/migrations/v1/${emailHash}.json`;

  let v1State: QariahUserStateV1 | null = null;
  try {
    const res = await fetch(url);
    if (res.status === 200) v1State = await res.json();
    else if (res.status === 404) {/* no v1 data — silent */ }
    else throw new Error(`Unexpected status ${res.status}`);
  } catch (err) {
    Sentry.captureException(err, { tags: { scope: 'v1-migration-fetch' } });
    return;  // do not block sign-in on migration failure
  }

  if (v1State) {
    const localFavCount = (await readLocalFavorites()).length;
    const shouldRestore = await showRestoreModal({
      reciters: v1State.favorites.reciters.length,
      surahs: v1State.favorites.surahs.length,
      recitations: v1State.favorites.recitations.length,
      localFavCount,
    });
    if (shouldRestore) {
      await mergeV1IntoLocalAndServer(v1State);
    }
  }

  await AsyncStorage.setItem('@qariah:v1RestoreDone', '1');
}
```

**Merge policy:** favorites = union by `id` (additive — never delete a local favorite). Last-played = max by `playedAt`. Preferences = local-wins-if-set-else-v1. Recently played = dedupe + take latest 20.

**Restore modal copy (UX-3):**
> Found your Qariah account! Restore N favorites and last-played history?
> [Restore] [Skip]

If v2-local state is empty AND v1 state has data: skip the modal, auto-restore silently (no decision to make).

**Files modified:**
- `services/userState/migrationShim.ts` — rewrite
- `services/auth/AuthContext.tsx` — call `runV1MigrationIfNeeded` post-sign-in
- New: `components/V1RestoreModal.tsx`

### S11.4 — Re-enable sign-in step + listing copy revert

**One-line route change** in `app/onboarding/index.tsx`:
```diff
- router.replace('/onboarding/done')
+ router.replace('/onboarding/sign-in')
```

**Listing copy:** revert Sprint 5's Option-A strip from:
- `android/app/src/main/play/listings/en-US/full-description.txt`
- `planning/app-store-listing.md`

Re-add language about "sign in with Quran Foundation to sync your favorites." But keep the privacy story honest about what's stored where (favorites at api-v2; preferences local-only).

**Listing copy must explicitly note:**
- Sign-in is optional (the Skip button in `sign-in.tsx` still works — verify).
- Data linked to user: "favorites and last-played" (not "all settings").

### S11.5 — Settings → "Your data" Export/Import

**New screen:** `app/(tabs)/(d.settings)/data.tsx`. Two buttons + an explanatory paragraph.

**Export logic:**
1. Snapshot current state: favorites (from api-v2 if signed in + local), last-played (local), preferences (local), recently-played (local).
2. Build `QariahUserStateV1` JSON.
3. Write to `FileSystem.documentDirectory + 'qariah-data-' + ISO-date + '.json'`.
4. Open share sheet via `expo-sharing.shareAsync()`.

**Import logic:**
1. `expo-document-picker.getDocumentAsync({type: 'application/json'})`.
2. Read file, JSON parse, validate against `QariahUserStateV1` zod schema.
3. Confirmation modal: "Import N favorites + last-played from MM/DD/YYYY?"
4. Merge into local using same policy as S11.3 (union + max-timestamp + local-wins).
5. If signed in: write merged favorites to api-v2 via `/favourites`.
6. Toast: "Imported N favorites."

**Failure modes:** invalid schema → friendly error "This doesn't look like a Qariah export file." Schema version > 1 → "This file is from a newer Qariah; please update the app."

**Files modified:**
- New: `app/(tabs)/(d.settings)/data.tsx`
- New: `services/userState/exportImport.ts` (serialize + deserialize + validate)
- Update: `app/(tabs)/(d.settings)/_layout.tsx` (add the route)
- Update: `app/(tabs)/(d.settings)/index.tsx` (add nav row)

**Dependencies:** `expo-document-picker` (likely already installed; verify). `expo-sharing` (already installed).

### S11.6 — Canonical schema doc

**New file:** `planning/qariah-user-state-schema.md`. Contains:

```typescript
/**
 * QariahUserStateV1 — the canonical user-state schema.
 *
 * Used by:
 *   - scripts/extract-v1-migration.ts (output format)
 *   - R2 keys: migrations/v1/{sha256(email)}.json
 *   - services/userState/exportImport.ts (export file format)
 *   - app/(tabs)/(d.settings)/data.tsx (Settings → Your Data)
 *   - Sprint 12 D2 Cloudflare Worker (future)
 *
 * Versioning: bump schemaVersion on every breaking field-shape change.
 * Importers keep every prior version's migration function (bring-forward only).
 */
interface QariahUserStateV1 {
  schemaVersion: 1;
  exportedAt: string;       // ISO8601
  appVersion: string;       // 'x.y.z+build'

  favorites: {
    reciters:    { id: string; slug: string; name: string; addedAt: string }[];
    surahs:      { surahNumber: number; addedAt: string }[];
    recitations: { id: string; reciterId: string; reciterSlug: string;
                   surahNumber: number; rewayah: string; addedAt: string }[];
  };

  lastPlayed: {
    reciterId: string;
    reciterSlug: string;
    surahNumber: number;
    rewayah: string;
    positionMs: number;
    playedAt: string;       // ISO8601
  } | null;

  preferences: {
    theme?:               'auto' | 'light' | 'dark';
    defaultReciterSlug?:  string;
    defaultRewayah?:      string;
  };

  recentlyPlayed: {
    reciterSlug: string;
    surahNumber: number;
    rewayah:     string;
    playedAt:    string;
  }[];                      // max 20 items
}
```

Plus rules section: denormalization rationale; versioning policy; what's NOT in the schema (audio cache, ephemeral player position-on-current-track, onboarding flags).

**Companion code:** `scripts/lib/qariahUserState.zod.ts` is the runtime validator shared by extractor + client. Bumped together with schema doc.

### S11.7 — E2E QA

**Manual test matrix:**

| # | Setup | Action | Expected |
|---|---|---|---|
| 1 | Fresh iOS install, v1 account with 5 fav reciters | Sign in via QF | Modal "Found N favorites, restore?" → confirm → 5 reciters visible in Collection tab |
| 2 | Fresh iOS install, NEW QF account never on v1 | Sign in via QF | No modal; tabs empty |
| 3 | iOS with 3 local favorites built up pre-sign-in | Sign in with same email as v1 account (3 fav) | Modal mentions 3 server + 3 local; confirm → 6 (union) |
| 4 | iOS, signed in, has favorites | Sign out → sign in again | No second restore prompt (idempotency flag) |
| 5 | iOS, signed in | Export → share to email → wipe app → install → import | All favorites + last-played restored to local; if signed in then also to api-v2 |
| 6 | iOS, NEVER signed in | Export local-only data | File contains local state; can re-import after wipe |
| 7 | iOS, signed in, network fails during migration fetch | Sign in | Sentry-captured error; sign-in succeeds; no modal; user can manually re-trigger via Settings later |
| 8 | Android emulator (`qariah_pixel_7`) | Repeat #1 + #5 | Same UX |
| 9 | iOS, schemaVersion=99 file imported | Tap import | "This file is from a newer Qariah" error toast |
| 10 | iOS, malformed JSON file imported | Tap import | "This doesn't look like a Qariah export" toast |

**Migration script verification:**
1. Run `scripts/extract-v1-migration.ts --dry-run` first; eyeball 10 sample JSONs printed to stdout.
2. Real run; check `migrations/v1/_manifest.json` for sane counts.
3. Run `scripts/verify-v1-migration.ts` on a random N=20 sample → all pass zod schema.

### S11.8 — Boot-gate + TestFlight + retro

Standard close.

- `tsc --noEmit` clean
- iOS sim launches past splash; sign-in works; restore modal works
- Android emulator (Java 21, `adb reverse`, per hard rules #11 #12) launches past splash; same checks
- Branding-conformance lint GREEN
- TestFlight 3.2.0/N upload (build = git rev count)
- Ledger Sprint 11 rows; flip Sprint-5 "services/auth/ idle" row → Active
- TECH_DEBT updates
- Retro at `planning/retro-sprint-11.md`; handoff at `planning/handoffs/handoff-sprint-11.md`
- Memory: Sprint 10 → "Previously closed"; Sprint 11 → "Most recently closed"

---

## Sprint 12 fast-follow: Shape D2

**NOT in Sprint 11 scope.** Documented here so we don't lose the plan.

**Goal:** server-side persistence of preferences + last-played + recently-played, so v2 users don't lose them across reinstalls.

**Architecture:** Cloudflare Worker fronting R2, validates Qariah JWT.

```
v2 app ──► state.qariah-storage.xyz/state  (Cloudflare Worker)
              │
              ├── Authorization: Bearer <Qariah JWT>
              │
              ▼
           Worker:
             1. Verify JWT signature using JWT_SECRET shared with api-v2
                (already in .env.db; Worker secret injected at deploy)
             2. Extract user.id from JWT payload
             3. GET → r2.get(`user-state/${userId}/state.json`) → respond JSON
                PUT → r2.put(`user-state/${userId}/state.json`, body) → respond ok
                (optimistic concurrency via If-Match on ETag)
```

**~100 LOC Worker. ~1 day of work. R2 storage cost: rounding error.**

**Stories sketched (not committed):**
- S12.1 Cloudflare Worker scaffolding + JWT verification
- S12.2 GET/PUT state with OCC via R2 ETag
- S12.3 Client-side: write preferences/last-played to Worker on mutation; merge on read
- S12.4 Migration of D1-era users: backfill Worker store from local AsyncStorage on first run
- S12.5 Deployment: `wrangler deploy` + DNS + env var injection
- S12.6 E2E + retro

**Why D2 isn't bundled into Sprint 11:**
- Shape D1 is independently valuable.
- D2 introduces a new piece of infrastructure (Cloudflare Workers) with its own deploy + secrets story.
- Doing D2 well requires deciding on the JWT verification path (shared secret vs. JWKS from api-v2) which is a small but real architectural pick.
- Slip-risk: better to ship D1 cleanly than rush D2.

---

## Divergences planned (ledger preview)

| Area | Divergence | Upstream-able? |
|---|---|---|
| `scripts/extract-v1-migration.ts` + `scripts/verify-v1-migration.ts` | One-shot migration tooling | ❌ — Qariah-only |
| `services/userState/qariahApiClient.ts` (rename + rewire to api-v2) | Replaces QF user-data API client | ❌ — Qariah-only |
| `services/userState/favorites.ts` (new) | api-v2 polymorphic favorites wrapper | ❌ — Qariah-only |
| Delete `bookmarks.ts`, `collections.ts`, `readingSessions.ts`, `preferences.ts` from `services/userState/` | QF-specific concepts, no longer used | ❌ |
| `services/userState/migrationShim.ts` | Rewrite: R2 v1 fetch + restore modal trigger | ❌ — Qariah-only |
| `services/userState/exportImport.ts` (new) | Canonical JSON serializer | ⚠️ Partial — multi-tenant user-state-portability is a generic feature; the schema is fork-specific. Defer upstream PR. |
| `app/(tabs)/(d.settings)/data.tsx` (new) | Settings → Your Data screen | ⚠️ Partial — same |
| `components/V1RestoreModal.tsx` (new) | Restore confirmation UX | ❌ — Qariah-only |
| Onboarding sign-in re-enable in `app/onboarding/index.tsx` | Reverts Sprint 5 Option-A pivot | ❌ — Qariah-only |
| Listing copy revert (full-description.txt, app-store-listing.md) | Reverts Sprint 5 copy | ❌ — Qariah-only |
| `planning/qariah-user-state-schema.md` (new) | Canonical schema | ❌ — Qariah-only |
| New R2 bucket `qariah-user-migration` + `CF_MIGRATION_BUCKET` env | Migration data storage | ❌ — Qariah-only |

**Status flips on existing ledger rows:**
- Row #79 (`services/auth/` idle but provisioned) → Active 11
- Row #54 (`services/userState/` Sprint 4 plumbing) → Partial-active 11 (favorites only; QF user-data API path retired)
- Row #75 (Onboarding skip sign-in for v2.0) → Resolved 11 (Sprint 5 Option-A pivot reversed)

## Upstream PRs planned

- **None during S11.** No multi-tenant refactors surface in scope; all changes are fork-specific.
- **Possible Sprint 12 follow-on:** `UserStatePortabilityProvider` interface for Bayaan if the export/import surface generalizes cleanly. Defer.

## Boot-gate verification plan

**Pre-sprint baseline** (in the new worktree after S11.0 merge):
- `npm run ios` — iPhone 16 Pro past splash
- `JAVA_HOME=$(/usr/libexec/java_home -v 21) npm run android` + `adb reverse tcp:8081 tcp:8081` — `qariah_pixel_7` past splash
- `tsc --noEmit` clean

**End-of-sprint:**
- Both platforms past splash with sign-in flow working
- Real-account restore E2E (test case #1)
- Export → wipe → import E2E (test case #5)
- TestFlight 3.2.0/N upload via `scripts/ios-archive.sh --upload`

---

## Risk hotspots

| Risk | Mitigation |
|---|---|
| **MongoDB connection from local script blocks on prod network rules** | Try connection on Day 1 (S11.1 first action); if firewalled, ask user for a mongodump file as fallback |
| **PR #233 (QCF v2 mushaf) conflicts spiral** | Time-box S11.0 at 1.5 days; off-ramp = defer to Sprint 12 |
| **Migration script bug ships corrupted JSON to R2** | Idempotent re-runs; `--dry-run` flag for eyeball review; spot-check 10 random samples in stdout before R2 upload |
| **Apple hide-my-email tail (~10-30% of v1 Apple users) doesn't auto-migrate** | Accepted; manual JSON import path via Settings covers it. Document in restore-modal copy and in app-store listing FAQ |
| **Email collisions in legacy users (Apple + Google + FB at same address)** | Migration script merges by normalized email; report counts in `_manifest.json`; eyeball |
| **R2 fetch from app fails (CORS, regional outage)** | Sign-in succeeds even on migration fetch failure; user can re-trigger from Settings → "Try restore again" (add as small button) |
| **TestFlight 872 users sign in and see unwanted v1 favorites** | Restore modal is opt-in (Skip works); idempotency flag prevents re-prompt |
| **Schema doc and extractor schema drift** | Both reference the same `scripts/lib/qariahUserState.zod.ts`; CI lint can verify (defer to Sprint 12 if not in scope) |

---

## Out of scope (explicit)

- **Shape D2 Cloudflare Worker** — Sprint 12 fast-follow
- **Modifying api-v2 source code** — zero changes this sprint
- **Reading-sessions / preferences sync to server** — local-only in D1; D2 enables
- **Apple hide-my-email reconciliation via Apple ID lookup tables** — out (not feasible without v1 Apple credentials + significant ceremony)
- **Server-side scheduled snapshots** — not needed in D1; consider in Sprint 12+ if D2 reveals demand
- **Account deletion / GDPR purge UI** — separate story
- **v1 Flutter app update to push migration data directly** (Shape B) — out (won't ship a v1 release)
- **Multi-account per device** — not on roadmap
- **Phone screenshots for stores** — independent; user-paced

---

## Critical files (summary index)

**Scripts (new):**
- `scripts/extract-v1-migration.ts`
- `scripts/verify-v1-migration.ts`
- `scripts/lib/qariahUserState.zod.ts`

**Code (modify):**
- `services/userState/qfApiClient.ts` → rename `qariahApiClient.ts` + rewire to api-v2
- `services/userState/migrationShim.ts` — rewrite for R2 v1 fetch + restore
- `services/userState/UserStateContext.tsx` — favorites-only scope
- `services/userState/index.ts` — trim public API
- `services/auth/AuthContext.tsx` — call `runV1MigrationIfNeeded` post-sign-in
- `app/onboarding/index.tsx` — re-enable sign-in route
- `app/(tabs)/(d.settings)/_layout.tsx` — add Your Data route
- `app/(tabs)/(d.settings)/index.tsx` — add nav row
- `android/app/src/main/play/listings/en-US/full-description.txt` — copy revert
- `planning/app-store-listing.md` — copy revert
- `.env.local` — add `CF_MIGRATION_BUCKET` (machine-local)
- `.env.example` — document `CF_MIGRATION_BUCKET` + (for the script) `MONGO_URL`

**Code (create):**
- `services/userState/favorites.ts`
- `services/userState/exportImport.ts`
- `components/V1RestoreModal.tsx`
- `app/(tabs)/(d.settings)/data.tsx`

**Code (delete):**
- `services/userState/bookmarks.ts`
- `services/userState/collections.ts`
- `services/userState/readingSessions.ts`
- `services/userState/preferences.ts`

**Docs (new):**
- `planning/sprint-11-plan.md` (this file)
- `planning/qariah-user-state-schema.md`
- `planning/retro-sprint-11.md` (at close)
- `planning/handoffs/handoff-sprint-11.md` (at close)
- `planning/sprint-12-plan-sketch.md` — Shape D2 outline

**Docs (update):**
- `DIVERGENCE_LEDGER.md` — Sprint 11 rows + flip rows #54, #75, #79
- `TECH_DEBT.md` — Sprint 11 updates
- `CLAUDE.md` — Last updated + sprint state preamble
- `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/project_sprint_state.md` — Sprint 11 active
- `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qariah_api_v2.md` — NEW reference doc cataloging the api-v2 endpoints D1 uses (extracted from sprint-11-investigation.md)

**Infrastructure:**
- New R2 bucket `qariah-user-migration` (private; no public-read; no CDN)
- `CF_MIGRATION_BUCKET` env var added to deploy + dev `.env.local`
