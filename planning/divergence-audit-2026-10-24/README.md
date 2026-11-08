# Divergence audit — 2026-10-24 (Q4, with an adversarial review)

## Answers first

1. **Status.** `DONE`. Ten agents audited all 1,389 changed files. An adversarial agent then
   reduced their findings to one plan: 18 upstream PR bundles, 9 downstream batches and a QF path.
2. **What Omar must do.** Each item is a decision or a post to a third party. Agents can do the rest.
   - Decide on the round-up comment on [thebayaan/Bayaan#380](https://github.com/thebayaan/Bayaan/pull/380).
     The draft is in [`adversarial.md` §B.0](adversarial.md). Remove its item 3: #317 stays open.
     Nobody posted it.
   - Decide four product items (§6): delete the four disabled Listen rows (D1); accept upstream's
     mini-player spacing (D2) and Settings back arrow (D3); set kill dates for the boot-splash
     experiment and the three report-only probes (D8).
   - **Owner decisions of 2026-10-24:** post wave 1 (B1–B3); post wave 2 when wave 1 closes; run
     the downstream batches (§5); keep [thebayaan/Bayaan#317](https://github.com/thebayaan/Bayaan/pull/317)
     open (the owner will come back to it).
   - Fix the Play store text. `android/app/src/main/play/listings/en-US/full-description.txt` says "We
     don't ask you to sign in" and "The only network calls Qariah makes are to fetch audio and to report
     anonymous crash reports". Both have been false since Sprint 11 (QF sign-in, PostHog, the catalog).
     The live Play listing: not checked (this audit read only the repo copy).
   - SEM-S3 (the unused OAuth scopes) needs one prelive sign-in by you before it can merge (TECH_DEBT #359).
3. **Where each thing is.**
   - This report: `planning/divergence-audit-2026-10-24/README.md`. Execution status: §12.
   - The adversarial review (the plan): `planning/divergence-audit-2026-10-24/adversarial.md`.
   - The ten phase-1 reports, the agents' brief and the script reference table: the same folder (§11).
   - The upstream waves: `planning/upstream-drafts/waves.md`.
   - The ledger: `DIVERGENCE_LEDGER.md` (the audit entry, one entry for each batch, and the execution entry).

## 1. Impact in five sentences

- Qariah's history holds 78 generic fixes to inherited code. Qariah sent 13 of them upstream. The
  rest group into 18 upstream PR bundles.
- Nine upstream PR branches were prepared on 2026-10-02 and never posted. They are now 744 commits
  behind upstream.
- About 2,500 lines of divergence can go downstream with no upstream help, most of them with Tier 1
  checks only.
- Upstream builds its own QF integration on `feature/qf-integration`. When it lands, it will conflict
  with Qariah in 26 files, so Qariah must move its QF code out of the shared files first.
- The divergence grew 14% since the 2026-10-12 simplify review: 150 → 211 files. The four upstream
  absorptions brought most of the growth.

## 2. Method and coverage

- Base: `qariah-main` `11f77f38` against `upstream/develop` `5a813e23`. The merge base is the
  upstream tip, so Qariah is 0 commits behind and `git diff upstream/develop 11f77f38` is exactly the
  divergence.
- Phase 1 had ten read-only agents. Eight audited one area each, hunk by hunk, with no access to the
  ledger (the Sprint 23 rule). One audited the history: all 188 fix commits that touch upstream files.
  One reconciled the ledger with the code.
- Phase 2 had one adversarial agent. Its goal was minimum divergence. It removed duplicates, attacked
  each "keep" and each "upstream it" verdict, probed the prepared branches with `git merge-tree`, and
  checked the top claims in upstream's code.
- The orchestrator then checked six claims again. All six held (§9).
- Coverage: all 282 modified, deleted and renamed upstream files, and every Qariah-only file in an
  upstream-shaped directory. Brand images and planning documents were grouped, not read one by one.
- Brand strings: `bash scripts/check-branding.sh` passes. The skill's raw `grep` gives 447 lines, but
  they are identifiers, imports and comments that the CI check allows.

## 3. New findings

1. **Nine prepared upstream branches were never posted.** `origin/upstream-pr/{audio-load-path,
   branding-name-sweep, consume-feature-flags, mushaf-layout-fixes, skia-deferred-dispose,
   small-fixes-bundle, startup-timeouts, store-selector-freeze-r3, timestamp-has-source}`, all from
   2026-10-02. Three more drafts exist only as local branches: `upstream-draft/s45-{218,235,237}`.
   §4 gives a verdict for each one.
2. **Upstream builds its own QF integration.** `upstream/feature/qf-integration` is 110 commits ahead of
   `develop` and 254 behind. Its last commit is from 2026-10-12. It conflicts with `develop` in 12
   files and with `qariah-main` in 26 files (14 of them caused by Qariah).
3. **Favourites never come back from QF.** `pullQfStateIntoCache()` fills cache tables that no code
   reads (`getCachedPreference`, `getCachedReadingSession` and `getCachedBookmarks` have no callers). A
   user who reinstalls gets no favourites back. TECH_DEBT #245 (d) assumes a working favourites sync.
4. **Upstream fixed #364 on its own** in `699dccb5` (2026-10-12). Qariah can drop its copy, about 130
   lines in inherited files and 220 in Qariah files.
5. **Upstream churn sets the cost, not the line count.** Three files hold 1,155 Qariah lines, and
   upstream changed them 60 times since July: `components/sheets/VerseActionsSheet.tsx`,
   `components/mushaf/main.tsx` and `app/_layout.tsx`. `services/audio/ExpoAudioService.ts` holds 411
   lines but had 1 upstream commit, so it costs little at merge time.
6. **Comments are 31% of the added lines** (3,147 of 10,209) in inherited files.
7. **Upstream's own builds get a wrong version.** `git describe --tags upstream/develop` returns
   `v2.3.0-1809-test`. Qariah's `--exclude '*-*'` fix (Sprint 48) is a one-line upstream fix.
8. **Upstream pins `react-native-screens` `~4.29.0`.** Version 4.30.0 fixes the dropped tab tap on iOS
   26.1+ (QP-08). Upstream needs the bump. Qariah can then delete its 84-line patch.
9. **The ledger had 38 stale rows of 135**, 9 stale notes and about 40 stale audit-log statuses. 15
   diverged files had no row. The ledger is now corrected (see `ledger_reconcile.md` for the evidence).
10. **Qariah asked Osman in [thebayaan/Bayaan#381](https://github.com/thebayaan/Bayaan/issues/381)
    (2026-10-17)** whether he still wants the flag and catalog wiring PRs. It has no answer. Three
    bundles wait on it.

## 4. Upstream PR queue

Osman merged 67 of the 75 PRs that Qariah sent. He declined two seams that had no RFC and two PRs that
newer work replaced. Small one-file fixes merged in 7–16 days; large PRs stall. So the plan keeps at
most 6 Qariah PRs open upstream. Today 4 are open. #317 stays open (owner decision), so wave 1 makes 7.

"Lines retired" counts the inherited lines that Qariah stops carrying when upstream merges the PR.

| # | Wave | Bundle | Branch | Lines retired | Checked in upstream code |
|---|---|---|---|---|---|
| B1 | 1 (now) | `removeFromQueue` leaves the controls dead (Osman asked for it); a car cold start hangs widget Play | `upstream-draft/s45-237`, clean | ~78 | yes |
| B2 | 1 (now) | Fatal iOS crash when the Mushaf rotates (Skia dispose before queued draws) | `upstream-pr/skia-deferred-dispose`, 2 conflicts | ~36 | yes |
| B3 | 1 (now) | Play-tap freeze: SurahItem and 9 whole-store subscriptions (Osman asked for it) | `upstream-pr/store-selector-freeze-r3`, trim 1 hunk | ~86 | yes |
| B4 | 2 | After "Clear cache", playback stays dead until a restart | `upstream-draft/s45-235`, 1 conflict | ~45 | yes |
| B5 | 2 (ask) | `react-native-screens` 4.30.0 | none; ask in the round-up | ~25 + patch | pin yes |
| B6 | 2 | A root render crash shows a white screen and never reaches Sentry | new | ~185 | yes |
| B7 | 2 | Mushaf phone landscape: cutout, blank pages 1–2, clipped labels (drop the #364 part) | `upstream-pr/mushaf-layout-fixes`, trim | ~210 | yes |
| B8 | 2 | Version derive, Jest sqlite temp leak (1 GB per run), tsc heap, broken issue templates | new | ~117 | yes |
| B9 | 2 | Finish two accepted seams: `hasSource()` timestamps; `appStoreId` + `githubUrl` | `timestamp-has-source` + `branding-name-sweep`, trim | ~23 | yes |
| B10 | 2 (ask) | Remove the unused microphone permission | new | ~3 | yes |
| B14 | 2 | What's New button outside the card on iPad; dead route entries | rewrite of `small-fixes-bundle` | ~150 | code yes |
| B11 | 3 (after #381) | RFC-007 follow-on: Bayaan reads its own flags (2 PRs) | rewrite of `consume-feature-flags` | ~250 | yes |
| B12 | 3 | RFC-011 code: Continue Reading history size | new | ~89 | no |
| B13 | 3 (after #381) | RFC-007 follow-on: `branding.catalog` source | new | ~110 | yes |
| B15 | 3 (after #389) | Accessibility: player, sheets, Browse, Mushaf settings | new | ~250 | no |
| B16 | 3 | Player load path: restore the saved queue, restore seek, boot order | `s45-218` + `a5c57179` + new | ~600 | no |
| B17 | 3 | Seam for release content (changelog, onboarding pages) | new | ~350 | n/a |
| B18 | 3 | Bounded init steps; feature databases open on first use | `upstream-pr/startup-timeouts`, clean | ~100 | yes |

- **Status (2026-10-24):** wave 1 is posted as
  [thebayaan/Bayaan#390](https://github.com/thebayaan/Bayaan/pull/390) (B1),
  [#391](https://github.com/thebayaan/Bayaan/pull/391) (B2) and
  [#392](https://github.com/thebayaan/Bayaan/pull/392) (B3). Wave 2 is prepared as 9 branches (B8 is two
  PRs). See `planning/upstream-drafts/waves.md`.
- **Hold until `feature/qf-integration` lands:** everything in the verse sheets, the notes screens and
  Settings, and the annotation write events.
- **Hold until #389 merges:** B15, the player half of B11, and every mini-player item.
- **Drop:** most of `upstream-pr/audio-load-path`. Its event-driven load wait is not a proven fix, and
  it caused QP-07. Keep only `a5c57179` for B16.
- `adversarial.md` §H lists each rejected candidate, with the reason in one line.

## 5. Downstream simplification batches

Each batch is one Qariah PR. Low risk goes first.

| Batch | What | Inherited lines | Qariah lines deleted | Gate |
|---|---|---|---|---|
| C1 | Reverts of comment-only, lint-only and type-only drift; dead heroes; the `reciterCollections` block to a Qariah file; Qariah-only flags out of `config/featureFlags.ts`; tab labels to `i18n/overrides` (before #387) | ~1,160 | ~50 | Tier 1 |
| C2 | Adopt upstream's #364 fix; dead manifest lines; `Info.plist` indent; the #234 Mushaf settings change in two lines instead of a 160-line re-indent | ~380 | ~220 | Tier 1 + boot gate on both platforms |
| C3 | Delete the write-only QF cache and dead QF paths; move the Settings sections out; unused OAuth scopes | ~350 | ~1,000 | Tier 1 + one prelive sign-in (owner) |
| C4 | Move the verse-notes and Reflections code out of the sheets (575 → ~90 lines) | ~485 | 0 | Tier 1 + device check of the note flows |
| C5 | Move the telemetry out of the player files | ~185 | 0 | Tier 1 + boot gate |
| C6 | Comment diet: one line for each narrative comment in an inherited file | ~1,000 (estimate) | — | Tier 1, after C1–C5 |
| C7 | `app.config.ts` back to `app.config.js` (before the QF branch lands); the `ios-archive.sh` wrapper; one Qariah CI workflow; dead one-off scripts | about neutral | ~2,500 script lines | Tier 1 + `ios-archive.sh --dry-run` + one beta archive per platform |
| C8 | The owner deletes from §6 (D1–D3) | ~210 | ~650 | Owner decision + boot gate |
| C9 | After #380 merges: upstream's guarded storage in 17 stores | ~100 | ~300 | Tier 1 + boot gate |

The adversarial agent also found moves that the area agents missed: the flags move (C1), the two-line
form of #234 (C2), the comment diet (C6), and Qariah test cases moved out of upstream test files into
`*.qariah.test.ts` files (about 800 lines, add to C1).

## 6. Accept upstream behavior or drop a Qariah feature

| # | Item | Effect for Qariah users | Verdict |
|---|---|---|---|
| D1 | Four disabled Listen rows and their code | None: all four rows are off | Delete (owner) |
| D2 | Mini-player spacing (#270, #421) | iOS 26 accessory content sits about 3 pt low, as in Bayaan | Accept upstream (owner) |
| D3 | Bold Settings back arrow | Upstream's back control | Accept upstream (owner) |
| D4 | Mushaf text controls in page view (#234) | None | Keep, in two lines (C2) |
| D5 | iOS rotation stage (~2,700 lines) | Without it, each iOS rotation shows about 300 ms of bad frames | An agent tries to move it out of `main.tsx` first; then the owner keeps or drops it |
| D6 | QuranReflect "Reflections" publish | Users lose public posting from the app | Owner decides before the QF adoption, from PostHog usage; C4 makes either answer cheap |
| D7 | Ambient sounds, word-by-word transliteration, highlights (hidden by flags) | Users see three more Bayaan features | Keep hidden only if B11 merges |
| D8 | Boot-splash experiment and three report-only probes | None | Set kill dates (owner) |
| D9 | Small product changes in low-churn files | — | Keep |

## 7. The QF path

| Action | What | When |
|---|---|---|
| Delete now | The write-only QF cache, the dead pull (5 QF calls on each sign-in), dead bookmark and collection paths, dead QuranReflect wrappers (about 900 lines) | C3 |
| Keep | The favourites push and the reading-session push | — |
| Freeze | Notes sync and restore, posts restore, the account check, the v1 restore, `services/auth`: bug fixes only | Until the QF adoption |
| Pre-shape | C4, the Settings move-out, sync side effects out of the stores, `app.config.js`, B12, a `qf_note_id → remote_id` migration plan | This quarter |
| Ask Osman | A rough merge date for `feature/qf-integration`; merge #362 into it now | In the round-up |
| Do not | Build the BFF, write the reflections RFC, or port anything onto the feature branch before it reaches `develop` | — |

## 8. Divergence target

Metric: modified inherited text files, without planning, docs, scripts, `.claude`, `.maestro`, assets,
lockfiles and `*.pbxproj`. Only "now" is measured. The other rows are estimates (±15%).

| Point | Files | Changed lines |
|---|---|---|
| Now (`11f77f38`) | 211 | 12,257 (+10,209 / −2,048) |
| After C1–C5 | ~191 | ~9,700 |
| After C6 and C8 | ~190 | ~8,490 |
| After waves 1–2 merge, and C9 | ~159 | ~7,430 |
| After wave 3 merges | ~145 | ~5,680 |
| After the QF adoption | ~140 | ~5,430 |

A realistic target for the end of the quarter is about 165 files and 7,500–8,000 lines. Each upstream
absorption added 6–22 files, and Osman's #389, #387 and #371 (TV, +49,838 lines) and the QF branch come
next. The 211 count also leaves out the `app.config` and `Info.plist` delete-and-add pairs, so the real
divergence is larger.

## 9. Corrections and checks

The adversarial agent corrected 19 phase-1 claims (`adversarial.md` §F). The main ones:

- Upstream's mini player does not clip the artwork. Qariah's #270 padding caused the clipping. Drop FIX-U19.
- Do not send the `POST_NOTIFICATIONS` playback request upstream: Android 13 exempts media notifications.
- Do not send the `BottomSheetModal` fix upstream: upstream never imports that file.
- `upstream-pr/startup-timeouts` merges into current upstream with no conflict.
- `upstream-pr/small-fixes-bundle` holds a commit and its own revert, and two Qariah-only commits.

The orchestrator checked these claims again with read-only calls:

| Claim | Result |
|---|---|
| `git describe --tags upstream/develop` gives `v2.3.0-1809-test` | Holds |
| Upstream pins `react-native-screens` `~4.29.0` | Holds (Qariah too, with the patch) |
| The QF cache has no readers | Holds: no caller outside the definitions |
| The owner verified the #458 crash fix on build 2025 | Holds (issue #458, comment of 2026-09-25) |
| Issue thebayaan/Bayaan#381 has no answer | Holds (open, 0 comments) |
| Osman merged most Qariah PRs | Holds: 67 merged, 4 closed, 4 open of 75 |

## 10. Steps that did not run

- No upstream PR was posted, and no comment either. Both are owner decisions.
- No code changed. The batches in §5 are a plan, not a diff.
- No build and no device check ran. This audit only read code.
- Nobody tested the Arabic RTL scroll fix (TECH_DEBT #314) on an upstream iOS build, so it is not in the queue.

## 11. Detailed reports

| File | Content |
|---|---|
| `adversarial.md` | The plan: branch verdicts, queue scores, batches, drop list, QF path, corrections, target, rejected items |
| `fix_archaeology.md` | 188 fix commits by history: 78 generic, 13 sent upstream, 27 candidates |
| `player_audio.md` | Player, audio, car, widgets (PLY) |
| `mushaf.md` | Mushaf reader (MSH) |
| `shell_boot_obs.md` | App shell, boot, observability, analytics (SHL) |
| `listen_ui.md` | Listen tab, browse, reciter profile, data (LSN) |
| `sheets_settings_data.md` | Sheets, notes, Settings, stores, databases (SHT) |
| `native_build.md` | Android, iOS, plugins, patches, packages (NAT) |
| `seams_qariah_only.md` | Branding, flags, auth, user state, i18n (SEM) |
| `tooling.md` + `tooling-refs.tsv` | Scripts, CI, `.claude`, `.maestro`, with a reference count for each script (TL) |
| `ledger_reconcile.md` | The ledger compared with the code, the upstream PR queue, the trend |
| `BRIEF.md` | The brief that every phase-1 agent followed |

Some reports name `(session scratch list)` files. Rebuild them with
`git diff --name-status -M upstream/develop 11f77f38`.

## 12. Execution status (2026-10-24)

**Closed 2026-11-08.** The final state, the metric after the close and the lessons are in `retro.md` in this folder.

The owner decided on 2026-10-24: post wave 1 now, post wave 2 when wave 1 closes, run the downstream
batches, and keep thebayaan/Bayaan#317 open.

### Upstream

| Wave | State | Where |
|---|---|---|
| 1 | Posted, CI green, waiting for review | [thebayaan/Bayaan#390](https://github.com/thebayaan/Bayaan/pull/390) (B1), [#391](https://github.com/thebayaan/Bayaan/pull/391) (B2), [#392](https://github.com/thebayaan/Bayaan/pull/392) (B3) |
| 2 | Nine branches on `omar-zarka/Bayaan`, not posted | `planning/upstream-drafts/waves.md`; the scheduled task `qariah-upstream-wave2-trigger` (daily 10:17) posts each clean branch when #390–#392 are all merged, and asks the owner if one closes without a merge |

### Downstream

| Batch | PR | Gate |
|---|---|---|
| C1 reverts and moves | [#685](https://github.com/omar-zarka/qariah-v2/pull/685) merged | Tier 1 |
| C2–C5 (QCF + native, QF dead code + Settings, verse notes, player telemetry) | [#686](https://github.com/omar-zarka/qariah-v2/pull/686) merged | Tier 1 + device gate on the Pixel 3 and the test iPhone |
| C7 `app.config.js` and tooling | [#687](https://github.com/omar-zarka/qariah-v2/pull/687) merged | Tier 1 + `expo config` equivalence + both archive scripts + device gate |
| C6 comment diet | [#688](https://github.com/omar-zarka/qariah-v2/pull/688) | Tier 1 + AST equality for 113 files + the device gate of #687 on the same head |

Metric (modified inherited text files): **211 files, 12,257 lines → 193 files, 7,147 lines (−42%)**.
The plan's target for the end of the quarter was about 165 files and 7,500–8,000 lines.

### Deferred (TECH_DEBT #359)

- C8 (D1–D3) waits for the owner's decisions.
- C9 waits for Bayaan #380.
- SEM-S3 needs an owner prelive sign-in.
- NAT-S2 (React Compiler) needs PERF-01 and a Tier-2 run.
- TL-S6 must keep the CI check names.
- PLY-S9 and PLY-S10 wait for a device probe and for upstream #389.

### Side effects to know

- `scripts/android-archive.sh` uploaded JS source maps to Sentry for release 3594, which never shipped.
- The test iPhone stayed signed in to the owner's QF prelive account, so the signed-in note checks did not run on iOS.
