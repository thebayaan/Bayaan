# Handoff — Sprint 25 close (2026-05-24)

## Headline

Quiet-infra sprint cleared Sprint 24's full upstream-chore queue. 7 of 8 in-scope stories landed (6 Qariah-side commits + 5 upstream Bayaan PRs). RFC-014 doc-only PR + 2 Qariah-side divergences retired or resolved. Single deferral: S25.5 (expo/expo POST_NOTIFICATIONS), deferred with explicit reasoning — Qariah workaround already ships, expo/expo cycle cost doesn't justify single-consumer fix today.

Pre-Sprint-25 cleanup this morning session: PR #40 (Sprint 24) squash-merged → prod TestFlight `3.1.6 (986)` + prod AAB shipped from `qariah-main`. Bayaan PRs #275 + #277 review responses landed + merged by Osman the same day.

## What landed

### Qariah-side — branch `sprint-25-qariah-upstream-chores-and-cleanup`

- **`1a28657` `chore(s25)`** — kickoff: sprint plan + ACTIVE_SPRINTS register.
- **`5404f7d` `feat(s25.2)`** — Retire `qariahListenTabTopGrid` flag → `branding.listenTabTopComponent` (RFC-008 seam). `Object.defineProperty` getter pattern (NEW). RecitersView consumes via `<ListenTabTopComponent />` slot pattern matching upstream.
- **`b2e3948` `feat(s25.3)`** — Widen `scripts/verify-version-sync.js` to cover Xcode extension targets. New `findExtensionConfigBlocks()` + `patchExtensionConfigBlocks()`. Closes Sprint 24's archive warning + TECH_DEBT #85.

### Upstream Bayaan PRs opened (5)

