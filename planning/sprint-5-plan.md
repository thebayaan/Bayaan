# Sprint 5 — Production readiness

**Opens:** 2026-05-04
**Estimated duration:** ~1 week (capacity buffer for QF prod-creds latency)
**Worktree:** `~/claude/qariah-v2-sprint-5`
**Branch:** `sprint-5-qariah-prod-readiness` → fast-forwards to `qariah-main` at close

## Mid-sprint pivot (2026-05-04)

S5.1 (end-to-end QA) surfaced an architectural finding: **QF user-data API is not a viable backend for Qariah's user state.** It's purpose-built for Quran.com's UI (Quran-content-typed schemas, fixed allowed keys/values for preferences, no generic key-value capacity). Sprint 4's `services/userState/` was designed against an unverified assumption that QF preferences was a generic KV store.

What S5.1 did prove (real wins, locked in):
- ✅ QF OAuth2 PKCE + confidential-client (`client_secret_basic`) auth working end-to-end on iOS prelive.
- ✅ `services/auth/config.ts` + `qfOAuth.ts` + `tokenStore.ts` patches landed.
- ✅ Token persistence with version-bumped key prefix (`qariah.auth.v2.*`) for forward-compat scope-change invalidation.
- ✅ Scope handling (bare resource names, not dotted permissions).

What S5.1 deferred:
- ❌ User-state sync end-to-end QA (the original S5.1 acceptance criteria) → **Sprint 6** once a backend decision is made.

**See `planning/adr-qariah-0003-user-state-backend.md`** — supersedes ADR-0002's "user state via QF user-data API" section. Recommends Option 2: re-target `services/userState/` to `api.v3.qariah.app` (Qariah's existing backend). Decision pending Osman + api-v3 endpoint audit.

Sprint 5 stories that don't depend on user-state sync continue as planned (S5.2, S5.3, S5.5, S5.6, S5.7).

## Goal (revised)

Lock in the QF auth wins from S5.1, swap in production-grade backing services (custom R2 domain, prod PostHog/Sentry, store listing metadata), and ship the first TestFlight build. Document the user-state-backend architectural finding clearly via ADR-0003 so Sprint 6 can pick it up cleanly. By close: Qariah v2 is one signed binary + one credential flip + one user-state-backend decision away from launch.

## Pre-flight (done at kickoff, 2026-05-04)

