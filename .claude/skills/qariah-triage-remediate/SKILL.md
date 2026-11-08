---
name: qariah-triage-remediate
description: Local draft-PR remediation routine for Qariah v2. Works the queue of auto-filed diagnostics issues (the `sentry` / `bug` issues that scripts/sentry-triage.mjs files), root-causes the highest-severity actionable one, drafts a minimal fix on a feature branch, runs the automatable gates PLUS a Pixel-3 release smoke, and opens a DRAFT pull request with an explicit "device verification still needed" checklist. It NEVER merges and NEVER auto-fixes PostHog `investigate` issues (those have no stack trace — they are human/device investigations). Use when the user says "work the issue queue", "remediate", "draft fixes for the open bugs", or runs /qariah-triage-remediate.
---

# Qariah v2 — Triage Remediation (draft-PR)

> **Standing rules to load first:** read `docs/operations/standing-rules/observability.md`, `docs/operations/standing-rules/verification-testing.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

The remediation half of the monitoring pipeline. The detection half
(`.github/workflows/diagnostics-watch.yml`) files triaged GitHub issues twice a
day; this routine turns the **actionable, stack-traced** ones into reviewed
draft PRs — automating the toil up to, but not including, the merge.

## The autonomy boundary (read first)

This routine **drafts and verifies; a human merges.** That line is deliberate
and load-bearing:

- The bugs that ship to Qariah's users are overwhelmingly **device- and
  OEM-specific** (Samsung audio-survival #54, the boot-hang on low-RAM Androids
  #53, iOS-only scroll bugs). A green `tsc` + lint + one-device smoke is
  **necessary but not sufficient** — hard-rule #5 exists because "typecheck-
  passing is not enough," and the 2026-06-04 hotfix proved a release build can
  reproduce a whole-catalog hang that every static gate missed.
- So this routine **opens DRAFT PRs only.** The auto-sprint runs `/code-review` on
  what it adopts (`claude-code-review.yml` runs only on the `claude-review` label).
  The human merges after the device/OEM check that one Pixel 3 cannot give.
- **Never** `gh pr merge`, force-push, `--no-verify`, `git commit --amend`, or
  any external-state write (R2 / TestFlight / Play). Those are hard rules #6–#8,
  #12, #14.

## Step 0 — Cold-start context

Read `CLAUDE.md` (hard rules + current state), `TECH_DEBT.md`, and
`docs/operations/diagnostics-and-release-health.md`. Confirm the working repo is
`~/claude/qariah-v2` and `git status` is clean on `qariah-main`.

## Step 1 — Select ONE actionable issue (the canonical taxonomy decides)

The "is this a fix target?" decision lives in **`scripts/lib/triage-taxonomy.mjs`**
(`classify()`), surfaced by the digest. Use it instead of eyeballing labels — the naive
"`bug` or `sentry`" filter both over-reaches (it would draft a 1-star store review or a
release-health promote gate — no stack, wasted PR) and under-reaches (native Play crashes
carry `crash`/`anr` but not `bug`).

```bash
# The digest's loopQueue IS the loop-actionable set (de-duped, correctly filtered):
node scripts/triage-digest.mjs --json --dry-run 2>/dev/null \
  | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{for(const i of JSON.parse(s).loopQueue) console.log(`#${i.number} [${i.severity}] ${i.title}`)})'
