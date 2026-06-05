# Qariah v2 — Performance & Reliability Audit + Remediation Plan

**Date:** 2026-06-04
**Author:** Performance audit (RN/Android specialist)
**Device under test:** Pixel 3 (`8BNX1CU9Z`, blueline) — Android 12 / SDK 31, 3.66 GB RAM, SDM845, arm64-v8a
**Build under test:** shipped **release** public-beta `3.1.8 (1259)`, `com.qariah.app` (no DEBUGGABLE flag, `LARGE_HEAP` on). Per hard-rule #15, all responsiveness numbers are from this release build; debug-over-Metro is explicitly out of scope.

> **Purpose of this doc:** capture the audit, split every fix into **Upstream-Bayaan** vs **Qariah-side**, and define a **robust branch-iterate-validate workflow** that proves no app functionality regresses before anything merges to `qariah-main`. No code has been changed.

---

## 1. Executive summary

Once loaded, the app is **smooth on a 2018 device** — scroll and audio playback hold frame budget. The problems are three, and they compound:

1. **Cold start ~5–6 s to interactive** (measured) — the dominant UX issue.
2. **294 MB binary**, incl. **54 MB of bundled audio for features that ship OFF** (Adhkar + Ambient).
3. **Mushaf reading view ~620 MB peak PSS** — on a 4 GB device this invites background-kills that re-trigger the slow cold start.

