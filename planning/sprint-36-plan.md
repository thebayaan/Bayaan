# Sprint 36 — Upstream Bayaan PR review-drain + approved-RFC code

**Kicked off:** 2026-06-18 (autonomous via `qariah-sprint-run`).
**Branch (Qariah side):** `sprint-36-qariah-upstream-pr-drain` (worktree `.claude/worktrees/goofy-robinson-3cfe0a`), base `qariah-main @ 3f258c02`.
**Trigger:** Osman (`osmansaeday`) did a full review sweep across all 9 open Qariah-authored Bayaan PRs on 2026-06-18 ~20:50Z.

## Goal
Drain the upstream Bayaan PR review backlog — address every review comment on the 9 open Qariah-authored PRs, tighten the 3 RFC docs, open the upstream **code PRs** for the two RFCs whose shape Osman approved (RFC-018, RFC-019) — AND back-port the two findings that are real bugs in Qariah's *shipped* app (#304 analytics-privacy + #303 release string), with a Tier-2 boot-gate + internal/beta publish.

## Worktree map (Bayaan side — all share `~/claude/Bayaan/.git`, node_modules symlinked)
| PR | Branch | Worktree |
|---|---|---|
| #292 | chore/translations-download-in-progress-guard | ~/claude/Bayaan-wt-dl-guard |
| #298 | chore/browsegrid-keyboard-persist-taps | ~/claude/bayaan-pr-wt/browsegrid-keyboard-persist-taps |
| #300 | qariah/perf-dispose-skia-paragraphs | ~/claude/bayaan-pr-wt/perf-dispose-skia-paragraphs |
| #301 | qariah/perf-cap-pagelayoutscache | ~/claude/bayaan-pr-wt/perf-cap-pagelayoutscache |
| #303 | qariah/sentry-cold-start-observability | ~/claude/bayaan-pr-wt/sentry-cold-start-observability |
| #304 | feat/analytics-opt-out-toggle | ~/claude/bayaan-pr-wt/analytics-opt-out-toggle |
| #291 | feat/rfc-017-server-driven-config-envelope | ~/claude/bayaan-pr-wt/rfc-017-server-driven-config-envelope |
| #299 | feat/rfc-018-community-reflections-provider | ~/claude/bayaan-pr-wt/rfc-018-community-reflections-provider |
| #302 | qariah/rfc-019-timestamp-local-provider | ~/claude/bayaan-pr-wt/rfc-019-timestamp-local-provider |
| RFC-018 code | feat/rfc-018-community-reflections-code (off upstream/develop) | ~/claude/bayaan-pr-wt/rfc018-code |
| RFC-019 code | feat/rfc-019-timestamp-local-code (off upstream/develop) | ~/claude/bayaan-pr-wt/rfc019-code |

## Stories
- **U1 #292** — Alert title casing `Download In Progress`, extract shared alert helper, intentional-haptic comment. (cross-guard already own-state-only.)
- **U2 #298** — add `keyboardShouldPersistTaps` to the React.memo comparator.
- **U3 #300** — fix use-after-free (`paragraphMapRef` eviction on dispose) + dispose leaked `WBWVerseView.measureTextWidth` paragraph. (memory-safety)
- **U4 #301** — hoist `MAX_CACHED_PAGES_PER_PARTITION`; soften MRU wording; note unbounded partition count.
- **U5 #303** — replace `as` cast w/ type guard; add `appId != null` to release; named `SLOW_BOOT_THRESHOLD_MS`.
- **U6 #304** — gate consent store hydration before `setPostHogInstance`; guard `identifyUser`; suppression tests; nits.
- **U7 #291 RFC-017** — reconcile "conformant by construction" (RFC-010 flat shape; RFC-016 doc/code skew); debounce wording; name guaranteed fallback layer; drop 018/019 number guesses.
- **U8 #299 RFC-018** — provider↔component coupling/no double-fetch; 3-caller VerseItem blast radius; hot-path/ErrorBoundary contract.
- **U9 #302 RFC-019** — document `hasSurah` exact-allow-list asymmetry + local-bypasses-`has_timestamps`; title→provider+list pair.
- **U10 RFC-018 code PR** — `branding.communityReflectionsProvider` + render-slot seam (nullable, no-op when unset).
- **U11 RFC-019 code PR** — `branding.timestampLocalProvider` + `timestampLocalSurahList` (exact-allow-list).
- **Q1 (Qariah back-port) #304-mirror** — fix hydration race + ungated `identifyUser` in Qariah-main (live privacy bug from Sprint 32).
- **Q2 (Qariah back-port) #303-mirror** — guard the release string against `undefined@…` in Qariah-main.

## Execution model
- Upstream stories: per-PR isolated background subagents push commits + return drafts; **orchestrator reviews each diff, then posts the maintainer reply / opens the code PRs** (maintainer-facing acts kept under direct control).
- Qariah back-ports: done in the sprint worktree, mirroring the exact upstream fix approach so Qariah + Bayaan stay in sync.

## Verification plan
- Bayaan PRs: `npx tsc --noEmit` clean per worktree (+ jest for #304) + Osman's PR CI is authoritative.
- Qariah back-ports: `tsc`, jest, branding-conformance, URL-leak guard, then **Tier-2 release boot-gate BOTH platforms** (`qariah-boot-gate-verify`) before the internal beta. Baseline = tsc-green on the fresh worktree (qariah-main HEAD is the shipped 1347 candidate; full launch baseline folded into the close Tier-2).

## Publish plan (autonomous ceiling)
- Qariah back-ports → **internal TestFlight + Play internal track ONLY** from the sprint branch. Never `--public-beta`, never prod. `.claude/.autonomous-run` marker armed.

## Counters reserved
- DIVERGENCE_LEDGER: new "2026-06-18 — Sprint 36" section (Qariah back-ports + RFC-018/019 upstream-seam pointers).
- TECH_DEBT: #155 is the prod-promote row; reserve **#156+** if any new rows.
- DATA_VERSION: no bump.

## Collision check (hard-rule #14)
Zero Active/Closing sprints at kickoff. No contested external state. Upstream PR queue is ours (Osman's review sweep). No collision.
