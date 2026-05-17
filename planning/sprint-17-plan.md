# Sprint 17 — Plan

**Kickoff:** 2026-05-16
**Worktree:** `~/claude/qariah-v2-sprint-17`
**Branch:** `sprint-17-qariah-sdk-and-rfc-010` (from `qariah-main`)
**Descriptor (kickoff skill):** `sprint-17-qariah-sdk-and-rfc-010`

---

## Status at close (2026-05-16)

**11 of 11 in-scope stories landed**; S17.2 ships its user-data half cleanly with the auth half deferred on a hard SDK constraint (documented as TECH_DEBT #66 RESOLVED + #67 OPEN).

- ✅ S17.0a — Cherry-picked s14r5 user-feedback round 5
- ✅ S17.0b — Android `signingConfigs.debug` boot-gate fix
- ✅ S17.1 — ADR-0005 ratified (Accepted; Option 1 legacy QDC)
- ✅ S17.2 — `@quranjs/api/public` SDK migration (user-data API ✅; `qfOAuth.ts` shrink deferred — SDK's `oauth2.exchangeCode/refresh` throw `clientType !== "public"`; Qariah's prelive client is `client_secret_basic`; awaits TECH_DEBT #53 public-client registration with QF)
- ✅ S17.5 — RFC-010 upstream PR opened at [thebayaan/Bayaan#263](https://github.com/thebayaan/Bayaan/pull/263)
- ✅ S17.6 — `services/catalogVersionPoll.ts` wired into cold-start
- ✅ S17.7 — 11 dead `qariah*Row` feature flags removed (TECH_DEBT #65 closed)
- ✅ S17.8 — Elizaveta surah 114 transcoded + R2-mirrored, verified 200 (TECH_DEBT #64 closed)
- ✅ S17.9 — Country silhouettes shipped for 25 of 27 catalog countries (TECH_DEBT #60 closed)
- ✅ S17.10 — `npm run bootstrap` + worktree env diagnostic (TECH_DEBT #46 closed)
- ✅ S17.11 — SurahNameV4 typeface race retired via `useMushafFontMgr` (TECH_DEBT #43 closed)
- ⏳ Boot-gate verification + S17.12 TestFlight refresh — tracked at the end of the plan.

---

---

## Goal

Land the Sprint 14r5 user-feedback drop + ratify content-API auth + replace ~200 LOC of hand-rolled QF User API client with `@quranjs/api/public` + open RFC-010 upstream and merge its app-side polling + retire 4 long-tail tech-debt rows + refresh TestFlight & sideload APK.

## Out of scope (explicit)

- **Tier 2 from the pickup brief**: grouped Osman ping on the 6 open Bayaan PRs (#245, #251, #255, #260, #261, #262) — dropped this sprint, per user direction.
- **Qariah-side impl of Bayaan PR #262 provider seams** (was S17.4) — dropped this sprint; fires when #262 merges (which is gated on the Tier-2 ping we are not doing).
- **Ops console deploy + CF Access policy + first e2e** — user direction: "the dashboard is working fine as is. No more changes. If we hit any changes I'll let you know."
- **TECH_DEBT #53** (QF public OAuth client) — held; external coordination, will dovetail with ADR-0005 Option 3 ask when filed.
- **TECH_DEBT #56** (speculative XF) — defer.
- **TECH_DEBT #62** (apply-reciter-metadata.ts regex fragility) — defer.
- **Quarterly divergence audit** — Sprint 15 (S15.3) just ran one; not due.

---

## Stories (12, ordered for landability + parallelism)

### S17.0a — Land Sprint 14r5 unmerged commit `801ba12` onto `qariah-main`

Cherry-pick (or rebase-merge) the `qariah/s14r5-user-feedback` branch's single commit onto `sprint-17-qariah-sdk-and-rfc-010`.

**Touches** (9 files):
- `.github/workflows/branding-conformance.yml` (allowlist additions)
- `CLAUDE.md` (hard-rule-#5 reinforcement)
- `app/(tabs)/(d.settings)/credits.tsx` ("Built on Bayaan" attribution)
- `app/(tabs)/(d.settings)/default-reciter.tsx` (default-reciter overhaul + auto-migrate Maryam-Amir legacy picks)
- `config/branding.js` (`urls.github` → `github.com/Qariah`)
- `data/changelog.json` (Qariah 3.1.3 What's New entry)
- `data/onboardingPages.ts` (drop Ambient Sounds slide)
- `package-lock.json`
- `store/reciterStore.ts` (auto-migration logic)

**Acceptance:**
- `tsc --noEmit` clean.
- Branding-conformance lint green (allowlist correctly updated for the "Built on Bayaan" credit).
- Manual: Settings → Default reciter UI loads; onboarding has 1 fewer slide; Credits shows "Built on Bayaan" attribution.

### S17.0b — Land `android/app/build.gradle` debug-signingConfig fix

`buildTypes.debug.signingConfig` was pointing at `signingConfigs.release` (template default). Breaks fresh worktree boot-gate when `BAYAAN_UPLOAD_STORE_FILE` isn't set. Switch to `signingConfigs.debug`.

**Acceptance:** Fresh-worktree `npm run android` builds without `BAYAAN_UPLOAD_STORE_FILE`. Verified by S17.0a/b boot-gate step below.

### Boot-gate after S17.0a/b

Both platforms mandatory per CLAUDE.md hard-rule #5.
- `npm run ios` → splash → past splash. Stop.
- `npm run android` → splash → past splash. Stop.

### S17.1 — Ratify ADR-0005

Flip status `Proposed` → `Accepted` in [planning/adr-qariah-0005-content-api-auth.md](adr-qariah-0005-content-api-auth.md). Decision: **Option 1 (legacy QDC `api.quran.com/api/v4`)** for the RFC-009/PR-#262 Qariah-side seam impl (when it fires). Triggers for Option 2 (runtime content Worker) documented; Option 3 (QF public-client carve-out) held for external coordination (TECH_DEBT #53).

Update `memory/principle_qf_content_api_auth.md` if existing wording needs sharpening.

**Acceptance:** ADR status header is `Accepted`. Commit message references the decision in one sentence.

### S17.2 — `@quranjs/api/public` SDK migration (User APIs only)

POC verdict: viable. Apply per [sprint-17-pickup.md](handoffs/sprint-17-pickup.md) §4.

**Plan:**
1. `npm install @quranjs/api@3.2.0` (no caret, per maturity-risk pin).
2. Delete `services/userState/qfApiClient.ts` (168 LOC). Replace consumers with `sdk.auth.bookmarks.*`, `sdk.auth.collections.*`, `sdk.auth.preferences.*`, `sdk.auth.readingSessions.*`.
3. Shrink `services/auth/qfOAuth.ts` (~30%): SDK takes over the authorize-URL build + token exchange + refresh routes. Keep `expo-auth-session` for the browser launch + redirect capture, `expo-crypto` for PKCE verifier, `expo-secure-store` behind a thin `TokenStorage` adapter.
4. Keep `services/auth/config.ts` (env-keyed clientId/redirect URIs/scopes).
5. Preserve the manual auto-refresh-on-401 wrapper (SDK gap).
6. Re-export the `UserSession`/`TokenStorage` types we need (the SDK doesn't re-export them from `/public`).

**Acceptance gate:**
- iOS sim cold boot → sign-in via QF → favorites round-trip (add + remove) → verify on prelive backend.
- `tsc --noEmit` clean. Branding-conformance green.
- Net ~200 LOC reduction (target).
- DIVERGENCE_LEDGER row added for `@quranjs/api` as a Qariah-only runtime dep.

### S17.5 — Open RFC-010 PR upstream at `thebayaan/Bayaan` (combined doc+code)

File ready at [planning/rfc-010-catalog-version-endpoint.md](rfc-010-catalog-version-endpoint.md). Combined doc+code follows the RFC-007 idiom. Branch staged in `~/claude/bayaan` (not the qariah-v2 worktree).

**Plan:**
- `~/claude/bayaan`: new branch `docs/rfc-010-catalog-version-endpoint` off `develop`.
- Add `docs/rfcs/010-catalog-version-endpoint.md` (copy of the Qariah file).
- Add minimal config seam: `Branding.catalogVersionEndpoint?: string`.
- Optionally include a small `services/catalogVersionPoll.ts` (or interface-only doc) — match the doc+code shape.
- `gh pr create` against `thebayaan/Bayaan:develop`.

**Acceptance:** PR opened, CI green at Bayaan, link recorded in DIVERGENCE_LEDGER row 324.

### S17.6 — Merge `planning/staged/catalogVersionPoll.ts` into `services/`

Drop the staged file into `services/catalogVersionPoll.ts`. Qariah-only first — hard-coded to Qariah's CF endpoint via env or branding constant. Once RFC-010 lands upstream, refactor the constant lookup to consume `branding.catalogVersionEndpoint`.

Hook into `services/dataService.ts` catalog refresh path: poll the version file on cold-start + foreground; if the in-memory version drifts from server, refresh `catalog-v1.json` (or, when present, the immutable `url` from the version file).

**Acceptance:** Cold-start fires the poll; flipping a catalog version on the live R2 bucket triggers a refresh on next foreground. `tsc --noEmit` clean. DIVERGENCE_LEDGER row 325 updated to "Landed (Qariah-only; refactor pending RFC-010 acceptance)".

### S17.7 — TECH_DEBT #65: remove 10 dead `qariah*Row` feature flags

`branding.homeRowConfig.enabled` (Sprint 15 S15.1) supersedes them. One-sprint observation window per fork-discipline rule #2 is satisfied.

**Plan:**
- Identify all `qariah*Row` keys in `config/featureFlags.ts`.
- grep for any remaining reads. Should be zero.
- Delete entries; update DIVERGENCE_LEDGER + TECH_DEBT.

**Acceptance:** Flags gone; `tsc --noEmit` clean; Listen tab still renders identically (homeRowConfig.enabled is the only driver).

### S17.8 — TECH_DEBT #64: Elizaveta Skulskaia surah 114 (An-Nas) transcode + R2 mirror

api-v3 source is non-MP3. Reuse `scripts/migrate-v3-to-r2.ts`'s pipe-to-temp-file ffmpeg pattern.

**Plan:**
1. Fetch the api-v3 audio URL for Skulskaia/An-Nas.
2. ffmpeg-transcode → temp MP3.
3. Upload to R2 at the existing per-reciter prefix.
4. Rewrite the corresponding entry in `assets/data/catalog.json` + `data/reciters-fallback.json`.
5. Run `scripts/upload-catalog.mjs` + bump `DATA_VERSION` in `services/dataService.ts`.

**Acceptance:** Cold-start fetches fresh catalog; opening Skulskaia → An-Nas plays end-to-end. TECH_DEBT row closed.

### S17.9 — TECH_DEBT #60: SVG country silhouettes

Replace 2-letter monogram country badges with proper SVG silhouettes for the ~25 countries currently in `assets/data/catalog.json`.

**Plan:**
1. Audit distinct `country_code` values in the live catalog (~25 expected).
2. Source CC0 SVG paths — Wikimedia (per-country shapefile renderings), mapsicon, or Natural Earth simplified. License must be CC0 / public domain.
3. Build `components/country/CountryShape.tsx` — pure SVG renderer (react-native-svg already in tree), takes `code` + `size` props.
4. Replace the monogram badge usage sites in the Listen-tab country row + reciter profile.
5. Fallback to monogram for any country code without an SVG (defensive).

**Acceptance:** All catalog countries render their silhouette; one synthetic missing code renders the monogram fallback; sub-screen lint + boot-gate clean.

### S17.10 — TECH_DEBT #46: worktree bootstrap fix

`postinstall` doesn't fire reliably on `git worktree add`, so new worktrees ship missing `android/local.properties` + `.env.local`.

**Plan:**
- Add explicit `npm run bootstrap` script that writes `android/local.properties` from `ANDROID_SDK_ROOT` (or detects via `sdkmanager --list`).
- Improve the gradle error message to instruct contributors to run `npm run bootstrap` when `local.properties` is missing.
- Update `CONTRIBUTING-QARIAH.md` with the new bootstrap step.

**Acceptance:** `git worktree add ... && npm install && npm run bootstrap && npm run android` works end-to-end on a fresh worktree.

**Upstream candidate:** Bayaan has the same trap. If the fix is clean and Bayaan-portable, draft as `XF-NNN` doc-only RFC for upstream before opening the code PR. Otherwise file as a goodwill chore PR after Sprint 17 closes.

### S17.11 — TECH_DEBT #43: SurahNameV4 typeface load race real-fix

Drop the dual-path `useFonts` fallback in `components/.../SurahDivider.tsx`, `components/.../SkiaPage.tsx`, `components/.../ContinuousMushafView.tsx`. Replace with `useSyncExternalStore` reading directly against the already-preloaded `mushafPreloadService.fontMgr`.

Once the fallback is removed, drop the Sentry `beforeSend` substring filter that suppressed the load-race noise.

**Bayaan upstream:** same bug. Shape decision:
- If the fix is a small XF-shaped config seam → doc-only RFC first.
- If the fix is a pure refactor of three Bayaan-owned components → direct PR upstream.

**Acceptance:** No more `useFonts` calls in the three components. Sentry `beforeSend` filter removed. Mushaf renders correctly on first cold-start. iOS + Android boot-gate.

### S17.12 — TestFlight + sideload-APK refresh

Cumulative Sprint 17 changes — build number derived from commit count via `scripts/verify-version-sync.js --fix`.

**Plan:**
- iOS: `scripts/ios-archive.sh --upload` → TestFlight.
- Android: signed release APK via `eas build -p android --profile preview` (or local `./gradlew assembleRelease` if EAS is hot) → drop at `/tmp/qariah-3.1.3-NNN-s17.apk`.
- Marketing version bumps to 3.1.3 (S17.0a's What's New entry references it).

**Acceptance:** TestFlight build accepted by App Store Connect; APK plays + signs-in cleanly on a sideload-test device.

---

## Divergences planned

Cross-reference `DIVERGENCE_LEDGER.md`:

- **Row 324** (RFC-010 catalog-version-endpoint) — moves from "Drafted" → "Upstream PR opened" via S17.5.
- **Row 325** (catalogVersionPoll.ts staged) — moves from "Staged" → "Landed (Qariah-only; refactor pending RFC-010 acceptance)" via S17.6.
- **New row** for `@quranjs/api` runtime dependency (S17.2) — Qariah-only; auth code surface only.
- **Row for dead-flag cleanup** (S17.7) — net reduction; ledger row closed.
- **New row** for `services/catalogVersionPoll.ts` — Qariah-only file until RFC-010 merges upstream.
- **Country shape data** (S17.9) — Qariah-only asset directory under `assets/country-shapes/`.

## Upstream PRs planned

- **`thebayaan/Bayaan` RFC-010** (S17.5) — combined doc+code. Target: `develop`. Title: `feat: branding.catalogVersionEndpoint (RFC-010)`.
- **`thebayaan/Bayaan` SurahNameV4 typeface race fix** (S17.11) — direct PR if it's a pure refactor; otherwise XF-NNN doc-only RFC first.
- **`thebayaan/Bayaan` worktree-bootstrap fix** (S17.10) — chore PR if Bayaan-portable.

(No PRs planned for the dropped Tier-2 items.)

## Boot-gate verification plan

- After S17.0a/b: full iOS + Android boot-gate.
- After S17.2 (SDK migration): iOS sim sign-in + favorites round-trip on prelive backend (acceptance gate).
- After S17.6 (catalogVersionPoll wired): iOS sim cold-start + foreground triggers the poll path.
- After S17.9 (country shapes): full iOS + Android boot-gate (UI-heavy change).
- After S17.11 (typeface race fix): full iOS + Android boot-gate (Mushaf cold-start sensitivity).
- **Sprint close (pre-S17.12 archive):** full iOS + Android boot-gate with all S17 changes integrated.

## Pre-flight (already done in kickoff)

- ✅ `git fetch upstream && git fetch origin` — `qariah-main` 0 commits behind `upstream/develop`. No sync PR needed.
- ✅ `gh pr list --state open --repo omar-zarka/qariah-v2` — empty.
- ✅ `gh pr list --state open --author '@me' --repo thebayaan/Bayaan` — 6 PRs (#245, #251, #255, #260, #261, #262) open. **Not touched this sprint per scope decision.**
- ✅ Divergence ledger reviewed — no blockers for Sprint 17.

## Worktree

`git worktree add ~/claude/qariah-v2-sprint-17 -b sprint-17-qariah-sdk-and-rfc-010 qariah-main`

## Carry-overs from prior sprints kept open

- Sprint 14: TestFlight cadence ongoing (S17.12 picks up).
- Sprint 15: 5 of the 6 open upstream PRs (originally Sprint 15) plus #262 — **held this sprint**.
- Sprint 16: ops-console deploy + first e2e — **held this sprint** per user direction.
