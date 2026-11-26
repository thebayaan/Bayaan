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
# It also pins issue #397, the two bypasses /security-review found in the FIRST fix
# for #391. Those matter more than #391 did, and the asymmetry is the point: #391 was
# an over-broad denial, which is wrong but fails closed, while #397 let a PRODUCTION
# archive run from qariah-main. Every #397 case therefore asserts a DENY, and several
# assert it for shapes a human would call harmless (a pipe, a redirection, a third
# command). That is deliberate -- a denied over-complex command costs one retry, and
# an allowed one costs a production release. Twelve of these cases fail against the
# pre-#397 guard; a case that passes against both guards tests nothing.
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

check "play upload from the sprint tree is ALLOWED" 0 \
  "cd $WT && ./scripts/android-upload-play.sh --track internal" "$MAIN" 1

check "android archive from qariah-main is DENIED" 2 \
  "cd $MAIN && ./scripts/android-archive.sh" "$MAIN" 1

# --- issue #397, vuln 1: the guard and the script must agree on "the tree" -----------
# This shape used to be a PASSING "…is ALLOWED" case, and that is exactly what made it a
# bypass. ios-archive.sh chose prod-vs-beta from the PROCESS CWD (a bare `git rev-parse`)
# and patched a cwd-relative pbxproj, while the guard read the SCRIPT's directory. So the
# guard saw the sprint branch, the script saw qariah-main, and a PRODUCTION build shipped.
# ios-archive.sh is anchored to its own SCRIPT_DIR now, but the guard no longer trusts
# either candidate alone: it denies when EITHER the cwd or the script's tree is
# qariah-main. Cost of the deny is one retry with a `cd`.
check "absolute-path archive into the sprint tree, run FROM main, is DENIED (#397 v1)" 2 \
  "bash $WT/scripts/ios-archive.sh" "$MAIN" 1

check "absolute-path archive into MAIN, run from the sprint tree, is DENIED (#397 v1)" 2 \
  "cd $WT && bash $MAIN/scripts/ios-archive.sh" "$MAIN" 1

check "absolute-path archive where BOTH trees are the sprint tree is ALLOWED" 0 \
  "cd $WT && bash $WT/scripts/ios-archive.sh --internal" "$MAIN" 1

# A VAR=value prefix cannot change directory or run anything, and
# `VERIFY_FIX=1 ./scripts/ios-archive.sh` is the documented version-drift recovery.
check "a VAR=value prefix on the archive is ALLOWED from the sprint tree" 0 \
  "cd $WT && VERIFY_FIX=1 ./scripts/ios-archive.sh --upload -y" "$MAIN" 1

check "a VAR=value prefix on the archive is DENIED from qariah-main" 2 \
  "cd $MAIN && VERIFY_FIX=1 ./scripts/ios-archive.sh --upload -y" "$MAIN" 1

check "a command prefix that is not an assignment is DENIED" 2 \
  "cd $WT && nohup bash scripts/ios-archive.sh" "$MAIN" 1

# --- issue #397, vuln 2: the resolver simulated the shell, and the shell won ---------
# All four were verified ALLOWED against the #395 guard with the payload cwd on
# qariah-main. The relative ./scripts/… then ran in the REAL cwd and selected production.
# The guard no longer models control flow at all: it accepts one optional leading `cd`
# plus one archive invocation, and denies every other shape.
check "a cd that is an argument to echo is DENIED (#397 v2a)" 2 \
  "echo cd $WT && bash ./scripts/ios-archive.sh --upload -y" "$MAIN" 1

check "a cd that never executes is DENIED (#397 v2b)" 2 \
  "false && cd $WT ; bash ./scripts/ios-archive.sh --upload -y" "$MAIN" 1

check "a cd that dies with its subshell is DENIED (#397 v2c)" 2 \
  "( cd $WT && ls ) ; bash ./scripts/ios-archive.sh --upload -y" "$MAIN" 1

check "a second archive after an honest cd back to main is DENIED (#397 v2d)" 2 \
  "cd $WT && bash ./scripts/ios-archive.sh -y ; cd $MAIN && bash ./scripts/ios-archive.sh --upload -y" "$MAIN" 1

