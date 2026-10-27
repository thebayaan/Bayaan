# Sprint 51 — backlog inventory and open decisions (2026-10-25)

## Answers first

1. **Status.** `DONE`. This file lists every open backlog item from seven sources, and sorts each
   item into one of four groups: your decision, your action, blocked on a third party, or agent work.
2. **What Omar must do.**
   - Pick the Sprint 51 goal (§1, R1). The recommendation is the release-candidate sprint.
   - Answer the decisions in §1 that you want to settle now. Write the code, for example "R3: #557 yes".
   - Nothing else is urgent. The owner actions in §2 have no deadline before 2026-11-22.
3. **Where each thing is.**
   - This file: `planning/sprint-51-backlog-inventory.md` in the worktree
     `~/claude/qariah-v2/.claude/worktrees/sprint-scope-blocked-items-bd4757` (not committed).
   - Sources: `planning/handoffs/handoff-sprint-50.md` "Deferred to Sprint 51", `TECH_DEBT.md`
     (about 145 open rows), the GitHub issues (167 open), the open PRs (qariah-v2, qariah-ops-console,
     thebayaan/Bayaan), `planning/divergence-audit-2026-10-24/README.md` §6 and §12, the memory files,
     `docs/operations/owner-actions.json`, the Daily card on issue #510 (2026-10-25).

**State on 2026-10-25.** Production did not change: iOS 3.2.1 (1718) and Android 3.2.1 (vc2027), both at
100%, both from the release lines. No sprint is active. Upstream `develop` did not move since 2026-10-19
(`5a813e23`), so no absorption is due. GitHub Actions starts no job until 2026-11-01.

---

## 1. Decisions only you can make

Each decision unblocks the work in its "Unblocks" column. "Rec." is my recommendation.

### R1. The Sprint 51 goal, and the first production release from `qariah-main`

| Option | What it holds | Rec. |
|---|---|---|
| **A. Release-candidate sprint** | The release blockers of §4.1, then an RC build from `qariah-main` with QF production, the agent half of Stage 2, and your owner case list. | **Yes** |
| B. Backlog sprint | The agent work of §4.2 to §4.4. No RC. | — |
| C. Tester-request sprint | The six tester requests of R3. | — |

A production release from `qariah-main` unblocks these items. Each one waits for it today:
- TECH_DEBT #233 (retire `release/3.2.0-pre-sdk56`), #239 (the card's "Logged in" step), #199 (turn
  `memoryProbe` on again), #207 (the splash force-reveal check), the snap-back port of PR #352.