Throughline: **R8/minification is disabled** (TECH_DEBT #80), masked by `LARGE_HEAP`. R8 is deferred to a dedicated QA sprint (decision recorded below); the rest are mostly config flips and bounded code changes.

---

## 2. Measured baseline (Pixel 3, release) — the before-numbers

| Metric | Result | How |
|---|---|---|
| Cold start → first frame | **5.08–5.47 s** (5 runs) | `am start -W -S` |
| Cold start → interactive content | **~5–6 s** | screenshot bracket (blank at 2s/4s, content by 6s) |
| Splash | blank sage-green, **no logo**, ~5 s | screenshot (TECH_DEBT #111) |
| PSS — Listen tab | **378 MB** | `dumpsys meminfo` |
| PSS — Surah grid | 460 MB | gradient meshes (Gfx 153 MB) |
| PSS — Al-Baqarah reading page | **620 MB peak → ~550 MB resting** | Native 164 / Gfx 192; flat across 16 page-turns (no hard leak) |
| GC during Mushaf | explicit GCs, **~76 ms pause**, native heap pinned 164 MB | logcat |
| Listen scroll jank | **3.5% janky**, p50 16 / p90 25 / p99 38 ms | `dumpsys gfxinfo` |
| Mushaf page-turn jank | **5.3% janky**, p50 16 / p90 21 / p99 26 ms | `dumpsys gfxinfo` |
| Crashes / ANR / OOM (session) | **none** | logcat / dropbox |

**APK composition (universal sideload, 308 MB file / 370 MB uncompressed):**

| Category | Size | Note |
|---|---|---|
| `.mp3` (413 files) | **54.4 MB** | Adhkar (`adhkar:false`) + Ambient (dropped) — **dead weight** |
| native libs (4 ABIs) | 128 MB | only 33 MB (arm64) used on a phone; x86/x86_64 ≈ 72 MB emulator-only |
| Hermes JS bundle | 44.2 MB | `assets/index.android.bundle` — large, inlined data |
| `classes*.dex` | 39 MB | **R8 off** |
| bundled DBs | 38.6 MB | digital-khatt / translations / tafseer |
| fonts (ttf+otf) | 22.5 MB | DK OTFs loaded twice (RN + Skia) |
| images | ~22 MB | full-res, no thumbnails |

---

## 3. Findings, classified by ownership

Ownership verified with `git diff upstream/develop -- <file>` (INHERITED = 0 diff → fix belongs upstream; DIVERGED/QARIAH-ONLY → Qariah-side, mirror the generic part upstream where it helps all forks).

| # | Finding | Sev | Key file(s) | Ownership | Fix owner |
|---|---|---|---|---|---|
| F1 | Mushaf preload `await`ed → blocks splash | **P0** | `services/AppInitializer.ts:288` (DIVERGED), `app/_layout.tsx:253` (DIVERGED) | Qariah-diverged boot; principle generic | **Qariah** (mirror boot-order upstream) |
| F2 | First-launch catalog fetch network-blocking | **P0** | `app/_layout.tsx:244`, `services/dataService.ts` (DIVERGED) | Qariah catalog impl | **Qariah** |
| F3 | 54 MB adhkar/ambient audio bundled for OFF features | **P0** | `utils/adhkarAudio.ts` (**INHERITED**, 411 static `require`) | Bayaan pattern; Qariah ships flag off | **Upstream seam** (lazy/flag-gated loader) → both forks win |
| F4 | x86/x86_64 ABIs in sideload APK (~72 MB) | P1 | `android/gradle.properties` (INHERITED default) | distribution choice | **Qariah** (gradle property override) |
| F5 | Skia `SkParagraph`s never `dispose()`d → GC churn / 164 MB native heap | **P1** | `components/mushaf/skia/SkiaLine.tsx:181` (**INHERITED**), `.../QuranView/SkiaVerseText.tsx:197` (**INHERITED**), `WBWVerseView.tsx:495` (**INHERITED**) | Bayaan mushaf | **Upstream** |
| F6 | `pageLayoutsCache` unbounded, not cleared | P1 | `services/mushaf/JustificationService.ts:992` (**INHERITED**), `QuranTextService.ts:56` (**INHERITED**) | Bayaan mushaf | **Upstream** |
| F7 | Playback tick re-renders whole Listen tab | **P1** | `components/RecitersView.tsx:482` (DIVERGED), `recentlyPlayedStore.updateProgress` (DIVERGED) | Qariah Listen-tab redesign | **Qariah** |
| F7b | ~10 components whole-subscribe store for a stable action | P1 | `ListenTabTopGrid.tsx:120` (QARIAH-ONLY), `RandomRecitationHero`, `BrowseReciters`, `ReciterProfile`… (mixed) | mixed | **Both** (split per file) |
| F8 | Blank logo-less splash ~5 s | P1 | Android splash asset config (TECH_DEBT #111) | Qariah branding | **Qariah** |
| F9 | Full-res CDN photos into 40–120 px cards; no `cachePolicy`/placeholder | P2 | `components/ReciterImage.tsx:62` (**INHERITED**) + catalog `image_url` (Qariah/R2) | component=Bayaan, thumbnails=Qariah | **Both** (component upstream; thumbnails Qariah ops-console/R2) |
| F10 | `SurahGradientMesh` 4-radial-gradient SVG **per cell** | P2 | `components/hero/SurahGradientMesh.tsx` (**INHERITED**); used in `SurahCard`/`RewayatCard`/`CountryCard` | Bayaan component | **Upstream** (cache/static-image) |
| F11 | Reciter-profile surah list un-virtualized `.map()` (up to 200 cards) | P2 | `components/reciter-profile/components/SurahList/index.tsx:292` (DIVERGED +1/-2 → base inherited) | Bayaan base | **Upstream** |
| F12 | `SurahCard`/`SurahItem`/`RecentReciterCard` unmemoized / styles in render | P2 | `SurahCard.tsx:66,179` (DIVERGED), `SurahItem.tsx:56` (DIVERGED), `RecentReciterCard.tsx` (**INHERITED**) | Bayaan card logic | **Upstream** (Qariah absorbs) |
| F13 | `useLoved`/`useFavoriteReciters`/`useProgress` whole-store + fresh-array | P2 | `lovedStore.ts:202` (**INHERITED**), `progressStore.ts:50` (**INHERITED**) | Bayaan stores | **Upstream** |
| F14 | Follow-along re-renders whole visible verse list per ayah | P2 | `.../QuranView/index.tsx:369,408` (DIVERGED), `ContinuousListView.tsx:393` | Bayaan render + Qariah seam | **Upstream** (Qariah mirrors) |
| F15 | DK OTFs (2.5 MB×2) loaded twice (RN `Font.loadAsync` + Skia) | P2 | `AppInitializer.ts:387` (DIVERGED), `MushafPreloadService.ts:14` (INHERITED) | mixed | **Qariah** (defer RN copy with preload) |
| R1 | R8/minify + shrinkResources disabled | P1 (deferred) | `android/app/build.gradle:69,138`, `gradle.properties` | Bayaan default | **Qariah QA sprint** (see §7) |

**Reliability:** clean session — no crashes/ANR/OOM/LMK for the app. Sentry correctly drops `environment==='development'`. Foreground-service audio hardened (POST_NOTIFICATIONS). Two **system** ANR traces exist from 2026-05-20 but are unattributable (root-only `/data/anr`, no dropbox entry) and predate this build — not actioned.

**Already good (do not regress):** Hermes + New Arch on; `inlineRequires`; Adhkar-skip optimization live; providers/PostHog/Auth/QF-pulls all behind the splash gate; per-ayah (not per-frame) highlight throttling; async SQLite; granular selectors in mini-player/now-playing.

---

## 4. Execution — two tracks

### Track A — Upstream Bayaan PRs (goodwill/chore; benefits all forks)

Per the Sprint-15 rule, anything with an unusual shape goes **doc-first**; mechanical fixes open directly. Pace against the open queue (Sprint-29 rule #3 — don't exceed ~6 open PRs). Each in its own `~/claude/Bayaan-wt-*` worktree (hard-rule #10).

| PR | Scope | Files | Shape |
|---|---|---|---|
| A1 | Dispose Skia paragraphs on memo recompute/unmount | F5 | `SkiaLine`, `SkiaVerseText`, `WBWVerseView` | mechanical |
| A2 | LRU-cap `pageLayoutsCache` + clear in `clearCaches()` | F6 | `JustificationService`, `QuranTextService` | mechanical |
| A3 | Memoize cards + hoist `StyleSheet.create` out of render | F12 | `SurahCard`, `SurahItem`, `RecentReciterCard` | mechanical |
| A4 | Narrow player-store selectors + memoized derivations | F13, F7b | `lovedStore`, `progressStore` (+ action-only consumers) | mechanical |
| A5 | Virtualize reciter-profile surah list (drop inline `.map`) | F11 | `SurahList/index.tsx` | medium |
| A6 | `ReciterImage` `cachePolicy:'memory-disk'` + placeholder/recycling | F9 | `ReciterImage.tsx` | mechanical |
| A7 | Follow-along: per-key active selector, drop `currentVerseKey` from `renderItem`/`extraData` | F14 | `QuranView/index.tsx`, `ContinuousListView.tsx` | medium |
| A8 | **Lazy / flag-gated adhkar audio loader** (don't static-`require` 400+ files) | F3 | `utils/adhkarAudio.ts` + a `branding`/flag seam | **doc-first** (multi-tenant seam — Bayaan keeps adhkar, gets lazy-load; Qariah bundles 0 when off) |
| A9 | Cache/static-image `SurahGradientMesh` instead of per-cell SVG | F10 | `SurahGradientMesh.tsx` | doc-first |
| A10 | Boot-order: start Mushaf preload non-blocking; bundle-first catalog | F1, F2 | `AppInitializer`, `_layout`, `dataService` (Bayaan equivalents) | doc-first (boot-sequence change) |

> Qariah absorbs each on the next `upstream/develop` sync once merged (squash-merge workflow; verify by content spot-check, not the cosmetic ahead-count — Sprint-29 rule #4).

### Track B — Qariah-side branch (`perf/cold-start-and-memory` off `qariah-main`)

These touch Qariah-diverged or Qariah-only files and ship without waiting on Osman. **Every behavioral change lands behind a flag for instant rollback** (feature-flags-not-deletions discipline).

| B-task | Finding | Change | Flag / lever |
|---|---|---|---|
| B1 | F1 | Don't `await mushafPreloadService.initialize()`; let `useMushafFontMgr` cover late arrival | `featureFlags.deferMushafPreload` (default ON; OFF restores blocking) |
| B2 | F2 | First-launch: `populateReciters(bundledCatalog)` immediately, upgrade live in background | `featureFlags.bundleFirstCatalog` |
| B3 | F7 / F7b | `RecitersView`/`ListenTabTopGrid` → `useRecentlyPlayedStore(s => s.startNewChain)` + selector for `recentTracks`; `updateProgress` early-return on unchanged list shape | n/a (pure correctness) |
| B4 | F4 | Trim sideload APK to `armeabi-v7a,arm64-v8a` (keep all ABIs for Play AAB) | gradle property override in `android-archive.sh --sideload` |
| B5 | F8 | Branded splash logo + subtle spinner | branding asset |
| B6 | F9 | Generate downscaled reciter thumbnails in ops-console/R2; repoint catalog `image_url` | catalog `DATA_VERSION` bump (external-state — hard-rule #14 pre-flight) |
| B7 | F15 | Defer RN-side DK OTF `Font.loadAsync` to run with the (now non-blocking) Mushaf preload | with B1 |

---

## 5. Branch & iteration workflow

```
qariah-main
  └── perf/cold-start-and-memory        (Track B; one worktree)
        ├── B1 deferMushafPreload  (flagged)
        ├── B2 bundleFirstCatalog  (flagged)
        ├── B3 store-selectors
        ├── B4 abi-trim
        ├── B5 splash
        └── B7 dk-otf-defer
  └── Track A → separate ~/claude/Bayaan-wt-* worktrees → PRs to thebayaan/Bayaan
```

- One commit per task; `tsc --noEmit` + eslint + prettier + branding-conformance green on **every** commit.
- After each behavioral task, run the **functional regression matrix (§6.2)** for the surfaces that task touches — not just the happy path.
- Land flags **default-ON** so the beta exercises the new path, but keep the OFF path wired for one release as the rollback lever.

---

## 6. Robust test / validation plan

### 6.1 Static gates (every commit, both repos as relevant)
- `npx tsc --noEmit` — clean
- `eslint .` — clean (rule is `error`)
- `prettier --check` (via `node node_modules/prettier/bin/prettier.cjs` — Sprint-23 rule #7)
- branding-conformance lint (exact CI filter, run locally)
- `check-url-leaks.sh --dry-run` (mandatory post-merge gate — Sprint-29 rule #2)

### 6.2 Functional regression matrix (manual on Pixel 3 release APK + iOS sim)

Each perf change maps to the surfaces it could break. **A change is not done until its row passes on both platforms.**

| Change | Must still work (test steps) |
|---|---|
| **B1 defer Mushaf preload** | (a) Cold-launch → immediately tap **Mushaf** before ~3 s → page renders (no blank/crash, no missing glyphs); (b) open Al-Baqarah, turn 10 pages; (c) **partial-ayah seek** (Hajar Boussaq Warsh 197–286 opens at 197); (d) follow-along audio highlight tracks; (e) WBW view; (f) rewayah switch + font-size change; (g) continuous (vertical) mode. |
| **B2 bundle-first catalog** | (a) `pm clear com.qariah.app` → first launch shows full reciter list + **plays audio**; (b) background-upgrade to live catalog (version poll) without UI flap; (c) airplane-mode first launch still usable; (d) reciter photos resolve. |
| **B3 store selectors** | (a) Play → background → resume: progress bar + now-playing correct; (b) Continue-Listening card updates (if/when re-enabled); (c) loved/favorite toggle reflects on Listen tab; (d) start-new-chain from each hero/profile/browse entry still plays. |
| **B4 ABI trim** | Install + launch on Pixel 3 (arm64) **and** one armv7 device if available; audio + Mushaf render. |
| **B5 splash** | Logo + spinner render on cold start both platforms; no layout shift into Listen tab. |
| **B6 thumbnails** | Reciter images render crisp at card + profile + now-playing sizes; offline cached; `DATA_VERSION` bump verified; no stale-cache (cache-bust). |
| **A1 paragraph dispose** | Render 30+ pages forward+back; follow-along highlight; **no blank text, no crash on dispose**; memory drops vs baseline. |
| **A2 layout-cache cap** | Switch rewayah + font size repeatedly; layout stays correct; no recompute jank spike. |
| **A3/A12 card memo** | Active-track highlight + download progress still update on the right card. |
| **A5 virtualize profile list** | Full-Quran reciter: scroll all 114 surahs, switch rewayat tabs, tap-to-play any surah; scroll position retained. |
| **A7 follow-along** | Only entering/leaving ayahs re-render; highlight + auto-scroll still land on the right ayah. |
| **A8 adhkar lazy** | Build succeeds; APK mp3 count → 0 for Qariah (verify `unzip -l`); on a Bayaan/adhkar-ON build, adhkar audio still plays. |

### 6.3 Performance before/after protocol (scripted, Pixel 3, release build)

Run the **same** script on `qariah-main` (baseline) and on the branch head; compare. Env held constant (same catalog env, device idle, screen on). Script in §9.

Pass criteria (targets, not hard gates):
- Cold start → interactive: **≤ 3.5 s** (from ~5–6 s).
- APK (universal): **≤ ~170 MB** (from 294 MB) after F3+F4.
- Mushaf reading-page resting PSS: **≤ ~480 MB** (from ~550) after A1/A2.
- Scroll/page-turn jank: **no regression** (stay ≤ ~6% janky, p99 ≤ ~40 ms).
- No new GC-pause increase on the Listen tab during playback (F7).

### 6.4 Boot-gate (hard-rule #5)
Both platforms launch past splash on the **post-change** tree: iOS sim (Listen tab) + Android Pixel 3 **release APK** (Listen tab + open a Mushaf page). Run via `qariah-boot-gate-verify` skill **after** the final commit (Sprint-26 rule #7 — boot-gate the close-out commit, not just mid-sprint).

### 6.5 Beta validation before prod (Sprint-29 rule #5)
These changes touch the boot sequence + Mushaf + audio — exactly the surface the boot-gate can't fully cover. Cut an **internal** verification beta (iOS `com.qariah.app.beta` + Play `beta` track), real-device shake-out, **then** public/prod. Pre-flight the external-state HEAD check (hard-rule #14) before any catalog rewrite for B6.

### 6.6 Rollback levers
- B1/B2 behind flags → flip OFF without a rebuild path change.
- B4/B5 are build/asset-only → revert commit.
- Track A only lands in Qariah via a future upstream sync → never blocks Qariah prod.

---

## 7. R8 / minification — deferred to a QA sprint (decision: 2026-06-04)

Keep TECH_DEBT #80 deferred. Documented expected wins so it's ready to scope:
- DEX 39 MB → likely ~18–22 MB; smaller method count → faster class-load at startup (contributes to the 5 s first-frame).
- Smaller install + faster `dex2oat`.
- **Risk that earns the QA sprint:** RN + Hermes + JSI + Reanimated + Skia + expo modules all have keep-rule footguns; a missing `-keep` surfaces as a release-only runtime crash that debug never shows. Needs its own boot-gate + full regression matrix (§6.2 in entirety) + a soak beta.
- Scope when taken: enable `android.enableMinifyInReleaseBuilds=true` + `enableShrinkResources=true`, build release APK, run §6 in full on the Pixel 3, diff `mapping.txt`-deobfuscated Sentry symbolication.

---

## 8. Suggested sequencing (highest ROI first)

1. **B1 + B7** (defer Mushaf preload) — biggest cold-start lever, low risk, flagged.
2. **B2** (bundle-first catalog) — kills first-launch network stall.
3. **B3** (store selectors) — removes Listen-tab playback re-render storm.
4. **F3 via A8 + B4** (drop 54 MB audio + trim ABIs) — ~125 MB off the beta binary.
5. **B5** (branded splash) — perceived speed while real fixes bake.
6. **A1 + A2** (Mushaf memory) — lowers background-kill risk.
7. **A3/A5/A6/A7/F10** P2 polish bundle.
8. **R1** R8 — its own QA sprint.

Items 1–5 are ~1 focused day, no architectural risk, and should land cold start near ~3 s and cut the beta APK by ~125 MB.

---

## 9. Appendix — repeatable Pixel 3 perf-measurement script

```bash
#!/usr/bin/env bash
# scripts/perf-measure-android.sh — run on baseline AND branch, same env, compare.
set -euo pipefail
PKG=com.qariah.app; ACT=$PKG/.MainActivity
echo "## COLD START x5 (first frame)"
for i in 1 2 3 4 5; do
  adb shell am force-stop $PKG; adb shell sleep 2
  adb shell am start -W -S $ACT | grep -E "TotalTime|WaitTime"; adb shell sleep 4
done
echo "## TTI bracket (blank vs content)"
adb shell am force-stop $PKG; adb shell sleep 1; adb shell am start $ACT >/dev/null
for t in 2 4 6 8; do adb shell sleep 2; adb shell screencap -p /sdcard/tti_$t.png; adb pull /sdcard/tti_$t.png /tmp/; done
echo "## MEM: Listen tab"; adb shell dumpsys meminfo $PKG | grep -E "TOTAL PSS|Graphics|Native Heap:|Java Heap:"
echo "## (navigate to a Mushaf reading page manually, then:)"
echo "##   adb shell dumpsys meminfo $PKG | grep -E 'TOTAL PSS|Graphics|Native Heap:'"
echo "## SCROLL JANK (reset, swipe, read)"
adb shell dumpsys gfxinfo $PKG reset >/dev/null; adb logcat -c
for i in 1 2 3 4; do adb shell input swipe 540 1700 540 500 250; adb shell input swipe 540 500 540 1700 250; done
adb shell dumpsys gfxinfo $PKG | grep -E "Total frames|Janky frames|90th|95th|99th"
adb logcat -d | grep -iE "Choreographer.*Skipped|freed.*LOS" | tail
echo "## APK COMPOSITION"
adb shell pm path $PKG | sed 's/package://' | while read p; do adb pull "$p" /tmp/base.apk; done
unzip -l /tmp/base.apk | awk '$4~/\.mp3$/{m+=$1} $4~/\.dex$/{d+=$1} $4~/index.android.bundle/{b=$1} END{printf "mp3=%.1fMB dex=%.1fMB jsbundle=%.1fMB\n",m/1e6,d/1e6,b/1e6}'
```
