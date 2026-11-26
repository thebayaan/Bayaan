#!/bin/bash
# disk-janitor-launch.sh — the program of the LaunchAgent org.qariah.disk-janitor.
#
# scripts/install-disk-janitor.sh copies this file to the state folder of the janitor
# ($QARIAH_JANITOR_STATE_DIR, default "$HOME/Library/Application Support/qariah-disk-janitor")
# and the LaunchAgent runs that copy every janitor.intervalMinutes. The copy stays the same
# when a branch changes; the janitor itself comes from the task tree.
#
# It runs `node scripts/disk-janitor.mjs --if-below` from the task tree ($QARIAH_TASKS_TREE,
# default "$HOME/claude/.qariah-tasks"), never from the main checkout: a branch switch in the
# main checkout must not change or remove the program of an unattended job (CLAUDE.md,
# always-on rules). --if-below with no value reads janitor.lowWaterGB from the policy file
# of the task tree.
#
# It appends its output to the log ($QARIAH_JANITOR_LOG, default
# "$HOME/Library/Logs/qariah-disk-janitor.log"), and moves a log bigger than 5 MB to
# <log>.1 first. When the task tree has no janitor yet (before the PR merges and the task
# tree moves to origin/qariah-main), it writes one line and exits 0.
# Exit 0 always: launchd must not see a failure loop.
set -uo pipefail

tasks="${QARIAH_TASKS_TREE:-$HOME/claude/.qariah-tasks}"
log="${QARIAH_JANITOR_LOG:-$HOME/Library/Logs/qariah-disk-janitor.log}"
mkdir -p "$(dirname "$log")" 2>/dev/null
size="$(wc -c <"$log" 2>/dev/null | tr -d ' ' || true)"
size="${size:-0}"
if [ "$size" -gt 5242880 ]; then mv -f "$log" "$log.1"; fi
exec >>"$log" 2>&1

stamp() { date -u +%FT%TZ; }
script="$tasks/scripts/disk-janitor.mjs"
if [ ! -f "$script" ]; then
  echo "disk-janitor-launch: $(stamp) the task tree $tasks has no scripts/disk-janitor.mjs yet; nothing to do"
  exit 0
fi
node_bin="${QARIAH_JANITOR_NODE:-}"
[ -n "$node_bin" ] && [ -x "$node_bin" ] || node_bin="$(command -v node 2>/dev/null || true)"
if [ -z "$node_bin" ]; then
  echo "disk-janitor-launch: $(stamp) no node on PATH ($PATH); run scripts/install-disk-janitor.sh again"
  exit 0
fi
cd "$tasks" || {
  echo "disk-janitor-launch: $(stamp) cannot enter $tasks"
  exit 0
}
"$node_bin" "$script" --if-below
status=$?
[ "$status" -eq 0 ] || echo "disk-janitor-launch: $(stamp) the janitor exited $status"
exit 0