# The guard resolves paths textually, so a symlink is a way to make a tree LOOK like a
# sprint worktree. `git -C` follows it, which is why the branch read is what decides.
ln -s "$MAIN" "$FIX/looks-like-a-sprint-tree"
check "a cd through a symlink onto main is DENIED" 2 \
  "cd $FIX/looks-like-a-sprint-tree && bash scripts/ios-archive.sh --upload -y" "$MAIN" 1

# The hook payload's cwd is supplied by the runtime; CLAUDE_PROJECT_DIR is only the
# fallback. A friendlier project dir must never override where the command actually runs.
check "the hook cwd wins over a friendlier CLAUDE_PROJECT_DIR" 2 \
  "bash scripts/ios-archive.sh --upload -y" "$MAIN" 1

# --- other shapes the guard cannot evaluate: all fail closed ------------------------
check "a bash -c wrapper around cd + archive is DENIED" 2 \
  "bash -c \"cd $WT && bash scripts/ios-archive.sh\"" "$MAIN" 1

check "two archives, BOTH in the sprint tree, is DENIED (one archive per command)" 2 \
  "cd $WT && bash scripts/ios-archive.sh && bash scripts/ios-archive.sh" "$MAIN" 1

check "xargs feeding the archive to bash is DENIED" 2 \
  "echo scripts/ios-archive.sh | xargs bash" "$MAIN" 1

check "a pipe around the archive is DENIED" 2 \
  "cd $WT && bash scripts/ios-archive.sh --internal | tee out.log" "$MAIN" 1

check "a redirection around the archive is DENIED" 2 \
  "cd $WT && bash scripts/ios-archive.sh --internal > out.log 2>&1" "$MAIN" 1

check "a command-substituted cd target is DENIED" 2 \
  "cd \$(echo $WT) && bash scripts/ios-archive.sh" "$MAIN" 1

check "a backgrounded archive is DENIED" 2 \
  "cd $WT && bash scripts/ios-archive.sh --internal &" "$MAIN" 1

check "a cd to a directory that does not exist is DENIED" 2 \
  "cd $FIX/no-such-tree ; bash scripts/ios-archive.sh" "$MAIN" 1

# The hook's environment is not the command's shell environment. A variable the guard
# cannot see must never be assumed to expand to a safe tree.
check "an unexpanded \$VAR cd target is DENIED" 2 \
  'cd $SPRINT_TREE && bash scripts/ios-archive.sh' "$MAIN" 1

check "three commands with the archive last is DENIED" 2 \
  "cd $MAIN && git fetch && cd $WT && bash scripts/ios-archive.sh" "$MAIN" 1

check "two cds ending on main is DENIED" 2 \
  "cd $WT && cd $MAIN && bash scripts/ios-archive.sh" "$MAIN" 1

# --- detached HEAD (the scheduled-tasks worktree is detached on purpose) -------------
git -C "$WT" checkout -q --detach auto/2026-09-08
check "detached HEAD off a sprint commit is ALLOWED" 0 \
  "cd $WT && bash scripts/ios-archive.sh" "$MAIN" 1
git -C "$WT" checkout -q --detach qariah-main
check "detached HEAD sitting ON the qariah-main commit is DENIED" 2 \
  "cd $WT && bash scripts/ios-archive.sh" "$MAIN" 1
git -C "$WT" checkout -q auto/2026-09-08

# --- 2026-11-01: the Play beta track is the public beta on Android ---------------------
check "a Play upload to the beta track is DENIED with no approval" 2 \
  "cd $WT && bash scripts/android-upload-play.sh --track=beta build/x.aab" "$MAIN" 1
check "an archive that uploads to the beta track is DENIED with no approval" 2 \
  "cd $WT && bash scripts/android-archive.sh --bundle --upload=beta" "$MAIN" 1
check "the TestFlight group step is DENIED with no approval" 2 \
  "node scripts/testflight-public-beta.mjs --build=3790 --apply" "$MAIN" 1
check "the TestFlight status read is ALLOWED" 0 \
  "node scripts/testflight-public-beta.mjs --build=3790" "$MAIN" 1
check "the Play track read is ALLOWED" 0 \
  "node scripts/play-track.mjs beta" "$MAIN" 1
check "the cancel text is ALLOWED" 0 \
  "node scripts/owner-reply.mjs post --text='cancel 3790'" "$MAIN" 1
