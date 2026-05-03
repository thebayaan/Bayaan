# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

This file is a one-shot context dump. Read it once at session start; from then on the in-repo CLAUDE.md, planning docs, and DIVERGENCE_LEDGER.md are your operational source of truth.

---

## What just happened (the previous session)

The previous session was working from `~/claude/qariah` and produced:

1. A long planning conversation that converged on **forking `thebayaan/Bayaan` and rebranding it as Qariah** rather than rebuilding Qariah from scratch on top of `@bayaan/*` packages. Full plan at `~/.claude/plans/dapper-chasing-pinwheel.md`.
2. **A research verdict from a sub-agent** that QF's user-data API is rich enough (collections, bookmarks, reading-sessions, preferences, notes, 13 typed resource categories) to host Qariah's user state — verdict B (constrained but well-modeled). Saves us a backend.
3. **An SDLC inventory from a sub-agent** that proposed the fork-discipline tooling (weekly upstream-sync cron, branding-conformance lint, divergence ledger, upstream-first refactor check, sprint kickoff/post-sprint extensions).
4. **The repo and SDLC scaffolding for Qariah v2** — committed and pushed at `omar-zarka/qariah-v2` (private, AGPL-3.0-or-later). Initial commit: `7547dad`.
5. **Archived `omar-zarka/quran-core`** — folder renamed to `~/claude/quran-core-archived-sprint-10`; GitHub repo set to `isArchived: true`. The Sprint 0–10 RN rewrite is preserved as reference but no longer the development target.

## The locked strategy (one paragraph)

Qariah v2 is a fork-and-rebrand of Bayaan. Inherits 100% of Bayaan's UI/feature surface. Diverges only at: branding (`config/branding.ts`), feature flags (`config/featureFlags.ts`), audio catalog (Qariah's own female-reciter `catalog.json`), auth (QF OAuth, `services/auth/`), user-state sync (QF user-data API, `services/userState/`). Discipline: every divergence is multi-tenant-first when possible (refactor in Bayaan, PR upstream, Qariah just sets a different config); feature flags rather than deletions; weekly upstream sync; branding-conformance CI gate; DIVERGENCE_LEDGER.md is single source of truth.

## What's where

### Qariah v2 (active development)
- **Path:** `~/claude/qariah-v2`
- **GitHub:** `omar-zarka/qariah-v2` (private, AGPL-3.0-or-later)
- **Upstream:** `thebayaan/Bayaan` (configured as `upstream` remote)
- **Branch:** `qariah-main` (tracks `origin/qariah-main`)
- **Status:** Sprint 0 SDLC scaffolding committed + pushed; ready for Sprint 0 finish (initial branding pass + boot-gate verification) or Sprint 1 (catalog swap) work

### Bayaan platform extraction (parallel workstream, untouched by this work)
- **Path:** `~/claude/Bayaan` — fork of `thebayaan/Bayaan`, used to ship the `@bayaan/*` extraction RFCs
- **Path:** `~/claude/bayaan-platform` — planning + ADR repo for the extraction
- **Status:** RFC-003 (`@bayaan/test-utils` + CI gate) PR #234 open and CI-green; awaiting OKKHALIL3 review. Cron `bayaan-extraction-poll` (in `~/.claude/scheduled-tasks/`) drives this independently.

### Archived
- **`~/claude/quran-core-archived-sprint-10`** — RN Qariah rewrite, Sprints 0–10. GitHub repo also archived. Reference only.

### Other
- **`~/claude/qariah`** — was the previous session's working dir. Mostly empty (just a `.claude/` housekeeping dir). Can be cleaned up later; don't touch from this new session unless the user asks.

## Critical files in `~/claude/qariah-v2`

| File | Purpose |
|---|---|
| `CLAUDE.md` | **Read first every cold start.** Operational doc for this repo. |
| `planning/qariah-v2-rebuild-plan.md` | Sprint plan (Sprint 0–5), feature surface decisions |
| `planning/qariah-v2-backend-plan.md` | Static catalog + QF Content + QF OAuth + QF user-data |
| `planning/adr-qariah-0001-fork-and-rebrand.md` | Strategy ADR |
| `planning/adr-qariah-0002-auth-and-user-state.md` | QF OAuth + user-store ADR |
| `DIVERGENCE_LEDGER.md` | Every divergence from upstream, with upstream-able status |
| `CONTRIBUTING-QARIAH.md` | Fork-specific contribution rules layered on Bayaan's CONTRIBUTING |
| `config/branding.ts` | All brand strings, URLs, OAuth scopes |
| `config/featureFlags.ts` | Feature gates (adhkar off, ambient off, push off, etc.) |
| `.github/workflows/branding-conformance.yml` | CI lint against hardcoded "Bayaan" / "thebayaan.com" |
| `.claude/skills/qariah-sprint-kickoff/SKILL.md` | Sprint kickoff with fork-discipline pre-checks |
| `.claude/skills/qariah-post-sprint/SKILL.md` | Post-sprint with divergence-ledger + branding-conformance steps |
| `.claude/skills/upstream-first-refactor-check/SKILL.md` | Pre-flight before any divergent change |
| `.claude/skills/divergence-audit/SKILL.md` | Quarterly audit |
| `.claude/scheduled-tasks/qariah-upstream-sync/SKILL.md` | Weekly upstream-sync cron |

