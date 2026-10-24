# Divergence audit brief (shared by all phase-1 agents)

`$SP` was the session scratch folder. The reports now live in `planning/divergence-audit-2026-10-24/`.

## Goal

An exhaustive audit of Qariah v2's divergence from upstream Bayaan, for two outcomes:

1. **UPSTREAM.** Find what Qariah should send to `thebayaan/Bayaan`. Priority: bug fixes in inherited
   code that would help Bayaan users. Second: seams (multi-tenant config) that would turn a Qariah
   in-place override into a config value.
2. **SIMPLIFY DOWNSTREAM.** Find what Qariah should revert toward upstream, delete, or move out of
   inherited files, so that the fork carries less.

An adversarial reviewer whose goal is MINIMUM divergence reads your output later. Give evidence, not
opinion. A weak "keep" verdict will be challenged.

## Repo facts

- Worktree: `/Users/omarzarka/claude/qariah-v2/.claude/worktrees/repo-audit-cleanup-83b6b0`.
  HEAD = `qariah-main` `11f77f38`. Run commands from this directory. Use `git -C <dir>` if you need another dir. Do not `cd`.
- `upstream/develop` = `5a813e23` (2026-10-19) = the merge base. Qariah has absorbed all of
  upstream (0 commits behind). So `git diff upstream/develop HEAD -- <path>` is exactly Qariah's divergence.
- Upstream code: `git show upstream/develop:<path>`. Qariah history of a file:
  `git log --oneline upstream/develop..HEAD -- <path>`. For one hunk: `git log -L <start>,<end>:<path>`.
- Fork model: read CLAUDE.md "What this repo is" and hard rules #1–#4 (it is in your context).
  Existing seams include: `config/branding.js` (+ `branding.d.ts`), `config/featureFlags.ts`,
  `CatalogProvider`, `homeRowConfig`, `listenTabTopComponent`, `timestampLocalProvider`,
  `initialPlayerVerseKey`, `continueReadingHistorySize`, `catalogVersionEndpoint`,
  `communityReflectionsProvider`, the i18n `qariah` namespace + `i18n/overrides/`, and the boot hooks in `services/appBoot.ts`.
- File lists: `$SP/lists/<area>.txt` (format `status<TAB>path`). M = an upstream file that Qariah
  modified. A = a file that only Qariah has. D = deleted. R = renamed. The full list is `$SP/lists/all-name-status.tsv`.
- Upstream PRs:
  - `$SP/lists/upstream-open-prs.txt` — every open upstream PR. Osman's in-flight work can overlap or conflict with a proposal.
  - `$SP/lists/upstream-qariah-prs-all.txt` — every PR that Qariah sent upstream, with its state.
  - Open Qariah PRs upstream now: #380 (persist hydration guard), #362 (QF BFF base URL, approved),
    #363 (RFC-022 doc), #317 (RFC-020 search, no activity since 2026-07-23).
    Upstream merged Qariah #314, #315, #316 on 2026-10-05.
- Do NOT read `DIVERGENCE_LEDGER.md`, `planning/divergence-audit-*.md` or
  `planning/simplify-divergence-review-*.md` (exception: the ledger agent). Your verdicts must not
  anchor on old verdicts. You MAY read `TECH_DEBT.md`, commit messages, PR bodies
  (`gh pr view -R omar-zarka/qariah-v2 <n>`), retros and handoffs for the reason behind a change.

## Read-only rules

- Do not edit, create or delete any file in the repo.
- Do not run a git command that writes (no commit, checkout, switch, stash, merge, reset, worktree add, fetch).
- Do not post, comment or change anything on GitHub. `gh` read calls are fine.
- Do not run builds, `npm install`, Jest, or device commands.
- Write only your output file `$SP/out/<area>.md`. Never write to `/tmp`.

## Method

Cover EVERY M, D and R file in your list (no samples). Also cover each A file that lives in an
upstream-structured directory (`components/`, `services/`, `app/`, `store/`, `hooks/`, `utils/`,
`data/`), or that looks like a fix or infrastructure, not a Qariah product feature.

1. Read the diff hunk by hunk. Group the hunks by intent. One file can hold several intents.
2. Give each intent exactly one class:
   - **GENERIC-FIX** — fixes a bug, crash, race, accessibility gap, performance problem or test-infra
     defect that upstream code also has. Upstream it as a fix.
   - **SEAM-CANDIDATE** — Qariah overrides upstream behavior in place, and a small multi-tenant config
     in upstream (branding field, flag, provider, hook) would turn the override into a config value.
   - **SEAM-CONSUMER** — Qariah only consumes an existing upstream seam. Keep.
   - **QARIAH-ONLY** — Qariah product, brand or infrastructure (auth, QF sync, catalog, notifications,
     telemetry) with no value for Bayaan. Keep, but check whether it could move out of the inherited
     file into a Qariah-only module behind a hook (that is a simplification: class MOVE-OUT).
   - **REVERT** — drift with no current purpose: format-only, lint-only, dead code, a workaround that
     upstream already fixed, a flag or field that nothing reads, a leftover from an old merge.
   - **ADOPT-UPSTREAM** — Qariah has its own version of something that upstream now provides (or has
     in an open PR). Qariah should drop its version and use upstream's.
3. For each GENERIC-FIX, prove that upstream still has the bug. Read upstream's current code at the
   same place, and say why it is still broken. If upstream fixed it in another way, name the commit and
   reclassify as REVERT or ADOPT-UPSTREAM. Give:
   - the Qariah commit(s), PR(s), TECH_DEBT and issue ids;
   - the tests that would travel with it;
   - whether it depends on Qariah-only code, and how to cut that dependency;
   - the approximate diff size;
   - the impact for Bayaan users, in one sentence;
   - any overlap with an open upstream PR.
4. For each SEAM-CANDIDATE, propose the seam shape (name, type, and a default that keeps Bayaan's
   current behavior), and count the lines of inherited-file divergence it would retire.
5. For each REVERT or ADOPT-UPSTREAM, say what to do and the risk (the behavior Qariah would lose, if any).
6. For each QARIAH-ONLY intent inside an inherited file, count its lines, and say whether a hook or seam could pull it out.
7. For each M file, record the diverged lines (`git diff --numstat upstream/develop HEAD -- <file>`).

## Output file `$SP/out/<area>.md`

- **Header:** area, number of files covered, total diverged lines in M files.
- **A. Upstream candidates** (table): id (`<AREA>-U1`…), class, title, files, Qariah commits/PRs,
  proof that upstream is still broken (one line), impact for Bayaan, size, dependencies on Qariah code,
  confidence (high / med / low).
- **B. Simplify downstream** (table): id (`<AREA>-S1`…), class (REVERT / ADOPT-UPSTREAM / MOVE-OUT),
  what to do, files, lines retired, risk, confidence.
- **C. Keep (justified):** a short list of QARIAH-ONLY and SEAM-CONSUMER intents, with a one-line reason each.
- **D. Coverage:** every M, D and R file in your list, with its class(es). No file may be missing.
- **E. Notes for the adversarial reviewer:** what you were unsure of, and each "keep" verdict that is weak.

Write short, plain sentences. Use the active voice.

## Return message to the orchestrator

250 words or fewer: the count for each class, the top 5 upstream candidates and the top 5
simplifications by value, and the output path. Do not paste the full report.