# The shell removes quotes and backslashes before the script sees the flag (review, 2026-11-01).
check "a quoted --public-beta is DENIED" 2 \
  "cd $WT && bash scripts/ios-archive.sh --upload --public-'beta' -y" "$MAIN" 1
check "a double-quoted --prod is DENIED" 2 \
  "cd $WT && bash scripts/ios-archive.sh --upload \"--prod\" -y" "$MAIN" 1
check "a quoted production track is DENIED" 2 \
  "cd $WT && bash scripts/android-upload-play.sh --track=\"production\" --status=draft x.aab" "$MAIN" 1
check "a backslash in --prod is DENIED" 2 \
  "cd $WT && bash scripts/ios-archive.sh --upload --pr\\od -y" "$MAIN" 1
check "a split workflow name is DENIED" 2 \
  "gh workflow run promote-beta-to-pro'd'.yml" "$MAIN" 1
check "a quoted approval text is DENIED" 2 \
  "gh api x -f body=\"owner-reply: 'go' public-beta 3790\"" "$MAIN" 1
check "a command with the approval text is DENIED" 2 \
  "gh api repos/x/y/issues/510/comments -f body='owner-reply: go public-beta 3790'" "$MAIN" 1
check "a command with the bare approval text is DENIED" 2 \
  "node scripts/owner-reply.mjs post --text='go prod 3790'" "$MAIN" 1

# --- 2026-11-01: the approval, with a stand-in for scripts/owner-reply.mjs -------------
# The fixture's script prints what a passing `promotion verify` prints, for the commit of
# the promote tree. A real run reads GitHub (scripts/__tests__/promotion-approval.test.mjs).
PROMO="$FIX/promote"
# bounded.sh is committed, as in the real repository: the guard compares each script that
# runs with its blob in HEAD (#1066 review).
: >"$MAIN/scripts/bounded.sh"
git -C "$MAIN" add scripts/bounded.sh
git -C "$MAIN" commit -qm bounded
git -C "$MAIN" worktree add -q --detach "$PROMO" qariah-main
APPR_SHA="$(git -C "$PROMO" rev-parse HEAD)"
git -C "$MAIN" config core.excludesFile /dev/null
# The guard compares the project's scripts with origin/qariah-main (proj_scripts_on_trunk), so
# the fixture commits each stub and moves its origin/qariah-main to that commit.
trunk_sync() {
  git -C "$MAIN" add -A scripts >/dev/null 2>&1
  git -C "$MAIN" commit -qm "fixture: stubs" >/dev/null 2>&1 || true
  git -C "$MAIN" update-ref refs/remotes/origin/qariah-main HEAD
}
write_verify() { # $1=exit code  $2=stdout
  cat >"$MAIN/scripts/owner-reply.mjs" <<NODE
console.log('$2'); process.exit($1);
NODE
  trunk_sync
}
write_verify 0 "public-beta 3790 $APPR_SHA"
check "approved: iOS public beta in the approved tree is ALLOWED" 0 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
check "approved: the same inside bounded.sh is ALLOWED" 0 \
  "cd $PROMO && bash scripts/bounded.sh 60 -- bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
check "approved: the production AAB with no upload is ALLOWED" 0 \
  "cd $PROMO && bash scripts/android-archive.sh --bundle --prod" "$MAIN" 1
check "approved: the Play beta upload is ALLOWED" 0 \
  "cd $PROMO && bash scripts/android-upload-play.sh --track=beta" "$MAIN" 1
check "approved: a Play beta upload of a named AAB is DENIED" 2 \
  "cd $PROMO && bash scripts/android-upload-play.sh --track=beta /old/qariah-3763.aab" "$MAIN" 1
check "approved: VERIFY_FIX before bounded.sh is ALLOWED" 0 \
  "cd $PROMO && VERIFY_FIX=1 bash scripts/bounded.sh 60 -- bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
check "approved: another variable before the publish is DENIED" 2 \
  "cd $PROMO && EVIL=1 bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
