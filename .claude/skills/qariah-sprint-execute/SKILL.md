---
name: qariah-sprint-execute
description: The managed work-phase loop for a Qariah v2 sprint — runs BETWEEN qariah-sprint-kickoff and qariah-post-sprint. Turns the sprint plan into a task-by-task checkbox plan, then executes each task with a fresh isolated subagent, a two-stage code review, and per-task (Tier-0) verification — so a sprint runs autonomously without end-loading quality to close-out. Adapted from the superpowers writing-plans + subagent-driven-development + verification-before-completion patterns, with TDD-first dogma replaced by Qariah's tsc / Jest / boot-gate gates. Use after kickoff completes, when the user says "work the sprint", "execute the plan", "build the sprint", "run the sprint tasks", or "/qariah-sprint-execute".
---

# Qariah v2 Sprint Execution Loop

> **Standing rules to load first:** read `docs/operations/standing-rules/verification-testing.md`, `docs/operations/standing-rules/rn-ui.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).
>
> **Agent model:** Dispatch a build, archive, upload, device-run, CI-watch or read-back agent with the `qariah-runner` agent type (Sonnet). Use the default model for root-cause work, code review, design and new code (CLAUDE.md, "Always-on rules").

The managed middle of a sprint. `qariah-sprint-kickoff` sets up context + worktree + scope; `qariah-post-sprint` closes + publishes. **This skill owns everything in between** — the part that was previously unmanaged main-agent improvisation, where autonomy and quality leaked (verification got deferred to close-out instead of running per task).

> **Dual-use engine.** Steps 2–3 (a fresh isolated subagent per task + the two-stage review) are the shared work engine **also** reused by `qariah-contribute` (the contributor-facing skill). Keep them generic — the scope-intake (Step 1, reads the sprint plan) and the verification surface (Step 4, local device) are the parts that legitimately differ per caller; don't bake sprint-only assumptions into the middle.

It adapts three superpowers skills to Qariah's reality:
- **writing-plans** → Step 1 (decompose the sprint plan into a checkbox task plan).
- **subagent-driven-development** → Step 3 (a fresh isolated subagent per task + two-stage review).
- **verification-before-completion** → Step 4, but mapped to Qariah's real gates (`tsc` / Jest / boot-gate-lite, per `docs/operations/verification-tiers.md`), **NOT** TDD-first RED-GREEN — the load-bearing gate here is the device boot-gate, not unit tests.

It is **cold-start safe only as a continuation**: it assumes `qariah-sprint-kickoff` already ran (worktree exists, `planning/sprint-{N}-plan.md` is written, baseline boot-gate is green, the sprint row is `Active` in `ACTIVE_SPRINTS.md`). If those aren't true, run kickoff first.

---

## Step 1 — Decompose the sprint plan into a task plan (writing-plans, adapted)

Read `planning/sprint-{N}-plan.md` (the scoped stories + acceptance criteria from kickoff). Decompose each story into **bite-size tasks**, and write them to **`planning/sprint-{N}-tasks.md`** (co-located with the plan/retro/handoff; format derives from superpowers `writing-plans`, so it stays legible to upstream Bayaan, who author plans the same way).

Task sizing for this codebase: a task is **one coherent change that is verifiable on its own** — typically 1–3 files. RN/Expo tasks run larger than superpowers' "2–5 minute" web-task default; don't shard a single component edit into artificial micro-steps, but do split a story that spans unrelated subsystems (e.g. a `services/` change + a `components/` change + a catalog rewrite) into separate tasks.

Each task gets a checkbox and this shape — **no placeholders, no "TBD", no "add validation"; name the exact files and the exact acceptance**:

```markdown
### Task N: <imperative title>

