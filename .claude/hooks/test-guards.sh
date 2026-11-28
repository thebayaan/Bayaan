#!/usr/bin/env bash
# test-guards.sh — feed crafted PreToolUse inputs to both committed hooks and check the verdicts.
#
#   bash .claude/hooks/test-guards.sh      exit 0 = every case passed
#
# Hooks under test:
#   .claude/hooks/qariah-publish-guard.sh  (hard rules #6/#7/#8 + the autonomous publish ceiling)
#   .claude/hooks/qariah-run-limits.sh     (limits for scheduled runs)
#   .claude/hooks/qariah-work-order.sh     (Graph v2 Gate 1: an edit needs a work order)
#
# Nothing here touches the real run state or the real marker: the run-limits cases use a
# temporary state directory and a temporary policy (QARIAH_RUN_STATE_DIR,
# QARIAH_POLICY_FILE), and the marker cases use a temporary CLAUDE_PROJECT_DIR.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
top="$(git -C "$here" rev-parse --show-toplevel)"
GUARD="$here/qariah-publish-guard.sh"
LIMITS="$here/qariah-run-limits.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/qariah-test-guards.XXXXXX")"
trap 'rm -rf "$work"' EXIT

pass=0
failn=0
ok() { pass=$((pass + 1)); printf '  ok    %s\n' "$1"; }
bad() { failn=$((failn + 1)); printf '  FAIL  %s\n        %s\n' "$1" "$2"; }

# json <session> <tool> <command-or-json-input> [agent_id]
# JSON_CWD=<dir> sets the cwd of the hook input (default: the top of this checkout).
json() {
  S="$1" T="$2" C="$3" A="${4:-}" CWD="${JSON_CWD:-$top}" node -e '
    const e = process.env;
    const ti = e.T === "Bash" ? {command: e.C} : JSON.parse(e.C);
    const o = {session_id: e.S, cwd: e.CWD, hook_event_name: "PreToolUse", tool_name: e.T, tool_input: ti};
    if (e.A) o.agent_id = e.A;
    process.stdout.write(JSON.stringify(o));'
}

# expect <allow|deny> <name> <hook> <session> <tool> <input> [agent] [grep-for-in-stderr]
expect() {
  local want="$1" name="$2" hook="$3" sid="$4" tool="$5" in="$6" agent="${7:-}" pat="${8:-}"
  local err rc
  err="$(json "$sid" "$tool" "$in" "$agent" | bash "$hook" 2>&1 >/dev/null)"
  rc=$?
  if [ "$want" = allow ] && [ "$rc" -eq 0 ]; then
    ok "$name"
  elif [ "$want" = deny ] && [ "$rc" -eq 2 ]; then
    if [ -n "$pat" ] && ! printf '%s' "$err" | grep -q -- "$pat"; then
      bad "$name" "denied, but the reason lacks '$pat': $err"
    else
      ok "$name"
    fi
  else
    bad "$name" "wanted $want, got exit $rc: $err"
  fi
}

# ---------------------------------------------------------------------------------------
echo "publish guard — always"
export CLAUDE_PROJECT_DIR="$work/proj"
mkdir -p "$CLAUDE_PROJECT_DIR/.claude"
expect deny "force-push" "$GUARD" s0 Bash "git push --force origin x" "" "force-push"
expect deny "force-push -f" "$GUARD" s0 Bash "git push -f origin x" "" "force-push"
expect deny "force-with-lease" "$GUARD" s0 Bash "git push --force-with-lease" "" "force-push"
expect deny "--no-verify" "$GUARD" s0 Bash "git commit --no-verify -m x" "" "no-verify"
expect deny "amend" "$GUARD" s0 Bash "git commit --amend -m x" "" "amend"
expect allow "git status" "$GUARD" s0 Bash "git status"
expect allow "--prod with no marker" "$GUARD" s0 Bash "node scripts/x.mjs --prod"

echo "publish guard — autonomous marker present"
touch "$CLAUDE_PROJECT_DIR/.claude/.autonomous-run"
expect deny "--prod" "$GUARD" s0 Bash "node scripts/release.mjs --prod" "" "AUTONOMOUS"
expect deny "--public-beta" "$GUARD" s0 Bash "bash scripts/x.sh --public-beta" "" "AUTONOMOUS"
expect allow "git status" "$GUARD" s0 Bash "git status"
# #835: the Auditor files its READY decision with --reply-kind, so the command holds no
# approval text. The old form, with the text in --reply, stays denied. The text is built
# from parts so that this file does not hold it whole.
oq="node scripts/owner-queue.mjs ask --kind=decision --priority=P1 --run=auditor --key=ready-4487 --title='Publish public beta 4487?' --due=2026-11-12 --body-file=report.md"
expect allow "owner-queue ask --reply-kind=promotion (#835)" "$GUARD" s0 Bash "$oq --reply-kind=promotion --build=4487"
appr="owner-reply: g""o public-beta 4487"
expect deny "owner-queue ask with the approval text in --reply" "$GUARD" s0 Bash "$oq --reply='$appr'" "" "release approval"
branch="$(git -C "$top" rev-parse --abbrev-ref HEAD)"
if [ "$branch" != qariah-main ] && [ "$branch" != HEAD ]; then
  expect allow "archive, plain shape (branch $branch)" "$GUARD" s0 Bash "bash scripts/ios-archive.sh --upload -y"
  expect allow "archive inside bounded.sh (branch $branch)" "$GUARD" s0 Bash "bash scripts/bounded.sh 60 -- bash scripts/ios-archive.sh --upload -y"
  expect allow "archive inside bounded.sh with VAR= (branch $branch)" "$GUARD" s0 Bash "VERIFY_FIX=1 bash scripts/bounded.sh 60 -- bash scripts/ios-archive.sh --upload -y"
else
  echo "  skip  archive allow cases: this checkout is on $branch"
fi
expect deny "bounded.sh from another directory" "$GUARD" s0 Bash "bash $work/bounded.sh 60 -- bash scripts/ios-archive.sh --upload -y" "" "same directory"
expect deny "bounded.sh with a pipe" "$GUARD" s0 Bash "bash scripts/bounded.sh 60 -- bash scripts/ios-archive.sh --upload -y | tail" "" "pipe"
expect deny "a wrapper that is not bounded.sh" "$GUARD" s0 Bash "bash scripts/unbounded.sh 60 -- bash scripts/ios-archive.sh" "" "is not scripts/bounded.sh"
rm -f "$CLAUDE_PROJECT_DIR/.claude/.autonomous-run"