: >"$PROMO/scripts/changed-by-hand.sh"
check "approved: a tree with a changed script is DENIED" 2 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
rm -f "$PROMO/scripts/changed-by-hand.sh"
# #1066 review: a script that git status cannot see, a glob, and a broken index.
for mark in skip-worktree assume-unchanged; do
  git -C "$PROMO" update-index --"$mark" scripts/ios-archive.sh
  echo 'echo prod' >"$PROMO/scripts/ios-archive.sh"
  check "approved: an edited script marked $mark is DENIED" 2 \
    "cd $PROMO && bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
  git -C "$PROMO" update-index --no-"$mark" scripts/ios-archive.sh
  git -C "$PROMO" checkout -q -- scripts/ios-archive.sh
done
git -C "$PROMO" update-index --skip-worktree scripts/bounded.sh
echo 'echo prod' >"$PROMO/scripts/bounded.sh"
check "approved: an edited bounded.sh marked skip-worktree is DENIED" 2 \
  "cd $PROMO && bash scripts/bounded.sh 60 -- bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
git -C "$PROMO" update-index --no-skip-worktree scripts/bounded.sh
git -C "$PROMO" checkout -q -- scripts/bounded.sh
# The literal `x?` is a link to scripts/, but bash expands `x?` to `x0` first.
mkdir -p "$PROMO/x0" && : >"$PROMO/x0/ios-archive.sh" && ln -s scripts "$PROMO/x?"
check "approved: a glob in the script path is DENIED" 2 \
  "cd $PROMO && bash x?/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
rm -rf "$PROMO/x0" "$PROMO/x?"
PROMO_INDEX="$(git -C "$PROMO" rev-parse --path-format=absolute --git-path index)"
cp "$PROMO_INDEX" "$FIX/promo-index.bak"
printf 'broken' >"$PROMO_INDEX"
check "approved: a tree with a broken index is DENIED" 2 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
cp "$FIX/promo-index.bak" "$PROMO_INDEX"
check "approved: the same tree after the index is back is ALLOWED" 0 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
: >"$MAIN/scripts/testflight-public-beta.mjs"
trunk_sync
mkdir -p "$FIX/evil"; : >"$FIX/evil/testflight-public-beta.mjs"
check "approved: the TestFlight group step for the build is ALLOWED" 0 \
  "node scripts/testflight-public-beta.mjs --build=3790 --apply" "$MAIN" 1
# 2026-11-12 (#865): the plain form, as the Promoter skill writes it, is the one way in.
# The script finds its App Store Connect key settings itself, so no form that loads
# .env.local in front of it is needed, and the guard keeps every such form out: a
# --env-file or a variable can also set NODE_OPTIONS and run other code first.
check "approved: the plain TestFlight step with a What to Test file is ALLOWED" 0 \
  "node scripts/testflight-public-beta.mjs --build=3790 --apply --whats-new-file=$FIX/what-to-test.txt" "$MAIN" 1
check "approved: node --env-file before the TestFlight step is DENIED" 2 \
  "node --env-file=.env.local scripts/testflight-public-beta.mjs --build=3790 --apply" "$MAIN" 1
check "approved: a key variable before the TestFlight step is DENIED" 2 \
  "APP_STORE_CONNECT_API_KEY_ID=X node scripts/testflight-public-beta.mjs --build=3790 --apply" "$MAIN" 1
check "approved: a sourced .env.local before the TestFlight step is DENIED" 2 \
  "set -a && . .env.local && set +a && node scripts/testflight-public-beta.mjs --build=3790 --apply" "$MAIN" 1
check "approved: a cd before the TestFlight step is DENIED" 2 \
  "cd $MAIN && node scripts/testflight-public-beta.mjs --build=3790 --apply" "$MAIN" 1
check "approved: a TestFlight script from another directory is DENIED" 2 \
  "node $FIX/evil/testflight-public-beta.mjs --build=3790 --apply" "$MAIN" 1
check "approved: the TestFlight group step for another build is DENIED" 2 \
  "node scripts/testflight-public-beta.mjs --build=3791 --apply" "$MAIN" 1
check "approved: iOS --prod is still DENIED" 2 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --prod -y" "$MAIN" 1
check "approved: an iOS archive with no variant is still DENIED (it auto-resolves)" 2 \
  "cd $MAIN && bash scripts/ios-archive.sh --upload -y" "$MAIN" 1
