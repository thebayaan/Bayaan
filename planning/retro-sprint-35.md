# Retro — Sprint 35 (Reliability + activation)

**Closed:** 2026-06-15. **Source:** the 2026-06-14 5-expert observability review (Part A, Set 2). **Structure:** 5 stories, each its own owner-merge-gated PR (owner directive), combined on `sprint-35-integration` for the boot-gate + internal beta. **No prod promote / no public beta** (owner-gated + 1318 #36; "soak in public later").

## Scorecard

| Story | Outcome |
|---|---|
| S35.1 lazy-open off-Listen DBs (#144) | **Shipped + device-verified.** Δ≈230 ms floor (Pixel 3, same-commit A/B); Tafseer/QUL render lazily on first access. Closes #144. |
| S35.2 media3 OOM (vc1255 7.07%) | **Probe shipped, fix deferred (#149).** Report-only `modules/qariah-memory` + `memoryWatch.ts`, 4-way gated. Both detectors device-proven. |
| S35.3 onboarding funnel + nudge | **Shipped.** Funnel events + `onboardingReciterNudge`; nudge→Browse All verified. Validation deferred to soak (#150). |
| S35.4 first-ayah/Bismillah (#115/#110) | **Investigated → NOT a bug.** Data correct; build-992-stale + numbering misunderstanding. Docs-only; verify-on-current deferred (#151). |
| S35.5 MMKV App-Group guard (#69) | **Shipped.** patch-package throw→return-nil; iOS compile verified. |

## What went well

- **Data gated the build, twice — and it paid off both times.** S35.1 only proceeded because S34.1's `slow_init_service` field probe had matured and named **Tafseer DB** as the dominant staller (67%); we built the *measured* lever, not a guess. S35.2's *fix* was correctly NOT built — the 6-8 GB Samsung/A16 OOM can't be root-caused without field data, so we shipped the instrument (the probe) instead of a blind capped-cache change. This is the S33 "#53/#107 observability-first" pattern applied twice in one sprint.
- **S35.4 saved a wrong fix.** The "first ayah missing Bismillah + vowels" report *looked* like a data bug. Tracing the actual catalog data (1:1 IS the voweled Bismillah, correct Hafs numbering) showed it was build-992-stale + a numbering misunderstanding — a code change would have *introduced* a defect. Verify-before-fix.
- **The "prove the detector" exercise found a real gap.** Proving the memory probe fires (owner asked to "trigger the crash so the probe is proven") surfaced that the poller's `javaUsed/javaMax` ratio is **structurally blind** to the bitmap-driven OOM — bitmaps register against ART's ceiling in *graphics*, not dalvik. Fixed to `(dalvik+graphics)/ceiling` and re-proven on-device (graphics 158 MB vs dalvik 53 MB → fired where the old logic read 0.10). Had we shipped the probe without exercising the poll path, it would have collected trim-only data and missed the exact OOM we're chasing.
- **Lane-sharing with the concurrent triage-bot agent held.** Append-only to `services/analytics/events.ts` + new `trackOnboarding*` methods, never touching `capture()`/`init`/`search_performed` — zero git conflict, as planned at kickoff (hard-rule #10/#14 lane-carve).

## What was hard / friction

- **Build-version churn fought the commit hygiene.** Every archive/boot-gate run auto-patched Info.plist/build.gradle/pbxproj (versionCode 1293→1340→1344); had to `git checkout --` those repeatedly to keep them out of source commits. The `ios-archive.sh` fast-bail on version drift (Sprint 14 rule #4) is correct but means a `VERIFY_FIX=1` re-run every time the commit count advances mid-close.
- **Proving a memory *detector* on hardware we have.** The prod OOM is the *high-RAM* cohort (Glide cache sized as a heap fraction → bigger on bigger heaps); a 4 GB Pixel 3 doesn't OOM. Proving the poll path required driving graphics up *and* a temporary low threshold (0.35, reverted before commit) — a deliberate scaffold, clearly marked, to convert "should fire" into a verified event without claiming a repro we don't have.
- **5-separate-PR close-out has no single "the sprint PR."** Resolved by an integration branch as the boot-gate + beta vehicle, with the 5 story PRs left open for the owner's selective merge. Close-out docs ride the integration branch; the owner decides what reaches `qariah-main`.

## Decisions

- **Ship the probe, defer the fix (S35.2).** A capped `AppGlideModule`/`DefaultLoadControl` change without composition data risks a no-op (or a regression) on a 7.07%-crash build. The gated, report-only probe is the safe, reversible step; the fix follows the field data (#149).
- **`onboardingReciterNudge` default ON.** 49% never tap a reciter, post-reciter conversion is healthy ~41% — landing first-run users on the grid is the highest-ROI activation lever, and it's a clean flag (instant rollback) + a future `branding.firstRunDestination?` RFC (#150).
- **Internal beta only.** "Soak in public later" → cut `com.qariah.app.beta` (prelive) + Play internal; public beta + prod promote stay owner-gated.

## New standing rules (also in the handoff → CLAUDE.md)

1. **Android API 26+ Bitmap pixels register against ART's ceiling in *graphics*, not dalvik — `Runtime.usedHeap()` misses them.** Memory-proximity detectors must use `(dalvik+graphics)/ceiling` or total-PSS, never `javaUsed/javaMax`, or they're blind to the bitmap/Glide OOM. `Debug.getMemoryInfo().getMemoryStat("summary.graphics")` is the signal.
2. **Prove a detector *fires*, not just that its emission path works.** Shared machinery (Sentry capture/flush) being proven by one source doesn't prove a second source's new threshold arithmetic — exercise it on-device (temp threshold, then revert).
3. **A low-RAM device proves a memory-*detector* fires, not the OOM repro.** Don't conflate "the probe works" with "we reproduced the crash" — the crash is the high-RAM cohort.
4. **A 5-separate-PR sprint closes on an integration branch.** Merge the story branches into `sprint-N-integration` for the both-platform boot-gate + internal beta; keep story PRs open for the owner's selective merge; close-out docs + beta ride the integration branch.

## Metrics

- 5 PRs (all open, owner-gated). Net app-code: lazy-open (S35.1) + new `modules/qariah-memory` + `memoryWatch.ts` (S35.2) + analytics-append + onboarding route (S35.3) + 1 patch (S35.5). S35.4 docs-only.
- TECH_DEBT: #144 RESOLVED; #149/#150/#151 opened. #148 (PR #190) NOT absorbed → carries forward.
- Boot-gate: both platforms PASS (RELEASE) on `sprint-35-integration`. Internal beta `3.1.8 (1344)`.
- On-device proofs: QARIAHV2-17 (trim) + QARIAHV2-18 (poll/art-effective); S35.1 Δ≈230 ms + first-access render; S35.3 nudge→Browse All.
