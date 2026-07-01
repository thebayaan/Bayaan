---
name: qariah-contribute
description: Guided contributor development loop for Qariah v2 — for a Claude Cloud collaborator (no Mac) who has their OWN idea, feature, or bug to work on, NOT scope drawn from the maintainer's sprint plans / TECH_DEBT / issue backlog. Mirrors qariah-sprint-run's shape (understand → implement with a fresh isolated subagent + two-stage review per task → verify → open a PR to qariah-main) minus the owner-only scoping, publishing, and close-out. Reuses the qariah-sprint-execute engine + docs/operations/verification-tiers.md so it can't drift from how the maintainer works. Use when a contributor says "I want to build/fix X", "start a change", "work on this feature/bug", or runs /qariah-contribute. NOT for the maintainer running a sprint (that's qariah-sprint-run), and never for anything that publishes.
---

# Qariah v2 Contributor Dev Loop

The contributor-facing counterpart to `qariah-sprint-run`. A Claude Cloud
collaborator brings **their own** idea/feature/bug; this skill walks it from
understanding → implementation → validation → a PR to `qariah-main`, with the
project's best practices baked in. The maintainer reviews, merges, and publishes.

Read [`CONTRIBUTING-CLAUDE-CLOUD.md`](../../../CONTRIBUTING-CLAUDE-CLOUD.md)
first if you haven't — it's the environment + EAS + BetterBrowser contract this
skill assumes.