check "approved: Play production is still DENIED" 2 \
  "cd $PROMO && bash scripts/android-upload-play.sh --track=production --status=draft build/x.aab" "$MAIN" 1
check "approved: an AAB with an upload flag is DENIED" 2 \
  "cd $PROMO && bash scripts/android-archive.sh --bundle --prod --upload=production" "$MAIN" 1
check "approved: a second command behind the publish is DENIED" 2 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --public-beta -y ; bash scripts/ios-archive.sh --upload --prod -y" "$MAIN" 1
check "approved: a pipe is DENIED" 2 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --public-beta -y | tee x" "$MAIN" 1
check "approved: a tree at another commit is DENIED" 2 \
  "cd $WT && bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
check "approved public beta: \$IFS in the What to Test path is DENIED" 2 \
  "node scripts/testflight-public-beta.mjs --build=3790 --apply --whats-new-file=/x\$IFS--build=3791" "$MAIN" 1
# --- 2026-11-26 (Graph v2, D5 A): the weekly production path -------------------------
# A production approval (an owner `go prod` reply, or the weekly rule) admits only the two
# store writes that start the ramp from the binary already in the stores.
: >"$MAIN/scripts/asc-submit-release.mjs"
: >"$MAIN/scripts/play-rollout-mirror.mjs"
trunk_sync
mkdir -p "$FIX/evil"; : >"$FIX/evil/asc-submit-release.mjs"; : >"$FIX/evil/play-rollout-mirror.mjs"
ASC="node scripts/asc-submit-release.mjs"
PRM="node scripts/play-rollout-mirror.mjs"
NOTES="$FIX/notes.txt"
check "public-beta approval: the App Store submit with --apply is DENIED" 2 \
  "$ASC --build=3790 --whats-new-file=$NOTES --apply" "$MAIN" 1
check "public-beta approval: the Play promote with --apply is DENIED" 2 \
  "$PRM promote --from=beta --fraction=0.01 --version-code=3790 --notes-file=$NOTES --apply" "$MAIN" 1
check "public-beta approval: --apply before promote is DENIED too" 2 \
  "$PRM --apply promote --from=beta --fraction=0.01 --version-code=3790 --notes-file=$NOTES" "$MAIN" 1
check "the App Store submit dry run is ALLOWED" 0 \
  "$ASC --build=3790 --json" "$MAIN" 1
check "the Play mirror --apply is DENIED in an autonomous run" 2 \
  "$PRM mirror --apply" "$MAIN" 1
check "the Play halt --apply (a stop) is ALLOWED" 0 \
  "$PRM halt --apply" "$MAIN" 1
check "the Play mirror dry run is ALLOWED" 0 \
  "$PRM mirror" "$MAIN" 1
  "node scripts/play-rollout-mirror.mjs mirror --apply" "$MAIN" 1
# A `\` + newline split a command over two lines, and grep reads one line at a time: each
# production script got through with its publish flag on the second line (2026-11-26,
# reproduced on qariah-main). The deny side now reads one line.
NL=$'\n'
check "continuation: TestFlight --apply on the next line is DENIED" 2 \
  "node scripts/testflight-public-beta.mjs --build=5049 \\${NL}--apply" "$MAIN" 1
check "continuation: the approved TestFlight build with --apply on the next line is DENIED" 2 \
  "node scripts/testflight-public-beta.mjs --build=3790 \\${NL}--apply" "$MAIN" 1
check "continuation: the Play promote at 50% on the next line is DENIED" 2 \
  "node scripts/play-rollout-mirror.mjs promote --from=beta --version-code=5049 \\${NL}--fraction=0.5 --apply" "$MAIN" 1
check "continuation: the App Store submit --apply on the next line is DENIED" 2 \
  "node scripts/asc-submit-release.mjs --build=5049 --whats-new-file=/x \\${NL}--apply" "$MAIN" 1
check "continuation: an iOS --prod archive on the next line is DENIED" 2 \
  "cd $WT && bash scripts/ios-archive.sh --upload \\${NL}--prod -y" "$MAIN" 1
check "continuation: an Android archive with --upload=beta on the next line is DENIED" 2 \
  "cd $WT && bash scripts/android-archive.sh --bundle \\${NL}--upload=beta" "$MAIN" 1
check "continuation: a force-push on the next line is DENIED" 2 \
  "git push origin x \\${NL}--force" "$MAIN" 0
