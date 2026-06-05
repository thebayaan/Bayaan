# Sprint 30 — Cold-start + binary-size + Mushaf-memory performance (Track B)

**Kickoff:** 2026-06-04 · **Branch:** `sprint-30-qariah-perf-cold-start-and-memory` · **Worktree:** `~/claude/qariah-v2-sprint-30` · **Base:** `qariah-main @ cae7bb0`

**Source:** `planning/perf-audit-2026-06-04.md` (full audit, Pixel 3 release-build measurements). This plan is **Track B** (Qariah-side); Track A (upstream Bayaan goodwill PRs) is queued separately as bandwidth permits.

---

## Goal

Cut Pixel 3 cold-start from ~5–6 s to ~3 s and the beta binary by ~125 MB, with **every behavioral change behind a rollback flag** and a full regression + before/after-perf gate before any merge to `qariah-main`.

## Measured baseline (Pixel 3, release `3.1.8 (1259)`)

Cold→first-frame **5.1 s** · cold→interactive **~5–6 s** · splash **blank, no logo** · Listen PSS **378 MB** · Mushaf reading PSS **620 MB peak / ~550 resting** · scroll jank Listen **3.5%** / Mushaf **5.3%** (smooth) · APK **294 MB** (54 MB dead audio, R8 off, 4 ABIs). No crashes/ANR/OOM.

---

## Stories

| ID | Story | TECH_DEBT | Flag / lever | Acceptance |
|---|---|---|---|---|
| **B1** | Fire `mushafPreloadService.initialize()` non-awaited in `_layout.tsx prepare()`; remove it from the awaited `AppInitializer` set | **#110** (advance PARTIAL→DONE) | `featureFlags.deferMushafPreload` (default ON; OFF = today's blocking) | Cold→interactive drops ≥1.5 s **same env**; Mushaf opens correctly cold (no crash, ≤ brief glyph-flash) |
| **B7** | Defer the RN-side DigitalKhatt OTF `Font.loadAsync` (AppInitializer arabic-fonts) to ride with the now-non-blocking preload | #110 | with B1 | No RN-text regression on Mushaf; OTFs still load |
| **B2** | First launch (cold AsyncStorage): `populateReciters(bundledCatalog)` immediately, upgrade live in background | **#116 (new)** | `featureFlags.bundleFirstCatalog` (default ON) | `pm clear` → first launch shows full list + plays audio with no network stall; live upgrade still lands |
| **B3** | Narrow `recentlyPlayedStore` subscriptions: `useRecentlyPlayedStore(s => s.startNewChain)` for action-only consumers; selector for `recentTracks`; `updateProgress` early-return on unchanged list shape | **#117 (new)** | n/a (pure correctness) | Listen tab no longer re-renders on the playback progress tick (verify via render trace / no jank during playback) |
| **B4** | Trim the **sideload** universal APK to `armeabi-v7a,arm64-v8a` (Play AAB keeps all ABIs) | **#119 (new)** | `android-archive.sh --sideload` reactNativeArchitectures override | Sideload APK ↓ ~72 MB; installs + runs on Pixel 3 (arm64) |
| **B5** | Branded splash: render the Qariah logo (+ optional subtle spinner) on the Android native splash | **#111** (re-open — STRUCK but reproduces on 1259) | branding asset | Logo visible on cold launch both platforms; no layout shift into Listen |
| **F3** | Gate/lazy-load the 54 MB adhkar+ambient audio so it isn't statically `require`d when the feature ships OFF | **#118 (new)** → also Track-A upstream seam | flag-gated loader | Qariah APK `.mp3` count → 0 (verify `unzip -l`); build green; no broken refs |

