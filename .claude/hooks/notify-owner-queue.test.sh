#!/usr/bin/env bash
# notify-owner-queue.test.sh — feed hook inputs to scripts/notify-owner-queue.sh and check
# what it would file. The script runs owner-queue.mjs with --dry-run here, so nothing
# reaches GitHub. test-guards.sh runs this file.
#
#   bash .claude/hooks/notify-owner-queue.test.sh      exit 0 = every case passed
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
top="$(git -C "$here" rev-parse --show-toplevel)"
HOOK="$top/scripts/notify-owner-queue.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/qariah-test-notify.XXXXXX")"
trap 'rm -rf "$work"' EXIT

export QARIAH_RUN_STATE_DIR="$work/state"
export QARIAH_OWNER_QUEUE_EXTRA_ARGS=--dry-run
export CLAUDE_PROJECT_DIR="$top"
mkdir -p "$QARIAH_RUN_STATE_DIR"
log="$QARIAH_RUN_STATE_DIR/owner-queue-notify.log"

pass=0
failn=0
ok() { pass=$((pass + 1)); printf '  ok    %s\n' "$1"; }
bad() { failn=$((failn + 1)); printf '  FAIL  %s\n        %s\n' "$1" "$2"; }

# fire <session> <event> <message>
fire() {
  S="$1" E="$2" M="$3" node -e '
    const e = process.env;
    process.stdout.write(JSON.stringify({session_id: e.S, hook_event_name: e.E, cwd: process.cwd(), message: e.M, notification_type: "permission_prompt"}));' |
    bash "$HOOK" >/dev/null 2>&1
  echo $?
}
last() { tail -1 "$log" 2>/dev/null || true; }

# expect_file <name> <session> <event> <message> <grep-in-log>
expect_file() {
  local name="$1" sid="$2" ev="$3" msg="$4" pat="$5" rc line
  : >"$log"
  rc="$(fire "$sid" "$ev" "$msg")"
  line="$(last)"
  if [ "$rc" != 0 ]; then bad "$name" "exit $rc"
  elif ! printf '%s' "$line" | grep -q -- "$pat"; then bad "$name" "log lacks '$pat': $line"
  else ok "$name"; fi
}
# expect_quiet <name> <session> <event>
expect_quiet() {
  local name="$1" sid="$2" ev="$3" rc
  : >"$log"
  rc="$(fire "$sid" "$ev" "x")"
  if [ "$rc" != 0 ]; then bad "$name" "exit $rc"
  elif [ -s "$log" ]; then bad "$name" "it filed: $(last)"
  else ok "$name"; fi
}

# The marker lives in the main checkout of CLAUDE_PROJECT_DIR: every case uses a throwaway
# repo. With the real checkout, a live scheduled run (its marker) fails the interactive
# cases (2026-11-27: the Auditor marker during a local CI run, work order #1234).
proj="$work/proj"
git -C "$work" init -q proj && git -C "$proj" commit -q --allow-empty -m init
export CLAUDE_PROJECT_DIR="$proj"
mkdir -p "$proj/.claude" "$proj/scripts"
cp "$HOOK" "$proj/scripts/notify-owner-queue.sh"
cp "$top/scripts/owner-queue.mjs" "$proj/scripts/owner-queue.mjs"
mkdir -p "$proj/scripts/lib" && cp "$top"/scripts/lib/owner-queue.mjs "$top"/scripts/lib/owner-replies.mjs "$top"/scripts/lib/promotion-approval.mjs "$top"/scripts/lib/triage-common.mjs "$top"/scripts/lib/incident-fold.mjs "$top"/scripts/lib/incident-knowledge.mjs "$proj/scripts/lib/"
HOOK="$proj/scripts/notify-owner-queue.sh"

echo "notify-owner-queue — interactive session (no state, no marker)"
expect_quiet "Notification does nothing" s-int Notification
expect_quiet "StopFailure does nothing" s-int StopFailure
expect_quiet "SessionEnd does nothing" s-int SessionEnd
expect_quiet "bad JSON does nothing" "" Notification

echo "notify-owner-queue — a scheduled run (run-state file)"
printf '{"task":"auditor","startedAt":1,"calls":3,"limits":{}}' >"$QARIAH_RUN_STATE_DIR/s-run.json"
expect_file "Notification → a run waits" s-run Notification "Claude needs your permission" 'rc=0 .*"a run waits: auditor"'
expect_file "StopFailure → a run failed" s-run StopFailure "API error 529" 'rc=0 .*"a run failed: auditor"'
expect_file "SessionEnd with the state file → no run-end" s-run SessionEnd "" 'rc=0 .*"a run ended with no run-end: auditor"'
expect_quiet "another session is not a run" s-other Notification
printf 'not json' >"$QARIAH_RUN_STATE_DIR/s-bad.json"
expect_file "unreadable state → task unknown, still filed" s-bad StopFailure "x" '"a run failed: unknown"'
rm -f "$QARIAH_RUN_STATE_DIR/s-run.json" "$QARIAH_RUN_STATE_DIR/s-bad.json"
expect_quiet "after run-end (state file gone): SessionEnd is quiet" s-run SessionEnd

echo "notify-owner-queue — the autonomous marker"
printf promoter >"$proj/.claude/.autonomous-run"
expect_file "marker names the task" s-m Notification "needs input" '"a run waits: promoter"'
: >"$proj/.claude/.autonomous-run"
expect_file "empty marker = the auto-sprint" s-m StopFailure "boom" '"a run failed: autoSprint"'
expect_quiet "SessionEnd with only a marker is quiet (run-end removes it)" s-m SessionEnd
rm -f "$proj/.claude/.autonomous-run"
expect_quiet "marker gone → quiet" s-m Notification

echo "notify-owner-queue — a rate-limit stop ends the run (D6 A)"
stub="$work/run-end-stub.sh"
printf '#!/usr/bin/env bash\necho "$*" >"%s/run-end.args"\n' "$work" >"$stub"
chmod +x "$stub"
printf '{"task":"auditor"}' >"$QARIAH_RUN_STATE_DIR/s-rl.json"
export QARIAH_RUN_END_CMD="$stub"
expect_file "rate limit → run-end called" s-rl StopFailure "rate_limit" 'run-end=rc0'
if grep -q -- '--session=s-rl FAILED --stop=rate_limit' "$work/run-end.args" 2>/dev/null; then ok "run-end gets --session, FAILED and --stop=rate_limit"
else bad "run-end gets --session, FAILED and --stop=rate_limit" "$(cat "$work/run-end.args" 2>/dev/null)"; fi
rm -f "$work/run-end.args"
expect_file "another error → no run-end" s-rl StopFailure "server_error" 'rc=0 "a run failed\|rc=0 ·'
if [ -f "$work/run-end.args" ]; then bad "another error calls no run-end" "it was called"; else ok "another error calls no run-end"; fi
unset QARIAH_RUN_END_CMD

echo
echo "notify-owner-queue: $pass passed, $failn failed"
[ "$failn" -eq 0 ]
