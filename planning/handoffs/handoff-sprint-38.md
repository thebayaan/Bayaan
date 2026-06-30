# Handoff — Sprint 38 close (2026-06-29)

**Sprint:** Launch-readiness reliability. Autonomous via `qariah-sprint-run` (GATE-1 approved). Branch `sprint-38-qariah-reliability`, worktree `.claude/worktrees/determined-chandrasekhar-2d8a40`. PR pending. Detail: `planning/retro-sprint-38.md` + `planning/sprint-38-plan.md`. Base `qariah-main @ d2c7cb4f`.

## Headline

The version-attribution mandate (owner-flagged) turned a 5-incident sprint into a sharply-targeted one. **The most valuable output is what we did NOT build:** the originally-scoped S38.3 (memory-OOM #183) and S38.5 (native-SIGABRT #189) fixes were proven **v1, not v2** and dropped. Production is the OLD app (Android prod = v1 Flutter vc35, Play prod halted → new installs get v1; iOS prod = old-v2 1121); the WIP v2 is **beta-only**, so it's below Play's privacy floor and the entire Play crash/ANR backlog is v1. The genuine v2 reliability signal lives in Sentry. The triage bot's `versionCode ≥ 500 ⇒ v2` heuristic was wrong (v1's late Flutter builds reached **vc1255**), which had mis-escalated v1 crashes as "v2-critical."

## State at close

- **PR open** (stories S38.1, S38.2, S38.4a, S38.6, S38.7, S38.8; S38.3 + S38.5 DROPPED as v1). Human merge.
- **Internal beta `3.1.8 (1519)` on `com.qariah.app.beta`** (TestFlight, Delivery UUID `ee45c668-201f-475c-96a3-94be6dfc7f19`) + **build `1518` on Play internal track** (Edit `18022404874760871625`). Play may need a manual **"Send for review"** in the Console (S29 rule #6). (iOS upload needed one retry — the first altool session wedged on a transient "PART 2 checksum" loop; a fresh `altool` from the IPA succeeded.)
- No R2 mutation, no DATA_VERSION bump (stays 9). No public-beta/prod (autonomous ceiling = internal channels). 1-commit iOS(1519)/Android(1518) drift = documented same-session governance pattern.
- Boot-gate: **Tier-2 RELEASE PASS on Android** (Pixel 3 / 8BNX1CU9Z, build 1518). iOS = release archive compiled+signed+uploaded clean (JS-only → Android-release parity).

## What landed

| Story | Outcome |
|---|---|
| **S38.1 — Settings `BottomSheetModal` freeze fix** | DONE. `components/BottomSheetModal.tsx`: gates BOTH the `BottomSheetBackdrop` AND the elevated Body (`pointerEvents:'none'`) on logical **`isVisible`**. Mirrors the Redmi play-freeze PlayerSheet H3 fix (2026-06-20, `c70efb62`) — the Settings modal was a separate ungated instance of the same gorhom two-sibling touch-eater. The whole-branch `/code-review` caught that the first commit (`09473507`) gated only the backdrop → the Body guard was added (`d27e589a`). Fixes SignOut/Import/V1Restore modals. |
| **S38.2 — `deferNonCriticalBootServices` flag** | DONE (default on). Defers `Uploads Service` + `Verse Annotations` out of `AppInitializer`'s boot non-critical batch; `VerseAnnotationDatabaseService.ensureReady()` now self-initializes on first call (mirrors S35.1 TafseerDbService). Evidence: Sentry QARIAHV2-G slow-cold-start (48 ev/44 u) + QARIAHV2-S splash-hide-timeout (27 ev/17 u), v2 builds 1345/1353, OnePlus 8 Pro/Android 11; `slow_init_service` named these. TECH_DEBT #163. |
| **S38.4a — #234 toggle discoverability** | DONE. `components/MushafSettingsContent.tsx`: removed the conditional (`context!=='mushaf' || viewMode==='list'`) that **hid** the Translation/Transliteration toggles when the settings sheet was opened from the Mushaf tab in page-view. They're now always discoverable. Device-verified. |
| **S38.6 — diagnostics doze-artifact drop** | DONE. `services/diagnostics/diagnostics.ts` (the **JS** ANR-watchdog listener, NOT the Kotlin module): `if (e.blockedMs > 30_000) return`. QARIAHV2-1C `main-thread-stall` was a doze/Looper-suspend artifact (2–6.7 min `blocked_ms`; a real ANR is OS-killed at ~5 s), already fixed by the #214 foreground gate — this is defense-in-depth for the stale-`in_foreground`-tag gap. |
| **S38.7 — triage-bot frame-lineage classifier** | DONE. `scripts/play-vitals-triage.mjs`: `classifyAppLineage()` (`V1_FRAME_PATTERNS` / `V2_FRAME_PATTERNS`); rate-escalation gated on `lineage==='v2'`. Replaces the broken `vc≥500⇒v2` heuristic. 20 tests. TECH_DEBT #164 (extend to `sentry-triage.mjs`). |
| **S38.8 — attribution-driven backlog triage** | DONE. `docs/operations/triage-state.md` + 32 GitHub issues: 30 v1-noise closed NOT_PLANNED + #217 closed fixed-in-1361 + #222 fixed-in-1318; 5 false `severity:critical` removed; v2 cold-start thread pinned. Backlog 72 → ~40 open. |
| **S38.3 — media3/Glide OOM #183** | DROPPED. All members stamped vc1255 = v1 Flutter (`libflutter.so`/`ryanheise` frames). Triaged as v1-noise (S38.8). TECH_DEBT #149 re-dispositioned High→Low (v1-attributed; the S35.2 report-only probe stays live for v2). |
| **S38.5 — native-SIGABRT #189** | DROPPED. Same vc1255 v1 attribution. Triaged as v1-noise (S38.8). |
| **S38.4b/c — #200 / #119** | NOT_A_BUG. #200 = tester self-retracted on companion #199 ("I was mistaken"); #119 = build-992-stale (369 versions old), Sprint-27 download guard present. Both closed with evidence (S35.4 pattern). |

**Key commits (`sprint-38-qariah-reliability`):** `af163577` kickoff · `09473507` S38.1 backdrop · `bdcfa6bc`+`39d038c6` S38.2 · `f20ef4bf` S38.4a · `7fe637a4` S38.6 · `ad1380dd` S38.7 · `b0afd1a2` S38.8 · `d27e589a` S38.1 Body-guard (review) · `b4acbc88` S38.7 TDZ (review) · `f608c22d` tasks + governance commit.

## Owner-owed (GATE 2)

1. **Merge this PR** → `qariah-main`.
2. **Play "Send for review"** in the Console for the internal-track build 1518 (the API commit leaves it committed-not-submitted — S29 rule #6).
3. **Promote a v2 build → prod** — THE durable fix for the v1 crash rate + the ★1 "won't open" reviews (new installs currently get the 2022 Flutter v1). The latest beta `1518/1519` carries S38 (Settings freeze + cold-start) on top of everything prior; clears TECH_DEBT #155 (iOS sign-in) + #160 (QARIAHV2-1G). Owner-gated, after soak.
4. **R8/Proguard** (TECH_DEBT #80) — owner deferred 2026-06-29 to its own QA sprint (the Play deobfuscation warning + size win). Audit note in #80.
5. ~~Open the Bayaan upstream PR for the S38.1 `BottomSheetModal` two-sibling gate~~ **DONE 2026-06-29 — [thebayaan/Bayaan#310](https://github.com/thebayaan/Bayaan/pull/310)** (owner-requested at close-out; faithful prettier-clean port off `upstream/develop`, sibling of the merged #308 PlayerSheet fix). Opened above the usual ≤5-queue courtesy threshold (queue was 14) on explicit owner request — it's the lowest-risk possible add (a copy of an already-approved pattern to a sibling component). NOTE: the media3/Glide OOM-cap upstream PR is **dropped** (not a real fix — v1).
6. **Flip `Qariah/mobile-app` PUBLIC** (TECH_DEBT #161 — the actual AGPL discharge) · `UPSTREAM_SYNC_PAT` secret (#121) · dial `diagnostics_mode` rollout up (#152) for cold-start field coverage.

## Deferred to Sprint 39

- **Cold-start splash-gate separate safety-net** — the `/code-review` noted `appIsReady && fontsLoaded && isPlayerReady && mushafRestoreHandled` can each independently hold the splash; S38.2 only attacked the AppInitializer batch. A watchdog/force-hide recovery on the splash gate is a future lever for #112 "splash never hidden within 12s".
- TECH_DEBT #163 (validate `deferNonCriticalBootServices` post-soak on `slow_init_service` data; upstream RFC if confirmed) · #164 (extend `classifyAppLineage` to `sentry-triage.mjs`).
- Upstream absorption — in sync after the 2026-06-27 sync (`129→0`); the weekly cron surfaces the next delta.

## Next kickoff

Cold-start: read CLAUDE.md → HANDOFF.md → this file → `retro-sprint-38`. The standing launch blockers are #155/#160 (promote a v2 build → prod, now best served by 1518/1519) and #161 (flip mirror public). The daily triage-fix loop surfaces the next reliability items from filed issues.
