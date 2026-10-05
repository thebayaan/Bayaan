#!/usr/bin/env bash
# rfc-leak-check.sh — find fork-internal text in an upstream branch (an RFC PR
# or a code PR for thebayaan/Bayaan) before it goes to the public fork remote.
#
# A push sends every commit that the remote does not have, not only the final
# files. So this script scans:
#   1. each commit that is on the branch and not on <base-ref>: the lines it
#      adds and the names of the files it touches, and its message. For a
#      merge commit, only the message and the net change (step 1b) count,
#   2. the branch name (upstream keeps it in "Merge pull request ... from"),
#   3. uncommitted changes, untracked files and their names,
#   4. each extra file that you name, for example the PR title and body.
#
# Run `git fetch upstream` first. With an old <base-ref>, upstream commits
# from a merge count as branch commits. They can then give a false leak.
# The storage tokens come from scripts/check-url-leaks.sh (GATE_TOKENS).
#
# Usage:
#   bash scripts/rfc-leak-check.sh <worktree> [<base-ref>] [<extra-file>...]
#   <base-ref> defaults to upstream/develop.
#   RFC_LEAK_ALLOW_COMMITS="<sha> ..." skips commits that the owner accepted
#   after a push. Each sha needs at least 7 hex characters.
#
# Exit codes: 0 = clean, 1 = the script found a leak (it prints each one),
#             2 = the check could not run (treat that as NOT clean).

set -euo pipefail
# Bytes, not characters: a binary file in a commit must not stop awk or make
# grep skip the text (a UTF-8 locale did both, and the scan read as clean).
export LC_ALL=C

WT="${1:-}"
BASE="${2:-upstream/develop}"
if [ "$#" -gt 2 ]; then shift 2; EXTRA=("$@"); else EXTRA=(); fi

fail() { echo "rfc-leak-check: $*" >&2; exit 2; }

[ -n "$WT" ] && [ -d "$WT" ] || fail "the worktree does not exist: ${WT:-<none>}"
G=(git -C "$WT" -c color.ui=never -c color.diff=never -c core.quotepath=off)
# --text: scan files that .gitattributes marks binary or -diff too.
SHOW=(--no-color --no-ext-diff --no-renames --text --unified=0)
"${G[@]}" rev-parse --verify -q "$BASE" >/dev/null \
    || fail "the base ref does not exist in $WT: $BASE (run: git fetch upstream)"

for c in ${RFC_LEAK_ALLOW_COMMITS:-}; do
    [[ "$c" =~ ^[0-9a-f]{7,40}$ ]] || fail "RFC_LEAK_ALLOW_COMMITS needs shas of 7+ hex characters: $c"
done

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOKENS="$(sed -n "s/^GATE_TOKENS='\(.*\)'$/\1/p" "$HERE/check-url-leaks.sh")"
[ -n "$TOKENS" ] || fail "cannot read GATE_TOKENS from $HERE/check-url-leaks.sh"

# Case-insensitive: fork-only docs and repos, sprint labels, TECH_DEBT ids,
# Sentry ids, storage tokens. `omar-zarka/qariah` covers the private repos;
# the pattern lets a link to the public fork (omar-zarka/Bayaan) through.
PATTERN_I="(^|[^.])planning/|docs/operations/|sprints?[- _#]?[0-9]|tech[-_ ]?debt|divergence[-_ ]?ledger|ledger rows?|active[-_ ]?sprints|HANDOFF\\.md|CONTRIBUTING-QARIAH|qariah-v2|qariah-main|TF-[0-9]{3,}|qariah-ops-console|qariah-media-proxy|qariah-landingpage|bayaan-platform|omar-zarka/qariah|QARIAHV2-[0-9A-Z]+|${TOKENS}"
# Case-sensitive: short sprint labels such as S41, S41. or S21.U1. A digit
# after a comma or space is SVG path data ("S50,50"), and the script blanks
# the value of an SVG path attribute (d="...") before this rule runs.
PATTERN_S="(^|[^[:alnum:],.])S[1-9][0-9](\\.[A-Z0-9]|[.,:;'!?)-]([^0-9]|$)|[[:space:]]([^0-9]|$)|$)"

