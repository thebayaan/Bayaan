# Qariah Collaboration Playbook

Practical guide for inviting collaborators to Qariah and fulfilling the AGPL v3 open-source obligations inherited from upstream Bayaan.

This document is workspace-only — it does NOT ship in the public OSS tree (stripped by `scripts/publish-to-public.sh`). The companion file `CONTRIBUTING-QARIAH.md` is the public-facing "how do I contribute" guide that ships.

---

## The two-repo model

| Repo | Purpose | Audience | Visibility |
|---|---|---|---|
| `omar-zarka/qariah-v2` | **Active workspace.** Day-to-day development, full strategy context (CLAUDE.md, planning/, retros, ledger, .claude/ skills). | You + trusted core collaborators. | Private. Stays private indefinitely. |
| `Qariah/mobile-app` | **AGPL-compliant OSS tree.** Clean source only — strategy docs stripped. Published from the workspace by `scripts/publish-to-public.sh`: one snapshot commit for each publish, as a fast-forward (never a force-push). `main` holds `qariah-main`; a `release/*` or `hotfix/*` branch holds a production line. | Eventually: anyone. Today: private during readiness prep. | Private now → public when you're ready. |
| `Qariah/Qariah-mobile-app` | (Archived) Legacy 2021 Flutter app. Unrelated to v2. | Historical. | Archived. |

**Future option (deferred per your direction):** when you want to consolidate everything in the `Qariah` org, create `Qariah/mobile-app-workspace` and mirror-migrate `omar-zarka/qariah-v2` into it. That's a one-shot move; no need to do it now.

**Flow at every release:**

```
omar-zarka/qariah-v2  ─┐
  (workspace, dev)     │
                       │  scripts/publish-to-public.sh
                       │  (strip strategy paths, fast-forward snapshot)
                       ▼
              Qariah/mobile-app
              (OSS clean tree)
```

You commit/push to `omar-zarka/qariah-v2` exactly as you do today. At each release (tied to `qariah-post-sprint`), the publish script rebuilds `Qariah/mobile-app` from the workspace.

---

## Collaborator roles

### Read-only on `omar-zarka/qariah-v2` (workspace)

For: designers, reciters who want to see release status, advisors, anyone you want to give the full picture without giving them push access.

What they see: everything. Full CLAUDE.md, every retro, every handoff, full divergence ledger, all the sharp edges you've documented.

**Risk profile (already audited):**
- ✅ Secret scan clean across all history. Real prod secrets live in `.env.local` (gitignored, never committed).
- ⚠️ Strategic content visible — invite only people you're comfortable with seeing your playbook and mistakes.
- ⚠️ Brand assets visible — invite only people you'd trust not to redistribute the Qariah logo independently.

### Read-only on `Qariah/mobile-app` (OSS tree)

For: anyone evaluating the codebase before contributing, journalists, academic researchers, or people you want to share the code with but not the strategy.

What they see: source only — no planning docs, no retros, no ledger. Exactly what'll be in the public tree once you flip visibility.

**Risk profile:** the same content that's about to be public. Inviting Read here is essentially a preview of public visibility. Use this to vet external interest before flipping.

### Write on `omar-zarka/qariah-v2`

For: an engineer you want to ship a feature with you.

What they additionally get:
- Push to branches (cannot push to `qariah-main` if branch protection is on — see below)
- Open PRs directly without forking
- Trigger Actions / CI (when not billing-blocked)
- Be auto-CODEOWNERS-requested on PRs touching specific paths

Pair this with `.github/CODEOWNERS` so PRs to `services/auth/`, `services/userState/`, `config/branding.*` auto-request your review.

**Never grant Write on `Qariah/mobile-app`.** Each publish replaces its whole tree, so the next publish undoes any commit made there. Collaborators commit on the workspace, the OSS tree follows.

### Admin

Don't grant this except to a sustained co-owner. Admin can change visibility, transfer the repo, delete branches. One-way trust handoff.

---

## Branch protection posture

`omar-zarka/qariah-v2` needs branch protection on `qariah-main` once you have collaborators with Write. See `TECH_DEBT #93` from Sprint 26 — branch protection via `gh api` requires **GitHub Pro on private repos** ($4/mo personal).

Two paths:
- **Upgrade to GitHub Pro** → run `scripts/configure-branch-protection.sh` (Sprint-26 deliverable already in repo) → automated rule (1 approval, status checks, no force-push, no deletion).
- **Defer until you have Write collaborators.** As long as it's just you, branch protection is soft (you don't force-push to `qariah-main` by hard-rule #6).

`Qariah/mobile-app` doesn't need branch protection — nothing commits there directly, it's always rebuilt from the workspace.

---

## CI billing posture (carry-over from Sprint 26)

GitHub Actions is currently **billing-blocked at the `omar-zarka` org level**: every Action run returns FAILURE conclusion with "log not found" because the runner never starts. This is why Sprint 27's PR #45 merged via `gh pr merge --admin` with manual code-review stand-in.

`Qariah/mobile-app` has separate billing under the `Qariah` org — check at https://github.com/organizations/Qariah/settings/billing before relying on Actions there.

