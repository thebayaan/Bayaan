# Divergence audit — 2026-Q4 (run 2026-10-02)

Scheduled task `qariah-quarterly-divergence-audit`. Proposal-only: this file and the
ledger status edits are the only changes. No app code changed. Nothing went to upstream.

## Answers first

1. **Status.** `DONE`. The audit classified all 164 changed source files, found no brand
   regression, and corrected 11 stale ledger rows.
2. **What Omar must do.**
   - Decide on the upstream round-up comment in [§5](#5-upstream-pr-queue-at-thebayaanbayaan).
     The draft is below. The audit did not post it.
   - Schedule the upstream absorption (21 commits, 9 conflicting files). See §2.
   - Decide on PR [#284](https://github.com/omar-zarka/qariah-v2/pull/284) (the mini-player ✕). See §3.
3. **Where each thing is.**
   - This report: `planning/divergence-audit-2026-Q4.md` on branch `chore/divergence-audit-2026-10-02`.
   - Ledger edits: `DIVERGENCE_LEDGER.md` on the same branch (11 status cells and one audit-log entry).

## 1. Method

- Base: `qariah-main` `1960fc62` against `upstream/develop` `6cce2ddf`. Merge base `ad2434fa` (2026-07-13).
- Phase 1 did not read the ledger (Sprint 23 rule). Three read-only agents classified each
  changed file against the merge base. Each file got one class: seam consumer, multi-tenant
  candidate, generic fix, Qariah-only, orphan, or absorbed.
- Phase 3 read the ledger and compared it with the phase-1 verdicts.
- Scope: 164 modified source files (+9163/−1910). Docs, planning, scripts, `.claude/`,
  `.maestro/` and Android resource images are out of scope. There are also 647 added files,
  mostly Qariah-only directories (`services/auth`, `services/userState`, `services/diagnostics`,
  `modules/qariah-*`, assets).

## 2. Upstream absorption has stalled since 2026-07-20

**Impact: the fork is 21 upstream commits behind, and the gap now conflicts in 9 files.**

- `upstream/develop` has 21 commits that `qariah-main` does not have:
  - RFC-018 community-reflections code (Bayaan #306, merged 2026-07-20).
  - The translations download guard (Bayaan #292, merged 2026-08-03).
  - The 2.3.0 version bump.
  - The theme-picker dark-mode fix (Bayaan #318).
- `git merge-tree --write-tree` reports conflicts in these files:
  `components/mushaf/AyahCommunityReflections.tsx` (add/add),
  `components/sheets/verse-actions/CommunityReflectionsContent.tsx` (add/add),
  `components/sheets/VerseActionsSheet.tsx`, `components/screens/TranslationsContent.tsx`,
  `config/branding.{js,d.ts}`, `store/mushafSettingsStore.ts`, `package.json`, `package-lock.json`.
- The RFC-018 conflict is a type conflict, not only a text conflict:
  - Upstream: `communityReflectionsProvider?: CommunityReflectionsProvider` plus a new
    `ayahCommunityReflectionsComponent` slot.
  - Qariah: the same field name with its own `(chapterId, verseNumber, locale?) => Promise<AyahReflection[]>`
    signature on `QariahBranding`.
  - Upstream's `mushafSettingsStore` is at persist version 17 with a migration. Qariah's
    copy is at version 16 with no migration.
  - The absorption must map `AyahReflection` onto upstream's `CommunityReflection` and keep
    only one settings toggle.
- When the absorption lands, it retires the Sprint 27 reflections divergence (about 1,000
  LOC across 8 files) and the Sprint 30 `TranslationsContent` divergence.
- The weekly sync workflow found this conflict correctly, but it opens a new issue every
  week. Ten "upstream-sync needed" issues are open:
  [#282](https://github.com/omar-zarka/qariah-v2/issues/282) through
  [#519](https://github.com/omar-zarka/qariah-v2/issues/519).
  **Proposal:** close #282–#440 as duplicates of #519, and change
  `.github/workflows/upstream-sync.yml` to comment on the open issue, not open a new one.
  The audit did not make either change.
- **Proposal:** scope the absorption as the first story of the next sprint. Size it with a
  throwaway `git merge --no-commit` at kickoff (Sprint 39/40 rule). Sprint 40 rules apply:
  use a merge commit, not a squash, and cut an internal verification beta.

## 3. The fork did not do what it told upstream it would do (mini-player ✕)

**Impact: `qariah-main` still ships a close (✕) button that the fork told the maintainer it had removed.**

- On 2026-07-27, in Bayaan [#315](https://github.com/thebayaan/Bayaan/pull/315), the fork
  said it would remove its ✕ "rather than carrying a divergence here".
- The removal (`d27aa0b2`) is only on PR [#284](https://github.com/omar-zarka/qariah-v2/pull/284)
  (Sprint 43). That PR has been CONFLICTING since 2026-09-15.
- `qariah-main` still has `testID="mini-player-close"` in `components/player/v2/MiniPlayer/index.tsx`
  and `components/player/v2/FloatingPlayer/index.tsx`, plus `playerStore.stop()`.
- **Proposal:** land #284, or port `d27aa0b2` to `qariah-main` by itself. Do this before
  the maintainer re-reviews #315.

## 4. Findings by class

### 4.1 Brand-string scan

- **No regressions.** The CI job's own filter (allowlist plus comment exclusion) gives zero
  failing matches. All remaining hits are legitimate: upstream comments, `packages/bayaan-*`
  identifiers, AGPL credits, the Ahsanul Bayaan tafsir title, the RFC-015 CDN fallback, and
  upstream ops scripts.
- Problems the scan cannot catch:
  - `app/_layout.tsx:173` uses the literal `'com.qariah.app'` as the Sentry release fallback.
    It also removed upstream's `appId != null` guard. Use `branding.bundleId.android`.
  - `components/ErrorBoundary.tsx` has a user-facing "Qariah hit…" string. Use
    `branding.appName` before this goes upstream.
  - `scripts/resize-splash-images.js` lines 8 and 12 point at `ios/Bayaan/...`. That folder
    does not exist in the fork, so the script fails. The script is inherited, and upstream
    has the correct path for itself. Derive the path from `branding.appName`.
- Stale allowlist entries in `.github/workflows/branding-conformance.yml` now match nothing
  outside comments:
  `components/share/shareCardConstants.ts`, `data/reciterData.ts`, `config/featureFlags.ts`,
  `scripts/toggle-killswitch.ts`, `scripts/generate-fallback-reciters.ts`,
  `scripts/generate-icons.js`, and `data/changelog.json` (the scan reads only code files).
  **Proposal:** remove them in a later CI PR. The audit did not change CI.

### 4.2 Generic fixes that upstream also needs

Each of these fixes is in code inherited from Bayaan. The same bug is still on
`upstream/develop`. The audit spot-checked the starred items against `upstream/develop`.

| Area | Qariah files | Bug on upstream | Size |
|---|---|---|---|
| Persist-hydration guard ★ | `services/storage/hydrationGuardedStorage.ts` + 17 stores | A failed read of saved data on iOS lets zustand write defaults over real user data | ~420 |
| Audio load path ★ | `services/audio/ExpoAudioService.ts`, `services/player/utils/restoreSession.ts` (+ tests) | `isLoaded` polling freezes slow Android; `cleanup()` discards the player | ~220 + 250 tests |
| Store selectors ★ | `SurahItem`, `SurahCard`, `loved`, `ReciterBrowse`, `ReciterDownloadsList`, `SystemPlaylistDetail`, `TabletPlayerReciterColumn`, `RandomRecitationHero` | `SurahItem` subscribes to all of `queue.tracks`, so every item re-renders on a play tap | ~120 |
| Mushaf layout | `components/mushaf/constants.ts`, `main.tsx`, `qcf/QCFPage.tsx`, `skia/SkiaPage.tsx`, `QCFLayoutCacheService.ts` | #349 notch, #358 blank pages 1–2, #364 QCF ignores live metrics, #475 clipped labels | ~350 |
| Skia deferred dispose | `utils/skiaDeferredDispose.ts`, `SkiaLine`, `SkiaVerseText`, `WBWVerseView` | #458 fatal UI-thread abort on rotation | ~150 |
| ErrorBoundary ★ | `components/ErrorBoundary.tsx` | No Sentry report; bare "Sorry.. there was an error" | ~140 |
| Startup timeouts + lazy DB open | `services/AppInitializer.ts`, five `ensureReady` services | One slow DB open can hold the splash screen forever | ~150 + flags |
| Timestamp coverage ★ | `store/timestampStore.ts` | Upstream's own RFC-019 local provider never shows: the store reads `has_timestamps` | ~15 |
| Small fixes bundle | `MushafSettingsContent` (#234), `SearchView` analytics debounce, `ContinuousListView` (#55), `default-reciter.tsx`, `WhatsNewOnboarding` footer, stale `settings/*` + `account` routes, POST_NOTIFICATIONS | Various | ~150 |

### 4.3 Multi-tenant seam candidates

- **Make upstream read its own RFC-007 flags.** `upstream/develop` defines `config/featureFlags.ts`
  but has zero `isFeatureEnabled` calls. Qariah adds the gates in about 15 files (`sheets.tsx`,
  the optional `onAmbientPress` in four player files, the uploads tab, collection tiles,
  `VerseActionsSheet`, the adhkar home row). Upstream's flags are all `true`, so the change
  does nothing to Bayaan's behavior, and about 15 Qariah diffs go away.
  **Fix first:** in `adhkar/index.tsx`, `collection/uploads.tsx` and `collection/notes.tsx`,
  the `if (!isFeatureEnabled(x)) return null;` comes before the hooks. That breaks the
  rules-of-hooks lint rule.
- **Brand-name sweep.**
  - `branding.appName` in `TabletSidebar` and `WhatsNewModal` (upstream hardcodes "Bayaan").
  - `branding.appStoreId` in `utils/reviewUtils.ts` (upstream hardcodes `'6648769980'`).
  - A `urls.github` key for the settings GitHub link.
  - An env-name prefix in `withAndroidSigning.js` (`BAYAAN_` → `QARIAH_`).
  - A tab label and icon seam for `app/(tabs)/_layout.tsx`.
- **RFC-011 code.** `continueReadingHistorySize` + `MushafSessionStore` history (~80 LOC).
  Upstream accepted the RFC but has no code for it.
- **Catalog seams.** `catalog.liveUrl` and `audioStreamProxy` (already ledgered as upstream-able).

### 4.4 Orphans (unintentional drift)

- **Prettier 3.8.1 reflow** in about 15 files with an empty `git diff -w`. Examples:
  `app/(tabs)/(b.search)/_layout.tsx`, `app/(tabs)/(c.collection)/_layout.tsx`,
  `PageEdgeDecoration.tsx`, `QCFLineService.ts`, the `packages/bayaan-*` files,
  `ExploreView.tsx`, `TabletDockedPlayer.tsx`. Source: the Sprint 41 tree reflow (#167).
  Upstream files do not match upstream's own prettier config. These diffs will conflict at
  each sync and give no value. **Proposal:** ask the maintainer once if he accepts a
  format-only PR. If not, keep them (TECH_DEBT #167 already records the decision).
- **`BrowseReciters.tsx` `keyboardShouldPersistTaps`.** Qariah removed the prop because
  upstream `BrowseGrid` did not expose it. Bayaan #298 (merged 2026-07-06) now exposes it.
  Restore the prop and remove the stale comment. Ledger row updated.

### 4.5 Dead seams and flags (Qariah-side cleanup)

- Flags that nothing reads: `qfAuth`, `qfUserStateSync`, `ayahFollowAlong`.
  `qariahTranslationsRow` is redundant with `homeRowConfig`.
- Overrides equal to the upstream default: `verseNotes`, `multiTranslation`, `tafsir`,
  `sleepTimer` (all `true`), `backgroundVideoOverlay` (`false`).
- Branding fields that app code never reads: `auth.*`, `theme.defaultPrimaryColor`,
  `analytics.posthogApiKeyEnvVar`, `urls.home`. `catalogVersionEndpoint` on `QariahBranding`
  repeats the field that upstream `Branding` already has.
- **Proposal:** remove these in a sprint (it is a config change, so it needs the boot gate).

## 5. Upstream PR queue at `thebayaan/Bayaan`

Open Qariah-authored PRs: **4** (below the ~6 limit).

| PR | Opened | State | Waiting on |
|---|---|---|---|
| [#314](https://github.com/thebayaan/Bayaan/pull/314) bookmark paint | 2026-07-18 | CHANGES_REQUESTED 07-20; fixes pushed 07-24 | maintainer re-review, 70 days |
| [#315](https://github.com/thebayaan/Bayaan/pull/315) mini-player a11y + load race | 2026-07-23 | CHANGES_REQUESTED 07-26; fixes pushed 07-27 | maintainer re-review, 67 days |
| [#316](https://github.com/thebayaan/Bayaan/pull/316) SurahCard scalar selectors | 2026-07-23 | no review | maintainer, 71 days |
| [#317](https://github.com/thebayaan/Bayaan/pull/317) RFC-020 code | 2026-07-23 | no review | maintainer, 71 days |

The stalest PR is far past the 7-day threshold, so one round-up comment is in order. Post it
only with Omar's approval. Suggested place: #317 (the largest). Draft:

> Hi Osman — a single round-up so I don't ping four threads. #314 and #315 have the
> changes you asked for (pushed 07-24 and 07-27; #315 drops the ✕ as you suggested).
> #316 and #317 have not had a first look yet. No rush; tell me if any of them should be
> split or closed. I'm holding new PRs until these clear.

Proposed new upstream PRs, in priority order. Open at most two until the four above clear.

1. **[HIGH] Persist-hydration guard** — silent user-data loss on iOS; 17 stores. ~420 LOC.
2. **[HIGH] Audio load path** (event-driven load wait, `cleanup()` keeps the player, restore ownership check). ~220 LOC + tests.
3. **[HIGH] Store-selector freeze fixes** (fold into #316, or send after #316 merges). ~120 LOC.
4. **[HIGH] Skia deferred dispose** (#458 fatal crash). ~150 LOC.
5. **[MED] Mushaf layout fixes** #349/#358/#364/#475. ~350 LOC; split if the maintainer asks.
6. **[MED] `timestampStore` uses `hasSource()`** — fixes upstream's own RFC-019. ~15 LOC.
7. **[MED] Consume the RFC-007 flags upstream** (after the hooks-order fix). ~150 LOC.
8. **[MED] ErrorBoundary Sentry + retry.** ~140 LOC.
9. **[MED] Brand-name sweep** (`appName`, `appStoreId`, `urls.github`, signing env prefix). ~60 LOC.
10. **[LOW] Startup timeouts + lazy DB open.** ~150 LOC + flags.
11. **[LOW] RFC-011 history code.** ~80 LOC.
12. **[LOW] Small fixes bundle** (§4.2 last row). ~150 LOC.

Also open, not Qariah-authored: Bayaan #289 (RFC-016, maintainer) and #319 (third party).

## 6. Ledger cross-reference

- The ledger already covers most phase-1 divergences, including the hydration guard, the
  audio service, the Mushaf layout fixes, #458, AppInitializer and the flags.
- **Stale statuses corrected (11 cells):**
  - RFC-018 rows from Sprint 27 (7 rows: branding seam, store toggle, settings row,
    `VerseItem`, popup, action sheet, `AyahCommunityReflections`): "pending RFC" →
    "Upstream merged, not absorbed (Bayaan #306)".
  - `services/auth/qfClientCredentials.ts`: the RFC it waited on merged. It stays Qariah-only.
  - `TranslationsContent.tsx` download guard: Bayaan #292 merged 2026-08-03; take upstream at sync.
  - `BrowseReciters.tsx` `keyboardShouldPersistTaps`: retire at next sync (Bayaan #298).
  - QuranReflect link row: the seam is now upstream, so "❌ No" becomes "⚠️ Partial".
- **Divergences with no ledger row:** listed in the 2026-10-02 audit-log entry in
  `DIVERGENCE_LEDGER.md`.
- **Structure note:** the ledger is 1,021 lines. Most rows are sprint-log narrative (planning
  docs, scripts, ops), not code divergence. A per-file index of the ~160 changed source files
  would make the next audit faster. This is a proposal for the hygiene sweep; the audit did
  not restructure the file.

## 7. Steps that did not run

- No device boot gate: the audit changed no app code.
- No upstream comment and no upstream PR: they need Omar's approval.
- No issue closures and no workflow edits: proposal-only.