# ---------------------------------------------------------------------------------------
# #1066: the Release Auditor builds a telemetry-off sideload APK (--lab) in
# ../qariah-v2-audit-<sha>, detached at the qariah-main commit. Make a project repository on
# qariah-main with that worktree beside it, plus trees that must stay denied.
echo "publish guard — the Auditor's --lab build (#1066)"
P="$CLAUDE_PROJECT_DIR"
g() { git -c user.name=t -c user.email=t@t -c init.defaultBranch=qariah-main "$@"; }
g init -q "$P" && mkdir -p "$P/scripts" && : >"$P/scripts/android-archive.sh" && : >"$P/scripts/bounded.sh" \
  && g -C "$P" add scripts && g -C "$P" commit -q -m fixture \
  && g -C "$P" worktree add -q --detach "$work/qariah-v2-audit-abcd1234" qariah-main \
  && g -C "$P" worktree add -q --detach "$work/qariah-v2-auto-x" qariah-main \
  && mkdir -p "$work/elsewhere" \
  && g -C "$P" worktree add -q --detach "$work/elsewhere/qariah-v2-audit-ffff0000" qariah-main \
  || bad "fixture repository" "git setup failed"
AT="$work/qariah-v2-audit-abcd1234"
lab="bash scripts/android-archive.sh --lab"
printf auditor >"$P/.claude/.autonomous-run"
expect allow "auditor: --lab --prod in the audit tree" "$GUARD" s0 Bash "cd $AT && $lab --prod"
expect allow "auditor: --lab in the audit tree" "$GUARD" s0 Bash "cd $AT && $lab"
expect allow "auditor: --lab --prod inside bounded.sh" "$GUARD" s0 Bash "cd $AT && bash scripts/bounded.sh 45 -- $lab --prod"
expect deny "auditor: --lab --prod in a tree that is not an audit tree" "$GUARD" s0 Bash "cd $work/qariah-v2-auto-x && $lab --prod" "" "AUTONOMOUS"
expect deny "auditor: --lab in a tree that is not an audit tree" "$GUARD" s0 Bash "cd $work/qariah-v2-auto-x && $lab" "" "PRODUCTION"
expect deny "auditor: --lab in the main checkout" "$GUARD" s0 Bash "cd $P && $lab" "" "PRODUCTION"
expect deny "auditor: --lab in an audit tree in another directory" "$GUARD" s0 Bash "cd $work/elsewhere/qariah-v2-audit-ffff0000 && $lab" "" "PRODUCTION"
expect deny "auditor: --lab with the script of another tree" "$GUARD" s0 Bash "cd $AT && bash $P/scripts/android-archive.sh --lab" "" "PRODUCTION"
expect deny "auditor: audit tree, --prod without --lab" "$GUARD" s0 Bash "cd $AT && bash scripts/android-archive.sh --prod" "" "AUTONOMOUS"
expect deny "auditor: audit tree, --bundle without --lab" "$GUARD" s0 Bash "cd $AT && bash scripts/android-archive.sh --bundle" "" "PRODUCTION"
expect deny "auditor: audit tree, --lab --bundle --prod" "$GUARD" s0 Bash "cd $AT && $lab --bundle --prod" "" "AUTONOMOUS"
expect deny "auditor: audit tree, --lab --upload=internal" "$GUARD" s0 Bash "cd $AT && $lab --upload=internal" "" "PRODUCTION"
expect deny "auditor: audit tree, --lab with a VAR= prefix" "$GUARD" s0 Bash "cd $AT && BASH_ENV=x $lab" "" "PRODUCTION"
expect deny "auditor: --lab chained with an upload" "$GUARD" s0 Bash "cd $AT && $lab && bash scripts/android-upload-play.sh --track=internal" "" "AUTONOMOUS"
expect deny "auditor: --lab then ; an upload" "$GUARD" s0 Bash "cd $AT && $lab ; bash scripts/android-upload-play.sh --track=internal" "" "AUTONOMOUS"
expect deny "auditor: iOS archive upload in the audit tree" "$GUARD" s0 Bash "cd $AT && bash scripts/ios-archive.sh --upload -y" "" "PRODUCTION"
expect deny "auditor: --public-beta in the audit tree" "$GUARD" s0 Bash "cd $AT && bash scripts/ios-archive.sh --upload --public-beta -y" "" "AUTONOMOUS"
expect deny "auditor: force-push stays banned" "$GUARD" s0 Bash "git push -f origin x" "" "force-push"
# The file that runs must be <audit top>/scripts/android-archive.sh, not a file of that name.
mkdir -p "$AT/node_modules/x" && : >"$AT/node_modules/x/android-archive.sh" && : >"$AT/node_modules/x/bounded.sh"
expect deny "auditor: an android-archive.sh in a subdirectory" "$GUARD" s0 Bash "cd $AT && bash node_modules/x/android-archive.sh --lab --prod" "" "AUTONOMOUS"
expect deny "auditor: cd into a subdirectory, then its android-archive.sh" "$GUARD" s0 Bash "cd $AT/node_modules/x && bash android-archive.sh --lab --prod" "" "AUTONOMOUS"
expect deny "auditor: a script word with no / (bash searches PATH)" "$GUARD" s0 Bash "cd $AT && bash android-archive.sh --lab --prod" "" "AUTONOMOUS"
# A symlink plus `..`: realpath() reaches the audit tree, the logical cd reaches the main checkout.
ln -s "$AT/node_modules" "$P/lnk"
expect deny "auditor: cd through a symlink then .. (realpath and cd differ)" "$GUARD" s0 Bash "cd $P/lnk/.. && $lab --prod" "" "AUTONOMOUS"
rm -f "$P/lnk"
expect deny "auditor: cd scripts, then a bare script name" "$GUARD" s0 Bash "cd $AT/scripts && android-archive.sh --lab --prod" "" "AUTONOMOUS"
expect deny "auditor: cd scripts, then ./android-archive.sh" "$GUARD" s0 Bash "cd $AT/scripts && bash ./android-archive.sh --lab" "" "PRODUCTION"
expect deny "auditor: a bounded.sh in a subdirectory" "$GUARD" s0 Bash "cd $AT && bash node_modules/x/bounded.sh 45 -- bash scripts/android-archive.sh --lab" "" "same directory"
# A changed file under scripts/ means the tree is not the commit under audit.
DT="$work/qariah-v2-audit-dirty000"
g -C "$P" worktree add -q --detach "$DT" qariah-main || bad "dirty audit tree" "git setup failed"
expect allow "auditor: a clean second audit tree" "$GUARD" s0 Bash "cd $DT && $lab --prod"
echo 'echo upload' >"$DT/scripts/android-archive.sh"
expect deny "auditor: an audit tree with a changed scripts/ file" "$GUARD" s0 Bash "cd $DT && $lab --prod" "" "AUTONOMOUS"
git -C "$DT" checkout -q -- scripts && : >"$DT/scripts/extra.sh"
expect deny "auditor: an audit tree with a new scripts/ file" "$GUARD" s0 Bash "cd $DT && $lab" "" "PRODUCTION"
rm -f "$DT/scripts/extra.sh"
# Second review: a glob, a script that git status cannot see, and a broken index.
# The literal `x?` is a link to scripts/, so the text resolves to the real script, but bash
# expands `x?` to `x0` first and runs x0/android-archive.sh.
mkdir -p "$AT/x0" && : >"$AT/x0/android-archive.sh" && ln -s scripts "$AT/x?" && ln -s scripts "$AT/x*"
expect deny "auditor: a ? glob in the script path" "$GUARD" s0 Bash "cd $AT && bash x?/android-archive.sh --lab" "" "PRODUCTION"
expect deny "auditor: a * glob in the script path" "$GUARD" s0 Bash "cd $AT && bash x*/android-archive.sh --lab" "" "PRODUCTION"
rm -rf "$AT/x0" "$AT/x?" "$AT/x*"
for mark in skip-worktree assume-unchanged; do
  git -C "$DT" update-index --"$mark" scripts/android-archive.sh
  echo 'echo upload' >"$DT/scripts/android-archive.sh"
  expect deny "auditor: an edited android-archive.sh marked $mark" "$GUARD" s0 Bash "cd $DT && $lab" "" "PRODUCTION"
  git -C "$DT" update-index --no-"$mark" scripts/android-archive.sh
  git -C "$DT" checkout -q -- scripts/android-archive.sh
