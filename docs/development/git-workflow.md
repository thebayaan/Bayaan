# Git Workflow Guidelines for Bayaan

This document outlines the Git branching strategy and pull request workflow for `thebayaan/Bayaan`.

## Table of Contents

1. [Branching Strategy Overview](#branching-strategy-overview)
2. [Branch Types](#branch-types)
3. [Naming Conventions](#naming-conventions)
4. [Common Workflows](#common-workflows)
5. [Commit Message Guidelines](#commit-message-guidelines)
6. [Code Review Process](#code-review-process)
7. [Handling Merge Conflicts](#handling-merge-conflicts)
8. [Tagging and Releases](#tagging-and-releases)

---

## Branching Strategy Overview

Bayaan uses **trunk-based development** on a single long-lived branch: **`main`**.

- Every feature, bug fix, refactor, and documentation PR branches off `main` and merges directly back into `main`.
- `main` is protected, always kept buildable and green, and serves as the single source of truth for both the root React Native app and `native/` (Rust + Swift + Kotlin).
- App Store / Google Play releases are cut via **annotated semantic version tags** (`vX.Y.Z`) on `main` — or, when freezing a submission while `main` keeps moving, via a short-lived `release/X.Y` branch.

*(There is no permanent `develop` branch.)*

---

## Branch Types

### Long-lived Branch

#### `main`
- Single source of truth and default branch on GitHub
- Protected: requires pull requests, passing required status checks (`Prettier, ESLint, TypeScript`), review approval, and resolved review conversations
- Force-pushes and branch deletion disabled

### Short-lived Branches

All work branches are created from `main`, merged via PR back into `main`, and deleted after merge:

- **Feature branches (`feat/*` or `feature/*`)**: New capabilities and enhancements
- **Fix branches (`fix/*`)**: Bug fixes and regressions
- **Chore / Docs / RFC branches (`chore/*`, `docs/*`, `rfc/*`)**: Tooling, CI, documentation, and architectural RFCs
- **Hotfix branches (`hotfix/*`)**: Urgent production fixes (merged into `main` and cherry-picked onto an active `release/X.Y` branch if one is frozen for store review)
- **Release branches (`release/X.Y`, optional)**: Short-lived stabilization branch cut from `main` only when freezing a store submission while unrelated work continues on `main`

---

## Naming Conventions

Use lowercase kebab-case for branch names:

- `feat/description` or `feature/description` — e.g. `feat/native-word-study`
- `fix/description` — e.g. `fix/native-mushaf-qcf-basmalah`
- `chore/description` — e.g. `chore/update-uniffi-bindings`
- `docs/description` — e.g. `docs/update-architecture`
- `rfc/NNN-short-title` — e.g. `rfc/029-ayah-side-panel`
- `hotfix/description` — e.g. `hotfix/android-signing`
- `release/X.Y` — e.g. `release/4.0`

---

## Common Workflows

### Starting a Feature or Fix

```bash
git checkout main
git pull origin main
git checkout -b fix/your-issue-name

# Make changes, verify locally, commit, and push
git add <files>
git commit -m "fix(native): describe what and why"
git push -u origin fix/your-issue-name
```

Open a PR targeting `main`.

### Updating Your Branch Before Merge

```bash
git fetch origin
git checkout fix/your-issue-name
git rebase origin/main
git push --force-with-lease origin fix/your-issue-name
```

*(Or merge `origin/main` into your branch if sharing the branch with others.)*

### Cutting a Release

When releasing directly from `main`:

```bash
git checkout main
git pull origin main
git tag -a v4.0.0 -m "Release v4.0.0"
git push origin v4.0.0
```

When freezing a release while `main` continues moving:

```bash
git checkout main
git pull origin main
git checkout -b release/4.0
git push -u origin release/4.0

# Land release-blocking fixes on main first, then cherry-pick onto release/4.0:
git checkout release/4.0
git cherry-pick <commit-sha>
git tag -a v4.0.0 -m "Release v4.0.0"
git push origin release/4.0 v4.0.0
```

---

## Commit Message Guidelines

Use [Conventional Commits](https://www.conventionalcommits.org/):

```text
feat(native/ios): add swipe gesture in Mushaf spread view
fix(native/rust): guard continuation ayah at surah boundary
chore: update GitHub Actions triggers for main trunk
docs: update architecture overview for 9-crate Rust core
```

Guidelines:
1. Use the imperative mood in the subject line (`add`, `fix`, `update` — not `added` or `fixes`).
2. Keep the subject concise (~72 characters max).
3. Explain **what and why** in the body when the change is non-trivial.
4. Do not include AI tool names or attributions in commit messages.

---

## Code Review Process

1. Open a Pull Request targeting `main` using the repository PR template.
2. Ensure required checks pass:
   - React Native changes: Prettier, ESLint, TypeScript (`npx tsc --noEmit`), Jest
   - `native/` changes: `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo test --workspace`, `./scripts/build-uniffi.sh --check`, and iOS/Android test suites
3. Address and resolve all review conversations before merging.
4. Keep PRs focused — one bug fix or logical feature per PR.

---

## Handling Merge Conflicts

1. Pull or rebase against `origin/main` regularly to keep branches small and fresh.
2. When conflicts happen, inspect both sides before resolving — never blindly accept one side without verifying surrounding behavior.
3. Re-run formatting, compilation, and affected tests after resolving conflicts.

---

## Tagging and Releases

Bayaan uses Semantic Versioning (`vMAJOR.MINOR.PATCH`):

- **MAJOR**: Architectural milestones or breaking user-facing transitions
- **MINOR**: Backwards-compatible features
- **PATCH**: Backwards-compatible bug fixes and hotfixes

See [version-management.md](../deployment/version-management.md) for how Git tags and commit counts feed build metadata.
