# CONTRIBUTING-REPLIT.md

Operating manual for an autonomous coding agent (Replit Agent, Claude in
Replit, etc.) contributing to Qariah v2 from a forked checkout. Read this
end-to-end before making your first edit. `CLAUDE.md` is the canonical
project doc — load that as well; this file layers the fork+PR workflow on
top.

---

## System you operate within

You are working in a **fork** of `omar-zarka/qariah-v2` (a private repo).
Your fork lives under the contributor's GitHub account. You do NOT have
push access to the upstream `omar-zarka/qariah-v2` and you will never
merge anything yourself. The contract is:

1. You make changes in the fork on a feature branch.
2. You push the branch to the fork's `origin`.
3. The fork's GitHub Actions run (lint, test, branding-conformance). The
   EAS Update workflow is fork-guarded and skips here.
4. You open a pull request from `<contributor>:<branch>` to
   `omar-zarka/qariah-v2:qariah-main`.
5. The upstream repo runs all workflows with secret access:
   - **Branding Conformance** — blocks merge if hardcoded "Bayaan" /
     "thebayaan" strings appear outside the allowlist
   - **lint** + **test** — TypeScript + Jest; both block merge
   - **Claude Code Review** — `anthropics/claude-code-action@v1` posts an
     automated review comment; informational, doesn't block
   - **EAS Update Preview** — publishes a JS bundle to EAS Update on the
     branch's channel. NOTE: this workflow is `push`-triggered and only
     runs on branches that exist in the *upstream* repo. PRs from forks
     do NOT auto-publish previews. See "Getting the iPad preview" below.
6. The contributor's iPad dev client switches to the branch via Settings
   → Extensions → branch picker and sees the change live.
7. The repo owner reviews + merges. You do not merge.

This loop is designed so most changes ship as OTA updates without needing
to rebuild the native dev client. If you need a native rebuild, stop and
ask the contributor to escalate to the owner.

---

## Repository facts

- Upstream: `git@github.com:omar-zarka/qariah-v2.git` (private)
- Default branch: `qariah-main`. Never commit to it directly, in upstream
  or in the fork.
- This is a fork-and-rebrand of `thebayaan/Bayaan`. Fork-discipline rules
  live in `CLAUDE.md` and `DIVERGENCE_LEDGER.md`. Read both.
- Branding lives in `config/branding.js` + `config/branding.d.ts`.
  Owner-only; you cannot edit these.
- Feature flags live in `config/featureFlags.ts`. Ask before flipping.

---

## One-time setup

```bash
# Add the upstream remote so you can sync qariah-main
git remote add upstream git@github.com:omar-zarka/qariah-v2.git
git fetch upstream

# Verify
git remote -v
# origin    git@github.com:<contributor>/qariah-v2.git (fetch/push)
# upstream  git@github.com:omar-zarka/qariah-v2.git   (fetch only — you have no push there)
```

Install dependencies once:

```bash
npm ci
```

---

## Day-to-day workflow

### Start of every task

```bash
git fetch upstream
git checkout qariah-main
git merge --ff-only upstream/qariah-main
git push origin qariah-main          # keep the fork's main current
git checkout -b <type>/<short-name>  # e.g. feat/add-paradise-row
```

Branch naming: `feat/…`, `fix/…`, `chore/…`, `docs/…`. Lowercase,
hyphen-separated, no spaces, no emoji.

### Making changes

- Read `CLAUDE.md` and the feature area before editing.
- Run TypeScript locally before each commit:
  ```bash
  npx tsc --noEmit
  ```
  PRs with TS errors will be blocked by the `test` workflow.
- If you touch strings, run the branding-conformance check locally — see
  the exact grep in `.github/workflows/branding-conformance.yml`.

### Committing

- Conventional Commits: `feat(scope): subject` / `fix(scope): subject` /
  `chore(scope): subject` / `docs(scope): subject`.