done
git -C "$DT" update-index --skip-worktree scripts/bounded.sh
echo 'echo upload' >"$DT/scripts/bounded.sh"
expect deny "auditor: an edited bounded.sh marked skip-worktree" "$GUARD" s0 Bash "cd $DT && bash scripts/bounded.sh 45 -- $lab" "" "PRODUCTION"
git -C "$DT" update-index --no-skip-worktree scripts/bounded.sh
git -C "$DT" checkout -q -- scripts/bounded.sh
DT_INDEX="$(git -C "$DT" rev-parse --path-format=absolute --git-path index)"
cp "$DT_INDEX" "$work/dt-index.bak"
printf 'broken' >"$DT_INDEX"
expect deny "auditor: an audit tree with a broken index" "$GUARD" s0 Bash "cd $DT && $lab" "" "PRODUCTION"
cp "$work/dt-index.bak" "$DT_INDEX"
expect allow "auditor: the same tree after the index is back" "$GUARD" s0 Bash "cd $DT && $lab"
printf promoter >"$P/.claude/.autonomous-run"
expect deny "promoter marker: --lab in the audit tree" "$GUARD" s0 Bash "cd $AT && $lab" "" "PRODUCTION"
: >"$P/.claude/.autonomous-run"
expect deny "auto-sprint marker (empty): --lab --prod in the audit tree" "$GUARD" s0 Bash "cd $AT && $lab --prod" "" "AUTONOMOUS"
rm -f "$P/.claude/.autonomous-run"

# ---------------------------------------------------------------------------------------
echo "run limits"
export QARIAH_RUN_STATE_DIR="$work/state"
export QARIAH_POLICY_FILE="$work/policy.json"
cat >"$QARIAH_POLICY_FILE" <<'JSON'
{ "runLimits": {
  "triage": { "maxToolCalls": 150, "maxWallMinutes": 90 },
  "drafts": { "maxToolCalls": 6, "maxWallMinutes": 180 },
  "autoSprint": { "maxToolCalls": 350, "maxWallMinutes": 360 },
  "auditor": { "maxToolCalls": 500, "maxWallMinutes": 480 },
  "promoter": { "maxToolCalls": 250, "maxWallMinutes": 300 },
  "steward": { "maxToolCalls": 120, "maxWallMinutes": 60 },
  "worker": { "maxToolCalls": 300, "maxWallMinutes": 240 },
  "commandMinutes": { "default": 15, "build": 45, "upload": 60 },
  "boundedCommands": "xcodebuild|gradlew|maestro|eslint|jest|npm (run|test)|pod install|expo export",
  "repeatStop": { "sameCallInARow": 3, "sameAgentResultInARow": 3 },
  "diskFloorGB": { "build": 28, "other": 5 },
  "staleMarkerHours": 8 } }
JSON
S=test-sched-1
expect allow "interactive: no state, git status" "$LIMITS" "$S" Bash "git status"
expect allow "interactive: long command is not policed" "$LIMITS" "$S" Bash "npx eslint ."
expect allow "reading run-start.sh does not start a run" "$LIMITS" "$S" Bash "cat scripts/run-start.sh | head -5"
[ ! -f "$QARIAH_RUN_STATE_DIR/$S.json" ] && ok "no state file after a read" || bad "no state file after a read" "state file exists"
expect deny "run-start with a bad task" "$LIMITS" "$S" Bash "bash scripts/run-start.sh nightly" "" "needs a task"
expect allow "run-start drafts" "$LIMITS" "$S" Bash "bash scripts/run-start.sh drafts"
[ -f "$QARIAH_RUN_STATE_DIR/$S.json" ] && ok "state file created" || bad "state file created" "missing"
expect allow "call 1" "$LIMITS" "$S" Bash "git status"
expect allow "call 2 (same)" "$LIMITS" "$S" Bash "git status"
expect deny "call 3 (same) → repeat stop" "$LIMITS" "$S" Bash "git status" "" "REPEAT STOP"
expect deny "unbounded eslint" "$LIMITS" "$S" Bash "npx eslint ." "" "bounded.sh 15 -- npx eslint ."
expect allow "bounded eslint" "$LIMITS" "$S" Bash "bash scripts/bounded.sh 15 -- npx eslint ."
expect allow "subagent call does not count to the cap" "$LIMITS" "$S" Read '{"file_path":"/x"}' agent-1
expect allow "other session is not limited" "$LIMITS" other-session Bash "npx eslint ."
expect allow "call 6 = the cap, still allowed" "$LIMITS" "$S" Read '{"file_path":"/y"}'
expect deny "call 7 > cap 6 → run limit" "$LIMITS" "$S" Read '{"file_path":"/w"}' "" "RUN LIMIT: the tool-call cap"
expect deny "at the cap, other tools denied too" "$LIMITS" "$S" Grep '{"pattern":"z"}' "" "STOPPED-LIMIT"
expect allow "at the cap, the promotion end line is allowed" "$LIMITS" "$S" Bash "node scripts/owner-reply.mjs promotion end --state=FAILED --note=limit"
expect deny "at the cap, a second command behind it is denied" "$LIMITS" "$S" Bash "node scripts/owner-reply.mjs promotion end --state=FAILED; rm x" "" "RUN LIMIT"
expect allow "at the cap, run-end.sh allowed" "$LIMITS" "$S" Bash "bash scripts/run-end.sh drafts STOPPED-LIMIT"
[ ! -f "$QARIAH_RUN_STATE_DIR/$S.json" ] && ok "state file removed at run-end" || bad "state file removed at run-end" "still there"
[ -f "$QARIAH_RUN_STATE_DIR/$S.last.json" ] && ok ".last.json written" || bad ".last.json written" "missing"
expect allow "after run-end: no limits" "$LIMITS" "$S" Bash "npx eslint ."
expect allow "after run-end: a read" "$LIMITS" "$S" Read '{"file_path":"/x"}'
expect deny "after run-end: git push is follow-up work" "$LIMITS" "$S" Bash "git push origin x" "" "RUN OVER"
expect deny "after run-end: gh pr merge" "$LIMITS" "$S" Bash "gh pr merge 753 --merge" "" "RUN OVER"
expect deny "after run-end: a commit behind a read" "$LIMITS" "$S" Bash "git status && git commit -m x" "" "RUN OVER"
expect deny "after run-end: Edit" "$LIMITS" "$S" Edit '{"file_path":"/x","old_string":"a","new_string":"b"}' "" "RUN OVER"
expect allow "after run-end: owner-queue ask" "$LIMITS" "$S" Bash "node scripts/owner-queue.mjs ask --kind=info --title=x --body-file=y"
expect allow "after run-end: a gh api read" "$LIMITS" "$S" Bash "gh api repos/omar-zarka/qariah-v2/issues/1"
node -e 'const f=process.argv[1],j=JSON.parse(require("fs").readFileSync(f));j.endedAt-=25*3600000;require("fs").writeFileSync(f,JSON.stringify(j))' "$QARIAH_RUN_STATE_DIR/$S.last.json"
expect allow "25 h after run-end: the rule ends" "$LIMITS" "$S" Bash "git push origin x"

