# Handoff — Sprint 26 close (2026-05-24)

## Headline

Quiet-infra absorption sprint expanded mid-flight on user direction to a 14-story bundle covering: upstream absorption of PR #278 (timestamps R2 mirror) + 5 others, CI/CD hardening (5 deliverables), RFC-014 + RFC-015 implementation (both Qariah-side + upstream code-PRs), audio stream protection options analysis, TestFlight beta + Android AAB.

**Big-ticket win:** Osman approved RFC-014 with substantive feedback (rename `playerMushafScrollBehavior` string union, +4th call site, +__DEV__ warning) within 9 hours of doc-only PR #279 ship. Same-sprint code-PR #285 supersedes #279.

## What landed

### Mid-sprint user adds (post-CI/RFC bundle, pre-close)

- **Listen-tab rearrangement** — `branding.homeRowConfig` trimmed from 11 visible rows to 7 per user direction. New order: Browse by Rewaya / Browse by Country / Full Quran / Trending this week / Newly Added / Honored / Paradise. Hidden by Sprint 26: `continue-listening`, `translations`, `favorites` (user-state + translations rows excluded from discovery focus).
- **"Full Recording" → "Full Quran" label rename** in `components/RecitersView.tsx`.
- **Dark logo fix** — user updated `assets/branding/ios-dark.png` + `ios-dark-beta.png` directly (in-place, not via README regen recipe). TECH_DEBT #71 moved to PARTIAL RESOLVED; light variants still owe a fix.
- **RFC backlog audit** — confirmed RFC-011 (`branding.continueReadingHistorySize`) and RFC-012 (`branding.searchFilters`) both already adopted prior sprints; no outstanding merged RFCs unadopted in Qariah.

