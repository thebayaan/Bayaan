# Sprint 34 — Test & Verification Plan (pre-registered exit criteria)

**Written 2026-06-12, before building anything.** The whole point: each old-device/low-RAM lever gets a **falsifiable success metric decided up front**. A lever that doesn't move its number gets **reverted, not shipped** — no throwaway work dressed up as a win. Baselines are measured *first* so the targets are real, not aspirational.

> **⚠ AMENDED 2026-06-12 (same day, post-investigation).** The fleet/field data analysis ([v1-v2-fleet-compatibility-analysis-2026-06-12.md](v1-v2-fleet-compatibility-analysis-2026-06-12.md)) applied this plan's own discipline *before* building and **killed two levers up front** — the system working as intended:
> - **S34.2 (low-RAM mode) — DEFERRED:** no measurable ≤2 GB cohort. The §3 S34.2 test design below is not executed this sprint.
> - **S34.1 (defer DB imports) — REPLACED by a report-only timing probe:** field evidence showed the deferred cost is a no-op on the slow-booting cohort. The §3 S34.1 perf gate (≥0.8 s) is **void**; S34.1's new exit is "the per-service timing decomposition appears in field/boot-gate data" (report-only, no perf gate).
> The §3 device matrix + S34.0 / S34.3 criteria and the measurement commands below stand unchanged.

Anchored in standing rules: Sprint 30 #1 (A/B by flag-flip in ONE build+env, never across installed builds), #2 (a parallel batch hides the bottleneck — a deferral only buys down to the next-slowest), #4 (`am start -W` first-frame, not a `restoreSession`-confounded screenshot), hard-rule #15 (release builds only for any perf/responsiveness signal; debug + emulator are functional-only).

---

## 1. The honest framing of what we can and can't measure

We own a **Pixel 3** (Android 12, 4 GB, real) and an **A35** (now Android 15 / One UI 7, ~8 GB, real). Neither is the absolute worst case (a 2 GB Android-10 phone). So our on-device measurements give us, in descending confidence:

1. **Direction + magnitude of the cold-start / memory improvement** — measured for real on the Pixel 3. *High confidence.*
2. **The adaptive path engages and is functionally safe** — forced on via a debug override + a low-RAM emulator. *High confidence.*
3. **The app survives a genuinely memory-constrained environment** — 2 GB emulator with `ro.config.low_ram=true`. *Medium confidence (emulator memory ≠ real silicon).*
4. **The real low-RAM/old population actually benefits** — *inferred* from the PSS-headroom delta (MB we free on the Pixel 3 is headroom a 2 GB device gets too) + **closed externally** on real low-end hardware via Firebase Test Lab or Samsung RTL.

The key methodological move that makes the memory work measurable on hardware we own: a **`forceLowRam` debug override** so we can flip the adaptive mode ON on a *real* device and measure the PSS delta directly. Without it we'd only have emulators, which lie about memory performance.

---

## 2. Device / environment matrix

| Environment | What it is | VALID signal | NOT valid for |
|---|---|---|---|
| **Pixel 3** (A12, 4 GB, real) | #142 acceptance proxy | Cold-start A/B (S34.1), peak-PSS A/B (S34.2), functional acceptance | — |
| **A35** (A15 / One UI 7, real) | newly on the affected OS | 16 KB runtime confirm (S34.3), One UI 7 / Android-15 regression, **#140 boot-hang repro attempt** | low-RAM (it has plenty) |
| **Low-RAM emulator** (2 GB AVD, `ro.config.low_ram=true`, API 31/33) | forced-constrained | adaptive path engages (S34.2a), constrained-OOM directional (S34.2c), old-API functional | responsiveness, exact MB |
| **Old-API emulators** (API 30/31 = A11/12) | old runtime | functional + API-conditional code paths (S34.3) | responsiveness |
| **Firebase Test Lab / Samsung RTL** (external, optional) | real low-end + old-OS hardware we don't own | last-mile real-device validation on genuine 2–3 GB / old-OS phones | costs setup; FTL robo is shallow |

---

## 3. Per-lever test design + EXIT CRITERIA

### S34.1 — Defer bundled DB-import services (cold-start)