> ## ⛓ SHARED CORE — keep in sync (do not restate)
> This skill and `qariah-sprint-run` are **two thin front-ends over one engine.**
> The shared logic lives in canonical sources — **reference them, never copy their
> rules into this file:**
> - **`qariah-sprint-execute`** — the work engine: a fresh isolated subagent per
>   task + a two-stage code review. (You reuse its Steps 2–3; don't reimplement.)
> - **`docs/operations/verification-tiers.md`** — what checks run when (incl. the
>   *Contributor (cloud) profile*).
> - **CLAUDE.md hard-rules + `CONTRIBUTING-QARIAH.md`** — fork discipline.
> - **`upstream-first-refactor-check`** — the "should this be upstreamed?" gate.
>
> If a shared rule changes, change it in the canonical source. `qariah-hygiene-sweep`
> flags any skill that grows a duplicate copy or drops this header.

## What this skill owns vs inherits

Everything is inherited from the shared core **except three seams** — those are
the only things that differ from `qariah-sprint-run`, and the only things this
skill defines:

1. **Scope intake** — the contributor's own idea. This skill reads **only** the
   idea + the code area it touches. It does **NOT** read `planning/ACTIVE_SPRINTS.md`,
   sprint plans, `TECH_DEBT.md`, the triage digest, or the divergence-ledger
   backlog for scope. (That's the maintainer's surface; a contributor brings their
   own work.)
2. **Verification surface** — no Mac / no local device → the *Contributor (cloud)
   profile* in `verification-tiers.md`: cloud-run `tsc`/Jest/lint, then an EAS
   preview validated on the **BetterBrowser Android** device.
3. **Terminal action** — open a PR to `qariah-main` and **stop.** No publish, no
   post-sprint close, no merge.

---

## Step 1 — Understand + shape the change (this skill's own scope)

- Take the contributor's idea/feature/bug. If it's vague, ask 1–2 clarifying
  questions (`AskUserQuestion`) before touching code.
- **Light recon, not a sprint scoping.** Use the `Explore` agent to trace the
  code area; read the touched feature area + the CLAUDE.md hard-rules relevant to
  it. Do **not** pull in the maintainer's scope sources (see seam 1).
- **Fork-discipline pre-flight.** If the change would hardcode a Qariah value in
  upstream Bayaan source, delete an upstream feature, or otherwise diverge, run
  the **`upstream-first-refactor-check`** skill first and record the verdict.
  Default: hide via `config/featureFlags.ts`, never delete; brand strings read
  from `config/branding`, never hardcoded.
- **Decompose into a small task list** using `qariah-sprint-execute` Step 1's
  shape (one coherent, independently-verifiable change per task; name exact files
  + exact acceptance). Track it with `TodoWrite` and put it in the eventual **PR
  description** — do **NOT** create `planning/sprint-*` files (this is not a
  sprint; `planning/` is the maintainer's surface).
- Present the plan in one short summary; proceed unless the contributor objects
  in the same turn.

## Step 2 — Branch + implement via the shared engine

- Cut a branch off `qariah-main` per `CONTRIBUTING-CLAUDE-CLOUD.md` §3
  (`feat/…` / `fix/…` / `chore/…`; never work on `qariah-main`).
- Execute the task list with the **`qariah-sprint-execute` engine** — a fresh
  isolated subagent per task + the two-stage code review. **Follow that skill's
  loop; don't reinvent it here.** Inject into each subagent the worktree/branch,
  the relevant CLAUDE.md hard-rules, and the exact Tier-0 acceptance.
- Honor the hard rules throughout: no `--no-verify`, no `--force`, no `--amend`
  on a pushed commit; Conventional Commits; small, focused commits.
- **If a task needs an owner-gated change** (`config/branding.*`,
  `config/featureFlags.ts`, `package.json` deps, `ios/`/`android/`,
  `app.config.ts` plugins, `eas.json`, `.github/workflows/*`, CLAUDE.md, ledgers)
  — **stop and surface it in the PR** rather than doing it. Those need a native
  rebuild and/or maintainer curation (CONTRIBUTING-CLAUDE-CLOUD.md §6).

## Step 3 — Verify (Contributor cloud profile)

Per `docs/operations/verification-tiers.md` → **Contributor (cloud) profile:**

- **Tier 0, per task** — `tsc` over the changed scope · `eslint --fix` on changed
  files · targeted Jest. (Runs in the cloud env; no device step.)
- **Tier 1, before the PR** — full `tsc` · full Jest (`npm run test:ci`) · `npm
  run lint` · branding-conformance grep · `./scripts/check-url-leaks.sh`.
- **Device / functional** — publish an EAS preview with `scripts/eas-cloud.sh`
  (`update --platform android` for a JS change → the parked BetterBrowser dev client;
  `build --profile preview --platform android` for release-class) and **validate
  the behavior on the BetterBrowser Android device** — the Bucket-B tap-through
  for the area you touched (the equivalent of the boot-gate's reciter→surah→play).
  A debug dev-client proves *function only*; responsiveness/jank needs a release
  (`preview`) build (hard-rule #15).

**Boundary:** your BetterBrowser pass is the **functional proof for the PR**, not
the ship gate. The authoritative release both-platforms boot-gate + iOS are the
**maintainer's** at publish — you validate Android functionally, they own the
ship decision.

## Step 4 — Open the PR to `qariah-main` and STOP

- `gh pr create --base qariah-main --head "$(git branch --show-current)"`.
- Fill **Summary** (what + why) and **Test plan** (what you verified + the EAS
  branch / build URL + the BetterBrowser result). Flag any owner-gated escalation
  from Step 2.
- **Then stop.** Do not publish, do not merge, do not close a sprint. The
  maintainer reviews (CI + Claude Code Review) and merges + publishes.

---

## Never (zero tolerance — same as CONTRIBUTING-CLAUDE-CLOUD.md §5–§7)

- Never merge; never push to `qariah-main` directly.
- Never `eas submit`, `eas build --profile production`, `eas build --platform ios`,
  or publish OTA to a production channel. (`scripts/eas-cloud.sh` blocks the first
  two.)
- Never edit owner-gated files without surfacing it in the PR (branding, feature
  flags, native config, workflows, CLAUDE.md, ledgers).
- Never delete a file that exists in upstream Bayaan — hide via `featureFlags`.

## When NOT to use this skill

- The **maintainer** running a scoped sprint → `qariah-sprint-run` (this skill is
  the contributor mirror; it deliberately can't publish or close).
- A change that needs a **native rebuild** (new dep, native config) → surface to
  the maintainer; it can't ship as an OTA preview.
- Anything that **publishes** (TestFlight/Play/prod) → owner-only by design.

## Maintenance note

Keep this file thin. All real work lives in `qariah-sprint-execute` (the engine)
+ `docs/operations/verification-tiers.md` + CLAUDE.md + `CONTRIBUTING-QARIAH.md` +
`upstream-first-refactor-check`. If you find yourself adding engine logic, fork
rules, or verification detail **here**, it belongs in one of those instead — this
skill is only **intake + cloud-verify + PR** (the three seams). That is how it
stays in sync with `qariah-sprint-run`.
