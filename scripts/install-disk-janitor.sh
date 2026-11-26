#!/usr/bin/env bash
# install-disk-janitor.sh — install (or remove) the LaunchAgent of the Disk Janitor.
#
# Usage:
#   bash scripts/install-disk-janitor.sh               install, or install again (idempotent)
#   bash scripts/install-disk-janitor.sh --uninstall   stop the LaunchAgent and remove its files
#   --no-load   write the files, but do not call launchctl (the tests use it)
#
# The LaunchAgent org.qariah.disk-janitor runs every janitor.intervalMinutes (the policy file
# of this tree, read now) and runs `node scripts/disk-janitor.mjs --if-below` from the task
# tree. It never runs the janitor from the main checkout (CLAUDE.md, always-on rules): this
# script refuses a task tree that is the main checkout or inside it.
#
# It writes:
#   $QARIAH_LAUNCH_AGENTS_DIR/org.qariah.disk-janitor.plist  (default ~/Library/LaunchAgents)
#   $QARIAH_JANITOR_STATE_DIR/launch.sh   (default ~/Library/Application Support/qariah-disk-janitor)
# The log is $QARIAH_JANITOR_LOG (default ~/Library/Logs/qariah-disk-janitor.log).
# --uninstall keeps the log and the state file (owner-ask.json): delete them by hand if you want.
# Every path comes from $HOME and the environment, so the script runs on each account.
# Exit 0 = done, 1 = refused or failed, 2 = usage error.
set -uo pipefail

label="org.qariah.disk-janitor"
mode=install
load=1
for a in "$@"; do
  case "$a" in
    --uninstall) mode=uninstall ;;
    --no-load) load=0 ;;
    *)
      echo "usage: bash scripts/install-disk-janitor.sh [--uninstall] [--no-load]" >&2
      exit 2
      ;;
  esac
done

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tree="$(cd "$here/.." && pwd)"
agents="${QARIAH_LAUNCH_AGENTS_DIR:-$HOME/Library/LaunchAgents}"
state="${QARIAH_JANITOR_STATE_DIR:-$HOME/Library/Application Support/qariah-disk-janitor}"
log="${QARIAH_JANITOR_LOG:-$HOME/Library/Logs/qariah-disk-janitor.log}"
tasks="${QARIAH_TASKS_TREE:-$HOME/claude/.qariah-tasks}"
plist="$agents/$label.plist"
launcher="$state/launch.sh"
domain="gui/$(id -u)"

if [ "$mode" = uninstall ]; then
  if [ "$load" -eq 1 ]; then
    launchctl bootout "$domain/$label" 2>/dev/null && echo "install-disk-janitor: stopped $label"
  fi
  rm -f "$plist" "$launcher"
  echo "install-disk-janitor: removed $plist and $launcher (the log $log and the state in $state stay)"
  exit 0
fi

# The task tree must not be the main checkout or a folder inside it.
common="$(git -C "$tree" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
main_checkout="$(dirname "${common:-/nonexistent/.git}")"
tasks_real="$(cd "$tasks" 2>/dev/null && pwd -P || printf '%s' "$tasks")"
main_real="$(cd "$main_checkout" 2>/dev/null && pwd -P || printf '%s' "$main_checkout")"
case "$tasks_real/" in
  "$main_real/"*)
    echo "install-disk-janitor: REFUSED: the task tree $tasks is the main checkout or inside it. Set QARIAH_TASKS_TREE to the detached task worktree (default \$HOME/claude/.qariah-tasks)." >&2
    exit 1
    ;;
esac
if [ ! -d "$tasks" ]; then
  echo "install-disk-janitor: WARN the task tree $tasks does not exist; each run writes one line and does nothing until it exists"
elif [ ! -f "$tasks/scripts/disk-janitor.mjs" ]; then
  echo "install-disk-janitor: NOTE the task tree has no scripts/disk-janitor.mjs yet. It arrives when the janitor merges and run-start.sh moves the task tree to origin/qariah-main. Until then each run writes one line and does nothing."
fi