- The 42 `awaiting-release` issues (32 of them also wait for the `nonblocking_splash` flag).
- The 3.2.2 store screenshot upload (PR #669 is merged; nothing is uploaded).
- Two things to do BEFORE that release: lower the PostHog flag `playback_health` (id 883663; it matches
  every build >= 1941 at 100%), and check that the App Store version has phased release (#188).

Also decide: the version name (3.2.2 or 3.3.0) and a target date. CLAUDE.md says "3.3.0 release date: TBD (owner)".

### R2. Sprint 49 "Follow my recitation" — keep it in Qariah or drop it

- Unblocks: PR #662 (draft, on hold) and the TECH_DEBT ids #331–#337 that it reserves.
- The feature is on upstream's `feat/recitation-follow-along`, not on `develop`. The beta 3402 on
  `com.qariah.app.beta` has it.
- Rec.: decide "keep" or "drop" now. If "drop", I close #662 and release the ids. If "keep", I merge #662
  as docs only, and the feature comes in when upstream merges it.

### R3. The tester requests (one TestFlight tester, builds 2025 and 3490)

| Issue | Request | Size | Rec. |
|---|---|---|---|
| #557 | After Al-Fatiha ends, play the next surah | Small (queue behaviour; upstream may have it — not checked) | Yes |
| #680 | A clear place to switch to the Arabic-only Mushaf | Small (discoverability) | Yes |
| #532 | List the reciters with full surahs first, then the partial ones | Small (sort order) | Yes |
| #535 | Say "Qariahs", not "reciters" | Copy only (`qariah` i18n namespace or overrides), but it touches many strings | Your call |
| #555 | Mix the reciters in the categories (now three reciters in each) | Catalog curation | Your call |
| #531 | Tag reciters as "memorize with me", and show two home rows for them | Feature, needs a design | **Sprint 52** — the owner accepted the mocks (2026-10-26) and chose icon A, "Recite aloud" (2026-10-27); see `planning/handoffs/handoff-sprint-51.md` |

### R4. Divergence audit leftovers (`planning/divergence-audit-2026-10-24/README.md` §6, TECH_DEBT #359)

| Item | Question | Rec. |
|---|---|---|
| D8 | Set kill dates for the boot-splash experiment and the three report-only probes | Set dates now; it simplifies the RC |
| D5 | The iOS rotation stage (~2,700 lines): keep it or drop it, after an agent moves it out of `main.tsx` | Keep (it fixes a real defect) |
| D6 | QuranReflect "Reflections" publish: keep or drop, from PostHog usage | Let an agent pull the usage first |
| D7 | Keep ambient sounds, word-by-word transliteration and highlights hidden | Hidden only if upstream B11 merges |
| SEM-S3 | Remove the unused OAuth scopes. It needs one prelive sign-in by you | Do it with the RC sign-in test |
| Round-up | Post the round-up comment on thebayaan/Bayaan#380 (draft: `adversarial.md` §B.0, drop item 3) | Post after wave 1 merges |

### R5. Product and operations decisions in TECH_DEBT

| Row | Question |
|---|---|
| #357 | Which language does an Android widget use: the app language or the device language? |
| #350 | After "Clear cache" on iOS, Control Center keeps an empty "Qariah" entry. Clear it or accept it? |
| #277 | A lock-screen Play after a failed offline restore plays nothing. Route it through `playerStore.play()`, or hide the remote controls? |
| #256 | An edit of a pulled reflection makes a new post and loses its likes. Accept it, or fix it with QF `PATCH`? |
| #329, Phase 2 | How to end the notifications experiment, and whether server push (Phase 2) starts. An agent can read the holdout result first. |
| #327 | A remote `announcements.json` for notices without a build: yes or no? |
| #197 | Re-encode the catalog audio (47 of 66 reciters at 192 kbps or more, 62 stereo)? Better after the `playback_health` data. |
| #96 | Split the Android beta into its own package `com.qariah.app.beta`, as on iOS? |
| #167 | The tree-wide prettier 3.8.1 reflow: which of the two options? |
| #53 | Ask QF for a public OAuth client now? You said "no QF email until we get to this". |
| #107 | Asset gating go-live (Tier 1 is built; the cutover is sequenced). Go, or keep it parked? |
| #22 | An external tester list in the planning docs: wanted? |

### R6. Automation

- The daily auto-sprint has a policy file but **no scheduled task** on this account. The Mac task
  `qariah-daily-triage-fix-loop` is disabled. So no loop drafts come, and nobody stamps new builds.
  Question: create the auto-sprint task again, or keep both off?
- The Daily card says "Build N has no fix record yet. The Mac loop records it itself" for 2579, 2877,
  2881, 3369, 3371, 3490 and 3506. That is false while the loop is off. An agent can stamp them (§4.3).
- Signals Phases 3–5 (daily email brief) stay paused. They need the paid Cloudflare Workers plan.
- GitHub Actions: wait for the reset on 2026-11-01 (your decision of 2026-10-25), or raise the limit now.

### R7. Old PRs and clutter

| Item | Question | Rec. |
|---|---|---|
| PR #592 | Hygiene report of 2026-10-15 (mergeable) | Merge after a local check |
| PR #536 | Card draft of 2026-10-04 (later card PRs replaced most of it) | Close |
| PRs #452, #453 | ANR drafts, parked since 2026-09-17 (Android ANR is 0.36%, under the 0.47% limit) | Close |
| 8 worktrees | Branches with no unique commits: four `signals-phase1-*`/`signals-anr-listens-build`, `privacy-policy-notifications`, `main-check-tested-runs`, `anr-score-1717`, `divergence-c8` | Remove |
| Main checkout | It is parked on `qariah/past-loading-first-screen`, 361 commits behind `qariah-main` | Switch it back to `qariah-main` |
| 118 crash issues | 76 `native-crash` and 42 `awaiting-release` issues, most for builds 1717 and 2027 | An agent closes the stale ones by the `triage-state.md` rules |
| Review reply | Post the draft reply to the ★3 review #600 ("post replies 1")? | Your call |

---

## 2. Your actions (physical, interactive, or a third-party post)

Each item was checked with a read-only call where a check was possible.

| Item | What | Check |
|---|---|---|
| Owner cases 3490/3506 | EDG-18 (VoiceOver and TalkBack), LNK-01, PLY-04 on Android, #350, then Stage 1 and the areas of the Sprint 50 handoff "Owner test cases". About 3 h, plus a 2 h soak and two nights for NTF-10 | Not checked: no result is on file, and the handoff lists them as owed |
| #308 | A native speaker reviews the Arabic that Sprint 47 ships (Samia Mubarak's name and bio, and the UI strings in `planning/pass-c/arabic-review/`). Needed before a production release with the Arabic UI | Open |
| #324 | NTF-10: install a TestFlight beta on your iPhone, then do not open the app for two nights | The test iPhone cannot install App Store-signed betas |
| #516 share links | The app ships `applinks:qariah.org`, but `https://qariah.org/.well-known/assetlinks.json` and `apple-app-site-association` return the site's HTML page. So share links open the web site, not the app. You must: (1) give the Play app-signing SHA-256 (Play Console → App integrity), (2) merge the landing-page PR that an agent writes (a merge deploys qariah.org) | Checked 2026-10-25 (HTTP 200, `text/html`). The SHA-256 from the Play API: not checked |
| ops-console PR #16 | Deploy on merge needs a Cloudflare token for Pages only | Not checked whether the current token can make one |
| #302 | Create an S3 API token scoped to the `qariah-backups` bucket | Open |
| Devices | #126, #127, #140, #157 need a Samsung phone on One UI 7 and a slow MIUI phone. Get them, or let an agent close the four rows | Open since June |
| Testers | #139 (the A55 diagnostic APK), #151 (two testers re-check the Bismillah report) | Open since June; propose close |
| #228 | Renew the Apple Distribution certificate. It expires 2027-05-07 | Re-check by 2027-02-07 |

These need only a "go" from you. An agent can do the rest:
- Merge and deploy qariah-ops-console PR #21 (#318, #322, #70 (b)). The `.env.local` token has Pages Edit.
- Lower the `playback_health` flag before the RC (production telemetry).
- Post review reply #600.
- File the `@bacons/apple-targets` bug (#294).

Done already (no action): the Play store text is correct on the live listing (checked 2026-10-25, en-US);
the privacy policy names the notifications (Qariah/qariah-landingpage PR #5, merged 2026-10-22); old links
on app.qariah.app redirect with 301 to qariah.org (checked 2026-10-25).

---

## 3. Blocked on a third party (watch only)

| Who | Item | It blocks |
|---|---|---|
| Osman (Bayaan) | Wave 1: #390, #391, #392 (posted 2026-10-24, CI green) | Wave 2 (9 branches; the task `qariah-upstream-wave2-trigger` posts them) |
| Osman | #380 hydration guard | Batch C9, TECH_DEBT #248 (2) |
| Osman | #362 `qfBffBase` (approved 2026-10-16, not merged); #363 RFC-022 | TECH_DEBT #249 |
| Osman | His answer on thebayaan/Bayaan#381 | TECH_DEBT #248 (3) and (4) |
| Osman | #389 mini-player rewrite | D2: then take upstream's `MiniPlayer` and `FloatingPlayer` (#359 (h)) |
| Osman | `feature/qf-integration` → `develop` | #245 (Pass D: adopt Bayaan's sync engine with a Qariah BFF), #251 |
| Osman | Open upstream feature PRs: TV (#371, #383, #385, #386), Moments (#387), QF content sync (#354, #355, #357) | The size of the next absorption |
| Osman (ask first) | #286: may Qariah copy the car and widget surah artwork off Bayaan's CDN? | Not asked yet; your decision to ask |
| You (parked) | thebayaan/Bayaan#317 (RFC-020 code) | You said you will come back to it |
| Quran Foundation | #53 public client (not asked), #18 token leak (reported), #67 (api-js #59), #99 (QuranReflect deep link) | — |
| Libraries | react-native-screens 4.30.0 (#349), expo-audio binder (#300) | — |
| Calendar | GitHub Actions on 2026-11-01. The App Store Connect analytics reports of 2026-10-18 expire after 35 days (from about 2026-11-22), and nothing reads them yet (§4.3) | — |

---

## 4. Agent work — sprint candidates

### 4.1 Release blockers for the first `qariah-main` production release (Option A core)

| Row | Defect | Size |
|---|---|---|
| #353 | iOS: every small and medium widget renders blank (High). It also blocks the iOS widget store frame | M |
| #354 | iPad: the reciter-profile surah rows are wider than the screen; "More options" is off-screen | S–M |
| #355 | iPad: the sidebar shows Bayaan's starburst. The repo has only PNG marks (`assets/branding/_source/`); send an SVG if you want a vector | S |
| #356 | The mini player shows no reciter photo (visible in every store screenshot) | S |
| #351 | Android, Arabic UI: the sticky profile title loses its first letter | S |
| #339 | iPad: the `TabletPlayer` controls have no accessibility labels | S |
| #340 | `localeCompare` tie in `data/translationCollections.ts` | XS |
| #357 | Android widgets keep English in the Arabic app: find the cause, then R5 | S |
| #188 | Refuse an App Store submit when phased release is not configured | S |
| #308 prep | One review pack with only the Arabic that nobody reviewed, so your reviewer step is short | S |
| RC | Build the RC from `qariah-main` (QF production, `com.qariah.app`), run Stage 1 and the agent half of Stage 2, and give you the owner case list | L |

### 4.2 Small fixes (Bucket A, Tier 1 or one device check)

- CI and tooling: #344 (the ESLint job name, with `scripts/configure-branch-protection.sh`), #345 (the sync
  updates the lint pin), #346 (`verify-catalog-urls.ts` uses the app's URL builder), #358 (a flaky 150 ms wait),
  #176 (declare `@testing-library/react-native`), #35 (13 lint candidates).
- App: #278 (22 files read the window size at module load), #342 (the beta and production apps share
  `qariah://`), #348 (the iOS 26+ notification-settings URL), #328 (the daily notice limit), #276 (dead URLs in a
  restored queue), #287 (Sentry in the headless Android Auto root).
- New single-event fatals (the loop queue): #593 (iOS `scrollTo` EXC_BAD_ACCESS), #594 (Android
  `pointerIndex -1`), #601 (Skia `TextLine` EXC_BREAKPOINT). Check the build and the stack before any fix.
- #677 and #678: the reciter-profile surah list stalled on production 3.2.1 (1 user). Check whether 3.2.2
  has the cause fixed.
- #350 (GitHub): the pink madd stroke in the Mushaf. It was deferred until the 3.2.0 rollout completed; it did.

### 4.3 Operations (other files, no app build)

- Stamp the builds 2579, 2877, 2881, 3369, 3371, 3490 and 3506 (`noFixBuilds` or `fixed-in`), and change the
  card text "The Mac loop records it itself" while the loop is off.
- The App Store Connect analytics fetch job: read the reports of 2026-10-18 before the first ones expire
  (about 2026-11-22). See `memory/project_asc_analytics_reports.md`.
- #516: the landing-page PR with `apple-app-site-association` (team id + both bundle ids) and
  `assetlinks.json` (needs your SHA-256, §2).
- #343: the ops console deletes files before the catalog write (qariah-ops-console).
- D6 data: QuranReflect publish usage from PostHog. #329 data: the holdout result of the notifications.

### 4.4 Bucket B (larger, or measure first)

- Persistence and restore: #192 (recover after a failed hydrate), #215, #216 (v1 restore counts), #221.
- Observability: #196 (iOS memory reads `resident_size`, not `phys_footprint`), #222 (tag lab runs at init),
  #154 (content-ready watchdog on the Listen tab), #164 (the lineage classifier in Sentry triage), #247.
- Performance and polish: #290 (widget rebuilds in the background), #347 (iOS later-load wait), #264 and #266
  (rotation flickers), #214 (Mushaf renderer follow-ups), #279, #288.
- Tooling: #352 (the iPhone driver: 6–10 s for each tap), #291 (the rest of the prebuild hardening), #80 (R8,
  needs its own QA time).
- i18n: #305 (widget strings), #325 (changelog in English only).
- Accessibility: #260 (Android full-player sheet; check it again after the Sprint 50 sheet change).

### 4.5 Upstream drafts that wait for your "go" for each post

#235 (draft B, Clear cache), #218 draft C (boot order, with #257 (3)), #257 (1) and (2), #268 (rotation stage
and `pageForSpread`), #123, #124, #135, #138, #168, #171, #220, #238, #309, #105, #118. Seven Qariah PRs are open
upstream now, and wave 2 adds nine. Rec.: hold these for a wave 3 after wave 2.

