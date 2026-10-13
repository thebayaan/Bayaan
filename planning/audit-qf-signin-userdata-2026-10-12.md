# Audit — QF sign-in and user-data management, and what to upstream to Bayaan

**Date:** 2026-10-12 · **Base:** `qariah-main` `aff16bee` · **Upstream:** `upstream/feature/qf-integration` `55121ab5`, `upstream/develop` `6e56b65d`
**Scope:** `services/auth/`, `services/userState/`, the UI that drives them, the native OAuth config, and thebayaan/Bayaan#320 with its follow-ups.

## 1. Answer

Upstream very little of the code. Upstream one seam and two feature designs:

1. **A backend-URL seam (small PR, now).** Bayaan's QF backend URL is `EXPO_PUBLIC_BAYAAN_API_URL`. The catalog API and the content API use the same variable. Ask for a separate `branding.qfBffBase` field, modelled on `branding.contentApiBase`. Without it, a fork cannot point QF sign-in at its own backend.
2. **Local backup: export and import of all user data (doc-only RFC, now).** Every user benefits, signed in or not. Most Bayaan users never sign in, so their data is on one device only. Bayaan#342 now deletes an account's local data at sign-out. An "Export a copy" step in the sign-out sheet keeps that data. Write the RFC now, while upstream still designs the `owner_scope` model, because the file format must know about it.
   - **Fit:** import writes rows as `owner_scope='guest'`. Upstream's `GuestDataMergeSheet` already asks at sign-in whether to upload guest data. So import needs no new sync logic.
   - **Scope gap:** Qariah's `QariahUserStateV1` schema (`services/userState/schema.ts`) covers only audio data: favourite reciters, surahs and recitations, last and recently played, and 3 preferences. It does not cover bookmarks, notes, highlights or collections, which is the data #342 deletes. Propose a new, generic schema. Offer only Qariah's share-sheet export and Zod-checked import as the base.
   - **No backend work.** It is easier to land than item 3.
