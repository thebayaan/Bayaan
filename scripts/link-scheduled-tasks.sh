#!/usr/bin/env bash
#
# Bring the machine-local Claude scheduled tasks under version control.
#
# THE PROBLEM THIS SOLVES
#   Scheduled tasks live in ~/.claude/scheduled-tasks/<name>/SKILL.md. That tree is
#   NOT a git repo, so a task file is invisible to review, invisible to CI, and
#   exists on exactly one machine. On 2026-08-18 that cost a day of wrong reports:
#   the daily loop's report format was corrected in the repo's skill, but a SECOND
#   copy of the superseded format sat in the scheduled-task file, unversioned, and
#   kept winning. Fixing one copy could never have held.
#
# WHAT IT DOES
#   Moves each Qariah task file into the repo at .claude/scheduled-tasks/<name>/,
#   then replaces the live path with a symlink pointing at the repo copy. The
#   runner keeps reading the same path; git becomes the source of truth; a drift
#   between the two becomes impossible rather than merely unlikely.
#
# USAGE
#   scripts/link-scheduled-tasks.sh            # migrate + link (idempotent)
#   scripts/link-scheduled-tasks.sh --check    # verify only; non-zero if drifted
#
# Re-run --check any time (e.g. from the daily loop) to prove no copy has drifted
# back to a regular file.

set -euo pipefail

REPO="$(git rev-parse --show-toplevel)"
LIVE_ROOT="$HOME/.claude/scheduled-tasks"

# WHERE THE TRACKED COPIES LIVE - and why it is NOT the main checkout.
#
#   Linking the live task files into ~/claude/qariah-v2 broke the daily loop on
#   2026-09-04. That checkout does not stay on qariah-main: it is routinely parked
#   on release/3.2.0-pre-sdk56, which carries no .claude/scheduled-tasks/ at all.
#   The symlinks went dangling, the scheduler could not read SKILL.md, and the run
#   was skipped with no error anyone saw. A scheduled task must not depend on which
#   branch a working tree happens to hold.
#
#   So the tracked copies live in a DETACHED worktree pinned to origin/qariah-main.
#   Detached on purpose: if it held the branch, the loop's own `git checkout
#   qariah-main` in the main checkout would fail.
#
#   Resolution order: environment override, then the documented default.
TASKS_TREE="${QARIAH_TASKS_TREE:-$HOME/claude/.qariah-tasks}"
REPO_ROOT="$TASKS_TREE/.claude/scheduled-tasks"

if [[ ! -d "$TASKS_TREE/.git" && ! -f "$TASKS_TREE/.git" ]]; then
  printf '\033[31m%s\033[0m\n' "  x  tasks worktree missing: $TASKS_TREE"
  echo "     Create it, then re-run:"
  echo "       git -C \"$REPO\" fetch origin"
  echo "       git -C \"$REPO\" worktree add --detach \"$TASKS_TREE\" origin/qariah-main"
  echo "     Do NOT fall back to the main checkout - that is what broke 2026-09-04."
  exit 1
fi
BACKUP="$HOME/.claude/scheduled-tasks-backup-$(date +%Y%m%d-%H%M%S)"

# Only tasks belonging to THIS project. Other tasks (backups, self-improvement)
# are not this repo's business and are deliberately left alone.
TASKS=(qariah-daily-triage-fix-loop qariah-biweekly-hygiene-sweep)

CHECK_ONLY=0
[[ "${1:-}" == "--check" ]] && CHECK_ONLY=1

green() { printf '\033[32m%s\033[0m\n' "$1"; }
red()   { printf '\033[31m%s\033[0m\n' "$1"; }
warn()  { printf '\033[33m%s\033[0m\n' "$1"; }

drift=0

# Pull the pinned worktree up to origin/qariah-main first. Without this, --check
# compares against a stale tree and can report drift that does not exist.
git -C "$TASKS_TREE" fetch origin --quiet 2>/dev/null || true
git -C "$TASKS_TREE" checkout --detach --quiet origin/qariah-main 2>/dev/null || true

for task in "${TASKS[@]}"; do
  live="$LIVE_ROOT/$task/SKILL.md"
  tracked="$REPO_ROOT/$task/SKILL.md"

  if [[ $CHECK_ONLY -eq 1 ]]; then
    if [[ ! -e "$live" ]]; then
      warn "  ?  $task — no live task installed on this machine"
    elif [[ -L "$live" && "$(readlink "$live")" == "$tracked" ]]; then
      green "  ✓  $task — linked to the repo"
    elif [[ -L "$live" ]]; then
      red   "  ✗  $task — symlink points elsewhere: $(readlink "$live")"; drift=1
    else
      red   "  ✗  $task — DRIFTED: live path is a real file, not a link to the repo"; drift=1
    fi
    continue
  fi

  [[ -e "$live" ]] || { warn "  skip $task — not installed on this machine"; continue; }

  # Already correct? Nothing to do.
  if [[ -L "$live" && "$(readlink "$live")" == "$tracked" ]]; then
    green "  ✓  $task — already linked"; continue
  fi

  mkdir -p "$(dirname "$tracked")"

  if [[ -L "$live" ]]; then
    # A symlink somewhere else — repoint it, nothing to preserve.
    warn "  ~  $task — repointing stray symlink"
  else
    # A real file. Preserve it before anything is replaced.
    mkdir -p "$BACKUP/$task"
    cp -p "$live" "$BACKUP/$task/SKILL.md"

    if [[ -e "$tracked" ]] && ! cmp -s "$live" "$tracked"; then
      # Both exist and differ — the live copy is what the runner actually used,
      # so it wins, but keep the repo version alongside for inspection.
      cp -p "$tracked" "$BACKUP/$task/SKILL.md.repo-version"
      warn "  !  $task — live and repo copies DIFFER; taking the live copy (the one that ran)"
      warn "     previous repo copy saved to $BACKUP/$task/SKILL.md.repo-version — diff before committing"
    fi
    cp -p "$live" "$tracked"
  fi

  rm -f "$live"
  ln -s "$tracked" "$live"
  green "  ✓  $task — migrated and linked"
done

if [[ $CHECK_ONLY -eq 1 ]]; then
  [[ $drift -eq 0 ]] && { green "scheduled tasks: no drift"; exit 0; }
  red "scheduled tasks: DRIFT DETECTED — re-run without --check to repair"; exit 1
fi

echo
green "Done. The live paths now point into the repo:"
for task in "${TASKS[@]}"; do
  live="$LIVE_ROOT/$task/SKILL.md"
  [[ -L "$live" ]] && printf '  %s\n     -> %s\n' "$live" "$(readlink "$live")"
done
[[ -d "$BACKUP" ]] && echo && echo "Originals backed up to: $BACKUP"
echo
echo "Next: review and commit —"
echo "  git -C $REPO add .claude/scheduled-tasks && git -C $REPO status --short"
