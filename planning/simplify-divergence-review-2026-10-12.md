# `/simplify` review of the fork divergence (Bayaan → Qariah)

**Date:** 2026-10-12 · **Scope:** `git diff upstream/develop...qariah-main` (merge base `ad2434fa`, 2026-07-13) · **Base:** `qariah-main` `1dde478f`
**Method:** four read-only review agents (reuse, simplification, efficiency, altitude), then fixes applied on branch `claude/qariah-signin-audit-8bdb7e` (uncommitted).
**Rule used:** a fix must stay in Qariah-only code, revert an inherited file toward upstream, or move an override into a seam (`planning/simplify-analysis-2026-07-18.md`). No in-place cleanup of inherited code.

## 1. Verdict: right in principle, leaking in practice

**What works:**
- The 175 Qariah-only files are additive and cheap.
- The value seams cost 5 lines or fewer each: `homeRowConfig` order, `listenTabTopComponent`, `timestampLocalProvider`, `initialPlayerVerseKey`, `continueReadingHistorySize`, `catalogVersionEndpoint`.

**What leaks:**
- **Three Qariah concerns have no seam:** observability (Sentry options, boot telemetry), analytics events, and QF sync. They put about 4,800 lines into the upstream files that change most: `app/_layout.tsx`, `services/AppInitializer.ts`, `services/analytics/*`, `VerseActionsSheet.tsx`, `playerStore.ts`.
- **Two seams are at the wrong depth:**
  - `homeRowConfig` controls row order, not row content. So `RecitersView.tsx` still carries the Qariah rows and 7 `qariah*Row` flags.
  - `branding.catalog` and `setCatalogProvider()` exist, but nothing reads them. Qariah wires its catalog URL into the inherited `dataService.ts`.
- **Fixes to inherited code have no path upstream:** about 2,000 lines. Upstream PRs #314–#317 have waited 67–81 days.

**Why the surface grew from 135 to 182 files since July:**
- 24 files: the Sprint 41 prettier reflow.
- 10 files: the #329 hydration guard.
- 10 files: Mushaf and player fixes.
- 7 files: other changes.

No new product feature caused the growth.

## 2. Applied on this branch (no behaviour change)

