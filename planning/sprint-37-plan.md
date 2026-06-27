# Sprint 37 — Pre-public-launch DevOps / E2E-workflow / QA / cleanup

**Kickoff:** 2026-06-27 (autonomous via `qariah-sprint-run`, GATE 1 approved "owner-actions-first").
**Branch:** `sprint-37-qariah-devops-launch-prep` (worktree reuses `.claude/worktrees/stoic-lamport-9359e5`, off `qariah-main @ f3f7d573` — deliberately reusing the existing isolated worktree rather than spawning another, since worktree clutter is itself an S37.4 cleanup target).
**Base:** `qariah-main @ f3f7d573`.
**Collision check (hard-rule #14):** zero Active sprints; Sprint 36 is merged (PR #210). No contested external surface.

## Goal

Make the four end-to-end operational loops trustworthy for public launch (weekly upstream sync · daily feedback intake · daily local issue-fix loop · OSS reviewer mirror) and clean up the private repo's code + docs — so launch runs on verified automation, not hope.

## User-requested scope (5 asks) → stories

### S37.1 — Weekly Bayaan upstream-sync job (ask #1): FIX + verify green-on-schedule
- **State:** `upstream-sync.yml` exists, never auto-merges (correct), but **its scheduled runs are failing** (2026-06-15, 06-22 schedule + a 06-23 dispatch all `failure`; only a later manual dispatch went green — likely PR #228's `actions/github-script` createIssue fix). Reliability on the *cron path* is unproven.
- **Acceptance:** diagnose the scheduled-run failure; fix it; trigger `workflow_dispatch` and confirm green; confirm a clean cron path opens a PR (never auto-merges) and a conflict path opens an issue; update `docs/operations/automation-inventory.md` + `weekly-upstream-sync-status.md`.
- **Owner-gated (surface, don't perform):** set `UPSTREAM_SYNC_PAT` repo secret so the opened PR triggers CI (TECH_DEBT #121).

### S37.2 — Daily feedback aggregation (ask #2): cadence → daily + verify + document
- **State:** `diagnostics-watch.yml` is **green**, firing twice-daily, all 6 lanes live (Sentry · PostHog · Play-vitals · Play-reviews · App-Store-reviews · TestFlight-feedback), deduped + capped → GitHub issues. Already does the ask.
- **Acceptance:** change cron from twice-daily (`13 8,20`) to **once daily** (morning, e.g. `13 8`); confirm the 6 lanes + dedup/cap/triage-state ledger still pass a dispatch run; confirm required secrets are set; update `automation-inventory.md`.

### S37.3 — Local daily issue-fix loop (ask #3): NEW build
- **State:** gap. Filing is automated; root-causing/fixing is a manual `/loop` + the `qariah-triage-remediate` skill (single-issue, draft-PR, never merges, skips PostHog `investigate`).
- **Design (per GATE 1):** a **local daily routine** (not a GitHub Action) that (a) skips when offline, (b) enumerates ALL actionable open `bug`/`sentry` issues, (c) drafts a fix per issue validated with the same two-stage-review + verification gates as `/qariah-sprint-run` (`qariah-sprint-execute` pattern), (d) opens a **DRAFT PR** per fix — never merges, never touches PostHog `investigate` issues (no stack trace), each with a device-verify checklist. Sequenced to run **after** the daily S37.2 aggregation.
- **Acceptance:** enhance `qariah-triage-remediate` (or a new `qariah-triage-loop` skill) to loop-over-all + connectivity-guard + the execute-style two-stage review; register a daily local scheduled task (via the `scheduled-tasks` runtime) timed after S37.2; document in `automation-inventory.md`. A dry/representative run drafts at least one PR end-to-end (or cleanly no-ops if the backlog is non-actionable).

### S37.4 — Private repo cleanup (ask #4): code + docs + state
- **Acceptance:** run `qariah-hygiene-sweep` (proposal-only) → execute the safe proposals; **trim MEMORY.md back under its size limit** (currently over; move detail into topic files); prune merged/stale branches (3 redmi-freeze variants, beta/*, claude/*, etc.) + stale worktrees (`qariah-v2-redmi-freeze`, `affectionate-herschel`, `busy-brown`); fix or correctly document the **failing `promote-beta-to-prod.yml`** (TECH_DEBT #122); reconcile stale TECH_DEBT/ledger rows; verify no dead refs in CLAUDE.md/skills. Branch/worktree prune is destructive → confirm each is merged/superseded before deleting.

### S37.5 — OSS reviewer mirror to `Qariah/mobile-app` (ask #5): real-catalog reviewer build
- **State:** `publish-to-public.sh` → `Qariah/mobile-app` (private, exists) works but ships a **placeholder catalog** (not usable).
- **Design (per GATE 1, option "real catalog + self-hostable"):** a reviewer build that ships the **real bundled `assets/data/catalog.json`** (usable), uses the **bundled catalog locally** (`EXPO_PUBLIC_CATALOG_URL` unset → no external catalog endpoint), keeps the public audio-CDN URLs (anonymous read; not secrets), ships **no QF secret / no creds / no ops tooling / no strategy docs**, runs anonymously against the public Quran content API out of the box. Relax ONLY the public-CDN-URL leak gate; **keep** the credential/ops-tooling/strategy-doc strip. Add a reviewer README: builds + runs with no account; sign-in needs your own QF client; how to swap the audio host for full self-hosting.
- **Acceptance:** add a `--reviewer` mode (or new script) producing that tree; `--dry-run` + a credential/secret leak-gate must pass; then push to `Qariah/mobile-app` (authorized: user asked to publish there, keep private, share with reviewers); confirm the pushed tree `tsc`/installs.
- **Owner-gated (surface):** invite the couple of reviewers; eventual public-visibility flip.

## Divergences planned
None expected in app-runtime code (cross-ref `DIVERGENCE_LEDGER.md`). S37 is infra/automation/docs/OSS-tooling. Any incidental app-code touch from S37.3 draft PRs is out-of-band (those are separate draft PRs, not this sprint's merge).

## Upstream PRs planned
None required. (S37.1 may surface upstream-sync-mechanism notes only.)

## Reserved counters
- TECH_DEBT: #160+ (highest existing is #159).
- DIVERGENCE_LEDGER: a "2026-06-27 — Sprint 37" section (likely no app-runtime divergence rows).
- DATA_VERSION: **no bump** (no catalog mutation; OSS mirror ships a copy, not a live rewrite).

## Boot-gate verification plan
S37 is predominantly infra/automation/docs (Sprint-31 precedent) → **no app-runtime binary change expected → no beta publish owed.** Gates that apply: `tsc --noEmit` · branding-conformance · URL/secret leak-gate (mandatory for S37.5) · `npx jest` if any touched path has tests. A full both-platform device boot-gate is owed only if an app-runtime file changes; if S37 stays infra-only, document that explicitly at close (like Sprint 31). Any S37.3-drafted app fix carries its own device-verify checklist in its draft PR — not gated here.

## Owner-action register (surfaced at GATE 2, not performed)
1. `UPSTREAM_SYNC_PAT` repo secret (S37.1 / TECH_DEBT #121).
2. Reviewer invites to `Qariah/mobile-app` + eventual public-visibility flip (S37.5).
3. QF OAuth client for reviewers who want to test sign-in (optional; TECH_DEBT #53).
4. Keep/disable the daily local fix-loop scheduled task (S37.3) as desired.
