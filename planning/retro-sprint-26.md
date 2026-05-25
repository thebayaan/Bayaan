# Sprint 26 retro — Upstream absorption (timestamps R2 mirror) + CI/CD hardening + RFC adoption

**Branch:** `sprint-26-qariah-upstream-absorption`
**Closed:** 2026-05-24 (same-day kickoff + close)
**Sprint type:** Quiet-infra + carryover, expanded mid-sprint to CI/CD hardening + RFC adoption.

## Headline

What was scoped as a 4-story quiet-infra absorption sprint expanded mid-flight on user direction to a 14-story bundle covering:
- Upstream absorption of PR #278 (timestamps R2 mirror, +1154/-1551) + 5 others
- CI/CD hardening (5 deliverables)
- RFC-014 + RFC-015 implementation (both Qariah-side adoption + upstream code-PRs)
- Audio stream protection options analysis (planning doc)
- TestFlight beta `3.1.6 (1106)` + Android AAB

**Win:** Osman approved RFC-014 within 9 hours of doc-only PR #279 ship. Substantive feedback (rename `playerMushafScrollBehavior` string union, +4th call site, +__DEV__ warning) shipped same day as code-PR #285 supersending #279.

## What landed

### Qariah-side commits (in order)
- `29cd5e5` chore(s26): kickoff — sprint plan + ACTIVE_SPRINTS register
- `e063d8b` chore(s26.0): absorb upstream/develop — timestamps R2 mirror + fontMgr follow-ups + governance
- `e9e35a8` chore(s26.2): TECH_DEBT — close #82, partial-close #87, add #88/#89/#90
- `3e496d6` chore(s26.0): branding-conformance — allowlist TimestampFetchService.ts post-#278
- `3c53c4b` chore(ci): branch protection + CODEOWNERS
- `c0da691` chore(ci): scripts/android-upload-play.sh — Google Play Developer API automation
- `db003d4` chore(ci): release-cadence.sh + promote-beta-to-prod.yml
- `530fcf9` docs(ops): CI-4 — weekly upstream-sync cron health audit
- `d322f41` chore(ci): claude-code-review — DIVERGENCE + mirror-PR checks
- `fa05f22` feat(s26.rfc14): retire QuranView scroll-handler divergence to branding.playerMushafScrollBehavior
- `78bef18` feat(s26.rfc15): adopt branding.timestampCdnBase + close TECH_DEBT #88
- `e2fc343` docs(s26): audio stream protection — 5-option analysis + recommended sequence
- (S26 close-out commit — sprint plan + retro + handoff + ledger + CLAUDE.md + ACTIVE_SPRINTS row move + version-sync; authored after archive completes)

