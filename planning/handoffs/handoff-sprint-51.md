# Handoff — Sprint 51 (the release set)

## Status

- PR [#700](https://github.com/omar-zarka/qariah-v2/pull/700): `sprint-51-qariah-release-set` → `qariah-main`, **MERGED
  2026-10-28** with a merge commit (`7179314b`), after PR [#701](https://github.com/omar-zarka/qariah-v2/pull/701) (the 3718
  fix set) merged into the sprint branch (`e6fc8184`). Owner approval 2026-10-28. The gates ran locally (GitHub Actions
  starts no job until 2026-11-01).
- **Public beta 3.2.2 (3747), 2026-10-28**, from `qariah-main` `7179314b`, QF production: see "Public beta 3.2.2 (3747)"
  below. The Play global versionCode floor is now 3747.
- **Public beta 3.2.3 (3763), 2026-10-30**, from `qariah-main` `cfaa0c8e` (PR [#711](https://github.com/omar-zarka/qariah-v2/pull/711),
  tag `v3.2.3`), QF production: see "Public beta 3.2.3 (3763)" below. The Play global versionCode floor is now 3763.
- Held apart: draft PR [#699](https://github.com/omar-zarka/qariah-v2/pull/699) (SEM-S3, the unused QF OAuth scopes;
  base: the sprint branch), until the owner's prelive sign-in.
- Betas 3.2.2 (3718), built from `16372e7d`, QF prelive: TestFlight `com.qariah.app.beta`, Delivery UUID `bfd66063-7287-4104-ae64-11d9aabf15d8`; Play internal versionCode 3718, Edit `09834643063813610754` committed (no "NOT in review" warning). The Play global versionCode floor is now 3718.
- **Production 3.2.3, 2026-11-01**, on both stores: iOS 3.2.3 (3772) in App Review with the 7-day phased release;
  Android vc3763 on Play production at 1% (in Play review), mirrored to the iOS rung. See "Production 3.2.3" below.
  Until then: iOS 3.2.1 (1718), Android 3.2.1 (vc2027), both at 100%.
- Plan `planning/sprint-51-plan.md`, tasks `planning/sprint-51-tasks.md`, retro `planning/retro-sprint-51.md`, inventory
  `planning/sprint-51-backlog-inventory.md`, data `planning/sprint-51-data.md`.

## Headline

The first production release from `qariah-main` (3.2.2) now waits only for owner checks: the iOS widgets render, the five
tester requests shipped, and Tier 2 passed on both platforms. Three betas before this one shipped widgets with no Quran
font; the archive scripts now copy the fonts and refuse a build without them.

## What landed

See the retro, "What landed". In short: #353, #354, #355, #356, #351, #339, #357, #188, #308 (pack), #532, #555, #557,
#680, #535, #350 (Android), #277, #256, #344, #345, #346, #358, #278, #342, #348, #328, #276, #287, #603 (fingerprints),
the widget-font guard, the store-reply footer fix; ops-console PR #25 deployed; #662 and #592 merged.

## What did not land

- #350 on iOS → #371 (native). #278 for an open sheet during a turn → #372. #373 (one-time MSH-11 miss).
- #35: no real bug; the reasons go upstream (wave 3).
- SEM-S3: PR #699 held. Upstream posts: none (drafts in `planning/upstream-drafts/`).
- Sprint 52 (Bucket B of the inventory, §4.4) starts when #700 merges.

## Public beta 3.2.2 (3747) (2026-10-28)

Owner decision 2026-10-28: a public beta now; production after a few days if it looks good.

- **Source:** `qariah-main` `7179314b` (Sprint 51 + the 3718 fix set), QF production. Review, gates and case results:
  the retro addendum.
- **Android:** Play **beta** (open testing) track, versionCode 3747, Edit `16785842217446428822` committed and sent for
  review. AAB `~/qariah-releases/qariah-3.2.2-3747-7179314b.aab`, APK beside it. It goes live after Play review.
- **iOS:** `scripts/ios-archive.sh --upload --public-beta` (bundle id `com.qariah.app`, the "PUBLIC BETA" icon, home-screen
  name "Qariah PB"), Delivery UUID `d289d3af-4325-4cec-9a41-0a42e7c38479`; archive
  `~/Library/Developer/Xcode/Archives/2026-10-28/Qariah-public-beta-3.2.2-3747.xcarchive` (3 widget fonts). The IPA has
  only the `qariah` and `exp+qariah` URL schemes (LNK-07 step 1 checked on this IPA). TestFlight group "Public Beta":
  the build is added, "What to Test" set, Beta App Review submitted 2026-10-28 (`WAITING_FOR_REVIEW`; TestFlight
  notifies the testers when Apple approves it). The internal group "Qariah v2 Pre-prod" gets the build by itself.
- **Source mirror:** `Qariah/mobile-app` `main` → `f7a5e15` (public; Gate 4 ✓). **Privacy policy:** qariah.org/privacy
  "Last updated: October 21, 2026" covers the notifications; Sprints 50 and 51 and the fix set have no privacy impact.
- **Fixed in 3747 (beyond 3718):** #220, #371, #374, #376, #377, #380, #384, PLY-13 (archived in `TECH_DEBT_ARCHIVE.md`,
  "3718 fix set closes").

Owner test cases for 3747: the tester guide https://claude.ai/artifact/BTRVaEYqofP21YHWVKvN8D (results saved in the page).
Only the checks that need a person stay there, about 36 min: UPG-05 with UPG-01 on iOS (your App Store app and data),
AUTH-04 with 51 or more notes, AUTH-07, AUTH-10 (your real account), BGA-05 (a phone call), LST-08 in landscape on a
real iPad (#384), and a finger scroll of the reflections popup (#387).
Agents ran the rest on 3747 (2026-10-29; evidence `~/claude/.scratch/3718-fixes/public-beta/owner-cases/`): test iPhone
#220 2/2, #374 Quick Surah and Continue Listening 2/2 each, PLY-13, RFL-03 list PASS; Pixel 3 PLY-13 (one- and two-surah
playlists), RFL-02, RFL-03 (list, offline) and STB-02 (2 h, PSS +8.9%, no crash) PASS. The RFL-03 empty message could
not show: every verse tried (44) has reflections on production. Found: #387, #388, #389.
Soak: STB-01 (agents, daily); STB-08 and NTF-10 wait for the PostHog reset on 2026-11-01 (the free plan is over its
event limit and drops new events).

Before production (`docs/operations/regression-test-plan.md` → "Production promotion gate"):
- iOS needs a new archive with `--prod` (the clean icon and the name "Qariah"). TestFlight refuses a second 3747 for
  3.2.2, so build it from a later `qariah-main` commit (the records PR adds commits) and say what changed since
  `7179314b`. Run `node scripts/asc-phased-release.mjs status --require` before the version goes to review.
- Android can promote the same AAB (3747) from beta to production with a staged rollout.
- Lower the PostHog flag `playback_health` (id 883663) first: it targets builds 1941 and above.
- Publish the source mirror again and check qariah.org/privacy at the production release.

## Public beta 3.2.3 (3763) (2026-10-30)

Owner decisions 2026-10-30: the first production release from `qariah-main` is **3.2.3**; the release notes are approved
(the update pages in chat, "LGTM"; What's New and the store text on the sign-off page
https://claude.ai/artifact/QAM8CXYCFBwaTiTBgYF6V1); a public beta now.

- **Source:** `qariah-main` `cfaa0c8e` (the PR #711 merge, tag `v3.2.3`), QF production. The app code is 3747 plus the
  release notes: the update pages show after a patch update (`branding.whatsNewOnPatchUpdate`), a fourth page points to
  Settings › Feedback › Help & Support, and What's New lists the changes since 3.2.1 (TECH_DEBT #390, resolved).
- **Android:** Play **beta** track, versionCode 3763, Edit `17968224134245911246` committed; it goes live after Play review.
  AAB and APK: `~/qariah-releases/qariah-3.2.3-3763-cfaa0c8e6.{aab,apk}`.
- **iOS:** `scripts/ios-archive.sh --upload --public-beta` (`com.qariah.app`, "Qariah PB"), Delivery UUID
  `3008d5ab-c04c-4052-81d6-1bae5152fd98`; archive
  `~/Library/Developer/Xcode/Archives/2026-10-30/Qariah-public-beta-3.2.3-3763.xcarchive` (3 widget fonts). The IPA has
  only the `qariah` and `exp+qariah` URL schemes. TestFlight group "Public Beta": see "External writes" for the review state.
- **Gates:** local CI on `cfaa0c8e` 7/7 (Jest: a worker crashed with SIGSEGV in `dkDeliveryFailures.test.ts`; the suite
  passes alone, 15/15). Android: the 3763 APK on the Pixel 3, smoke 4/4, 0 FATAL. iOS: a Release 3763 (telemetry off) on
  the test iPhone, smoke 4/4, no new crash log. The update pages opened by themselves after 3747 → 3.2.3 (Pixel), 3718 →
  3.2.3 and 3.2.2 → 3.2.3 in Arabic (emulator), and 3.2.2 → 3.2.3 (test iPhone).
- **Source mirror:** `Qariah/mobile-app` `main` → `6d86a00` (Gate 4 ✓). **Privacy:** no new data; qariah.org/privacy
  (October 21, 2026) covers it.
- **PostHog:** a drop filter for `Application Backgrounded`, `Application Became Active` and `Application Opened` (hog
  function `01a18fc6-1788-0000-2a84-ac05919585e7`) is live since 2026-10-30, for every build. Since 2026-10-31 three more
  drop filters are live: `$feature_flag_called` of `diagnostics_mode`, `reciter_profile_surahs_rendered`, and
  `app_backgrounded` under 3 s (ids in `planning/posthog-event-cut-proposal.md`). The source fixes are Sprint 52 item 7
  (TECH_DEBT #391).
- **Not run:** `stamp-fixed-in.mjs`: PR #711 names no GitHub issue (TECH_DEBT #390 only).

Owner test cases for 3763: the 7 checks of the 3747 guide (https://claude.ai/artifact/BTRVaEYqofP21YHWVKvN8D) apply to
3763 unchanged (the same app code plus the release notes); run them on 3763.

Before production: the owner cases; lower the PostHog flag `playback_health` (id 883663); an iOS `--prod` archive
from a later `qariah-main` commit (TestFlight refuses 3763 again for `com.qariah.app`) and the App Store 3.2.3 version
with phased release (`node scripts/asc-phased-release.mjs status --require`) and the approved store text; Android can
promote 3763 from beta to production with a staged rollout; publish the mirror again at the production commit.

## Production 3.2.3 (2026-11-01)

Owner, in chat 2026-11-01: "publish to all users. Use the 7 day ramp for iOS. Mirror it in Android", and "Push the
build once the quota resets". The release started after the PostHog quota reset (13:08 UTC).

- **PostHog:** events arrive again (13:10 UTC: 33 events in 30 min). The drop filters work: no SDK lifecycle events, no
  `$feature_flag_called`, no `reciter_profile_surahs_rendered`. The flag `playback_health` (883663) is at 10% (was
  100%), with the condition `$app_build gte 1941` kept; read back.
- **iOS:** a `--prod` archive of `qariah-main` `7bec559c`: 3.2.3 (3772) (the public beta 3763 took 3763 on the shared
  app record `com.qariah.app`). Since `cfaa0c8e` (3763), `7bec559c` adds only the rollout-mirror tooling (PR #715) and
  planning docs. Boot gate: smoke 4/4 on the test iPhone (Release, telemetry off). The IPA: name "Qariah", the URL
  schemes `qariah` and `exp+qariah` only, 3 widget fonts, telemetry on. IPA
  `~/qariah-releases/qariah-3.2.3-3772-7bec559c.ipa`; archive
  `~/Library/Developer/Xcode/Archives/2026-11-01/Qariah-3.2.3-3772.xcarchive`. Delivery UUID
  `c30aac56-09b6-4295-84a7-847b9b011c63`. App Store version 3.2.3 (`1268aff4-fdcf-407d-8faf-7f1093c375d2`): What's New
  is the approved store text, phased release created (INACTIVE), releaseType AFTER_APPROVAL;
  `asc-phased-release.mjs status --require` exit 0; review submission `e59bb7f2-2bfc-4247-b237-ecc1f76bfb76`,
  `WAITING_FOR_REVIEW`. Day 1 (1%) starts when Apple approves.
- **Android:** `scripts/play-rollout-mirror.mjs promote --from=beta --fraction=0.01` with the approved store text: Play
  production vc3763 `inProgress` 1%, vc2027 `completed` under it. Edit `06248358679598113796`, a plain commit (Play sent
  it for review itself). Read back in a new edit. Play serves it after Google approves it. No new boot gate: it is the
  same AAB as the public beta (smoke 4/4 on the Pixel 3, 2026-10-30).
- **The 7-day ramp on Android:** `androidMirror` in `docs/operations/active-rollout.json`. The Mac launch agent
  `com.qariah.play-rollout-mirror` runs `mirror --apply` every 6 hours and raises Android to the iOS rung (1, 2, 5, 10,
  20, 50, 100%), only up. Controls: `node scripts/asc-phased-release.mjs pause` holds both; halt in the Play Console
  stops Android at once.
- **Source mirror:** `Qariah/mobile-app` `main` → `9748013` (from `7bec559c`; Gate 4 ✓). **Privacy:** no new data since
  `cfaa0c8e`; qariah.org/privacy (October 21, 2026) covers it.
- **Not run:** the owner cases of the 3747/3763 guide have no saved results; the owner chose to publish. `stamp-fixed-in.mjs`:
  PR #711 names no GitHub issue.

At 100% on both stores: set `active` false and `completedAt` in `active-rollout.json`; run
`prod-close.mjs --from-rollout --dry-run` first; retire `release/3.2.0-pre-sdk56` and `hotfix/3.2.0-anr-splash` as
production lines (CLAUDE.md "Branch model").

## Owner decisions (GATE 2)

1. ~~**PLY-13:**~~ Decided 2026-10-26: stop, like other playlists. Done in the fix set.
2. ~~**Merge PR #700**~~ Done 2026-10-28 (`7179314b`).
3. **SEM-S3 (PR #699):** sign in on a prelive beta (the consent screen lists 9 fewer scopes), create/edit/publish a
   note, edit the reflection, favorite a reciter; then merge #699.
4. **Upstream texts:** approve `planning/upstream-drafts/roundup-380.md` (the wave-2 task posts it when wave 1 merges;
   it needs a change to allow a comment), `rfc-rotation-stage.md` (RFC-024, doc-only) and `apple-targets-294.md`
   (a comment on @bacons/apple-targets issue #201).
5. ~~**Landing PR [Qariah/qariah-landingpage#8](https://github.com/Qariah/qariah-landingpage/pull/8)**~~ Merged and
   deployed 2026-10-30 (`19b23533`, owner request). Share links open the app: Android verified on the Pixel 3 (3747),
   iOS checked on the test iPhone after a fresh install. Issue #516 closed.
6. **D6 (Reflections publish):** not measurable — the app sends no event (#369). Add an event first, or decide now.
7. **#308:** give `planning/pass-c/arabic-review/sprint-51-pack.csv` to the Arabic reviewer (226 rows; the word for
   "Qariah(s)" is row 1).
8. **The two ledger pins #109 and #112** (3.1.8, not served any more): unpin and close? (Lane I proposal.)

## Deferred to Sprint 52

1. Bucket B of the inventory (§4.4): #192, #215, #216, #221, #196, #222, #154, #164, #247, #290, #347, #264, #266, #214,
   #279, #288, #352, #291, #80, #305, #325, #260; #341 (after this beta, the first internal beta with the #289 move).
2. From this sprint: #372 (iPad open sheet on a turn), #373, #363–#370; from the fix set: #378, #379, #381, #382, #383,
   #386 (the #377 insets in an Arabic reader, from the review).
3. Carried: #308 review, #324 (iOS background run), #300, #294, the upstream wave 3 (§4.5 drafts + #35 reasons +
   RFC-024 if Osman says yes), server push (Phase 2) only with retention data, #233 after a `qariah-main` production
   release.
4. **#385 iPad layout — an owner decision at the Sprint 52 scope gate** (owner, 2026-10-26: decide from the number of
   iPad users). Option 2: remove or raise upstream's 720 pt tab column so each screen fills the area beside the sidebar
   (simulator screenshots for the owner first). Option 3: a full iPad design, mocks first, then a sprint of its own.
   iPad share on 2026-10-26: 7.1% of iOS installs, 6.0% of all installs with Android tablets
   (`~/claude/.scratch/ipad-usage/report.md`). #384 (the cut-off grid column) is fixed on `qariah/3718-fixes`.
5. **#531 "Memorize with me" reciter tag — build it in Sprint 52** (owner, 2026-10-27). The owner accepted the mocks
   (2026-10-26) and chose icon **A, "Recite aloud"**: a person with two sound waves, "a voice to repeat after". It
   replaces the repeat-arrows icon of the mocks, which looked like Shuffle or Repeat. Design:
   https://claude.ai/artifact/TF4JEPwBmeU9jTwscMHjUV (board 5, "Icon options"). Icon: 24 × 24 viewBox, no fill,
   stroke 2 (2.4–2.6 at pill sizes), round caps and joins, path
   `M12.5 8a3.5 3.5 0 1 1-7 0a3.5 3.5 0 1 1 7 0zM3 20c0-3.3 2.7-6 6-6s6 2.7 6 6M16.5 5.5a3 3 0 0 1 0 5M19.5 3a7.5 7.5 0 0 1 0 10`.
   Scope from the mocks: a yes/no catalog field that a curator sets in the ops console; the badge on the Listen cards,
   in the reciter lists and search (beside Follow Along), in the profile header and in the full player; the sheet that
   explains the tags, and a Settings row that opens it; two Listen-tab rows. At the scope gate, confirm the four open
   questions of the mocks (the name, a badge for "Listen with me", both tags on one Qariah, two rows or one). Run
   `upstream-first-refactor-check` before the catalog field and the rows; the field also needs the ops console and the
   four-key catalog write.
6. **Adopt and test four open PRs** (owner, 2026-10-30). Each one gets the sprint's Tier 2 gate and its own cases:
   - [#699](https://github.com/omar-zarka/qariah-v2/pull/699) SEM-S3, the unused QF OAuth scopes (draft). It needs a
     QF prelive sign-in on a build that has it.
   - [#703](https://github.com/omar-zarka/qariah-v2/pull/703) the Mushaf data load off the splash path.
   - [#704](https://github.com/omar-zarka/qariah-v2/pull/704) Lite mode step 1 for low-end Android phones (draft; its
     base is #703, so it merges after #703).
   - [#705](https://github.com/omar-zarka/qariah-v2/pull/705) the daily card judges Android freezes by build (scripts
     only).
7. **The in-app PostHog event cut** (TECH_DEBT #391), as the owner decides on the 2026-10-30 proposal. The server
   The four server filters (proposal steps 1, 7, 8 and the old-build part of 5) are live since 2026-10-31.

## New standing rules

Folded into CLAUDE.md "Standing rules": the widget-font guard; `CLOUDFLARE_ACCOUNT_ID` for wrangler; dry-run a store
reply; the integrated Jest run after the last lane merge; disk before a device lane; `rm -f` and `git push` in separate
commands.

## Review results

- Per lane: spec check + `feature-dev:code-reviewer`; every High/Medium fixed and re-checked.
- `/code-review` (high), whole branch: 3 findings, 2 fixed (`d3d01a4a`), 1 accepted (#368).
- `/security-review`: no finding at confidence 8 or more.

## Boot-gate result

Tier 2 PASS on both platforms at `01b2731c` (details in the retro): Android (Pixel 3, 3.2.2 (3716)) smoke 4/4,
regression 13/13, every sprint case; iOS (test iPhone, iOS 27) smoke 4/4, regression 14/15 (a flow fault, fixed),
QP-05–QP-08; iPad simulator RCP-06, #355, #339. Failures recorded as #371, #372, #373. A/B of the Control Center stop: not reproduced on either build (it was the end of the range).

## Owner test cases

**Agent run, 2026-10-26** (`~/claude/.scratch/sprint-51/ed-guide/`): an agent ran the owner parts of 18 of
these cases on the Pixel 3 (the 3718 APK) and the test iPhone (`01b2731c`): #277, WID-02, WID-03, WID-11 on the iPhone,
UPG-01 (Android, from vc2027), QP-06, QP-07, QP-10, QP-12, BGA-01, BGA-02, PLY-03, PLY-07, ROT-05, ROT-07, STB-03,
STB-07, AUTH-12 step 1 (Android). LNK-07 step 2 is checked from the beta archive: the share extension and the widgets
use `qariah-beta`. Failures: #374–#377, none caused by Sprint 51 (A/B against production and 3602). A person still
checks QP-11 and AUTH-01 to AUTH-05 (a password, a second account), BGA-04 and PLY-12 (headphones, the ear), and the
iOS lock-screen artwork; the tester guide: https://claude.ai/artifact/D6RraGszNEND76629VEDuZ. The list below is the
list before that run.

**Owner run, 2026-10-28** (the tester guide, iPhone, TestFlight 3718, QF prelive): 4 of 4 checks PASS, no notes.
QP-11, AUTH-01 to AUTH-05 (the AUTH-04 part with 51 or more notes stays for the RC), PLY-12 (owner part), BGA-04 and
the iOS lock-screen artwork. With the agent run above, every owner case for 3718 except the Stage 3 soak and the
"Run on the RC" list has a result. One more finding from the iPad: #384 (fixed on `qariah/3718-fixes`).

Owner test cases for 3.2.2 (3718) — the sprint's own checks first (about 1 h 15 min):
- **#277 (iOS):** airplane mode, cold start with a restored queue: the lock screen and Control Center show no Qariah
  controls; online, tap Play in the app: they come back.
- **LNK-07 step 2:** with the production app and the beta on one iPhone: share an audio file to "Qariah Beta", tap a
  beta widget, sign in on the beta, open `qariah://player` (the production app opens).
- **WID-11 (iOS device):** app in Arabic on an English iPhone: the four widgets show Arabic names and Quran text.
- **WID-02 to WID-09 (owner parts):** the widgets now have their fonts — check Ayah of the Day and Quick Surah render.
- **I18N-07:** a phone with the device language Arabic.
- **#350 (known FAIL, #371):** Clear cache on iOS leaves an empty card.
- **MSH-11 (#373):** switch on/off in List view a few times.
- **Stage 1:** QP-00 to QP-12 on Android (about 25 min), and the iPhone steps (about 15 min).
- **Areas** (touched or triggered: WID, RCP, PLY, LST, I18N, SRC, BGA, MSH, ROT, AUTH, RFL, LNK, NTF, STB, PERF):
  UPG-01, PLY-01, PLY-03 (iOS), PLY-04 (Android), PLY-07, PLY-08, PLY-12, BGA-01, BGA-02 (iOS), BGA-04, BGA-05, BGA-06,
  MSH-01, MSH-02, MSH-04, MSH-05, MSH-08, ROT-01, ROT-03, ROT-04, ROT-05, ROT-07, AUTH-01 to AUTH-06, AUTH-08, AUTH-09,
  AUTH-11, AUTH-12, LST-02, RCP-03, LNK-01, NTF-02, NTF-04, NTF-06 (iOS), EDG-06, EDG-10, STB-03, STB-07, PERF-03,
  PERF-05, PERF-08 — about 4 h.
- **Stage 3 soak:** STB-01, STB-02 (2 h), STB-08; NTF-10 (two nights).
- **Run on the RC:** UPG-05, AUTH-07 (#256 edit in place), AUTH-10, RFL-02, RFL-03, LNK-07 step 1 on the production
  IPA.
- Not applicable until the owner items O1/O4: CAR-01 to CAR-03.

## Builds

- **iOS:** TestFlight `com.qariah.app.beta` 3.2.2 (3718), Delivery UUID `bfd66063-7287-4104-ae64-11d9aabf15d8`, QF
  prelive, built from `16372e7d` (`VERIFY_FIX=1`: the committed native files still say 3367; the patch stayed out of git).
  Archive `~/Library/Developer/Xcode/Archives/2026-10-26/Qariah-beta-3.2.2-3718.xcarchive`. The widget-font guard: 3 fonts
  in the widget extension. LNK-07 step 1 on the IPA: URL types `qariah-beta` and `exp+qariah-beta` only;
  `BayaanURLScheme` `qariah-beta`.
- **Android:** Play internal versionCode 3718, Edit `09834643063813610754` committed, QF prelive, built from `16372e7d`.
  The widget-font guard: 2 fonts in the AAB. The Play global versionCode floor is now 3718, so a future
  `hotfix/3.2.0-anr-splash` build must derive above 3718.
- **Stamp (Step 14b):** `fixed-in:3718` on #532, #535, #555, #557, #603, #680; ledger lines in
  `docs/operations/triage-state.md`; 3718 is in `engagement.buildsToWatch`.

## External writes

- The App Store reply to review #600 (posted 2026-10-25).
- qariah-ops-console PR #25 merged and deployed to production (deployment `146c8451`, 2026-10-26).
- GitHub: PRs #662 and #592 merged; #536, #452, #453 closed; 6 issues closed (v1-only Play crashes); finding comments on
  #593, #594, #601, #677, #678, #603, #350; draft PRs #699, #700; landing PR Qariah/qariah-landingpage#8.
- TestFlight `com.qariah.app.beta` 3718 and Play internal 3718 (above); `fixed-in:3718` labels and comments on six issues.
- 2026-10-30, release 3.2.3: tag `v3.2.3` on `cfaa0c8e`; Play beta track 3763 (Edit `17968224134245911246`, in Play review);
  TestFlight `com.qariah.app` 3763 in the "Public Beta" group, What to Test set, Beta App Review submitted
  (`WAITING_FOR_BETA_REVIEW`; the internal group "Qariah v2 Pre-prod" has it now); source mirror `main` → `6d86a00`;
  PostHog transformation `01a18fc6-1788-0000-2a84-ac05919585e7` (drops the three SDK lifecycle events).
- No R2 write, no upstream post, no production change.

## ANR close-out (2026-11-07)

**Headline.** The Android stall on return from a long background listen is fixed on `qariah-main` and closed out. Retro: `planning/retro-anr-background-return-2026-11-07.md`.

**What landed.** PR [#748](https://github.com/omar-zarka/qariah-v2/pull/748) (merged 2026-11-04, `f3638022f`); the close-out PR (the review fix for four more queue readers, the lab test `scripts/lab/return-stall.sh`, catalog cases PERF-09 and PLY-14). PostHog flag `nonblocking_splash_v2` (914347) to every Android device (2026-11-03). Issue [thebayaan/Bayaan#506](https://github.com/thebayaan/Bayaan/issues/506) to Osman. No React Native report (owner).

**Builds (internal, QF prelive), on `qariah/anr-return-closeout` (= `qariah-main` `6a463c20b` + the review fix). Use 3943. 3942 lacks the #773 and #779 native patches: the worktree `node_modules` was installed before they landed (TECH_DEBT #401).**
- iOS TestFlight `com.qariah.app.beta` 3.2.4 (3943) from `f853c740d`, Delivery UUID `0704a6c8-8cac-40aa-867d-4fea9f0f537c`.
- Android Play internal versionCode 3943 from `f853c740d`, Edit `02308267088768170674`. APK: `~/qariah-releases/qariah-3.2.4-3943-f853c740d.apk`.
- Superseded, from `f0b0d1d7e`:
- iOS TestFlight `com.qariah.app.beta` 3.2.4 (3942), Delivery UUID `29ce195d-e7f1-43ed-ab2d-b10280a52f27`.
- Android Play internal versionCode 3942, Edit `09249610161762756763`. APK: `~/qariah-releases/qariah-3.2.4-3942-f0b0d1d7e.apk`.
- Issue #749 is stamped `fixed-in:3942`; 3942 is in `engagement.buildsToWatch`.

**Boot gate and cases:**
- Pixel 3, the 3943 APK: smoke 4/4, QP-05 PASS, QP-08 PASS (also PASS on 3942).
- Test iPhone, a Release build of `f853c740d` (telemetry off): smoke 4/4, QP-05 to QP-08 PASS (8/8; also 8/8 on `f0b0d1d7e`).
- Galaxy A10s, the 3942 APK (the same JS as 3943), PERF-09: playing 738 ms (limit 1,500 ms), paused 367 ms (limit 800 ms); the process survived both runs.

**Owner test cases.** None: the work has no owner case, and the agents ran every case above.

**Release notes.** The 3.2.4 entry in `data/changelog.json` already has "A smooth return after a long listen". An internal beta does not wait for the sign-off; a public beta or production needs the owner's approval of the screenshots (`qariah-post-sprint` Step 6.7).

**Deferred.** TECH_DEBT #396 (400–880 ms remains), #398 (the Mushaf screen), #400 (a system dialog holds the player UI). The Bayaan PR waits for Osman's answer on #506; it is a new port to the rewritten upstream player. Close #749 when Play vitals show the effect.
