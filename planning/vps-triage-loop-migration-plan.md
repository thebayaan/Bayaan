# VPS Migration Plan — Daily Triage Fix-Loop

**Date:** 2026-06-29
**Status:** PLAN (spike not yet executed) — Phase 2 of the triage-loop work. Phase 1
(skill cleanup + canonical taxonomy + digest) is **done** on this branch.
**Owner decision needed before execution:** §2 (device-smoke posture) + provision a VPS.
**Prereqs landed:** `scripts/lib/triage-taxonomy.mjs`, `scripts/triage-digest.mjs`
(delivery-agnostic via `DIGEST_WEBHOOK_URL`), the rewritten `qariah-triage-loop` skill.
Background + investigation: `planning/triage-loop-findings-and-vps-spike.md`.

---

## 1. Why move, and what actually moves

The triage pipeline has two halves:

```
  HALF A — COLLECTION + SUMMARY  (already serverless on GitHub Actions; DO NOT MOVE)
    diagnostics-watch.yml, once daily:
      6 collectors → issues · 3 cross-source passes · digest job → pinned summary (+ webhook)
    Reliable, server-side, laptop-independent. The pinned "📊 Daily Triage Digest" and
    its optional webhook already deliver the summary every day regardless of the laptop.

  HALF B — REMEDIATION  (the fragile part — THIS is what the VPS spike is about)
    qariah-triage-loop skill, run by a local Claude scheduled task.
    Fires ONLY while the desktop app is open + online → drafts get produced erratically.
```

**Only Half B moves.** The one structural weakness is that drafting fixes depends on the
laptop being open. A VPS runs the loop **deterministically daily**. Half A stays on GitHub
Actions — there is no reason to move a working serverless job, and the digest already solved
the "summary delivery without a desktop" problem (the §4 finding) ahead of this migration.

**Good news the spike inherits:** the loop's Step 2 already enumerates via
`node scripts/triage-digest.mjs --json` — pure `gh` + `node`, no laptop-specific anything.
It ports to a VPS unchanged.

---

## 2. The one hard decision — the Pixel-3 release device-smoke

Today the loop's per-issue implementer builds a **release APK** and smokes it on a physical
Pixel 3 (`android-device-smoke.sh`). A VPS has no device, and a release build needs the
Android SDK/NDK + the signing keystore + lots of RAM/disk. Three postures, ranked:

### ✅ Option 1 — Drop the device-smoke on the VPS variant (RECOMMENDED)

The loop's PRs are **already DRAFT** + carry a "⚠️ Device verification still needed"
checklist, and a **human device-checks before merge** (hard-rule #5/#15 — one-device smoke is
necessary, not sufficient). So the smoke is belt-and-suspenders, not load-bearing — the human
gate is unchanged whether or not the VPS ran it.

To keep a *build-level* signal without a device or keystore, replace the release smoke with a
**JS-bundle export** (`expo export --platform android`) — the Sprint 17 autonomous-loop
boot-gate proxy. It catches the JS/Metro/TS regression class (the thing that actually breaks
between draft and merge) with **no device, no signing keystore, no SDK/NDK** — just `node`.
The draft PR body states plainly: "static gates + JS-bundle export green; **no on-device run**
— device verification owed before merge."

- **Pro:** smallest machine, smallest secret surface (no keystore, no `.env.local` build vars),
  cleanest. The human gate that already exists absorbs the lost coverage.
- **Con:** drafts are one notch less pre-verified than the laptop variant. Acceptable because
  the loop never merges.

### Option 2 — VPS with KVM + Android emulator (functional launch smoke only)

