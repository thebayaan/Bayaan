#!/usr/bin/env bash
# qariah-run-limits — PreToolUse hook (matcher "*"). Hard limits for SCHEDULED runs.
#
# It does nothing in an interactive session. It acts only in a session that ran
# `bash scripts/run-start.sh <task>`, and it stops acting when that session runs
# `bash scripts/run-end.sh <task> <status>`.
#
# The logic, the state-file handshake with run-start.sh / run-end.sh, and the
# fail-open / fail-closed choice are documented in qariah-run-limits.cjs next to this file.
# The limits are in docs/operations/auto-sprint-policy.json → runLimits.
#
# Exit 2 = deny (stderr goes to the model). Exit 0 = allow.
set -uo pipefail

raw="$(cat)"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Fast path, no node: no run is in progress anywhere and this call does not start one.
# The state directory is in the MAIN checkout (the parent of the git common dir).
if [ -z "${QARIAH_RUN_STATE_DIR:-}" ]; then
  _common="$(git -C "${CLAUDE_PROJECT_DIR:-$PWD}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  [ -z "$_common" ] && exit 0
  _dir="$(dirname "$_common")/.claude/.run-state"
else
  _dir="$QARIAH_RUN_STATE_DIR"
fi
# A run that ended in the last 24 h (<sid>.last.json) still needs node: the RUN OVER rule
# denies follow-up work in that session (see qariah-run-limits.cjs).
if ! ls "$_dir"/*.json 2>/dev/null | grep -qv '\.last\.json$' &&
  [ -z "$(find "$_dir" -maxdepth 1 -name '*.last.json' -mmin -1440 2>/dev/null | head -1)" ]; then
  case "$raw" in
    *run-start.sh*) ;;
    *) exit 0 ;;
  esac
fi

command -v node >/dev/null 2>&1 || exit 0 # run-start.sh stops a run with no node (preflight), so this is an interactive session
printf '%s' "$raw" | node "$here/qariah-run-limits.cjs"
