# Sprint 34 Plan — Old-device & Android-version compatibility + upstream absorption

**Kicked off:** 2026-06-12 · **Branch:** `sprint-34-qariah-old-device-compat` · **Worktree:** `~/claude/qariah-v2-sprint-34` · **Base:** `qariah-main @ c267b18`

## Goal

Harden Qariah v2's compatibility with the **actual active fleet** — which a 2026-06-12 data analysis ([planning/v1-v2-fleet-compatibility-analysis-2026-06-12.md](v1-v2-fleet-compatibility-analysis-2026-06-12.md)) showed is **OEM-heavy (OnePlus/Samsung/Xiaomi ≈ 87 %), bimodal on Android 11 (40 %) + 14 (33 %), 3 GB+ RAM, nobody below Android 10** — by verifying Android-15+ (16 KB page) readiness, reproducing the One UI 7 boot-hang (#140) now that we have hardware on it, and decomposing the real cold-start bottleneck — while absorbing the owed upstream sync (rewayat-db data-integrity hotfix + #301 `pageLayoutsCache` bound).

**Owner-requested headline** (close-out direction 2026-06-11): "is there anything we can do to increase compatibility with older devices and Android versions?" → TECH_DEBT **#142**.

**Scope refined by data (2026-06-12, owner-confirmed):** the investigation killed two assumed levers and reframed a third —
- **Low-RAM adaptive mode (S34.2) → DEFERRED.** No measurable ≤2 GB cohort (RAM floor 3 GB; OnePlus/Samsung/Google/Xiaomi mid-to-flagship). No evidence it's an issue yet.
- **Backward-compat / minSdk → NON-ISSUE.** v2 floor is minSdk 24 (Android 7.0, Expo 55 default); lowest active user is Android 10 → excludes zero live users, and Expo 55 can't go below 24 anyway. Document + accept.
- **Defer-DB-imports cold-start lever (was S34.1) → REPLACED with a report-only timing probe.** Field evidence (Sentry `boot_step=catalog-ready` 95 %, `importBundledIbnKathir` is a no-op on update launches) showed the deferral wouldn't help the slow-booting cohort. Ship a per-service init-timing probe instead so a future sprint builds the right lever with data.