### Qariah-side commits (13 + 1 close-out)
- `29cd5e5` kickoff
- `e063d8b` S26.0 upstream absorption (45 files, +2279/-2232)
- `e9e35a8` S26.2 TECH_DEBT updates (close #82, partial-close #87, add #88/#89/#90)
- `3e496d6` S26.0 branding-conformance allowlist for TimestampFetchService
- `3c53c4b` CI-1 branch protection + CODEOWNERS
- `c0da691` CI-2 android-upload-play.sh
- `db003d4` CI-3 release-cadence.sh + promote-beta-to-prod.yml
- `530fcf9` CI-4 weekly upstream-sync cron audit
- `d322f41` CI-5 enhanced claude-code-review with DIVERGENCE + mirror checks
- `fa05f22` S26.RFC14 — branding.playerMushafScrollBehavior adoption
- `78bef18` S26.RFC15 — branding.timestampCdnBase adoption (closes TECH_DEBT #88)
- `e2fc343` S26.Audio — stream protection options analysis (planning doc)
- TBD — S26.Close close-out (retro + handoff + ledger + CLAUDE.md + ACTIVE_SPRINTS + version-sync)

### Upstream Bayaan PRs opened (2)
| PR | Title | Lines |
|---|---|---|
| [#285](https://github.com/thebayaan/Bayaan/pull/285) | `feat(branding): playerMushafScrollBehavior seam (RFC-014 code)` — supersedes #279 doc-only with Osman's revised shape | ~50 |
| [#286](https://github.com/thebayaan/Bayaan/pull/286) | `feat(branding): timestampCdnBase seam (RFC-015)` combined doc+code | ~50 |

### Upstream Bayaan PRs absorbed (6)
- [#278](https://github.com/thebayaan/Bayaan/pull/278) — timestamps R2 mirror (the big one)
- [#280](https://github.com/thebayaan/Bayaan/pull/280) — our S25 verify-version-sync extension-targets PR (merged)
- [#281](https://github.com/thebayaan/Bayaan/pull/281) — our S25 RecentReciterCard fix (merged)
- [#282](https://github.com/thebayaan/Bayaan/pull/282) — our S25 expo-media-library cleanup (merged)
- [#283](https://github.com/thebayaan/Bayaan/pull/283) — our S25 const-array → getX() factories (merged)
- [#284](https://github.com/thebayaan/Bayaan/pull/284) — chore(ios): MARKETING_VERSION pbxproj sync

## What didn't land

- **S26.4 (originally scoped)** — Tier 2 re-ping on PR #279 — pre-empted by Osman shipping a full review within 9 hours.
- **Branch protection via `gh api`** — returned 403, repo is private on free tier. Script ready at `scripts/configure-branch-protection.sh` for post-upgrade re-run.
- **Logo regen** — source PNG hasn't been updated yet (file at `assets/branding/_source/qariah-logo-short.png` still May-18 bytes). TECH_DEBT #71 stays OPEN.

## Boot-gate result

- `tsc --noEmit` ✅ clean throughout
- branding-conformance lint ✅ (TimestampFetchService.ts allowlisted with RFC-015 rationale; will retire once Bayaan PR #286 merges + we drop the seam-with-fallback line)
- iOS sim launch ✅ (iPhone 17 Pro Max + Debug Qariah running)
- Android emulator launch ✅ (`qariah_pixel_7` + `com.qariah.app/.MainActivity` top-resumed)
- iOS Release archive `3.1.6 (1106)` — TBD at draft time
- Android signed AAB `3.1.6 (1106)` — TBD at draft time

## Publish

- **iOS TestFlight beta — ✅ shipped.** `3.1.6 (1106)` on `com.qariah.app.beta` (Delivery UUID `6a04487c-130d-4b11-9302-fa36cf33d8cb`, archive `~/Library/Developer/Xcode/Archives/2026-05-24/Qariah-beta-3.1.6-1106.xcarchive`). SHA `e2fc343` at archive time. Built second-try after first archive hit ENOSPC (disk-full) mid-Sentry-symbol-upload — recovered by purging DerivedData (10 GB) + restoring pbxproj from EXIT-trap-leftover beta state + re-running with `VERIFY_FIX=1` to re-patch version sync.
- **Android AAB — ✅ built locally, Play upload pending user.** `3.1.6 (1106)` versionCode at `/tmp/qariah-3.1.6-1106-s26.aab` (222 MB) + sideload APK `/tmp/qariah-3.1.6-1106-s26.apk` (294 MB). Also built second-try after first attempt failed `mergeDexRelease` on ENOSPC. QF prelive env. Play upload deferred to user via new `scripts/android-upload-play.sh --track=internal <aab path>` once GCP service-account JSON provisioned.

## Deferred to Sprint 27 (primary input for next kickoff)

1. **Logo regen** — pending designer handoff of fixed source PNG.
2. **Weekly upstream-sync cron repair** — audit confirmed NEVER fired. Three fix options in `docs/operations/weekly-upstream-sync-status.md` (GH Action recommended).
3. **Branch protection rollout** — user upgrades GitHub Pro OR flips repo to public; then `bash scripts/configure-branch-protection.sh`.
4. **Play service-account JSON provisioning** — user provisions GCP service account + drops JSON at `~/.android/play-service-account.json`. Full steps print on first run of `scripts/android-upload-play.sh`. Enables auto-upload to Play internal/beta/prod tracks.
5. **GH secret `GOOGLE_PLAY_SA_JSON_B64`** — base64 of the SA JSON for `promote-beta-to-prod.yml` cron.
6. **Phase 1 audio stream proxy** — fires when one of three triggers from `planning/qariah-audio-stream-protection-options.md` lands (bandwidth alarm, reciter ask, competitor app surfaces with our catalog).
7. **TECH_DEBT #87 follow-on** — credits.tsx JSX literals upstream chore PR (Bayaan-side `Bayaan team` + `Bayaan wouldn't be possible...` literals).
8. **TECH_DEBT carryovers** — #30 (screenshots — may close via S26.7 stretch), #34, #36, #53, #56, #70, #71, #80, #89 (orphan `branding.shareWatermark`), #90 (`scripts/generate-icons.js` ios/Bayaan path bug).
9. **Greta real-device validation** of S24.1+S24.2 against TF-989+AAB-988 on Samsung A55 — pending external (user-driven).
10. **RFC-014 + RFC-015 absorption** post-Osman-merge — when Bayaan #285 + #286 merge, retire the local fallback strings + ledger row updates.
11. **Sprint 24 standing carryovers** — same as Sprint 25's deferred list.

## New standing rules (Sprint 26 retro)

See `planning/retro-sprint-26.md` for the 5 standing rules:
1. `gh api` branch protection requires Pro on private repos
2. Bayaan PR turnaround on well-structured RFCs can be <10h
3. Sub-agent worktree dispatch scales cleanly for parallel non-overlapping work
4. Mid-sprint scope expansion is fine when user is foreground-steering
5. Document the trigger gate for deferred work

## Notes

- Sprint 26 introduced no NEW upstream-divergent files. Two existing divergences (Sprint 23/24 QuranView + the dormant S26.0 TimestampFetchService) retired to config-only deltas via RFCs. Net divergence count *decreased* this sprint despite shipping more code.
- The CI/CD bundle is new infrastructure; needs Sprint 27 dogfooding cycle before relied on in the production release path.

---

## POST-CLOSE AMENDMENT — 2026-05-25

**Layout regression caught + fixed post-close.** During screenshot validation the user surfaced that the Listen tab was rendering Bayaan's default 12-row layout instead of the Sprint 26 curated 7-row lineup. Root cause: `config/branding.js` had two `homeRowConfig` keys in the same object literal (lines 153 + 264); JS duplicate-key semantics meant the later Bayaan-default block shadowed Qariah's lineup at runtime. Static analysis (`tsc --noEmit`, branding-conformance lint, bundle string-grep) all passed because both arrays existed in source AND in the Hermes string table; only install + render exposes it.

**All three shipped Sprint 26 artifacts (TestFlight 1106 / AAB 1106 / APK 1106) carry the bug.** They are KNOWN-STALE and superseded by 1108+.

**Fix:** commit `46cc59c` removed the duplicate, added a tombstone comment to catch future upstream-merge reintroductions. Pushed to PR #42. Re-verified by install: Android APK 1108 fresh-installed on emulator now renders the correct 7-row layout (Browse by Rewaya → Browse by Country → Full Quran → Trending This Week → Newly Added → Honored → Paradise). iOS Release sim build 1108 has the same corrected bundle.

**Net 3 new standing rules** (Sprint 26 #6/#7/#8 in `planning/retro-sprint-26.md`):
6. Object-literal duplicate keys are silent in JS and the lint rule that catches them (`no-dupe-keys: 'error'`) was never enabled on this project. Trivial fix; do in S27.
7. Boot-gate verification must run on the close-out commit itself, not just prior commits. Sprint 26 archives ran at 21:01 against pre-close commits; the close-out `db12de0` landed at 21:10 with the listen-tab rearrangement that nothing then verified.
8. Install + render on emulator is the only true boot-gate for UI-touching sprints. Static checks and `expo export` are necessary but insufficient — the duplicate-key shadowing passed every static gate.

**Re-publish posture (held until logo source fix lands so they bundle together):**
- iOS TestFlight: next archive `3.1.6 (1108)` via `./scripts/ios-archive.sh --upload`. Held.
- Android AAB: next build `3.1.6 (1108)` via `./scripts/android-archive.sh --bundle`. Held.

**Trigger to release the hold:** user drops a fixed `assets/branding/_source/qariah-logo-short.png` into the repo. Then: regen 8 derived PNGs via README recipe → regen iOS AppIcon + Android mipmaps via `expo prebuild --platform ios --platform android --no-install` → re-archive both → re-upload.

**Sprint 27 input addition:** `no-dupe-keys: 'error'` ESLint rule on top of Sprint 27's existing carryover list.

## POST-CLOSE AMENDMENT 2 (2026-05-25) — Full Quran row sort + prod promotion

After logo refresh (`bfc2a18`) sim-verified, user flagged that Maryam from Elgo Academy (Spanish Translation) was rendering FIRST in the "Full Quran" row. `getFullRecordingReciters()` only filters on `surah_list.length === 114`, so her 114-track Spanish translation satisfies the filter and the seeded shuffle could push her ahead of Arabic Hafs reciters Zaynab Talha + Hajjah Maria Ulfah.

**Fix:** commit `32e3955` in `components/RecitersView.tsx` splits Arabic (`!r.translation`) vs translation (`!!r.translation`) groups, shuffles each independently with adjacent seeds (`+12` / `+13`), concatenates Arabic-first. Translation reciters now always anchor the tail. Pushed to PR #42.

**Prod publish (this amendment unblocks):** PR #42 (now 127 commits ahead of qariah-main) squash-merging → publishing prod from `qariah-main`:
- iOS — `scripts/ios-archive.sh --upload` from main, prod bundle `com.qariah.app` (QF prod env), TestFlight delivery → External Testing Public Link group (user assigns in App Store Connect post-upload).
- Android — `scripts/android-archive.sh --bundle` from main, then `fastlane supply` to Play **Open testing** track (first use of S26.CI fastlane automation).

External-state HEAD-check (hard-rule #14) passes — no parallel sprints active per `planning/ACTIVE_SPRINTS.md`. Build number ≥ 1115 from `git rev-list --count HEAD` post-merge.

**Build supersession after this publish:**
- iOS prod: previous `3.1.5 (973)` → new `3.1.6 (1115+)` on `com.qariah.app` (TestFlight Public Link).
- Android prod: new `3.1.6 (1115+)` on Play Open testing.
- Beta builds 1106 / 1108 / 1113 remain KNOWN-STALE.

**Screenshot compression (separate user request):** `assets/screenshots/{ios,android}/` 13 PNGs each, pngquant `--quality=80-95` + oxipng `-o 4`. iOS 13M → 2.9M (78% reduction), Android 7.9M → 1.9M (76%). Native sizes preserved (1320×2868 iOS / 1080×2400 Android). Ready for App Store Connect + Play Console upload.
