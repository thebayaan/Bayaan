# Sprint 39 retro — Backlog burndown (issue-closure + cold-start hardening)

**Closed:** 2026-06-30 (same-day kickoff + close). Autonomous via `qariah-sprint-run`; GATE 1 approved ("Approve as proposed" + "Merge #250 first").
**Branch:** `sprint-39-qariah-backlog-burndown` · **Base:** `qariah-main @ 49d4c6bd` (post-#250). **PR:** pending (owner-merge-gated).

## Headline

A backlog-burndown sprint. The 41 open GitHub issues were analysed to a per-issue disposition, then driven to closure: **PR #250 (Sprint 38) merged first** (GATE-1 unblock), **14 issues closed with evidence** (41 → 27), **~6 more set to auto-close** via the triage ledger, **1 code fix shipped** (#104; the #234 hint was built then **dropped per owner decision** in favor of an upstream Mushaf↔Listen consistency FR), and **2 honest deferrals** (#223 needs a device repro; #247 is a far-larger-than-advertised upstream merge needing its own verification beta). The most valuable outputs are the *thorough disposition* and the two *deferrals that avoided shipping wrong fixes*.

## The master finding (drove the whole burndown)

Android **production is still the old v1 Flutter app**; Qariah **v2 is beta-only** (with a brief halted v2-prod build, 1251, still on some Android 15–16 devices). Therefore:
- Play **native crashes** (#85 `libflutter.so`, #201/#231 vc1255 SIGSEGV) = **v1** — closed as not-v2.
- Play **"won't open" reviews** (#100/#108/#113/#116/#211) = real v2 users on the **halted prod 1251**, on the Android 15–16 hardware where the cold-start-hang class lives → **signals corroborating the #187 cold-start incident**, resolved by promoting a healthy v2 to prod (owner lever) — NOT independently closeable.
- **Sentry/PostHog/TestFlight = genuine v2 signal** — the real reliability work.

## What landed

- **PR #250 merged** to `qariah-main` (squash `49d4c6bd`) — lands `deferNonCriticalBootServices` (defers Uploads + Verse-Annotations off the boot batch) + the >30s doze-drop + the #234 discoverability half + the frame-lineage Play classifier.
- **14 issues closed** (evidence comments): v1 Flutter #85/#201/#231; fixed #55; not-a-bug/artifact #110/#115/#188/#174; stale/superseded #159/#197/#195/#196/#206/#219.
- **S39.2 #104** (`349a2ff6` + review-fix `79bd6410`) — Android notification-permission-denied background-playback guidance Alert + `Linking.openSettings()`; bounded; live `getPermissionsAsync()` re-check avoids a stale Alert after a late grant; no-op iOS/granted.
- **S39.3 #234 — DROPPED (owner decision 2026-06-30).** The flag-gated Mushaf "Arabic-only" hint banner was built (`53fcceab`) then **reverted** (`bdfdaf1a`): a one-time banner treats the symptom, but the real problem is **Mushaf↔Listen experience consistency** — two look-alike surfaces driven by separate audio players. Re-captured as an upstream Bayaan FR (`planning/fr-mushaf-listen-consistency.md`, TECH_DEBT #166, folds in #56) for a future sprint. GH #234 closed pointing at the FR.
- **S39.5 ledger** (`7296462f`) — `triage-state.md`: #164/#165/#186/#213 → Fixed-in (auto-close on quiet); cold-start members #71/#109/#112/#218/#221 resolve on the S39 beta (#250 defer); #223 reclassified as a deferred residual.

## Deferred (with reasons)

- **#223 (cold-start `catalog-fetch-start`)** — S39.1 investigation found it is **NOT a blocking-fetch bug**: with `bundleFirstCatalog:true` + killswitch unset, `getAllReciters()` has no awaited network fetch on any branch, so the proposed `{allowStale}` fix would be a no-op. `catalog-fetch-start` is just where the JS pointer sat during a slow-CPU JS-thread-starvation freeze (the Redmi class). Needs a device repro. TECH_DEBT #165; GH #223 stays open + pinned.
- **#247 (upstream sync)** — the live merge is **31 conflicts** (not the 1 the stub claimed) incl. `package.json`/`package-lock.json`/`pbxproj`/`app.config.js`/`ios/Bayaan/Info.plist`/Play listings; genuinely-new content is negligible (S29 rule #4), but resolving it correctly needs a **verification beta on a real device** (S29 rule #5) — unavailable in this autonomous run. Aborted cleanly; commented on #247; resolve at a dedicated `/qariah-sprint-kickoff` upstream-sync pass.

## Verification

`tsc --noEmit` clean (×2, incl. post-review-fix). Full **Jest exit 0**. Branding-conformance clean (no hardcoded brand strings in the diff). Two-stage `/code-review` — no CRITICAL; 2 MEDIUM (migration type-cast + a narrow notification-grant race) both **fixed** (`79bd6410`). **Boot-gate:** `expo export` JS-bundle proxy both platforms during the autonomous run (Sprint 17 rule — JS-only changes, no native deps). **Physical-device verification COMPLETED at the owner follow-up (2026-06-30)** — RELEASE APK `qariah-3.1.8-1519-bdfdaf1a.apk` (post-#234-revert) clean-installed on the Pixel 3 (`8BNX1CU9Z`, Android 12): full regression PASS (splash→onboarding→Listen+catalog→#114 single-rewaya surah list→audio `state=3`→media notification posts) **and** #104 verified all four behaviors (negative/positive/OPEN-SETTINGS deep-link/once-only guard — the Android-13+ denial forced via the Settings notifications toggle on the Android-12 device, same `getPermissionsAsync()→denied` condition). Detail in the handoff's "Device verification" section.

## Owner-owed (the levers that close the rest of the 41)

1. **Merge the Sprint 39 PR** → enables the #104 close (device-verified, below) + carries the cold-start defer into the next build.
2. **Promote a healthy v2 build → prod** — the master lever: closes the Play "won't open" reviews (#100/#108/#113/#116/#211), voids the release-health gates, kills the v1 crash-rate driver, and clears TECH_DEBT #155/#160.
3. **Publish the internal beta** (both platforms) off the merged branch → the cold-start members (#71/#109/#112/#218/#221) auto-close on confirmed-quiet; gives a fresh prod-promote candidate.
4. **Samsung A-series device repro** for #54/#168/#237 audio-survival (TECH_DEBT #126) and **#223** cold-start (TECH_DEBT #165).
5. **Play Console reply to #120** (the requested single-ayah loop already exists — discoverability).
6. **Dedicated upstream-sync pass** for #247.

## New standing rules (Sprint 39)

1. **A triage-bot "upstream-sync needed" stub under-reports the real conflict surface.** #247 claimed one conflicting file; the live merge produced 31 (package-lock/pbxproj/app.config.js/Play assets). Always run the actual `git merge` to size an upstream absorption before scoping it into a sprint — and never land a large fork merge without a real-device verification beta (S29 rule #5).
2. **Verify a proposed fix against the *shipping config* before implementing it.** The #223 "fix" (`{allowStale}`) was a no-op because `bundleFirstCatalog:true` + killswitch-unset already keeps the live fetch off the splash path. A 20-minute code trace beat shipping a confident-but-wrong change. A `catalog-fetch-start` boot-step is a *symptom location* (where the JS pointer froze), not necessarily a blocking op.
3. **Most of a "close out the backlog" ask is triage + owner levers, not code.** Of 41 issues, ~3 were genuine new code; the rest were v1-attribution closes, already-fixed/not-a-bug closes, ledger auto-closes, or gated on two owner moves (merge #250 + promote v2→prod). Lead the analysis with the v1/v2 attribution; it sorts the majority.
