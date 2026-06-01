# Android runtime-performance investigation — Pixel 3 (2026-05-31, overnight)

**Trigger:** user reported the Qariah Android app feels slow/janky on a physical Pixel 3 (`8BNX1CU9Z`, 2018, 4 GB RAM, Android 12). Standing hypothesis: "it's slow only because it's a debug-over-Metro build" (CLAUDE.md hard-rule #15). User pushback: *"even with debug builds it wasn't this slow before"* → investigate a possible regression. Done in an isolated worktree (`~/claude/qariah-v2-perf`, branch `perf/android-runtime-investigation`, off `qariah-main` f2ccd7c) by a RN+Android perf expert agent tasked to **challenge** the hypothesis.

## Verdict: hypothesis largely correct, no runtime regression. One real but non-regressive cold-start cost.

### Release build is smooth (re-measured with realistic, well-spaced swipes)

| Surface | Frames | Janky | p90 | p99 |
|---|---|---|---|---|
| Listen tab vertical scroll | 270 | **0.0%** | 13 ms | 16 ms |
| Honored Reciters row (photos + Skia mesh, horizontal) | 256 | **0.0%** | 11 ms | 14 ms |
| framestats (120 frames) | — | **0.8%** (1 frame) | 12.5 ms | 13.7 ms (max 18 ms) |

- TOTAL PSS **570 MB**, Swap **384 KB** (no thrash). GPU 6–9 ms.
- **Debug baseline (TECH_DEBT #100):** 1.45 GB PSS, 214 MB swap, 86 skipped frames, ~11 frames across 6 swipes — a different universe. That slowness **is** the debug-over-Metro build.

### The two "scary" signals were both dismissed with evidence
- **gfxinfo "Number High input latency" (580/261/208)** — a **synthetic-injection artifact**. It stayed at 196–261 even on runs that measured **0.0% jank**; `adb shell input` events carry dispatch timestamps that inflate the counter regardless of real smoothness. Real touch won't show it. Not a render problem.
- **"Choreographer: Skipped 80 frames"** — **did not reproduce** across 6+ clean cold starts. One-time, almost certainly the very first launch right after install (see ART note).

### Why "slower than before" is real but is NOT a code regression
1. **Fresh-install ART state.** The APK was installed minutes before testing; ART was at `status=verify` (DEX verified, **not AOT-compiled**) → interpreter+JIT. Android upgrades this to `speed-profile` automatically during idle/charging; **the first launches after any install are genuinely the slowest.** Forcing `cmd package compile -m speed` (no code change): **cold start 6.5 s → 5.83 s (~11%)**, AppInitializer 2.65 s → 2.40 s.
2. **Upstream init-growth, not a Qariah change.** Git history of the splash-blocking path (`app/_layout.tsx prepare()`, `services/AppInitializer.ts`, `MushafPreloadService`, `getAllReciters`) shows the last substantive edits were Sprint 17/24 — nothing recent. Startup cost grew from upstream Bayaan feature accretion (translations, tafseer, WBW, themes, bundled Ibn Kathir tafseer, analytics) all landing in the parallel-init set.

## Cold-start breakdown (release, AOT-compiled)
- ~1.6 s: native init + 46 MB Hermes bundle eval → `Running "main"`.
- ~1.6 s: `expoAudioService.initialize()` + `getAllReciters()` (warm cache → instant; **`EXPO_PUBLIC_KILLSWITCH_URL` is unset in the real config → `isBackendEnabled()` returns immediately, no network fetch** — verified) + catalog-version poll init.
- ~2.4 s: `AppInitializer` parallel services, gated by the two slowest — **Mushaf Preload 2004 ms** (8 Skia FreeType fonts + DigitalKhatt SQLite) and **Adhkar Store Data 2566 ms** (DB → store). Both run in parallel but each holds the splash.

## What changed: nothing (net)
Prototyped reordering `getAllReciters()` to read the AsyncStorage cache before the killswitch fetch (would remove a potential 3 s splash block) — **reverted** after verifying `KILLSWITCH_URL` is unset in the real `.env.local` *and* the installed build → zero measurable win on this device. Per the "prove the fix" bar, no unmeasured fix was shipped. Worktree clean; only on-device change was AOT-compiling the existing APK (the system does this itself; APK binary untouched).

## Recommendations (prioritized) — for user sign-off
1. **Defer `Adhkar Store Data` (2.57 s) + `Mushaf Preload` (2.0 s) out of the splash-blocking set** — Low/Med effort, **~2 s cold-start cut**, highest value. Move both behind `InteractionManager.runAfterInteractions` (the tajweed preload already does this at `_layout.tsx:186`). Neither is needed for the **Listen** tab (the landing screen). **Product trade-off to decide:** Mushaf preload exists to avoid a flash of unstyled Arabic on the Mushaf tab; if a user taps Mushaf within ~2 s of launch (common — core feature), fonts may not be ready → possible brief font-flash. Adhkar similarly for its surface. **Must be boot-gated on BOTH platforms AND verified on the Listen tab (faster) AND the Mushaf/Adhkar surfaces (no regression) before shipping.** This is why it wasn't shipped autonomously overnight — it's a UX trade-off + needs dual-surface verification, best done as its own scoped change.
2. **Ship per-ABI APKs / App Bundle for test sideloads** — Low effort. The release APK is a 308 MB universal build (all four ABIs; `librnskia.so` ×4 ≈ 40 MB). Pixel 3 only uses arm64-v8a. The Play AAB already splits this; use `--bundle` / an arm64 split for sideload test builds to cut install size + first-run dexopt.
3. **Standing rule (hard-rule #15 extension — candidate):** when judging "is it fast," test a **release** build that has run a few idle cycles **or** force `cmd package compile -m speed` first. A just-installed APK is in its slowest ART state (`status=verify`, interpreter+JIT); first-launch numbers are not representative. This is distinct from — and additive to — hard-rule #15 (debug ≠ perf signal): even a *release* build mis-reads as slow on first launch.
4. **Optional hardening (no perf win here):** the killswitch reorder is a latent 3 s risk for any environment that *does* set `EXPO_PUBLIC_KILLSWITCH_URL`. Worth doing defensively; won't change this device's numbers.

## Device state
User's beta **versionCode 1133 (3.1.8)** intact — never uninstalled (no build needed to reach these conclusions). Launches cleanly to MainActivity (COLD, resumed, no FATAL), renders the full Listen tab. Worktree clean on `perf/android-runtime-investigation`; nothing merged.

**Bottom line:** No runtime regression. The release build is smooth (0% scroll jank). Tonight's "extra slow" = debug-over-Metro build (for interaction) + freshly-installed not-yet-AOT-compiled release APK (for cold start). The ~6.5 s cold start is real, addressable via rec #1 (~2 s) if you want to invest a build cycle to prove it and accept the deferred-preload trade-off.

---

## 2026-06-01 — Outcome + Sprint 29 instructions

The cold-start work was scoped to two changes (Adhkar-skip + Mushaf-defer). After
on-device measurement, **only the Adhkar-skip landed**; the Mushaf change was
pulled back as too risky/complicated to ship blind. The investigation branch
`perf/android-runtime-investigation` was **discarded** after extracting the
Adhkar change to `qariah-main`.

### What LANDED on qariah-main (Adhkar-skip only)
`services/AppInitializer.ts` — the two Adhkar startup steps ("Adhkar Service" DB
seed + "Adhkar Store Data" `loadCategories`, the single slowest non-critical
service ~2.5s) are now gated on `isFeatureEnabled('adhkar')`. Qariah ships
`adhkar: false`, so they no longer run. Zero trade-off: the Adhkar surface is
fully gated in the UI already. Validated on Pixel 3 (release, AOT): Listen tab
renders, **Adhkar absent**, no crash. `_layout.tsx` + Mushaf preload were left
exactly as upstream. This change ships with the next sprint's beta — boot-gate
it normally at Sprint 29 kickoff (Android + iOS).

### Measured cold-start (Pixel 3, AOT release) — for reference
- Baseline (no opt): **~5.83s** to interactive.
- Adhkar-skip + Mushaf-defer, proxy-OFF env: **~3.0s** (the ~2.8s saving — both
  opts together).
- Adhkar-skip + Mushaf-**immediate-non-blocking**, **media-native env**: Listen
  appeared ~4.0–4.5s. NOTE the env differs (media-native does a network catalog
  fetch via the Worker on cold start), so this is NOT a clean A/B against the 3.0s
  number — the extra time is confounded by the network fetch, not necessarily the
  Mushaf change. **Isolate env-vs-Mushaf before drawing conclusions.**

### Sprint 29 — Mushaf preload optimization (DEFERRED, not yet shipped)
Goal (per user): Mushaf should **start loading immediately** (parallel from
launch) but **must not gate the home/splash**. Today it's a blocking entry in
`AppInitializer`'s awaited set (`name: 'Mushaf Preload'`, priority 5) that holds
the splash ~2s loading DigitalKhatt SQLite + Skia typefaces — even though the
landing **Listen** tab never touches the Mushaf font stack.

Approach that was prototyped (and reverted): remove the `Mushaf Preload`
registration from `AppInitializer.ts` and fire it non-awaited early in
`app/_layout.tsx` `prepare()`:
```ts
// after expoAudioService.initialize(), NON-awaited:
mushafPreloadService.initialize().catch(err => { if (__DEV__) console.warn(...); });
```
Render surfaces already subscribe via `useMushafFontMgr` (Sprint 17 S17.11) and
re-render when ready; `SkiaPage:730` / `ContinuousMushafView:123` guard `null`
fontMgr, so the worst case is a brief fallback-glyph flash if Mushaf is opened
within ~2s of launch (no crash). `initialize()` is idempotent (`_initPromise`).

**Why it was pulled back / what to verify first:**
1. **Confirm it actually doesn't regress the splash.** On a single-JS-thread,
   firing the ~2s Mushaf work concurrently can contend with the splash-critical
   init. Measure cold-start to-interactive WITH THE SAME ENV (hold env constant:
   run both before/after on the proxy-OFF default catalog) so the media-native
   network fetch doesn't confound the result. Target: stay at/under the
   Adhkar-only number.
2. **Decide the font-flash UX trade-off** with the user (open Mushaf within ~2s
   of launch → fallback glyphs briefly).
3. **Boot-gate BOTH platforms AND both surfaces** (Listen = faster; Mushaf/Adhkar
   = no regression) before shipping — this is a UX-tradeoff change, not a free win.

### Sprint 29 — Android splash logo NOT rendering (NEW, investigate)
During the perf-build cold-start captures the Android native splash showed the
**sage-green background with NO centered logo** (e.g. `/tmp/perf-bracket/at_2.5s.png`).
The app content (Listen tab) renders fine afterward — this is purely the
**native splash** phase. Almost certainly a native splash-config issue
(`expo-splash-screen` / `splash-icon.png` sizing — cf. Sprint 20 S20.2a which
took the Android splash-icon to 30%), NOT caused by the JS startup changes
(which run after the native splash). **Verify whether it reproduces on a clean
sprint-28 public-beta build (1252/1135)** to confirm pre-existing vs. introduced,
then fix the splash asset/config. Cross-ref `assets/branding/README.md` splash
safe-zone math.