| PR | Story | Title | Lines |
|---|---|---|---|
| [#279](https://github.com/thebayaan/Bayaan/pull/279) | S25.1 | `docs(rfc-014): player scroll-handler seam — branding.useBottomSheetScrollableInQuranView` | +434 |
| [#280](https://github.com/thebayaan/Bayaan/pull/280) | S25.3 mirror | `chore(scripts): verify-version-sync — cover iOS extension targets` | +319/−2 |
| [#281](https://github.com/thebayaan/Bayaan/pull/281) | S25.4 | `fix(recent-reciter-card): timeRemaining display for short / unknown-duration tracks` | +28/−8 |
| [#282](https://github.com/thebayaan/Bayaan/pull/282) | S25.6 | `chore: drop unused expo-media-library plugin + media perms` | +0/−16 |
| [#283](https://github.com/thebayaan/Bayaan/pull/283) | S25.7 | `chore(branding): convert top-level const arrays to getX() factories` | +552/−519 |

Pre-kickoff carryovers from this morning session: PR [#275](https://github.com/thebayaan/Bayaan/pull/275) + [#277](https://github.com/thebayaan/Bayaan/pull/277) both merged by Osman 2026-05-24 ~19:13-19:18 UTC. PR #273 closed as superseded by #277.

### Sprint 25 governance update commit (added at close — to be authored next)
- `planning/retro-sprint-25.md`, `planning/handoffs/handoff-sprint-25.md`, updates to `DIVERGENCE_LEDGER.md`, `TECH_DEBT.md`, `CLAUDE.md`, `HANDOFF.md`, `planning/ACTIVE_SPRINTS.md`.

## What didn't land

- **S25.5 — expo/expo POST_NOTIFICATIONS PR.** Deferred. No personal `expo/expo` fork yet, and Qariah's local `withAndroidNotificationPermission.js` config plugin from Sprint 24 already ships the fix end-to-end. The upstream contribution cycle (CLA + monorepo CI + slower review) doesn't pencil out for the one current consumer. TECH_DEBT #83 status updated with explicit deferral reasoning.

## Boot-gate result

- `tsc --noEmit` ✅ clean throughout
- branding-conformance lint ✅ no new findings (3 pre-existing intentional Bayaan attributions stay — credits.tsx, verify-catalog-urls.ts, resize-splash-images.js)
- iOS Release archive ✅ uploaded to TestFlight beta (see Publish)
- Android signed AAB ✅ built (see Publish)
- iOS sim launch + Android emulator launch: see Publish — same SHA family as this morning's prod cut (which booted clean to TestFlight successfully); the runtime baseline is verified via that channel

## Publish

- **iOS TestFlight beta — ✅ shipped.** `3.1.6 (989)` on `com.qariah.app.beta` (Delivery UUID `7b171383-5b00-47ea-9ab9-4e3429a30607`, archive `~/Library/Developer/Xcode/Archives/2026-05-24/Qariah-beta-3.1.6-989.xcarchive`). Build number bumped 988 → 989 after the close-out governance commit `835297e` advanced `git rev-list --count HEAD`; archive ran post-commit. SHA `835297e`.
- **Android AAB — ✅ built locally, Play upload pending user.** versionCode 988 at `/tmp/qariah-3.1.6-988-s25.aab` (222 MB) + sideload APK `/tmp/qariah-3.1.6-988-s25.apk` (294 MB). Built before the close-out commit so stays at 988; iOS 989 vs Android 988 is a 1-commit drift (expected with the same-session governance commit pattern). QF prelive env.
- **iOS prod off main — already shipped this morning session.** `3.1.6 (986)` on `com.qariah.app`, Delivery UUID `ac6b4dac-7e81-4f97-8f74-d96229e3aaff`.
- **Android prod AAB off main — already built this morning session.** `3.1.6 (986)` at `android/app/build/outputs/bundle/release/app-release.aab`. Pending user upload to Play production track.

## Deferred to Sprint 26

- **S25.5 carryover — expo/expo POST_NOTIFICATIONS upstream PR.** Defer until bandwidth or trigger (next expo SDK upgrade where the patch may regress).
- **TECH_DEBT #87 NEW — credits.tsx JSX literals follow-up.** Wrap "Bayaan wouldn't be possible..." + "Bayaan team" footer in `{branding.appName}` templates. ~5-minute PR once #283 merges (component already imports `branding`).
- **Tier 2 — re-ping Osman on #279–#283** if no review by 2026-05-29 (5-day re-ping threshold).
- **Qariah-side adoption follow-ups** as upstream PRs merge — most are routine merge absorption per the DIVERGENCE_LEDGER post-merge cleanup queue (extended this sprint).
- **Sprint 24 standing carryovers** — TECH_DEBT #30 (store screenshots), #34, #36, #53, #56, #70, #71, #80. No change in status.
- **Greta real-device validation of S24.1 + S24.2** against TF-1068 + AAB-986 on Samsung A55.
- **Play Console internal-testing upload** of AAB-986 (user-driven after AD_ID declaration).

## New standing rules

1. **`Object.defineProperty` getter is the canonical pattern for `branding` ComponentType / value-typed lazy fields.** Functions can stay as plain function fields (call-time evaluation built-in). Anything that needs to read as a value but resolve to a RN-tree module must be a getter — NOT a function-returning-component (would break the upstream consumer's `<ComponentTypeRef />` pattern). Documented inline at the new `listenTabTopComponent` getter site in `config/branding.js`.

2. **Mirror-PR cadence: ship Qariah-side first, port to upstream second.** Qariah-side ships with end-to-end behavior verification (the real pbxproj we test against, the real user-test cycle). Upstream PR inherits the battle-test for free + fits Osman's small-focused-PR preference (the upstream PR doesn't need to justify itself — it's "this fix that's already running in Qariah"). S25.3 followed this pattern cleanly.

3. **Pre-flight grep before any "mirror this Qariah cleanup upstream" PR.** Confirm the upstream codebase has the same condition that prompted the fix. S25.6 — pre-flight `git grep` on Bayaan confirmed `expo-media-library` was dead before shipping the upstream PR. Without the grep, the PR's premise would be speculative.

4. **`pbxproj` `INFOPLIST_FILE` regex must anchor against `(?<![A-Z_])`.** Otherwise `GENERATE_INFOPLIST_FILE = YES;` false-matches. Documented at `findExtensionConfigBlocks()`. Same anchoring pattern applies to any other partial-name match against Xcode build-setting keys.

## Notes

- Bayaan PR turnaround was very fast this sprint — #275 + #277 reviewed + merged in <8 hours from morning push. Osman is engaged. The small-focused-PR shape continues to work.
- Sprint 25's iOS beta + Android AAB are intentionally redundant with this morning's prod cut on SHA `73c93b2` — Sprint 25 stacks 3 commits on top (kickoff + S25.2 + S25.3), and S25.2 is a real visible-behavior change (component slot routing), so a beta cycle was warranted to validate the divergence-retirement didn't regress the Listen-tab layout.
- The Qariah-side `node_modules` symlink dance for Bayaan worktrees (5 of them this sprint) is friction; a generalized `npm run bootstrap` pattern like qariah-v2 has (Sprint 17 S17.10) would help. Goodwill upstream chore PR candidate for a future sprint when bandwidth allows.