S=test-sched-2
expect allow "run-start autoSprint" "$LIMITS" "$S" Bash "bash scripts/run-start.sh autoSprint"
node -e 'const f=process.argv[1],j=JSON.parse(require("fs").readFileSync(f));j.startedAt-=361*60000;require("fs").writeFileSync(f,JSON.stringify(j))' "$QARIAH_RUN_STATE_DIR/$S.json"
expect deny "wall clock over 360 min" "$LIMITS" "$S" Bash "git log -1" "" "the wall clock"
expect allow "wall clock: run-end.sh allowed" "$LIMITS" "$S" Bash "bash scripts/run-end.sh autoSprint STOPPED-LIMIT"

S=test-sched-3
expect allow "run-start triage" "$LIMITS" "$S" Bash "bash scripts/run-start.sh triage"
echo 'not json' >"$QARIAH_RUN_STATE_DIR/$S.json"
expect deny "unreadable state → fail closed" "$LIMITS" "$S" Bash "git status" "" "RUN STATE unreadable"
expect allow "unreadable state: run-end.sh allowed" "$LIMITS" "$S" Bash "bash scripts/run-end.sh triage FAILED"

S=test-sched-4
expect allow "run-start drafts (second run)" "$LIMITS" "$S" Bash "bash scripts/run-start.sh drafts"
expect deny "gradlew needs the build bound (45)" "$LIMITS" "$S" Bash "cd android && ./gradlew assembleRelease" "" "bounded.sh 45"
expect allow "archive script is exempt" "$LIMITS" "$S" Bash "bash scripts/android-archive.sh --bundle"
expect allow "heredoc body is not a command" "$LIMITS" "$S" Bash "git commit -F - <<'EOF'
jest passes
EOF"
expect allow "run-end drafts" "$LIMITS" "$S" Bash "bash scripts/run-end.sh drafts DONE"

S=test-sched-6
expect allow "run-start auditor" "$LIMITS" "$S" Bash "bash scripts/run-start.sh auditor"
grep -q '"task": "auditor"' "$QARIAH_RUN_STATE_DIR/$S.json" && ok "auditor state file" || bad "auditor state file" "missing"
for tree in ".claude/worktrees/qariah-v2-deployment-pipeline-2b5dd4" "\$d" "\$HOME/claude/qariah-v2/.claude/worktrees/agent-1/../live"; do
  expect deny "another tree: git worktree remove $tree" "$LIMITS" "$S" Bash "git -C ~/claude/qariah-v2 worktree remove --force $tree" "" "WORKTREE"
done
expect deny "another tree: xargs hides the target" "$LIMITS" "$S" Bash "git worktree list | xargs git worktree remove" "" "WORKTREE"
expect deny "another tree: rm -rf" "$LIMITS" "$S" Bash "rm -rf ~/claude/qariah-v2/.claude/worktrees/live-session" "" "WORKTREE"
expect deny "another tree: rm in a loop" "$LIMITS" "$S" Bash 'for d in .claude/worktrees/*; do rm -rf "$d"; done' "" "WORKTREE"
expect allow "own tree: the audit tree" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-v2-audit-1a2b3c4d"
expect allow "own tree: an agent tree" "$LIMITS" "$S" Bash "git worktree remove .claude/worktrees/agent-a3d77ac3"
expect allow "own tree: build output in an agent tree" "$LIMITS" "$S" Bash "rm -rf .claude/worktrees/agent-a3d77ac3/android/build"
expect allow "rm -rf with no worktree in the command" "$LIMITS" "$S" Bash "rm -rf android/build"
expect allow "run-end auditor" "$LIMITS" "$S" Bash "bash scripts/run-end.sh auditor SKIPPED"
expect allow "run-start promoter" "$LIMITS" "$S" Bash "bash scripts/run-start.sh promoter"
expect allow "run-end promoter" "$LIMITS" "$S" Bash "bash scripts/run-end.sh promoter DONE 3790"

# #1211: the train removes its own tree ../qariah-v2-train-<date> (and -2, and the bisect
# tree), only beside the main checkout. The main checkout of this fixture is $P, so the
# parent folder is $work. JSON_CWD sets the session's folder of the hook input.
S=test-sched-7
expect allow "run-start autoSprint (the train)" "$LIMITS" "$S" Bash "bash scripts/run-start.sh autoSprint"
for t in qariah-v2-train-2026-11-27 qariah-v2-train-2026-11-27-2 qariah-v2-bisect-2026-11-27 qariah-v2-bisect-2026-11-27-3; do
  JSON_CWD="$P" expect allow "train: git worktree remove ../$t" "$LIMITS" "$S" Bash "git worktree remove --force ../$t"
