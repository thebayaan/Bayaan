# Handoff — Sprint 34 (old-device & Android-version compatibility + upstream absorption)

**Branch:** `sprint-34-qariah-old-device-compat` · **Worktree:** `~/claude/qariah-v2-sprint-34` · **Base:** `qariah-main @ c267b18` · **Closed:** 2026-06-12

## Headline

A **data-first compatibility sprint**: a fleet/field investigation (run *before* building, per the owner's "no throwaway work" directive) killed two of the planned levers up front and reframed the third — so every line shipped is evidence-backed. Net: the rewayat-db data-integrity hotfix absorbed clean, a report-only cold-start timing probe to decompose the real bottleneck, 16 KB readiness confirmed (PASS), #140 ruled out as an OS-level issue, and the durable-APK-archive gap (#141) closed. **No beta published — S34 rides the 1301→prod promote** (owner decision: merge now, ride the promote).

## The investigation that reframed the sprint

`planning/v1-v2-fleet-compatibility-analysis-2026-06-12.md` (full evidence). v1 + v2 share the Play package `com.qariah.app` → telemetry split by versionCode; PostHog gave the un-suppressed OS distribution.

- **Fleet:** Android **11 (40%) + 14 (33%)**, ~54% on 10–12, ~11% on 15/16; **3 GB+ RAM (no ≤2 GB cohort)**; **OnePlus/Samsung/Xiaomi ≈ 87%**; **nobody below Android 10**.
- **minSdk 24** (Expo 55 default, no override) excludes **zero** live users, and isn't lowerable on Expo 55 → the "v1 reached more devices" backward gap is a **non-issue** for the live fleet.
- **Low-RAM mode → deferred** (no measurable ≤2 GB cohort).
- **Defer-DB-imports cold-start lever → killed.** Field evidence (Sentry: 95% of `slow-cold-start` stall at `boot_step=catalog-ready` = inside `appInitializer`, on OnePlus 8 Pro/Redmi/A35 *update* users) + code (`importBundledIbnKathir` is first-install-only → a no-op on those launches). Replaced by a report-only probe.

## What landed (8 commits, `qariah-main..HEAD`)

| Commit | Story |
|---|---|
| `9812593` | **S34.0** merge `upstream/develop` — net-new = rewayat-db hotfix #295 (`dk_words_*.db` + `build_sibling_rewayah.py`); 13 conflicts resolved per S26/S29 (take-ours for Qariah-superset hot files; preserve `'local'` in TimestampFetchService; discard the re-added Bayaan `homeRowConfig` to avoid the S26 duplicate-key regression). tsc + leak-guard clean. |
| `bee9d7f` | **S34.1** per-service cold-start init-timing probe (report-only) — `AppInitializer` records completion ms + in-flight set; watchdog + batch-timeout emit a queryable `slow_init_service` tag + lists in `extra`. |
| `a793934` | **S34.3** 16 KB readiness audit — **32/32 arm64 libs aligned (PASS)**, field-corroborated; ruled out as a #140 cause. `planning/android-16kb-readiness-2026-06.md`. |
| `6ca47ab` | **S34.4** durable release-APK archive in `android-archive.sh` (#141 RESOLVED). |
| `847b346` | **S34.6** #140 does NOT repro on the A35-now-One-UI-7 (9 cold starts healthy; A15 regression clean) → S-class-specific → RTL. |
| `6d6a7ea`·`edd33e1`·`9018e21` | kickoff plan, test plan (pre-registered exit criteria), fleet/field analysis + scope refinement. |

**S34.5** (Bayaan PR re-check): no reviewer comments since 2026-06-11; all 9 open PRs are awaiting Osman (4 with my fix as the last word, 5 awaiting initial review). No action; queue at 9 (above strain threshold — no nudge, no new PRs).

## Deferred to Sprint 35 (pickup list)

- **#144 (NEW) — the measured cold-start lever.** After a 1301+S34 build soaks, read the new `slow_init_service` Sentry tag to confirm the slow service(s), then **lazy-open the off-Listen-path feature DBs** (Tafseer/Translation/WBW/QUL — ~4 parallel SQLite opens off the splash; helps recurring starts). **Gate on the probe data — don't build blind.** Bucket B.
- **#140 — Samsung RTL** on the reported S-class hardware (owner-owed; we own none). Ruled out as OS-level this sprint.
- **#142 residual** — R8/minify (#80, own QA sprint) + image tiering (asset-proxy-gated); the headline is otherwise addressed-as-investigated.
- **#145 (NEW)** — re-absorb upstream `2d06159` RFC-015 CDN refinements in TimestampFetchService if Qariah activates R2 timestamps (dormant). Bucket C.
- **#143** — player-sheet visual pass (own UX sprint, mock-first). Unchanged.
- **#139** — tester runs a fresh diagnostic APK on the A55 (owner/tester-gated). The diagnostic APK is owed a rebuild off current qariah-main.
- **Upstream:** absorb #296 (already merged in this sync) follow-ups; Osman re-review on #291/#292/#299/#302; drain the queue before opening new RFCs.
- **Owner-owed:** **promote 1301 → prod** (now includes S34: rewayat fix + probe) once the 1300/1301 soak holds.

## New standing rules (Sprint 34)

1. **Size a perf/compat lever against the un-suppressed population before building it.** Play vitals' per-slice privacy floor (~50 users/day) hides exactly the old/low-RAM tail you're targeting at a ~200-DAU scale — it surfaced only Android 14/15/16 while PostHog (no floor) showed Android 11 is the *largest* cohort (40%). Cross-check Play vitals (RAM buckets, which PostHog lacks) against PostHog HogQL (OS/manufacturer, un-suppressed) before trusting either.
2. **A cold-start "defer X" lever is worthless if X is a first-install-only cost.** `importBundledIbnKathir` is a no-op on update launches (DB persists across updates) → deferring it saves 0 ms for the returning-user cohort that actually slow-boots. Check whether the deferred work *recurs* on the launches the field hangs come from (read the issue's `release`/version spread — many builds = updates, not fresh installs) before committing.
3. **When the batch-timeout telemetry is opaque, ship a report-only decomposition probe before the fix.** Don't build the lazy-init blind; instrument the named-service timing in the field first (the #53/#107 observability-first pattern), then build the targeted lever with data.
4. **A fork release build is a valid 16 KB-alignment proxy when no native deps changed.** The merge added only a JS devDep, so the shipped 1303 APK's `.so` set == the sprint tree's — audit it directly (`llvm-readelf -l`, min LOAD p_align ≥ 0x4000) instead of building fresh. Field-corroborate via active Android 15/16 users (they couldn't launch if libs were misaligned).

## Boot-gate

- `tsc --noEmit` ✅ (post-merge + post-S34.1) · `check-url-leaks.sh` ✅ · branding-conformance — no new brand strings.
- **Android (A35, One UI 7 / Android 15, release):** 1303 build — 9 cold starts (online+offline) all healthy 2.7–3.7 s, regression pass clean (no FATAL/ANR/crash, RN main running, app foreground). Sprint-tree release APK built at close for parity verification.
- **iOS:** JS-parity — S34's only runtime change is report-only JS (S34.1) + data (rewayat); no iOS-native surface changed. No archive cut (no publish this sprint).

## Publish

**None.** Owner chose "merge now, ride the promote" — S34 merges to `qariah-main`; its rewayat fix + report-only probe land in prod when the owner promotes 1301. The 1300/1301 comparison betas are untouched.
