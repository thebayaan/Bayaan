# Sprint 41 — Task Plan

Derived from `planning/sprint-41-plan.md`. Worked in order; checkbox flips only after both review stages pass. S41.0 was completed at kickoff (PR #257 merged `ffe3f8fb`).

Throwaway-merge sizing (kickoff): `upstream/develop` → **8 conflict files / 18 changed total** — `services/timestamps/TimestampFetchService.ts` (RFC-019 vs `'local'` hand-patch), the analytics-opt-out quartet (`services/analytics/AnalyticsService.ts` + its test + `store/analyticsConsentStore.ts` add/add + `app/(tabs)/(d.settings)/index.tsx`), `app/_layout.tsx`, `components/player/v2/PlayerSheet.tsx` (#308 round-trip), `config/branding.d.ts`.

---

### Task 1: Merge upstream/develop + adopt RFC-019 `timestampLocalProvider`

**Story:** S41.1  ·  **Files:** the 8 conflict files above + `config/branding.js` + `assets/data/timings/index.ts` consumers + any new upstream files
**Change:** `git merge upstream/develop`; resolve per policy: TimestampFetchService → take THEIRS wholesale (carries the RFC-019 seam), then wire Qariah's bundled Zaynab-Talha timings through `branding.timestampLocalProvider` (+ coverage list per the RFC-019 shape) using the lazy call-time `require()` pattern (S24 rule #2); analytics quartet → prefer upstream's merged-final, re-graft Qariah-only deltas (jest expo-device mock / `DROP_NON_PROD_INGESTION` shims per S36 rule #4); `app/(tabs)/(d.settings)/index.tsx` + `app/_layout.tsx` → keep OURS (hot Qariah files; ours are supersets of the round-tripped #303/#304 content — verify by diff, graft any genuinely-new upstream lines); PlayerSheet → whichever side is the behavioral superset of the Redmi backdrop+body gates (S24 rule #4 site — verify `sheetMode` gating survives); `config/branding.d.ts` → union (all Qariah fork fields + upstream's new types).
**Acceptance (Tier 0):** merge + adoption committed · `npx tsc --noEmit` exit 0 · **full** `npx jest` green (incl. the 5 analytics suppression tests) · `npx eslint --fix` on changed files · no `Bayaan` brand strings introduced outside `config/branding.*`
**Functional acceptance:** Bucket A — a Jest assertion that the local timestamp path resolves for Zaynab Talha's rewayat (`f543c610-837d-5fc5-825f-0b51752aa3a4`) through the new seam (extend an existing timestamps/branding-invariants suite or add one); device confirmation queued as a named Tier-2 step (Mushaf Player Settings shows Zaynab Talha).
**Fork-discipline flags:** retires the `'local'`-timestamps divergence (DIVERGENCE_LEDGER update + TECH_DEBT #93 → RESOLVED at close) · upstream-first check not needed (this consumes an upstream seam we authored) · after merge, comment + close issue #260 (orchestrator).

- [x] Task 1 — merge `f8811e29` + adoption `d5d9ff86` + registry fast-follow `e2086ce8` (reviewer-found Follow-Along gap fixed; RED→GREEN-proven regression test). tsc 0 · Jest 172/172. Both review stages passed.

### Task 2: Re-apply PR #208 — js-thread-freeze fix

**Story:** S41.2  ·  **Files:** `components/SurahItem.tsx`, `components/player/v2/PlayerSheet.tsx`
**Change:** Re-apply the intent of PR #208 (its diff is the spec, fetched via `gh pr diff 208`) onto the post-Task-1 tree: narrow SurahItem's `usePlayerStore` subscriptions (`queue.tracks` whole-array / `currentIndex` / `playback.state`) to scalar per-row selectors (`isCurrentTrack` / `isCurrentlyPlaying` booleans) so a queue swap re-renders only the affected rows; gate PlayerSheet's heavy QuranView mount on `sheetMode === 'full'`. Reconcile with the current PlayerSheet (post-Redmi gates + post-merge) rather than blind-applying the old diff.
**Acceptance (Tier 0):** `tsc` clean · full Jest green · eslint clean on both files
**Functional acceptance:** Bucket B — named Tier-2 device steps queued: (1) open a large-catalog reciter profile → tap play on row N → audio starts AND row N shows the playing indicator while other rows are unchanged; (2) expand the full player (backdrop gate unbroken); (3) pause/resume from the mini player. Plus an RNTL/unit assertion if the selector shape is cheaply assertable.
**Fork-discipline flags:** none new (perf fix to inherited files; #208 already RN-expert-reviewed — upstream-PR candidate later, not this sprint). At close: close PR #208 as superseded + comment #184 with fix-in-build.

- [x] Task 2 — re-applied PR #208 onto the SDK-56 base (`b1e3b3f2`): SurahItem scalar-boolean selectors + PlayerSheet `sheetMode==='full'` mount gate. tsc 0 · Jest 172/172 · eslint 0-err. Stage-2 review: no ≥80 findings; two notes captured — a sub-threshold close-transition Tier-2 check (queued) + SurahCard sibling still whole-array-subscribed (→ TECH_DEBT, out of scope). RNTL render-count test skipped (Skia-heavy component; Bucket-B device steps queued in `sprint-41-tier2-device-steps.md`).

### Task 3: Review + merge PR #262 (worktree env bootstrap); sync main into the sprint branch

**Story:** S41.6d  ·  **Files:** `scripts/bootstrap-worktree.sh`, `.claude/skills/qariah-sprint-kickoff/SKILL.md` (PR #262's diff)
**Change:** Two-stage review of the PR diff (spec sanity: idempotent, no secrets echoed, correct main-checkout source paths; quality: shell hygiene). If sound → merge #262 to `qariah-main` (GATE-1 approved) → `git merge origin/qariah-main` into the sprint branch.
**Acceptance (Tier 0):** PR merged (or findings posted + deferred if unsound) · sprint branch synced · `bash -n scripts/bootstrap-worktree.sh` parses
**Functional acceptance:** Bucket A — dry-run the script against this worktree (it should no-op/refresh idempotently, matching its own claim).
**Fork-discipline flags:** external-state write (merge to qariah-main) — GATE-1 approved; ACTIVE_SPRINTS shows no other active sprint (hard-rule #14 clear).

- [x] Task 3 — PR #262 reviewed (sound: idempotent, no secrets echoed, correct main-checkout resolution) + squash-MERGED to qariah-main (`99ab188f`) + synced into the branch (`d85286e0`). Functional check: `bash -n` ✓ + live dry-run no-ops idempotently (all files present).

### Task 4: Bayaan #306 — rebase onto develop + address CHANGES_REQUESTED (prepare-only, orchestrator pushes)

**Story:** S41.4a  ·  **Files:** Bayaan repo (`~/claude/Bayaan` + a dedicated worktree), branch `feat/rfc-018-community-reflections-provider`
**Change:** Read Osman's full 2026-06-23 review; rebase/merge the branch onto current `upstream/develop` (now SDK 56 + RFC-019 — expect `branding.d.ts` + package conflicts); address every ask; format with the lockfile's prettier 3.8.1 restoring develop's formatting on touched files (S36 rule #1); STAGE commits locally + draft point-by-point replies. **Do NOT push or post** — return the diff + drafts for orchestrator review; the orchestrator pushes + replies after review.
**Acceptance (Tier 0):** Bayaan `tsc` clean in the worktree · diff vs develop is additive-focused · drafts cover every review point
**Functional acceptance:** Bucket A — Bayaan-side unit/type checks (the seam is no-op-when-unset; assert default-off compiles + any existing RFC-018 tests pass).
**Fork-discipline flags:** external-state write = push to `omar-zarka/Bayaan` PR branch + PR replies (orchestrator-gated, prepare-only for the agent).

- [x] Task 4 — merged develop into the PR branch (`b1effb7`, one import conflict) + `190ba9d` fixes Osman's 3 follow-ups (URL-scheme gate, provider-agnostic a11y label, locale note); pushed + point-by-point reply posted. Bayaan tsc 0 · jest 136/136.

### Task 5: Bayaan timer-type chore PR (TECH_DEBT #168) (prepare-only, orchestrator pushes)

**Story:** S41.4b  ·  **Files:** Bayaan repo — `utils/debounce.ts`-class timer-handle types in the 3 files named by TECH_DEBT #168 (`debounce` / `StorageManager` / `downloadStore`)
**Change:** New branch off `upstream/develop`; apply the 3 byte-identical `ReturnType<typeof setTimeout>` fixes Qariah shipped in Sprint 40; open as one small focused chore PR (Osman-mergeable shape). Prepare-only; orchestrator reviews then pushes + opens the PR.
**Acceptance (Tier 0):** Bayaan `tsc` clean · diff = exactly the 3 type fixes
**Functional acceptance:** Bucket A — type-level only (tsc is the proof).
**Fork-discipline flags:** TECH_DEBT #168 → REPORTED at close.

- [x] Task 5 — [thebayaan/Bayaan#313](https://github.com/thebayaan/Bayaan/pull/313) opened (`c0ca664`, 5 files/5 lines, clean-history rebuild; honest framing — consistency chore, not a build fix: baseline develop tsc was already clean). Actual fix set was FIVE sites (not 3): + PlayerSheet.tsx + player/types/state.ts.

### Task 6: Collapse tripled AndroidManifest share-intent filters (TECH_DEBT #169)

**Story:** S41.5  ·  **Files:** `android/app/src/main/AndroidManifest.xml`
**Change:** Dedupe the 3× SEND/SEND_MULTIPLE intent-filter pairs → 1 pair. Try `npx expo prebuild --platform android --no-install` in a scratch copy first; if the regen diff is noisy beyond the dedup (fresh post-SDK-56 churn), hand-edit the manifest instead (minimal-diff wins). Preserve Qariah's manifest annotation comments (POST_NOTIFICATIONS / AD_ID-strip cross-references) and all existing permissions exactly.
**Acceptance (Tier 0):** manifest diff = ONLY the dedup (no permission/element changes) · `git diff` reviewed line-by-line
**Functional acceptance:** Bucket B — named Tier-2 device step queued: after release install, `adb shell dumpsys package com.qariah.app` shows exactly one SEND + one SEND_MULTIPLE audio share filter and the app still appears as a share target.
**Fork-discipline flags:** mirror the change into any config-plugin source of truth if one drives these filters (check `expo-share-intent` plugin config in `app.config.ts` first — if the plugin re-adds them on prebuild, the fix belongs at the plugin/config layer, not the committed manifest; S32 rule #4).

- [x] Task 6 — `3d644b9a`: deduped 3× SEND/SEND_MULTIPLE `audio/*` pairs → 1 pair (drift from repeated non-clean prebuilds; plugin config already emits one pair, so no config-layer change needed — S32-rule-#4 checked). Minimal diff, annotations preserved, XML well-formed. Caught + fixed an illegal `--` in the XML comment. Tier-2 dumpsys check queued.

### Task 7: Attribute the 2026-07-04 QARIAHV2-G recurrence (#164)

**Story:** S41.6a  ·  **Files:** none (analysis) — possibly `docs/operations/triage-state.md`
**Change:** Query Sentry for QARIAHV2-G events since 2026-06-30: which `release`/`dist`/build did the 07-04 event(s) come from — the old 1345/1347 public-beta cohort (pre-`deferNonCriticalBootServices`) or an SDK-56 internal build (1549–1562)? Comment the attribution on #164; update `triage-state.md` (e.g. bump `fixed-in:` to the correct build or pin) so the lifecycle bot behaves correctly.
**Acceptance (Tier 0):** n/a (no code)
**Functional acceptance:** evidence-cited comment on #164 + a coherent ledger state.
**Fork-discipline flags:** none.

- [x] Task 7 — #164 attributed: 07-01/07-04 recurrence is a pre-1518 straggler on ONE Xiaomi Redmi (builds 1353/1508), zero events on ≥1518 or SDK-56 — NOT a launch-base regression. Comment posted; `triage-state.md` corrected (fixed-in 1345→1518 + do-not-reopen ≥1518 guard); #164 re-closed not-planned. Cross-cutting gap → TECH_DEBT #172 (build-blind Sentry reopen pass).

### Task 8: Disposition #259 (MIUI Play crash) + #261 (iOS network noise)

**Story:** S41.6b/c  ·  **Files:** none (analysis) — possibly `docs/operations/triage-state.md`
**Change:** #259: frame-lineage discipline — read the stack in the issue; `com.miui.*` stub frames + versionCode → classify (v1 Flutter / v2 RN / MIUI-system artifact); comment + relabel/close per taxonomy. #261: read the Sentry issue (`fetch failed: network connection was lost`, iOS, low) — if it's benign transient-network noise reaching Sentry, disposition (comment; recommend a fingerprint/filter only if trivially safe — else TECH_DEBT row).
**Acceptance (Tier 0):** n/a
**Functional acceptance:** evidence-cited comments/labels on both issues.
**Fork-discipline flags:** none.

- [x] Task 8 — #259: MIUI `perfdebug` OOM on a HandlerThread, 100% OS/`com.miui.*` frames, vc1255 (v1), 1 user/0.00% → closed NOT_PLANNED, folded into the #183 v1-noise cluster. #261: root-caused to the best-effort community-reflections `.catch` escalating transient iOS -1005 → **fixed** (`ce452fce`, beforeSend transient-drop extended to the reflections `source` tags + regex widened to the -1005 class; observability-only). Both commented. SurahCard sibling → TECH_DEBT #173.

### Task 9: Prettier 3.8.1 tree-wide reflow (TECH_DEBT #167) — LAST code task

**Story:** S41.3  ·  **Files:** tree-wide (one commit)
**Change:** `npx prettier --write .` as a single isolated commit after all content tasks. No logic changes.
**Acceptance (Tier 0):** `npx prettier --check .` exit 0 · `tsc` exit 0 · full Jest green · `git diff -w <parent>..HEAD` is empty-or-trivial (whitespace-only proof) — this mechanical proof substitutes for LLM review of the commit
**Functional acceptance:** Bucket A — the whitespace-only proof + green suites.
**Fork-discipline flags:** TECH_DEBT #167 → RESOLVED at close. Post-sprint whole-branch `/code-review` should assess the branch diff EXCLUDING this commit (run it on the pre-reflow range or read the reflow commit as mechanical).

- [x] Task 9 — `e7eaad6a`: `prettier --write .` via the LOCAL 3.8.1 binary (`npx` masked it with a hoisted 2.8.8 — S23 rule #7). `prettier --check .` now 0; tsc 0; Jest 172/172; GitHub Actions `on:` keys verified intact (no boolean coercion); the "invalid YAML" scare was a missing-PyYAML-module artifact. 170-file reflow, isolated last commit. TECH_DEBT #167 → RESOLVED (post-sprint flips it).
