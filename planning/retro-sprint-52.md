# Sprint 52 retro — Qariah on iPad

**Dates:** 2026-11-07 → 2026-11-08. **Branch:** `sprint-52-qariah-ipad`. **PR:** [#800](https://github.com/omar-zarka/qariah-v2/pull/800) (draft).
**Run:** `qariah-sprint-run`. GATE 1 on 2026-11-07: the owner chose path **A** ("absorb upstream") from the iPad proposal (https://claude.ai/artifact/KijMfxnwcJ6fKXdDorW7zK).

## Outcome in one sentence

Qariah has upstream Bayaan's iPad layout on Expo SDK 58, the Qariah screens follow the same iPad rules, and a new ayah side panel opens Tafsir, Reflections and Personal Notes beside the Mushaf. Tier 1 and the Tier 2 gate pass on both platforms (Pixel 3, Galaxy A10s, the test iPhone).

## What landed

| Task | Result | Commits |
|---|---|---|
| 1 Pass D | Merge of upstream `64f675a5d` (Expo SDK 58, React Native 0.88.1, Bayaan's iPad set): 137 conflicting files, 12 widget files by a subagent; the screens, worklets and expo-audio 57 patches retire; D2 retires | `ced2bf25f` … `439681e08`, merged `b3f69af1e` |
| 1b Pass D follow-ups | Arabic drafts for 6 English strings and 24 widget strings (review pack, `not reviewed`); `queue-remove.yaml` for the new queue; TECH_DEBT #405, #406 | merged; `d922e0d29` (the Arabic widget resource) |
| 2 Listen | The "Browse by" card in one row from a 900 pt window, with one caption line per tile; the Qariah rows use upstream's shelf sizes | `d4820fb1c`, `03a444c3b`, `1e0655e1e`, `7c95f92c2` |
| 3 Profile hero | The country chip, translation chip, bio, narration and recitations count in upstream's tablet hero, through a new `details` slot (an upstream candidate) | `96589c9b6` |
| 4 Sidebar | Personal Notes and Reflections in place of the one Notes item, in upstream's order; a library section can carry params (an upstream candidate) | `9e59fbfea` |
| 5 Settings split | One source of sections for phone and tablet (`branding` seam); the Qariah rows in the split; titles only in the 340 pt list | `07cc100ff` |
| 6 Surahs carousel | Sizes from its own pane; beside Continue Listening on a tablet | merged with `7eef4f2d1` |
| 7 Prompts | Centred cards of at most 560 pt on tablets (soft prompt, the account sheets, onboarding); the Upload row gated on `userUploads` (an upstream bug fix) | `f045ea72b` |
| 8 Ayah panel | The 360 pt trailing panel from 900 pt, the centred card below; the 420 pt spread floor (an upstream bug fix); drafts kept across a width change; the Android RTL first-page fix | `e05078a66` … `a54eb3811`, `b97b42b02` |
| 9 Regression plan | DEV-03 updated; DEV-04 to DEV-09; the tablet emulator in the device table | `c72a23f37` |
| Base merge | `qariah-main` (10 commits) merged with `merge-tree`/`commit-tree` (protected `.claude/` files); the held queue (#749) moved to upstream's player files with a guard test | `15fad050b`, `4e83798aa` |

442 commits over `qariah-main` (95 by this sprint; the rest is upstream), 1061 files, +71,284 / −25,287.

## Defects that the run caught before the beta

- **The Listen tab threw a render error on every device** (Task 2): the tile passed an array style to a child of `Link asChild`, and expo-router's `Slot` on SDK 58 throws on that. The Jest mock of `Link` hid it. The tablet emulator showed it. Fix `1e0655e1e`; the mock now rejects an array style as the real `Slot` does (6 tests fail without the fix).
- **The "Browse by" card used the pane width**, so at a 1066 dp window with the sidebar it stayed stacked; the mock rule is the window class. Fix `7c95f92c2`.
- **The ayah panel in Arabic** opened on page 1 while the reader held page 2 (Android RTL, a native scroll race), in 2 of 2, then 2 of 4 fresh launches. Two fixes: a start gate for each list (`96b8440fb`) and a scroll to the start two frames after the mount (`b97b42b02`). 4 of 4 then passed; five launches cannot prove that a race is gone.
- **The panel lost an unsaved note** when the window crossed 900 pt or a long-press moved the panel (review); now kept in the panel store.
- **The committed Arabic Android widget resource** was stale after Task 1b (the full Jest run after the lane merges caught it).
- **A real email in a test fixture** that the public mirror ships (security review). Fixed `a3047eee5`; the address is already in the mirror's history (the owner's own address; a history rewrite would need a force-push).

## Verification

**Tiers.** Tier 0 on every task (tsc, ESLint, the touched Jest suites, branding), each with a two-stage review (spec by the controller, then `feature-dev:code-reviewer`; Task 8 had three review rounds). Tier 1 (`node scripts/ci-local.mjs`, all 7 blocking steps) on `82a3327b9` and again on `4e83798aa` after the base merge: PASS. Tier 2 on release builds with telemetry off (0 hits for the DSN org id in both bundles).

**Whole-branch review.** The Pass D conflict resolutions: no lost seam (the single-tab gate, `guardedJSONStorage`, the #184 guard, the `'car'` boot, the URL schemes, the App Group, one share filter, no `RECORD_AUDIO`; the retired patches' tests pass on SDK 58). Security: no High; one Medium fixed (the email); the release signing fallback to the debug keystore is upstream code (Play rejects such an AAB) — kept.

**Tier 2, Android** (APK 4369 telemetry off, `~/claude/.scratch/sprint-52/tier2-android/`):

| Check | Pixel 3 | Galaxy A10s |
|---|---|---|
| Smoke 4/4 (QP-01, QP-03, QP-04, QP-09) | PASS | PASS |
| Past splash, MainActivity, no crash marker | PASS (cold start 2.4 s) | PASS (3.4 s) |
| #114 single-rewaya surah rows | PASS (< 0.5 s) | PASS (~1.2 s) |
| Audio onset (advisory) | 0 underrun | 0 underrun |
| QP-05 | PASS | PASS |
| QP-08 | PASS | PASS |
| Stage 2 regression | 11/13; 2 flow faults, both PASS by steps | `player/` 3/5; the same 2 flow faults |

The two flow faults (PLY-06 `queue-remove`, UPG-04 `playlist-session-restore`) tapped the first Browse All cell by position; Pass D changed the grid order. Both now select the qariah by name, and both pass on the A10s (2/2, 5 min 18 s).

**Tier 2, iOS** (the test iPhone): Release app, telemetry off (0 hits for the DSN org id and the PostHog key), iPhone 15 Pro on iOS 27.2, evidence `~/claude/.scratch/sprint-52/tier2-ios/`:

| Check | Result |
|---|---|
| Boot gate (alive 20 s after launch, past splash, no new crash log) | PASS |
| Smoke 4/4 (`00-launch`, `01-tabs`, `02-browse-to-play`, `03-mushaf-open`) | PASS (#219 did not occur on iOS 27.2) |
| QP-05, QP-06, QP-07, QP-08 | PASS |
| Stage 2 regression | 13/15; the same 2 flow faults as Android, both PASS with a patched copy; `search/system-playlist.yaml` is tagged `wip` (not run) |

Another session installed its PR #798 test app between the parts of the run; each part installed this build first inside one lock hold, so every result is on this build.

**Final gate on the publish candidate** (3.2.4 (4399), `b8c91b3ae`, telemetry off): Galaxy A10s and Pixel 3 smoke 4/4, #114, no crash marker; the test iPhone boot gate, smoke 4/4, and the two fixed flows (PLY-06, UPG-04) PASS. **UPG-01 and UPG-02 PASS** on the Pixel 3: an update from 3.2.3 (3813) over data set D kept every item (counts, downloads, playlist, theme, translation, bookmarks with their tints, the note, the Mushaf settings, the analytics switch OFF); the first Mushaf open took 4.7 s. Not run: downloads in airplane mode (rule R8, weekly only) and the QF sign-in part (no test account). Notes without a baseline, for a check on `qariah-main`: in List view a bookmark opens at the top of page 1, not at its verse (TECH_DEBT #411).

**The internal betas.** Built from the sprint branch and checked: iOS `com.qariah.app.beta` 3.2.4 (4400) (URL schemes `qariah-beta`, `exp+qariah-beta`), Android AAB vc4400 (prelive, widget fonts). Not uploaded: the branch holds upstream's commits, so its build number (4400) is far above `qariah-main`'s (about 3955), and an upload would make TestFlight and Play refuse the daily 3.2.4 betas from `qariah-main`. The owner chose (2026-11-08): merge #800 first, then build the internal betas from `qariah-main` and upload them. Done: PR #800 merged (`890b5e89f`); the pipeline session merged the 3.2.5 notes (#802) and tagged `v3.2.5` on `971c500d1`; TestFlight `com.qariah.app.beta` 3.2.5 (4406) and Play internal vc4406.

**The iPad layout.** No UI driver starts on an iOS simulator with Xcode 26.6 (Maestro and WebDriverAgent; TECH_DEBT #407), and Apple events are refused. So the iPad checks ran on the Android tablet emulator `qariah_tablet`, the stand-in for the shared JavaScript layout (portrait-locked on Android, width class by density):

- Screen walk (DEV-03 to DEV-08 rules): 11 of 12 PASS, the 12th fixed (`7c95f92c2`) and checked. Evidence: `planning/test-plans/evidence/sprint-52-ipad/`.
- Ayah-panel test plan (`planning/test-plans/sprint-52-ayah-panel.md`, the Signals method: written from the task and the mocks before the code): **18 PASS, 0 FAIL, 7 BLOCKED** (the Android portrait lock for the spread, rotation and Split View cases — Jest `spreadFloor` covers the 420 pt rule; no ayah with zero reflections; the phones in use; the QF test account).

**Regression suite (Step 6.5).** Extended: DEV-03 (the 720 pt column is gone), DEV-04 Listen card and shelves, DEV-05 profile hero, DEV-06 Settings split, DEV-07 ayah panel (P1), DEV-08 Surahs carousel, DEV-09 prompts as cards. Flows: `queue-remove.yaml` rewritten for the new queue (PLY-06); `queue-remove` and `playlist-session-restore` select by name. **Owner-case conversion:** none this sprint. The sprint's owner cases need a real iPad (none attached), and the iPad-simulator route that could replace them is blocked by #407; DEV-04 to DEV-09 start as agent cases.

**Tests.** Each fix carries a test or a `No test:` line: the `Link` mock, `ListenTabTopGrid.tablet`, `QariahReciterDetails`, `sidebarNav`, `qariahSettingsSections`, `RecentReadingCarousel.tablet`, the four Task 7 suites, `spreadFloor`, the panel, draft and wiring suites, `readerListStart`, `heldQueueReaders`; `No test:` for the Android RTL scroll draw (`b97b42b02`, AP-19 is its check). Escaped defects since 2026-11-01: #730 (fixed in 3813) and #763 (fixed in the iOS hotfix 3774; forward-port debt PASS) — both fixed outside this sprint.

**Privacy impact: none.** No permission or usage string changed; the new packages (`@expo/ui`, `expo-symbols`, `expo-build-properties`) are UI and build only; the analytics change (a reciter-id remap) stays on the device.

## What went wrong, and the rule for next time

1. **The disk ran out three times** (4.9 GB free at the worst). The SDK change brought a new Gradle 9.4.1 cache (3.6 GB) and a debug plus a release build on each platform. Rule: an SDK-upgrade sprint needs about 30 GB free before kickoff, and an agent removes its own build output (`android/app/build`, its DerivedData) as soon as the APK or `.app` is copied.
2. **A TECH_DEBT reservation on an unpushed branch is invisible.** `qariah-main` used #400–#401 the same day; this sprint renumbered its rows to #402–#410 at the base merge. Rule: push the kickoff commit (the reservation) at once, or take ids at merge time.
3. **A Jest mock of `Link` hid a crash on every screen** that renders the tile. Rule: a mock of an expo-router primitive keeps the primitive's guards (an array style under `asChild` throws).
4. **The mock rule said "from 900 pt" and the code measured the pane.** Rule: upstream's width classes are window classes; measure a pane only for a size, never for a class.
5. **Xcode 26.6 cannot start a UI-test runner on any simulator here** (#407). The iPad proxy is the Android tablet emulator with `wm density`.
6. **A sprint branch that holds an absorption has a build number far above `qariah-main`'s.** Its internal beta blocks the daily betas from `qariah-main` on TestFlight and Play until the sprint merges. Rule: an absorption sprint uploads its betas after the merge, from `qariah-main`, or the owner accepts the block.

## Deferred

TECH_DEBT #402 (bidi cut of a name with an honorific), #411 (a bookmark in List view opens at page 1), #403 (pinned profile hero), #404 (reader toolbar panel button), #405 (the error screen's event id), #406 (`UIPrefersShowingLanguageSettings` check), #407 (no iOS simulator driver), #408 (Android tablets letterbox), #409 (tafsir range line in Arabic), #410 (a deep link after a view-type change). The Arabic drafts of this sprint (review pack rows 379–389, native rows 31–46) wait for the native-speaker review. Upstream candidates (not posted): the `TabletReciterHero` `details` slot, the sidebar section params, the Settings sections seam, the `userUploads` gate in `AddToCollectionSheet`, the 420 pt spread floor, the ayah panel (an RFC), the Android RTL pager start.

## After the merge (2026-11-08)

The owner chose 3.2.5 for the iPad release (relayed by the deployment-pipeline session, which owns the 3.2.5 public beta and production). This session merged #800, uploaded the internal betas 3.2.5 (4406) from `qariah-main` `971c500d1` (tag `v3.2.5`), and closed the release-notes step:

| PR | What | Merge |
|---|---|---|
| [#803](https://github.com/omar-zarka/qariah-v2/pull/803) | The iOS Language screen and its alert said "Bayaan's Settings" (upstream `common:language.iosNote`, `iosSettingsMessage`, no Qariah override; came in with Pass D). Overrides plus `i18n/__tests__/qariahNoUpstreamAppName.test.ts`, which fails on the upstream app's name in any resolved English or Arabic UI string. | `17adff4ba` |
| [#804](https://github.com/omar-zarka/qariah-v2/pull/804) | The records: the betas, `buildsToWatch` += 4406, the manifest row Closed. | `2603a10ba` |
| [#808](https://github.com/omar-zarka/qariah-v2/pull/808) | The 3.2.5 update pages: one page set for each release (`QARIAH_RELEASE_SETS`), newest first, the 3.2.3 set kept, the feedback page once; and the Android RTL fix of the update sheet. | `7a8645985` |

**An escaped defect, found by the release-notes run:** on Android in Arabic, the update sheet's button followed a mirrored page index (a horizontal FlatList in RTL counts both its viewability index and `scrollToIndex` from the last page). Page one showed "Get Started" and closed the sheet, so an Arabic Android user saw only the first update page. It was already in 3.2.3 (the Arabic UI shipped there). The test that catches it: `components/modals/WhatsNewOnboarding/__tests__/visiblePageIndex.test.ts`; device evidence after a real 3.2.4 → 3.2.5 update, EN and AR, on the Pixel 3 and the test iPhone, is in the tester guide. The first fix mapped only the viewability index; the device re-run showed "Next" on page two going back, and the second fix mapped `scrollToIndex` too.

**Two process slips, and the rule:**
1. #803 went to GitHub with a blocking branding failure: the new test names the upstream app on purpose, and the local branding check did not run before the push. Fixed with one allowlist line. Rule: run `node scripts/ci-local.mjs` (it holds the branding step) before every push of a fix PR, not only before marking a sprint PR ready.
2. A push was chained after `ci-local … | tail`, so the pipe's exit code (tail's) hid a Jest FAIL. The push went to a feature branch with no PR, the full Jest run then passed (6037 tests; a flake of that run), and the branch was checked again before its PR. Rule: capture the gate's exit code before any pipe, and push only on that code.

**Closes:** TECH_DEBT #385 (the iPad layout) and #349 (the screens patch at react-native-screens 4.30) move to the archive.

**Owner items left:** the tester guide (https://claude.ai/artifact/XvwqFyjGdXV3QB5ecsneDC): the two owner checks and the 3.2.5 text sign-off; the Arabic review of rows 379–395.
