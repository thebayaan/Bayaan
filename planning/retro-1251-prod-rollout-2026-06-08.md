# Blameless Retro — Android build `1251` (3.1.8) reached the Google Play PRODUCTION track

**Date:** 2026-06-08
**Author:** release-incident investigation (read-only forensics)
**Severity:** Medium — a stale build was live (halted before harm) on the prod track; owner caught + halted it.
**Status:** Contained. `1251` is currently `halted` on production (confirmed live, see Evidence E1).

---

## TL;DR — no urgent auto-fire to fear, but a sharp manual edge to dull

- **The auto-promote cron did NOT cause this** and **cannot currently cause it.** It was YAML-invalid (never ran a single step) from Sprint 26 until 2026-06-05, and even now-fixed it is **a structural no-op**: the soak-state file it depends on (`build/release-soak.json`) is **gitignored**, so the cron checks out `qariah-main`, never finds the file, and exits `promote=false` every fire. (Evidence E2, E5.)
- **Root cause (high confidence):** `1251` was **manually pushed to the `production` track by design** at the Sprint 27 close on **2026-05-29** (documented in CLAUDE.md + ACTIVE_SPRINTS.md), via `android-upload-play.sh --track=production` (or the `release-cadence.sh` STEP 5 that hardcodes that flag). It then **sat on production, never superseded** — every later beta went to the `beta` track — until the owner noticed a stale build serving prod and **halted** it. (Evidence E1, E3, E4.)
- **The systemic hazard is script ergonomics, not a runaway robot:** `--track=production` is a frictionless, unguarded flag, accepted exactly like `--track=internal`. That is the thing to fix.

---

## What happened (timeline with evidence)

