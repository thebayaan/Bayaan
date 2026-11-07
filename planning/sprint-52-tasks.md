# Sprint 52 — task plan

Plan: `planning/sprint-52-plan.md`. Mocks: `planning/ux/385-ipad-native/decision.md` (path A) and `mocks/`.

### Task 1: Absorb `upstream/develop` (Pass D)

**Story:** S1  ·  **Files:** the merge (137 conflicting files at kickoff), `package.json`, `package-lock.json`, `ios/`, `android/`, `DIVERGENCE_LEDGER.md`
**Change:** merge `upstream/develop` `64f675a5` with `--no-ff` into the sprint branch; resolve every conflict by the rules in the plan (keep the Qariah seams, take upstream's iPad layout); `npm ci`; regenerate native with `expo prebuild --no-clean` where the SDK change needs it and restore the Qariah native customizations; update the ledger.
**Acceptance (Tier 0):** `npx tsc --noEmit` clean; full Jest with `BAYAAN_OVERLAY_DB_DIR=bundled` green or each failure traced; `bash scripts/check-branding.sh` green; the duplicate-key check green; `node scripts/generate-version.js` gives 3.2.x (not an upstream tag).
**Functional acceptance:** `boot-gate` (Task 9 runs it on both platforms; the release build at close).
**Test cases:** every area (Expo SDK trigger); FLG; STB, PERF (new native module `modules/bayaan-keyboard`).
**Test plan:** `none` (an absorption; the full regression is the test).
**Mock:** none.
**Fork-discipline flags:** absorption merge commit (never squash); seam conflicts in `config/branding.{js,d.ts}`.

- [ ] Task 1

### Task 2: Listen tab top card and rows on iPad

**Story:** S2  ·  **Files:** `components/hero/ListenTabTopGrid.tsx`, `components/RecitersView.tsx` (Qariah rows only), `i18n/locales/{en,ar}/qariah.json` (via the review pack)
**Mock:** `planning/ux/385-ipad-native/decision.md` (path A), `mocks/listen-*.png`
**Fork-discipline flags:** divergence → `upstream-first-refactor-check` first.

- [ ] Task 2

### Task 3: Qariah profile hero keeps the country chip and bio

**Story:** S3  ·  **Mock:** `mocks/profile-*.png`

- [ ] Task 3

### Task 4: Personal Notes and Reflections in the sidebar and the Collection hub

**Story:** S4  ·  **Files:** `components/tablet/sidebarNav.ts`, the Collection hub  ·  **Mock:** `mocks/collection-*.png`

- [ ] Task 4

### Task 5: Qariah rows in the Settings split

**Story:** S5  ·  **Mock:** `mocks/settings-*.png`

- [ ] Task 5

### Task 6: Continue Reading carousel sizes from the pane

**Story:** S6  ·  **Files:** `components/hero/RecentReadingCarousel.tsx`  ·  **Mock:** none (a defect against the look)

- [ ] Task 6

### Task 7: Qariah cards and prompts as centred cards; gate the Upload row

**Story:** S7  ·  **Mock:** none (upstream's card style)

- [ ] Task 7

### Task 8: The ayah side panel

**Story:** S8  ·  **Mock:** `mocks/reader-*.png`, `mocks/mushaf-*.png`  ·  **Test plan:** `feature`  ·  **Fork-discipline flags:** new component behind a seam; `upstream-first-refactor-check` first.

- [ ] Task 8

### Task 9: Regression plan iPad cases and the Tier 2 run

**Story:** S9  ·  **Files:** `docs/operations/regression-test-plan.md`

- [ ] Task 9

Tasks 2–8 get their full task text from the merged tree after Task 1 lands: upstream's iPad code changes the files that they touch.