3. **QuranReflect reflections (doc-only RFC first).** Upstream does not sync public notes and defers reflections "to a separate feature later" (comment 6070462653 on thebayaan/Bayaan#320). Qariah has publish/unpublish, the own-posts pull and the QF community feed. The provider seam is already upstream (RFC-018). The feature needs backend endpoints in the private `bayaan-backend` repository, so start with an RFC. Offer Qariah's client code as the reference.

Do not upstream Qariah's sign-in, token store, sync queue, notes sync or v1 restore. Upstream's design is better in each of these areas (see §4). The v1 restore is Qariah's own legacy migration and has no meaning for Bayaan.

## 2. Upstream state

- thebayaan/Bayaan#320 merged into the integration branch `feature/qf-integration` on 2026-10-11. It is **not** in `develop`. The branch is 110 commits ahead of `develop`.
- Follow-ups on the branch: #330, #332, #339, #341, #342 (local-data purge at sign-out), #346 (highlights), #327 (tafsir content sync). Open: #354 (activity days), #355 (translations).
- Osman's plan (comment 6048535467): "Both branches merge to `develop` together once the device matrix and a tester week are clean." Open gates: the QF production `/v1/sync` returned 404 in the 2026-10-08 device QA; issue #323 is open.
- `develop` moved to Expo SDK 57 (#345). The next absorption is an Expo major update and the QF merge together.

## 3. Upstream design (BFF)

- The Bayaan backend builds the authorize URL and does the code→token exchange. QF tokens never reach the device. The device holds an opaque session in SecureStore (`THIS_DEVICE_ONLY`).
- Sync entities: ayah bookmarks (as QF Favorites), private notes, the Mushaf reading location, highlights (App State), and 5 settings keys plus an App State document.
- Engine: a per-account outbox with idempotency keys, a pull cursor, note conflict copies, full-jitter backoff, ETag rebase for settings. 71 test files, including migrations against databases from shipped releases.
- Fork controls: one switch (`EXPO_PUBLIC_BAYAAN_QF_SYNC_ENABLED`) and one URL (`EXPO_PUBLIC_BAYAAN_API_URL`). No public-PKCE mode, no replaceable token endpoint, no provider seam. A fork must run its own backend that implements `/v1/qf/auth/*`, `/v1/qf/sync` and `/v1/qf/settings/*`.

## 4. Feature comparison

| Area | Upstream (`feature/qf-integration`) | Qariah (`qariah-main`) |
|---|---|---|
| Sign-in | Backend-brokered; no secret on the device | Direct PKCE with a confidential client; the secret ships in the bundle (TECH_DEBT #53) |
| Refresh | On the server | On the device; no single-flight lock (H1) |
| Sign-out | Flushes the outbox, revokes the session, purges the account's rows | Clears the tokens only; no revoke; local data stays and is not scoped to an account |
| Bookmarks / highlights | Two-way | Local only (`bookmarks.ts`, `collections.ts` are dead code) |
| Notes | Two-way, outbox, conflict copies | Direct push, no retry; one-shot restore |
| Reflections (QuranReflect) | Not synced | Publish/unpublish, own-posts pull, community feed |
| Settings | 5 keys + App State, applied | Pushes favourite reciters only; the pull writes a cache that no code reads |
| Reading position | Mushaf location, two-way | Last played track, push only |
| Export / import | None | JSON + Zod |
| v1 restore | None | Yes (Qariah only) |
| Tests | 71 files | 4 files; none for `qfOAuth`, `syncQueue`, `notesSync` |

## 5. Findings in Qariah's code

The impact comes first in each row. Severity: H = High, M = Medium, L = Low.

| # | Impact | Mechanism | Where |
|---|---|---|---|
| H1 | A user can be signed out with no message after the access token expires. | Four parallel preference reads each get a 401 and each start a refresh with the same refresh token. QF rotates the token, so the losing calls get 4xx and `clearTokens()` deletes the new tokens. No single-flight lock. | `services/auth/qfOAuth.ts:244-313`, `services/userState/UserStateContext.tsx:299-310` |
| H2 | Anyone who unpacks the app can get the production QF client secret. | `EXPO_PUBLIC_QF_CLIENT_SECRET` is in the bundle. The same secret also gets `client_credentials` tokens. TECH_DEBT #53. | `services/auth/config.ts:156`, `scripts/android-archive.sh:223`, `scripts/ios-archive.sh:356` |
| H3 | A deleted QuranReflect reflection stays public and comes back; an edit makes a second public post. | Rows from the posts pull have `qfNoteId = null`, and the delete sync returns early on a null `qfNoteId`. An edit publishes a new note and post. | `services/userState/postsRestore.ts:232-242`, `services/userState/notesSync.ts:189`, `components/sheets/VerseNoteSheet.tsx:73,113-125` |
| M1 | A server error during refresh signs the user out, and Settings still says "Signed in". | Any non-2xx (also 5xx and 429) clears the tokens. `AuthContext` reads the state only at mount. | `services/auth/qfOAuth.ts:293-302`, `services/auth/AuthContext.tsx` |
| M2 | Queued writes are lost after a server-side token revoke. | The 401 retry reuses the same token, gets a second 401, and the queue marks the row as permanent. | `services/userState/qfErrors.ts:80-93`, `services/userState/syncQueue.ts:138-144` |
| M3 | Writes made offline are dropped after three app opens. | Each offline flush uses one of three attempts. The NetInfo trigger in the header comment does not exist. | `services/userState/syncQueue.ts:17,146` |
| M4 | The next account on the device sees the previous account's private notes, and gets its queued reading sessions. | Sign-out clears nothing but the tokens. The restore flags are per device, not per account. | `services/auth/AuthContext.tsx:75-84`, `services/userState/notesRestore.ts:182-184`, `services/userState/v1Restore.ts:148-151` |
| M5 | Favourite reciters do not come back after a reinstall or on a second device. | The pull writes cache tables. `getCachedPreference` and `getCachedReadingSession` have no callers. | `services/userState/UserStateContext.tsx:291-326`, `services/userState/db.ts:279,314` |
| M6 | A note edit made offline never reaches QF, and the user is not told. | Note sync is a direct call with no retry; errors log only in `__DEV__`. | `components/sheets/VerseNoteSheet.tsx:94-109,143`, `services/userState/notesSync.ts:192-196` |
| M7 | A keystore read error can block sign-in for the whole session (plausible). | `AuthContext` has no `.catch`, so the status stays `loading`. Android backup has no SecureStore exclusion. | `services/auth/AuthContext.tsx:44`, `android/app/src/main/AndroidManifest.xml:34` |
| L1 | Sentry breadcrumbs hold the full `sha256(email)` path of the public v1 bucket. | Default `xhr` breadcrumbs; no `beforeBreadcrumb`. | `app/_layout.tsx:181`, `services/userState/v1Restore.ts:96-110` |
| L2 | Two posts-sync runs at the same time can add duplicate local reflections (plausible). | `syncQfPostsToLocal` has no single-flight lock. | `services/userState/postsRestore.ts` |
| L3 | A `pending:` post id can stay after an app kill, and a later unpublish sends `DELETE /posts/pending:…`. | The placeholder is written before a publish of about 19 s; `isPendingPostId` has no callers. | `services/userState/notesSync.ts:82-84,174` |
| L4 | The refresh token stays valid after sign-out, and an iOS reinstall signs the user back in. | No revoke at Hydra; Keychain items survive an uninstall. | `services/auth/qfOAuth.ts:236` |
| L5 | An import stops the automatic v1 restore and silently drops `lastPlayed`, `recentlyPlayed` and `preferences`. | Import goes through `mergeV1IntoLocalStores`, which sets `v1RestoreDone`. No file size limit. | `services/userState/v1Restore.ts:471`, `services/userState/exportImport.ts` |
| L6 | A v1 favourite can be restored under the wrong rewayah. | `findRewayatByName` falls back to `rewayat[0]`. | `services/userState/v1Restore.ts:564-568` |
| L7 | Android sign-in can fail with no message on low-RAM devices (plausible). | Process death while the Custom Tab is open loses the in-memory verifier and state. | `services/auth/qfOAuth.ts` |
| L8 | A reading session can be sent twice, with the flush time instead of the play time. | Creates are not idempotent; the payload has no timestamp. | `services/userState/syncQueue.ts`, `services/userState/readingSessions.ts` |

**Checks that passed:** the state check, S256 PKCE, the verifier kept in memory only, SecureStore for tokens, refresh-token rotation kept, the Zod check on import, the idempotent union merge in v1 restore.

**Dead code (about 400 LOC):** `bookmarks.ts`, `collections.ts`, their dispatch in `syncQueue.ts:194-230`, `cache_bookmarks`, 7 unused wrappers in `communityReflections.ts`, `isPendingPostId`, `getQueueDepth`. TECH_DEBT #231 lists `expo-auth-session`. The `branding.auth` block and the dead flags (TECH_DEBT #229) are removed on this branch (`planning/simplify-divergence-review-2026-10-12.md`).

**Stale docs:** `DIVERGENCE_LEDGER.md:73` says "secret never used". `DIVERGENCE_LEDGER.md:86` names deleted files. `services/auth/config.ts:5-7` says no secret is used.

## 6. Absorption risk (the next upstream sync)

- `git merge-tree` of `qariah-main` with `upstream/feature/qf-integration`: 55 conflicted paths. No path conflicts in `services/auth/` or `services/userState/`. The conflicts are in the annotation layer, Settings, `app/_layout.tsx`, `AppInitializer.ts` and branding.
- **The app will crash at launch.** `config/bayaanAuth.ts` always throws when `EXPO_PUBLIC_QF_CLIENT_SECRET` is not empty, whatever the flag value. Qariah's archive scripts export that variable. Omar agreed on #320 that this one is Qariah's to fix.
- The upstream migration runs even with the flag off. It keeps `qf_note_id`/`qf_post_id` (verified on `fb04ed83`) and marks every row `owner_scope='guest'`. It has no reverse step.
- If both flows run on one QF account, each note is pushed twice.
- With the flag off, upstream's `QfAccountCard` still shows "Account sync is not enabled yet" beside Qariah's Account section.
- Content sync (#327) does not use the QF flag. A Qariah build with `EXPO_PUBLIC_BAYAAN_API_URL` set calls Bayaan's backend for tafsir unless `branding.contentApiBase` or `branding.tafsirProvider` is set.

## 7. Recommendation for Qariah's own path

The 2026-10-06 decision was "keep Qariah's flow, keep the upstream flag off". The audit adds two facts. Qariah's sync is mostly push-only with dead pulls (M5), and three defects (H1, H3, M4) need fixes on any path. Upstream's engine already covers bookmarks, highlights, settings and two-way notes.

- **Now (any path):** fix H1, H3, M1, M2 and M4 in Qariah-only code. Fix the stale ledger rows.
- **In the absorption sprint (part of the merge resolution):**
  - Stop the launch crash. Rename `EXPO_PUBLIC_QF_CLIENT_SECRET` or patch the guard, and add a `DIVERGENCE_LEDGER.md` row. The boot gate (hard-rule #5) catches the crash if this step is missed.
  - Stop the tafsir calls to Bayaan's backend. Set `branding.contentApiBase` or `branding.tafsirProvider`. Qariah's `branding.d.ts` gets these fields only from the merge, so this step cannot come earlier.
  - Do neither step before the sprint. The crash and the tafsir calls exist only after the merge, so a change before it cannot be tested and adds divergence.
- **Lead time, if you want the secret out of the bundle by then:** a QF public client or a token-exchange Worker needs QF or new infrastructure. Owner decision: the 2026-10-06 note says no QF email until then.
- **Target (owner decision):** move Qariah onto upstream's sync engine with a Qariah-run backend. This needs the `qfBffBase` seam. It removes the secret from the bundle (TECH_DEBT #53) and retires most of `services/userState/` sync code. Qariah keeps only v1 restore, export/import and reflections as additive code.

## 8. Keep Qariah's sync, or adopt Bayaan's engine? (TECH_DEBT #245)

**Recommendation: adopt Bayaan's engine, with a Qariah-run backend.** No reason to keep Qariah's engine holds for the long term. The open questions are about timing and about who runs the backend.

- **What adopting removes:** most of `services/userState/` sync, the client secret in the bundle (TECH_DEBT #53), and the defect class behind H1 and M2–M6.
- **What adopting adds:** two-way bookmarks, highlights, notes and settings; conflict copies; per-account data; 71 test files. The sync files then stop costing merge conflicts.

**Why not yet:**
- `feature/qf-integration` is not in `develop`, and it has no merge date.
- QF production `/v1/sync` returned 404 on 2026-10-08.
- `.env.example` says "Pre-live only… Keep false".

**The backend choice is the real decision:**
- **Bayaan-hosted:** the QF client is "the Bayaan app". So the QF consent screen and App State belong to Bayaan, and Bayaan's server holds Qariah users' QF tokens. Qariah also depends on Bayaan's uptime and policies.
- **Qariah-run (recommended):** a Cloudflare Worker with Qariah's own QF client. Qariah already runs Workers (the media proxy and the ops console).
  - No published contract exists for auth or sync; `contracts/` covers content only. Derive the contract from `services/auth/bayaanBffClient.ts`, `services/sync/bayaanSyncApiClient.ts`, `services/settings/bayaanSettingsApiClient.ts` and their tests.
  - Ask Osman whether he can share the contract or the backend code.
  - Either way it needs the `qfBffBase` seam (TECH_DEBT #249).

**Migration work:**
- A one-time migration maps each local `qf_note_id` to `remote_id`, with `owner_scope` set to the account. Without it, the guest-merge step pushes existing QF notes a second time.
- Favourite-reciter sync is missing upstream: the settings snapshot covers the default reciter and themes, not favourites.
- Qariah keeps v1 restore and export/import as its own code (or as RFC-022), and keeps reflections until the reflections RFC lands.

## 9. Reflections on top of Bayaan's engine: how much Qariah code survives

**Yes, it applies on top of Bayaan's engine, and it is a smaller change there than in Qariah.** Upstream already carries QF's `saveToQR` flag on notes, but it blocks it on purpose:
- `services/sync/__tests__/bayaanSyncPublicNote.test.ts`: "never projects public push receipts or authorizes outbound public notes".
- The pull keeps only validated public notes.

Publishing becomes: allow `saveToQR: true` in the codec and in the backend, and add a publish toggle. Unpublish and the community feed need backend endpoints. Bayaan cannot use a `client_credentials` token on the device without a secret, so the RFC-018 provider must call the backend.

| Qariah code | LOC | On Bayaan's engine |
|---|---|---|
| `notes.ts` publish/unpublish, `notesSync.ts` publish path | ~250 | Throw away (replaced by the outbox `saveToQR` + a backend unpublish) |
| `communityReflections.ts` SDK wrappers, `qfClientCredentials.ts` | ~400 | Throw away (a backend feed endpoint replaces them) |
| `postsRestore.ts` fetch | ~150 | Throw away (the pull already projects public notes) |
| `communityReflections.ts` `normalizeFeedEntry` → `AyahReflection` | ~100 | Reuse (this shape is RFC-018's type) |
| `postsRestore.ts` post-to-note matching, range parsing | ~120 | Reuse as logic or test cases |
| UI: publish toggle, Reflections vs Personal Notes split, pending state | ~300 in components | Reuse the UX; rewrite against upstream's annotation store |
| QF knowledge: `post.create` scope, publish needs the body, unpublish = delete the post, ~19 s publish latency, the H3 note↔post identity bug | — | Reuse in the RFC |

**Net:** about 20–25% of the code survives (shapes, matching logic, UX), and about 75% is transport that the BFF replaces. The bigger value is the knowledge, written into the RFC. Most of the work is in the private `bayaan-backend`, so the RFC is a spec for Osman's team. Write it after the #245 decision.

