# Sprint 52 — task plan

Plan: `planning/sprint-52-plan.md`. Mocks: `planning/ux/385-ipad-native/decision.md` (path A, owner reply 2026-11-07) and `mocks/`; the per-screen notes are the `NOTES` object in `planning/ux/385-ipad-native/review.src.html`.

**Rules for every task.**
- Worktree: `/Users/omarzarka/claude/qariah-v2/.claude/worktrees/angry-sanderson-965b17`, branch `sprint-52-qariah-ipad` (base `b3f69af1e`, after Pass D).
- Tablet widths come from the measured pane or the window, with upstream's helpers: `hooks/useResponsive.ts`, `utils/gridLayout.ts` (`computeShelfLayout`, `computeGridLayout`, `pageSpacing`) and the 900 pt constants that upstream already uses. Do not add a new width-class hook. Phones must not change.
- New text goes in the `qariah` i18n namespace. Add each Arabic line as a row of `planning/pass-c/arabic-review/ui-strings.csv` (Confidence `not reviewed`), then run `node scripts/i18n-qariah-from-review.mjs`. Do not type Arabic into a locale file. Never edit an upstream locale file (`i18n/locales/<lang>/<upstream namespace>.json`).
- An edit of a file that is byte-identical to upstream `64f675a5d` is a divergence: run the `upstream-first-refactor-check` skill first, prefer a seam (a prop, a `config/branding` field), and add the DIVERGENCE_LEDGER row in the same commit.
- `accessible={false}` on each container that holds controls (CLAUDE.md, "RN / UI component gotchas"). Touch targets 44 pt.
- Tier 0: `npm run typecheck`; `npx eslint --fix` on the changed files; the touched Jest suites with `BAYAAN_OVERLAY_DB_DIR=bundled`; `bash scripts/check-branding.sh`.
- No push, no amend, no `--no-verify`. One commit for each task, with the `Co-Authored-By` trailer.

### Task 1: Absorb `upstream/develop` (Pass D)

**Story:** S1. Done: merge `ced2bf25f` plus `36c3f2061`, `790639e3b`, `8956fc625`, `439681e08` on `sprint-52-pass-d`; merged into the sprint branch as `b3f69af1e`. Tier 0 green (tsc 0, Jest 558 suites, branding, duplicate keys, ESLint of Qariah files, URL leaks, script tests 1179). `generate-version.js` gives 3.2.4 (4332).

- [x] Task 1

### Task 1b: Pass D follow-ups