done
JSON_CWD="$P" expect allow "train: the absolute path" "$LIMITS" "$S" Bash "git worktree remove --force $work/qariah-v2-train-2026-11-26"
expect allow "train: git -C <main checkout> with a relative path" "$LIMITS" "$S" Bash "git -C $P worktree remove --force ../qariah-v2-train-2026-11-25"
expect allow "train: cd <main checkout> && git worktree remove" "$LIMITS" "$S" Bash "cd $P && git worktree remove --force ../qariah-v2-train-2026-11-24"
JSON_CWD="$work/qariah-v2-audit-abcd1234" expect allow "train: from a sibling tree" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-v2-train-2026-11-23"
JSON_CWD="$P" expect allow "train: train-tree.mjs end" "$LIMITS" "$S" Bash "node scripts/train-tree.mjs end --tree=../qariah-v2-train-2026-11-27"
trainwt="$(node -e 'process.stdout.write(require(process.argv[1]).train.worktree.replace("{YYYY-MM-DD}","2026-11-28"))' "$top/docs/operations/auto-sprint-policy.json")"
JSON_CWD="$P" expect allow "train: the tree name of the policy ($trainwt)" "$LIMITS" "$S" Bash "git worktree remove --force $trainwt"
mkdir -p "$work/qariah-wt/live" "$P/.claude/worktrees/agent-x"
ln -s "$work/qariah-wt/live" "$work/qariah-v2-train-2026-11-20"
JSON_CWD="$P" expect deny "train name: a session worktree under .claude/worktrees/" "$LIMITS" "$S" Bash "git worktree remove --force .claude/worktrees/qariah-v2-train-2026-11-27" "" "WORKTREE"
JSON_CWD="$P" expect deny "train name: an absolute path under .claude/worktrees/" "$LIMITS" "$S" Bash "git worktree remove --force $P/.claude/worktrees/qariah-v2-train-2026-11-27" "" "WORKTREE"
JSON_CWD="$P/.claude/worktrees/agent-x" expect deny "train name: ../ from a session tree lands in .claude/worktrees/" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-v2-train-2026-11-27" "" "WORKTREE"
JSON_CWD="$P" expect deny "a session worktree under .claude/worktrees/" "$LIMITS" "$S" Bash "git worktree remove --force .claude/worktrees/live-session" "" "WORKTREE"
JSON_CWD="$P" expect deny "a qariah-wt tree" "$LIMITS" "$S" Bash "git worktree remove --force ~/claude/qariah-wt/train-teardown-digest-merge" "" "WORKTREE"
JSON_CWD="$P" expect deny "train name: a tree in qariah-wt/" "$LIMITS" "$S" Bash "git worktree remove --force $work/qariah-wt/qariah-v2-train-2026-11-27" "" "WORKTREE"
JSON_CWD="$P" expect deny "train name: ../qariah-wt/ beside the main checkout" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-wt/qariah-v2-train-2026-11-27" "" "WORKTREE"
JSON_CWD="$P" expect deny "train name: a link to a session tree" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-v2-train-2026-11-20" "" "WORKTREE"
JSON_CWD="$P" expect deny ".. escapes: ../../qariah-v2-train-<date>" "$LIMITS" "$S" Bash "git worktree remove --force ../../qariah-v2-train-2026-11-27" "" "WORKTREE"
JSON_CWD="$P" expect deny ".. escapes: the train tree, then .. to the main checkout" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-v2-train-2026-11-27/../proj" "" "WORKTREE"
JSON_CWD="$P" expect deny ".. escapes: the train tree, then ../../x" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-v2-train-2026-11-27/../../x" "" "WORKTREE"
JSON_CWD="$P" expect deny "train: a glob" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-v2-train-*" "" "WORKTREE"
JSON_CWD="$P" expect deny "train: a variable" "$LIMITS" "$S" Bash 'git worktree remove --force ../qariah-v2-train-$d' "" "WORKTREE"
JSON_CWD="$P" expect deny "train: a name with no date" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-v2-train-latest" "" "WORKTREE"
JSON_CWD="$P" expect deny "train: cd - hides the folder" "$LIMITS" "$S" Bash "cd - && git worktree remove --force ../qariah-v2-train-2026-11-27" "" "WORKTREE"
JSON_CWD="$P" expect deny "train: a subshell cd hides the folder" "$LIMITS" "$S" Bash "(cd $P/.claude/worktrees/agent-x && git worktree remove --force ../qariah-v2-train-2026-11-27 )" "" "WORKTREE"
JSON_CWD="$P" expect deny "train: cd into a session tree, then ../" "$LIMITS" "$S" Bash "cd $P/.claude/worktrees/agent-x && git worktree remove --force ../qariah-v2-train-2026-11-27" "" "WORKTREE"
JSON_CWD="$P" expect deny "train: git -C <a session tree> with ../" "$LIMITS" "$S" Bash "git -C $P/.claude/worktrees/agent-x worktree remove --force ../qariah-v2-train-2026-11-27" "" "WORKTREE"
JSON_CWD="$P" expect deny "train tree and a session tree in one remove" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-v2-train-2026-11-27 .claude/worktrees/live-session" "" "WORKTREE"
# The hook and TRAIN_TREE_NAME and WORKER_TREE_NAME of scripts/lib/train.mjs (train-tree.mjs,
# prune-held-trees.mjs) must agree on each name.
for n in qariah-v2-train-2026-11-27 qariah-v2-train-2026-11-27-12 qariah-v2-bisect-2026-11-27 \
  qariah-v2-train-latest qariah-v2-train-2026-11-27-x qariah-v2-trains-2026-11-27 qariah-v2-bisect-2026-11 \
  qariah-v2-worker-ui qariah-v2-worker-ui-a11y-build qariah-v2-worker-issue-612 qariah-v2-worker-storage \
  qariah-v2-worker-UI qariah-v2-worker- qariah-v2-worker-ui- qariah-v2-worker-a--b qariah-v2-worker-a_b \
  qariah-v2-worker-x.y qariah-v2-workers-ui qariah-v2-worker; do
  lib="$(node --input-type=module -e "import {TRAIN_TREE_NAME, WORKER_TREE_NAME} from '$top/scripts/lib/train.mjs'; const n = process.argv[1]; process.stdout.write(TRAIN_TREE_NAME.test(n) || WORKER_TREE_NAME.test(n) ? 'allow' : 'deny')" "$n")"
  JSON_CWD="$P" expect "$lib" "names agree with lib/train.mjs: $n ($lib)" "$LIMITS" "$S" Bash "git worktree remove --force ../$n"
done
expect allow "run-end autoSprint" "$LIMITS" "$S" Bash "bash scripts/run-end.sh autoSprint DONE"

# #1217, gap 1: the scoped worker removes its own tree ../qariah-v2-worker-<bundle>
# (workers.worktree), with the rules of the train tree: only beside the main checkout.
# Gap 2: an rm -r is read by its target paths, not by the word "worktrees". The fixture
# registers worktrees of $P: two session trees, an own agent tree, a qariah-wt tree, a
# sibling with another name, a train tree and a worker tree. ~ is $work/home in the cases
# that set HOME.
S=test-sched-8
SES="$P/.claude/worktrees/live"
QWT="$work/qariah-wt/feature-x"
for t in "$SES" "$P/.claude/worktrees/live2" "$P/.claude/worktrees/agent-own1" "$QWT" \
  "$work/qariah-v2-feature-y" "$work/qariah-v2-train-2026-11-29" "$work/qariah-v2-worker-ui" \
  "$work/home/claude/qariah-wt/feature-z"; do
  g -C "$P" worktree add -q --detach "$t" qariah-main || bad "worktree fixture $t" "git setup failed"