- ✅ `qariah-main..upstream/develop` shows two upstream commits (`309d410`, `e927bff` — RFC-003 CI test gate + `@bayaan/test-utils` package). Files affected are workflow-only (`.github/workflows/test.yml`) + a new `packages/bayaan-test-utils/` workspace + 7-line `package.json` script addition. **No conflict surface with Qariah divergences.** Will land via the next weekly `qariah-upstream-sync` cron run; not blocking Sprint 5 scope.
- ✅ Divergence ledger reviewed — no blocking rows for Sprint 5 scope. The two ledger items that this sprint will retire (`scheme: [..., 'com.qariah.app']` secondary URL scheme; "Drop `android/app/src/main/play/` + `sentry.properties`") are explicitly tagged for Sprint 5 close.
- ✅ Sprint 4 worktrees (sprint-3, sprint-4) removed from disk; canonical `~/claude/qariah-v2` synced to `4daf11a`; Sprint 5 worktree at `~/claude/qariah-v2-sprint-5`.
- ✅ `npm install` cold-start ran clean. `postinstall`'s `bootstrap-android-local-properties.js` (Sprint 4 carry-over) auto-wrote `android/local.properties` — confirmed working on a fresh worktree.
- ✅ `services/auth/config.ts` already supports prelive vs. production via `EXPO_PUBLIC_QF_ENV` env var. Default is prelive. Default `clientId` is the public dev client `184475da-e69c-460b-97f1-843c2fc86d26` — **the same client_id quran-core (archived) used end-to-end on prelive** ("Pre-prod auth confirmed 2026-03-29 — 2 chapters returned" per quran-core's `Qariah-Dev-Plan.md`). This unblocks S5.1 (end-to-end OAuth + user-data API QA on prelive) **without waiting on a QF email response**.
- ⚠️ `.env.local` did NOT survive worktree removal (it's gitignored; lived in `~/claude/qariah-v2-sprint-4`). Values needed for S5.2 (CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET, QARIAH_API_TOKEN) must be re-supplied from the Cloudflare dashboard / 1Password before any catalog re-verification or migration script. **Boot-gate (S5.7) does not need .env.local** — the app uses the bundled catalog + the public dev QF client id, both wired into source.

### Reused-from-quran-core decision

The user requested "reuse the QF prod creds from quran-core." Audit finding (this kickoff):

| Credential | Where in archive | Status |
|---|---|---|
| `QF_CLIENT_ID` (pre-prod) | `~/claude/quran-core-archived-sprint-10/apps/qariah/.env.defaults` → `184475da-e69c-460b-97f1-843c2fc86d26` | **Already in use by qariah-v2** as the default in `services/auth/config.ts`. No action needed. |
| `QF_CLIENT_SECRET` (pre-prod) | `apps/qariah/.env.secrets` → `zKbH...` | Not used by Qariah v2 (PKCE-only public client). Available if we ever want to switch to confidential-client auth — not required for Sprint 5. |
| `QF_CLIENT_ID` (prod) | `apps/qariah/.env.production` → **placeholder** `YOUR_PROD_CLIENT_ID` | **Does not exist anywhere.** quran-core never went to prod; the .env.production was never filled in. |
| `QF_CLIENT_SECRET` (prod) | (same — placeholder) | **Does not exist.** |

**Implication:** "reuse the QF prod creds from quran-core" is impossible because there are no prod creds in quran-core. But the **pre-prod creds are already what qariah-v2 uses by default** — so end-to-end QA against prelive (S5.1) needs zero new credential work. The prod-creds email (S5.4) becomes a parallel critical-path item, but it is no longer a blocker for Sprint 5 demonstrable progress.

## Stories

### S5.1 — End-to-end OAuth + user-data API QA on prelive  ✅ PARTIALLY COMPLETE / 🅿️ Concept-mapping deferred to Sprint 6

**Original goal:** Validate the Sprint 4-built `services/userState/` plumbing against a real QF prelive user — first end-to-end OAuth → token → API → cache → resync round-trip.

**Completed during this story (2026-05-04):**
- ✅ Cold install on iOS sim → onboarding → "Sign in with QF" → QF Hydra prompts → user signs in → app receives callback → `tokenStore` writes tokens → `<UserStateProvider>` mounts → DB ready.
- ✅ Discovered + fixed three auth bugs (committed as `fix(sprint-5): QF confidential-client auth + corrected scopes`):
  1. QF dev OAuth client `184475da-...` is **confidential**, not public — requires `client_secret`. Pure PKCE returns 401 `invalid_client`. Patched `qfOAuth.ts` to send HTTP Basic auth (`client_secret_basic` per token_endpoint_auth_method).
  2. Sprint 4's scope list omitted `preference` entirely → 403 on every `/preferences/*` call. Patched `services/auth/config.ts` to use bare resource-name scopes per QF user-APIs quickstart, not the dotted permission names from the scopes reference page.
  3. iOS Keychain entries persist across app uninstall on simulator — bumped `tokenStore.ts` key prefix to `qariah.auth.v2.*` to invalidate stale-scope tokens on scope changes.
- ✅ Reused QF prelive `client_secret` from quran-core archive (`apps/qariah/.env.secrets`) — same `184475da-...` + secret pair. Stored in gitignored `.env.local` as `EXPO_PUBLIC_QF_CLIENT_SECRET`.

**Deferred to Sprint 6 (architectural finding — see `planning/adr-qariah-0003-user-state-backend.md`):**
- QF user-data API is **schema-strict** and **Quran-content-typed**, not a generic key-value backend. Sprint 4's design (`qariah:favoriteReciterIds` etc. as preference keys) is invalid: QF preferences accepts only fixed groups (`tafsirs`, `audio`, `theme`, `quranReaderStyles`, ...) with fixed allowed keys per group. Bookmarks are Quran positions, collections only have a name field.
- Mapping audit: only `theme` maps cleanly; reciter/rewayah/favorites/reciter-specific-progress have NO QF fit because Qariah's reciters aren't in QF's catalog and the qira'at concept doesn't exist in QF.
- ADR-0003 recommends Option 2: re-target `services/userState/` to `api.v3.qariah.app` (Qariah's existing backend). Sprint 4's cache + sync queue + bus all stay; only the HTTP wire format changes.

**Other findings logged for retro:**
- `expo-dev-client` intercepts `com.qariah.app:/quranoauth2redirect` deep-link callbacks on Android (DevLauncherActivity NPE on `Set.addAll(null)`). Won't affect release builds (no DevLauncherActivity). Documented as a Sprint 5 lesson; no fix needed.
- `branding.liveUrl = qariahaudio.s3.wasabisys.com/catalog/catalog-v1.json` returns 403 — Wasabi access removed during Sprint 2 R2 migration. App falls back to bundled catalog (works fine). Folded into S5.2 below.

**Files touched (committed):**
- `services/auth/config.ts` — clientSecret support + corrected scopes.
- `services/auth/qfOAuth.ts` — HTTP Basic auth for confidential client.
- `services/auth/tokenStore.ts` — bumped key prefix to `qariah.auth.v2.*`.

**Estimate:** Original 1.5 days; spent ~3h on the auth fixes + investigation; user-state-sync QA → Sprint 6.

### S5.2 — R2 custom domain swap (`qariah-storage.xyz`) + drop stale Wasabi liveUrl

**Goal:** Replace `pub-7672860e80264854b543f2298b587464.r2.dev` with `qariah-storage.xyz` across `assets/data/catalog.json`. This is a launch-readiness item — the public R2 dev URL is fine for testing but not for an App Store listing. Also drops the stale `qariahaudio.s3.wasabisys.com/catalog/catalog-v1.json` liveUrl (S5.1 finding — Wasabi 403 since the Sprint 2 R2 migration; app falls back to bundled catalog correctly but the warning is noise).

**Acceptance criteria:**
- `qariah-storage.xyz` is on Cloudflare nameservers (manual DNS step — domain must be Cloudflare-managed).
- R2 bucket → Settings → Custom Domains → Connect Domain → `qariah-storage.xyz`. Wait for "Status: Active".
- Run a sed substitution on `assets/data/catalog.json` to swap server URLs.
- Re-run `scripts/verify-catalog-urls.ts` (now with default magic-byte sniffing — Sprint 4 stretch). Expect 245/245 passes including format sniff. Capture the run as evidence in retro.
- Manual playback test: 1 surah from each of the 4 reciters streams cleanly on iOS device with the new URLs.
- DIVERGENCE_LEDGER row updated: catalog server URL switched from `pub-7672860e...r2.dev` → `qariah-storage.xyz`.

**Files touched:**
- `assets/data/catalog.json` (sed-substitution; mass URL update).
- `DIVERGENCE_LEDGER.md` (update the existing catalog row's "Reason"/"Status" cell).

**Pre-flight before this story can land:**
- `.env.local` reconstructed with `CF_ACCT_ID`, `CF_ACCESS_ID`, `CF_SECRET_KEY`, `CF_BUCKET` from Cloudflare dash so `verify-catalog-urls.ts` can run.
- Domain on Cloudflare nameservers (manual DNS step at the registrar).

**Risks:**
- Custom domain DNS propagation delay (typically <30 min on Cloudflare; up to 24h worst case).
- If the registrar can't move nameservers quickly, this story slips into Sprint 6. Surface to user same-day if blocked.
- A magic-byte-sniff regression here would be a serious red flag (means R2 contents drifted since Sprint 3 fix). Unlikely but worth documenting.

**Estimate:** 0.5 day (15 min config + DNS wait + ~5 min verify-catalog-urls.ts + 10 min playback test).

### S5.3 — PostHog production API key + Sentry source-map upload

**Goal:** Move from PostHog dev project to prod project; restore Sentry source-map upload (was dropped during the original `expo prebuild --clean` per Sprint 0 ledger).

**Acceptance criteria:**
- New PostHog project created (or existing prod project's API key obtained). `EXPO_PUBLIC_POSTHOG_API_KEY` set in `.env.local` and (separately, for CI/EAS) in `eas.json` env.
- `sentry.properties` re-added to repo root with the production Sentry DSN + auth token. **Tracking decision:** Sentry's `sentry.properties` historically holds a build-time auth token; if the convention is still to gitignore it, document the gitignored values inside `.env.local.example` instead. Revisit during the story.
- `npm run android` / `npm run ios` produce a build that uploads source-maps to Sentry on release config (verify via Sentry dash showing the new release after a build).
- DIVERGENCE_LEDGER row "Drop `android/app/src/main/play/` + `**/sentry.properties`" updated: `sentry.properties` portion is now retired (re-introduced for Qariah).

**Files touched:**
- `sentry.properties` (root) — restored.
- `.env.local` — add `EXPO_PUBLIC_POSTHOG_API_KEY=<prod>`.
- `eas.json` — add prod env override if EAS will build the binary later.
- `DIVERGENCE_LEDGER.md` — update Sprint 0 row.

**Risks:**
- `sentry.properties` may need a `SENTRY_AUTH_TOKEN` env var instead of file-based auth in expo-sentry's modern setup. Verify before committing the file. If env-only, the divergence is purely "ensure SENTRY_AUTH_TOKEN is in EAS env."
- PostHog project setup latency (small — 5 min in dash).

**Estimate:** 0.5 day (mostly latency on dashboards, not code).

### S5.4 — Email `developers@quran.com` for prod QF creds; flip when received

**Goal:** Start the credential-request email exchange ASAP (before kickoff is technically over). When prod creds arrive (could be same-week or could spill into Sprint 6), replace dev creds + drop the `com.qariah.app` secondary scheme.

**Acceptance criteria:**
- Email drafted and sent to `developers@quran.com` from `omarzarka@gmail.com`. Mention: (a) Qariah is an existing Quran Foundation partner / app; (b) v2 is the rebuild of the active production Qariah app; (c) requesting a production OAuth client_id + client_secret with redirect URI `qariah:/quranoauth2redirect` and scopes matching `services/auth/config.ts` (`openid offline_access user collection reading_session bookmark goal`).
- When creds arrive: `EXPO_PUBLIC_QF_ENV=production`, `EXPO_PUBLIC_QF_CLIENT_ID=<new>`, `EXPO_PUBLIC_QF_REDIRECT_URI=qariah:/quranoauth2redirect` set in `.env.local` (and `eas.json` env).
- `app.config.ts`: drop `OAUTH_CALLBACK_SCHEME` constant + drop the secondary entry in the `scheme` array. Top-level `scheme` becomes `[branding.scheme]` only.
- DIVERGENCE_LEDGER rows for the secondary scheme + the public dev client_id retired.
- Re-run S5.1 QA against prod — confirm sign-in + token + API round-trip on prod URLs.

**Files touched:**
- `.env.local` (and EAS env).
- `app.config.ts` (drop `OAUTH_CALLBACK_SCHEME`; drop from `scheme` array; comment cleanup).
- `services/auth/config.ts` (optionally update `DEFAULT_REDIRECT_URI` to `qariah:/...` so the app behaves correctly even without `EXPO_PUBLIC_QF_REDIRECT_URI`; keep `184475da-...` as DEFAULT_CLIENT_ID for prelive fallback).
- `DIVERGENCE_LEDGER.md` (retire the secondary-scheme row; update auth-config row).

**Risks:**
- QF email response time is the only blocker. Last contact (per Qariah-Dev-Plan.md) was Sprint 0/1 era. Reasonable expectation: 2-5 business days. **If response not received by sprint close (Day 7), keep prelive end-to-end QA as the deliverable and carry S5.4 + retest into Sprint 6.**
- Prod `client_id` will be a different UUID; if QF only issues confidential clients (with `client_secret` required, no PKCE), code change in `services/auth/qfOAuth.ts` is required. Note as a potential pivot point.

**Estimate:** 0.25 day for the email + .env.local flip when creds arrive. **Critical-path latency, not work hours.**

### S5.5 — Play Store + App Store listing metadata

**Goal:** Author Qariah-branded `android/app/src/main/play/` directory (Sprint 0 ledger drop) + author equivalent App Store listing metadata. This is launch-blocking for the first store submission.

**Acceptance criteria:**
- `android/app/src/main/play/` re-created with: `release-notes/{listings}/`, `listings/en-US/title.txt`, `short-description.txt`, `full-description.txt`, plus required graphic assets paths (icon, feature graphic, screenshots) — even if some assets are placeholder PNGs from `assets/branding/` for now.
- App Store listing metadata authored as `ios/qariah-app-store-listing.md` (or wherever it lives — pick once and document) with: Subtitle (30 char), Promotional Text (170 char), Description (4000 char), Keywords (100 char), Privacy Policy URL, Support URL, Marketing URL.
- Both reference `branding.* ` values for app name, support email, etc. — no hardcoded "Qariah" strings in code (just in the listing copy itself, which is the only legitimate place).
- DIVERGENCE_LEDGER row "Drop `android/app/src/main/play/`" partially-retired (the Play side is back); the row's Sentry portion remains tracked under S5.3.

**Files touched:**
- `android/app/src/main/play/` (new).
- `ios/qariah-app-store-listing.md` (or `planning/app-store-listing.md` — pick the convention).
- `DIVERGENCE_LEDGER.md`.

**Risks:**
- Marketing copy is a writing task more than an engineering task; budget time accordingly. If copy needs review by user, surface the draft for approval before committing.
- Screenshot assets may not exist yet — placeholder OK for now; flag for Sprint 6 polish if needed.

**Estimate:** 0.5–1 day (mostly copy authoring).

### S5.6 — First TestFlight build

**Goal:** Produce a signed `.ipa`, upload to App Store Connect, install on at least one external device via TestFlight. Validates the complete iOS build + signing + upload pipeline.

**Acceptance criteria:**
- `npm run ios:archive:upload` (or whatever script exists in `package.json`) produces a signed archive and uploads it.
- Build appears in App Store Connect → TestFlight tab as "Processing" then "Ready to Test".
- TestFlight invite sent to omarzarka@gmail.com (already an Apple ID owner) — install on a real device, launch, sign in with prelive QF or prod (whichever S5.4 has settled on by this point), play one surah.
- Upload provenance recorded in retro: build number (from `scripts/generate-version.js` commit count), version (from git tag), Sentry release ID if S5.3 source-maps are wired.

**Files touched:**
- Likely none. If `package.json` doesn't yet have an `ios:archive:upload` script, add it (Bayaan upstream may already have it).

**Risks:**
- Apple cert / provisioning profile state on this machine may be stale — first archive will likely require manual Xcode signing dance. Budget 30-60 min friction.
- App Store Connect requires the bundle id `com.qariah.app` to be registered as an App. If not yet registered (pre-Sprint 5 was sim/emu only), do that first — it's a 5-min step in App Store Connect.
- Prod QF creds (S5.4) may not be in by upload time; using prelive for the first TestFlight build is acceptable for internal QA, but real external testers should wait for prod.

**Estimate:** 1 day (build + Apple friction + dash work).

### S5.7 — Boot-gate iOS + Android + retro

**Goal:** Sprint close — both platforms launch past splash + retro written + ledger updated + post-sprint skill run.

**Acceptance criteria:**
- `npx expo export --platform ios|android` clean both platforms (Sprint 4 standing rule — pre-build smoke).
- `npm run ios` launches and reaches the home screen on iOS sim (or device); Metro logs show `[userState] DB ready`.
- `npm run android` launches and reaches the home screen on `qariah_pixel_7` emulator.
- `planning/retro-sprint-5.md` written (template + section structure as `retro-sprint-4.md`).
- Branding-conformance lint GREEN.
- `qariah-post-sprint` skill run end-to-end.

**Estimate:** 0.5 day.

## Summary of capacity (revised after S5.1 pivot)

| Story | Estimate | Status |
|---|---|---|
| S5.1 — Auth fixes (auth/config + qfOAuth + tokenStore) | 0.25 day spent | ✅ Done |
| S5.1 — User-state concept-mapping QA | (was 1.25 day) | 🅿️ Deferred to Sprint 6 (ADR-0003) |
| S5.2 — R2 custom domain + drop stale Wasabi liveUrl | 0.5 day | Pending |
| S5.3 — PostHog + Sentry prod | 0.5 day | Pending |
| S5.4 — Prod QF creds email + flip | 0.25 day work + N days latency | Pending |
| S5.5 — Listing metadata | 0.5–1 day | Pending |
| S5.6 — First TestFlight | 1 day | Pending |
| S5.7 — Boot-gate + retro | 0.5 day | Pending |
| **Total remaining work hours** | **~3.5 days** | |
| **Total wall-time (incl. QF email latency)** | **~5–6 days** | |

## Divergence-ledger impact

| Row to retire | Sprint of origin | When |
|---|---|---|
| `app.config.ts` secondary `com.qariah.app` URL scheme | 2 | S5.4 (when prod creds arrive) |
| Drop `android/app/src/main/play/` (Play side) | 0 | S5.5 |
| Drop `**/sentry.properties` (Sentry side) | 0 | S5.3 |
| Public dev client_id `184475da-...` as default | 0 (committed); 2 (formalized in `services/auth/config.ts`) | S5.4 |

| Row to add | Notes |
|---|---|
| `android/app/src/main/play/` (Qariah-authored) | ❌ Not upstream-able — fork-specific listing. |
| `ios/qariah-app-store-listing.md` | ❌ Not upstream-able — fork-specific listing. |
| `sentry.properties` (Qariah-owned) | ❌ Not upstream-able — Qariah's own Sentry project. |

## Risks / pivot triggers

1. **QF prod creds email response > 5 days.** Carry S5.4 into Sprint 6; ship Sprint 5 close on prelive only. The user's request to "reuse from quran-core" already implicitly accepts a prelive-first path because that's what's available.
2. **R2 custom domain DNS not on Cloudflare nameservers.** S5.2 slips into Sprint 6 if domain isn't ready. Sprint 5 still closes on the existing `pub-7672860e...r2.dev` URL.
3. **Apple signing / cert issues.** If first archive can't sign cleanly, S5.6 slips. Sprint 5 still closes on a clean prelive QA + listing metadata as the demonstrable deliverables.
4. **Prelive QA exposes a `services/userState/` bug.** Same playbook as Sprint 3: pivot, fix, re-test, document. Sprint 5 capacity has 1.5 day buffer for this.

## Standing rules carrying into Sprint 5

(All 14 from the HANDOFF.md "Standing rules" section. The Sprint 4 additions in particular: `npx expo export` pre-build, verify-storage-key-claims, `// @ai Qariah-only` markers on upstream seams, day-one schema versioning.)

Two new disciplines to consider adopting **during** Sprint 5:
- **No `cat` of an `.env.local` with secrets.** Use `wc -l` + `sed -E 's/(=.{4}).+/=\1<...>/'` — already on the standing-rules list, but Sprint 5 will exercise it heavily (lots of cred handling).
- **Surface email-response latency proactively.** S5.4's wall-clock is the gating constraint for the whole sprint's "prod" definition. Update the user on response status by Day 3.

## Reference docs

- `~/claude/qariah-v2-sprint-5/planning/retro-sprint-4.md` — what shipped, what was hard, lessons.
- `~/claude/qariah-v2-sprint-5/HANDOFF.md` — the most recent handoff (Sprint 4 close → Sprint 5 kickoff).
- `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md` — QF API endpoint reference.
- `~/claude/quran-core-archived-sprint-10/Qariah-Dev-Plan.md` — historical reference for the QF integration work.
- `~/claude/quran-core-archived-sprint-10/apps/qariah/.env.example` — pre-prod / prod env-var convention.
