# Sprint 46 — Pass B: CarPlay, Android Auto and native widgets (TECH_DEBT #240)

**Kickoff:** 2026-10-18 · **Branch:** `sprint-46-qariah-pass-b` · **Base:** `qariah-main @ e5c3d75d`
**Worktree:** `~/claude/qariah-v2/.claude/worktrees/loving-chatelet-dbeb8c` (the session worktree)
**Mode:** `qariah-sprint-run`, interactive. The owner approved GATE 1 on 2026-10-18.

## Goal

Absorb upstream Bayaan at exactly `fca03eed` (CarPlay, Android Auto, native widgets, RFC-021 seams) with a merge
commit, then ship an internal beta that passes Stage 2 on both platforms.

## Owner decisions at GATE 1 (2026-10-18)

| Item | Decision |
|---|---|
| Scope | Pass B, the Pass-B fixes, and the small UI fixes (#258, #265, #267, #250) |
| O5 widgets | A core set: `ContinueListening`, `ContinueReading`, `QuickSurah`, `AyahOfTheDay`, `LiveActivity`, `PlaybackControl` |
| O2 Siri | Off for now: `siri: false` |
| O6 brand mark | The agent traces the mark from the existing icon art. The owner checks it on the beta. |
| O1 CarPlay entitlement | `carPlayAudioEntitlement: false` until Apple grants it |
| O4 Android Auto | No Play Console opt-in |
| Car artwork | Keep Bayaan's CDN default for the internal beta. A TECH_DEBT row tracks an R2 mirror after Osman agrees. |
| O3 App IDs | Automatic signing (`-allowProvisioningUpdates`) registers `com.qariah.app.widget` and `com.qariah.app.beta.widget`. If Apple refuses, it becomes an owner item. |

## Collision check (kickoff Step 0.5)

- `Active`: none. `Closing`: PR #284 (Sprint 43, conflicting; search and reciter screens; no external writes in
  flight). The PR #507 row is stale: #507 merged with Sprint 45.
- Worktrees not in the manifest: `feat-qf-bff-base`, `fix-persist-hydration-guard`, `engagement-ops-dashboard`,
  `rfc-022-local-backup`, `repo-audit-cleanup`. None claims an external write.
- Result: no overlap. Branch off `qariah-main`.

## Stories

### S46.1 — B1 the merge (#240)
Merge exactly `fca03eed` in one merge commit. Resolve the conflicts by the plan
(`planning/upstream-absorption-carplay-widgets-plan.md` §6 B1). Port the `CarTemplateBuilder.swift` compile fix from
Bayaan #349 (Xcode 26.6 on this Mac). Keep `app.config.ts`; port `app.config.js` by hand. Regenerate the lockfile with
the repo tooling. Grep merged config objects for duplicate keys.
**Acceptance:** one merge commit with parents `e5c3d75d` and `fca03eed`; `tsc` and full Jest green.