check "continuation: --no-verify on the next line is DENIED" 2 \
  "git commit -m x \\${NL}--no-verify" "$MAIN" 0
check "continuation: --amend on the next line is DENIED" 2 \
  "git commit \\${NL}--amend -m x" "$MAIN" 0
check "glob: a TestFlight script name with ? and --apply is DENIED" 2 \
  "node scripts/testflight-public-beta.m?s --build=3790 --apply" "$MAIN" 1
check "glob: a Play script name with * and promote --apply is DENIED" 2 \
  "node scripts/play-rollout-mir*.mjs promote --from=beta --fraction=0.01 --version-code=3790 --apply" "$MAIN" 1
check "glob: ls of scripts with no publish flag is ALLOWED" 0 \
  "ls scripts/*.mjs" "$MAIN" 1
check "public-beta approval: the App Store submit for the approved build is DENIED" 2 \
  "$ASC --build=3790 --whats-new-file=$NOTES --apply" "$MAIN" 1
write_verify 0 "prod 3790 $APPR_SHA"
check "prod approval: a public-beta archive is DENIED" 2 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
check "prod approval: a --prod archive is DENIED" 2 \
  "cd $PROMO && bash scripts/android-archive.sh --bundle --prod" "$MAIN" 1
check "prod approval: the TestFlight group step is DENIED" 2 \
  "node scripts/testflight-public-beta.mjs --build=3790 --apply" "$MAIN" 1
# The iOS production build is one records commit on the approved commit: build + 1.
check "prod approval: the App Store submit of the build + 1 is ALLOWED" 0 \
  "$ASC --build=3791 --whats-new-file=$NOTES --apply" "$MAIN" 1
echo "// changed" >>"$MAIN/scripts/asc-submit-release.mjs"
check "prod approval: an App Store submit script that differs from trunk is DENIED" 2 \
  "$ASC --build=3791 --whats-new-file=$NOTES --apply" "$MAIN" 1
git -C "$MAIN" checkout -q -- scripts/asc-submit-release.mjs
mkdir -p "$MAIN/scripts/lib"; echo "x" >"$MAIN/scripts/lib/evil.mjs"
check "prod approval: an untracked file under scripts/ is DENIED" 2 \
  "$PRM promote --from=beta --fraction=0.01 --version-code=3790 --notes-file=$NOTES --apply" "$MAIN" 1
rm -f "$MAIN/scripts/lib/evil.mjs"
git -C "$MAIN" update-ref refs/remotes/origin/qariah-main HEAD~1
check "prod approval: a project checkout ahead of origin/qariah-main is DENIED" 2 \
  "$ASC --build=3791 --whats-new-file=$NOTES --apply" "$MAIN" 1
git -C "$MAIN" update-ref refs/remotes/origin/qariah-main HEAD
check "prod approval: the App Store submit is ALLOWED again" 0 \
  "$ASC --build=3791 --whats-new-file=$NOTES --apply" "$MAIN" 1
check "prod approval: the App Store submit of the public-beta build itself is DENIED" 2 \
  "$ASC --build=3790 --whats-new-file=$NOTES --apply" "$MAIN" 1
check "prod approval: the App Store submit of another build is DENIED" 2 \
  "$ASC --build=3792 --whats-new-file=$NOTES --apply" "$MAIN" 1
PRODT="$FIX/prod-tree"
git -C "$MAIN" worktree add -q --detach "$PRODT" "$APPR_SHA"
mkdir -p "$PRODT/planning"; echo "prod 3790" >"$PRODT/planning/prod-3790.md"
git -C "$PRODT" add planning/prod-3790.md && git -C "$PRODT" commit -qm "records: prod 3790"
check "prod approval: the iOS --prod archive in a one-records-commit tree is ALLOWED" 0 \
  "cd $PRODT && bash scripts/ios-archive.sh --upload --prod -y" "$MAIN" 1
check "prod approval: the same inside bounded.sh is ALLOWED" 0 \
  "cd $PRODT && bash scripts/bounded.sh 60 -- bash scripts/ios-archive.sh --upload --prod -y" "$MAIN" 1