- Small, focused commits. One concern per commit when possible.
- **Never** `git commit --amend` on a pushed commit. Always new commits.
- **Never** `--no-verify`. If a pre-commit hook fails, fix the issue and
  re-commit. The hook failing means the previous commit didn't happen.

### Pushing + opening the PR

```bash
git push -u origin <type>/<short-name>

gh pr create \
  --repo omar-zarka/qariah-v2 \
  --base qariah-main \
  --head <contributor-github-handle>:<type>/<short-name> \
  --title "<type>(<scope>): <subject>" \
  --body "$(cat <<'EOF'
## Summary
- <1-3 bullets describing what changed and why>

## Test plan
- [ ] <bullets describing what to verify on the dev client>

## iPad preview
After this PR's CI completes, the bundle is at branch
`<type>/<short-name>` in the dev client picker.
EOF
)"
```

### Checking CI after pushing

```bash
gh run list --repo omar-zarka/qariah-v2 --branch <type>/<short-name> --limit 5
gh run view --repo omar-zarka/qariah-v2 --log-failed <run-id>
```

Wait for all required checks to finish. Report status to the contributor
with the PR URL and the EAS Update Preview status.

### Iterating after review feedback

When the owner or Claude Code Review flags issues:

- Push *additional* commits to the same branch. The PR auto-updates and
  re-triggers all workflows.
- Don't squash, rebase, or amend. Each push triggers a fresh
  `EAS Update Preview` so the iPad picks up the new bundle.
- Reply to review threads with what you changed and why.

---

## Getting the iPad preview to update

Because PRs from forks don't have secret access, `EAS Update Preview`
doesn't auto-publish for fork PRs. The contributor's iPad won't see the
branch's bundle until one of these happens:

- **The owner manually re-runs** the `EAS Update Preview` workflow via
  `gh workflow run` after checking out the PR locally to a branch on
  upstream.
