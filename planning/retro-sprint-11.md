# Sprint 11 Retro — 2026-05-13

User-data migration from old Qariah (v1 Flutter at api.qariah.app) to new Qariah (v2 RN+Bayaan-fork). Kickoff 2026-05-11 via `qariah-sprint-kickoff` skill; close 2026-05-13. Worktree at `~/claude/qariah-v2-sprint-11`.

## Headline

**1,573 v1 users now have an automatic restore path on first QF sign-in to v2.** The full sprint shipped D1 (offline migration + client-side restore) as planned, plus a pre-emptive Option α index for the future D2 Worker. Two non-obvious findings reshaped the sprint at the 50%-done mark.

Net effect:
- Migration extractor authored + run against prod read-only MongoDB → 1,573 canonical `QariahUserStateV1` JSONs uploaded to a public R2 bucket (one per email-hash + one per legacy `_id`).
- Sign-in re-enabled in onboarding + Settings (Sprint 5 had hidden it in Option-A mode).
- After QF sign-in, `services/userState/v1Restore.ts` fetches the user's R2 JSON, validates against the canonical Zod schema, and offers a Restore via bottom-sheet modal.
- Settings → Your Data adds Export (JSON share-sheet) and Import (document picker → schema-validate → merge) — the concierge path for 7 social-auth users + a generic backup tool for all users.

## What shipped

### S11.0 — Worktree + upstream sync

`qariah-main` had only one new upstream commit since Sprint 10 close. Sprint-11 branch created off `qariah-main`. Merged `upstream/develop` cleanly (one formatting conflict in `components/browse/BrowseReciterCard.tsx`). `tsc --noEmit` green; `expo export --platform ios` green. Boot-gate iOS sim verified at sprint open.

### S11.1 — Offline v1 → R2 migration extractor (`dab5c6e` + `fe594ac` + `47b2054`)

`scripts/extract-v1-migration.ts` (~565 LOC): READ-ONLY MongoDB connection (`readPreference: secondaryPreferred`), grouped users by normalized email, transformed v1 polymorphic Favourite documents to the canonical `QariahUserStateV1` shape, validated each output against Zod, uploaded to R2 keyed by `sha256(normalize(email))`. Idempotent (HEAD-then-skip; `--force` to re-write).

