# Handoff — Sprint 42 (Launch-candidate hardening + reliability + upstream maintenance)

**Closed 2026-07-14.** Branch `sprint-42-qariah-launch-hardening` (worktree `/Users/omarzarka/claude/qariah-v2-sprint-42`), base `sprint-41 @ cf1d9e46` — **stacks on the unmerged PR [#264](https://github.com/omar-zarka/qariah-v2/pull/264)** (the SDK-56 launch candidate). Companion docs: `planning/retro-sprint-42.md` (standing rules + process notes) + `planning/sprint-42-plan.md` + `planning/sprint-42-tasks.md`.

## State at close

- **Code:** the shipped-build SHA is **`8a85e5f0`** (7 execute-phase commits + the review-fix). Commits after it (the Maestro flow, the build# sync, the close-out docs) are non-runtime — beta 1651 on both platforms is byte-built from `8a85e5f0`.
- **Verification (all on the lock-exact dependency tree — see "dep-drift incident" below):** `tsc` 0 (needs `NODE_OPTIONS=--max-old-space-size=8192`; the 4 GB default OOMs on this tree) · **jest 175/175** (3 new stop-race regression tests) · eslint clean · branding-conformance (exact CI filter) PASS · URL-leak PASS · per-task two-stage reviews + whole-branch review (1 Important finding → fixed `8a85e5f0` + regression-tested).
- **Tier-2 boot-gate — Android RELEASE, device-verified on the physical Pixel 3 (`8BNX1CU9Z`): 5/5 Maestro smoke** (clean install of the lock-exact APK 1651; `00-launch`/`01-tabs`/`02-browse-to-play` #114 rows/`03-mushaf-open`/**`04-mini-player-close` — the new #266 flow**: play → ✕ → pill gone → replay works; 3m31s suite; 0 FATAL/ANR). Earlier same-build passes: emulator re-gate 4/5 + the #266 contract end-to-end via adb (`media_session` PLAYING → ✕ → *no* qariah session → replay PLAYING), and a first-pass gate that was later invalidated by the dep-drift discovery. iOS = release archive compile+upload (JS-parity; no native-dep change).
- **Internal beta (both platforms, built from `8a85e5f0`, build 1651):**
  - iOS `3.1.8 (1651)` on `com.qariah.app.beta` TestFlight — Delivery UUID **`73bc0b71-b3b2-46df-8496-aa84be2cfad4`** (prelive QF; 146.8 MB IPA)
  - Android `3.1.8 (1651)` Play **internal** track — Edit ID **`09942936936650296257`** (owner may need the manual **"Send for review"** in Play Console — S29 rule #6)
  - Durable APK: `~/qariah-releases/qariah-3.1.8-1651-8a85e5f0-lockexact.apk` (the same-named non-suffixed file was overwritten with identical lock-exact bytes, superseding the drifted-tree artifact)
  - No R2 mutation; DATA_VERSION unchanged (9).

## The dep-drift incident (read before trusting any sibling-worktree verification)

The sprint baseline had installed the undeclared test dep with `npm install --no-save --no-package-lock` — the `--no-package-lock` flag makes npm **ignore the lockfile for the whole resolution**, so `node_modules` silently upgraded every caret dep (expo 56.0.5→56.0.15, expo-modules-core 56.0.13→56.0.20, RNGH/RNScreens/reanimated patch bumps) with zero git diff. Every earlier verification (tsc/jest/first Android gate) ran against that unreproducible tree; `pod install` caught it via the `ExpoModulesCore … differs from Pods/Local Podspecs` error. Recovery: `npm ci` → re-add RNTL with `--no-save` only → re-verify everything → rebuild both platforms. Retro rule 5 has the full pattern + detection heuristic. `ios/Podfile.lock` picked up a 4-line SPEC-CHECKSUM refresh (prebuilt-tarball churn class, versions identical) — committed with the close.

## Also caught at close (tooling)

- **`ios-archive.sh` EXIT-trap restore is unreliable** — an aborted `--beta` archive left the full beta identity (bundle ids, "Qariah Beta", 3 icons) in the working tree while printing "Restored prod identity"; one build#-sync commit away from committing it onto the launch branch. TECH_DEBT **#178** (also: the script proceeds to xcodebuild past a failed internal pod install → misleading "workspace does not exist"). Repo verified clean at every S42 commit; `qariah-main` verified clean.
- **FloatingPlayer subtree invisible to `uiautomator dump`** — potential TalkBack blackout on the ✕/pause controls. TECH_DEBT **#179**; flow-04 selector visibility (Maestro's RN-side driver) recorded in the publish report.

## Regression-suite note (Step 6.5)

`.maestro/flows/smoke/04-mini-player-close.yaml` is NEW — the #266 contract as a standing Stage-1 step (play → `Close player` visible → tap → gone → replay works). Smoke suite is now 5 flows, **5/5 green on the Pixel 3**. Hardening the flow surfaced three reusable facts (retro rules 7–8): Maestro's directory run order is NOT alphabetical (04 ran first both suite runs); a **dirty launch's deferred `restoreSession` push can yank navigation mid-flow** (both suite-context failures were the app teleporting to the Mushaf browser mid-wait) → the flow uses `launchApp: {clearState: true}`; and **point-taps are device-fragile** (the first surah row sits at ~66% height on a Pixel 7 but ~70% on a Pixel 3) → rows are selected by the text regex `'\d+\. .*'`. `maestro hierarchy` proved `'Close player'` IS in Maestro's tree — the a11y concern (#179) is specifically about the OS-level tree (uiautomator/TalkBack), not Maestro.

## Owner-owed (GATE-2)

1. **Verify on a real device from the 1651 beta:** (a) #266 — lock-screen/Now-Playing teardown after ✕ + replay re-arms it (the native half the emulator can't fully prove on iOS); (b) #270 — iOS mini-player vertical centring inside the NativeTabs accessory (unrenderable in the build env); (c) #179 — a quick TalkBack pass: can a screen-reader user reach the mini-player controls?
2. Play Console **"Send for review"** for the internal track (if the upload landed committed-not-submitted).
3. Merge queue: PR #264 (S41) then the S42 PR stacked on it — or merge #264 and retarget S42's PR to `qariah-main`.
4. Standing carryovers: promote a healthy v2 → prod (master lever); flip `Qariah/mobile-app` PUBLIC (#161); RFC-020 code (#309); `UPSTREAM_SYNC_PAT` (#121); Bayaan merges of #305/#306/#310–#313.

## Carryover for the next sprint

- **TECH_DEBT #177** — upstream the #266/#270/#173 mini-player work + the `playOpId` guard to Bayaan (the guard fixes two races Bayaan has today: overlapping-play-taps double-play + `removeFromQueue` trailing-set clobber).
- **#174** (`sentryIndex()` invalid `90d` statsPeriod), **#175** (jest doesn't run `.mjs` script tests), **#176** (declare `@testing-library/react-native` — post-launch, touches the lockfile), **#178**, **#179** (above).
- **One-Player redesign** (TECH_DEBT #166) — #268/#269 folded there (owner GATE decision this sprint).
- T7's RFC-018 adoption stays owner-gated on Bayaan merging [#306](https://github.com/thebayaan/Bayaan/pull/306).
