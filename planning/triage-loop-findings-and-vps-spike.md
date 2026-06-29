# Daily Triage-Fix Loop — Findings & VPS-Migration Spike Input

**Date:** 2026-06-29
**Author:** Claude (session investigating the `qariah-daily-triage-fix-loop` scheduled-task no-op)
**Purpose:** Capture everything learned about the daily triage pipeline + the permission
model, plus recommendations for a **separate spike** evaluating moving the loop to a VPS.
This doc is the hand-off for that spike — it should be readable cold.

> ## ✅ STATUS UPDATE — 2026-06-29 (skill cleanup landed)
> The taxonomy/categorization/digest work below (§3, §4, §5.A) is **IMPLEMENTED** — but via
> a cleaner shape than the inline "ready-to-apply diffs" sketched here. **Do not re-apply the
> snippets below; they are superseded.** What actually shipped:
> - **`scripts/lib/triage-taxonomy.mjs`** — ONE canonical `classify()` so the loop and the
>   digest can't drift. It fixes ALL of §5.A by classifying on title-prefix + labels, so **no
>   one-time relabel of #110/#115 or the native crashes is needed** — the labels are read
>   as-is and bucketed correctly.
> - **`scripts/triage-digest.mjs`** — the §4 digest: upserts one pinned "📊 Daily Triage
>   Digest", prints `HEADLINE:`, emits `--json` (the loop consumes `.loopQueue`), and POSTs
>   to `DIGEST_WEBHOOK_URL` (delivery-agnostic, §4 caveat handled). Added as a `digest` job in
>   `diagnostics-watch.yml` so it runs **server-side daily even when the laptop is off**.
> - **`scripts/testflight-feedback-triage.mjs`** — the §3 feature-request categorizer fix.
> - **`qariah-triage-loop` + `qariah-triage-remediate` skills** — rewritten to consume the
>   taxonomy (no hand-categorization), de-dup by incident, and close provable non-issues.
> - **VPS plan** (the §6 spike) is now written up as `planning/vps-triage-loop-migration-plan.md`.
> The §2 permission-model finding is unchanged and still applies. Read on for the original
> investigation context.

---

## 0. TL;DR

- The daily fix-loop scheduled task was a **guaranteed no-op**: it runs non-interactively
  ("don't ask mode"), and `.claude/settings.json` had **no `permissions` block**, so every
  `Bash`/`Edit`/`Read` call was denied. Fixed by adding a `permissions` block (see §2).
- **TestFlight tester feedback IS collected** into GitHub daily (diagnostics-watch lane 6).
  Feature requests land too, but were lumped under the generic `feedback` label — a small
  categorizer fix tags them `feature-request`/`enhancement` so the loop skips them and a
  digest can surface them (see §3, ready-to-apply).
- A **daily digest** (pinned GitHub issue rewritten in place + a push) is designed and
  ready to apply (see §4). On a VPS the push delivery must change (no desktop — see §5).
- A **dry run** today surfaced real **taxonomy gaps** in how issues are labelled: native
  Play crashes aren't `bug` (loop ignores them), while un-fixable review/release-health
  signals ARE `bug` (loop would waste drafts on them). Fix the labels before trusting the
  loop's mechanical filter anywhere (see §5.A).
- **VPS recommendation headline:** moving the *loop* to a VPS removes the
  "only runs when the laptop is open" fragility, and a **container is a far better answer to
  "don't make the permissions so broad" than permission path-tuning** — the blast radius
  becomes the container. The one hard blocker is the **Pixel-3 release device-smoke**, which
  a VPS can't do natively; options in §6. Keep the *diagnostics* half on GitHub Actions.

---

## 1. Current architecture (two halves)

