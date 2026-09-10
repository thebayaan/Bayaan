#!/usr/bin/env bash
# Tests for qariah-publish-guard.sh.
#
#   bash .claude/hooks/qariah-publish-guard.test.sh              # test the live guard
#   bash .claude/hooks/qariah-publish-guard.test.sh /path/to/old # test another copy
#
# The suite pins issue #391: during an autonomous run the guard must judge an
# archive/publish command by the tree the command would ACTUALLY run in, not by the
# branch the session project dir happens to sit on. Running it against the pre-#391
# guard reproduces the false denial (case 1 fails).
#
# The fixtures are BUILT HERE, in a temp directory, rather than read from the ambient
# checkout. An earlier version resolved "main" and "sprint" from the enclosing repo's
# worktree list and skipped itself unless that repo happened to sit on qariah-main with
# a second worktree beside it. That is never true on a PR branch or in CI, so the suite
# silently passed by skipping in exactly the place it was meant to gate.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="${1:-$HERE/qariah-publish-guard.sh}"

[ -f "$GUARD" ] || { echo "no guard at $GUARD"; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 unavailable (the guard needs it)"; exit 0; }

# --- fixtures: throwaway repos standing in for the main checkout and a sprint tree ---
FIX="$(mktemp -d "${TMPDIR:-/tmp}/qariah-guard-test.XXXXXX")"
OUT="$FIX/out"
trap 'rm -rf "$FIX"' EXIT

MAIN="$FIX/main"
WT="$FIX/sprint"
NOGIT="$FIX/not-a-repo"
mkdir -p "$MAIN/scripts" "$WT/scripts" "$NOGIT"

for d in "$MAIN" "$WT"; do
  git -C "$d" init -q
  git -C "$d" config user.email t@example.com
  git -C "$d" config user.name t
  : >"$d/scripts/ios-archive.sh"
  : >"$d/scripts/android-archive.sh"
  : >"$d/scripts/android-upload-play.sh"
  git -C "$d" add -A
  git -C "$d" commit -qm init
done
git -C "$MAIN" branch -M qariah-main
git -C "$WT"   branch -M qariah-main          # so the sprint tree can also resolve qariah-main
git -C "$WT"   checkout -qb auto/2026-09-08
# Give the sprint branch a commit of its own. A sprint tree whose HEAD happens to EQUAL
# the qariah-main commit is production by content, and the guard denies it on purpose --
# so a fixture without this commit tests the wrong thing.
: >"$WT/sprint-work.txt"
git -C "$WT" add -A
git -C "$WT" commit -qm "sprint work"

MAIN_BRANCH="$(git -C "$MAIN" rev-parse --abbrev-ref HEAD)"
WT_BRANCH="$(git -C "$WT" rev-parse --abbrev-ref HEAD)"

echo "guard : $GUARD"
echo "main  : $MAIN ($MAIN_BRANCH)"
echo "sprint: $WT ($WT_BRANCH)"
echo

PASS=0; FAIL=0; RC=0

run() { # $1=command  $2=cwd  $3=autonomous(1)|plain(0)
  local payload
  payload="$(QP_C="$1" QP_W="$2" python3 -c 'import os,json;print(json.dumps({"session_id":"t","cwd":os.environ["QP_W"],"tool_name":"Bash","tool_input":{"command":os.environ["QP_C"]}}))')"
  if [ "$3" = "1" ]; then
    printf '%s' "$payload" | CLAUDE_PROJECT_DIR="$MAIN" QARIAH_AUTONOMOUS=1 bash "$GUARD" >"$OUT" 2>&1
  else
    printf '%s' "$payload" | CLAUDE_PROJECT_DIR="$MAIN" env -u QARIAH_AUTONOMOUS bash "$GUARD" >"$OUT" 2>&1
  fi
  RC=$?
}

check() { # $1=name $2=expected rc $3=command $4=cwd $5=autonomous
  run "$3" "$4" "$5"
  if [ "$RC" = "$2" ]; then
    PASS=$((PASS+1)); printf 'ok   %s\n' "$1"
  else
    FAIL=$((FAIL+1))
    printf 'FAIL %s\n       expected exit %s, got %s\n       cmd: %s\n       out: %s\n' \
      "$1" "$2" "$RC" "$3" "$(head -c 300 "$OUT")"
  fi
}

# --- the two cases issue #391 is about ---------------------------------------------
check "worktree-scoped archive is ALLOWED while main sits on qariah-main" 0 \
  "cd $WT && bash scripts/ios-archive.sh --internal" "$MAIN" 1

check "archive from qariah-main is DENIED" 2 \
  "cd $MAIN && bash scripts/ios-archive.sh --internal" "$MAIN" 1

# --- the tree really is read from the command, not the project dir ------------------
check "archive with no cd, cwd on main, is DENIED" 2 \
  "bash scripts/ios-archive.sh" "$MAIN" 1

check "archive named by absolute path into the sprint tree is ALLOWED" 0 \
  "bash $WT/scripts/ios-archive.sh" "$MAIN" 1

check "play upload from the sprint tree is ALLOWED" 0 \
  "cd $WT && ./scripts/android-upload-play.sh --track internal" "$MAIN" 1

check "android archive from qariah-main is DENIED" 2 \
  "cd $MAIN && ./scripts/android-archive.sh" "$MAIN" 1

check "last cd wins: main first, then sprint tree, is ALLOWED" 0 \
  "cd $MAIN && git fetch && cd $WT && bash scripts/ios-archive.sh" "$MAIN" 1

check "last cd wins: sprint tree first, then main, is DENIED" 2 \
  "cd $WT && cd $MAIN && bash scripts/ios-archive.sh" "$MAIN" 1

# --- detached HEAD (the scheduled-tasks worktree is detached on purpose) -------------
git -C "$WT" checkout -q --detach auto/2026-09-08
check "detached HEAD off a sprint commit is ALLOWED" 0 \
  "cd $WT && bash scripts/ios-archive.sh" "$MAIN" 1
git -C "$WT" checkout -q --detach qariah-main
check "detached HEAD sitting ON the qariah-main commit is DENIED" 2 \
  "cd $WT && bash scripts/ios-archive.sh" "$MAIN" 1
git -C "$WT" checkout -q auto/2026-09-08

# --- fail closed --------------------------------------------------------------------
check "archive in a non-git directory is DENIED (unresolvable tree)" 2 \
  "cd $NOGIT && bash ios-archive.sh" "$MAIN" 1

# --- read-only mention (second half of #391) ----------------------------------------
check "read-only grep that merely names the script is ALLOWED" 0 \
  "grep -n internal scripts/ios-archive.sh" "$MAIN" 1

check "chained command hiding behind a grep prefix is still DENIED" 2 \
  "grep -n internal scripts/ios-archive.sh && bash scripts/ios-archive.sh" "$MAIN" 1

# A MULTI-LINE command must never inherit the exemption from one benign line inside it.
# `grep -Eq` anchors ^ and $ per LINE, so before the 2026-09-09 fix either of these
# skipped the branch check entirely and let a PRODUCTION archive run from qariah-main.
check "archive hidden under a benign first line is DENIED" 2 \
  "cat scripts/ios-archive.sh
bash scripts/ios-archive.sh --internal" "$MAIN" 1

check "archive hidden above a benign last line is DENIED" 2 \
  "bash scripts/ios-archive.sh --internal
ls scripts/ios-archive.sh" "$MAIN" 1

check "multi-line archive in the SPRINT tree is still ALLOWED" 0 \
  "cd $WT
bash scripts/ios-archive.sh --internal" "$MAIN" 1

# --- everything the guard already enforced ------------------------------------------
check "--public-beta is DENIED in autonomous mode" 2 \
  "cd $WT && bash scripts/ios-archive.sh --public-beta" "$MAIN" 1

check "--prod is DENIED in autonomous mode" 2 \
  "cd $WT && bash scripts/android-upload-play.sh --prod" "$MAIN" 1

check "force-push is DENIED in every mode" 2 \
  "git push --force origin qariah-main" "$MAIN" 0

check "--no-verify is DENIED in every mode" 2 \
  "git commit --no-verify -m x" "$MAIN" 0

check "git commit --amend is DENIED in every mode" 2 \
  "git commit --amend -m x" "$MAIN" 0

check "archive from qariah-main outside an autonomous run is ALLOWED" 0 \
  "cd $MAIN && bash scripts/ios-archive.sh" "$MAIN" 0

echo
echo "passed $PASS, failed $FAIL"
[ "$FAIL" = 0 ]