External:
- **Plan / strategy:** `~/.claude/plans/dapper-chasing-pinwheel.md`
- **Project memory:** `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/`

## Next concrete actions (Sprint 0 finish)

The SDLC scaffolding is in place but Sprint 0's user-facing acceptance criteria aren't done yet:

1. **Initial branding pass.** Update `app.config.js`, iOS bundle ID, Android applicationId, app name, placeholder app icon, placeholder splash screen — all to read from `config/branding.ts`. Refactor anywhere in Bayaan's source that hardcodes "Bayaan" or `thebayaan.com` to read from this config (PR upstream as multi-tenant per the discipline).
2. **Boot-gate verification.** `npm install`, then `npm run ios` and `npm run android`. Both must build and launch past splash with the renamed app showing "Qariah" branding. Do NOT mark Sprint 0 done until this passes on both platforms.
3. **Schedule the qariah-upstream-sync cron** if it isn't already running (it's a SKILL.md only at this point — needs the corresponding scheduled-task harness registration; check `mcp__scheduled-tasks__list_scheduled_tasks` to see if it's registered, register it via `mcp__scheduled-tasks__create_scheduled_task` if not).

After Sprint 0 closes (post-sprint skill: boot-gate, retro, divergence-ledger update, branding-conformance lint), kickoff Sprint 1 (catalog swap + multi-tenant feature gates).

## Standing rules (don't break)

1. **Multi-tenant first.** Run `upstream-first-refactor-check` skill before any divergent change.
2. **Feature flags, not deletions.** Hide via `config/featureFlags.ts`; never delete code that exists in Bayaan.
3. **DIVERGENCE_LEDGER.md** is the single source of truth. Update on every divergence in the same PR.
4. **Branding-conformance CI** is a hard gate. No hardcoded brand strings outside `config/branding.ts` (allowlist exists for docs, package metadata, etc.).
5. **Boot-gate** verification on iOS + Android is non-negotiable for closing a sprint or shipping a PR.
6. **No force-push, no `--no-verify`, no commit amends.** All inherited from Bayaan + Qariah's hard-rules.
7. **AGPL-3.0-or-later.** Qariah's source must remain open.

## Open follow-ups (not blocking)

- **Email `developers@quran.com`** to start the production QF `client_id`/`client_secret` request before Sprint 5. For development, reuse the existing dev creds from the archived `quran-core/api-v2/apps/app/src/config/qf.config.ts`.
- **Catalog authoring CMS** — fast-follow post-launch. Until then, hand-edit `catalog.json` and `aws s3 cp` to publish.
- **Ayah-timing backfill pipeline (aeneas + manual review)** — v2.x project; ship v2 with the one reciter who already has timing.
- **Bayaan upstream PR for multi-tenant `.gitignore` template** — captured in DIVERGENCE_LEDGER.md as upstream-able.
- **Bayaan upstream PR for branding multi-tenancy** — refactor hardcoded "Bayaan" / `thebayaan.com` into a `config/branding.ts` Bayaan reads from. Captured in ledger.

## How to start the next session

```bash
cd ~/claude/qariah-v2
# Then prompt:
# "Read CLAUDE.md, then HANDOFF.md, then planning/qariah-v2-rebuild-plan.md.
#  We left off at the end of Sprint 0 SDLC scaffolding (commit 7547dad on qariah-main).
#  Next: finish Sprint 0 — initial branding pass + boot-gate verification on iOS + Android.
#  After Sprint 0 closes, run qariah-sprint-kickoff for Sprint 1 (catalog swap)."
```

Or, if jumping straight into Sprint 1 work, replace the second sentence with: "Skip ahead to Sprint 1 — catalog swap + multi-tenant feature gates per planning/qariah-v2-rebuild-plan.md."

---

**Last updated:** 2026-05-03, end of the planning + SDLC bootstrap session.
**Next session starting point:** `~/claude/qariah-v2` (cold start).