### Upstream Bayaan PRs opened (2 — both code+doc combined)
- [thebayaan/Bayaan#285](https://github.com/thebayaan/Bayaan/pull/285) — `feat(branding): playerMushafScrollBehavior seam (RFC-014 code)` — supersedes doc-only #279 with Osman's shape + 4th call site + __DEV__ warning
- [thebayaan/Bayaan#286](https://github.com/thebayaan/Bayaan/pull/286) — `feat(branding): timestampCdnBase seam (RFC-015)` — combined doc+code; reference impl is Qariah's commit `78bef18`

### Upstream Bayaan PRs absorbed (6 via `git merge upstream/develop`)
- [#278](https://github.com/thebayaan/Bayaan/pull/278) timestamps R2 mirror feature (the big one)
- [#280](https://github.com/thebayaan/Bayaan/pull/280) our S25 verify-version-sync extension-targets PR
- [#281](https://github.com/thebayaan/Bayaan/pull/281) our S25 RecentReciterCard short-track fix
- [#282](https://github.com/thebayaan/Bayaan/pull/282) our S25 expo-media-library dead-plugin sweep
- [#283](https://github.com/thebayaan/Bayaan/pull/283) our S25 const-array → getX() factories
- [#284](https://github.com/thebayaan/Bayaan/pull/284) chore(ios): MARKETING_VERSION pbxproj sync

## What didn't land

- **S26.4 (originally proposed)** — Tier 2 re-ping on PR #279 (RFC-014 doc). Pre-empted by Osman shipping a full review within 9 hours; we instead opened the code-PR #285. Re-ping cadence wasn't needed.
- **Branch protection rules via `gh api`** — repo is private on GitHub free tier; API returns 403. `scripts/configure-branch-protection.sh` is ready to run after Pro upgrade OR public-repo flip.
- **Logo regen** — source PNG at `assets/branding/_source/qariah-logo-short.png` not yet updated by the user; pending designer handoff. TECH_DEBT #71 stays OPEN.

## Boot-gate result

- `tsc --noEmit` ✅ clean throughout (each commit verified)
- Branding-conformance lint ✅ clean (TimestampFetchService.ts allowlist updated with RFC-015 rationale)
- `expo export --platform ios --platform android` ✅ clean (54MB Hermes each)
- iOS sim launch ✅ — iPhone 17 Pro Max booted; Debug Qariah build launched (PID 17395, UIKitApplication present)
- Android emulator launch ✅ — `qariah_pixel_7` booted; Qariah top-resumed activity (`com.qariah.app/.MainActivity`)
- iOS Release archive `3.1.6 (1106)` — see Publish (filled at close)
- Android signed AAB `3.1.6 (1106)` — see Publish (filled at close)

## Publish

- **iOS TestFlight beta — TBD.** `3.1.6 (1106)` archive in flight at close-doc draft time. Archive path: `~/Library/Developer/Xcode/Archives/2026-05-24/Qariah-beta-3.1.6-1106.xcarchive`. Delivery UUID + final SHA filled after archive completes.
- **Android AAB — TBD.** `3.1.6 (1106)` AAB build in flight. Path: `/tmp/qariah-3.1.6-1106-s26.aab` (planned). Play Console upload deferred to user via new `scripts/android-upload-play.sh --track=internal <path>` once GCP service-account JSON is provisioned.
- **iOS prod off main — unchanged from Sprint 25.** `3.1.6 (986)` on `com.qariah.app`.

## New standing rules (Sprint 26)

1. **`gh api` branch-protection endpoints require GitHub Pro on private repos.** Free-tier private repos return 403 on `PUT /repos/{owner}/{repo}/branches/{branch}/protection`. Options: upgrade to Pro (≈$4/mo for solo dev), or make repo public. Document the intended config as a one-shot script for post-upgrade re-run.

2. **Bayaan PR turnaround on RFC doc-only is genuinely fast when the doc is well-structured.** Sprint 15 standing rule (unusual structural patterns get doc-only first) keeps paying off. RFC-014 (PR #279) shipped 2026-05-24 ~22:14Z; Osman approved with substantive feedback ~23:54Z (1h40m round trip). Same-sprint code-PR #285 supersedes; #279 stays open as doc trail.

3. **Sub-agent worktree dispatch for parallel non-overlapping work scales cleanly.** Sprint 26 dispatched two sub-agents (CI/CD bundle + RFC implementation) in separately rebased worktrees (`sprint-26-ci-isolated` + `sprint-26-rfc-isolated`). Both completed independently in ~15min; cherry-picked back cleanly with zero conflict. Worktrees deleted after pickup. Hard-rule #10 satisfied. Pattern works for: substantial-but-independent deliverables that don't share hot files.

4. **Mid-sprint scope expansion is fine when the user is steering.** Sprint 26 expanded from 4 stories to 14 mid-flight. The kickoff scope is a hypothesis; the user's product judgment overrides. Lesson: don't over-rigidify the kickoff scope when the user is in the foreground asking for more.

5. **Document the trigger gate for deferred work.** Audio stream protection deferred Phase 1 → Phase 0 (status quo) with three explicit triggers (bandwidth alarm, reciter ask, competitor surfaces). When a trigger fires, decision-making time is zero — the plan is pre-written.

## Deferred to Sprint 27

- **Logo regen** — pending designer handoff of fixed source PNG at `assets/branding/_source/qariah-logo-short.png`. TECH_DEBT #71 stays OPEN.
- **Weekly upstream-sync cron repair** — audit (`docs/operations/weekly-upstream-sync-status.md`) confirmed cron has NEVER fired. Three fix options listed (GH Action recommended). Sprint-paced manual sync via kickoffs has compensated; codify the automation in S27.
- **Branch protection** — requires user upgrading to GitHub Pro OR making repo public. Once unblocked, run `bash scripts/configure-branch-protection.sh`.
- **Play service account JSON provisioning** — user-action; full GCP steps print on first run of `scripts/android-upload-play.sh`.
- **App Store Connect API key verification** — already wired in `ios-archive.sh`; user verifies env vars present.
- **Phase 1 audio stream proxy** — fires when one of three triggers in `planning/qariah-audio-stream-protection-options.md` lands.
- **TECH_DEBT #87** carryover — credits.tsx JSX literals upstream chore PR (PARTIAL since S26.0 absorbed `getCredits()` factory).
- **Sprint 24 standing carryovers** — TECH_DEBT #30 (screenshots — may close via S26.7), #34, #36, #53, #56, #70, #71, #80. No status change planned.
- **Greta real-device validation** of S24.1 + S24.2 against TF-989 + AAB-988 on Samsung A55 — pending external (user-driven).

## Notes

- The CI/CD bundle introduces FIVE new files/workflows that need a follow-up sprint of dogfooding before they're trusted: `release-cadence.sh`, `promote-beta-to-prod.yml`, `android-upload-play.sh`, the enhanced `claude-code-review.yml`, and the branch-protection rules. None are critical-path; rolling out behind manual invocation first lets us catch issues without trapping the production release flow.
- The RFC-015 adoption introduced a 1-line code change in `TimestampFetchService.ts` (consuming `branding.timestampCdnBase ?? '...'`). This is a NEW Qariah divergence — but it's dormant (no Qariah reciter has `has_timestamps: true`) AND it retires the moment Bayaan upstream merges PR #286 (the file becomes pure upstream code with `??` fallback). Net divergence in the "after upstream merges" state: zero. Best kind of divergence to ship.
- The RFC-014 adoption similarly retires the existing inline Sprint 23/24 divergence to a config-only delta. After PR #285 merges upstream: Qariah's `config/branding.js` carries the override (`playerMushafScrollBehavior: 'native'`), and `QuranView/index.tsx` becomes pure upstream code. Net divergence in the "after upstream merges" state: ~3 lines in branding files, vs ~30 lines today.

---

## POST-CLOSE AMENDMENT (2026-05-25) — duplicate-key regression discovered + corrected

During post-close screenshot validation the user reported the Listen tab was rendering the Bayaan default 12-row layout (with "Exclusives" visible after the "Browse by" hero) instead of the Sprint 26 curated 7-row lineup (`Browse by Rewaya / Country / Full Quran / Trending / Newly Added / Honored / Paradise`). All three shipped Sprint 26 artifacts carry the bug:

- iOS TestFlight beta `3.1.6 (1106)` UUID `6a04487c-130d-4b11-9302-fa36cf33d8cb`
- Android AAB `3.1.6 (1106)` at `/tmp/qariah-3.1.6-1106-s26.aab`
- Android APK `3.1.6 (1106)` at `/tmp/qariah-3.1.6-1106-s26.apk`

**Root cause:** `config/branding.js` had TWO `homeRowConfig` keys in the same object literal (line 153 Qariah's curated 7-row lineup added in close-out commit `db12de0`; line 264 Bayaan's hardcoded 12-row default carried in from an earlier upstream merge). JavaScript object-literal duplicate-key semantics mean the LATER key wins. The Sprint 26 lineup was silently shadowed at runtime; static analysis (typecheck, branding-conformance lint, bundle string-grep) all passed because both arrays were present in the source AND in the bundle string table.

**Fix:** commit `46cc59c` removed the duplicate block + added a tombstone comment to catch future upstream-merge reintroductions. Pushed to PR #42.

**Re-verified by install:** rebuilt Android APK 1108 with the fix, uninstalled the old install, fresh-installed, walked past onboarding, screenshot confirms the 7-row layout (Browse by Rewaya → Browse by Country → Full Quran → Trending This Week visible at bottom). iOS Release sim build 1108 has the same corrected bundle baked in.

**New standing rules (post-close amendment):**

6. **Object-literal duplicate keys are silent in JavaScript and silent in TypeScript when the file is plain `.js`.** Source-level grep would have caught this in 10 seconds; bundle string-grep was misleading because both arrays serialized identically into the Hermes string table. Add ESLint `no-dupe-keys: 'error'` to the project config and ensure it runs on `config/branding.js`. Without the lint rule, the only catch is runtime install + render — which is exactly what was skipped at the original close.

7. **Boot-gate verification must run AFTER the close-out commit, not just before.** Sprint 26's `db12de0` close-out commit introduced the listen-tab rearrangement. The boot-gate (sim launch + emulator launch) was run on commits PRIOR to `db12de0`. The shipped TestFlight 1106 + AAB 1106 archived at 21:01; the close-out commit landed at 21:10. The 9-minute gap covered a substantive UI change that nothing verified. Post-Sprint-26 standing rule: `qariah-post-sprint` skill Step 14 (publish) must explicitly re-run boot-gate against the close-out commit, and the resulting archive must be the one published — not an archive taken from an earlier intermediate commit.

8. **Install + render is the only true boot-gate.** Static analysis is fast and necessary but it missed the duplicate-key shadowing AND it missed the matching-strings-in-the-bundle false negative. For any sprint that touches UI surface (rows, sections, labels, layout), the close-out boot-gate must include: `adb install` → `am start` → walk to the affected screen → screenshot diff against pre-sprint baseline. Without this loop, layout regressions ship cleanly past `tsc --noEmit` + bundle export + sim-launches-past-splash.

**Build supersession state:**
- iOS: `3.1.6 (1106)` TestFlight beta is now KNOWN-STALE. Next archive = `1108+` (`git rev-list --count HEAD` post-fix), uploadable via `./scripts/ios-archive.sh --upload`. Pending — held until logo source PNG fix lands so the next TestFlight reflects both fixes.
- Android: AAB `1106` at `/tmp/qariah-3.1.6-1106-s26.aab` is KNOWN-STALE and was never uploaded to Play. Next AAB = `1108+`, built via `./scripts/android-archive.sh --bundle`. Pending — same hold.

**Tooling debt opened (TECH_DEBT row added):**
- ESLint `no-dupe-keys: 'error'` rule + lint-on-CI for `config/branding.js`. Owner: next sprint. Trivial.

## POST-CLOSE AMENDMENT 2 (2026-05-25) — Full Quran row sort + prod promotion

After the logo refresh (`bfc2a18`) shipped + sim-verified, user noticed Maryam from Elgo Academy (Spanish Translation, 114 translated surahs) was rendering FIRST in the "Full Quran" row, ahead of Arabic Hafs reciters Zaynab Talha and Hajjah Maria Ulfah. The seeded shuffle in `RecitersView.tsx:fullRecordingReciters` was treating translation reciters as equivalent to Arabic recitations because `getFullRecordingReciters()` only filters on `surah_list.length === 114`.

**Fix:** commit `32e3955` splits the result into Arabic (`!r.translation`) vs translation (`!!r.translation`), shuffles each group independently with adjacent session seeds (`sessionSeed + 12` / `+ 13`), and concatenates Arabic-first. Translation reciters now always anchor the tail of the row. Future translation additions cluster together at the bottom. Pushed to PR #42.

**Prod publish (this amendment):** Sprint 26 PR #42 (now 127 commits ahead of qariah-main) squash-merging into `qariah-main`, then promoting prod from main:
- iOS: `scripts/ios-archive.sh --upload` from `qariah-main` → bundle `com.qariah.app`, QF prod env → TestFlight prod app → External Testing → Public Link group (user assigns in App Store Connect post-upload). Build number derives from `git rev-list --count HEAD` post-merge (≥ 1115; last prod TestFlight = `3.1.5 (973)` per CLAUDE.md Sprint 21 round-2).
- Android: `scripts/android-archive.sh --bundle` from `qariah-main` → AAB on `com.qariah.app` → `fastlane supply` upload to Play **Open testing** track. Last Play upload was the S25 close (per CLAUDE.md latest-sprint summary); `versionCode` must exceed it.

This is the first prod TestFlight push for Sprint 26's work + the first Open-testing publish since `fastlane supply` was wired in S26.CI (#65). External-state HEAD-check (hard-rule #14) passes: no parallel sprints active per `planning/ACTIVE_SPRINTS.md`.

**Build supersession (after this prod publish lands):**
- iOS prod: previous = `3.1.5 (973)` (S21 r2); new = `3.1.6 (1115+)` on `com.qariah.app` via TestFlight Public Link.
- Android prod: previous = S25-era AAB; new = `3.1.6 (1115+)` on Play Open testing.
- Beta builds `3.1.6 (1106)` + `1108` + `1113` remain KNOWN-STALE.
