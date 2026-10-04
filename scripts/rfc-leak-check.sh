#!/usr/bin/env bash
# rfc-leak-check.sh — find fork-internal text in an upstream branch (an RFC PR
# or a code PR for thebayaan/Bayaan) before it goes to the public fork remote.
#
# A push publishes every commit, not only the final files. So this script
# scans:
#   1. the patch of EACH commit on the branch (its added lines and its file
#      names), not only the final diff: a leak that a later commit removes is
#      still in the history that the push sends,
#   2. each commit message (upstream merges with merge commits and keeps them),
#   3. uncommitted changes, untracked files and their names,
#   4. any extra file that you name, for example the PR title and body.
#
# The branch commits are the first-parent, non-merge commits after the merge
# base with <base-ref>, so upstream commits that a merge brought in do not
# count. The storage tokens come from scripts/check-url-leaks.sh (GATE_TOKENS).
#
# Usage:
#   bash scripts/rfc-leak-check.sh <worktree> [<base-ref>] [<extra-file>...]
#   <base-ref> defaults to upstream/develop.
#   RFC_LEAK_ALLOW_COMMITS="<sha> ..." skips commits that the owner accepted
#   after they were pushed.
#
# Exit codes: 0 = clean, 1 = the script found a leak (it prints each one),
#             2 = the check could not run (treat that as NOT clean).

set -euo pipefail

WT="${1:-}"
BASE="${2:-upstream/develop}"
if [ "$#" -gt 2 ]; then shift 2; EXTRA=("$@"); else EXTRA=(); fi

fail() { echo "rfc-leak-check: $*" >&2; exit 2; }

[ -n "$WT" ] && [ -d "$WT" ] || fail "the worktree does not exist: ${WT:-<none>}"
G=(git -C "$WT" -c color.ui=never -c core.quotepath=off)
"${G[@]}" rev-parse --verify -q "$BASE" >/dev/null \
    || fail "the base ref does not exist in $WT: $BASE (run: git fetch upstream)"
MB="$("${G[@]}" merge-base "$BASE" HEAD)" || fail "no merge base between $BASE and HEAD"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOKENS="$(sed -n "s/^GATE_TOKENS='\(.*\)'$/\1/p" "$HERE/check-url-leaks.sh")"
[ -n "$TOKENS" ] || fail "cannot read GATE_TOKENS from $HERE/check-url-leaks.sh"

# Case-insensitive: fork-only docs and repos, sprint labels, storage tokens.
PATTERN_I="planning/|docs/operations/|sprint[- ]?[0-9]|TECH_DEBT|DIVERGENCE_LEDGER|ACTIVE_SPRINTS|HANDOFF\\.md|CONTRIBUTING-QARIAH|qariah-v2|qariah-ops-console|qariah-media-proxy|qariah-landingpage|bayaan-platform|omar-zarka/|${TOKENS}"
# Case-sensitive: short sprint labels such as S41 or S21.U1. The follower
# rule skips SVG path data such as "S50,50".
PATTERN_S="(^|[^[:alnum:],.])S[1-9][0-9](\\.[A-Z0-9]|[[:space:])]|$)"

hits=0
scan() {
    # $1 = label; $2 = text to scan
    local found
    found="$( { printf '%s\n' "$2" | grep -n -i -E "$PATTERN_I" || true; \
                printf '%s\n' "$2" | grep -n -E "$PATTERN_S" || true; } | sort -t: -k1,1n -u)"
    if [ -n "$found" ]; then
        echo "LEAK in $1:"
        printf '%s\n' "$found" | sed 's/^/  /'
        hits=1
    fi
}

allowed() {
    local c
    for c in ${RFC_LEAK_ALLOW_COMMITS:-}; do
        case "$1" in "$c"*) return 0 ;; esac
    done
    return 1
}

# 1 + 2. Each branch commit: its message, the names of the files it touches,
# and the lines it adds.
COMMITS="$("${G[@]}" rev-list --first-parent --no-merges "$MB..HEAD")" \
    || fail "git rev-list failed"
for c in $COMMITS; do
    allowed "$c" && continue
    short="$("${G[@]}" rev-parse --short "$c")" || fail "git rev-parse failed"
    msg="$("${G[@]}" log -1 --format=%B "$c")" || fail "git log failed for $short"
    scan "the message of commit $short" "$msg"
    names="$("${G[@]}" show --no-ext-diff --no-renames --format= --name-only "$c")" \
        || fail "git show failed for $short"
    scan "the file names of commit $short" "$names"
    patch="$("${G[@]}" show --no-ext-diff --no-renames --format= --unified=0 "$c")" \
        || fail "git show failed for $short"
    added="$(printf '%s\n' "$patch" | grep -E '^\+' | grep -v -E '^\+\+\+ ' || true)"
    scan "the lines that commit $short adds" "$added"
done

# 3. Uncommitted changes, and untracked files with their names.
wip="$("${G[@]}" diff --no-ext-diff --no-renames --unified=0 HEAD)" || fail "git diff HEAD failed"
scan "the uncommitted changes" "$(printf '%s\n' "$wip" | grep -E '^\+' | grep -v -E '^\+\+\+ ' || true)"
untracked="$("${G[@]}" ls-files --others --exclude-standard)" || fail "git ls-files failed"
scan "the untracked file names" "$untracked"
while IFS= read -r f; do
    [ -n "$f" ] || continue
    scan "the untracked file $f" "$(cat "$WT/$f")"
done <<< "$untracked"

# 4. Extra files, for example the PR title and body.
for f in "${EXTRA[@]+"${EXTRA[@]}"}"; do
    [ -f "$f" ] || fail "the extra file does not exist: $f"
    scan "$f" "$(cat "$f")"
done

if [ "$hits" -eq 0 ]; then
    echo "CLEAN: no fork-internal text (base $BASE, merge base ${MB:0:8}, $(printf '%s\n' "$COMMITS" | grep -c . || true) commits)."
fi
exit "$hits"