hits=0
# grep exits 1 for no match and 2 for an error (for example a bad pattern).
# Only 0 and 1 are results; 2 must stop the check, not read as clean.
grep_hits() {
    local out
    if out="$(printf '%s\n' "$1" | grep -a -n "${@:2}")"; then
        printf '%s\n' "$out"
    else
        [ "$?" -eq 1 ] || fail "grep failed while it scanned the text"
    fi
}
scan() {
    # $1 = label; $2 = text to scan
    local found blanked
    blanked="$(printf '%s\n' "$2" | sed -E 's/(^|[^[:alnum:]-])d="[^"]*"/\1d=""/g')"
    found="$( { grep_hits "$2" -i -E "$PATTERN_I"; grep_hits "$blanked" -E "$PATTERN_S"; } \
              | sort -t: -k1,1n -u)"
    if [ -n "$found" ]; then
        echo "LEAK in $1:"
        printf '%s\n' "$found" | sed 's/^/  /'
        hits=1
    fi
}

# The lines that a patch adds. Header lines ("+++ b/x") come before the first
# hunk of each file, so this reads "+" lines inside hunks only; an added line
# whose own text starts with "++ " still counts.
added_lines() {
    awk '/^diff --git /{h=0} /^@@/{h=1; next} h && /^\+/{print substr($0,2)}'
}

allowed() {
    local c
    for c in ${RFC_LEAK_ALLOW_COMMITS:-}; do
        case "$1" in "$c"*) return 0 ;; esac
    done
    return 1
}

# 1. Each commit on the branch and not on the base.
COMMITS="$("${G[@]}" rev-list HEAD --not "$BASE")" || fail "git rev-list failed"
for c in $COMMITS; do
    allowed "$c" && continue
    short="${c:0:8}"
    msg="$("${G[@]}" log -1 --format=%B "$c")" || fail "git log failed for $short"
    scan "the message of commit $short" "$msg"
    parents="$("${G[@]}" rev-list --parents -n 1 "$c")" || fail "git rev-list failed for $short"
    # A merge commit: scan its message here. Its resolution text is in the
    # net change (step 1b) while it stays at HEAD.
    [ "$(printf '%s\n' "$parents" | wc -w)" -gt 2 ] && continue
    names="$("${G[@]}" show "${SHOW[@]}" --format= --name-only "$c")" \
        || fail "git show failed for $short"
    scan "the file names of commit $short" "$names"
    patch="$("${G[@]}" show "${SHOW[@]}" --format= "$c")" || fail "git show failed for $short"
    scan "the lines that commit $short adds" "$(printf '%s\n' "$patch" | added_lines)"
done

# 1b. The net change of the branch, from the merge base: it holds the text of
# a merge conflict resolution, which no single commit's diff shows.
MB="$("${G[@]}" merge-base "$BASE" HEAD)" || fail "no merge base between $BASE and HEAD"
net="$("${G[@]}" diff "${SHOW[@]}" "$MB" HEAD)" || fail "git diff $MB HEAD failed"
scan "the net change of the branch" "$(printf '%s\n' "$net" | added_lines)"

# 2. The branch name. The push sends a branch, so HEAD must be on one.
branch="$("${G[@]}" symbolic-ref -q --short HEAD)" \
    || fail "the worktree is on a detached HEAD; switch it to the branch that you push"
scan "the branch name" "$branch"

# 3. Uncommitted changes, and untracked files with their names.
wip="$("${G[@]}" diff "${SHOW[@]}" HEAD)" || fail "git diff HEAD failed"
scan "the uncommitted changes" "$(printf '%s\n' "$wip" | added_lines)"
LIST="$(mktemp "${TMPDIR:-/tmp}/rfc-leak-check.XXXXXX")" || fail "mktemp failed"
trap 'rm -f "$LIST"' EXIT
"${G[@]}" ls-files -z --others --exclude-standard > "$LIST" || fail "git ls-files failed"
names=""
while IFS= read -r -d '' f; do
    names+="$f"$'\n'
    content="$(cat "$WT/$f")" || fail "cannot read the untracked file $f"
    scan "the untracked file $f" "$content"
done < "$LIST"
scan "the untracked file names" "$names"

# 4. Extra files, for example the PR title and body.
for f in "${EXTRA[@]+"${EXTRA[@]}"}"; do
    [ -f "$f" ] || fail "the extra file does not exist: $f"
    content="$(cat "$f")" || fail "cannot read $f"
    scan "$f" "$content"
done

if [ "$hits" -eq 0 ]; then
    echo "CLEAN: no fork-internal text (base $BASE, $(printf '%s\n' "$COMMITS" | grep -c . || true) commits)."
fi
exit "$hits"