Critical discoveries during dry-runs:
- **SurahEntity favorites use `data.index`** (1–114) + `data.title`, not `data.no` / `data.surah_no` — first dry-run showed 100% surah-miss until corrected.
- **MongoDB `suwars` collection (114 docs)** holds the exact v1 surah spellings — using it as the primary surah-name map (with v2's `data/surahData.ts` as fallback) cleared all 1,356 nullSurahNumDropped recitations.
- **`f.created_at` doesn't read through Mongoose cleanly** — added `ObjectId.getTimestamp()` as the addedAt fallback so favorites without explicit timestamps still serialize.

Final manifest: **1,573 users processed, 1,573 uploaded, 118 Apple privaterelay emails in active set, 0 email collisions, 0 surah misses, 0 dropped recitations.** Only 4 reciters can't be mapped to v2 slugs (Hayrunnisa Yengilmes / Ameera Al-Mutawakil / Maryam from Elgo Academy / Elizaveta Mikhailovna Skulskaia — all `is_featured: false` in api-v3) — 333 favorites carry `slug: null` and are skipped at restore time with a one-line note in the modal.

Mid-sprint addition: extractor also writes a secondary `migrations/v1/by-legacy-id/{userId}.json` mirror key for every legacy User._id. Supports a future Cloudflare Worker (D2 Option α) for email-OTP-verified lookup. Doubles the put-count but adds ~2 min to the run.

### S11.2 — api-v2 + provider audit (the big pivot)

While resolving open question OQ-2 ("does api-v2 have forgot-password?"), I dug into the archived api-v2 controllers in `~/claude/quran-core-archived-sprint-10/api-v2/apps/app/src/modules/auth/`. **api-v2 has no password endpoints at all.** Identity is `(social_media_type, social_media_open_id)` keyed by social provider sub. The `/auth/local/quran` endpoint is QF OAuth code exchange returning a Qariah JWT; `/auth/local/social` accepts Apple/Google/Facebook/TikTok ID tokens.

Owner-confirmed sanity check before continuing: ran a read-only MongoDB query against the 1,573 active set:
- **1,566 QF (99.6%)** — already supported via existing `services/auth/qfOAuth.ts` code path.
- **3 Apple + 3 Google + 1 FB = 7 users (0.4%)** — would each need their own provider SDK for auto-restore.

The 118 `@privaterelay.appleid.com` emails turned out to be QF-with-hide-my-email users — they restore automatically because QF's `/userinfo` returns the same relay email key on each sign-in. **Apple-relay tail is a non-issue.**

Implications:
- Drop entire email/password design from the Sprint 11 flow doc (it was based on an incorrect mental model).
- Drop the planned `SignInForm` shared component, `qariahApiAuth.ts` module, and `forgot-password` link entirely.
- The 7 non-QF users go to concierge — captured in `planning/sprint-11-concierge-list.md` + `scripts/sprint11-concierge-query.ts`. Owner confirmed 6 of the 7 are internal test accounts; only Marylin Prince is a real user, outreach deferred.

This pivot shrank Sprint 11's scope by 30–40% while making the architecture meaningfully cleaner: sign-in is the existing QF PKCE flow + a tiny `/userinfo` Bearer call to get the email; the rest is the migration restore.

### S11.3 — v1Restore + V1RestoreModal (Phase A, `7202467`)

`services/userState/qfUserInfo.ts` — `GET {authBaseUrl}/userinfo` with `Authorization: Bearer <qf-access-token>`. Returns `{email, first_name, last_name, sub}`. Default OAuth scope set doesn't include `email` so id_token doesn't carry it; the explicit /userinfo call is the cheapest reliable path.

`services/userState/v1Restore.ts` — orchestrates: hash email via `expo-crypto.digestStringAsync`, fetch from `pub-df67a0b98f1544aa8e8ba5530478dbd4.r2.dev/migrations/v1/{hash}.json`, validate against `QariahUserStateV1Schema`, return a typed `RestoreCheckResult` discriminated union. `mergeV1IntoLocalStores()` unions reciter favorites into `useFavoriteRecitersStore` (slug → catalog lookup → `addFavoriteReciter`), recitations into `useLovedStore` (slug + surahNumber + rewayah-name → `toggleLoved`), and plain surah favorites into a sidecar `@qariah:v1FavoriteSurahs` AsyncStorage key (no v2 UI yet — preserve the data for a future sprint).

`components/auth/V1RestoreModal.tsx` — bottom-sheet (`@gorhom/bottom-sheet` via the existing `BottomSheetModal` primitive). Body copy describes counts, primary "Restore favorites" button, secondary "Skip for now" link. Empty-state variant for the "found-account-no-favorites" case. Sentry capture on schema-validation failures; silent skip on network errors (retry available from Settings).

`services/userState/UserStateContext.tsx` — added `runV1RestoreCheck()` callback called after the existing migration shim. Result stored in component state; `V1RestoreModal` rendered as a sibling of `children` so it's available on any screen post-sign-in. Also exposes `retryV1Restore()` for Settings → Your Data.

### S11.4 — Re-enable sign-in (Phase B + C, `aa17baa` + `403aa7b`)

Phase B: one-line flip in `app/onboarding/index.tsx` to push to `/onboarding/sign-in` instead of `/onboarding/done`. Sprint 5's Option-A pivot had hidden the route by hardcoding the bypass; Sprint 11 reverses it. The existing onboarding sign-in screen is fully wired to `useAuth().signIn()` already.

Phase C: Settings Account section at top of Settings tab. Signed-out shows a single "Sign in to Qariah" row (push to `/(d.settings)/sign-in`). Signed-in shows the user's email (fetched best-effort from QF `/userinfo`), "Your data" → push to `/(d.settings)/data`, and "Sign out" → opens `SignOutConfirmModal`.

`app/(tabs)/(d.settings)/sign-in.tsx` — Settings-context sign-in wrapping the same `useAuth().signIn()` call. Success pops back to Settings; cancel pops back. Per OQ-3 = push-route (not modal).

`components/auth/SignOutConfirmModal.tsx` — bottom-sheet that explicitly tells the user their data stays on the device (soft sign-out policy from the flow design).

### S11.5 — Settings → Your Data (Phase D, `0e7a832`)

`services/userState/exportImport.ts`:
- `buildExportState()` — snapshots local stores into a `QariahUserStateV1` payload with `source='v2-export'`. Pulls from `useFavoriteRecitersStore`, `useLovedStore`, `useRecentlyPlayedStore`, the `@qariah:v1FavoriteSurahs` sidecar, and the catalog (for slug + rewayah-name lookup).
- `exportAndShare()` — writes to cache dir + opens `Sharing.shareAsync()` system share sheet.
- `pickAndValidateImport()` — `DocumentPicker.getDocumentAsync()`, reads, parses, validates. Returns typed `ImportPickResult` discriminated union.
- `commitImport()` — reuses `mergeV1IntoLocalStores` from `v1Restore.ts` (same union merge).

`components/auth/ImportConfirmModal.tsx` — bottom-sheet showing counts + export-date + source label ("original Qariah app" / "a Qariah export"). Inline progress spinner while merging.

`app/(tabs)/(d.settings)/data.tsx` — three rows in a single screen:
- Export my data → `exportAndShare()`.
- Import from file → `pickAndValidateImport()` → `ImportConfirmModal` → `commitImport()`.
- Restore from Qariah v1 account → only shown when `status === 'authenticated' && @qariah:v1RestoreDone` is unset → calls `retryV1Restore()` exposed by `UserStateContext`.

This is the concierge fulfillment path for the 7 non-QF users + a generic backup tool for all users + a recovery path if the one-shot R2 restore failed silently on a network blip.

## Boot-gate (Phase F)

- `tsc --noEmit` ✅ clean on the entire project (verified after every phase commit + at sprint close).
- `expo export --platform ios` ✅ green.
- `expo export --platform android` ✅ green.
- Branding-conformance lint ✅ no hardcoded brand strings outside allowlist.
- Device boot — owner-deferred to post-close real-device walkthrough.

## What I learned

**1. Verify the auth model before scoping the auth UI.** I lost ~15 minutes to a wrong mental model (email/password + forgot-password link). Reading the api-v2 NestJS controller dropped that entire UI surface from the sprint. The "check api-v2 for forgot-password" question should have been "what's api-v2's identity model" from the start.

**2. The right hash key is `sha256(normalize(email))`.** Not the user's `_id`, not the QF `sub` — the email. QF returns it consistently across re-sign-ins (including the relay-email cohort). The mirror `by-legacy-id/` keys are a future-D2 belt-and-braces — for D1 the email-hash path alone works for 99.6% of users.

**3. The local stores are zustand persisted via AsyncStorage.** That made the export-side trivial (just call `useFavoriteRecitersStore.getState().getFavoriteReciters()` and serialize). It also made the import-side simple (use the same `addFavoriteReciter()` /`toggleLoved()` methods the UI already calls). No new sync infrastructure — Sprint 11 added zero server-side calls beyond `/userinfo`.

**4. Defer surah favorites with a sidecar key, don't add a new store.** There's no v2 UI for surah-only favorites. I considered adding a `useFavoriteSurahsStore`, but a `@qariah:v1FavoriteSurahs` AsyncStorage sidecar key preserves the data with zero churn. Future sprint can move it into a proper store when the UI lands.

## Standing rules (new)

- **Read the actual API surface before writing client code.** I was about to write a full email/password form before realizing api-v2 has no passwords. This was avoidable. For any new server integration, the first step is reading the controller / route handler — not assuming.

- **`expo-crypto.digestStringAsync` returns a Promise.** Standard SHA-256 in Node is sync; expo-crypto's RN implementation routes through the native bridge and is async. Watch the lint when reusing Node-era hash patterns in RN code.

- **Use the sidecar AsyncStorage key pattern (`@qariah:v1*`) for data with no UI.** Keeps the data round-trippable on export/import without forcing premature UI investment. The key gets exported with the rest of the state; future UI work picks it up without re-running migration.

## Deferred to Sprint 12

- **D2 Cloudflare Worker** — the planned fast-follow that adds server-side sync of preferences + last-played, replacing the D1 "local-only after first sign-in" stance. Validates Qariah JWT via `JWT_SECRET` from `.env.db`. ETag-based OCC. Will also implement Option α (email-OTP lookup) for the social-auth tail.
- **Bio CSV ingestion** (was already deferred from Sprint 10).
- **Phone screenshots** for App Store + Play Store listings.
- **TECH_DEBT #43 real fix** (SurahNameV4 typeface race).
- **TECH_DEBT #35 finish** (remaining 39 ESLint findings → flip rule to `'error'`).
- **Marylin Prince outreach** when team is ready (template + R2 URL in `planning/sprint-11-concierge-list.md`).

## PRs landed

All on `sprint-11-qariah-user-data-migration` branch, to be merged into `qariah-main` at sprint close.

| Commit | Phase | Title |
|---|---|---|
| `dab5c6e` | S11.0 | plan + investigation + env scaffolding |
| `fe594ac` | S11.1 | offline v1 user-data migration extractor + verifier |
| `47b2054` | S11.1+ | extractor writes by-legacy-id/{userId}.json mirror keys |
| `e614d41` | S11.0 | E2E sign-in + V1 restore flow design |
| `e15d022` | S11.0 | concierge list for 7 non-QF social-auth users + query script |
| `7202467` | A | v1 R2 restore — fetch, validate, merge into local stores |
| `aa17baa` | B | re-enable onboarding sign-in route |
| `403aa7b` | C | Settings Account section + Settings sign-in + sign-out modal |
| `0e7a832` | D | Settings → Your Data — export, import, restore retry |