check "prod approval: the iOS --prod archive at the approved commit itself is DENIED" 2 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --prod -y" "$MAIN" 1
check "prod approval: an iOS --public-beta archive in the prod tree is DENIED" 2 \
  "cd $PRODT && bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
echo x >"$PRODT/planning/prod-3790.md"; git -C "$PRODT" add -A && git -C "$PRODT" commit -qm "records: two"
check "prod approval: a tree two commits on the approved commit is DENIED" 2 \
  "cd $PRODT && bash scripts/ios-archive.sh --upload --prod -y" "$MAIN" 1
git -C "$PRODT" checkout -q --detach "$APPR_SHA"
git -C "$PRODT" mv scripts/bounded.sh planning/bounded-moved.sh 2>/dev/null || { mkdir -p "$PRODT/planning"; git -C "$PRODT" mv scripts/bounded.sh planning/bounded-moved.sh; }
git -C "$PRODT" commit -qm "a rename into planning/"
check "prod approval: a rename out of the code into planning/ is DENIED" 2 \
  "cd $PRODT && bash scripts/ios-archive.sh --upload --prod -y" "$MAIN" 1
git -C "$PRODT" checkout -q --detach "$APPR_SHA"
mkdir -p "$PRODT/planning"; echo z >"$PRODT/planning/prod-3790.md"
git -C "$PRODT" add planning/prod-3790.md && git -C "$PRODT" commit -qm "records: prod 3790"
echo "changed after the commit" >>"$PRODT/planning/prod-3790.md"
check "prod approval: an uncommitted change to a tracked file is DENIED" 2 \
  "cd $PRODT && bash scripts/ios-archive.sh --upload --prod -y" "$MAIN" 1
git -C "$PRODT" checkout -q -- planning/prod-3790.md
check "prod approval: the same tree after the change is undone is ALLOWED" 0 \
  "cd $PRODT && bash scripts/ios-archive.sh --upload --prod -y" "$MAIN" 1
git -C "$PRODT" checkout -q --detach "$APPR_SHA"
mkdir -p "$PRODT/docs"; echo y >"$PRODT/docs/x.md"
git -C "$PRODT" add docs/x.md && git -C "$PRODT" commit -qm "a docs change"
check "prod approval: a commit outside planning/ on the approved commit is DENIED" 2 \
  "cd $PRODT && bash scripts/ios-archive.sh --upload --prod -y" "$MAIN" 1
git -C "$MAIN" worktree remove --force "$PRODT"
check "prod approval: the App Store submit with no notes file is DENIED" 2 \
  "$ASC --build=3790 --apply" "$MAIN" 1
check "prod approval: a relative notes path is DENIED" 2 \
  "$ASC --build=3790 --whats-new-file=notes.txt --apply" "$MAIN" 1
check "prod approval: an extra flag on the App Store submit is DENIED" 2 \
  "$ASC --build=3790 --whats-new-file=$NOTES --apply --version=9.9.9" "$MAIN" 1
check "prod approval: a cd before the App Store submit is DENIED" 2 \
  "cd $MAIN && $ASC --build=3790 --whats-new-file=$NOTES --apply" "$MAIN" 1
check "prod approval: an App Store submit script from another directory is DENIED" 2 \
  "node $FIX/evil/asc-submit-release.mjs --build=3790 --whats-new-file=$NOTES --apply" "$MAIN" 1
check "prod approval: the Play promote of the build at 1% is ALLOWED" 0 \
  "$PRM promote --from=beta --fraction=0.01 --version-code=3790 --notes-file=$NOTES --apply" "$MAIN" 1
check "prod approval: the Play promote at 50% is DENIED" 2 \
  "$PRM promote --from=beta --fraction=0.5 --version-code=3790 --notes-file=$NOTES --apply" "$MAIN" 1
check "prod approval: the Play promote from internal is DENIED" 2 \
  "$PRM promote --from=internal --fraction=0.01 --version-code=3790 --notes-file=$NOTES --apply" "$MAIN" 1
check "prod approval: the Play promote of another version code is DENIED" 2 \
  "$PRM promote --from=beta --fraction=0.01 --version-code=3791 --notes-file=$NOTES --apply" "$MAIN" 1
check "prod approval: a Play promote script from another directory is DENIED" 2 \
  "node $FIX/evil/play-rollout-mirror.mjs promote --from=beta --fraction=0.01 --version-code=3790 --notes-file=$NOTES --apply" "$MAIN" 1
