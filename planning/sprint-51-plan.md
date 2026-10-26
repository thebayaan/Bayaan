# Sprint 51 — the release set (plan)

**Goal.** Make `qariah-main` ready for its first production release (3.2.2): fix the release blockers,
ship the five tester requests, clear the small-fix and operations backlog, and tidy the repo.

- Branch `sprint-51-qariah-release-set`, base `qariah-main @ 8a8bb9e2`. Worktree
  `~/claude/qariah-v2/.claude/worktrees/sprint-scope-blocked-items-bd4757`. Kickoff 2026-10-25.
- GATE 1: approved by the owner on 2026-10-25 (`qariah-sprint-run`). Input: `planning/sprint-51-backlog-inventory.md`.
- Sprint 52 (next): Bucket B of the inventory (§4.4). It starts when this sprint's PR merges.
- Out of scope: #531 (a design page is on the issue; feedback first), the App Store Connect analytics fetch
  (the engagement metrics session takes it), Bucket B.

## Owner decisions (GATE 1, 2026-10-25)

| Item | Decision |
|---|---|
| Version | 3.2.2. The owner sets the date at GATE 2. |
| #532 | List the reciters with complete surahs first, then the partial ones. |
| #535 | The app says "Qariahs" where it says "reciters". English through `i18n/overrides/en.json` or the `qariah` namespace; the Arabic word goes into the #308 review pack (never typed by hand). |
| #555 | Option 1: a tap on a surah in a curated category opens the list of every reciter with that surah (complete first). |
| #557 | When a surah ends, play the next surah by the same reciter. Skip a surah the reciter does not have. Stop after the reciter's last surah. A real queue item plays first. |
| #680 | A clear place to switch to the Arabic-only Mushaf. |
| TECH_DEBT #357 | An Android widget follows the app language. |
| TECH_DEBT #350 | Clear cache also clears the iOS Now Playing entry. |
| TECH_DEBT #277 | A remote Play (lock screen, headset) goes through `playerStore.play()`. |
| TECH_DEBT #256 | Edit a pulled reflection in place with QF `PATCH`, if a prelive probe shows that it works; else no change. |
| D5 | Keep the rotation stage in `components/mushaf/main.tsx`. Draft a doc-only upstream RFC; the owner approves the text at GATE 2. |
| D8 | Review-by 2027-01-15 for the boot-splash experiment (#223) and the three report-only probes. |
| SEM-S3 | Build it on its own branch; it merges after the owner's prelive sign-in check (GATE 2). |
| R2 | Keep "Follow my recitation": merge the records PR #662 (docs only). |
| R6 | The auto-sprint and the Mac fix loop stay off until the RC. |
| Upstream | §4.5 drafts wait for a wave 3. The round-up comment on thebayaan/Bayaan#380: final text at GATE 2; the wave-2 task posts it. |
| Rows | Keep #126, #127, #157 (the owner's Galaxy A10s arrives). Archive #139, #140, #151, #22. #327, #197, #96, #53, #107 unchanged. |
| #600 | Post the drafted review reply. |

## Stories

### S51.1 Release blockers
- TECH_DEBT #353 (iOS small and medium widgets render blank), #354 (iPad surah rows too wide), #355 (iPad
  sidebar starburst; use the PNG mark), #356 (no reciter photo in the mini player), #351 (Android Arabic sticky
  title), #339 (iPad player a11y labels), #340 (`localeCompare` tie), #357 (widget language), #188 (refuse an
  App Store submit without phased release), a #308 review pack.
- Acceptance: each row's fix path; device proof where the row is a render defect.

### S51.2 Tester requests
- GitHub #532, #535, #555, #557, #680, by the decisions above.

### S51.3 Owner-decided fixes
- TECH_DEBT #350, #277, #256.

### S51.4 Small fixes
- TECH_DEBT #344, #345, #346, #358, #176, #35, #278, #342, #348, #328, #276, #287.

### S51.5 Field-crash investigations
- GitHub #593, #594, #601, #677/#678, #603, and the Mushaf pink glyph #350 (GitHub). Fix only with a
  root cause; else record the finding on the issue.

### S51.6 SEM-S3 (own branch, held)
- Remove the unused QF OAuth scopes. Separate branch and PR; merge after the owner's prelive sign-in.

### S51.7 Upstream drafts (nothing posted in the run)
- The doc-only rotation-stage RFC (`qariah-rfc-author`), the final round-up comment text, the
  `@bacons/apple-targets` bug text (#294).

### S51.8 Operations
- Stamp the builds 2579, 2877, 2881, 3369, 3371, 3490, 3506; fix the card text about the Mac loop.
- #516: the `.well-known` PR in `Qariah/qariah-landingpage` (Play app-signing SHA-256 from the API).
- qariah-ops-console: merge and deploy PR #21; fix #343; check whether the token can make a Pages-only token (#16).
- Data for GATE 2: D6 (Reflections publish usage), #329 (the notifications holdout result).
- Record D8; add the Galaxy A10s to the device inventory.
- Post the #600 reply; merge #662 after its conflicts; merge #592 after a local check; close #536, #452, #453.

### S51.9 Housekeeping
- Archive the stale TECH_DEBT rows (inventory §5, plus #139, #140, #151, #22).
- Close the stale crash issues by the `docs/operations/triage-state.md` rules.

## Divergences planned
- #535 wording: `i18n/overrides/en.json` (no upstream locale edit). #355: through `config/branding` (no
  hardcoded brand). #557, #555, #532: run `upstream-first-refactor-check` first; default to a seam.
- Each new Qariah file owes a `DIVERGENCE_LEDGER.md` entry at close.

## Upstream PRs planned
- None posted in the run (drafts only, S51.7).

## Loop-drafted PRs to adopt
- None: no loop draft is open (the Mac fix loop is off).

## External-state-write claims
- TestFlight `com.qariah.app.beta` and Play internal (one build each, above 3506).
- qariah-ops-console production deploy (PR #21). GitHub issue closes and labels. App Store review reply #600.
- No R2 catalog write planned. No production change.

## Reserved counters
- TECH_DEBT #360–#379. DATA_VERSION unchanged (11). VERSION_CODE_OFFSET unchanged.

## Boot-gate plan
- Baseline: `qariah-boot-gate-verify` debug, both platforms, at the kickoff.
- Close: Tier 2 release gate on the Pixel 3 (or the emulator) and the test iPhone.

## Test cases

Areas from the path table of `docs/operations/regression-test-plan.md`; `qariah-sprint-execute` copies
the case ids of each area onto the tasks. Stage 1 (QP-00 to QP-12) always runs.

| Story | Areas | Extra cases |
|---|---|---|
| S51.1 | WID, RCP, PLY, LST, I18N | LNK-02, DEV-03, ROT-04, ROT-06, UPG-07, I18N-07 |
| S51.2 | LST, SRC, PLY, BGA, MSH, ROT, I18N | LST-04, I18N-08, I18N-09 |
| S51.3 | PLY, BGA, AUTH, RFL | UPG-05, AUTH-07 |
| S51.4 | LNK, NTF, PLY, BGA, CAR, STB | AUTH-01, SET-01, PLY-04 |
| S51.5 | MSH, ROT, RCP | — |
| S51.6 | AUTH | UPG-05 |

**Fired risk triggers:** a new or changed native module (widgets → WID, STB, PERF); an auth or sync change
(#256, SEM-S3 → AUTH, UPG-05, EDG-06, EDG-08, EDG-10). The production candidate trigger fires at the RC,
after GATE 2.
