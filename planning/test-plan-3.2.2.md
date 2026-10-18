# Test plan — Qariah 3.2.2 (2579)

This is the release test plan for build 3.2.2 (2579). This build is the base of the first production release from `qariah-main`. The test cases are in the case catalog: `docs/operations/regression-test-plan.md` → "Case catalog". This file names the cases by id and holds only what is specific to this build. The stages are the stages of that doc: Stage 1 (every publish), Stage 2 (the mapped areas, the risk triggers and the RC), and Stage 3 (the beta soak and the production gate).

Revision 3 (2026-10-17): the cases moved to the catalog, and Tier 1/2/3 became the stages. The case ids did not change; the catalog lists the retired ids.

## 1. Header

| Item | Value |
|---|---|
| Build under test | 3.2.2 (2579), commit `f6f8df93`, branch `sprint-45-qariah-pre-pass-b`, PR [#583](https://github.com/omar-zarka/qariah-v2/pull/583). Commits after `f6f8df93` change docs and scripts only. |
| Compared against | iOS 3.2.1 (1718), commit `beb35bb3`, App Store at 100%. Android 3.2.1 (vc2027), commit `b5b032f9`, Play production at 80%. vc1717 serves the other 20%. |
| Delta | `beb35bb3..HEAD`: 964 commits, 917 files. Expo SDK 55 → 56 (RN 0.83 → 0.85), Sprints 41, 42 and 45, daily-loop PRs, Pass A (`817bc20b`, 247 upstream commits) and the iOS rotation fix (`f6f8df93`). Sprints 43 and 44 are NOT in this build (git checked). CarPlay, Android Auto and widgets (Pass B) are NOT in this build. |
| iOS install | TestFlight → "Qariah Beta" (`com.qariah.app.beta`) 3.2.2 (2579). It installs beside the App Store app. It does not replace it. |
| Android install | **Use one channel for both builds** (catalog rule R5). Channel 1: Play production (vc2027), then the Play internal track (vc2579). Channel 2: the two local APKs with `adb install -r`. The local APKs carry the upload key (SHA-256 `eb2acaff…`). Play installs carry Play's app-signing key. A mixed upgrade fails with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`. |
| Local APKs | Production: `~/qariah-releases/3.2.1-2027-anr-hotfix-v2/qariah-3.2.1-2027-b5b032f9-hotfix-v2-arm64.apk`. Beta: `~/qariah-releases/qariah-3.2.2-2579-f6f8df93.apk`. Both have the same signer, so `adb install -r` from one to the other is a real upgrade. |
| Check the version | Settings → About Qariah shows 3.2.2 and 2579. |

**Stages and time cost for this build**

| Stage | Cases | When | Time | Devices |
|---|---|---|---|---|
| Stage 1 | QP-00 to QP-12 | Every new build: 2579, then the RC | Agent first, about 10 min. Then the owner: about 25 min on the Android test phone (QP-00 takes about 8 min of it), plus about 15 min on an iPhone (rule 3). | An Android test phone (not your daily phone), and the emulator for the agent |
| Stage 2 | The two scopes of §1.3: on 2579, every case that is not RC only; on the RC, the RC scope | Before a production promotion | About 6 h of owner time in two sessions over 1–2 days (2579, then the RC). About 3–4 h of agent time at the same time. The deep cases (EDG, PERF, STB, DEV-01) take 1–2 days, most of it unattended. | One iPhone and one Android test phone, a simulator, the emulator, and the device inventory of the catalog doc |
| Stage 3 | STB-01, STB-02, STB-08, EDG-13, DEV-02; then the 3c exit criteria | The soak of the RC | 3 days or more | Physical devices |

### 1.1 Rules for this build (read first)

The catalog rules R1–R6 apply too.

1. **Do not promote build 2579 to production.** It uses QF **prelive**, the QF test environment. Production users then lose their QF session, and the app shows test-environment data.
   - Verdict (Claim A): CONFIRMED. Both 2579 build logs say `QF env: prelive`, because the branch is not `qariah-main`. Both bundles hold only the prelive client id.
   - The production candidate ("RC") is a new build of `qariah-main` after PR #583 merges. On `qariah-main`, both archive scripts select QF production and the bundle id `com.qariah.app`.
   - On the RC, run the RC scope of §1.3.
   - Cases marked **RC only** give a false result on 2579. Run them on the RC only.
2. **Use a QF prelive account on 2579.** 2579 cannot show your production QF data.
3. **Run the iOS upgrade cases on the RC only.** "Qariah Beta" is a separate app, so it cannot upgrade the App Store app. On an iPhone, 2579 is a fresh install: skip QP-00 and QP-02 there.
4. **Run upgrade tests on a dedicated test device, not on your daily phone** (catalog rule R3).
   - Reason 1: Play does not install a lower versionCode. A return to production needs an uninstall.
   - Reason 2: the account check compares the stored account with the new one. A prelive sign-in on 2579, then a production sign-in on the RC on the same device, gives `switched`. The app then removes the QF-linked notes from the device. The next pull restores the production-linked notes from the server.
   - Use a dedicated test device, or reinstall the app between the two environments.
5. **iOS regression flows.** Since `2779b2a3`'s follow-up commit, `browse-all`, `collection-grid`, `mushaf-open-reader` and `mushaf-session-restore` use selectors that pass on both platforms. `settings-subscreens` still fails on iOS as written (TECH_DEBT #259). Use a Release simulator build of `f6f8df93`.

### 1.2 Risk order

The order uses two questions. How much of the app does the change touch? Can a rollback undo a defect? A native SDK change touches every screen. A rollback cannot undo a data migration. Telemetry has no user-visible effect. Run the cases of each stage in this order.

1. **Expo SDK 56 / RN 0.85 and the native libraries.** expo-audio 56, reanimated 4.3, Skia 2.6, react-native-screens 4.25 and gorhom 5.2.14 touch every screen and the audio engine. No production build has shipped them.
2. **Upgrade of persisted data.** A defect here loses user data, and a rollback cannot bring it back. The changes are in §1.4.
3. **Pass A.** 247 upstream commits and 34 conflicted files. Rewayah verse units now drive the Mushaf, bookmarks, notes, share links and "Play from Here". The reflections UI changed.
4. **Player state.** The mini-player ✕ is gone. Also new: the `playOpId` guard, the early-play wait, Clear cache pauses first, `removeFromQueue`, the boot-restore order and the lock-screen clear.
5. **QF sign-in and sync.** One shared token refresh. Tokens stay on 5xx, 429 and network errors. A different account removes the previous account's QF-linked notes. Notes page with `limit` + `cursor`.
6. **New native modules.** `modules/rotation-stage` (iOS Swift), `modules/qariah-boot-splash` (Android), and changes to the ANR watchdog.
7. **Boot path.** Task 7 (TECH_DEBT #243) moved the Sentry, PostHog and root-effect code out of the upstream files.
8. **Native identity.** The `applinks:qariah.org` entitlement, the App Links filter, the share base URL, and the removal of `expo-auth-session`.
9. **Layout fixes.** Mushaf landscape, the iPad intro card and the iOS 26 mini player.
10. **Telemetry-only changes.** Low user risk. Stability checks read them.

### 1.3 Fired risk triggers

This delta fires all six triggers of `docs/operations/verification-tiers.md` → "When to run the full regression (Stage 2)":

- the Expo SDK upgrade (PR #257);
- the upstream absorption (Pass A, `817bc20b`);
- new native modules (`modules/rotation-stage`, `modules/qariah-boot-splash`);
- persisted-data migrations (§1.4);
- the QF sign-in and sync change (Task 8, #244);
- the production candidate.

So Stage 2 has two scopes:

- **On 2579:** every Stage 2 case of the catalog, except the RC-only cases (UPG-05, AUTH-07, AUTH-10, RFL-02, RFL-03) and the iOS part of the UPG cases (rule 3).
- **On the RC (the RC scope):** Stage 1 again, every Stage 2 case with P0 or P1, all UPG cases, all AUTH cases, RFL-02 and RFL-03. This is the production promotion gate of the catalog doc.

### 1.4 Persisted-data changes in this build

The catalog lists the data that an upgrade must keep (UPG area). This build changes it as follows:

| Storage | Change in this build |
|---|---|
| AsyncStorage (zustand) | All stores go through the new hydration guard (`services/storage/hydrationGuardedStorage.ts`, PR #390, PR #459). `mushaf-settings` v16 → v18: v17 keeps a saved reflections opt-in; v18 moves IndoPak + a non-Hafs rewayah to Madani 1421. `tafseer-store` is v3; `background-playback` is v2. |
| AsyncStorage flags | Restore flags are per account now. New key `@qariah:qfAccountHash`. The first account that signs in on this build takes over the old device-wide flags (`services/userState/accountCleanup.ts`). |
| SQLite | `verse-annotations.db`: the app drops an empty orphan `notes_new` table and rebuilds `notes` only for a real UNIQUE constraint (Pass A `07387eb1`). |
| SQLite (bundled) | The DigitalKhatt DBs import again under new names: the app copies each one to `<base>.<sha8>.db` on the first launch, and deletes old copies (`services/mushaf/DigitalKhattDataService.ts`). |
| MMKV (pinned 4.2.0) | The layout cache key now includes the text identity, so the first pages lay out again. |
| SecureStore, files | No change. |

### 1.5 Notes on catalog cases for this build

| Case | Note for 2579 |
|---|---|
| QP-01, SET-05 | About shows 3.2.2 and 2579. |
| QP-03 | The Listen rows must match production vc2027 / 1718. |
| QP-11 | Sign in with a QF **prelive** account on 2579, a production account on the RC. |
| UPG-01 | The first Mushaf open after the upgrade imports the DigitalKhatt DBs again (§1.4). Record the Pixel 3 time. |
| UPG-02 | Mushaf Settings must show "Community Reflections" ON: the v17 migration keeps the saved opt-in. |
| UPG-03 | Applies: production is on `mushaf-settings` v16. |
| AUTH (all) | Read the catalog WARNING first: on Android, sign out before you install 2579 over a signed-in production install. The refresh clears tokens only on 400 or 401 (`services/auth/qfOAuth.ts:406`). |
| LST-03 | Counts on 2026-10-13: Warsh 21, Algeria 5. |
| VRS-02 | The bookmark tint is teal; production shows yellow. |
| RFL-01 | No "Learn more about QuranReflect" link is Pass A owner item (i). |
| EDG-02 | Upgrade 2027 → 2579. |
| EDG-17 | Arabic UI comes in Pass C, so only the layout direction is checked. |
| EDG-20 | `ios/Qariah/Info.plist` lines 94–95 set `UIRequiresFullScreen` to false (`app.config.ts:70` says true, but the committed plist wins). |
| STB-01 | Sentry release `com.qariah.app@3.2.2+2579`, or filter `dist:2579`. |
| STB-07 | The variant must not be `treatment`: the flag `nonblocking_splash_v2` targets build 2027 only. |
| STB-08 | `$app_build` 2579. |
| PERF (all) | Labels: `--label prod-2027`, then `--label beta-2579`. iPhone: 1718, then 2579. |
| PERF-01 | Record the device's `nonblocking_splash_v2` variant before the 2027 run. |
| DEV-01, DEV-02 | The minimum iOS is 16.4. Users below it cannot get 3.2.2 and stay on 1718. |

### 1.6 Expected visible changes (FLG-02)

Against production, the only expected differences are: the "Download all surahs" button, "Copy debug ID", "Remove Reflection", the place of the reflections switch, and the teal bookmark tint. Any other new control is a Pass A leak: report it.

---

## 2. Exit criteria for this release

The catalog doc holds the general criteria (`regression-test-plan.md` → Stage 3 → "3c — Exit criteria"). For 3.2.2, these are also true:

1. The RC is a `qariah-main` build after PR #583 merges. Its build number is above 2579 (the Play floor).
2. The owner closed the GATE 2 items: Pass A visible changes (i), the sign-out dialog copy (j), the H3 trade-off (g, #256).
3. The owner recorded a decision on DEV-02 (the users below iOS 16.4).

---

## 3. Known issues (do not report again)

| ID | What you see | Platform |
|---|---|---|
| #258 | The queue shows no remove ✕ on any row. | Both |
| #262 | The mini player shows a placeholder image for some reciters (for example Zaynab Talha). | Both |
| #264 | List and Vertical modes: a landscape → portrait turn shows an image that gets smaller over an empty page for 3–5 frames. | iOS |
| #265 | List view + Horizontal in landscape shows an empty grey page all the time (production too). | Both |
| #266 | A portrait → landscape turn shows a blank of about 0.4 s. | Android |
| #267 | The closed sign-out sheet shows "Sign out of Qariah?" at the bottom of Settings, under the tab bar. | Android |
| #269 | Rotation on a physical iPad, in a Stage Manager window and on iOS 16.4–17 is not proven. **Do report your result.** | iOS |
| #261 | A deep link that arrives while the Mushaf settings sheet is open opens under the sheet. | iOS |
| #260 | Android tools cannot see the full-player controls. **Do report what TalkBack does.** | Android |
| #220 | Shuffle shows no message. | iOS |
| #213 | Mushaf playback shows the Listen reciter on the lock screen (production too). | Both |
| #49 / #166 | The Mushaf player and the Listen player are separate. | Both |
| #99 | "View N more" opens the QuranReflect home feed, not the verse. | Both |
| #36 | The Mushaf player offers Zaynab Talha only, the one reciter with verse timings. In the full player, other reciters show "Verse tracking unavailable" or no highlight. | Both |
| #256 | An edit of a reflection pulled from QF makes a new post. Its likes and comments go. | Both |
| #255 | When the notes list stops at its page cap, the app lists the notes again at each launch. | Both |
| #251 | When the token refresh fails again and again, the app shows no message. | Both |
| #215 / #192 | The out-of-storage toast shows once per session only. After a failed first read, a store saves nothing until the next launch. | Both |
| #516 | Share links open the browser, not the app. | Both |
| #70 | A partial recitation that the ops console uploaded plays no audio. | Both |
| #111 / #71 | The Android splash shows no logo. The splash logo has a faint line. | Android / both |
| #219 / #259 | Maestro flow faults on iOS (not app faults). | iOS |
| Note (no id) | An audio file shared into Qariah (Android share sheet, iOS share extension) imports and opens the "organize recitation" sheet, although `userUploads` is false. Production does the same. | Both |

**Beta-only behaviour (not defects in 2579):**

| Ref | What you see |
|---|---|
| B-1 | QF data is prelive (the QF test environment). Your production notes and reflections do not show. |
| B-2 | iOS "Qariah Beta" is a separate app with its own data. |
| B-3 | An upgrade on a production-environment build is safe for user data (Claim B, §5). On prelive 2579, an upgrade over a signed-in production install gives a sign-out only. For the environment switch on one device, read rule 1.1 #4. |
| B-4 | The non-blocking splash (#223) is off: `nonblocking_splash_v2` targets build 2027 only. |
| B-5 | "Word by Word", Highlight, Adhkar, Uploads and ambient sounds are hidden by flags. |

---

## 4. Coverage appendix

### 4.1 Changes and the cases that cover them

| Change in the delta | Ref | Cases |
|---|---|---|
| Expo SDK 55 → 56, RN 0.85, React 19.2.3, native libraries | PR #257 (`ffe3f8fb`) | All; first UPG, PLY, BGA, MSH, ROT, PERF, STB |
| iOS deployment target 15.1 → 16.4 | PR #257 | DEV-01, DEV-02, UPG-06 |
| "Download all surahs" for a reciter (upstream #307) | PR #257 | RCP-04, EDG-05, EDG-09 |
| RFC-019 bundled timings (Zaynab Talha follow-along) | PR #264 (`d5d9ff86`) | PLY-08, MSH-08 |
| `SurahItem` and `SurahCard` scalar selectors; `PlayerSheet` mount gate; backdrop touch fix | PR #264 (`b1e3b3f2`), PR #274 (`2f03e8ae`) | PLY-03, STB-03, PERF-04 |
| Share-intent manifest dedup | PR #264 (`3d644b9a`) | §3 note (share import) |
| Sprint 41 and 42 upstream batches: Skia paragraph disposal, page-cache bound, analytics opt-out race, `orientationKey` merge fix | `f8811e29`, `3b7d4765` | STB-05, PERF-07, SET-03, ROT-01 |
| Mini-player ✕ added, then removed (net: no ✕); space between items; iOS 26 center position | PR #274, `55405337`, PR #445 | QP-05, PLY-01 |
| `playOpId` load-race guard; check after `play()` | PR #274 (`8a85e5f0`), `3885b659` | PLY-03, PLY-04 |
| Reflections external-link guard | PR #299 | RFL-02 |
| Copyable debug ID in Settings and in feedback mail | `abc54961` | SET-04, FLG-02 |
| "Still loading…" stall work removed | PR #417 (reverts `74a571ff`, `ba71aa80`, `81cdc406`, `a5a8004a`, `25b90da6`, `ab5624d1`, and parts of `c9d7ba1f` and `3c06b537`) | PLY-01 |
| Intro card button on iPad; iPad intro card overlap | PR #360, PR #386 (#351) | UPG-06, UPG-07 |
| Mushaf landscape: safe area, QCF metrics, blank page, page labels | PR #386 (#349, #364, #358), PR #485 (#484) | MSH-01, MSH-03, ROT-02 |
| Hydration guard on all persisted stores; write replay | PR #390 (#331), PR #459 | UPG-01–04, EDG-01 |
| v1 restore: zero-merge alarm, write loss | PR #390 (#389), PR #406 (#403) | AUTH-10 |
| iOS mini-player accessibility | PR #406 (#404) | EDG-18 |
| Out-of-storage toast | PR #406 (#405) | EDG-01 |
| Boot restore waits for the player | PR #422 | QP-07, PLY-04, UPG-04 |
| Android non-blocking boot splash (flag) and ANR v2 port | PR #451, PR #507 (`cde7a184`), PR #471 | STB-07, PERF-01 |
| Root error boundary with a recovery screen | PR #468 (#456) | Not on device (§4.2) |
| Skia paragraph dispose barrier (rotate crash QARIAHV2-3X) | PR #468 (#466) | ROT-03, ROT-05 |
| Share base URL `https://qariah.org` | PR #515 | LNK-01, MSH-05 |
| Dead flags and lint undo; 24 files back to upstream format | PR #581, `3a11aac4` (#229, #230) | QP-03, FLG-01, FLG-02 |
| Pass A — rewayah verse units in the Mushaf (select, paint, list modes, scroll to a verse) | `817bc20b` (`0087254f`, `a54cbe78`, `d1f247b4`, `bedf2742`) | QP-12, MSH-04, MSH-05 |
| Pass A — marks, notes and Collection in the rewayah's own verse numbers | `817bc20b` (`34041594`, `7d744e63`, `c58a3707`, `80978dc7`, `926c0f85`) | MSH-05, VRS-02, VRS-03, UPG-02 |
| Pass A — player and audio for rewayat (Play from Here, follow, repeat, "Verse tracking unavailable", pause on a new start) | `817bc20b` (`ca0939a1`, `86394073`, `d835f194`, `697b8445`, `12324179`) | MSH-08, PLY-07, PLY-08 |
| Pass A — share and copy name the exact rewayah verse | `817bc20b` (`2b5f6093`, `4a45b289`, `e47dfb1d`, `e520c1a7`) | MSH-05, VRS-04 |
| Pass A — search in the rewayah on screen; bookmark chips | `817bc20b` (`789f0718`, `8aa6c2fc`, `19ab246a`) | MSH-07 |
| Pass A — rewayah DBs (official texts, content-addressed copies, load error and retry, fallback notice, basmala) | `817bc20b` (`3f38914d`, `b92736a0`, `aa5dc73d`, `e77808e4`, `dffe9b3e`, `a02222a8`) | UPG-01, QP-12, MSH-04, EDG-02 |
| Pass A — page draw (span model, "Show Differences" legend, Hafs-only tajweed, IndoPak gate, layout cache key) | `817bc20b` (`76f073c6`, `e012aa6b`, `87d759e7`, `76371217`, `ee43933f`) | MSH-03, MSH-04, UPG-03 |
| Pass A — notes table fix; ordered annotation writes | `817bc20b` (`07387eb1`, `893a3047`, `4bce5eaa`) | UPG-02, VRS-02, VRS-03 |
| Pass A — RFC-018 reflections seam; switch moved; popup changed; v17 migration | `817bc20b` (`49f81098`, `48aef0de`), Sprint 45 T3 | RFL-01–03, UPG-02 |
| Pass A — Qariah fixes back from upstream: teal bookmark tint, theme picker, translations download guard, Mushaf header on shared pages | `817bc20b` (`b61354cc`, `21cdef93`, `e6908ba2`, `79eb23ec`) | VRS-02, SET-02, DLD-03, MSH-07 |
| Pass A — `keyboardShouldPersistTaps` (Bayaan #298) | Sprint 45 T3 | SRC-01 |
| Clear cache pauses first | `0daa40d1` (#235) | QP-08 |
| Early play waits for the player | PR #425 (`70cf5383`, #218 part 5) | QP-07, PLY-04 |
| `removeFromQueue` state; pause and lock-screen clear on an empty queue | `ef9c53ff`, `8c13a7a2`, `4a2f2a9d` (#237) | QP-08, PLY-06 (✕ blocked, #258) |
| Boot code moved out of upstream files | Task 7 (#243) | UPG-06, STB-08 |
| QF fixes H1, M1, M2, H3, M4; notes page size and cursor | Task 8 (#244), `ef9fc07d`, `c8282180` | AUTH-04–09, EDG-08 |
| Pulled post linked to a split-verse note | `e7bdfa16` | AUTH-07 |
| `expo-auth-session` removed; MMKV pinned 4.2.0 | `75e4c326` (#231, #232) | AUTH-01, UPG-04 |
| Associated domains and App Links filter | `c1c4e592` (PR #518) | LNK-01 |
| Mushaf DK readiness; settings hydration timeout | `e68eeec7`, `f2ebfc6a` | UPG-04, EDG-01 |
| iOS rotation stage; iPad spread page | `f6f8df93` (`modules/rotation-stage`, `pageForSpread`) | QP-10, ROT-01–07, EDG-20, DEV-01 |

### 4.2 Changes not tested on a device, with the reason

| Change | Reason |
|---|---|
| Daily-loop, ops, rollout, CI and docs PRs: #262, #280, #281, #297, #298, #300, #310, #311, #315, #318, #319, #333, #334, #336, #342, #345, #359, #361, #362, #367, #370, #374–#377, #380, #381, #383, #384, #393, #395, #408, #413, #418, #444, #448, #460, #461, #464, #465, #467, #469, #470, #487, #489, #490, #493, #498–#503, #505, #508, #509, #511–#514, #524–#530, #537–#545, #549, #554, #559–#561, #572–#575, #577, #582, #598 | Scripts, workflows, docs and git settings only. #370 and #418 change code comments and tests only. The app binary does not change. |
| Sprint 45 T11 (Play token helper, script helpers), T13 (upstream drafts), T14 (decisions) | Tools and docs only. |
| Telemetry: v1-restore and sign-in funnel events (PR #302, #304, #306, #309), `signed_in` super property (PR #576), Sentry per-signature cap (PR #406, #399), stall buffer (PR #420), memory-probe budget and fail-closed (PR #352, #411), playback-health events (PR #417) | Report-only, with no UI. STB-08 checks that events arrive; the dashboards check the content. |
| Root error boundary recovery screen (PR #468, #456) | No safe way to cause a render error in a release build. Jest covers it (`components/__tests__/ErrorBoundary.test.tsx`). |
| Non-blocking splash treatment arm (PR #451, #507) | The flag targets build 2027 only, so 2579 never runs the treatment. |
| Flag-off features: `adhkar`, `userUploads`, `ambientAudioOverlay`, `wordByWordTransliteration`, `pushNotifications`, `coloredHighlights` | Off in `config/featureFlags.ts`. FLG-01 checks only that they stay hidden. |
| Pass A test, CI and data-gate commits (goldens, sqlite adapter, Argent flows, Quran data gates, `native-build.yml` `bb92f5b7`) | Tests and CI only (#252 is an owner decision). |
| Upstream version bump to 2.3.0 (`e6b4d1e6`) | The app version comes from `scripts/generate-version.js`. SET-05 checks 3.2.2. |
| `removeFromQueue` on a device | Blocked by #258 (no ✕). `playerStore.removeFromQueue.test.ts` covers it. |
| Cases dropped in review: EDG-19 (date and time zone), EDG-21 (car head unit; Pass B is not in this build), LNK-03 (App Links state; #516 tracks it), FLG-03 (share import; now a note in §3) | Low value for the time they cost. |

---

## 5. Verdicts

### 5.1 Claims

| Claim | Verdict | Evidence |
|---|---|---|
| A — 2579 must not go to production, because it uses QF prelive. | CONFIRMED | Both 2579 build logs say `QF env: prelive`, because the branch is not `qariah-main`. Both bundles hold only the prelive client id. |
| B — An upgrade on a production-environment build is safe for user data. | SAFE | The token keys `qariah.auth.v2.*` do not change. Production never wrote `@qariah:qfAccountHash`, so the first check calls `adoptLegacyFlags` and returns `first` (`services/userState/accountCleanup.ts:231-233`). Only the `switched` branch (`:234-236`) deletes notes. A `/userinfo` error or no network returns `{error, stage: 'userinfo'}` and deletes nothing (`:214-220`; `UserStateContext.tsx:180`). A refresh clears the tokens only on 400 or 401 (`services/auth/qfOAuth.ts:406`). |

### 5.2 Case results

Record each run here: the case id, the platform, the device, the build, the result (PASS, FAIL with the defect link, or NOT RUN with the reason) and the evidence path. End the release with one go/no-go line.

| Case | Platform | Device | Build | Result | Evidence |
|---|---|---|---|---|---|
