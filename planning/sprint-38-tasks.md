# Sprint 38 — Task Plan (re-cut 2026-06-29 after attribution)

Decomposed from `planning/sprint-38-plan.md`, **re-cut after the version-attribution probe** (`scratchpad/sprint-38-attribution.md`). Worked in order, one implementer at a time (hard-rule #10), each with two-stage review + Tier-0 verification. Autonomous (`/qariah-sprint-run`).

## ⚠️ Attribution outcome — what changed
The probe (independently confirmed: `vc1255` ∉ v2 build sequence `…1251,1252,1257,1259…`, and #233/#215/#230 are stamped vc1255 which emits Flutter `libflutter.so`/`ryanheise.audioservice` frames) proved:
- **#183 memory-OOM and #189 native-SIGABRT are v1 (vc1255/vc35), NOT v2 code.** → **DROPPED as fixes** (the original Glide/media3 cap would fix a phantom). → triage only (Task 8). TECH_DEBT #149 re-dispositioned.
- **The Play crash/ANR/review backlog is entirely v1** (v2 is beta-only → below Play's privacy floor). The genuine v2 reliability signal lives in **Sentry**.
- **#217 RNS KVO is already fixed** (`f3f7d573` on qariah-main, ships in 1361, zero recurrence) → close as fixed-in-1361 (Task 8).
- **The one genuinely v2-actionable reliability lever = cold-start boot pipeline** (Sentry QARIAHV2-G/-S, firing today on builds 1345/1353; `slow_init_service` names **Tafseer DB** on OnePlus 8 Pro/Android 11).
- **Durable fix for the v1 crash rate + "won't open" reviews = promote a v2 build to prod (owner-gated, OUTSIDE this autonomous run)** — flagged at GATE 2.

---

### Task 1: Gate `BottomSheetModal` backdrop on logical visibility  *(S38.1 — Settings freeze, genuine v2)*
**Story:** S38.1 · **Files:** modify `components/BottomSheetModal.tsx`; audit `components/auth/SignOutConfirmModal.tsx`, `ImportConfirmModal.tsx`, `V1RestoreModal.tsx` + any other consumer.
**Change:** `renderBackdrop` (~L88) renders `<BottomSheetBackdrop>` unconditionally (empty deps) — the H3 touch-eater. Gate on logical `isVisible` (return `null` when `!isVisible`; add to deps), mirroring PlayerSheet `c70efb62`. Audit all consumers.
**Acceptance (Tier 0):** `tsc` clean + `eslint --fix` + RNTL/unit test (closed modal mounts no hit-testable full-screen backdrop).
**Functional acceptance:** Bucket A unit test + queued ADB Tier-2 step (Settings → Sign out → Cancel → tap rows = responsive).
**Fork-discipline:** inherited Bayaan component fix → DIVERGENCE_LEDGER row + upstream PR (Task 9).

- [x] Task 1  *(`09473507` — tsc/eslint clean, jest 146/146; two-stage review PASS; 1 cosmetic MEDIUM = PlayerSheet-precedent tradeoff, no action)*

### Task 2: Cold-start boot pipeline — extend lazy-open + unblock splash-hide  *(S38.2 — HEADLINE v2 reliability lever)*
**Story:** S38.2 (#187 Sentry lane: QARIAHV2-G 48ev/44u, QARIAHV2-S 27ev/17u, builds 1345/1353, `production`/`android`) · **Files:** `services/AppInitializer.ts` (`Uploads Service` ~L436, `Verse Annotations` ~L453), the Tafseer DB lazy path / `importBundledIbnKathir`, the splash-hide gate (`app/_layout.tsx` / `services/bootSentinel.ts`).
**Change (from attribution evidence — `slow_init_service: Tafseer DB` dominant, `boot_step: catalog-ready`/`splash-gate`, OnePlus 8 Pro/Android 11):**
  (a) **Verify** Tafseer's `lazyOpenFeatureDbs` path actually skips `importBundledIbnKathir` on the slow-SoC cohort — it still NAMES Tafseer DB on post-fix builds 1316/1345, so the lazy gate isn't fully covering it. Close the gap.
  (b) **Defer/lazy-open** `Uploads Service` (`AppInitializer.ts:436`) + `Verse Annotations` (`:453`) — they are NOT covered by `lazyOpenFeatureDbs` and still block boot.
  (c) **Unblock the splash-hide gate** so it does not wait on the feature DBs (gate splash-hide on the critical path only; feature DBs open lazily on first surface access).
  Gate behind a flag (e.g. `deferNonCriticalBootServices`, default on) for instant rollback, per S35.1 precedent. **Must not break first-access to Tafseer/Uploads/Annotations.**
**Acceptance (Tier 0):** `tsc` clean + `eslint --fix` + Jest on any new boot-gating logic.
**Functional acceptance:** Bucket B — ADB Tier-2 steps: cold start reaches Listen without stuck splash; first access to Tafseer + Verse Annotations + Uploads still works (lazy open). Boot-gate: no regression. (Slow-SoC repro is best-effort; the OnePlus 8 Pro cohort isn't on hand — the lever is structural.)
**Fork-discipline:** new boot flag/lazy-init → DIVERGENCE_LEDGER row; tenant-neutral → upstream candidate. Run `upstream-first-refactor-check` framing.

- [x] Task 2  *(`bdcfa6bc` + `39d038c6` — deferNonCriticalBootServices flag, Uploads + VerseAnnotations lazy; tsc/eslint clean, services 69/69; two-stage review PASS, 2 findings resolved/accepted)*

### Task 3: #234 — make Arabic-only Mushaf display mode discoverable  *(S38.4a — v2 TestFlight)*
**Story:** S38.4 · **Files:** mushaf display-mode setting (`store/mushafSettingsStore.ts` / `components/MushafSettingsContent.tsx` / reading-theme screen — locate).
**Change:** User couldn't find how to switch to Arabic-only (hide translation/transliteration). Verify the setting works; fix discoverability (clear label/entry point). If the toggle is broken, fix it.
**Acceptance (Tier 0):** `tsc` + `eslint --fix`.
**Functional acceptance:** Bucket B ADB Tier-2 step (toggle Arabic-only → Mushaf renders Arabic-only) or RNTL affordance assertion.
**Fork-discipline:** prefer config/branding-driven discoverability if inherited; assess ledger row.

- [x] Task 3  *(#234 FIXED `f20ef4bf` — MushafSettingsContent toggles always-discoverable; correctly scoped, self-reviewed)*

### Task 4: #200 — fix wrong "last page of reading"  *(S38.4b — v2 TestFlight)*
**Story:** S38.4 · **Files:** `store/MushafSessionStore` recent-page FIFO + `components/hero/ContinueReadingHero`/`RecentReadingCarousel` (locate).
**Change:** Continue Reading shows the wrong last-read page. Root-cause recent-page tracking (off-by-one / surah-vs-page / restore-vs-live). Fix so the surfaced page matches the actual last position.
**Acceptance (Tier 0):** `tsc` + `eslint --fix` + extend store Jest if present.
**Functional acceptance:** Bucket A (reducer Jest) + Bucket B ADB Tier-2 step (read to page N → return → shows page N).
**Fork-discipline:** assess inherited-vs-Qariah; ledger row if `store/` divergence.

- [x] Task 4  *(#200 NOT_A_BUG — tester self-retracted on #199; tracking code correct; comment posted)*

### Task 5: #119 — tafsir download issue  *(S38.4c — v2 TestFlight)*
**Story:** S38.4 · **Files:** `components/screens/TranslationsContent.tsx` + tafsir/translation download manager (locate).
**Change:** "tried to download 3 tafsirs" — root-cause (Sprint-27 single-concurrent-download guard over-blocking? specific 404? stuck progress?). Fix or document-not-a-bug with evidence (S35.4 pattern).
**Acceptance (Tier 0):** `tsc` + `eslint --fix`.
**Functional acceptance:** Bucket B ADB Tier-2 step (download a tafsir → completes) or documented root-cause.
**Fork-discipline:** likely inherited download path; assess ledger row.

- [x] Task 5  *(#119 NOT_A_BUG — build 992 stale (369 versions); Sprint-27 download guard present; comment posted)*

### Task 6: Investigate the v2 `main-thread-stall` (QARIAHV2-1C)  *(S38.6 — NEW, genuine v2 ANR signal)*
**Story:** S38.6 · **Files:** read-only investigation first (Sentry captured ANR stack via `modules/qariah-anr-watchdog`); fix site TBD by the stack.
**Change:** QARIAHV2-1C: 46 events/9 users, **build 1345** (45/46), `production`, Samsung Note10 (SM-N975W)/Android 12 — a genuine v2 native main-thread freeze the ANR-watchdog caught. (a) Pull the captured main-thread stack from Sentry → identify the blocking call; (b) determine if it's a real freeze or a build-1345-specific/watchdog artifact (it's oddly concentrated on one build); (c) fix if clearly actionable, else document the root cause + disposition (the watchdog already gives the recurrence signal). **BOUNDED: investigate + fix-if-clear, not open-ended.**
**Acceptance (Tier 0):** if a fix lands, `tsc` + `eslint --fix` + Jest; if investigation-only, a written root-cause + GH disposition.
**Functional acceptance:** Bucket B ADB step if a fix touches the main thread; else N/A (documented).
**Fork-discipline:** assess per the fix site.

- [x] Task 6  *(`7fe637a4` — QARIAHV2-1C = watchdog doze-artifact, NOT a freeze (already fixed by #214 gate, ages out as 1345 deprecates). Added >30s-drop defense-in-depth. tsc clean)*

### Task 7: Fix the triage-bot v1/v2 version heuristic  *(meta — prevents recurrence of THIS mis-attribution)*
**Story:** tooling · **Files:** `scripts/play-vitals-triage.mjs` (the `MIN_VERSION_CODE = 500 ⇒ v2` assumption) + any sibling that assumes vc≥N ⇒ v2.
**Change:** The bot mis-escalated v1 `vc1255` crashes to `severity:critical` as "v2" because it assumes `versionCode ≥ 500 ⇒ v2`. v1's late Flutter builds (vc1255) AND v2 both exceed 500. Replace with a correct v2 detector: an **explicit v2 versionCode allowlist** (the shipped v2 sequence) OR detect Flutter frames (`libflutter.so`/`ryanheise`/`io.flutter` ⇒ v1) OR check the release/package string. Make the false-positive impossible. Add a test asserting vc1255-with-Flutter-frames is classified v1.
**Acceptance (Tier 0):** `tsc`/node syntax clean + a unit/assert test for the classifier (vc35→v1, vc1255+Flutter→v1, vc1361→v2).
**Functional acceptance:** Bucket A — classifier test.
**Fork-discipline:** Qariah-only ops tooling; no upstream. New behavior → note in DIVERGENCE_LEDGER if it's a tracked script.

- [x] Task 7  *(`ad1380dd` — frame-lineage classifier (V1/V2 patterns), rate-escalation gated on v2; 20 tests, live-validated 14/17 skipped, 0 false positives)*

### Task 8: Attribution-driven backlog triage + #217 close  *(S38.3 + S38.5 + #217 → triage, not code)*
**Story:** S38.3/S38.5/#217 · **Files:** GitHub issues (`omar-zarka/qariah-v2`) + `docs/operations/triage-state.md`. **No app code.**
**Change:** (a) relabel #183 memory-OOM members (#95/#125/#150–153/#160/#212/#215/#216/#233/#242) + #189 native-SIGABRT members (#94/#143/#177/#178/#230) as **v1-noise** — drop the false `severity:critical`, comment "stamped vc1255 = v1/Flutter, not v2 RN code; reopen only if a real v2 versionCode (1257+) surfaces"; (b) relabel the cold-start v1-ANR lane (#74/#98/#154/#161/#179–181/#209/#220) out of `incident:cold-start-hang`; #222=vc1251 deadlock → `fixed-in:1318`; ★ reviews #100/#113/#116/#211 → "v1, durable fix = prod promote off v1"; (c) **close #217 as fixed-in-1361** (clears TECH_DEBT #160 on prod promote); (d) update `docs/operations/triage-state.md` (Resolved-do-not-reopen / Fixed-in / Pinned-open) so `triage-lifecycle` honors it; keep #164/#71/#221/#122/#218/#223/#159/#109/#112 as the v2 cold-start thread (Task 2).
**Acceptance (Tier 0):** triage-state.md schema valid; each action links the attribution evidence.
**Fork-discipline:** outward GitHub actions — scope-authorized. No R2/TestFlight write.

- [x] Task 8  *(`b0afd1a2` — 32 issues closed (30 v1-noise + #217/#222 fixed), 5 false criticals removed, v2 cold-start thread pinned; triage-state.md updated)*

### Task 9: Upstream Bayaan PR — `BottomSheetModal` backdrop-gate footgun  *(S38.1)*
**Story:** S38.1 · **Files:** PR on `thebayaan/Bayaan` (separate worktree off `upstream/develop`). (The OOM-cap upstream PR is DROPPED — not a real fix.)
**Change:** After Task 1 verifies: open a focused Bayaan PR gating the `BottomSheetModal` backdrop on logical visibility (the touch-eater class). Lockfile-pinned prettier (Sprint 36 rule #1); Osman-mergeable shape.
**Acceptance (Tier 0):** PR open + green Bayaan CI. Surface link at GATE 2.
**Fork-discipline:** outward action — scope-authorized; done late.

- [~] Task 9  *(DEFERRED to Sprint 39 / owner — S38.1 validated, but the open Bayaan PR queue is ~11 (>5); per S29 rule #3 (queue pacing), open the BottomSheetModal two-sibling footgun PR once the queue drains to ≤5. In handoff owner-owed.)*

---

## DROPPED (attribution: not v2-actionable)
- ~~Cap Glide memory-cache + media3 LoadControl~~ — #183 is v1 (vc1255). The "7.07% media3 OOM" headline is v1-attributed. Report-only `modules/qariah-memory` probe remains the right instrument; act only if a real v2 versionCode shows the OOM. TECH_DEBT #149 re-dispositioned (Task 8).
- ~~native-SIGABRT fix~~ — #189 is v1 (vc1255). Triage only (Task 8).

## Owner-gated (OUTSIDE this autonomous run — GATE 2 flag)
- **Promote a v2 build to prod** — the durable fix for the v1 crash rate + "app won't open" reviews. Owner-gated (autonomous ceiling = beta only). Clears TECH_DEBT #155/#160 too.

## Tier-2 queued device steps (run at close in `qariah-post-sprint`)
1. Settings → Sign out → Cancel → tap row = responsive (Task 1).
2. Settings → Your Data → Import → Cancel → tap = responsive (Task 1).
3. Cold start → no stuck splash → Listen; first-access to Tafseer/Uploads/Verse-Annotations still works (Task 2).
4. Mushaf Arabic-only toggle renders Arabic-only (Task 3).
5. Read to page N → return → Continue Reading shows page N (Task 4).
6. Download a tafsir → completes (Task 5).
7. Standard boot-gate: past splash → Listen/catalog → reciter profile #114 surah rows.
