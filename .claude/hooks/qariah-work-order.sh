#!/usr/bin/env bash
# qariah-work-order — PreToolUse hook (matcher "Edit|Write|MultiEdit|NotebookEdit").
# Graph v2, Gate 1: in an interactive session, an edit in a Qariah worktree needs a work
# order (.claude/.work-order, written by scripts/work-start.mjs). Records paths, ignored
# paths and scheduled runs are allowed. The logic is in qariah-work-order.mjs next to this
# file. Exit 2 = deny (stderr goes to the model). Exit 0 = allow.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command -v node >/dev/null 2>&1 || exit 0
node "$here/qariah-work-order.mjs"