(R8/minify stays its own future sprint; player-sheet visual pass #143 deferred.)

## Why now

- **Field signal (Sentry 14d, on current 1301 builds):** `slow-cold-start` QARIAHV2-G on OnePlus 8 Pro (Android 11) + Redmi (Android 12); breadcrumbs show init *progressing but slow* → the deferred-DB-imports lever is directly implicated.
- **Diffuse low-RAM OOM cluster** (#143/#125/#150–#154 classified `monitoring` in Sprint 33 — none point-fixable; a device-tier adaptive mode is the systemic answer).
- **Prod-promote composition risk:** the migrating v1 fleet skews old/low-RAM; today's beta cohort under-represents it. Hardening before the 1301→prod promote de-risks the vitals + acquisition recovery.

## Stories

### S34.0 — Absorb `upstream/develop` (129 ahead)
- **Acceptance:** `git merge upstream/develop` on the sprint branch; conflicts resolved preserving every Qariah divergence (S29 rule #1 — `git show <ref>:<file>` on BOTH sides, never infer from two-arg diff polarity). `tsc --noEmit` clean post-merge. URL-leak guard (`scripts/check-url-leaks.sh`) clean post-merge (S29 rule #2 — a wholesale `--theirs` on a `docs/` file can pull a real URL into the OSS-bound tree).
- **Genuinely-new content to confirm landed** (the "129" is largely cosmetic squash-merge artifact per S29 rule #4): **rewayat-db data-integrity hotfix #295** (`33c71b6` ruku-marker + `2717624` two systemic rewayah-DB bugs) — real Mushaf-correctness value on the old fleet; **#301 `pageLayoutsCache` bound** if merged (a #142 lever); SDK-56 roadmap doc (#288, doc-only).
- **Verify content absorbed by spot-check, NOT the count** (S29 rule #4): grep for a known-new upstream artifact in the post-merge tree.

### S34.1 — Per-service cold-start init-timing probe [report-only; replaces the defer lever]
- **Why this and not the defer:** field evidence (see the analysis doc §"Cold-start lever") showed the planned `deferDbImports` lever wouldn't help — 95 % of `slow-cold-start` events stall *inside* `appInitializer.initialize()` (`boot_step=catalog-ready`) on returning/update users (OnePlus 8 Pro / Redmi / A35), where the expensive `importBundledIbnKathir` is already a no-op. The 10s batch timeout only ever names `non-critical-batch`, never a service. We can't build the right lever without decomposing that batch in the field.
- **Acceptance:** `AppInitializer` records each non-critical service's init duration (release-safe — `console.log` is stripped) into a module-readable structure. The existing 8s `slow-cold-start` watchdog in `app/_layout.tsx` (and the `app-init-service-timeout` capture) include the **sorted per-service timings** in the event's `extra`/breadcrumb, so the next build's field data names the slowest service(s) + ms instead of an opaque `non-critical-batch`. Default-on, **report-only, zero boot-behavior change**.
- **Exit:** `tsc` clean; a Pixel 3 / A35 boot-gate cold start produces the per-service timing data (verify in logcat/Sentry); boot path byte-unchanged in behavior. No perf gate (it's instrumentation). Then a *future* sprint builds the measured lever (likely lazy-open the off-Listen-path feature DBs — Tafseer/Translation/WBW/QUL).
- **Upstream-able:** ✅ generic observability → candidate XF-NNN RFC, Qariah-side first + soak (queue at 9 — don't open this sprint).

### S34.2 — Low-RAM adaptive mode → **DEFERRED** (see "Out of scope")
Data killed it: no measurable ≤2 GB cohort. Moved to Out of scope below.

### S34.3 — Android 15+ 16 KB page-size readiness audit [#142 lever 6]
- **Acceptance:** enumerate the release APK's native `.so` libs (Hermes, Skia/`react-native-skia`, Reanimated, RN core, expo modules) and check 16 KB ELF page alignment (`objdump -p` / the NDK `check_elf_alignment.sh` pattern). **Report-first** — produce a table of aligned vs not-aligned at `planning/android-16kb-readiness-2026-06.md`. Android 15+ devices require 16 KB-aligned libs; misaligned libs fail to load → the boot-hang class on the One UI 7 / Android 15–16 spreadsheet hardware (#140) is a *candidate* explanation worth ruling in/out here.
- **Fix only if a clean dep-bump path exists this sprint;** otherwise document the needed upgrades + open a TECH_DEBT row. Do not chase a risky RN/AGP bump inside this sprint (that's its own QA budget, like R8).

### S34.4 — Durable public-release APK archive [#141, Bucket A]
- **Acceptance:** `scripts/android-archive.sh` copies each **public-release** APK to `~/qariah-releases/qariah-{version}-{vc}.apk` (one per public build); publish recipe (`docs/operations/` or the script header) notes it. Closes TECH_DEBT #141 (the 2026-06-11 pre-B3 A/B was only possible because old APKs happened to survive in volatile `/private/tmp`).

### S34.5 — Upstream Bayaan PR comment re-check + responses
- **Acceptance:** re-check the 9 open Qariah-authored Bayaan PRs (#291/#292/#298/#299/#300/#301/#302/#303/#304) for reviewer comments dated after 2026-06-11; reply/address anything new. Per the S33 handoff, #291/#292/#299/#302 were addressed Jun 11 (fix commits as branch HEADs + replies) — confirm + close the loop, no new code unless a comment requires it. **Do not open new RFCs this sprint** — queue is at 9, above the ~6 strain threshold (S29 rule #3).

## Out of scope (deferred, with reason)

- **Low-RAM adaptive mode (#142 lever 2)** — **deferred on data.** No measurable ≤2 GB cohort in Play `deviceRamBucket` (floor 3 GB) and the fleet is OnePlus/Samsung/Google/Xiaomi mid-to-flagship. Revisit only if a low-RAM signal surfaces. `services/deviceCapability.ts` + `lowRamAdaptive` not built.
- **Defer-DB-imports cold-start lever** — **killed on field evidence** (replaced by S34.1's timing probe). The deferred cost is a no-op on the cohort that's actually slow-booting. The *measured* successor (lazy-open off-path feature DBs) waits on S34.1's field decomposition.
- **Lowering minSdk below 24 (backward-compat)** — non-issue (no live user below Android 10) and not possible on Expo 55 / RN. Accept; communicate the historical exclusion delta from Play Console Device Catalog only if a stakeholder needs the number.
- **R8 / minify enablement (#80, #142 lever 3)** — needs its own QA cycle (RN+JSI+Hermes+Reanimated+Skia R8-keep-rule fragility). Own sprint.
- **#143 player-sheet + continue-reading visual/UX pass** — own UX sprint, mock-first (Sprint 19 rule #1). User chose not to bundle.
- **#149 PostHog dashboard metric redefinition** — analytics/owner-facing, not device work.
- **Image-resolution tiering for reciter photos (#142 lever 5)** — media-proxy-dependent; gated on the asset-proxy prod cutover (#107, user-gated).
- **#301 absorb** is IN (via S34.0); the upstream *code* of levers 4/5 lands on merge, not as new Qariah work.

## Owner-owed external actions (flag, do not execute in-sprint)

- **Promote 1301 → prod** — the single highest-impact pending action (fixes the Play-vitals breach + the broken acquisition path where halted prod re-serves ancient v1 to new installs). **Gated on the 1300-vs-1301 soak verdict;** soak started 2026-06-11, ~1 day in — not ready to call yet. This sprint *hardens* the build the migrating fleet will land on.
- **#139** — tester runs the 1305 diagnostic APK on his A55 (zero Sentry events ever; the gating action for the freeze investigation). **Note:** the diagnostic APK was purged from `/tmp` (validating #141); a fresh diagnostic build off current `qariah-main` (now incl. #156) is owed for RTL + tester distribution.
- **#140** — book a Samsung Remote Test Lab session against a 1301+ build to repro the One UI 7 / Android 15–16 boot-hang class on hardware we don't own.

## Divergences planned (cross-ref DIVERGENCE_LEDGER)

New "Sprint 34" section:
- `deferDbImports` flag + AppInitializer reorder (S34.1) — ⚠️ partial-upstreamable (the defer mechanism is generic; the service list is Qariah catalog-specific).
- `services/deviceCapability.ts` + `lowRamAdaptive` flag + adaptive call-sites (S34.2) — ✅ upstreamable (candidate XF-NNN RFC, deferred until soak).
- 16 KB audit doc (S34.3) — not a code divergence (report).
- `android-archive.sh` durable-archive copy (S34.4) — Qariah ops tooling.

## Reserved counters

- **DIVERGENCE_LEDGER:** new "2026-06-12 — Sprint 34" section.
- **TECH_DEBT:** reserve **#144–#147** for spillover (16 KB upgrade path if found; low-RAM-mode upstream RFC; any deferred lever).
- **DATA_VERSION:** no bump (no catalog mutation).

## Upstream PRs planned

- None opened this sprint (queue at 9, above strain threshold — S29 rule #3). S34.2 low-RAM mode is a *future* XF-NNN RFC candidate after Qariah-side soak.

## Boot-gate verification plan

- **Acceptance proxy = Pixel 3** (Android 12, 4 GB — the #142 device) **release** build: cold-start + browse + play within budget, **no OOM in a 10-minute session**; low-RAM adaptive path confirmed engaged; deferred-DB-import flag A/B measured.
- **A35** (SM-A356U1, Android 14) release: regression check on a mid device.
- **iOS:** JS-parity for the flag/store work; archive if any native surface changes (16 KB audit is read-only; low-RAM probe may add a tiny native bridge → archive then).
- Static gates throughout: `tsc --noEmit`, branding-conformance, `check-url-leaks.sh`, jest.

## Collision check (hard-rule #14)

Zero other Active/Closing sprints at kickoff. No contested external state (no R2 mutation, no DATA_VERSION bump planned; the only external write is a beta build at close, uncontested). No collision.