**Out of scope (deferred):** R8/minify (#80 — own QA sprint, user decision); Track-A upstream PRs (A1 Skia paragraph disposal, A2 pageLayoutsCache cap, A3 card memo, A5 virtualize profile list, A6 ReciterImage cachePolicy, A7 follow-along, A8 adhkar-lazy seam, A9 gradient-mesh, A10 boot-order) — opened against Bayaan as bandwidth permits, **reserved as #120 (umbrella)**; B6 reciter thumbnails (needs ops-console/R2 + catalog DATA_VERSION bump — sequence after the cold-start wins).

---

## Divergences planned (cross-ref DIVERGENCE_LEDGER "2026-06-04 — Sprint 30")

- `app/_layout.tsx`, `services/AppInitializer.ts` — already DIVERGED; B1/B7 evolve the boot sequence. Mirror the generic boot-order idea upstream (Track A A10).
- `config/featureFlags.ts` — new `deferMushafPreload`, `bundleFirstCatalog` flags (Qariah override layer).
- `services/dataService.ts` — already DIVERGED; B2 bundle-first ordering in Qariah catalog impl.
- `components/RecitersView.tsx`, `components/hero/ListenTabTopGrid.tsx` — Qariah surfaces; B3 selector fix.
- `scripts/android-archive.sh` — B4 sideload ABI override.
- `utils/adhkarAudio.ts` (INHERITED) — F3 best solved via the upstream lazy seam (A8); Qariah-side interim if needed.
- Android splash asset/config — B5 (#111).

## Upstream PRs planned (Track A — pace against open queue, S29 rule #3; doc-first for unusual shapes, S15 rule)

A1 dispose Skia paragraphs · A2 LRU-cap pageLayoutsCache · A3 memoize cards + hoist styles · A5 virtualize reciter-profile surah list · A6 ReciterImage cachePolicy/placeholder · A7 follow-along per-key selector · **A8 lazy/flag-gated adhkar audio (doc-first)** · A9 cache SurahGradientMesh (doc-first) · A10 boot-order non-blocking preload (doc-first). Each in its own `~/claude/Bayaan-wt-*` (hard-rule #10).

---

## Collision check (Step 0.5 / hard-rule #14)

`ACTIVE_SPRINTS.md`: **zero Active/Closing sprints → no collision.** Branch off `qariah-main`. No R2 catalog mutation this sprint (B6 thumbnails deferred). No DATA_VERSION bump. Upstream PR queue: Track A targets distinct Bayaan files; current open queue ~6 (#291/#292/#296–#299, several now merged) — open A-track PRs only as the queue drains.

## Reserved counters

- TECH_DEBT: **#110 advance**, **#111 re-open**, NEW **#116** (bundle-first), **#117** (store subs), **#118** (adhkar-audio bundling), **#119** (sideload ABI), **#120** (Track-A upstream umbrella). #80 stays deferred.
- DIVERGENCE_LEDGER: new "2026-06-04 — Sprint 30" section.
- DATA_VERSION: **no bump** (stays 9).
- Build number: auto-derive via VERSION_CODE_OFFSET 242 (no override).

---

## Validation plan (no merge to main until all green)

### Static gates (every commit)
`tsc --noEmit` · `eslint .` · prettier (direct binary) · branding-conformance · `check-url-leaks.sh --dry-run`.

### Before/after perf protocol (Pixel 3, RELEASE build, **env held constant** — S28 rule #2)
Baseline = `qariah-main @ cae7bb0` release APK; branch = sprint head release APK. Same catalog env (proxy-OFF default), device idle, screen on. Script: `planning/perf-audit-2026-06-04.md §9`.
Targets: cold→interactive **≤ 3.5 s** · APK (universal) **≤ ~170 MB** · Mushaf resting PSS no worse · scroll/page-turn jank no regression.

### Functional regression matrix (both platforms — `perf-audit-2026-06-04.md §6.2`)
Per-change surface tests. The load-bearing ones:
- **B1/B7:** cold-launch → immediately open Mushaf (<3 s) → page renders, no blank/crash, glyphs correct; partial-ayah seek (Hajar Boussaq Warsh 197–286 → opens at 197); follow-along highlight; WBW; rewayah + font-size switch; continuous mode.
- **B2:** `pm clear` → first launch shows reciters + plays audio; live upgrade lands; airplane-mode first launch usable; photos resolve.
- **B3:** play→background→resume (progress + now-playing correct); loved/favorite toggle reflects on Listen; start-new-chain from every hero/profile/browse entry plays.
- **B4:** install+launch Pixel 3 (arm64) [+ armv7 device if available]; audio + Mushaf render.
- **B5:** logo renders on cold start both platforms; no shift into Listen.
- **F3:** build green; Qariah APK mp3 count → 0; if adhkar re-enabled, audio plays.

### Boot-gate (hard-rule #5 — AFTER the final commit, S26 rule #7)
`qariah-boot-gate-verify` both platforms past splash; Android via **release APK** on Pixel 3 + open a Mushaf page.

### Beta + rollback (S29 rule #5)
Cut an **internal** verification beta (iOS `com.qariah.app.beta` + Play `beta`) — these touch boot/Mushaf/audio — real-device shake-out **before** public/prod. B1/B2 flags stay OFF-capable for one release as the instant rollback lever.

---

## Sequencing (highest ROI first)
1. B1 + B7 (defer Mushaf preload) — biggest cold-start lever
2. B2 (bundle-first catalog)
3. B3 (store selectors)
4. F3 + B4 (drop ~125 MB)
5. B5 (branded splash)
→ then boot-gate + before/after perf + internal beta. Track A opened in parallel as queue permits.

---

## Validated results + decisions (2026-06-04, Pixel 3 release builds)

**Qariah-side code COMPLETE: B1, B7, B2, B3, B4** (commits `d06ee37`, `ee896dd`, `69ab204`, `19e48c5`). All flag-guarded, tsc-green, minimal diffs.

| Story | Device validation |
|---|---|
| **B1+B7** | Clean A/B (same commit + env, only `deferMushafPreload` differs, AOT-compiled, 5 cold starts each): flag-OFF **4.80s** → flag-ON **4.20s** = **~0.6s (~13%)**. Mushaf reading page renders correctly (full Skia glyphs), **no crash** when opened immediately after launch. |
| **B2** | Offline first-launch (`pm clear` + network off): app reaches onboarding (~6–7s) **instead of hanging** on the ~10s catalog-fetch timeout. Bundle-first branch returns the bundled catalog immediately. |
| **B3** | 11 selector narrowings, zero behavior change (selectors return identical values), zero new tsc/lint findings. Exercised in the consolidated build (no crash). |
| **B4** | Consolidated APK **221.7 MB, arm64-v8a + armeabi-v7a only, no x86/x86_64** (−72 MB vs the 294 MB universal). Play AAB untouched. |

**Key finding — B1 is ~0.6s, not the ~2s S28 estimated.** Mushaf Preload ran in a *parallel non-critical batch*, so removing it only drops cold-start to the **next-slowest non-critical service (~1.4s, almost certainly the bundled Tafseer/translation DB imports)**. **The real path to ~3s is a follow-on story: defer/optimize the DB-import services.** Recorded as a Sprint-31 candidate.

**Decisions (user, 2026-06-04):**
- **F3 → upstream A8 seam only.** `utils/adhkarAudio.ts` is inherited-verbatim; a Qariah-side Metro exclusion would diverge `metro.config.js` + couple to `featureFlags.adhkar`. Defer the 54 MB; open a doc-first Bayaan RFC for a lazy/flag-gated adhkar audio loader as the PR queue permits. TECH_DEBT #118. (After F3 lands, APK → ~167 MB.)
- **B5 → deferred.** Android-12 splash shows a small/low-contrast sage logo on sage bg (#111); cosmetic, design-led. Handle separately. #111 stays open.

**Remaining for close-out:** iOS-sim boot-gate (Android extensively validated above); governance (TECH_DEBT #110 advance / #116 / #117 / #119 + ledger + retro + handoff + CLAUDE.md); internal verification beta (S29 rule #5); sprint PR. Track A goodwill PRs (A1 Skia paragraph disposal, A2 pageLayoutsCache cap, A8 adhkar-lazy seam, …) opened as the Bayaan queue drains.