### S46.2 — B1 native regeneration + #270 + #153
`expo prebuild` for iOS (with `LANG=en_US.UTF-8`) and Android. Verify each Qariah customization: the OAuth scheme
strip (#207), App Group, Sentry build phase, icons, ShareExtension, the widget target, the scene manifest, the
entitlements. Set `UIRequiresFullScreen: false` in `app.config.ts` (#270). Make `modules/qariah-anr-watchdog`
Android-only (#153).
**Acceptance:** the shipped IPA has only `qariah` and `exp+qariah` URL schemes; `UIRequiresFullScreen` is false in
the built app; debug builds launch on both platforms.

### S46.3 — Boot re-home (#243 item, #253)
Move Qariah's boot and ANR instrumentation into upstream's `services/appBoot.ts` (plan §7): `markBootStarted/Step/
Completed`, the furthest-step record, `cold_start_began` once per process with the #507 props, `slow-cold-start`, the
deep-link watchdog, the `nonblocking_splash_v2` controller, `deferNonCriticalBootServices`, `lazyOpenFeatureDbs`.
Replace the skipped `AppInitializer` characterization test with a Qariah one (#253).
**Acceptance:** Jest asserts the boot events and their order; the events fire on a device.

### S46.4 — B3/B4/B5 branding and widget config
`config/nativeWidgets.config.js` = the core set. `siri: false`, `carPlayAudioEntitlement: false`. App Intent strings
through `Localizable.xcstrings`. The traced Qariah mark (iOS imageset, Android `bayaan_mark` vector). Branding lint
allowlist for the module identifiers, plus a check for brand literals in `.swift`, `.kt` and `.xml`.
**Acceptance:** branding lint green; Jest config tests; on a device each shipped widget shows the Qariah name and mark.

### S46.5 — B2 iOS release tooling (+ #178)
`ios-archive.sh --beta` rewrites the widget bundle id too. The EXIT trap verifies its restore (#178 a) and the
second failure path (#178 b). `verify-version-sync.js` takes upstream's extension plist check.
**Acceptance:** a beta archive passes pre-flight and uploads; the working tree is clean after the trap.

### S46.6 — #254 local tsc heap
Exclude `ios/Pods` (and other native build trees) from `tsconfig.json`.
**Acceptance:** `npx tsc --noEmit` passes with the default heap while `ios/Pods` exists.

### S46.7 — #259 the last iOS regression flow
Make `settings-subscreens` platform-safe (testID or a visible back control, no `back`).
**Acceptance:** the regression suite passes on the Android emulator and the iOS simulator.

### S46.8 — #258 queue view has no remove ✕
Find the cause and fix it. Then run the device steps that did not run in Sprint 45.
**Acceptance:** RNTL test; on a device, the ✕ shows and removes a track, the only track, and the current track.

### S46.9 — #265 List + Horizontal mode in landscape shows a grey page
Size the page from the live window size.
**Acceptance:** a test; a device check on both platforms in both orientations.

### S46.10 — #267 Android sign-out sheet title under the tab bar
**Acceptance:** an RNTL test or a device screencap of Settings shows no sheet title.

### S46.11 — #250 `closeAccountCheck()` can remove the marker of a newer sign-in
**Acceptance:** a Jest race test.

### S46.12 — #280 reproduce the second Mushaf reader after a link and Back
Part of the deep-link checks at Tier 2. Fix it if it reproduces; else record the result on the row.

## Divergences planned

Fork config only (no upstream-code edits): `config/nativeWidgets.config.js` list, `Localizable.xcstrings`, the mark
assets, the `app.config.ts` plugin port, the temporary `CarTemplateBuilder.swift` fix (Pass C retires it), the boot
re-home in `services/appBoot.ts` (Qariah instrumentation hooks). Each gets a DIVERGENCE_LEDGER entry.

## Upstream PRs planned

None this sprint. Candidates for later: #265 and #258 if upstream has the same code.

## Loop-drafted PRs to adopt at close

None. Issues #457 and #516 have no open draft PR. PRs #452, #453 and #536 are not loop drafts; they stay open.

## Boot-gate verification plan

- Baseline: `qariah-main @ e5c3d75d` differs from `4c5c774b` only in docs. The Sprint 45 Tier-2 RELEASE gate r3
  passed on both platforms at `4c5c774b`, so it stands as the baseline.
- After S46.2: a debug launch on both platforms (boot-gate-lite).
- Close: `qariah-boot-gate-verify` RELEASE on both platforms, plus the Stage 2 agent cases below.

## Test cases

Risk triggers fired:
- **Upstream absorption** (S46.1) → the areas of every hand-resolved file, plus FLG.
- **Native module** (`modules/bayaan-car`, `modules/bayaan-widgets`, `targets/widgets`, plugins, `ios/`,
  `android/`) → STB, PERF; `modules/qariah-anr-watchdog` → STB-07, STB-08.
- **Auth or sync change** (S46.11, `services/userState/`) → AUTH, UPG-05, EDG-06, EDG-08, EDG-10.
- Probable **persisted-data migration** from upstream stores → UPG, EDG-01, EDG-02 (confirm from the merge diff).

Per story (the ids come from `docs/operations/regression-test-plan.md`):
- S46.1, S46.2, S46.3: every area of the hand-resolved files — expected PLY, BGA, MSH, ROT, LNK, FLG, UPG, STB,
  PERF; plus UPG-06, EDG-04, STB-07, STB-08, PERF-01 (`app/_layout.tsx`, `AppInitializer.ts`), AUTH-01 (scheme),
  DEV-03, ROT-04, ROT-06, UPG-07, EDG-20 (#270 iPad multitasking).
- S46.4: FLG; LNK (a widget tap opens `qariah://…`).
- S46.5, S46.6, S46.7: none (scripts, config, tests).
- S46.8: PLY.
- S46.9: MSH, ROT.
- S46.10, S46.11: AUTH, UPG-05.
- S46.12: LNK, AUTH-01.

Run order (risk): UPG, PLY, BGA, MSH, ROT, AUTH, FLG, LNK, STB, PERF. P0 cases on both platforms. New widget and
Live Activity checks are new cases (post-sprint Step 6.5 adds them to the catalog).

## Reserved counters

TECH_DEBT `#281`–`#295`. DIVERGENCE_LEDGER: dated sections (2026-10-18 onward). `DATA_VERSION`: no change.

## External-state writes

TestFlight `com.qariah.app.beta` (internal) and Play internal track, both QF prelive. Apple App IDs for the widget
extension through automatic signing. No R2 write. No upstream post.
