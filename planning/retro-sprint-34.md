# Retro — Sprint 34 (old-device & Android-version compatibility + upstream absorption)

**Closed 2026-06-12.** Single-session, owner foreground-steering. Detail in `planning/handoffs/handoff-sprint-34.md` + `planning/sprint-34-plan.md` + `planning/sprint-34-test-plan.md` + `planning/v1-v2-fleet-compatibility-analysis-2026-06-12.md`.

## What this sprint was really about

The owner's framing — "I want clear exit criteria and that we're not just doing throwaway work without actually knowing what will be helpful or not" — turned a 6-lever "compat" backlog into a **measure-first triage**. The highest-value output is what we *didn't* build:

- **Low-RAM adaptive mode: deferred** — the Play `deviceRamBucket` floor is 3 GB; there is no measurable ≤2 GB cohort. Building cache-shrinking code would have been effort against a population that isn't there.
- **Defer-DB-imports cold-start lever: killed** — the field hangs are returning *update* users where the expensive Tafseer import is already a no-op. The cheap, obvious lever would have measured <0.3 s and self-killed.
- **Backward-compat (lower minSdk): non-issue** — nobody live is below Android 10, and Expo 55 can't go below 24 anyway.

Each of those was a pre-registered exit criterion (test plan §3) applied *before* writing code. The system worked: two levers reverted at the design stage, not after a wasted build.

## What went well

1. **The shared-Play-package unlock.** Realizing v1 (`vc35`) and v2 share `com.qariah.app` meant one telemetry source covered both, split by versionCode. Without it the "v1 reached more devices" question is unanswerable.
2. **Two lenses beat one.** Play vitals (RAM buckets, but privacy-suppressed) + PostHog HogQL (OS/manufacturer, un-suppressed) — neither alone was trustworthy at ~200 DAU. The discrepancy (vitals showed only Android 14/15/16; PostHog showed Android 11 is the *largest*) was itself the lesson.
3. **Field-evidence killed the cold-start lever cleanly.** `boot_step=catalog-ready` (95%) + the `importBundledIbnKathir` no-op + the build-version spread (update users) → an airtight case in three Sentry/code reads, redirected to a report-only probe instead.
4. **The upstream merge was mostly cosmetic** (S29 rule #4 held — 129 ahead, net-new = the rewayat hotfix). Take-ours for every Qariah-superset hot file; the only real new content absorbed clean.
5. **16 KB + #140 both ruled OUT in-house.** 32/32 libs aligned (static + field-corroborated) and #140 not reproing on the A35-now-One-UI-7 narrowed #140 to S-class hardware — saving a future sprint from chasing an OS-level ghost.

## What we learned (new standing rules — also in CLAUDE.md + handoff)

1. **Size a perf/compat lever against the un-suppressed population before building it** — Play vitals' per-slice privacy floor hides the exact old/low-RAM tail you're targeting; cross-check with PostHog.
2. **A "defer X" cold-start lever is worthless if X is a first-install-only cost** — check whether the deferred work recurs on the launches that actually slow-boot (update vs fresh-install).
3. **When batch telemetry is opaque, ship a report-only decomposition probe before the fix** — don't build the lazy-init blind.
4. **A fork release build is a valid 16 KB-alignment proxy when no native deps changed** — audit the shipped APK's `.so` directly; field-corroborate via active 15/16 users.

## What didn't go perfectly

- **The kickoff plan over-scoped on assumption.** The original S34.1/S34.2 (defer DB imports + low-RAM mode) were both wrong — caught only because the owner pushed for evidence first. Lesson reinforced: a compat/perf kickoff should *budget the measurement spike as story zero*, not assume the levers.
- **TimestampFetchService take-ours drops the `2d06159` RFC-015 refinements** (TECH_DEBT #145). Acceptable (dormant path) but it's debt that re-conflicts next sync until re-absorbed.

## Boot-gate + publish

`tsc` + leak-guard + branding-conformance clean. Android A35 (One UI 7 / A15) release: healthy cold-start + clean regression. iOS: JS-parity (report-only JS + data; no native surface). **No publish** — owner chose merge-now-ride-the-promote; S34's rewayat fix + probe land in prod at the 1301→prod promote.