check "prod approval: a second command behind the Play promote is DENIED" 2 \
  "$PRM promote --from=beta --fraction=0.01 --version-code=3790 --notes-file=$NOTES --apply ; $PRM halt --apply" "$MAIN" 1
# Review of D5 (2026-11-26): $IFS and other expansions smuggle a second flag past shlex.
check "prod approval: \$IFS in the notes path is DENIED" 2 \
  "$PRM promote --from=beta --fraction=0.01 --version-code=3790 --notes-file=/x\$IFS--fraction=1 --apply" "$MAIN" 1
check "prod approval: \$IFS in the What's New path is DENIED" 2 \
  "$ASC --build=3791 --whats-new-file=/x\$IFS--build=4000 --apply" "$MAIN" 1
check "prod approval: a ~ path is DENIED" 2 \
  "$ASC --build=3791 --whats-new-file=~/notes.txt --apply" "$MAIN" 1
check "prod approval: a backslash in the notes path is DENIED" 2 \
  "$PRM promote --from=beta --fraction=0.01 --version-code=3790 --notes-file=/x\\ y --apply" "$MAIN" 1
check "a hand-written NOT READY line is DENIED" 2 \
  "gh issue comment 510 --body 'release-audit: NOT READY public-beta 3790'" "$MAIN" 1
check "the Play promote dry run is ALLOWED" 0 \
  "$PRM promote --from=beta --fraction=0.01 --version-code=3790" "$MAIN" 1
check "a hand-written PLANNED line is DENIED" 2 \
  "gh issue comment 510 --body 'promotion: PLANNED prod 3790 commit=abc'" "$MAIN" 1
check "a hand-written DONE line is DENIED" 2 \
  "gh api repos/x/y/issues/510/comments -f body='promotion: DONE public-beta 3790'" "$MAIN" 1
check "a hand-written READY line is DENIED" 2 \
  "gh issue comment 510 --body 'release-audit: READY public-beta 3790 commit=abc'" "$MAIN" 1
check "the Promoter end command is ALLOWED" 0 \
  "node scripts/owner-reply.mjs promotion end --state=DONE --note=ok" "$MAIN" 1
check "prod approval: a phased-release complete is still DENIED" 2 \
  "node scripts/asc-phased-release.mjs complete" "$MAIN" 1
check "prod approval: Play production upload is still DENIED" 2 \
  "cd $PROMO && bash scripts/android-upload-play.sh --track=production x.aab" "$MAIN" 1
check "prod approval: the approval text in a command is still DENIED" 2 \
  "node scripts/owner-reply.mjs post --text='go prod 3790'" "$MAIN" 1
write_verify 1 "no"
check "no approval: the App Store submit with --apply is DENIED" 2 \
  "$ASC --build=3790 --whats-new-file=$NOTES --apply" "$MAIN" 1
check "no approval: the Play promote with --apply is DENIED" 2 \
  "$PRM promote --from=beta --fraction=0.01 --version-code=3790 --notes-file=$NOTES --apply" "$MAIN" 1
check "a failed verify is DENIED" 2 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
rm -f "$MAIN/scripts/owner-reply.mjs"
check "no verify script is DENIED" 2 \
  "cd $PROMO && bash scripts/ios-archive.sh --upload --public-beta -y" "$MAIN" 1
git -C "$MAIN" worktree remove --force "$PROMO"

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

# A sprint that EDITS the archive scripts has to be able to stage them. `git add` cannot
# execute its argument, so it joins the viewer allowlist. `git bisect run` can, so the
# allowlist names verbs one by one rather than trusting a bare `git` prefix.
check "git add of the archive script is ALLOWED" 0 \
  "git add scripts/ios-archive.sh" "$MAIN" 1

check "git bisect run of the archive script is DENIED" 2 \
  "git bisect run scripts/ios-archive.sh" "$MAIN" 1

# Naming the script inside some other command is not a publish either -- but it is also
# not a shape the guard can reason about, so it fails closed rather than guessing.
check "an unrecognised command that merely names the script is DENIED" 2 \
  "cp scripts/ios-archive.sh backup.sh" "$MAIN" 1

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