node_bin="$(command -v node 2>/dev/null || true)"
if [ -z "$node_bin" ]; then
  echo "install-disk-janitor: FAIL no node on PATH" >&2
  exit 1
fi
# The PATH of the LaunchAgent: the folders of node, gh and git, then the system folders.
path_dirs=""
for tool in node gh git; do
  t="$(command -v "$tool" 2>/dev/null || true)"
  [ -n "$t" ] || continue
  d="$(dirname "$t")"
  case ":$path_dirs:" in *":$d:"*) ;; *) path_dirs="${path_dirs:+$path_dirs:}$d" ;; esac
done
agent_path="$path_dirs:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

interval_min="$("$node_bin" -e '
  try {
    const p = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const v = p.janitor && p.janitor.intervalMinutes;
    console.log(Number.isFinite(v) && v >= 1 ? Math.round(v) : 30);
  } catch { console.log(30); }' "$tree/docs/operations/auto-sprint-policy.json")"
interval_s=$((interval_min * 60))

mkdir -p "$agents" "$state" "$(dirname "$log")" || {
  echo "install-disk-janitor: FAIL cannot make $agents, $state or the log folder" >&2
  exit 1
}
cp "$here/disk-janitor-launch.sh" "$launcher.new" && chmod 0755 "$launcher.new" && mv -f "$launcher.new" "$launcher" || {
  echo "install-disk-janitor: FAIL cannot write $launcher" >&2
  exit 1
}

# Fill the template. node does the XML escape, so a path with & or < stays valid.
tmp_plist="$plist.new"
LABEL="$label" LAUNCHER="$launcher" AGENT_PATH="$agent_path" TASKS_TREE="$tasks" LOG="$log" \
  STATE_DIR="$state" NODE="$node_bin" INTERVAL_SECONDS="$interval_s" \
  "$node_bin" -e '
    const fs = require("fs");
    const esc = s => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    const map = {LABEL: "LABEL", LAUNCHER: "LAUNCHER", PATH: "AGENT_PATH", TASKS_TREE: "TASKS_TREE",
      LOG: "LOG", STATE_DIR: "STATE_DIR", NODE: "NODE", INTERVAL_SECONDS: "INTERVAL_SECONDS"};
    let t = fs.readFileSync(process.argv[1], "utf8");
    t = t.replace(/@([A-Z_]+)@/g, (m, k) => (k in map ? esc(process.env[map[k]]) : m));
    if (/@[A-Z_]+@/.test(t)) { console.error("a field of the template has no value"); process.exit(1); }
    fs.writeFileSync(process.argv[2], t);
  ' "$here/disk-janitor.plist.template" "$tmp_plist" || {
  echo "install-disk-janitor: FAIL cannot fill the template" >&2
  rm -f "$tmp_plist"
  exit 1
}
# plutil exists only on macOS. The LaunchAgent runs only on macOS, so another system
# (the Linux CI runner) skips the lint and says so.
if command -v plutil >/dev/null 2>&1; then
  if ! plutil -lint "$tmp_plist" >/dev/null; then
    echo "install-disk-janitor: FAIL the plist is not valid:" >&2
    plutil -lint "$tmp_plist" >&2
    rm -f "$tmp_plist"
    exit 1
  fi
else
  echo "install-disk-janitor: NOTE plutil is not on this system, so the plist is not linted"
fi
mv -f "$tmp_plist" "$plist"
echo "install-disk-janitor: wrote $plist (every ${interval_min} min; the task tree $tasks)"
echo "install-disk-janitor: wrote $launcher; the log is $log"

if [ "$load" -eq 1 ]; then
  launchctl bootout "$domain/$label" 2>/dev/null
  if ! launchctl bootstrap "$domain" "$plist"; then
    echo "install-disk-janitor: FAIL launchctl bootstrap $domain $plist" >&2
    exit 1
  fi
  echo "install-disk-janitor: loaded $label in $domain:"
  launchctl list | grep -F "$label" || {
    echo "install-disk-janitor: FAIL launchctl list does not show $label" >&2
    exit 1
  }
fi
exit 0