| Change | Files | Effect |
|---|---|---|
| Revert format-only divergence. Each file's prettier 3.8.1 output equals the merge base, so the file goes back to the byte-identical upstream copy | 24 (search and collection `_layout.tsx`, `ExploreView`, `TabletDockedPlayer`, `packages/bayaan-audio/*`, 10 inherited scripts, others) | Leave the merge surface |
| Revert the S14.3 in-place lint cleanup (`9a3b521a`): props and call sites back, `react/no-unused-prop-types` back to upstream's `'warn'`, 3 `eslint-disable` comments removed | 10 components, `SearchView`, `SurahList`, `UploadsTabContent`, `Icons.tsx`, `.eslintrc.cjs` | 8 files identical to upstream |
| Remove 3 unread flags `qfAuth`, `qfUserStateSync`, `ayahFollowAlong` (TECH_DEBT #229) | `config/featureFlags.ts` | −14 lines |
| Remove 4 unread branding fields `urls.home`, `theme`, `analytics`, `auth` (the stale second copy of the OAuth scopes) | `config/branding.{js,d.ts}` | −50 lines |
| Use one slug helper for the country and translation filters (the copies had to stay identical by hand) | `BrowseReciters.tsx` → `reciterMatchesCountry` / `reciterMatchesTranslation` in `data/*Collections.ts` | −16 inherited lines |
| Fix stale ledger rows (the QF secret is used; deleted files; a sheet that never existed) and record the reverts | `DIVERGENCE_LEDGER.md`, `TECH_DEBT.md` #229 | Docs |

**Measured:**
- Modified inherited files: 182 → **150**. In the 44 touched inherited files, diverged lines went from 2,512 to 1,707 (−805).
- Trial-merge conflicts (`git merge-tree --write-tree`):

| Merge target | Before | After |
|---|---|---|
| Pass A, `8504298b` | 35 | 33 |
| Pass B, `2ad8a5ee` | 49 | 47 |
| `upstream/develop` | 83 | 78 |

**Gates:** `tsc --noEmit` clean. Jest: 47 suites, 496/496 passed. `node --test scripts/__tests__`: 404/404 passed. The CI duplicate-key check is clean. ESLint shows no new errors; the 3 errors in the touched files are already on `qariah-main`. **The boot gate (hard-rule #5) did not run: the owner skipped it on 2026-10-12.** The next sprint's Tier-2 gate covers these commits (`HANDOFF.md` carryover block). The remaining work is TECH_DEBT #243 (§3a), #246–#248 (§3c–§3d) and #245 (§3e).

## 3. Not applied: the remaining list

### 3a. Before Pass B: Qariah-only moves out of the hot files (sprint work, boot gate needed)

`app/_layout.tsx` and `services/AppInitializer.ts` conflict in Pass B, in Pass C and in `feature/qf-integration`.

1. **Observability out of `app/_layout.tsx`** (about 700 lines). Move the `Sentry.init` options and `beforeSend` to `services/diagnostics/qariahSentryOptions.ts`, and move the Qariah effects to a `<QariahRootEffects/>` component. Upstream moved boot to `services/appBoot.ts` in Pass B, so hook the Qariah boot extras onto it (`markBootStep`, `slow_init_service`, `deferMushafPreload`).
2. **Analytics events out of the inherited files** (about 520–700 lines). Put the Qariah event names and props in `services/analytics/qariahEvents.ts`. Send them through the existing `captureDiagnosticEvent` (`AnalyticsService.ts:236`). Only `setSignedIn` stays inline.
3. **`AppInitializer.ts`** (about 250 lines). Keep the 9 upstream `registerService` blocks byte-identical. Add one Qariah block that drops flagged services before `initialize()`.
4. **`ReciterProfile.tsx` stall watchdog** (about 50 lines) → `hooks/useContentReadyWatchdog.ts`. The event name changes, so update the matchers in `sentry-triage`, `posthog-triage` and `incident-knowledge`.

### 3b. Absorption policy (Passes A–C)

- Take upstream for: the remaining format-only hunks, `store/verseAnnotationsStore.ts` (upstream has the #276 fix with an accumulating `loadedSurahs`), and the reflections components (RFC-018 #306; map `AyahReflection` onto upstream's type).
- Replace `data/rewayatArabic.ts` with upstream i18n `content:rewayah.short.<id>`.
- Move Qariah copy edits ("Listen", "Mushaf", and others) to an English locale overlay (`addResourceBundle`), because upstream i18n turns them into `t()` calls.

### 3c. Upstream PRs (each one is a post to a third party, so each needs Omar's approval)

| Seam | Removes |
|---|---|
| `branding.extraHomeRows: Record<id, ComponentType>` | about 420 lines (`RecitersView` rows + 7 row flags) |
| `persistStorage(name)` helper that carries the hydration guard | 16 store edits |
| Upstream reads its own RFC-007 flags; Qariah-only flags move to `config/qariahFlags.ts` | about 330 lines in 23 files |
| Wire `branding.catalog` as the fetch source; retire `CatalogProvider` | about 150 lines in `dataService.ts` |
| Make `AnalyticsService.capture` public (1 line) | supports 3a item 2 |
| Skip the unconditional catalog refresh when `catalogVersionEndpoint` is set | one full catalog download per cold start (measure with `splash_hidden.tti_ms` first) |
| A delete hook on `verseAnnotationService` | 4 note-delete sites |
| The waiting fix PRs (hydration guard, audio load path) | part of the 2,000 lines |

### 3d. Qariah-only cleanup (no merge cost, any time)

- **Scripts:**
  - Move `gh()`, `ensureLabels` and issue create/list in `sentry-triage`, `posthog-triage` and `play-vitals-triage` to `scripts/lib/triage-common.mjs`. This also removes their `gh issue` GraphQL calls, which fail in Claude Cloud.
  - Add `lib/google-sa.mjs` for the 6–7 copies of the service-account JWT code.
  - Add Sentry and PostHog client modules for the 5 `sentry()` copies and the 4 `hogql()` copies.
  - Read the app ids from `config/branding.js`.
  - Total: about 450 lines.
- **Diagnostics:** one lazy MMKV `analyticsStore()` for 5 copies; delete the duplicate `consumeDailyBudget`; add a `captureSignal()` helper that sets `fingerprint` for about 15 Sentry call sites.
- **Sign-in screens:** one `components/auth/SignInPanel` for the two near-identical screens (about 90 lines).
- **Efficiency:**
  - Stop the native ANR watchdog in the background. It wakes 3,600 times an hour during background audio, and JS drops the events.
  - Skip the hidden "most-played" row hook.
- **Comment rule:** one `// Qariah: <reason>` line for each divergence, with the history in the ledger. Today 27% of the lines that Qariah added to inherited files are comments.

### 3e. Hold until the QF sync decision (`planning/audit-qf-signin-userdata-2026-10-12.md`)

- `services/userState` dead code: `bookmarks.ts`, `collections.ts`, the cache tables, the unread pull (4 identical `GET /preferences` calls on each signed-in cold start).
- The memory cache for tokens (pair it with the H1 single-flight refresh fix).
- Lazy open of `userState.db` for signed-out users.
- The 5 `unwrapList` copies.
- The `VerseActionsSheet` note handlers.

### Skipped, with reason

- **Unused like and comment wrappers in `communityReflections.ts`:** reference code for the reflections RFC, and a Qariah-only file with no merge cost.
- **The one-off scripts `publish-partial-at-unsuffixed-key.mjs` and `sentry-hygiene.mjs`:** TECH_DEBT #225 and `planning/sentry-triage.md` still cite them.
- **The `'com.qariah.app'` Sentry release fallback in `app/_layout.tsx`:** a change to the release name can break release-health matching.
- **The 7 `qariah*Row` flags:** fold them into the `extraHomeRows` seam (§3c) rather than edit `RecitersView` gates now.
