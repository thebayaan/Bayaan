# Handoff — Sprint 30 (Cold-start + binary-size + Mushaf-memory performance)

**Headline:** Five flag-guarded Qariah-side perf wins landed + device-validated on the Pixel 3 (B1/B7 cold-start, B2 first-launch, B3 re-renders, B4 binary size) + Osman's #292 review addressed both sides. B1 measured ~0.6s (not ~2s) — the real next lever is the bundled DB imports. F3 (54 MB audio) and B5 (splash) deferred by user decision.

## What landed

PR: _(opened at close — sprint-30-qariah-perf-cold-start-and-memory)_. 9 commits, +524/−37 across 20 files (bulk = planning docs).

| Story | Commit | Notes |
|---|---|---|
| B1+B7 defer Mushaf preload + DK OTFs | `d06ee37`, `5b0cfb1` | flag `deferMushafPreload` (default on); ~0.6s clean A/B; Mushaf renders, no crash |
| B2 bundle-first catalog | `69ab204` | flag `bundleFirstCatalog` (default on); offline first-launch validated |
| B3 narrow recentlyPlayedStore subs | `ee896dd` | 11 selector fixes; zero behavior change |
| B4 sideload ABI trim | `19e48c5` | APK 221.7 MB phone-only; AAB untouched |
| #292 download-guard own-state | `b588da6` | addresses Osman; Qariah-side |
| Governance | _(close commit)_ | retro/handoff/ledger/TECH_DEBT/CLAUDE.md/manifest |

## What didn't land

- **F3 (54 MB adhkar/ambient audio)** — DECISION (user): upstream A8 seam only. `utils/adhkarAudio.ts` inherited-verbatim; no Qariah Metro hack. Open doc-first Bayaan RFC as queue permits. APK → ~167 MB once adopted. TECH_DEBT #118.
- **B5 (splash logo #111)** — DEFERRED (user). Small/low-contrast sage logo on sage bg, Android-12 SplashScreen API. Design-led. #111 open.

## Deferred to Sprint 31 (primary kickoff input)

1. **Defer the DB-import services off the splash-blocking init** — the real ~1.4s cold-start lever (B1 only got ~0.6s because Mushaf was one of several parallel non-critical services; the next-slowest is the bundled Ibn-Kathir tafseer + translation DB imports). Pattern: same as B1 — `InteractionManager.runAfterInteractions` or non-awaited fire, flag-guarded, dual-surface verified. **Highest-value perf follow-on.**
2. **F3 upstream A8 RFC** — lazy/flag-gated adhkar audio loader (doc-first, S15 rule); Qariah adopts on merge → −54 MB.
3. **B5 splash (#111)** — design-led; bump logo size + contrast against sage bg, verify on Pixel 3.
4. **Track A goodwill PRs** (inherited-verbatim perf fixes from the audit): A1 dispose Skia paragraphs (`SkiaLine`/`SkiaVerseText`/`WBWVerseView`), A2 LRU-cap `pageLayoutsCache`, A3 memoize cards, A5 virtualize reciter-profile surah list, A6 `ReciterImage` cachePolicy, A7 follow-along per-key selector. Open as the Bayaan queue drains (currently ~4 open). Full list in `planning/perf-audit-2026-06-04.md §4 Track A`.
5. **R8/minify (#80)** — own QA sprint (user decision; keep-rule risk).
6. **Standing carryovers** from S29: #71, #94, #95, #97, #99, #104, #106, #112; S28 asset-gating PROD go-live (#107/#108/#109, user-gated).

## Osman / upstream PR queue

- **#292** (download-guard) — was `CHANGES_REQUESTED`; fixed both asks (own-state guard `a8c1b4c` + reframed description + ack comment). External-contributor re-request-review API is blocked (omar-zarka lacks write); the comment + new commit notify Osman.
- **#291, #298, #299** — no review yet; nothing to do.
- Upstream sync: nothing owed — Qariah current (only a trivial eslint-comment cleanup on `upstream/develop` since S29; rewayat-db hotfix already absorbed by S29). The "129 ahead" is the cosmetic squash-merge artifact.

## New standing rules

See retro §"New standing rules" — the load-bearing one: **A/B cold-start by flipping a flag in the same build, never by comparing against a prior build** (env confound). Plus: parallel non-critical batches hide the real bottleneck; `prettier --write` reformat-the-world trap on drifted hot files.

## Boot-gate

- **Android: release-validated on Pixel 3** (`8BNX1CU9Z`) — Listen past splash, Mushaf reading page renders (full Skia glyphs), offline first-launch reaches onboarding, no FATAL/SIGSEGV/SIGABRT.
- **iOS: Release archive SUCCEEDED** (full native compile + link + sign of all deps; build 1270 → TestFlight) + beta installable. No native deps changed this sprint (JS flags + one gradle-script change), so the iOS JS bundle is identical to the Android-real-device-validated build (Sprint 17 rule #2). A separate Debug-sim launch was not run — the successful Release archive is a stronger build signal and the internal beta is the runtime shake-out vehicle.

## Beta (both platforms, build 1270, marketing 3.1.8 — internal verification)

- **iOS** `3.1.8 (1270)` on `com.qariah.app.beta` (QF prelive), **Delivery UUID `75a1f1d6-8de6-4c20-8c0c-c7e5aaa6cf04`**, archive `Qariah-beta-3.1.8-1270.xcarchive`. Auto-derived (count + offset 242); cleared the 1257 beta floor.
- **Android** `3.1.8 (1270)` on Play **beta** track, **Edit `16624371730568873511`** (committed, **auto-sent for review** — this path did NOT need a manual "Send for review", unlike S29). AAB `/tmp/qariah-3.1.8-1270-s30-beta.aab` (222 MB) + sideload APK `/tmp/qariah-3.1.8-1270-s30-beta.apk` (221.7 MB, phone-only via B4). Cleared the 1261 Play floor.

**Play-upload gotcha (new this sprint):** the worktree's `scripts/android-upload-play.sh` (branched off `cae7bb0`) hardcodes `changesNotSentForReview=true`, which **this** app/track now REJECTS ("Changes are sent for review automatically. The query parameter changesNotSentForReview must not be set."). The **main repo's copy is adaptive** (commits WITHOUT the param first, retries with) and committed cleanly. **The adaptive fix needs to land on `qariah-main`** — it appears to be an uncommitted local change in the main checkout. Flagged for the user. (Google has flipped this param's requirement twice in ~a week — S29 rule #6 said it was required; now it's rejected.)