```
  ┌─ HALF A: COLLECTION (server-side, already cloud) ─────────────────────────┐
  │  .github/workflows/diagnostics-watch.yml   cron 08:13 UTC, daily          │
  │  6 collectors → file GitHub issues (idempotent, marker-deduped):          │
  │    1 sentry          scripts/sentry-triage.mjs        (prod crashes)      │
  │    2 posthog         scripts/posthog-triage.mjs       (per-user funnels)  │
  │    3 playstore       scripts/play-vitals-triage.mjs   (Android ANR+crash) │
  │    4 play-reviews    scripts/play-reviews-triage.mjs                      │
  │    5 appstore-reviews scripts/appstore-reviews-triage.mjs (PAUSED, v1)    │
  │    6 testflight-feedback scripts/testflight-feedback-triage.mjs           │
  │  3 cross-source post-passes (the "shared brain"):                         │
  │    7 incident-correlate  → incident:<key> umbrellas                       │
  │    8 triage-lifecycle    → resolve-on-quiet / reopen-on-recurrence        │
  │    9 release-health      → crash-free gate + promote signal               │
  └──────────────────────────────────────────────────────────────────────────┘
                                  │  files/labels issues in GitHub
                                  ▼
  ┌─ HALF B: REMEDIATION (LOCAL, the fragile part) ──────────────────────────┐
  │  qariah-triage-loop skill, run by the `qariah-daily-triage-fix-loop`      │
  │  Claude **scheduled task** @ 1:05 PM PT (after Half A's morning run)      │
  │   Step 0 connectivity guard (offline → clean skip)                       │
  │   Step 1 cold-start context (CLAUDE.md, TECH_DEBT, diagnostics doc)       │
  │   Step 2 enumerate ACTIONABLE issues (bug/sentry w/ a signature)         │
  │   Step 3 per issue: isolated worktree → implementer subagent             │
  │          (qariah-triage-remediate: fix + tsc/eslint/branding/url gates   │
  │           + Pixel-3 RELEASE device-smoke) → reviewer subagent (adversarial│
  │           two-stage gate) → open ONE DRAFT PR                            │
  │   Step 4 STOP. Report. NEVER merge / publish / write external state.      │
  └──────────────────────────────────────────────────────────────────────────┘
```

**Key property:** Half A is already serverless and reliable (GitHub Actions). Half B is a
local Claude *scheduled task* that **fires only while the desktop app is open + online** —
that is the fragility the VPS spike is about.

---

## 2. Finding 1 — the permission model (root cause of the no-op)

### What happened
The scheduled task executes **non-interactively ("don't ask mode")**. With no human to
approve prompts, anything not pre-allowlisted is **denied**. The project
`.claude/settings.json` contained only the publish-guard hook and **no `permissions`
block**, so `git`, `gh`, `Edit`, even `Read` outside the project were all denied → the loop
exited at step 1.

### The two levers (important nuance)
- **File tools (`Read`/`Edit`/`Write`) CAN be folder-scoped.** Path patterns are
  gitignore-style; `//` prefix = absolute path. e.g. `Edit(//Users/omarzarka/claude/**)`.
- **`Bash` CANNOT be folder-scoped — only command-scoped** (`Bash(git:*)`). A bash command
  can `cd` anywhere regardless of cwd, so there is no "Bash only in folder X" rule. The
  equivalent narrowing is restricting *which commands* run.

### Fix applied (balanced config)
Tighten the high-blast-radius surfaces (writes + secret reads); keep `Bash` broad behind the
existing hook since the loop legitimately needs `git`/`gh`/`node`/`npx`/`npm`/`adb`/`./scripts`:

```json
{
  "permissions": {
    "allow": [
      "Bash",
      "Read",
      "Edit(//Users/omarzarka/claude/**)",
      "Write(//Users/omarzarka/claude/**)",
      "Glob",
      "Grep"
    ],
    "deny": [
      "Read(//Users/omarzarka/.ssh/**)",
      "Read(//Users/omarzarka/.aws/**)",
      "Read(//Users/omarzarka/.config/gcloud/**)"
    ]
  },
  "hooks": { "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command",
    "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/qariah-publish-guard.sh" } ] } ] }
}
```

Notes:
- `.claude/settings.json` is **gitignored** (per CLAUDE.md) → this is local-only, not committed.
- The `qariah-publish-guard.sh` **PreToolUse hook still fires** regardless of the allow rule —
  it independently blocks force-push, `--no-verify`, `--amend`, and prod/public-beta promotion.
  So even with broad `Bash`, the dangerous ops stay blocked.
- **Worktree caveat:** the loop edits in isolated git worktrees. They land under
  `~/claude/qariah-v2-*` (siblings) or `.claude/worktrees/` (in-repo) — both under
  `~/claude/**`, so the `Edit/Write` scope covers them. If a worktree ever materializes
  *outside* `~/claude`, a path-scoped `Edit` would deny it → confirm with `git worktree list`
  during a live run and widen if needed.