- **Setup:** ONE release APK with the `deferDbImports` flag (Sprint 30 #1). `adb shell am start -W -n com.qariah.app/.MainActivity` → `TotalTime`; plus a logcat-emitted JS "Listen-interactive" timestamp marker (release strips `console.log` — emit via a `Sentry.addBreadcrumb` or a native log that survives, or a one-frame `nativePerformanceNow()` marker). **N = 5 cold launches per arm** (force-stop + clear-from-recents between), median.
- **Baseline first:** measure flag-OFF cold-start on the Pixel 3 before touching anything.
- ✅ **EXIT (ship):** flag-ON reduces **median time-to-Listen-interactive by ≥ 0.8 s** on the Pixel 3 **AND** zero functional regression — cold-start → open Mushaf → open a translation → open a tafseer all still load correctly (the deferred services must finish before their first consumer, or the consumer tolerates not-ready).
- ❌ **KILL (revert, document the number):** improvement **< 0.3 s**, OR any consumer breaks. Per Sprint 30 #2 the realistic ceiling is bounded by the *next*-slowest init service, so a sub-0.3 s result means the bottleneck moved elsewhere and the deferral isn't earning its risk.

### S34.2 — Low-RAM adaptive mode

Three gates — **all three** must pass to ship; (b) is the kill gate.

- **(a) Engages correctly.** On a forced-low-RAM context (2 GB emulator with `ro.config.low_ram=true`, **and** a `forceLowRam` debug override on the Pixel 3), assert: `isLowRamDevice` resolves true → expo-image memory-cache budget reduced, list draw-distance capped, Sentry replay + diagnostics heavy-probe sampling disabled, reciter-face collage falls back (existing `qariahReciterFaceCollage`). Verify each via logcat/dumpsys. A high-RAM device (A35) must take the *unchanged* path.
- **(b) Actually reduces memory — THE KILL GATE.** Pixel 3, ONE release build, `forceLowRam` ON vs OFF, a **fixed scripted 10-min session** (cold start → browse reciters → open a reciter profile → play a recitation → open Mushaf → scroll → background/foreground). Sample **peak PSS** every 15 s via `adb shell dumpsys meminfo com.qariah.app | grep TOTAL`.
  - ✅ **EXIT:** mode-ON cuts **peak PSS by ≥ 75 MB (or ≥ 10 %)** vs mode-OFF, with no functional regression and no UX breakage that matters (collage→fallback is acceptable; broken images are not).
  - ❌ **KILL the weak adaptations:** any individual adaptation contributing **< ~15 MB** gets dropped — keep only the ones that move PSS. (Likely heavy hitters: collage fallback + image-cache budget; likely light: replay-off, which mostly helps CPU/jank not PSS — keep it for its own reason but don't count it here.)
- **(c) Directional survival (constrained emulator).** 2 GB AVD: run the same scripted session mode-OFF (expect `lowmemorykiller` kill / heavy GC thrash / OOM on the Mushaf or collage path) vs mode-ON (expect survival). Directional only — emulator memory ≠ real silicon — but a clean OFF-dies/ON-survives is the closest in-house proxy for "does it help the failing case."

### S34.3 — Android 15+ 16 KB page-size readiness

- **Static (no device, the "API problem"):** unzip the release APK, for each `lib/arm64-v8a/*.so` check max `LOAD`-segment alignment via `llvm-readelf -l` (or the NDK `check_elf_alignment.sh`). PASS = every lib aligned to **2\*\*14 (16384)**. Produce the table at `planning/android-16kb-readiness-2026-06.md`.
- **Runtime confirm:** the release build launches + plays + renders Mushaf on the **A35 (Android 15)** with no native-lib-load failure.
- ✅ **EXIT:** all `arm64-v8a` libs 16 KB-aligned **AND** A35-15 runtime clean. (Strong prior: Gradle 9 + Expo-managed AGP ≥ 8.5 aligns by default — this may already pass, in which case S34.3 is a 30-min confirmation + we *know* 16 KB isn't the boot-hang cause.)
- ❌ **If any lib is 4 KB-aligned:** identify the dep + the upgrade path (AGP/NDK bump, or a newer dep build), document + TECH_DEBT row; fix only if the upgrade is clean this sprint (no risky RN/AGP bump inside this sprint — that's its own QA budget, like R8).

### S34.0 — Upstream absorption

- ✅ **EXIT:** merge resolves preserving Qariah divergences; `tsc` clean; `check-url-leaks.sh` clean; rewayat-db hotfix (#295) content present (spot-check, not the count — S29 #4); post-merge boot-gate passes.

---

## 4. #140 + One UI 7 — folded in (the A35 moved into the affected class)

The A35 auto-updated to **Android 15 / One UI 7** — the OS family of the boot-hang cluster (#140) that we previously owned no hardware for. So:

- **Attempt the #140 boot-hang repro on the A35** on a 1301+ build, online and offline. If it repros → we can root-cause locally (huge). If not → the cluster is S25-Ultra/S23+-class specific → Samsung RTL session for that hardware (and RTL's emulators cover the lower Android versions the user mentioned).
- **16 KB runtime confirmation** (S34.3) runs on the A35-15.
- **General Android-15 / One UI 7 regression pass** on the A35 at close (it's now our newest-OS real device).

---

## 5. Last-mile external validation (real low-RAM hardware we don't own)

Inference from the Pixel-3 PSS delta is strong but not proof for a genuine 2 GB phone. Two options to close it (decide at S34.2 (b) once we have a real PSS number to justify the effort):

- **Samsung RTL** (free; user already has access) — book a real low-end A-series (e.g. A0x, 2–3 GB) + an S25-class for #140; RTL emulators cover older Android versions. Best for Samsung + the boot-hang.
- **Firebase Test Lab** (broader OEM coverage, automated robo/instrumentation; needs a Firebase project + a test target) — best for a one-shot "does it launch + not-OOM across 8 real low-end phones" sweep. More setup.

**Recommendation:** lead with the Pixel-3 forced-low-RAM PSS A/B (in-house, this sprint) to *size* the win; only spend RTL/FTL time if the PSS delta clears the kill gate and is worth confirming on real low-end silicon. Don't burn external-lab time validating a lever we haven't first shown moves the number.

---

## 6. Runnable measurement commands (so this isn't hand-wavy)

```bash
# Cold-start (N=5 per arm, force-stop between)
adb shell am force-stop com.qariah.app
adb shell am start -W -n com.qariah.app/.MainActivity      # read TotalTime

# Peak PSS sampling during the scripted session
while true; do adb shell dumpsys meminfo com.qariah.app | grep -E "TOTAL PSS|TOTAL:"; sleep 15; done

# Simulate memory pressure (trim callbacks)
adb shell am send-trim-memory com.qariah.app RUNNING_CRITICAL

# Low-RAM emulator (after creating a 2GB AVD)
emulator -avd low_ram_avd -memory 2048
adb shell setprop ro.config.low_ram true   # or bake into the AVD's build.prop

# 16 KB alignment audit
unzip -o app-release.apk 'lib/arm64-v8a/*.so' -d /tmp/apklibs
for f in /tmp/apklibs/lib/arm64-v8a/*.so; do
  echo "== $f =="; llvm-readelf -l "$f" | grep -A1 LOAD | grep -i align
done   # PASS = Align 0x4000 (16384) on every LOAD
```

---

## 7. Exit-criteria summary (the one table to hold us honest)

| Lever | Device | Metric | Ship if | Kill if |
|---|---|---|---|---|
| S34.1 init-timing probe (report-only; *replaced* DB-import defer) | Pixel 3 / A35 boot-gate | per-service timings appear in field/Sentry; boot behavior unchanged | timing decomposition present + `tsc` clean + no behavior change | N/A (no perf gate — instrumentation) |
| ~~S34.2 low-RAM mode~~ | — | — | **DEFERRED — no ≤2 GB cohort** | — |
| S34.3 16 KB readiness | static + A35-15 | `arm64-v8a` lib LOAD alignment | all 16 KB-aligned + A35 runtime clean | any 4 KB lib → document upgrade path |
| S34.0 upstream | post-merge tree | tsc + leak-guard + content spot-check + boot-gate | all green | — |