**Story:** S1  ·  **Files:** `planning/pass-c/arabic-review/{ui-strings,native-strings}.csv`, the generated `i18n/locales/ar/qariah.json` and native string files, `.maestro/flows/regression/player/queue-remove.yaml`, `TECH_DEBT.md`
**Change:**
1. Arabic for the strings that Pass D added with English only: the 6 new English "Qariah" strings and the about 24 new widget strings. Find them by a diff of the English and Arabic files (`qariah` namespace, `i18n/overrides/`, the widget String Catalog and Android `strings.xml`). Draft each as a review-pack row, then run `scripts/i18n-qariah-from-review.mjs` and `scripts/native-strings-from-review.mjs`.
2. `.maestro/flows/regression/player/queue-remove.yaml`: upstream's new queue has no ✕ on the current row. Remove a row that is not current (`queue-remove-1`), and assert that the queue count falls by one.
3. TECH_DEBT rows (ids from #401; renumbered to #405–#406 at the base merge): the error screen lost Qariah's Sentry event-id text (upstream `ErrorBoundary` taken); check how upstream's `UIPrefersShowingLanguageSettings` and Qariah's own iOS language code work together (a Tier 2 device check).
**Acceptance (Tier 0):** the generators run clean; the Arabic files have no key with English text from this list; `bash scripts/check-branding.sh`; `npx jest i18n` green.
**Functional acceptance:** `jest`; the Maestro flow runs at Tier 2 (queued).
**Test cases:** PLY (queue) `agent` queued for Tier 2.
**Test plan:** `fix` — the flow is the test.  ·  **Mock:** none  ·  **Fork-discipline flags:** none.

- [x] Task 1b (merged; widget resource fix `d922e0d29`)

### Task 2: Listen tab top card and rows on iPad

**Story:** S2  ·  **Files:** `components/hero/ListenTabTopGrid.tsx`, `components/RecitersView.tsx`, `components/listen/NewlyAddedRecitationsRow.tsx`, `components/cards/RecitationCard.tsx`, `i18n` (via the review pack)
**Change:**
1. `ListenTabTopGrid` (Qariah-only): measure its own width (`onLayout`). From 900 pt the title block takes 20% of the card and the three tiles sit in one row beside it; below 900 pt keep today's layout (title above the tiles). Each tile gets one caption line, cut with an ellipsis (`numberOfLines={1}`): `qariah:listenTop.reciterCount` "{{count}} qariahs", `qariah:listenTop.surahCount` "{{count}} surahs", `qariah:listenTop.shuffleCaption` "Random recitation". The counts come from the same stores that the tiles use today. Card margin follows `pageSpacing`.
2. `RecitersView.tsx` (Qariah differs already): pass `shelf` (from `getShelfSizes(paneWidth)`) to the Browse by Country, Honored, Paradise, Full Quran and Newly Added rows, as Continue Listening and Browse by Rewaya do today. The `country` branch uses `shelf.cardWidth` and keeps the 130:110 ratio. `NewlyAddedRecitationsRow` and `RecitationCard` take an optional `cardWidth`; with no prop they keep `moderateScale(120)`.
**Acceptance (Tier 0):** the rules above; an RNTL test of `ListenTabTopGrid` at width 1180 (tiles in one row beside the title, captions present, `numberOfLines` 1) and at 390 (today's layout).
**Functional acceptance:** `RNTL`; `adb-device-step` / simulator screenshots on the iPad Pro 13-inch and iPad (A16) simulators, both orientations, compared with `mocks/listen-*.png` (queued for the controller after the simulator build).
**Test cases:** LST-08 `agent`, DEV-03 `agent` (simulator), EDG-20 `agent`.
**Test plan:** `fix`.  ·  **Mock:** `planning/ux/385-ipad-native/decision.md` (path A), `mocks/listen-l11.png`, `listen-l13.png`, `listen-p11.png`, `listen-half.png`, `listen-l11-ar.png`
**Fork-discipline flags:** Qariah-only files and a Qariah-differing file; no upstream file. A ledger line under the Pass D section for the tablet sizing.

- [x] Task 2 (`d4820fb1c`, `03a444c3b`)

### Task 3: Qariah profile hero on iPad

**Story:** S3  ·  **Files:** `components/reciter-profile/components/ReciterHeader/index.tsx`, a new `components/reciter-profile/components/QariahReciterDetails.tsx`, `components/reciter-profile/components/TabletReciterHero.tsx` (upstream), `components/reciter-profile/ReciterProfile.tsx`
**Change:**
1. Move the Qariah block of `ReciterHeader` (country chip, translation chip, bio with Read more, narration line, recitations count; about lines 58–176) into `QariahReciterDetails`, and render it from `ReciterHeader` as today (phones unchanged).
2. Show it in the tablet hero under the name and the meta line. Run `upstream-first-refactor-check` first. The preferred seam: `TabletReciterHero` takes an optional `details?: React.ReactNode` prop that it renders under its meta line (a small multi-tenant change; an upstream candidate). `ReciterProfile.tsx` passes `<QariahReciterDetails …/>`.
3. A single-rewayah reciter keeps one tab on tablet; do not touch the DO NOT DROP gate (`tabs.length <= 1`).
4. The mock pins the hero as a leading column at 13-inch landscape. Do it only if it fits in `ReciterProfile.tsx` without a change of the list structure; otherwise report it as a concern, and the controller files a TECH_DEBT row.
**Acceptance (Tier 0):** the rules above; an RNTL test that the tablet hero renders the country chip and the bio for a reciter that has both; the existing `ReciterHeader` tests stay green.
**Functional acceptance:** `RNTL`; simulator screenshots against `mocks/profile-*.png` (queued).
**Test cases:** RCP-06 `agent`, DEV-03 `agent` (simulator).
**Test plan:** `fix`.  ·  **Mock:** `mocks/profile-l11.png`, `profile-l13.png`, `profile-p11.png`, `profile-half.png`, `profile-l11-long.png`, `profile-half-long.png`
**Fork-discipline flags:** divergence in an upstream file (`TabletReciterHero.tsx`) → `upstream-first-refactor-check` first; ledger row.

- [x] Task 3 (`96589c9b6`; item 4 → TECH_DEBT #403)

### Task 4: Personal Notes and Reflections in the iPad sidebar

**Story:** S4  ·  **Files:** `components/tablet/sidebarNav.ts` (upstream), `components/tablet/TabletSidebar.tsx` (Qariah differs), `components/tablet/__tests__/`
**Change:** at 900 pt and wider the sidebar Collection section keeps upstream's order (the approved mock image), with Notes split in place: Loved, Downloads, Bookmarks, Personal Notes (`collection/notes?type=personal`), Reflections (`collection/notes?type=reflection`), Playlists, Reciters (label "Qariahs" through the existing override). (Corrected at review: the first text said the phone order.) No Uploads and no Adhkar while their flags are off. Each notes item opens its own view and is the selected item while that view shows (today both views would select one "Notes" item, because `librarySectionOf` matches the route name only and `sidebarPress` drops params). Run `upstream-first-refactor-check` first. The preferred seam: a library section may carry `params`, `librarySectionOf` compares them, `sidebarPress` passes them, and the Qariah order and items come from `TabletSidebar.tsx` or `config/branding` (reuse `useQariahNoteEntries` for the labels and icons).
**Acceptance (Tier 0):** the rules above; Jest for `librarySectionOf` and `sidebarPress` with the two notes views; the existing `components/tablet/__tests__` green.
**Functional acceptance:** `jest`; simulator screenshot against `mocks/collection-l11.png` (queued).
**Test cases:** DEV-03 `agent` (simulator), the new sidebar case of Task 9.
**Test plan:** `fix`.  ·  **Mock:** `mocks/collection-l11.png`, `collection-l13.png`, `collection-p11.png`, `collection-half.png`
**Fork-discipline flags:** divergence in an upstream file → `upstream-first-refactor-check` first; ledger row.

- [x] Task 4 (`9e59fbfea`)

### Task 5: Qariah rows in the iPad Settings split

**Story:** S5  ·  **Files:** `components/settings/settingsItems.ts` (upstream), `components/settings/TabletSettingsList.tsx` (upstream), `app/(tabs)/(d.settings)/_layout.tsx` (upstream), `app/(tabs)/(d.settings)/index.tsx` (Qariah differs), `config/branding.{js,d.ts}` if a seam is the answer
**Change:** on tablets (the split at 900 pt and wider, and the pushed list at 600–899 pt) show the same Qariah rows as the phone: the Account section (`QariahAccountSection`: Sign in with Quran Foundation or the signed-in row, Your Data, Sign out), Notifications (holdout-gated, `notificationsSettingsItem.ts`), Background Playback and Lite mode (Android only, so not on iPad), the analytics switch, and Support through `openSupportEmail`. Each row opens its existing screen (`sign-in`, `data`, `notifications`) in the detail pane of the split: add them to `SETTINGS_ROUTE_NAMES` and declare their `Stack.Screen`s. In the split the list shows titles only; below 900 pt the rows keep their description. Run `upstream-first-refactor-check` first. The preferred seam: one source of sections for both lists (a `config/branding` function that takes upstream's sections and returns Qariah's), so the phone copy in `index.tsx` and the tablet list cannot drift.
**Acceptance (Tier 0):** the rules above; Jest that the tablet sections hold the Qariah rows (signed out and signed in) and that `openSettingsItem` routes each one; existing settings tests green.
**Functional acceptance:** `jest`; simulator screenshots against `mocks/settings-*.png`: open Notifications and Your Data in the split (queued).
**Test cases:** DEV-03 `agent` (simulator), AUT (sign-in row opens) `agent`, NTF (Notifications page) `agent`.
**Test plan:** `fix`.  ·  **Mock:** `mocks/settings-l11.png`, `settings-l13.png`, `settings-p11.png`, `settings-half.png`
**Fork-discipline flags:** divergence in upstream files → `upstream-first-refactor-check` first; ledger row; `config/branding` change → `config/__tests__/branding-invariants.test.ts`.

- [x] Task 5 (`07cc100ff`)

### Task 6: The Continue Reading carousel on iPad

**Story:** S6  ·  **Files:** `components/hero/RecentReadingCarousel.tsx` (Qariah-only), `components/hero/ContinueReadingHero.tsx`, `components/SurahsView.tsx`
**Change:**
1. The carousel sizes its cards from its own measured width (`onLayout`), not from `useWindowDimensions()`; today the cards overflow the pane on tablets because the sidebar is not subtracted. Keep the phone result the same (one entry: width minus 32; more: 78%).
2. On a tablet, keep upstream's row that puts `ContinueListeningHero` beside the reading card: the carousel takes the reading card's place in that row. Today the early return in `ContinueReadingHero.tsx` (lines 72–81) hides Continue Listening once there is reading history. Phones keep the early return.
**Acceptance (Tier 0):** RNTL: at a measured width of 700 the card width is derived from 700; on a tablet with history and a last-played track, both the carousel and Continue Listening render.
**Functional acceptance:** `RNTL`; simulator screenshot of the Surahs tab (queued).
**Test cases:** MSH (Continue Reading) `agent`, DEV-03 `agent` (simulator).
**Test plan:** `fix`.  ·  **Mock:** none (a defect against the look).
**Fork-discipline flags:** `ContinueReadingHero.tsx` — check whether it is upstream-identical; if so → `upstream-first-refactor-check`; ledger row.

- [x] Task 6 (merged; review fixes `7eef4f2d1`)

### Task 7: Qariah prompts as centred cards on iPad; gate the Upload row

**Story:** S7  ·  **Files:** `components/notifications/NotificationSoftPrompt.tsx`, `components/auth/QariahBottomSheetModal.tsx`, `app/onboarding/*.tsx` (all Qariah-only), `components/sheets/AddToCollectionSheet.tsx` (upstream)
**Change:**
1. On tablets, `NotificationSoftPrompt` shows a centred card of at most 560 pt (`SHEET_MAX_WIDTH`) instead of a full-width bottom card.
2. On tablets, `QariahBottomSheetModal` (used by `V1RestoreModal`, `ImportConfirmModal`, `SignOutConfirmModal`) presents as a centred card of at most 560 pt, the look of upstream's `components/layout/TabletDialog.tsx` (tap outside closes when the sheet is dismissable today). Phones keep the bottom sheet. Keep `accessible={false}` on the container.
3. Onboarding: on tablets, the content sits in a centred column of at most 560 pt.
4. `AddToCollectionSheet` shows "Upload recitation" only when `isFeatureEnabled('userUploads')`. This is upstream's own flag, so the fix is an upstream bug fix: `upstream-first-refactor-check` will say "upstream it"; land it here and list it as an upstream candidate.
**Acceptance (Tier 0):** RNTL for each of the four (tablet: maxWidth 560 and centred; phone: unchanged; Upload row hidden with the flag off).
**Functional acceptance:** `RNTL`; simulator screenshots of the soft prompt and the sign-out confirm (queued).
**Test cases:** NTF (soft prompt) `agent`, AUT (sign-out) `agent`, ONB `agent`, DEV-03 `agent` (simulator).
**Test plan:** `fix`.  ·  **Mock:** none (upstream's card style).
**Fork-discipline flags:** `AddToCollectionSheet.tsx` is upstream → `upstream-first-refactor-check`; ledger row; upstream candidate.

- [x] Task 7 (`f045ea72b`; review: Low only)

### Task 8: The ayah side panel

**Story:** S8  ·  **Files:** new `components/mushaf/ayah-panel/AyahSidePanel.tsx` (+ its store or context), `components/mushaf/main.tsx`, `components/sheets/VerseActionsSheet.tsx`, `components/mushaf/constants.ts` (upstream), `i18n` (via the review pack)
**Change (from the mock notes):**
1. On a tablet with a window of 900 pt or more, Tafsir, Reflections and Personal Notes of an ayah open in a 360 pt trailing panel beside the reader, not as a sub-screen of the verse-actions card. The reader (Mushaf pages and the list view) stays visible and the selected ayah stays highlighted while the panel is open; the highlight clears on close. On a tablet below 900 pt the same panel component shows as a centred card of at most 560 pt. Phones keep today's flow at every width.
2. The panel: header title "Ayah {{key}}" (`qariah:ayahPanel.title`, `accessibilityRole="header"`), the surah name under it (existing surah data), and a close button (label "Close panel"); no ••• in the header. A 44 pt segmented control Tafsir / Reflections / Personal Notes (reuse the existing strings); the content reuses `TafseerContent`, `CommunityReflectionsContent` (with `noReflections` and `reflectionsHint` when empty), `NoteContent` (the note editor inline, the keyboard must not cover it) and `QariahVerseNoteRows`. Container `accessible={false}`, `testID="ayah-panel"`. The existing per-ayah ••• in the list view gets the label "More options for ayah {{key}}".
3. With the panel open, a long-press on another ayah only moves the panel to that ayah (same tab; no verse-actions card). The panel stays on its ayah when the page turns. When the window crosses 900 pt the panel becomes the card (same ayah and tab) and back. On an 11-inch iPad, opening the panel shows the page of the selected ayah; after close, the spread that holds it.
4. Pane row in `main.tsx`: the reader takes `flex:1, minWidth:0`, the panel a fixed 360 pt with `borderStartWidth` (mirror for RTL), the pattern of the Settings split (`app/(tabs)/(d.settings)/_layout.tsx`). The reader re-measures, so the page size and the spread follow the narrower pane.
5. `constants.ts` `getMushafLayout`: show two pages only when each page is at least 420 pt wide (ipad-standards: spread "when each page ≥ 420"). Today the floor is not enforced: 1180 minus 360 still gives a spread of 404 pt pages. This is an upstream bug fix (upstream candidate).
6. Keep the page across the panel open and close (the rotation and resize anchors: `readerListKey`, `pageForSpread`).
**Acceptance (Tier 0):** Jest for `getMushafLayout` (820×820 and 850×834 → one page; 1006×1024 → spread of 497 pt pages); RNTL for the panel (tabs, labels, empty Reflections, close); the existing Mushaf and VerseActions tests green.
**Functional acceptance:** the feature test plan (below); simulator screenshots against `mocks/mushaf-*-panel.png` and `mocks/reader-*.png` (queued).
**Test cases:** MSH, ROT-04, DEV-03 `agent` (simulator); the new panel case of Task 9.
**Test plan:** `feature` — a fresh subagent writes `planning/test-plans/sprint-52-ayah-panel.md` from this task and the mocks before the implementer starts, and runs it after the reviews.
**Mock:** `mocks/reader-l11.png`, `reader-l11-tabnotes.png`, `reader-l11-tabrefl.png`, `reader-l11-dark-tabnotes.png`, `reader-l13.png`, `reader-p11.png`, `reader-half.png`, `mushaf-l11-panel.png`, `mushaf-l13-panel.png`, `mushaf-p11-panel.png`
**Fork-discipline flags:** new component (an upstream candidate: upstream's standard asks for it) → `upstream-first-refactor-check` first, build it behind a seam; `constants.ts` is upstream → ledger row; new files → ledger row.

- [x] Task 8 (merged to `a54eb3811` + AP-19 fix `b97b42b02`; test plan 18 PASS, 0 FAIL, 7 BLOCKED)

### Task 9: Regression plan iPad cases and the Tier 2 run

**Story:** S9  ·  **Files:** `docs/operations/regression-test-plan.md`, `.maestro/flows/` (new iPad flows where a flow can assert it)
**Change:** update DEV-03 (the 720 pt column is gone); add cases for the Listen shelves and the top card, the profile hero, the sidebar sections, the Settings split, the ayah panel, the player panes and the Surahs carousel, on the iPad Pro 13-inch and iPad (A16) simulators, both orientations, Split View (half width) and Arabic. Then run them, with every agent case that Tasks 1b–8 queued.
**Acceptance:** the catalog lint (if one exists) passes; each new case has an id, steps, the expected result and its runner (agent or owner).
**Test cases:** this task writes them.  ·  **Test plan:** `none` (doc + runs).  ·  **Mock:** none.

- [x] Task 9 (`c72a23f37`; Tier 2 and the final gate PASS on both platforms, UPG-01/02 PASS)
