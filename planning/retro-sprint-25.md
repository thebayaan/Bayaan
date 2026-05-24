# Sprint 25 Retrospective — Upstream maintenance + carryover cleanup

**Closed:** 2026-05-24
**Kickoff:** 2026-05-24 (same-day kickoff + close)
**Branch:** `sprint-25-qariah-upstream-chores-and-cleanup`
**PR:** [omar-zarka/qariah-v2#41](https://github.com/omar-zarka/qariah-v2/pull/41)
**Base:** `qariah-main` @ `73c93b2`

## Headline

Quiet-infra sprint. 7 of 8 in-scope stories shipped (6 Qariah-side commits + 5 upstream Bayaan PRs). 1 deferred. Sprint 24's full upstream-chore carryover queue cleared. RFC-014 doc-only PR + 2 Qariah-side hot-file divergences retired or resolved.

## Scope vs. landed

| Story | Outcome | Notes |
|---|---|---|
| S25.1 — RFC-014 doc PR | ✅ Shipped | [thebayaan/Bayaan#279](https://github.com/thebayaan/Bayaan/pull/279) — `branding.useBottomSheetScrollableInQuranView?: boolean`; doc-only first per Sprint 15 standing rule. Three options presented; Open Question gated on Osman shape feedback. |
| S25.2 — `qariahListenTabTopGrid` → `branding.listenTabTopComponent` | ✅ Shipped | Qariah commit `5404f7d`. RFC-008 seam adoption. `Object.defineProperty` getter pattern keeps `app.config.ts` config-time eval safe. Functional behavior unchanged for users. |
| S25.3 — verify-version-sync widening | ✅ Shipped + mirrored upstream | Qariah commit `b2e3948` + upstream chore PR [thebayaan/Bayaan#280](https://github.com/thebayaan/Bayaan/pull/280) with 6 new unit tests (27/27 green). Closes Sprint 24's archive warning. |
| S25.4 — RecentReciterCard short-track upstream PR | ✅ Shipped | [thebayaan/Bayaan#281](https://github.com/thebayaan/Bayaan/pull/281) — cherry-pick of Sprint 24 commit `e8df7d5`. |
| S25.5 — expo/expo POST_NOTIFICATIONS PR | ⛔ Deferred | No personal `expo/expo` fork yet, and Qariah's local workaround already ships the fix end-to-end. The expo/expo contribution cycle (CLA + monorepo CI + slower review) doesn't justify the cost for the single current consumer. TECH_DEBT #83 stays open with explicit deferral status. |
| S25.6 — expo-media-library cleanup upstream PR | ✅ Shipped | [thebayaan/Bayaan#282](https://github.com/thebayaan/Bayaan/pull/282) — mirrors Qariah commit `e76747b`. Pre-flight grep confirmed dead in upstream. |
| S25.7 — top-level const-array → `getX()` factories upstream PR | ✅ Shipped | [thebayaan/Bayaan#283](https://github.com/thebayaan/Bayaan/pull/283) — 4 files +552/−519. Discovered TECH_DEBT #87 in the process (2 JSX literals in credits.tsx still hardcoded; out of scope for #283's const-array shape, follow-up PR queued). |
| S25.8 — TF beta + AAB | ✅ Shipped | S25.2 lands non-trivial app code (RecitersView slot consumption), satisfying the conditional gate. Both builds shipped — see Publish below. |

## Parallel-track work (pre-sprint-kickoff this session)

Pre-Sprint-25 cleanup landed in the same morning session:

- **PR #40 (Sprint 24)** merged into qariah-main via squash @ `73c93b2`.
- **Prod cut off `qariah-main`** — iOS TestFlight `3.1.6 (986)` on `com.qariah.app` (Delivery UUID `ac6b4dac-7e81-4f97-8f74-d96229e3aaff`) + Android prod AAB `3.1.6 (986)` at `android/app/build/outputs/bundle/release/app-release.aab`.
- **Bayaan PR #275 + #277** — both addressed comprehensively in foreground (HIGH + 2 MED + 1 LOW review responses for #277; annotation-nit defense + rebase for #275). Both merged by Osman at 19:13 + 19:18 UTC.
- **PR #273** closed as superseded by #277 with explanatory comment.

## What went well

- **Pattern repetition speeds things up.** Sprint 24's S24.4 lazy-`require` pattern for `branding.initialPlayerVerseKey` ported directly to S25.2's `branding.listenTabTopComponent` (different shape — function vs ComponentType — but same `app.config.ts`-config-time-eval avoidance via getter). Less time scoping = more time landing.
- **`Object.defineProperty` getter is a clean fit for ComponentType seams.** It enumerates as a property (so consumers can read it as a value), evaluates lazily (so config-time eval doesn't fire the RN-import), and falls through to `undefined` when unset (so the default `<RecitersHero />` branch is honored). Worth re-using for any future ComponentType slot on `branding`.
- **Mirror-PR cadence works.** S25.3 landed Qariah-side first (the script auto-discovers + auto-patches; verified end-to-end on Qariah's pbxproj), then the same diff went upstream in S25.3 mirror. Bayaan version got tests too (27/27). Doing Qariah-first means the upstream PR ships with battle-tested code.
- **Pre-flight grep saved a wasted PR.** S25.6 needed confirmation that `expo-media-library` was actually dead in Bayaan before mirroring Qariah's drop. 30-second `git grep` returned zero imports → confidently shipped.
- **Bayaan PR turnaround is fast right now.** #275 + #277 reviewed + merged in <8 hours from this morning's push. Osman is engaged and the small-focused-PR shape is working.

## What didn't go as well

- **S25.5 (expo/expo) deferred without a clean future trigger.** TECH_DEBT #83's "OPEN" status is honest but vague — there's no specific event that will pull me back to open the PR. Risk: it lives forever in the backlog. Possible mitigation: tie the trigger to "any future expo SDK upgrade where the patch may regress" or "next time we have a personal expo/expo PR for any reason."
- **Script-rewrite test fixtures bit (lint errors).** The `$*UTF8*$!` pbxproj fixture string had `\$` escapes I copy-pasted from the source; eslint's `no-useless-escape` rule flagged them. Required a second push to clean up. Not blocking (post-push), but a reminder to run lint locally before push, not after.
- **Worktree node_modules pattern is still annoying.** Sprint 25 used 5 separate Bayaan worktrees (one per chore PR per hard-rule #10). Each needed a `ln -s ../Bayaan/node_modules` symlink to run lint/tests, and that symlink had to be removed before `git status` worked cleanly. Sprint 17's `bootstrap` script handles the qariah-v2 worktree case; the Bayaan-side worktrees don't have an equivalent.
- **The branding-conformance grep on Qariah caught the `Bayaan-specific UX polish` comment string at `featureFlags.ts:27` again** (pre-existing from Sprint 23 absorption). The CI lint correctly allows it (comment-line filter), but the local pre-flight grep doesn't, so it surfaces every time. Worth making the local grep mirror the CI's comment-filtering exactly so the noise goes away.

## New standing rules

1. **`Object.defineProperty` getter is the canonical pattern for `branding` ComponentType / value-typed lazy fields.** Functions can stay as plain function fields (call-time evaluation built-in). Anything that needs to read as a value but resolve to a RN-tree module must be a getter, NOT a function-returning-component (the upstream consumer would break). Documented at the new `listenTabTopComponent` getter site.
2. **Mirror-PR cadence: ship Qariah-side first, port to upstream second.** Qariah-side ships with end-to-end behavior verification (the real pbxproj we test against, the real user-test cycle). Upstream PR inherits the battle-test for free. Also fits Osman's small-focused-PR preference because the upstream PR doesn't need to justify itself — it's "this fix that's already running in Qariah."
3. **Pre-flight grep before any "mirror this Qariah cleanup upstream" PR.** Confirm the upstream codebase has the same condition that prompted the fix. Sprint 25 (S25.6) — pre-flight grep on Bayaan confirmed `expo-media-library` was dead; shipped confidently. Without the grep, the PR's premise would have been speculative.
4. **`pbxproj` `INFOPLIST_FILE` regex must anchor against `(?<![A-Z_])`.** Otherwise `GENERATE_INFOPLIST_FILE = YES;` false-matches. Documented at `findExtensionConfigBlocks()`. Same anchoring pattern applies to any other partial-name match against Xcode build-setting keys (`USES_*` vs `_USES_*` etc.).

## Deferred to Sprint 26

- **S25.5 — expo/expo POST_NOTIFICATIONS for `enableBackgroundPlayback`** (TECH_DEBT #83). Defer until bandwidth + value justifies the expo/expo cycle. Qariah ships the local workaround in production.
- **TECH_DEBT #87 — credits.tsx JSX literals** ("Bayaan wouldn't be possible..." + "Bayaan team" footer). Out of scope for S25.7's const-array refactor; ~5-minute follow-up PR once #283 merges.
- **Tier 2 — re-ping Osman on Sprint 25's 5 PRs** if no review by 2026-05-29 (5-day re-ping threshold). Threshold met for 0 PRs at sprint close (all opened today).
- **Sprint 24 standing carryovers** — TECH_DEBT #30 (store screenshots), #34, #36, #53, #56, #70, #71, #80. No change in status.
- **Qariah-side adoption follow-ups** for any of #279–#283 that merge during Sprint 26's window: each is a small post-merge cleanup commit (mostly Routine merge absorption per the post-merge cleanup queue in DIVERGENCE_LEDGER.md).
- **Greta real-device validation of S24.1 + S24.2** against TF-1068 + AAB-986 on Samsung A55 (carryover from Sprint 24).
- **Play Console internal-testing upload** of AAB-986 (user-driven after AD_ID declaration).

## Boot-gate result

- `tsc --noEmit` ✅ clean throughout
- branding-conformance lint ✅ no new findings (3 pre-existing intentional Bayaan attributions stay)
- iOS Release archive ✅ uploaded to TestFlight beta (see Publish)
- Android signed AAB ✅ built (see Publish)
- iOS sim launch + Android emulator launch: see Publish section for status

## Publish

- **iOS TestFlight beta** — `3.1.6 (989)` on `com.qariah.app.beta` (Delivery UUID `7b171383-5b00-47ea-9ab9-4e3429a30607`).
- **Android AAB** — `3.1.6 (988)` at `/tmp/qariah-3.1.6-988-s25.aab` (222 MB) + APK at `/tmp/qariah-3.1.6-988-s25.apk` (294 MB). 1-commit drift from iOS (the close-out governance commit advanced `git rev-list --count HEAD` after the AAB was built but before the iOS archive ran).

Hard-rule #14 collision check pre-flight (Step 14): zero Active/Closing sprints. No R2 catalog mutation planned this sprint. TestFlight beta slot + Play prod track uncontested. Upstream PR queue grew by 5 (#279–#283); none collide with prior in-flight queue.