**Story:** S{N}.{x}  ·  **Files:** create/modify `path/...`
**Change:** <what to do, concretely — enough that a fresh subagent with no session history can execute it>
**Acceptance (Tier 0):** <the per-task check — e.g. `tsc` clean + `npx jest components/__tests__/Foo.test.tsx` green + (if it touches render) debug launch still reaches Listen>
**Functional acceptance:** <HOW the behavior is proven — name the method, never assume it from a green boot-gate. `jest` / data-contract (Bucket A: logic, data, config) · `RNTL` component test · `adb-device-step` (Bucket B: render, native, device behavior — the boot-gate's tap/screencap/logcat mechanism) · `boot-gate`. See Step 4.>
**Test cases:** <the catalog case ids this task touches, each marked `agent`, `owner` or `both` — copy them from the story's Test cases section in `sprint-{N}-plan.md`. Keep every case of each area that the files of this task map to, plus the row's extra cases (`docs/operations/regression-test-plan.md` → "Choose the cases for a change"). `none` for a task with no user-facing effect.>
**Test plan:** <`fix` — the task carries a test (a Jest suite, a script test, a Maestro flow, or a catalog case), or one sentence `No test: <why none is possible>` · `feature` — a fresh subagent writes `planning/test-plans/<task-slug>.md` from this task text and the design BEFORE it reads the code, and runs it after the implementation (Step 3, item 0) · `none` for a doc-only task>
**Mock:** <`planning/ux/<brief>/decision.md (option <letter>)` for a task that changes a screen (Step 2.5); `none` for a task with no visible change>
**Fork-discipline flags:** <none | divergence → run upstream-first-refactor-check first | new file under services|config|assets → owes a DIVERGENCE_LEDGER row at close | branding string → must read from config/branding | external-state write → check ACTIVE_SPRINTS HEAD per hard-rule #14>

- [ ] Task N
```

**Before writing a task that requires diverging from upstream Bayaan, run the `upstream-first-refactor-check` skill** and record the verdict in the task's fork-discipline flags. Default to upstreaming (operating principle #1). If that check calls for an upstream RFC PR, use the `qariah-rfc-author` skill to write it.

Create a TodoWrite tracker mirroring the task list so progress is visible in-session. Then **present the task plan to the user in one short summary and proceed unless they object in the same turn** (soft gate — same posture as kickoff Step 4).

## Step 2 — Pick the right tool per task

Before dispatching each task, choose the executor deliberately. This is where autonomy and token efficiency are won.

**Implementation agent** (`Agent` tool, fresh per task — see Step 3):
- `subagent_type: general-purpose` (or `claude`) for normal implementation.
- `subagent_type: qariah-runner` (Sonnet) for a task that only runs a written procedure: a build, an archive, an upload, a device run, a CI watch, a read-back. Not for root-cause work, review, design or new code.
- `subagent_type: Explore` when the task is read-only recon (trace a call path before changing it) — returns the conclusion, not file dumps.
- `subagent_type: feature-dev:code-architect` when a task needs a design blueprint before code (rare inside a scoped sprint; usually kickoff already did this).

**Model override** (`model:` on the Agent call) — pick the least powerful model that fits, to save tokens:
- Mechanical (1–2 files, clear spec, mirror an existing pattern): `sonnet` or `haiku`.
- Integration (multi-file, pattern-matching, touches a hot file): `sonnet` (default — omit to inherit).
- Architecture / tricky concurrency / the two-stage review: `opus`.

### When to reach for `frontend-design` (the Anthropic frontend skill)

`frontend-design` produces distinctive, production-grade **web** frontend code. Qariah's app is React Native. So scope it tightly:

- ✅ **Use it for WEB surfaces and design mocks:**
  - **HTML/CSS design mocks** for the mock-first visual-feature approval gate (Sprint 19 standing rule #1 — build an HTML mock matching the brand tokens and lock V1/V2/V3 with the user *before* writing any RN code). This is its strongest fit.
  - **`qariah-ops-console`** — the real web app (Vite + React) in the sibling repo.
  - Any **marketing / landing / legal page** (qariah.org-adjacent).
- ❌ **Do NOT use it for the React Native app surface** (`app/`, `components/`, `hooks/`, `store/`, RN screens). Those follow Bayaan's inherited idioms + branding-conformance + `upstream-first-refactor-check`. A web-design skill emits non-idiomatic RN (web CSS, wrong primitives) and fights branding/divergence discipline. Build RN screens from the existing `components/` patterns instead.
- For a *quick* throwaway inline mockup (not production code), the `visualize` `show_widget` tool is lighter than `frontend-design`; reach for `frontend-design` when you want polished, real, shippable web code.

## Step 2.5 — A task that changes a screen gets a mock first (`qariah-uxd`)

Before you dispatch the implementer of a task that changes what a person sees, run the `qariah-uxd` skill on that task. "Changes a screen" means: a new screen, a new or moved control, a new row or card, a new sheet, a new string a person reads, or a change of layout, color or type. A change that only fixes a defect against the existing look (a wrong inset, a missing label, a crash) is not one: write `**Mock:** none` and go on.

1. Run `qariah-uxd` with the task text (its Step 0, "A sprint task"). It writes `planning/ux/sprint-{N}-task-{n}-<slug>/`, publishes the Artifact, and posts the decision request. A brief that came from the Scoper with "UX mock required: yes" already has its folder under `planning/ux/<issue>-<slug>/`: reuse it, do not mock twice.
2. **No reply:** the task waits. Work the next task that has no mock, or whose mock is approved. A sprint with every open task on a mock ends its turn with the Artifact URL and "the owner picks the mock" (do not guess the option; this is the Sprint 27 rule in Step 5).
3. **Reply:** `qariah-uxd` Step 7 writes `decision.md`. Put `**Mock:** planning/ux/<brief>/decision.md (option <letter>)` on the task, and give the implementer the decision file and the approved PNGs with the task text. The implementer copies the mock: the same component, tokens, strings (in the `qariah` namespace, with the Arabic line) and `accessible={false}` containers.
4. The Stage 1 review (Step 3, item 4) compares the screen with the approved PNGs on the emulator or simulator: a visible difference is a spec finding. The Release Auditor compares the build's device screenshots with the same PNGs (Gate 10).

## Step 3 — Execute task-by-task (subagent-driven-development, adapted)

Work the task list **in order, one task at a time**. Per task:

0. **For a `feature` task, the test plan comes first (the Signals method, 2026-11-06).** Before the implementer starts, dispatch a fresh subagent with the task text, the design or the brief, and the acceptance criteria — and nothing from the code. It writes `planning/test-plans/<task-slug>.md`: the cases, each with its steps, its expected result and its evidence file, in the shape of `planning/signals-phase1-test-plan.md` § 0. It does not read the implementation, so the plan tests the design, not the code (the first run of this method found 10 defects in Signals Phase 1). After the implementer reports DONE and both review stages pass, the **same** subagent runs the plan against the finished code (read-only; it reads the code only to explain a FAIL, and says so), and writes each result into the plan file as PASS, FAIL, BLOCKED or INFO. A FAIL goes to the fix loop (item 5). The plan file commits with the task. A `fix` task skips this item: its test is the regression guard of item 3.
1. **Dispatch a fresh implementation subagent** with the **complete task text** from `sprint-{N}-tasks.md` plus the context it needs and *cannot* infer from a cold start — because it inherits **no session history** (that isolation is the whole point: bounded context per task = better focus + lower token growth). Inject:
   - The worktree absolute path + branch (it must work in the sprint worktree, never the main checkout — hard-rule #10).
   - The relevant CLAUDE.md hard-rules for this task (e.g. branding conformance, "feature flags not deletions", lazy-`require()` in `config/branding.js`, no `--no-verify`, no amend).
   - The exact Tier-0 acceptance the task must pass before it reports DONE.
   - **The machine and clean-up rules (2026-11-15).** Put these lines in each brief:
     - "Run Jest with `--maxWorkers=2`."
     - "Run `bash scripts/disk-floor.sh build` before a native build. If it exits 1, stop and report BLOCKED."
     - "Run one native build at a time. After a Gradle build, run `./gradlew --stop` in `android/` when `pgrep -f GradleWrapperMain` finds no other Gradle build."
     - "For a second `node_modules`, make an APFS clone of an install with the same `package-lock.json`: `cp -cR <tree>/node_modules <your tree>/node_modules`. Do not run `npm ci` for it. A clone uses no new space until a file in it changes."
     - "When you finish, delete the installs and the build output in each tree or folder that you made for this task: `node_modules`, `ios/Pods`, `android/app/build`, `android/build`, `ios/build`, and your DerivedData. Copy an APK, an IPA or a `.app` that a later step needs to `~/qariah-releases/` first. Do not delete the output of the sprint tree or of another session."
     - "Shut down each emulator and simulator that you started."
2. **Answer clarifying questions** fully before it proceeds. If it can't proceed without a product/design decision, that's a `BLOCKED` → escalate to the user (Step 5).
3. The subagent **implements, runs its Tier-0 checks, commits** (one focused commit, real message, `Co-Authored-By` trailer), and **self-reviews against the task spec**. It reports one of four statuses:
   - **DONE** → proceed to review (4).
   - **DONE_WITH_CONCERNS** → read the concerns; fix any correctness issue before review, note the rest.
   - **NEEDS_CONTEXT** → supply what's missing, re-dispatch same task.
   - **BLOCKED** → diagnose (context gap / under-reasoned / task oversized / plan flaw / genuine product decision). Adjust the plan or escalate; don't paper over it.
4. **Two-stage review — in this order, never skip either, never start stage 2 before stage 1 passes:**
   - **Stage 1 — Spec compliance:** does the change do *exactly* what the task said — nothing missing, nothing extra? **Plus Qariah fork-discipline:** no hardcoded `Bayaan`/brand strings outside `config/branding.*`; no deletion of upstream code (flag-hide instead); any new `services/`|`config/`|`assets/`|`auth/` file is noted for a DIVERGENCE_LEDGER row; any external-state write respected hard-rule #14. A quick controller-level check or a cheap subagent is fine here.
   - **Stage 2 — Code quality:** dispatch `subagent_type: feature-dev:code-reviewer` over the task diff for bugs / logic errors / convention drift / perf. (Reserve the heavier `/code-review` for the whole-branch sweep in `qariah-post-sprint` Step 2 — per-task uses the agent.)
5. **Fix loops:** if either stage flags an issue, the **same implementer** fixes and the reviewer re-checks. Do not advance with an unresolved High/Medium finding.
6. **Mark the checkbox** in `sprint-{N}-tasks.md` + TodoWrite **only after both review stages pass**, then **continue to the next task without a human check-in** (the autonomy property — keep going unless `BLOCKED` or a scope change surfaces).

**One implementer at a time.** Parallel implementers are allowed **only** when tasks are genuinely independent AND each gets its own `git worktree` (hard-rule #10 + the `Agent` `isolation: "worktree"` option). Agents racing in one tree stash-juggle each other's edits — confirmed dead-locked in Sprint 10. When in doubt, serial.

**Limits for agents that run in parallel on this Mac (2026-11-15).** The Mac has 24 GB of memory. On 2026-11-15 at about 17:28Z the desktop app stopped because the Mac had no free memory: the process tree of the app used about 33 GB, with about 110 child processes (eight agents with Jest, Gradle daemons and simulators at the same time). The app window used less than 1 GB. Obey these limits:
- Run a maximum of three agents at the same time. Count each agent of each session on the Mac.
- Run Jest with `--maxWorkers=2`.
- Run one native build at a time: one Gradle build or one xcodebuild, never two.
- Run `./gradlew --stop` in `android/` after each Gradle build, when no other Gradle build runs (`pgrep -f GradleWrapperMain` finds none). An idle Gradle daemon keeps its memory for three hours. `--stop` stops each daemon of that Gradle version, and the build of another session with it.
- Shut down each emulator and simulator that no task uses. Do not shut down a device that the owner started.
- Make each worktree's `node_modules` an APFS clone (`cp -cR <tree>/node_modules <worktree>/node_modules`) when the two trees have the same `package-lock.json`. A clone uses no new space until a file in it changes; an `npm ci` writes a full copy.

## Step 4 — Per-task verification is Tier 0

The "done" bar for a task is **Tier 0** in `docs/operations/verification-tiers.md`: `npm run typecheck` (tsc with an 8 GB heap) over the changed scope + **`eslint --fix` on the changed files** + targeted Jest + boot-gate-lite (a single debug launch on the booted platform) **only if the task touched the boot/render/native path**. (The `eslint --fix` step was added after the Sprint-trial dogfood found prettier errors surfacing only at the Tier-1 close — catch formatting per task, not at merge.)

- Add or extend a Jest suite when the task adds/changes pure logic that has a natural test (a util, a store reducer, a parser). This is *not* TDD-first — write the test with or after the code, whatever's faster; the test is the regression guard, not a ceremony.
- **Every fix task carries a test, or one written sentence why none is possible** (`docs/operations/standing-rules/verification-testing.md`, 2026-11-06). The test is a Jest suite, a script test (`scripts/__tests__/*.test.mjs`), a Maestro flow, or a case in `docs/operations/regression-test-plan.md`. When none is possible (a native race that no driver reproduces, a device setting), the commit message and the PR body carry one line `No test: <why>`. `node scripts/check-fix-has-test.mjs --pr=<n>` applies the rule to a PR; `scripts/ci-local.mjs --pr` prints it as an advisory line. A sprint PR that adopts fix drafts (`qariah-post-sprint` Step 0.6) owes the line for each adopted fix.
- **boot-gate-lite is not the boot gate.** It catches "I obviously broke launch" early. The real hard-rule-#5 gate (`qariah-boot-gate-verify` release/both) runs at close in `qariah-post-sprint` — a green Tier-0 never substitutes for it.
- Escalate any check that touches native deps / config plugins / `Podfile` / gradle: note in the task that **Tier 2 is now owed at close** (native changes are invisible to `tsc`/Jest).

### Functional verification is bug-class-routed (boot-gate proves launch, not behavior)

The boot-gate proves the app launches + renders; it does **not** prove behavior. Route each task to the verification that catches *its* bug class, and record it in the task's **Functional acceptance** line:

- **Bucket A — logic / data-contract / config** (parsers, resolvers, mergers, reducers, catalog schema, branding constants): a **Jest assertion** is the bar — write it with or after the code (not test-first). The standing `data/__tests__/catalog-contract.test.ts` + `config/__tests__/branding-invariants.test.ts` guard the silent data/config-corruption class (empty slugs, wasabi audio URLs, wrong App-Store id, shadowed row config — all real shipped bugs). **Extend them when a task adds a new invariant.**
- **Bucket B — RN render / native / device behavior** (scroll position, background audio, foreground-service kill, cold-start race): an **ADB-driven device check** is the bar — the same mechanism `qariah-boot-gate-verify` already uses (`adb shell input tap`, `adb exec-out screencap`, assert the rendered state, `adb logcat`), scripted for the behavior the change touches (e.g. tap a partial recitation → screencap → assert the Mushaf opened at the right ayah). Add an **RNTL** component test where the behavior is assertable off-device (e.g. "partial track → the verse list's `initialScrollIndex` is N" — assert the prop even when you can't assert the native scroll). *(Maestro E2E is the future maturation once these device scripts get repetitive — not needed yet.)*

A task is not DONE until its Functional-acceptance method actually ran — or, for a device-only behavior that can't run per-task, until it's queued as a **named ADB device step for the Tier-2 gate** at close. Never leave functionality merely assumed because the boot-gate was green.

**Run the task's agent cases (Bucket B).** For each `agent` or `both` id on the task's `**Test cases:**` line (for `both`, run the agent part only):

1. Read the case in `docs/operations/regression-test-plan.md` → "Case catalog".
2. Run it on the emulator or the booted simulator: the Maestro flow in its Maestro column when it has one, else its steps with `adb` or `simctl`. Android: get the serial from `adb devices`, then run `scripts/with-device-lock.sh --serial=<serial> --label="<task>" -- maestro test <flow>`. iOS: `maestro --device <udid> test <flow>`. A known flow fault (#219, #259) is `KNOWN`, not a FAIL: run the case by its steps (catalog rule R6).
3. Write the result after the id on the task line: `QP-05 agent PASS` or `FAIL — <one line>`. A FAIL goes to the fix loop (Step 3, item 5). It is not a DONE.
4. A case that needs a release build (the PERF cases, rule R1) or a physical device: write `queued for Tier 2` after the id. `qariah-post-sprint` Step 5 runs it.

Do not run `owner` ids or the owner part of a `both` id. Do not run a case that changes a device setting (catalog rule R8). `qariah-post-sprint` Step 6.6 lists them for the owner.

## Step 5 — When to stop the loop and surface to the user

Keep running autonomously, but **stop and ask** when:
- A task is `BLOCKED` on a genuine product/design/UX decision (don't guess at visual or product judgment — use `AskUserQuestion`; this is exactly the Sprint 27 lesson).
- A task reveals the sprint scope was wrong (a story is bigger/smaller than planned, or collides with another active sprint's external-state claim — re-check `ACTIVE_SPRINTS.md`).
- A divergence the kickoff didn't anticipate is required (run `upstream-first-refactor-check`, then surface).
- Boot-gate-lite fails and the cause isn't an obvious self-inflicted regression you can fix in the same task.

Otherwise, do not pause for check-ins — finishing the task list is the goal.

## Step 6 — Hand off to close-out

When every task in `sprint-{N}-tasks.md` is checked and committed:
- State a one-line summary (tasks done, commits, any deferred/descoped items + why).
- **Invoke `qariah-post-sprint`.** That skill runs Tier-1 (pre-merge) then Tier-2 (pre-publish) verification, the divergence-ledger + TECH_DEBT passes, the handoff, and the beta publish. Do not inline any of that here.

---

## When to use this skill

- After `qariah-sprint-kickoff` has set up the worktree + plan and you're starting the actual build.
- User says "work the sprint", "execute the plan", "build the sprint", "run the tasks", or types `/qariah-sprint-execute`.

## When NOT to use this skill

- Before kickoff has run (no worktree / no `sprint-{N}-plan.md`). Run kickoff first.
- A one-off fix or hotfix outside a sprint — use `qariah-triage-remediate` or just do the change with Tier-appropriate verification.
- Doc-only / RFC-only / ops-console-only work that has no app tasks (there's nothing to drive task-by-task; go straight to the relevant edits + Tier 1).

---

## Maintenance note — skill upstreaming check

When editing this skill, ask: **is this change Qariah-specific, or is it generic agentic-execution hygiene?**

- Qariah-specific (keep here): the fork-discipline review checks (branding/divergence/external-state), the `upstream-first-refactor-check` gate, the `frontend-design` RN-vs-web scoping, the `qariah-uxd` mock gate (Step 2.5), the `planning/sprint-{N}-tasks.md` location, the boot-gate-lite mapping.
- Generic (this is largely vendored from superpowers): the writing-plans format, the fresh-subagent-per-task dispatch, the two-stage review, the four implementer statuses, the model-allocation strategy. If you improve the generic mechanics, consider contributing back to the superpowers skills rather than only forking them here — same multi-tenant-first principle we apply to app code.