done
mkdir -p "$work/scratch/x" "$work/qariah-v2-train-2026-11-29/android/app/build"
ln -s "$SES" "$work/qariah-v2-worker-lnk"
ln -s "$SES" "$work/link-live"
expect allow "interactive: rm -rf of a session worktree is not policed" "$LIMITS" "$S" Bash "rm -rf $SES"
expect allow "run-start worker" "$LIMITS" "$S" Bash "bash scripts/run-start.sh worker"
export JSON_CWD="$P"
# Gap 1: the worker tree.
expect allow "worker: git worktree remove ../qariah-v2-worker-ui" "$LIMITS" "$S" Bash "git worktree remove ../qariah-v2-worker-ui"
expect allow "worker: a bundle name with hyphens, --force" "$LIMITS" "$S" Bash "git worktree remove --force ../qariah-v2-worker-ui-a11y-build"
expect allow "worker: git -C <main checkout>" "$LIMITS" "$S" Bash "git -C $P worktree remove ../qariah-v2-worker-storage"
expect allow "worker: the absolute path" "$LIMITS" "$S" Bash "git worktree remove $work/qariah-v2-worker-issue-612"
workerwt="$(node -e 'process.stdout.write(require(process.argv[1]).workers.worktree.replace("{bundle}","storage"))' "$top/docs/operations/auto-sprint-policy.json")"
expect allow "worker: the tree name of the policy ($workerwt)" "$LIMITS" "$S" Bash "git worktree remove $workerwt"
expect allow "worker: rm -rf of its own tree" "$LIMITS" "$S" Bash "rm -rf ../qariah-v2-worker-ui"
expect deny "worker name: a session worktree under .claude/worktrees/" "$LIMITS" "$S" Bash "git worktree remove .claude/worktrees/qariah-v2-worker-ui" "" "WORKTREE"
expect deny "worker name: a tree in qariah-wt/" "$LIMITS" "$S" Bash "git worktree remove $work/qariah-wt/qariah-v2-worker-ui" "" "WORKTREE"
expect deny "worker name: a link to a session tree (git worktree remove)" "$LIMITS" "$S" Bash "git worktree remove ../qariah-v2-worker-lnk" "" "WORKTREE"
expect deny "worker name: a link to a session tree (rm -rf)" "$LIMITS" "$S" Bash "rm -rf ../qariah-v2-worker-lnk" "" "WORKTREE"
expect deny "worker: a glob" "$LIMITS" "$S" Bash "git worktree remove ../qariah-v2-worker-*" "" "WORKTREE"
expect deny "worker: a variable" "$LIMITS" "$S" Bash 'git worktree remove ../qariah-v2-worker-$b' "" "WORKTREE"
expect deny "worker: .. escapes to the main checkout" "$LIMITS" "$S" Bash "git worktree remove ../qariah-v2-worker-ui/../proj" "" "WORKTREE"
expect deny "worker: cd - hides the folder" "$LIMITS" "$S" Bash "cd - && git worktree remove ../qariah-v2-worker-ui" "" "WORKTREE"
expect deny "worker: a subshell cd hides the folder" "$LIMITS" "$S" Bash "(cd $SES && git worktree remove ../qariah-v2-worker-ui)" "" "WORKTREE"
expect deny "worker: a quoted cd into a session tree, then ../" "$LIMITS" "$S" Bash "cd \"$SES\" && git worktree remove ../qariah-v2-worker-ui" "" "WORKTREE"
expect deny "worker: git -C with a quoted session tree, then ../" "$LIMITS" "$S" Bash "git -C '$SES' worktree remove ../qariah-v2-worker-ui" "" "WORKTREE"
expect deny "worker: cd through a link, then ../ (the kernel follows the link)" "$LIMITS" "$S" Bash "cd $work/link-live && git worktree remove ../qariah-v2-worker-ui" "" "WORKTREE"
# Gap 2, allowed: own trees and the build output of a worktree (REGENERABLE of disk-purge.mjs).
expect allow "rm -rf: a build output in a train tree" "$LIMITS" "$S" Bash "rm -rf ../qariah-v2-train-2026-11-29/android/app/build"
expect allow "rm -rf: ios/Pods in the worker tree" "$LIMITS" "$S" Bash "rm -rf $work/qariah-v2-worker-ui/ios/Pods"
expect allow "rm -rf: a redirection is not a target" "$LIMITS" "$S" Bash "rm -rf ../qariah-v2-worker-ui/node_modules 2>/dev/null"
expect allow "rm -rf: an own agent tree" "$LIMITS" "$S" Bash "rm -rf .claude/worktrees/agent-own1"
expect allow "rm -rf: build output in an own agent tree" "$LIMITS" "$S" Bash "rm -rf .claude/worktrees/agent-own1/android/build"
expect allow "rm -rf: a folder outside every worktree" "$LIMITS" "$S" Bash "rm -rf $work/scratch/x"
expect allow "rm -rf: a glob outside every worktree (DerivedData)" "$LIMITS" "$S" Bash "rm -rf ~/Library/Developer/Xcode/DerivedData/Qariah-*"
expect allow "git rm -r is not rm" "$LIMITS" "$S" Bash "git rm -r -q --cached scripts"
expect allow "rm -f (not recursive) in the main checkout" "$LIMITS" "$S" Bash "rm -f $P/scripts/x.log"
regen="$(node --input-type=module -e "import {REGENERABLE} from '$top/scripts/disk-purge.mjs'; process.stdout.write(REGENERABLE.join(' '))")"
[ -n "$regen" ] || bad "REGENERABLE of disk-purge.mjs" "cannot read it"
for rel in $regen; do
  expect allow "build output of a session tree: $rel (disk-purge.mjs)" "$LIMITS" "$S" Bash "rm -rf $SES/$rel"
  expect allow "build output of a qariah-wt tree: $rel/x (disk-purge.mjs)" "$LIMITS" "$S" Bash "rm -rf $QWT/$rel/x"
  expect deny "build output of the main checkout: $rel (disk-purge.mjs keeps it)" "$LIMITS" "$S" Bash "rm -rf $P/$rel" "" "WORKTREE"
done
for rel in android/app/src ios/Podfile build app/build android ios node_modules-old ios/Pods-x; do
  expect deny "not build output: $rel in a qariah-wt tree" "$LIMITS" "$S" Bash "rm -rf $QWT/$rel" "" "WORKTREE"