Until billing is resolved on `omar-zarka`: rely on local `feature-dev:code-reviewer` agent + manual `npx tsc --noEmit` + branding-conformance grep as the Sprint 26 stand-in pattern. The pattern documented in CLAUDE.md still applies.

---

## DCO (Developer Certificate of Origin) — required once `Qariah/mobile-app` goes public

When external contributors send PRs, require **DCO sign-off** on every commit. Lighter than a CLA:

1. Add `DCO.txt` to repo root with the Linux Kernel's DCO text (1.1, 121 words — copy from `kernel.org/doc/Documentation/dco.txt`).
2. Add `.github/workflows/dco-check.yml` (use `tim-actions/dco-check@v1.x`) — checks every PR's commits for `Signed-off-by:` trailer.
3. Update `CONTRIBUTING-QARIAH.md` to call out the `git commit -s` requirement.

Local convenience: `git config --global format.signoff true` adds the trailer automatically.

DCO covers the "I have the right to contribute this" question. **Do NOT escalate to a CLA** unless you have specific dual-licensing plans. AGPL contributors don't sign CLAs.

---

## External contribution flow (post public-flip)

Because each publish replaces the whole OSS tree, external contributors **cannot directly PR against `Qariah/mobile-app`** — the next release would undo their commits. Two viable patterns:

1. **Accept PRs on `Qariah/mobile-app`, manually port to workspace.** External contributor opens PR. You review on `Qariah/mobile-app`. When merging, you cherry-pick or hand-port the change into `omar-zarka/qariah-v2`, commit, then next publish carries it forward (and rewrites the OSS-tree commit SHA — explain this in CONTRIBUTING-QARIAH.md so contributors don't get confused when "their" commit doesn't appear).
2. **Direct contributors to upstream Bayaan.** Most multi-tenant-friendly changes belong in Bayaan anyway (you already use the `XF-NNN` upstream RFC track). For Qariah-only changes, route external contributors through (1).

Pattern (1) loses commit attribution unless you also add `Co-Authored-By:` to the workspace commit. This is the cost of the strip-and-republish model; it's what makes the privacy work.

If contribution volume picks up materially, revisit by inverting the model: make `Qariah/mobile-app` the primary, and instead store strategy docs in a separate private `Qariah/mobile-app-workspace`. That's the future-state your direction allows for.

---

## What gets stripped at publish (reference)

`scripts/publish-to-public.sh` strips these workspace-only paths via `git filter-repo --invert-paths`:

```
planning/                       # sprint plans, retros, handoffs, ADRs
.claude/                        # sprint skills, scheduled tasks, agent config
.planning/                      # older planning artifacts
CLAUDE.md                       # operational doc + standing rules
HANDOFF.md                      # current sprint handoff
DIVERGENCE_LEDGER.md            # fork debt ledger
TECH_DEBT.md                    # tech debt register
CONTRIBUTING-CLAUDE-CLOUD.md    # Claude Cloud contributor operating manual
COLLABORATORS.md                # this file
.env.local.pre-promote.bak      # accidental tracking guard
.cursorignore                   # personal IDE config
.vscode/                        # personal IDE config
```

This is the *entire* "private" surface. Everything else ships in the OSS tree.

---

## What's NOT in this playbook (deferred decisions)

- **Public-facing issue triage cadence.** Once `Qariah/mobile-app` is public and external issues land, decide a triage rhythm (weekly? daily?). Defer until first external issue.
- **Release announcements.** Public releases probably want a CHANGELOG.md auto-generated from commits. Defer until v3.2.0 cycle.
- **Reciter content licensing.** Initial `DATA-LICENSE.md` shipped (default-restrictive terms covering catalog, photos, audio, biographies, honor designations). Pre-public-flip checklist item: walk through the file and confirm the asset-specific terms section reflects actual current reciter arrangements (today it points back to default terms with a note that per-reciter specifics will be added as documented).
- **AGPL §13 (network use) for the ops console.** Confirmed during this session: ops console + snapshot Worker contain zero Bayaan-derived code (only `aws4fetch` import). §13 does not trigger. Re-verify if you ever embed Bayaan code in a Worker.
- **Workspace consolidation into `Qariah` org.** Per your direction, deferred — when you want to move, the target name is `Qariah/mobile-app-workspace` and the action is a mirror-clone + push (a one-off script can be added then).

---

## Standing rules introduced by this playbook

1. **Default to invite Read, escalate to Write only when there's a specific feature collaboration.** Read can become Write in one click; Write→Read demotion sends a clearer "lost trust" signal than never having granted Write.
2. **Never invite Admin on either repo to anyone you haven't already shipped 3+ sprints with as Write.** Admin can transfer the repo out from under you.
3. **Never push directly to `Qariah/mobile-app`.** The next `publish-to-public.sh` run replaces the whole tree, so it undoes any commit made there.
4. **Run `gitleaks detect --log-opts="--all"` before flipping `Qariah/mobile-app` visibility.** Don't trust the prior scan once new commits land; secrets can sneak in via merge.
5. **Tie `publish-to-public.sh` to the `qariah-post-sprint` skill's close-out step** so the OSS tree never drifts more than one sprint behind the workspace. (Done 2026-10-21: `qariah-post-sprint` → "After GATE 2" runs it at each public-beta or production release, for `qariah-main` and for each production line.)
