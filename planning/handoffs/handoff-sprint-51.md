# Handoff — Sprint 51 (the release set)

## Status

- PR [#700](https://github.com/omar-zarka/qariah-v2/pull/700) (draft): `sprint-51-qariah-release-set` → `qariah-main`. Not
  merged: the owner merges it after GATE 2 (GitHub Actions starts no job until 2026-11-01; the gates ran locally).
- Held apart: draft PR [#699](https://github.com/omar-zarka/qariah-v2/pull/699) (SEM-S3, the unused QF OAuth scopes;
  base: the sprint branch), until the owner's prelive sign-in.
- Betas 3.2.2 (3718), built from `16372e7d`, QF prelive: TestFlight `com.qariah.app.beta`, Delivery UUID `bfd66063-7287-4104-ae64-11d9aabf15d8`; Play internal versionCode 3718, Edit `09834643063813610754` committed (no "NOT in review" warning). The Play global versionCode floor is now 3718.
- Production did not change: iOS 3.2.1 (1718), Android 3.2.1 (vc2027), both at 100%.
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

## Owner decisions (GATE 2)

1. **PLY-13:** a one-item user playlist continues to the next surah (the app cannot tell it from a single surah play;
   other playlists stop). Keep, or stop it?
2. **Merge PR #700** (after your look at the betas) — a merge commit, never squash.
3. **SEM-S3 (PR #699):** sign in on a prelive beta (the consent screen lists 9 fewer scopes), create/edit/publish a
   note, edit the reflection, favorite a reciter; then merge #699.
4. **Upstream texts:** approve `planning/upstream-drafts/roundup-380.md` (the wave-2 task posts it when wave 1 merges;
   it needs a change to allow a comment), `rfc-rotation-stage.md` (RFC-024, doc-only) and `apple-targets-294.md`
   (a comment on @bacons/apple-targets issue #201).
5. **Landing PR [Qariah/qariah-landingpage#8](https://github.com/Qariah/qariah-landingpage/pull/8):** merge it (a merge
   deploys qariah.org); share links then open the app.
6. **D6 (Reflections publish):** not measurable — the app sends no event (#369). Add an event first, or decide now.
7. **#308:** give `planning/pass-c/arabic-review/sprint-51-pack.csv` to the Arabic reviewer (226 rows; the word for
   "Qariah(s)" is row 1).
8. **The two ledger pins #109 and #112** (3.1.8, not served any more): unpin and close? (Lane I proposal.)

## Deferred to Sprint 52

1. Bucket B of the inventory (§4.4): #192, #215, #216, #221, #196, #222, #154, #164, #247, #290, #347, #264, #266, #214,
   #279, #288, #352, #291, #80, #305, #325, #260; #341 (after this beta, the first internal beta with the #289 move).
2. From this sprint: #371 (iOS Control Center, native patch), #372 (iPad open sheet on a turn), #373, #363–#370.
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
- No R2 write, no upstream post, no production change.