- **Do NOT** use `"defaultMode": "bypassPermissions"` — that would allow everything in
  interactive sessions in this project too.

### Verified
After the change: `gh auth status` ✓ (account `omar-zarka`, ssh), remote reachable ✓,
`Bash`/`Read`/`Write` all functional. The earlier session was denied at the first `git`.

### → VPS implication
A headless runner needs an explicit permission profile **or** to run in an isolated
container with broad permissions. The container approach is strictly better for the
"don't make it so broad" goal — see §6.

---

## 3. Finding 2 — TestFlight feedback IS covered; feature-request gap

### Coverage
`diagnostics-watch.yml` **lane 6** (`scripts/testflight-feedback-triage.mjs`) pulls TestFlight
tester feedback (screenshot + crash submissions) via the App Store Connect API
(`betaFeedbackScreenshotSubmissions` / `betaFeedbackCrashSubmissions`) across both app
records (`1594917787` public, `6770301971` internal beta), keyword-categorizes, near-dup
collapses across testers, and files a GitHub issue per submission. So TestFlight feedback
**does** land in GitHub daily. (App Store *reviews* lane is intentionally paused until v2 is
public — every current review is the old v1 Flutter build.)

### Gap: feature requests were lumped into `feedback`
The categorizer's `CATEGORIES` only matched bug-shaped buckets (audio/loading/content/
ux-regression/download). A "please add reciter X" comment matched none → category `other` →
labelled `feedback`, **not** distinguished from misc UX notes. It still lives in GitHub and
the loop correctly leaves it (not `bug`), but it's invisible as a feature request.

### Fix (ready to apply — reuses the existing shared helper)
`triage-common.mjs` already exports `looksLikeFeatureRequest()` (multilingual). Three edits to
`scripts/testflight-feedback-triage.mjs`:

1. import `looksLikeFeatureRequest`.
2. In `categorize()`, after the bug-category loop, before `other`:
   ```js
   if (looksLikeFeatureRequest(text))
     return {key: 'feature-request', label: 'feature-request', re: null};
   ```
3. In the `items` map: a `feature-request` gets label `enhancement` (NOT `bug`) and
   `severity:low`:
   ```js
   if (cat.key === 'feature-request') severity = 'low';
   // labels third element:
   r.kind === 'crash' ? 'bug'
     : cat.key === 'feature-request' ? 'enhancement'
     : cat.key === 'other' ? 'feedback' : 'bug',
   ```

Result: a feature request files as `testflight + feedback + enhancement + feature-request +
severity:low + ios` → loop skips it, digest surfaces it.

---

## 4. Finding 3 — daily summary/digest (designed, ready)

**Requirement (owner):** issues + feature requests live in GitHub, but a *summary* delivered
each run so pending work is visible at a glance.

**Design:**
- One **pinned "📊 Daily Triage Digest" GitHub issue**, body rewritten in place each run
  (idempotent — no daily issue spam). Sections: today's loop actions (drafted PRs / skipped+why
  / failed-gate) + pending backlog grouped (🐛 bugs / 📝 feature requests / 🔍 investigations /
  📋 awaiting-merge).
- A new deterministic generator `scripts/triage-digest.mjs` (reuses `lib/triage-common.mjs`'s
  `gh`/`GH_REPO`/`ensureLabels`) that computes buckets, upserts the pinned issue, and prints a
  `HEADLINE:` line.
- A one-line **`PushNotification`** with the headline + digest link (desktop + phone if Remote
  Control connected).
- Skill Step 4 of `qariah-triage-loop` wires the generator + push.

Full ready-to-apply diffs were produced in the investigating session (categorizer + the new
`scripts/triage-digest.mjs` + skill Step 4 rewrite). They are tooling/skill only (no app
runtime), so they ride one PR to `qariah-main` with no boot-gate/beta owed.

### ⚠️ VPS caveat for delivery
`PushNotification` is a Claude Code CLI/desktop construct (it reaches the phone only via
Remote Control). **On a headless VPS there is no desktop**, so digest delivery must become:
the pinned GitHub issue (works anywhere) **+** a webhook push (Telegram/Slack/email via a tiny
script) instead of `PushNotification`. Build the digest generator to optionally POST the
headline to a `DIGEST_WEBHOOK_URL` so it's delivery-agnostic.

---

