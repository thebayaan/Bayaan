#!/usr/bin/env bash
# qariah-publish-guard — PreToolUse(Bash) hook.
#
# Two jobs:
#   1) ALWAYS enforce CLAUDE.md hard-rules #6/#7/#8 (no force-push / no --no-verify / no --amend).
#   2) During an AUTONOMOUS sprint run (marker .claude/.autonomous-run present, set by the
#      qariah-sprint-run skill), enforce the publish ceiling: internal TestFlight + Play
#      internal/beta ONLY — never public-beta, never production, never a prod promote, and
#      never archiving from qariah-main (where the archive scripts auto-resolve to prod).
#
# Exit 2 = block (stderr shown to the model). Exit 0 = allow.
set -uo pipefail

raw="$(cat)"

# Pull BOTH the command and the hook payload's own cwd. The cwd is supplied by the
# runtime, not by the process being policed, which is why it is the fallback of choice
# for the build-tree check below (issue #391).
_parsed="$(printf '%s' "$raw" | python3 -c 'import sys,json
try:
    d = json.load(sys.stdin)
except Exception:
    d = {}
ti = d.get("tool_input") or {}
print(d.get("cwd") or "")
print(ti.get("command") or "")' 2>/dev/null || true)"
hook_cwd="$(printf '%s' "$_parsed" | sed -n '1p')"
cmd="$(printf '%s' "$_parsed" | sed '1d')"
[ -z "$cmd" ] && cmd="$raw"

# Resolve the directory a command would ACTUALLY execute in: follow the `cd`s in the
# command text, and prefer the directory of the archive script itself when the script is
# named by path. Falls back to the hook payload cwd, then CLAUDE_PROJECT_DIR. It
# deliberately does NOT consult a caller-supplied variable such as QARIAH_SPRINT_TREE:
# the run being constrained must not get to choose the tree that constrains it.
resolve_build_tree() {
  QP_CMD="$1" QP_CWD="$2" QP_PROJ="${CLAUDE_PROJECT_DIR:-}" python3 - <<'PY'
import os, shlex

SCRIPTS = ('ios-archive.sh', 'android-archive.sh', 'android-upload-play.sh')
cmd = os.environ.get('QP_CMD', '')
base = os.environ.get('QP_CWD', '') or os.environ.get('QP_PROJ', '') or '.'


def resolve(b, p):
    p = os.path.expanduser(os.path.expandvars(p))
    if not os.path.isabs(p):
        p = os.path.join(b, p)
    return os.path.normpath(p)


try:
    toks = shlex.split(cmd, posix=True)
except ValueError:
    toks = cmd.split()

cur = resolve(os.getcwd(), base)
out = ''
i = 0
while i < len(toks):
    t = toks[i]
    if t == 'cd' and i + 1 < len(toks) and not toks[i + 1].startswith('-'):
        cur = resolve(cur, toks[i + 1])
        i += 2
        continue
    if any(s in t for s in SCRIPTS):
        out = resolve(cur, os.path.dirname(t)) if '/' in t else cur
        break
    i += 1
print(out or cur)
PY
}


deny() { echo "BLOCKED by qariah-publish-guard: $1" >&2; exit 2; }

# 1) Always-banned, every mode.
printf '%s' "$cmd" | grep -Eq -- '(^|[[:space:]])--no-verify([[:space:]]|$)' \
  && deny "--no-verify is banned (hard-rule #7). A pre-commit failure means the commit didn't happen — fix it and make a NEW commit."
printf '%s' "$cmd" | grep -Eq -- 'git[[:space:]]+commit([[:space:]].*)?--amend' \
  && deny "git commit --amend is banned (hard-rule #8). Always a new commit."
printf '%s' "$cmd" | grep -Eq -- 'git[[:space:]]+push([[:space:]].*)?(--force([[:space:]]|=|$)|--force-with-lease|[[:space:]]-f([[:space:]]|$))' \
  && deny "force-push is banned (hard-rule #6). Never force-push, ever."