A nested-virt VPS can boot an emulator for a *functional* launch check (does it boot / does
the catalog load — a valid hard-rule-#5 functional signal, NOT a responsiveness/OEM signal).
Needs KVM (many cheap VPS lack it — **verify before buying**), 8 GB+, the SDK. Adds a launch
check, not a real-device check.

### Option 3 — Hybrid (most faithful, most moving parts)

VPS builds + drafts; an always-on home mini-PC with the Pixel 3 runs a nightly smoke that
**comments on the open draft PRs**. Keeps the real-device signal but doubles the infra.

**Recommendation: Option 1 for the spike.** Revisit Option 3 only if drafts start regressing
in a way the static gates + `expo export` + the two-stage review miss in practice.

---

## 3. Target architecture (VPS variant, Option 1)

```
  GitHub Actions (unchanged)                         VPS (new — Half B only)
  ─────────────────────────                          ────────────────────────
  diagnostics-watch.yml  08:13 UTC                   systemd timer  ~20:00 UTC (after Half A)
    6 collectors → issues                              └─ container: claude --headless invokes
    3 cross-source passes                                 the qariah-triage-loop skill
    digest job → pinned issue (+ webhook)                   Step 0 connectivity guard
                    │                                       Step 1 cold-start context
                    ▼ (issues live in GitHub)               Step 2 triage-digest.mjs --json → loopQueue
       ┌─────────────────────────────┐                     Step 3 per issue: branch + minimal fix
       │ GitHub issue tracker (truth) │◀────────────────       + static gates + `expo export` proxy
       └─────────────────────────────┘   gh (PAT)             + two-stage review → DRAFT PR
                    ▲                                          Step 4 refresh digest + webhook push
                    └──────────────────────────────────────────────────┘
```

Everything the loop touches is GitHub-side (issues, draft PRs) reachable with a `gh` PAT. No
R2/TestFlight/Play credentials are needed — the loop reads already-filed issues and writes
source-only draft PRs.

---

## 4. Containerization answers "don't make the permissions so broad"

The §2 permission finding (the loop runs non-interactively → everything not pre-allowlisted is
denied → it was a no-op until a `permissions` block was added) has a **strictly better answer
on a VPS than permission path-tuning**: run the loop in a **dedicated container/user** whose
filesystem holds only the repo + toolchain. Then a broad `Bash` allow is fine **because the
blast radius IS the container** — simpler and stronger than gitignore-style path rules.

- Snapshot/destroy the container per run for hermetic builds.
- The `qariah-publish-guard.sh` PreToolUse hook ships in-repo, so it still applies (it blocks
  force-push / `--no-verify` / `--amend` / prod-promote regardless of the allow rule).
- Wire the same `.claude/settings.json` (the §2 `permissions` block + the hook) into the
  container image. `Bash` broad, writes scoped to the repo, secret-dir reads denied.

---

## 5. Secrets surface (Option 1 — minimal)

| Secret | Why | Notes |
|---|---|---|
| **GitHub PAT** (fine-grained: Contents RW + Pull requests RW + Issues RW) | `gh` reads issues, opens draft PRs, labels/closes | Overlaps the still-owed `UPSTREAM_SYNC_PAT` (TECH_DEBT #121) — could be one PAT |
| **Claude headless auth** | drives the loop unattended | `ANTHROPIC_API_KEY`, or Claude Code subscription auth that works headless — **verify longevity** (§7) |
| `DIGEST_WEBHOOK_URL` (optional) | digest push without a desktop | already supported by `triage-digest.mjs` |
| ~~Android signing keystore + `.env.local`~~ | **NOT needed under Option 1** | only Option 2/3 (release/emulator builds) need these |
| ~~Sentry / PostHog / Play SA / ASC~~ | **NOT needed** | those stay in GitHub Actions (Half A); the VPS loop reads filed issues, not raw telemetry |

Store in the VPS secrets manager or a `systemd` `EnvironmentFile` with `600` perms; never in
the repo.

---

## 6. The spike — phased steps

**Phase 0 — provision + verify (½ day)**
- [ ] Small VPS (Option 1 sizing: **2 vCPU / 4 GB / 20 GB** is enough for `node` + `gh` +
      Claude headless + git worktrees). No KVM needed under Option 1.
- [ ] Install: `node` (match the repo's `.nvmrc`/CI Node 24), `git`, `gh`, the Claude Code CLI.
- [ ] Clone `qariah-v2`; `gh auth login` with the PAT; `gh api user` green.

**Phase 1 — container + permissions (½ day)**
- [ ] Containerize (a dedicated user is fine if a full container is overkill for the spike).
- [ ] Drop in `.claude/settings.json` (the §2 `permissions` block + the publish-guard hook).
- [ ] Smoke `node scripts/triage-digest.mjs --json --dry-run` inside the container → confirms
      `gh` + `node` + the taxonomy all work headless.

**Phase 2 — adapt the loop for the no-device variant (½ day)**
- [ ] Add a VPS posture to `qariah-triage-remediate` Step 5: when `QARIAH_LOOP_NO_DEVICE=1`
      (or device absent), substitute `expo export --platform android` for the Pixel-3 release
      smoke, and have the draft-PR body say "no on-device run — device verification owed."
      (Keep the laptop path's real smoke as the default.)
- [ ] Confirm the loop's worktree isolation behaves headless (`git worktree list` lands under
      a path the `Edit/Write` scope covers — moot inside a container with broad perms).

**Phase 3 — schedule + observability (½ day)**
- [ ] `systemd` timer firing the headless Claude run daily **after** Half A (e.g. ~20:00 UTC).
- [ ] Run logging to a file + journald.
- [ ] **Dead-man's-switch:** if no digest/PR activity in N days, POST an alert to
      `DIGEST_WEBHOOK_URL`. (The laptop silently skipped offline days; a VPS should *notice*
      when it stops — this is the whole point of moving.)

**Phase 4 — prove + cut over**
- [ ] One attended live run on the VPS: confirm a real DRAFT PR opens with the right body +
      the `expo export` gate + the two-stage review, and the digest refreshes.
- [ ] Let it run a few days alongside the laptop task **observing only** (or with the laptop
      task disabled) — **never both drafting**, they would double-draft the same queue.
- [ ] **Disable the local `qariah-daily-triage-fix-loop` scheduled task** once the VPS variant
      is proven (`list_scheduled_tasks` → disable). Note it in `automation-inventory.md`.

---

## 7. Risks / open questions for the spike

- **Claude headless auth longevity** — API key vs subscription-token refresh on a server over
  weeks. The biggest unknown; validate it survives unattended for ≥2 weeks before cutting the
  laptop task.
- **`expo export` as the build gate** — confirm it actually trips on the JS/TS regression class
  the device smoke would have caught (it did in Sprint 17; re-confirm on a known-bad diff).
- **Two-stage review cost/latency unattended** — implementer + reviewer subagents per issue ×
  up to 8 issues/day. Watch API spend vs the value (draft PRs a human still merges). The
  per-run cap (8) bounds it.
- **Toolchain drift** — keep the VPS Node/`gh`/Expo in sync with the repo's expectations (pin
  to CI's Node 24; `npm ci` per run inside the container for a clean module tree).
- **Worktree isolation headless** — verify once; container-with-broad-perms makes it moot.

---

## 8. What this buys (and what it deliberately doesn't)

**Buys:** the fix-drafting half runs deterministically daily regardless of the laptop; a
dead-man's-switch that *notices* when it stops; a container blast-radius that is a cleaner
permission story than path rules.

**Deliberately doesn't change:** the autonomy boundary. The VPS still **only drafts** — it
never merges, never writes external state (R2/TestFlight/Play), never auto-fixes
reviews/native-OOM/release-health/investigations (the taxonomy excludes them), and a human
still device-checks + merges. Moving the loop to a server changes *when it runs*, not *what it
is allowed to do*.