## 5. Finding 4 — dry-run results + taxonomy gaps (2026-06-29)

Ran the loop's Step 2 enumeration read-only (`gh issue list` → partition). **71 open issues**,
but heavily correlated (`incident:cold-start-hang` tags 24 alone — the "many issues, ~5 root
causes" pattern the 2026-06-14 expert review already flagged).

Mechanical partition (as the current labels stand):

| Bucket | Count | Notes |
|---|---|---|
| `bug`/`sentry` (loop-actionable) | 23 | **overcounts** — includes review + release-health (see A) |
| feature-request / enhancement | 2 | #120 (es ★5 feature ask), #104 |
| posthog+investigate (loop skips) | 2 | #109, #112 |
| already drafted (awaiting merge) | 0 | loop hasn't run for real yet |
| other | 44 | **hides 20 native Play crashes** (see A) |

### A. Taxonomy gaps to fix (independent of VPS)
1. **Play Crash/ANR issues are NOT labelled `bug`** (#201, #215, #216, #230, #231, #233, #242,
   #85, #94, #95, #125, #74 …). They carry `crash`/`anr`/`play-store` but not `bug` → the loop
   *ignores the most severe class* and a naive digest buries them in "other."
   → Either have `play-vitals-triage.mjs` add `bug`, OR treat `crash`/`anr` as actionable +
   give the digest a dedicated "💥 Native crashes/ANR" section.
2. **`[Play ★N]` reviews + `[Release health]` issues ARE labelled `bug`** (#100, #108, #113,
   #196, #206, #219, #195 …) → the loop would treat un-fixable signals as actionable (a 1-star
   "won't open" review has no stack; release-health is a promote-gate, not a code bug) and waste
   a draft. → Exclude `user-review` and `release-health` from the loop's actionable filter; give
   them their own digest sections ("⭐ Store reviews", "📉 Release health").
3. **Bug-shaped TestFlight feedback labelled `feedback` not `bug`** (#110, #115) gets buried.
   The §3 categorizer fix helps *new* ones; existing ones need a one-time relabel.
4. **`incident:*` umbrellas** should be their own digest section ("🚨 Active incidents"),
   not "other."

The digest partition (§4) and the loop's actionable definition both need these corrections to
be trustworthy. **Whoever rebuilds this on a VPS should encode the corrected taxonomy**, not
the naive bug/sentry split.

### B. A full LIVE run was NOT performed
The dry run is enumeration only. A first live run (drafting real DRAFT PRs) should be done
attended once, to (a) confirm the device-smoke path, (b) confirm worktree locations vs the
`Edit/Write` scope, (c) catch any `Bash(...)` command the allowlist would deny if you switch
to command-scoping.

---

## 6. VPS migration — recommendations for the spike

### Why move the loop to a VPS
The **only** structural weakness is that Half B is a local scheduled task that fires only when
the desktop app is open + online. A VPS runs it **deterministically daily** regardless of the
laptop. (Half A is already serverless — leave it on GitHub Actions; no reason to move it.)

### The one hard blocker: the Pixel-3 release device-smoke
Step 3 builds a **release APK** (`android-archive.sh --apk` arm64) and runs
`android-device-smoke.sh` on a **physical Pixel 3**. A VPS has no device and Android release
builds need the SDK/NDK + signing keystore + lots of RAM/CPU/disk. Options, ranked:

1. **Drop the device-smoke on the VPS variant (recommended).** The loop's PRs are *already*
   DRAFT + carry a "⚠️ Device verification still needed" checklist, and a human device-checks
   before merge (hard-rule #5/#15 — one-device smoke is necessary, not sufficient). So the
   smoke is belt-and-suspenders, not load-bearing. A VPS loop that runs `tsc`/`jest`/`eslint`/
   branding/url-leak gates + the two-stage review, then drafts the PR *without* the smoke, is
   still safe — the human gate is unchanged. **Bonus:** no release build on the VPS → no
   signing keystore needed → much smaller secret surface + smaller machine.
2. **VPS with KVM + Android emulator** for a functional launch smoke (does it boot / catalog
   loads). Needs nested-virt (many cheap VPS lack KVM — verify before buying). An emulator is a
   valid *functional* signal per hard-rule #5, but NOT a responsiveness/OEM signal — so it adds
   a launch check, not a real-device check.
3. **Hybrid:** VPS builds + drafts; an always-on home mini-PC with the Pixel 3 runs a nightly
   smoke that *comments on the open draft PRs*. Most faithful, most moving parts.

Recommendation: **Option 1** for the spike — it's the cleanest and removes the most infra.

### Containerization answers "don't make permissions so broad"
On a VPS, run the loop inside a **dedicated container/user** whose filesystem holds only the
repo + toolchain. Then broad `Bash` is fine **because the blast radius IS the container** —
this is a stronger, simpler isolation than permission path-rules. Snapshot/destroy per run for
hermetic builds. (The publish-guard hook ships in-repo, so it still applies; wire the same
`.claude/settings.json` in the container.)

### Secrets surface
- Needed regardless: a **GitHub token** (fine-grained PAT, Contents RW + Pull requests RW —
  note this overlaps with the still-owed `UPSTREAM_SYNC_PAT`, TECH_DEBT #121), and
  **Claude auth** for headless (an `ANTHROPIC_API_KEY`, or Claude Code subscription auth that
  works headless).
- Needed ONLY if doing release builds on the VPS (Option 2/3): the **Android signing keystore**
  + `.env.local` build vars. Option 1 avoids these entirely.
- The diagnostics secrets (Sentry/PostHog/Play SA/ASC) stay in GitHub Actions — the VPS loop
  doesn't need them (it reads already-filed issues via `gh`).
- Store in the VPS secrets manager / systemd `EnvironmentFile` with 600 perms; never in the repo.

### Delivery without a desktop
Replace `PushNotification` with: the **pinned digest issue** (works anywhere) + an optional
**webhook POST** (Telegram bot / Slack incoming webhook / email) from `triage-digest.mjs`
keyed on a `DIGEST_WEBHOOK_URL` env var. Make the generator delivery-agnostic so the same code
runs locally (push) and on the VPS (webhook).

### Sizing (Option 1, no release build)
Small box is enough: 2 vCPU / 4 GB / 20 GB for `node` + `gh` + Claude headless + git worktrees.
Option 2 (emulator) or 3 (release build) needs 8 GB+ and KVM.

### Scheduling on a VPS
`systemd` timer or cron firing the headless Claude run daily after Half A. Keep the Step 0
connectivity guard (still cheap insurance). Add run logging + a dead-man's-switch alert (if the
loop hasn't produced a digest in N days, ping the webhook) — the laptop version silently skips
offline days; a VPS should *notice* when it stops.

### Risks / open questions for the spike
- Claude Code **headless auth** longevity (API key vs subscription token refresh on a server).
- Whether the harness's worktree isolation behaves the same headless (verify `git worktree`
  locations vs the `Edit/Write` scope — or moot inside a container with broad perms).
- The two-stage review (implementer + reviewer subagents) cost/latency unattended.
- Cost of API-key usage for daily multi-subagent runs vs the value (draft PRs a human still
  merges).
- Keeping the VPS toolchain (Node/SDK) in sync with the repo's expectations.

---

## 7. Concrete next steps

**Independent of the VPS decision (do anytime):**
- [ ] Fix the taxonomy gaps (§5.A) — relabel native crashes as actionable-or-distinct; exclude
      reviews/release-health from the loop's actionable filter; one-time relabel #110/#115.
- [ ] Apply the §3 categorizer fix + §4 digest (one PR to `qariah-main`, tooling-only).
- [ ] Do one **attended live run** of the loop to validate device-smoke + worktree paths +
      any denied `Bash` command.

**The VPS spike (separate session):**
- [ ] Decide device-smoke posture (recommend Option 1: drop it on the VPS variant).
- [ ] Stand up a container on a small VPS; wire `.claude/settings.json` (perms + hook) +
      headless Claude auth + a GitHub PAT.
- [ ] Make `triage-digest.mjs` delivery-agnostic (`DIGEST_WEBHOOK_URL`).
- [ ] systemd timer + run logging + dead-man's-switch.
- [ ] Disable the local `qariah-daily-triage-fix-loop` scheduled task once the VPS variant is
      proven (don't run both — they'd double-draft).

---

_This file is a working artifact for the VPS spike. The ready-to-apply code changes (categorizer,
`scripts/triage-digest.mjs`, skill Step 4) were drafted in the investigating session and are not
yet committed; they are tooling-only and can land independently of the VPS work._