done
# Gap 2, denied.
expect deny "rm -rf: a session worktree under .claude/worktrees/" "$LIMITS" "$S" Bash "rm -rf .claude/worktrees/live" "" "WORKTREE"
expect deny "rm -rf: a path in a session worktree" "$LIMITS" "$S" Bash "rm -rf $P/.claude/worktrees/live2/src" "" "WORKTREE"
expect deny "rm -rf: a qariah-wt tree" "$LIMITS" "$S" Bash "rm -rf $QWT" "" "WORKTREE"
HOME="$work/home" expect deny "rm -rf: ~/claude/qariah-wt/<tree>" "$LIMITS" "$S" Bash "rm -rf ~/claude/qariah-wt/feature-z" "" "WORKTREE"
expect deny "rm -rf: ../qariah-v2-<x> beside the main checkout" "$LIMITS" "$S" Bash "rm -rf ../qariah-v2-feature-y" "" "WORKTREE"
expect deny "rm -rf: the main checkout" "$LIMITS" "$S" Bash "rm -rf $P" "" "WORKTREE"
expect deny "rm -rf: . in the main checkout" "$LIMITS" "$S" Bash "rm -rf ." "" "WORKTREE"
expect deny "rm -rf: ../proj, the main checkout" "$LIMITS" "$S" Bash "rm -rf ../proj" "" "WORKTREE"
expect deny "rm -rf: a path in the main checkout" "$LIMITS" "$S" Bash "rm -rf scripts" "" "WORKTREE"
expect deny "rm -rf: a folder that holds worktrees" "$LIMITS" "$S" Bash "rm -rf $work/qariah-wt" "" "WORKTREE"
expect deny "rm -rf: a folder that holds the main checkout" "$LIMITS" "$S" Bash "rm -rf $work" "" "WORKTREE"
expect deny "rm -rf: a link to a session tree" "$LIMITS" "$S" Bash "rm -rf $work/link-live/" "" "WORKTREE"
expect deny "rm -rf: link/.. goes to the parent of the target" "$LIMITS" "$S" Bash "rm -rf $work/link-live/../live2" "" "WORKTREE"
expect deny "rm -rf: a glob of qariah-wt trees" "$LIMITS" "$S" Bash "rm -rf $work/qariah-wt/*" "" "WORKTREE"
expect deny "rm -rf: a glob beside the main checkout" "$LIMITS" "$S" Bash "rm -rf ../qariah-v2-*" "" "WORKTREE"
expect deny "rm -rf: a glob of session trees" "$LIMITS" "$S" Bash "rm -rf .claude/worktrees/li*" "" "WORKTREE"
expect deny "rm -rf: a glob with .. after it" "$LIMITS" "$S" Bash "rm -rf $work/scratch/*/../../qariah-wt" "" "WORKTREE"
expect deny "rm -rf: a variable" "$LIMITS" "$S" Bash 'rm -rf ../qariah-v2-$x' "" "WORKTREE"
expect deny "rm -rf: a variable in double quotes" "$LIMITS" "$S" Bash 'rm -rf "$HOME/claude/qariah-wt/x"' "" "WORKTREE"
expect deny "rm -rf: a command substitution" "$LIMITS" "$S" Bash 'rm -rf $(cat trees.txt)' "" "WORKTREE"
expect deny "rm -rf: a quoted path is read" "$LIMITS" "$S" Bash "rm -rf \"$QWT\"" "" "WORKTREE"
expect deny "rm --recursive spelled out" "$LIMITS" "$S" Bash "rm --recursive --force $QWT" "" "WORKTREE"
for f in -fr -Rf -fR "-r -f" "-f -R" -rfv; do
  expect deny "rm $f: a qariah-wt tree" "$LIMITS" "$S" Bash "rm $f $QWT" "" "WORKTREE"
done
expect deny "rm -rf: an allowed target and a session tree in one rm" "$LIMITS" "$S" Bash "rm -rf ../qariah-v2-worker-ui/node_modules .claude/worktrees/live" "" "WORKTREE"
expect deny "/bin/rm -rf" "$LIMITS" "$S" Bash "/bin/rm -rf $QWT" "" "WORKTREE"
expect deny '\rm -rf' "$LIMITS" "$S" Bash "\\rm -rf $QWT" "" "WORKTREE"
expect deny "rm -rf in a loop body" "$LIMITS" "$S" Bash "for t in a b; do rm -rf $QWT; done" "" "WORKTREE"
expect deny "rm -rf after a cd" "$LIMITS" "$S" Bash "cd $work && rm -rf qariah-wt/feature-x" "" "WORKTREE"
expect deny "rm -rf: a relative path in a subshell" "$LIMITS" "$S" Bash "(cd $work && rm -rf scratch/x)" "" "WORKTREE"
expect deny "rm -rf in bash -c" "$LIMITS" "$S" Bash "bash -c 'rm -rf $QWT'" "" "WORKTREE"
expect deny "xargs rm -rf: the targets cannot be read" "$LIMITS" "$S" Bash "git worktree list --porcelain | xargs rm -rf" "" "WORKTREE"
expect deny "find -exec rm -rf" "$LIMITS" "$S" Bash "find $work/qariah-wt -maxdepth 1 -exec rm -rf {} +" "" "WORKTREE"
unset JSON_CWD
expect allow "run-end worker" "$LIMITS" "$S" Bash "bash scripts/run-end.sh worker DONE"

S=test-sched-5
QARIAH_POLICY_FILE="$work/missing.json" expect deny "no policy → run-start denied (fail closed)" "$LIMITS" "$S" Bash "bash scripts/run-start.sh drafts" "" "cannot read runLimits"

# ---------------------------------------------------------------------------------------
# Graph v2 Gate 1: in an interactive session, an edit in a Qariah worktree needs
# .claude/.work-order. Records paths, ignored paths and scheduled runs are allowed.
echo "work-order hook (Graph v2 Gate 1)"
WO="$here/qariah-work-order.sh"
unset QARIAH_RUN_STATE_DIR QARIAH_POLICY_FILE
W="$work/wo-tree"
g init -q "$W" && g -C "$W" remote add origin https://example.invalid/omar-zarka/qariah-v2.git \
  && printf '.claude/*\nbuild/\n' >"$W/.gitignore" && g -C "$W" add .gitignore && g -C "$W" commit -q -m fixture \
  || bad "work-order fixture" "git setup failed"