# 2) Autonomous-run publish ceiling.
MARKER="${CLAUDE_PROJECT_DIR:-.}/.claude/.autonomous-run"
if [ -f "$MARKER" ] || [ "${QARIAH_AUTONOMOUS:-}" = "1" ]; then
  # Patterns, one per production path (2026-09-07 closed four gaps found by the
  # feedback-graph audit — --upload=production, asc-phased-release complete/resume,
  # release-cadence.sh, and `gh workflow run promote-beta-to-prod` all reached
  # prod without matching the original alternation):
  #   --public-beta · --prod · --track=production|prod · --upload=production|prod
  #   promote-beta-to-prod (script OR workflow, incl. `gh workflow run`)
  #   asc-phased-release.mjs complete|resume  (pause stays allowed: de-escalatory)
  #   release-cadence.sh                       (its Step 5 promotes beta → prod)
  printf '%s' "$cmd" | grep -Eq -- '--public-beta|(^|[[:space:]])--prod([[:space:]]|=|$)|promote-beta-to-prod|--track[[:space:]=](production|prod)([[:space:]]|$)|--upload[[:space:]=](production|prod)([[:space:]]|$)|asc-phased-release\.mjs([[:space:]]+[^[:space:]]+)*[[:space:]]+(complete|resume)([[:space:]]|$)|release-cadence\.sh' \
    && deny "AUTONOMOUS MODE: public-beta / production publishing needs human approval. An autonomous sprint may publish to internal TestFlight + Play internal/beta ONLY. The wrapper stops at the final gate for you to promote wider."

  # A command that merely READS one of those scripts is not a publish. Deliberately
  # narrow: one simple viewer invocation, no chaining, redirection or substitution, so
  # it cannot reach an executing archive. (Second half of issue #391.)
  read_only_mention='^[[:space:]]*(grep|rg|cat|head|tail|wc|ls|stat|file|nl|sed[[:space:]]+-n)([[:space:]][^;&|<>`$()]*)?$'

  # The exemption is a property of the WHOLE command, never of a line inside it.
  # `grep -Eq` anchors ^ and $ per LINE, so a MULTI-LINE command carrying one
  # benign viewer line satisfied the pattern and skipped the branch check below
  # entirely -- a real bypass of the qariah-main -> PRODUCTION guard, in either
  # order, found reviewing PR #395 on 2026-09-09. Refuse a multi-line command the
  # exemption before matching it: a reader never needs more than one line, and a
  # multi-line one is precisely the shape that hides an archive.
  is_read_only_mention() {
    [ "$(printf '%s' "$1" | wc -l | tr -d '[:space:]')" != "0" ] && return 1
    printf '%s' "$1" | grep -Eq -- "$read_only_mention"
  }

  if printf '%s' "$cmd" | grep -Eq -- 'ios-archive\.sh|android-archive\.sh|android-upload-play\.sh' \
     && ! is_read_only_mention "$cmd"; then
    # #391: this used to read ${CLAUDE_PROJECT_DIR:-.} -- the SESSION project dir, which
    # sits on qariah-main for most of an auto-sprint while the build runs in
    # ../qariah-v2-auto-<date> on auto/<date>. Inspect the build tree instead.
    tree="$(resolve_build_tree "$cmd" "$hook_cwd")"
    branch="$(git -C "$tree" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '')"

    # Fail CLOSED: an unresolvable tree or branch is not evidence of safety.
    [ -z "$branch" ] \
      && deny "AUTONOMOUS MODE: cannot determine which git branch this archive/publish would run on (tree: ${tree:-unknown}). Refusing rather than guessing. Run it from inside the sprint worktree."

    if [ "$branch" = "HEAD" ]; then
      # Detached: deny only if it is actually sitting on the qariah-main commit.
      _head="$(git -C "$tree" rev-parse HEAD 2>/dev/null || echo 'x')"
      _main="$(git -C "$tree" rev-parse qariah-main 2>/dev/null || echo 'y')"
      [ "$_head" = "$_main" ] && branch="qariah-main"
    fi

    [ "$branch" = "qariah-main" ] \
      && deny "AUTONOMOUS MODE: the archive/publish scripts auto-resolve to PRODUCTION on qariah-main, and this command would run in $tree (branch qariah-main). Autonomous runs publish beta from a sprint worktree only -- cd into the sprint worktree, or stop the autonomous run (remove .claude/.autonomous-run) to publish deliberately."
  fi
fi

exit 0