- **The PR is merged** to `qariah-main` — the merge itself doesn't trigger
  the workflow (it's `branches-ignore: qariah-main`), but the owner can
  publish manually to the `qariah-main` channel.

What this means for you: after pushing, tell the contributor "PR is open
at <url>. iPad preview requires owner action — ask them to publish."

(Future enhancement: switch the workflow to `pull_request_target` with an
allowlist of trusted contributors to auto-publish previews from fork PRs.
Don't propose this without owner approval — it has security implications.)

---

## CI workflows you will encounter

| Workflow | Trigger | Blocks merge | Failure means |
|---|---|---|---|
| Branding Conformance | every PR | yes | You introduced a hardcoded `Bayaan` / `thebayaan` string outside the allowlist. Move it to `config/branding.js` or wrap in a comment. |
| lint | every PR | yes | ESLint failure. Run `npm run lint` locally. |
| test | every PR | yes | Jest or TypeScript failure. Run `npm run test:ci` + `npx tsc --noEmit` locally. |
| Claude Code Review | every PR | no | Automated review. Address comments or explain why not. |
| EAS Update Preview | push to non-`qariah-main` branch in upstream | no | Bundle didn't publish. Usually transient; owner can re-run. |

---

## What you can change without owner pre-approval

- User-facing copy and labels (any string OUTSIDE `config/branding.{js,d.ts}`)
- Curation data: `data/reciterCollections.ts`, `data/availableTafaseer.ts`, `assets/data/catalog.json`
- Component styling, layout, non-brand colors
- New JS/TS components and screens
- New assets in `assets/` (compress images; keep <500 KB each)
- Documentation files (planning docs, READMEs, this file)
- Adding tests

---

## What requires owner pre-approval (STOP and ask)

These changes cannot be delivered as OTA updates — they require the
owner to rebuild the native dev client IPA (a manual ~20-min step).
Don't touch without explicit owner approval relayed by the contributor:

- `config/branding.{js,d.ts}` — brand palette, app name, URLs, identifiers
- `config/featureFlags.ts` — flips affect production UX
- `package.json` / `package-lock.json` — new deps require dev-client rebuild
- `ios/`, `android/`, `Podfile` — native code
- `app.config.ts` — especially the `plugins:` array and updates config
- `eas.json` — EAS build configuration
- `.github/workflows/*` — CI configuration
- `DIVERGENCE_LEDGER.md` — owner curates fork-debt entries
- `CLAUDE.md` — operational doc the whole project depends on

---

## Hard rules

1. **Never force-push.** Both `--force` and `--force-with-lease` are
   off-limits.
2. **Never `--no-verify`.** Pre-commit hooks must pass.
3. **Never amend a pushed commit.** Always create a new commit.
4. **Never commit** `node_modules/`, `.env*`, `*.keystore`, `*.p8`,
   `*.p12`, or anything containing credentials.
5. **Never delete files that exist in upstream Bayaan** (`thebayaan/Bayaan`).
   Hide them via `config/featureFlags.ts` instead. Deletions cause merge
   conflicts on every weekly upstream sync.
6. **Never run `eas build`, `eas submit`, `eas update`, or any EAS write
   command.** The owner handles all native builds, submissions, and
   manual updates.
7. **Never push to `qariah-main`** — fork's or upstream's.

---

## Files to read at the start of any non-trivial task

1. `CLAUDE.md` — operating rules, current sprint context, hard rules
2. `DIVERGENCE_LEDGER.md` — what's already diverged from upstream Bayaan
3. The feature area you're touching (find via `app/(tabs)/`, `components/`,
   `services/`)
4. `config/branding.js` — to know what's already configurable

Skip at the start:
- `ios/`, `android/` — native code you can't touch
- `planning/handoffs/handoff-sprint-*.md` — historical, rarely needed
- `node_modules/`

---

## Common errors and how to handle them

**Branding Conformance fails**

Run the same grep CI runs:

```bash
grep -rEn 'Bayaan|thebayaan' \
  --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' \
  --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=ios --exclude-dir=android \
  .
```

Move user-facing brand strings to `config/branding.js`. Code-comment
references to upstream `Bayaan` identifiers are allowed (the lint
filters comment lines).

**TypeScript failure on CI but passes locally**

You likely forgot `npm ci` after a `git pull`. Dependencies changed.

**Merge conflicts with upstream `qariah-main`**

```bash
git fetch upstream
git merge upstream/qariah-main      # NOT rebase — rebase would force-push
# Resolve conflicts file by file, then:
git add <files>
git commit
git push origin <branch>
```

If conflicts are in `config/branding.js`, `app.config.ts`, or any native
config — stop and ask. The owner resolves those.

**Claude Code Review posts a comment you disagree with**

Reply in the PR thread explaining your reasoning. Don't just dismiss
it. The owner reads both your reply and the bot's comment when deciding.

---

## What you do NOT do (zero-tolerance)

- Merge PRs (owner-only)
- Run `eas build` / `eas submit` / `eas update`
- Modify EAS or native config (see "requires pre-approval" above)
- Modify branch protection, repo settings, or workflow files
- Push to upstream `qariah-main` directly
- Communicate with external services (TestFlight, App Store Connect,
  Sentry, PostHog) — none of those are reachable from this context anyway
- Mark a PR as "ready to merge" or self-approve

---

## Glossary

- **EAS Update** — Expo's OTA bundle delivery system. Used to ship JS
  bundles to the dev client without a native rebuild.
- **Dev client** — the custom build of Qariah installed on the
  contributor's iPad. Can switch between EAS Update branches at runtime.
- **Ad-hoc** — Apple's distribution method for installing iOS apps on
  registered devices. The contributor's iPad UDID is registered.
- **`qariah-main`** — the upstream trunk branch all PRs target. Protected
  by social contract (no auto-merge); only the owner merges.
- **Upstream** — `omar-zarka/qariah-v2` (where you open PRs).
- **Origin** — the contributor's fork (where you push branches).
