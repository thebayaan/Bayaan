#!/usr/bin/env bash
# run-end.sh — the LAST action of every scheduled run, before the report. On every path:
# a skip, a finished run, a hard stop, a limit, a failure.
#
# Usage:
#   bash scripts/run-end.sh <triage|drafts|autoSprint> <DONE|SKIPPED|STOPPED-LIMIT|FAILED> [build]
#
# What it does:
#   1. Reads the final counts of this run. The run-limits hook saw THIS command before it
#      ran: it wrote <state dir>/<session_id>.last.json and removed <session_id>.json, so
#      the limits end here (the handshake is in .claude/hooks/qariah-run-limits.cjs).
#      This script cannot know the session_id, so it reads the newest .last.json for this
#      task that ended in the last 15 minutes. With none, the counts are "unknown".
#   2. autoSprint only: removes the .claude/.autonomous-run marker that the sprint armed.
#   3. Posts one line as a comment on the pinned GitHub issue "Daily card" (label `ops`),
#      and creates and pins that issue if it is missing:
#        run-health task=<t> date=<YYYY-MM-DD> status=<s> build=<n|none> toolCalls=<n> minutes=<n>
#      date is the local date when the run started.
#
# RUN_END_DRY_RUN=1 prints the line and does not post it.
# Exit 0 = posted. Exit 1 = the line did not post (the script prints it; put it in the report).
set -uo pipefail

task="${1:-}"
status="${2:-}"
build="${3:-none}"
case "$task" in triage | drafts | autoSprint) ;; *) task="" ;; esac
case "$status" in DONE | SKIPPED | STOPPED-LIMIT | FAILED) ;; *) status="" ;; esac
if [ -z "$task" ] || [ -z "$status" ]; then
  echo "usage: bash scripts/run-end.sh <triage|drafts|autoSprint> <DONE|SKIPPED|STOPPED-LIMIT|FAILED> [build]" >&2
  exit 2
fi
case "$build" in
  '' | *[!0-9]*) [ "$build" = none ] || build=none ;;
esac

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
common="$(git -C "$here" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
root="$(dirname "${common:-$here/../.git}")"
state_dir="${QARIAH_RUN_STATE_DIR:-$root/.claude/.run-state}"

# --- 1. counts -----------------------------------------------------------------------
read -r tool_calls minutes run_date < <(
  STATE_DIR="$state_dir" TASK="$task" node -e '
    const fs = require("fs"), path = require("path");
    const dir = process.env.STATE_DIR, task = process.env.TASK;
    let best = null;
    try {
      for (const f of fs.readdirSync(dir)) {
        if (!f.endsWith(".last.json")) continue;
        try {
          const j = JSON.parse(fs.readFileSync(path.join(dir, f), "utf8"));
          if (j.task !== task || Date.now() - j.endedAt > 15 * 60000) continue;
          if (!best || j.endedAt > best.endedAt) best = j;
        } catch {}
      }
    } catch {}
    const d = new Date(best ? best.startedAt : Date.now());
    const pad = n => String(n).padStart(2, "0");
    const date = `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
    console.log(best ? `${best.toolCalls} ${best.minutes} ${date}` : `unknown unknown ${date}`);
  ' 2>/dev/null || echo "unknown unknown $(date +%F)"
)

line="run-health task=$task date=$run_date status=$status build=$build toolCalls=$tool_calls minutes=$minutes"
echo "$line"

# --- 2. marker -----------------------------------------------------------------------
if [ "$task" = autoSprint ] && [ -f "$root/.claude/.autonomous-run" ]; then
  rm -f "$root/.claude/.autonomous-run" && echo "run-end: removed .claude/.autonomous-run"
fi

# --- 3. post -------------------------------------------------------------------------
if [ "${RUN_END_DRY_RUN:-}" = "1" ]; then
  echo "run-end: dry run, not posted"
  exit 0
fi

post_fail() {
  echo "run-end: FAIL could not post the run-health line ($1). Put the line above in the report." >&2
  exit 1
}
command -v gh >/dev/null 2>&1 || post_fail "gh is not on PATH"
REPO="${QARIAH_REPO:-$(cd "$here" && gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)}"
[ -n "$REPO" ] || post_fail "cannot tell which GitHub repository this is"

issue="$(gh issue list --repo "$REPO" --label ops --state open --limit 200 \
  --json number,title --jq '[.[] | select(.title == "Daily card")][0].number // empty' 2>/dev/null)" ||
  post_fail "gh issue list failed"
if [ -z "$issue" ]; then
  gh label create ops --repo "$REPO" --color 5319E7 \
    --description "Operations: run health, the daily card" >/dev/null 2>&1 || true
  url="$(gh issue create --repo "$REPO" --title "Daily card" --label ops --body \
    "One comment for each scheduled run: \`run-health task=... status=...\`. Written by \`scripts/run-end.sh\`. See planning/claude-cloud-migration-plan.md §11." 2>/dev/null)" ||
    post_fail "gh issue create failed"
  issue="${url##*/}"
  gh issue pin "$issue" --repo "$REPO" >/dev/null 2>&1 || echo "run-end: WARN could not pin issue #$issue"
  echo "run-end: created the Daily card issue #$issue"
fi
gh issue comment "$issue" --repo "$REPO" --body "$line" >/dev/null 2>&1 || post_fail "gh issue comment failed"
echo "run-end: posted on https://github.com/$REPO/issues/$issue"