```

Pick the **single highest-severity** entry from `loopQueue`. If you must classify by hand,
**actionable** = `bucket === 'actionable'` and not pinned/already-fixed, i.e.:

- labelled `sentry` or `bug` with a real crash signature / stack / reproducible shape, AND
- **NOT** any of: `user-review` (a star review), `release-health` (a promote gate),
  `investigate`/`posthog` (no stack — human call), a `play-store`+`crash`/`anr` native crash
  (no JS stack), a `testflight`/`app-store` tester submission (content/UX judgment), an
  `incident` umbrella parent, or already `remediation-drafted`/`investigate`/`blocked`/`wontfix`.
- **NOT** pinned-open or fixed-in-build per `docs/operations/triage-state.md` (under active
  work / already merged — re-fixing it wastes a PR).

For the buckets you skip, do the right surface action and move on:
- `posthog`/`investigate` / native crash → a brief comment that it was reviewed + why it's a
  human/device call (no stack). Don't code-fix.
- Sentry breakdown showing `environment: development` / device is a `simulator`
  (hard-rule #13 corollary) → **close as not-planned** with a one-line reason and add it to
  `triage-state.md` "Resolved / duplicate — do not reopen". This is a provable non-issue.

Severity order: `severity:critical` → `high` → `medium`. One issue per run — small,
reviewable PRs beat a batch.

## Step 2 — Pre-flight (cheap rejections before any code)

- **Promoted issue? Re-validate its evidence first.** If the issue carries the
  `loop-actionable` label (a human-lane issue — TestFlight, store review,
  hand-filed, email — promoted by the loop's investigate step or the owner), run
  the shared parser over the body + every comment:
  ```bash
  gh issue view <n> -R omar-zarka/qariah-v2 --json body,comments \
    -q '.body, (.comments[].body)' | node scripts/lib/evidence-block.mjs
  ```
  Exit 0 → proceed; the block's `Signature:` is your `--signature` for Step 5 and
  `Bug class:` routes the verification (A → Jest · B → device). Exit 1 → the label
  was applied without a valid block: **remove `loop-actionable`, add
  `investigate`, comment with the `missing` list, and skip.** Never draft from
  the prose. The label alone never earns a PR — the parser does (belt and
  suspenders with `scripts/lib/triage-taxonomy.mjs` rule 4b).
- Re-read the Sentry breakdown in the issue body: is it on a build **older than
  the current `qariah-main`** and plausibly already fixed? If so, comment with
  the suspected fixing commit and skip rather than re-fixing.
- Confirm the bug class is one a Pixel 3 can actually verify. If it is inherently
  OEM-specific (e.g. Samsung foreground-service audio kill), you can still draft
  the fix, but the device smoke will be **partial** — record that for Step 6.

## Step 3 — Branch + minimal fix (fork discipline)

```bash
git checkout qariah-main && git pull --ff-only
git checkout -b qariah/fix-<shortId-or-slug>
```

Root-cause from the issue body + code reading. Implement the **smallest** fix
that addresses the root cause. Follow fork discipline:

- Run the `upstream-first-refactor-check` skill if the fix is more than a guard
  clause — prefer a multi-tenant Bayaan change over a Qariah divergence.
- Feature flags, not deletions (hard-rule #2). `config/branding.js` function
  fields use lazy `require()` (Sprint 24 rule #2). No hardcoded brand strings.
- If you touch a file Qariah has a divergence in, re-check the divergence
  survived (Sprint 24 rule #4).

## Step 4 — Automated gates (the ones CI/this routine CAN run)

All must pass before a PR. Record each result for the PR body.

```bash
npm run typecheck                                  # BLOCKING (tsc, 8 GB heap)
npx eslint <changed files>
./scripts/check-url-leaks.sh                        # storage-origin leak guard
# branding-conformance (the same script that CI runs):
bash scripts/check-branding.sh
```

**The fix carries a test (2026-11-06).** Every fix PR adds or extends a test that
fails without the fix: a Jest suite for logic, a script test
(`scripts/__tests__/*.test.mjs`) for a script, a Maestro flow or a case in
`docs/operations/regression-test-plan.md` for a device behaviour. Run it red on
`qariah-main`, then green on the branch, and name it in the gate table. When no
test is possible (a native race that no driver reproduces, an OEM-only kill),
write one line `No test: <why>` in the PR body. `node scripts/check-fix-has-test.mjs`
on the branch checks the rule (exit 1 = a fix PR with neither); `scripts/ci-local.mjs
--pr` prints its line as `ADVISORY`. A PR that fails it does not get `gh pr ready`.

## Step 5 — Pixel-3 RELEASE smoke (the gate CI cannot give)

A debug build is **not** a valid behavioural signal (hard-rule #15). Build a
**release** APK and smoke it on the device. Use the arm64-only fast path
(Sprint 30 rule #5) — byte-identical native libs on the Pixel 3, ~3× faster:

```bash
ORG_GRADLE_PROJECT_reactNativeArchitectures=arm64-v8a \
  ./scripts/android-archive.sh --apk            # release APK
./scripts/android-device-smoke.sh \
  --apk=<path-to-release-apk> --serial=8BNX1CU9Z --duration=20 \
  --signature='<the Sentry culprit string for this bug>' \
  [--launch-url='<deeplink that exercises the fixed surface>']
```

`android-device-smoke.sh` **self-serializes on the single device** — it re-execs
under `scripts/with-device-lock.sh` (label `android-device-smoke`), so a concurrent
boot-gate / triage-loop smoke / Maestro run blocks instead of colliding (the worst
collision is the Maestro instrumentation wedge — `.maestro/README.md` gotcha #7). No
extra ceremony needed here; if you run the `android-archive.sh` build under contention
too, that's CPU-only (no device) and doesn't need the lock.

A PASS means: process survived, no fresh native abort / FATAL, and the bug's
signature did **not** reappear. A FAIL blocks the PR — keep iterating, do not
open a PR on a failing smoke.

**One device proves one device.** If the bug is OEM-specific and the Pixel 3
can't reproduce the original, the smoke only proves "no regression on Pixel 3,"
not "fixed on the affected OEM." Say so in Step 6.

## Step 6 — Open the DRAFT PR

```bash
gh pr create --draft -R omar-zarka/qariah-v2 --base qariah-main \
  --title "fix: <concise> (refs #<n>)" --body-file <body.md>
```

The body MUST contain:

- **Root cause** — one paragraph.
- **The fix** — what changed and why it's minimal.
- **Gate results** — a table: tsc / eslint / branding / url-leak / release build
  / Pixel-3 smoke, each ✅/❌ with the signature-check result.
- **⚠️ Device verification still needed** — an explicit checklist of what the
  Pixel-3 smoke could NOT cover, naming the actual platform/OEM the bug is on
  (e.g. "- [ ] Confirm audio survives backgrounding on a Samsung One UI device
  (#54 is Samsung-specific; Pixel 3 cannot reproduce)"). This is the single most
  important section — it tells the human exactly what to check before merging.
- `Refs #<n>` (not `Closes`) so merging doesn't auto-close before the device
  check; the human closes the issue after verifying on the real device.
- **The test** — the test file or flow that the fix adds (its path), or the one
  line `No test: <why>` (Step 4). `node scripts/check-fix-has-test.mjs --pr=<pr>`
  must exit 0 on the open PR.

Then mark the source issue and link the PR (do NOT close it):

```bash
gh label create remediation-drafted -R omar-zarka/qariah-v2 --color 0e8a16 --force
gh issue edit <n> -R omar-zarka/qariah-v2 --add-label remediation-drafted
gh pr edit <pr> -R omar-zarka/qariah-v2 --add-label remediation-drafted   # the PR too — adoption queries PRs, not issues
gh issue comment <n> -R omar-zarka/qariah-v2 --body "Draft fix in #<pr>. Static gates + Pixel-3 release smoke green; device verification still needed (see PR). Not merged — the daily auto-sprint adopts it once its checks are green (Tier-2 boot gate on both platforms), or a human does."
```

**Label BOTH the issue and the PR.** The issue label drives the taxonomy (`awaiting-merge`);
the PR label is what `qariah-post-sprint` Step 0.6 and the auto-sprint policy query. Until
2026-09-07 only the issue was labelled, so six open drafts were invisible to adoption; the
branch pattern `qariah/fix-*` is now a second discovery key, but label the PR anyway.

## Step 7 — Stop. Do not merge.

The draft gets `/code-review` when the auto-sprint adopts it (or add the label
`claude-review` for `claude-code-review.yml`). Report to the user:
the issue picked, the fix, the gate table, and exactly what device check is owed
before merge. If multiple issues are in the queue, mention how many remain and
let the user decide whether to run again — one PR per run.

## Hard nevers (restating the rails)

- Never `gh pr merge` / mark ready-and-merge. Draft PRs only.
- Never auto-fix a `posthog` + `investigate` issue with code.
- Never force-push, `--no-verify`, or `git commit --amend`.
- Never write external state (R2 catalog, TestFlight, Play). Remediation is
  source-only; publishing is a separate, human-initiated step.
- Never claim "verified" off a debug build or a single-OEM smoke.

## When to use
- The user asks to work the diagnostics issue queue / draft fixes / remediate.
- After `diagnostics-watch.yml` files new `sentry` issues and the user wants them
  turned into reviewable draft PRs.

## When NOT to use
- For a `posthog` investigation (surface it to the user; don't code-fix blind).
- For anything needing an external-state write or a merge decision — those stay
  with the user.
