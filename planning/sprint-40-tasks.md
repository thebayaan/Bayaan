# Sprint 40 — Task plan (SDK 55→56 upstream absorption)

Decomposed from `planning/sprint-40-plan.md`. Durable resume tracker (checkboxes = progress).

**Execution note:** this sprint is a monolithic `git merge upstream/develop` on a single working tree. The isolated-subagent-per-task model (hard-rule #10) does NOT fit — the merge state lives in this worktree and needs broad cross-file divergence context. So the merge (Tasks 1–3) is orchestrated in-tree by the main agent; well-scoped mechanical sub-parts (the code-migration sweep) may use a serial subagent; the two-stage review (self spec-compliance + `feature-dev:code-reviewer` over the diff) still applies at close of the build phase.

---

### Task 1: Merge `upstream/develop` + resolve the clear-cut conflicts (assets, Play listing, deleted files, deps)

**Story:** S40.0 · **Files:** `package.json`, `package-lock.json`, 11× `splashscreen_logo.png`, `android/app/src/main/play/*`, `app.config.js` (deleted), `ios/ExportOptions.example.plist`, `ios/Bayaan/Info.plist`
**Change:** `git merge --no-ff upstream/develop`. Resolve the mechanical conflicts: splash PNGs + Play listing → `--ours` (keep Qariah). `app.config.js` → keep deleted (`git rm`). `package.json` → take upstream SDK-56 base, re-add fork-only deps (`@quranjs/api`, `expo-auth-session`, `expo-secure-store`, `mongodb`, `svg-path-bbox`) + keep Qariah scripts (`android` Java-21, `bootstrap`, `publish-trending`); `expo-auth-session`/`expo-secure-store` bumped to SDK-56 via `expo install` in Task 2. `package-lock.json` → regenerate via `npm install` in Task 2 (don't hand-merge). Investigate `ios/Bayaan/Info.plist` + `ios/ExportOptions.example.plist` (upstream removed the latter).
**Acceptance (Tier 0):** no conflict markers in the resolved files; `git status` shows the merge in progress with only Task-2/3 files remaining.
**Functional acceptance:** data-contract — `node -e` parse of `package.json` (valid JSON, fork-only deps present, scripts preserved); visual confirm splash/Play = Qariah's via `git diff --stat`.
**Fork-discipline flags:** external-state = none (local merge); splash/Play/branding must stay Qariah's; new files from upstream (download-all #307, adhkar script) owe a DIVERGENCE_LEDGER note at close.

- [x] Task 1 — merge `ef76c617`
- [x] Task 2 — SDK-56 install + iOS prebuild regen + patches `0fb6b0a6`
- [x] Task 3 — app-code resolved + migration sweep + gates green `0fb6b0a6`

**Build phase complete. Gates: tsc exit 0 · jest 160/160 · branding clean · URL-leak clean.**
Two-stage code-quality review = the whole-branch `/code-review` at post-sprint Step 2 (correct instrument for a 32-conflict merge, vs per-task). Tier-2 both-platform RELEASE boot-gate + internal beta at close.

### Task 2: Resolve native-config conflicts (iOS + Android) + npm install (SDK 56) + patches

**Story:** S40.0/S40.1 · **Files:** `ios/{Podfile.lock, Qariah.xcodeproj/project.pbxproj, Qariah/Supporting/Expo.plist, ShareExtension/ShareViewController.swift}`, `android/app/{build.gradle, src/main/AndroidManifest.xml, src/main/res/values/styles.xml}`, `patches/*`, `package-lock.json`
**Change:** Resolve native config — take SDK-56 machinery, re-apply Qariah overrides: iOS bundle-id `com.qariah.app` + display name + DEVELOPMENT_TEAM + App-Group + the iOS-OAuth `CFBundleURLTypes` strip (only `qariah`+`exp+qariah`, NO `com.qariah.app` scheme — 2026-06-17 rule); Android signing config + `applicationId` + POST_NOTIFICATIONS + AD_ID-remove + largeHeap + share-intent filters. Then `npm install` (regenerates lock at SDK-56, runs `patch-package` + bootstrap). `npx expo install expo-auth-session expo-secure-store @quranjs/api` to align to SDK-56. Re-verify `patches/react-native-mmkv+4.2.0.patch` + `patches/react-native-screens+4.23.0.patch` apply against SDK-56 node_modules; re-target or drop (screens patch may be obsolete under SDK-56's RNS — TECH_DEBT #75).
**Acceptance (Tier 0):** `npm install` exit 0; `patch-package` applies (or patch removed with rationale); no conflict markers; `git status` clean of UU.
**Functional acceptance:** data-contract — Info.plist `CFBundleURLTypes` has only `qariah`+`exp+qariah`; AndroidManifest has Qariah perms + no AD_ID; `patch-package` output shows patches applied.
**Fork-discipline flags:** native config = invisible to tsc/Jest → **Tier 2 owed at close** (both platforms). `ios/ExportOptions.beta.plist` gitignored → copy from main checkout before iOS archive (S39 rule).

### Task 3: App-code conflicts + app-wide SDK-56 code migration + static gates green

**Story:** S40.0/S40.2 · **Files:** `app/(tabs)/(c.collection)/collection/notes.tsx`, `components/reciter-profile/ReciterProfile.tsx`, + any Qariah-only files needing the SDK-56 API migration
**Change:** Resolve the 2 app-code conflicts — take SDK-56 import/API changes, PRESERVE Qariah divergences: `ReciterProfile.tsx` MUST keep the `tabs.length <= 1` skeleton-gate `useEffect` (#114/#115, S24-rule-#4 site) + the `branding.initialPlayerVerseKey` partial-ayah seam; `notes.tsx` MUST keep the Sprint-18 QF-sync (`qfNoteId`/`qfPostId`, notes/reflections split). Then sweep Qariah-only code for the SDK-56 migrations upstream applied to shared files: react-navigation → expo-router re-exports (`@react-navigation/native|elements|bottom-tabs` → `expo-router`/`expo-router/react-navigation`), `StyleSheet.absoluteFillObject` → `absoluteFill`, inline `EventSubscription` (not imported from `expo-modules-core`), deprecated `StatusBar` props. Complete the merge commit. Run `tsc --noEmit` + full `jest` + branding-conformance + `scripts/check-url-leaks.sh`; fix all SDK-56 breakage until green.
**Acceptance (Tier 0):** merge committed; `tsc --noEmit` exit 0; `jest` exit 0; branding-conformance clean; URL-leak clean.
**Functional acceptance:** jest (the whole suite is the regression guard for the SDK bump); data-contract `catalog-contract` + `branding-invariants` suites green; boot-gate deferred to Tier-2 at close.
**Fork-discipline flags:** branding stays in `config/branding`; no upstream-code deletion; `ReciterProfile`/`notes` divergences must survive (verify explicitly — this is the S24-rule-#4 discipline).

---

## Deferred to `qariah-post-sprint` (close-out, not build tasks)
- Tier-2 RELEASE boot-gate BOTH platforms (Pixel 3 + iOS archive) — hard-rule #5.
- Internal verification beta both platforms.
- `/code-review` whole-branch sweep (Step 2).
- DIVERGENCE_LEDGER "2026-07-01 — Sprint 40" + TECH_DEBT (#247 resolved, #145 re-absorb, #75 re-check, new #167+) + retro + handoff + CLAUDE.md + memory reconcile.