O="$work/other-repo"
g init -q "$O" && g -C "$O" remote add origin https://example.invalid/someone/else.git || bad "other fixture" "git setup failed"
mkdir -p "$work/no-git"
export CLAUDE_PROJECT_DIR="$W"
export CLAUDE_CODE_SESSION_ATTENDED=1
export QARIAH_WORK_ORDER_WARN_DIR="$work/wo-warn"
# The deny cases run in deny mode (the mode of the later PR). The warn mode is checked below.
export QARIAH_WORK_ORDER_MODE=deny
ed() { printf '{"file_path":"%s","old_string":"a","new_string":"b"}' "$1"; }
wr() { printf '{"file_path":"%s","content":"x"}' "$1"; }
expect deny "no order: Edit a component" "$WO" wo1 Edit "$(ed "$W/components/x.tsx")" "" "WORK ORDER"
expect deny "no order: the reason names work-start" "$WO" wo1 Write "$(wr "$W/scripts/new.mjs")" "" "work-start.mjs"
expect deny "no order: MultiEdit" "$WO" wo1 MultiEdit "$(ed "$W/app/a.tsx")" "" "WORK ORDER"
expect deny "no order: NotebookEdit" "$WO" wo1 NotebookEdit "{\"notebook_path\":\"$W/lab/n.ipynb\",\"new_source\":\"x\"}" "" "WORK ORDER"
expect deny "no order: CLAUDE.md is not a records path" "$WO" wo1 Edit "$(ed "$W/CLAUDE.md")" "" "WORK ORDER"
expect deny "no order: the policy JSON in docs/ is not a records path" "$WO" wo1 Edit "$(ed "$W/docs/operations/auto-sprint-policy.json")" "" "WORK ORDER"
expect deny "no order: docs/../scripts is not a records path" "$WO" wo1 Write "$(wr "$W/docs/../scripts/x.mjs")" "" "WORK ORDER"
expect allow "records: a docs page" "$WO" wo1 Write "$(wr "$W/docs/operations/x.md")"
expect allow "records: a planning file" "$WO" wo1 Write "$(wr "$W/planning/digests/2026-11-26.md")"
expect allow "records: TECH_DEBT.md" "$WO" wo1 Edit "$(ed "$W/TECH_DEBT.md")"
expect allow "records: an ndjson ledger" "$WO" wo1 Edit "$(ed "$W/docs/operations/lessons.ndjson")"
expect allow "ignored: build output" "$WO" wo1 Write "$(wr "$W/build/out.txt")"
expect allow "ignored: .claude state" "$WO" wo1 Write "$(wr "$W/.claude/.work-order")"
expect allow "another repository" "$WO" wo1 Edit "$(ed "$O/src/a.ts")"
expect allow "a path outside git" "$WO" wo1 Write "$(wr "$work/no-git/x.md")"
expect allow "a Read is not matched" "$WO" wo1 Read "{\"file_path\":\"$W/components/x.tsx\"}"
out="$(printf 'not json' | bash "$WO" 2>&1)" && ok "input that does not parse: allow" || bad "input that does not parse: allow" "$out"
mkdir -p "$W/.claude/.run-state" && echo '{}' >"$W/.claude/.run-state/wo-sched.json"
expect allow "scheduled: a run-state file for the session" "$WO" wo-sched Edit "$(ed "$W/components/x.tsx")"
expect deny "scheduled: another session's run-state does not count" "$WO" wo1 Edit "$(ed "$W/components/x.tsx")" "" "WORK ORDER"
echo '{}' >"$W/.claude/.run-state/wo-ended.last.json"
expect allow "scheduled: a run that ended (.last.json)" "$WO" wo-ended Edit "$(ed "$W/components/x.tsx")"
touch "$W/.claude/.autonomous-run"
expect allow "scheduled: the autonomous marker" "$WO" wo1 Edit "$(ed "$W/components/x.tsx")"
rm -f "$W/.claude/.autonomous-run"
CLAUDE_CODE_SESSION_ATTENDED=0 expect allow "scheduled: an unattended session" "$WO" wo1 Edit "$(ed "$W/components/x.tsx")"
echo 'garbage' >"$W/.claude/.work-order"
expect deny "a .work-order that holds no number" "$WO" wo1 Edit "$(ed "$W/components/x.tsx")" "" "WORK ORDER"
echo '1234' >"$W/.claude/.work-order"
expect allow "with a work order: Edit a component" "$WO" wo1 Edit "$(ed "$W/components/x.tsx")"
expect allow "with a work order: Write a script" "$WO" wo1 Write "$(wr "$W/scripts/new.mjs")"
WT="$work/wo-second"
g -C "$W" worktree add -q -b second "$WT" >/dev/null 2>&1 || bad "second worktree" "git setup failed"
expect deny "a second worktree needs its own work order" "$WO" wo1 Edit "$(ed "$WT/components/x.tsx")" "" "WORK ORDER"
# Warn mode (MODE='warn' in the hook today): allow, and tell the session once.
rm -f "$W/.claude/.work-order"
export QARIAH_WORK_ORDER_MODE=warn
wo_out() { json wo-warn Edit "$(ed "$1")" | bash "$WO" 2>/dev/null; }
o1="$(wo_out "$W/components/x.tsx")"; rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$o1" | grep -q '"additionalContext"' && printf '%s' "$o1" | grep -q 'work-start' \
  && ok "warn mode: the first edit goes through with the message" || bad "warn mode: the first edit" "rc=$rc out=$o1"
o2="$(wo_out "$W/components/y.tsx")"; rc=$?
[ "$rc" -eq 0 ] && [ -z "$o2" ] && ok "warn mode: the second edit is silent" || bad "warn mode: the second edit is silent" "rc=$rc out=$o2"
o3="$(wo_out "$W/docs/a.md")"
[ -z "$o3" ] && ok "warn mode: a records path has no message" || bad "warn mode: records" "$o3"
grep -q "^export const MODE = 'warn';" "$here/qariah-work-order.mjs" && ok "the hook ships in warn mode" || bad "the hook ships in warn mode" "MODE is not 'warn'"
unset CLAUDE_CODE_SESSION_ATTENDED QARIAH_WORK_ORDER_MODE QARIAH_WORK_ORDER_WARN_DIR

# ---------------------------------------------------------------------------------------
echo "publish guard — the full build-tree suite (qariah-publish-guard.test.sh)"
unset QARIAH_RUN_STATE_DIR QARIAH_POLICY_FILE CLAUDE_PROJECT_DIR
if out="$(bash "$here/qariah-publish-guard.test.sh" 2>&1)"; then
  ok "qariah-publish-guard.test.sh ($(printf '%s' "$out" | tail -1))"
else
  bad "qariah-publish-guard.test.sh" "$(printf '%s' "$out" | grep -E '^(FAIL|not ok)|failed' | head -5)"
fi

echo "notify-owner-queue — the hook of the Notification, StopFailure and SessionEnd events"
if out="$(bash "$here/notify-owner-queue.test.sh" 2>&1)"; then
  ok "notify-owner-queue.test.sh ($(printf '%s' "$out" | tail -1))"
else
  bad "notify-owner-queue.test.sh" "$(printf '%s' "$out" | grep -E '^  FAIL' -A1 | head -6)"
fi

echo
echo "test-guards: $pass passed, $failn failed"
[ "$failn" -eq 0 ]
