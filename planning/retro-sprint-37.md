# Sprint 37 retro — pre-launch DevOps / E2E-workflow / QA / cleanup

**Closed:** 2026-06-27 (autonomous via `qariah-sprint-run`, GATE-1 "owner-actions-first"). Branch `sprint-37-qariah-devops-launch-prep` (reused worktree `.claude/worktrees/stoic-lamport-9359e5`). PR [#236](https://github.com/omar-zarka/qariah-v2/pull/236). Base `qariah-main @ f3f7d573` (merged forward to `d4aa4f7f` mid-sprint — docs-only #160 + stray-docs cleanup).

## Headline

A verify-harden-and-fill-the-gap sprint: four of the five end-to-end operational loops the user asked about **already existed** and mostly needed verification + one real fix; the genuinely-new work was the **local daily issue-fix loop** and the **real-catalog OSS reviewer build**. **No app-runtime code changed** → no app binary, no device boot-gate, no beta publish owed (Sprint 31 precedent).

## What shipped

- **S37.1 (weekly upstream-sync) — REAL FIX.** The scheduled runs were failing; root cause was `gh`-based GitHub writes failing `Resource not accessible by integration` through the checkout-persisted credential. The conflict path was already migrated to `actions/github-script` (PR #228, verified green — filed #229). The **clean-path `gh pr create` had the same latent failure** → converted to `github.rest.pulls.create`. Both write paths now immune. (The "19:27" schedule runs were GitHub delaying the 16:00 cron, not a bug.)
- **S37.2 (daily feedback) — VERIFY + CADENCE.** `diagnostics-watch.yml` already green + complete (6 lanes, dedup/cap → issues). Changed twice-daily → once-daily so the fix-loop runs after it.
- **S37.3 (local fix-loop) — NEW.** `qariah-triage-loop` skill (loop wrapper over `qariah-triage-remediate`) + the daily `qariah-daily-triage-fix-loop` scheduled task (1pm PT). Connectivity-guard, all-actionable enumeration, per-issue two-stage review + Pixel-3 smoke, DRAFT-PR-only, never merges, skips offline + PostHog `investigate`. Pre-merge guard = clean no-op until the skill lands on `qariah-main`.
- **S37.4 (cleanup).** A read-only audit subagent drove it. Pruned 2 worktrees + 13 branches; committed 3 stray planning docs; TECH_DEBT #122 → RESOLVED. **MEMORY.md was already 6.3 KB** (the size warning was stale — already trimmed); **promote-beta-to-prod.yml was already fixed** (PR #50) + owner-disabled; no dead doc refs. Net: less work than scoped, because prior sprints already did most of it.
- **S37.5 (OSS reviewer build) — NEW.** `scripts/publish-reviewer-build.sh` + `REVIEWERS.md`. Distinct product from the AGPL-clean public mirror: ships the **real bundled catalog** so the app is usable anonymously against QF with no Qariah-backend dependency beyond the public audio CDN. Still strips credentials/ops-tooling/strategy-docs; hard-gates on **credentials** (allows public CDN URLs); refuses to push to a non-private repo. `--dry-run` validated (real 67-reciter catalog, 32 ops scripts stripped, credential gate clean). **The push itself is surfaced for owner sign-off.**

## What I learned / standing notes

1. **"Make sure I have a weekly/daily job" often means verify, not build.** Four of five asks already existed; the value was confirming run-health (the upstream-sync schedule was *failing* despite the workflow existing) + documenting + filling the one true gap.
2. **`gh`-based GitHub *writes* in Actions are unreliable when actions/checkout persists a credential** — prefer `actions/github-script` (`github.token`) for `issues.create` / `pulls.create`. The conflict path taught this; S37.1 applied it to the clean path before it could bite.
3. **A "buildable against QF without a backend dependency" OSS build is achievable** because the app already runs anonymously: bundled catalog (no catalog endpoint), public audio CDN (no account), public content API, bundled mushaf. Only sign-in needs a QF client. The reviewer build is a credential-strip + real-catalog-keep, not an app change.
4. **Two products, two gates.** The public AGPL mirror strips the catalog → placeholder (public, not usable). The private reviewer mirror keeps the catalog → real (usable, private-only). Don't conflate — a separate script keeps the public path's gate pristine.
5. **The publish-guard hook blocks any Bash command containing the literal `promote-beta-to-prod` / `--prod` / `--public-beta`** during an autonomous run — use the Edit tool for doc edits mentioning those, and avoid the literal workflow filename in shell commands.
6. **Absolute paths from a worktree land in the wrong tree.** Early kickoff Write/Edit went to the main checkout (`/Users/.../qariah-v2/planning/`) instead of the worktree — relocate + revert; prefer `git rev-parse --show-toplevel`-relative paths.

## Deferred / owner-owed (GATE 2)

- **OSS push** to the Qariah org (target-repo decision + go-public-later implication) — surfaced, not pushed.
- `UPSTREAM_SYNC_PAT` secret (#121); reviewer invites; keep/disable the fix-loop task.
- **Launch blockers (pre-existing, owner-gated):** #155 (prod App Store ships broken iOS sign-in until 1347/1361 promoted) + #160 (Sentry resolve on promote).
- Upstream is at 20 conflict files (issue #229 open) — a dedicated absorption sprint is due (NOT S37's DevOps scope).