| When (UTC) | Event | Evidence |
|---|---|---|
| 2026-05-25 (`cf958b1`) | Sprint 26 adds `promote-beta-to-prod.yml` (cron `0 12 */2 * *`) **and** `scripts/release-cadence.sh` (STEP 5 hardcodes `android-upload-play.sh --track=production`). The workflow ships **YAML-invalid** — a `Co-Authored-By:` trailer at column 0 inside a `run: \|` block ends the block scalar early → GitHub rejects the file. | E2; commit `cf958b1` |
| 2026-05-25 → 2026-06-05 | **Every** `promote-beta-to-prod` invocation = a `push`-triggered run that **fails at 0s** (the parse error). **77/77 recorded runs are `event: push`, all `failure`. Zero `schedule` runs. Zero `workflow_dispatch` runs.** A cron can't fire from an unparseable workflow file. | E2 |
| **2026-05-29** | **Sprint 27 close — deliberate prod cut.** CLAUDE.md (line 240/271) + ACTIVE_SPRINTS.md (line 148): "**Android Play prod `3.1.8 (1251)`** … Play **production** track, Edit `01348203433576419432`, release live." `BUILD_NUMBER=1251` override (TECH_DEBT #96). This is the moment `1251` landed on production — **a manual, intended action at the time.** | E3 |
| 2026-06-01 → 2026-06-06 | Sprint 28/29/30 + hotfixes ship **public betas to the `beta` track** (1135/1252/1257/1259/1261 … latest 1282/1292). **Production is never re-cut** — `1251` is left in place on prod, growing stale. | E4 |
| **2026-06-05 18:01 PDT** (`5f999f7`, PR #50) | The workflow YAML is fixed (trailer moved to a second `-m`). The cron is now **parseable and live on `qariah-main`** — but see E5: it is a no-op for a different reason. | E2 |
| **2026-06-08 (today)** | **Live Play read** (read-only `edits.tracks.get`, ephemeral edit `06400862925858877546`, **not committed**): production track shows **`1251` → status `halted`** (+ legacy `3.0.1 (35)` completed). Beta track is on `1292` completed. → The owner halted `1251` on production; the beta line is far ahead. | E1 |

---

## Evidence

**E1 — Live Play track state (ground truth, today, read-only):**
```
production:  {name:"1251", status:"halted",    versionCodes:["1251"]}   ← THE INCIDENT
             {name:"3.0.1", status:"completed", versionCodes:["35"]}
beta:        {name:"1292", status:"completed",  versionCodes:["1292"]}  ← intended current line
alpha:       {versionCodes:["983"]}   internal: {versionCodes:["1065"]}
```
`1251` is the stale Sprint-27 build; `beta` is 41 builds ahead. Matches the owner's report exactly ("rolled out to prod when it should've been beta; halted it").

**E2 — The cron never ran, then became a structural no-op:**
- `gh run list --workflow=promote-beta-to-prod.yml --limit 100`: **77 runs, all `event:push`, all `failure`, all 0s.** No `schedule`/`workflow_dispatch` run has ever occurred.
- Cause: invalid YAML (PR #50 description + the `5f999f7` diff confirm the column-0 `Co-Authored-By` trailer broke the block scalar; "0s failed run on EVERY push since cf958b1").

**E3 — `1251` reached prod by documented manual design (2026-05-29):**
- CLAUDE.md L240/L271 + `planning/ACTIVE_SPRINTS.md` L148: Sprint 27 prod cut to **Play `production` track**, Edit `01348203433576419432`, `BUILD_NUMBER=1251`, "release live."
- The mechanism is `scripts/android-upload-play.sh --track=production` (PUT `tracks/production`, `status:"completed"`), the same call `release-cadence.sh` STEP 5 hardcodes (line 236).

**E4 — Production was never re-cut after Sprint 27:** all subsequent publishes (Sprint 28–31 + hotfixes) went to the **`beta`** track (CLAUDE.md + ACTIVE_SPRINTS.md). So `1251` simply persisted on production by omission, not by re-promotion.

**E5 — Even the now-valid cron cannot promote (two independent stoppers):**
1. `build/release-soak.json` is **gitignored** (`.gitignore` L73, L92). `release-cadence.sh` writes it locally but it can never be committed to `qariah-main`. The cron does `actions/checkout ref: qariah-main` then `if [ ! -f build/release-soak.json ]` → "nothing to promote" → `promote=false`. Confirmed: **no `release-soak.json`/`release-history` is tracked on `qariah-main`.**
2. Even if a state file appeared, the cron only acts when `phase == "promoted"` AND 7 days have elapsed since `promotedAt`.
   - Note the workflow's own "commit cleared state" step does `git add build/release-soak.json` (no `-f`) → also a silent no-op against the gitignore. The whole soak-state loop is wired through a path git refuses to track.

**E6 — No guard on the dangerous flag:** `scripts/android-upload-play.sh` accepts `production` in the same `case` arm as `internal|alpha|beta` (line 77) with **no confirmation, no `--i-am-sure`, no branch check.** `release-cadence.sh:236` calls it as `--track=production` unconditionally inside STEP 5.

---

## Root cause

**Primary (confidence: HIGH).** Build `1251` was placed on the **production** track by an **intended manual prod cut at Sprint 27 close (2026-05-29)** — `android-upload-play.sh --track=production` with `BUILD_NUMBER=1251`, documented in CLAUDE.md/ACTIVE_SPRINTS.md. The *defect* is not that the 2026-05-29 action happened (it was deliberate then) but that **production was never managed afterward**: later releases all went to `beta`, so the stale `1251` lingered live on prod for ~10 days until the owner caught and halted it. The contributing systemic cause is **frictionless, unguarded `--track=production`** in both the script and the release-cadence state machine — production is one CLI flag away with zero confirmation.

**Refuted (confidence: HIGH).** The `promote-beta-to-prod.yml` cron did **not** cause it and **could not** have: it was YAML-invalid (never executed a step; 0 schedule runs ever), and post-fix it is a structural no-op because its soak-state file is gitignored and absent on `qariah-main`.

**What would change the conclusion:** the `build/last-play-upload.ndjson` audit trail from the worktree used for the Sprint 27 cut (not present in this worktree) would pin the exact timestamp/SHA/operator of the `--track=production` call. The live `edits.tracks.get` + the Sprint 27 docs are already consistent and sufficient; the ndjson would just be the receipt.

---

## Recurrence risk

- **From the cron: effectively NIL right now, no 2-day clock to fear.** Two independent stoppers (gitignored + absent soak file; `phase`/7-day gate). It will keep firing every 2 days and keep deciding `promote=false`. **No urgent disable is required to prevent an imminent auto-promote.** (It *should* still be hardened — see guardrail — because it's a loaded gun pointed at prod that only misses due to a gitignore accident.)
- **From humans/scripts: MODERATE and ongoing.** Any operator (or agent) running `release-cadence.sh` to completion, or typing `android-upload-play.sh --track=production`, hits production with no friction. This is exactly how `1251` got there. This is the live risk.
- **Latent footgun:** if someone ever `git add -f build/release-soak.json` (or the gitignore is relaxed) AND a `phase:"promoted"` state lands on `qariah-main`, the now-valid cron would PUT the **current production release to `status:completed` (full rollout)** unattended. Today that release is the halted `1251`; promoting a halted release is a no-op-ish edge, but the general pattern — cron rewriting the prod track with no human in the loop — is the real hazard.

---

## Recommended guardrail (safest minimal change)

**Primary (one-line-ish, highest value): make `production` refuse to fire without an explicit human assertion.** In `scripts/android-upload-play.sh`, after track validation, require an extra opt-in for the prod track only:
```sh
if [ "$TRACK" = "production" ] && [ "${I_AM_SURE:-}" != "1" ] && [[ " $* " != *" --i-am-sure "* ]]; then
    echo "Refusing to publish to PRODUCTION without explicit opt-in."
    echo "Re-run with  --i-am-sure  (or I_AM_SURE=1) once a human has approved the prod cut."
    exit 1
fi
```
This kills the exact path that produced `1251` (and the `release-cadence.sh:236` call, which would then have to pass `--i-am-sure` explicitly — forcing the state machine to stop and get a human at the prod step). Cheap, local, no infra.

**Secondary (close the cron path for good):** put the cron's prod-promote job behind a **GitHub Environment protection rule** (e.g. an `production-release` Environment with a required reviewer), so the `Promote Android` step can never run unattended even if the soak-state plumbing is ever "fixed." Adding `environment: production-release` to the `promote` job is the minimal change; the human-approval gate is then enforced by GitHub, not by an accidental gitignore.

**Tertiary (hygiene, do alongside):** the cron's soak-state mechanism is silently broken (gitignored state it can never read/commit). Either (a) **remove the `schedule:` trigger** and leave it `workflow_dispatch`-only behind the Environment gate, or (b) fix the state path AND gate it. Do **not** "fix" the gitignore to make the cron work without first adding the Environment approval — that would *create* the auto-promote risk this incident was feared to be.

---

## CLAUDE.md hard-rule to add

> **Production Play/App Store promotion requires explicit, per-release human approval — never automated, never a bare flag.** `android-upload-play.sh --track=production` must refuse without `--i-am-sure`; the prod-promote CI job must sit behind a GitHub Environment protection rule with a required reviewer. A build on the `production` track that is no longer the intended line is a release-state bug: when the public line moves to `beta`, the prior prod release must be explicitly superseded or halted in the same session — production is not "set and forget." (Codified after the `1251` stale-prod incident, 2026-06-08.)

This complements existing hard-rule #14 (external-state writes from parallel work aren't git-mergeable — verify track state before writing) by adding the human-gate requirement specifically for the prod track.

---

## Notes / loose ends for the owner

- `1251` is `halted` on prod now (good). Decide whether to **leave it halted**, **fully remove** it from the prod track, or **cut a current prod release** (the beta line at `1292`) to supersede it — production currently has only the halted `1251` + the ancient `3.0.1 (35)` as completed.
- The read I did was strictly read-only: I opened an ephemeral Play edit (`06400862925858877546`) to GET track state and **did not commit it**; it auto-expires. Nothing on Play was mutated.
- No workflows, scripts, or gitignore were modified by this investigation. All guardrail snippets above are proposals for the owner to apply.