### 4.6 Later (trigger-gated, no action now)

#341 (after the first internal beta with #289 — the Sprint 51 beta), #349 (at react-native-screens 4.30.0),
#145, #104, #106, #108, #109 (with #107), #112, #128, #132, #147, #150, #152, #163, #165, #166, #34, #36, #49,
#56, #71, #111, #115, #137, #143, #182, #225 (after #70 reaches users), #239, #199, #233.

---

## 5. Stale rows to archive (TECH_DEBT hygiene)

An agent can move these to `TECH_DEBT_ARCHIVE.md` in one docs PR:
- #136 (a): the privacy policy is published (landing-page PR #5). (b) and (c), the store-console URLs: not checked.
- #177: marked RESOLVED, still in the open file.
- #180: merged upstream (#314) and absorbed by Pass A.
- #94: Play uploads through the API work (Sprint 50 committed Play edits; a token call worked on 2026-10-25).
- #146: local notifications shipped in Sprint 48; server push is the R5 "Phase 2" question.
- #186: its bundle no longer exists (RFC-020 left it on 2026-10-20). R1 replaces it.
- #105: three rows for one item. Keep one.
- #149, #129: monitor rows from June with no new signal.
- #92: check whether `qariah-post-sprint` Step 14 already enforces the post-close boot gate.

---

## 6. What did not run

- No code changed, nothing was committed, and no PR or comment was posted.
- I did not read every DIVERGENCE_LEDGER row. The 2026-10-24 audit reconciled the ledger with the code, so §1 R4
  and §4.5 use its result.
- I did not check the Play review state of public beta 3506, or the TestFlight Beta App Review of later builds.
- #557: I did not check whether upstream already has a "continue to the next surah" setting.
