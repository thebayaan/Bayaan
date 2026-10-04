#!/usr/bin/env bash
# rfc-leak-check.sh — find fork-internal text in an upstream RFC branch before
# it goes to the public fork remote and to thebayaan/Bayaan.
#
# The `qariah-rfc-author` skill runs this at its leak-check step. It scans:
#   1. every line that the branch adds, compared with the base (committed and
#      uncommitted changes to tracked files),
#   2. every untracked file in the RFC worktree,
#   3. every commit message on the branch (upstream keeps them in develop).
#
# The storage tokens come from scripts/check-url-leaks.sh (GATE_TOKENS), so
# this script keeps no copy of them.
#
# Usage:
#   bash scripts/rfc-leak-check.sh <rfc-worktree> [<base-ref>]
#   <base-ref> defaults to upstream/develop.
#
# Exit codes: 0 = clean, 1 = leak found (the hits are printed),
#             2 = the check could not run (treat it as NOT clean).

set -euo pipefail

WT="${1:-}"
BASE="${2:-upstream/develop}"
if [ -z "$WT" ] || [ ! -d "$WT" ]; then
    echo "usage: bash scripts/rfc-leak-check.sh <rfc-worktree> [<base-ref>]" >&2
    echo "the RFC worktree does not exist: ${WT:-<none>}" >&2
    exit 2
fi
if ! git -C "$WT" rev-parse --verify -q "$BASE" >/dev/null; then
    echo "the base ref does not exist in $WT: $BASE (run: git fetch upstream)" >&2
    exit 2
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOKENS="$(sed -n "s/^GATE_TOKENS='\(.*\)'$/\1/p" "$HERE/check-url-leaks.sh")"
if [ -z "$TOKENS" ]; then
    echo "cannot read GATE_TOKENS from $HERE/check-url-leaks.sh" >&2
    exit 2
fi

# Sprint labels (Sprint 23, Sprint-19, sprint-23-qariah-…, S41, S21.U1),
# fork-only docs and repos, and the storage tokens.
PATTERN="planning/|sprint[- ]?[0-9]|(^|[^[:alnum:]])S[0-9]{1,3}([^[:alnum:]]|$)|TECH_DEBT|DIVERGENCE_LEDGER|ACTIVE_SPRINTS|qariah-v2|omar-zarka/|${TOKENS}"

hits=0
report() {
    # $1 = label, stdin = text to scan
    local found
    found="$(grep -n -i -E "$PATTERN" || true)"
    if [ -n "$found" ]; then
        echo "LEAK in $1:"
        printf '%s\n' "$found" | sed 's/^/  /'
        hits=1
    fi
}

# 1. Lines that the branch adds (committed and uncommitted), with file names.
# (Process substitution, not a pipe: a pipe would run `report` in a subshell,
# and its `hits=1` would not reach this shell.)
report "the changed lines (git diff $BASE)" < <(
    git -C "$WT" diff --unified=0 "$BASE" \
        | grep -E '^(\+\+\+ |\+)' \
        | grep -v -E '^\+\+\+ /dev/null' || true
)

# 2. Untracked files: the diff does not show them.
while IFS= read -r -d '' f; do
    report "the untracked file $f" < "$WT/$f"
done < <(git -C "$WT" ls-files --others --exclude-standard -z)

# 3. Commit messages on the branch.
report "the commit messages ($BASE..HEAD)" < <(git -C "$WT" log --format='%h %B' "$BASE..HEAD")

if [ "$hits" -eq 0 ]; then
    echo "CLEAN: no fork-internal text in the RFC branch (base $BASE)."
fi
exit "$hits"
