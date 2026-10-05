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

# Decide which tree(s) an archive/publish command would ACTUALLY execute in.
#
# History, because the shape here is the whole point (issue #397):
#   v1 read CLAUDE_PROJECT_DIR — the SESSION dir, which sits on qariah-main for the whole
#     of an auto-sprint, so it denied EVERY archive and stopped the 2026-09-08 run (#391).
#   v2 (#395) walked shlex tokens, applied every `cd` it saw, and stopped at the first
#     token naming a script. /security-review defeated it four ways: `echo cd X && …`
#     (the cd was an argument), `false && cd X ; …` (the cd never ran), `( cd X ) ; …`
#     (the cd died with the subshell), and `cd X && … ; cd main && …` (the break never
#     reached the honest cd back). It also PREFERRED the script's own directory, while
#     ios-archive.sh chose prod-vs-beta from the process cwd — so an absolute-path call
#     into a sprint tree, made from the main checkout, was allowed and built PRODUCTION.
#
# v3 stops simulating the shell. It accepts exactly ONE command shape and denies anything
# else, because a denied over-complex command costs one retry and an allowed one costs a
# production release:
#
#     [ cd <existing dir> (&& | ; | newline) ] [bash|sh|zsh] <path>/<policed script> [args]
#
# or the same with a wall clock in front (2026-09-27, see step 4a):
#
#     ... [bash] <path>/bounded.sh <minutes> -- [bash|sh|zsh] <path>/<policed script> [args]
#
# with no substitution, pipe, redirection, subshell or background operator anywhere, and
# the policed script named exactly once. Both candidate trees — the resolved cwd AND the
# script's own directory — are then handed back, and the caller denies if EITHER is
# qariah-main. It deliberately does NOT consult a caller-supplied variable such as
# QARIAH_SPRINT_TREE: the run being constrained must not choose the tree that constrains it.
#
# Prints either "DENY|<reason>" or one or more "TREE|<absolute path>" lines.
resolve_build_tree() {
  QP_CMD="$1" QP_CWD="$2" QP_PROJ="${CLAUDE_PROJECT_DIR:-}" python3 - <<'PY'
import os, re, sys

SCRIPTS = ('ios-archive.sh', 'android-archive.sh', 'android-upload-play.sh')
cmd = os.environ.get('QP_CMD', '')
base = os.environ.get('QP_CWD', '') or os.environ.get('QP_PROJ', '')


def emit(*lines):
    sys.stdout.write('\n'.join(lines) + '\n')
    raise SystemExit(0)


def deny(reason):
    emit('DENY|' + reason)


def resolve(b, p):
    # `~` only, never $VAR: the hook's environment and the command's shell are two
    # different environments, and a variable that expands differently in each is a way
    # to show the guard one tree and the shell another. An unexpanded $VAR therefore
    # resolves to a path that does not exist, and the isdir check below denies it.
    p = os.path.expanduser(p)
    if not os.path.isabs(p):
        p = os.path.join(b, p)
    return os.path.normpath(p)


# CDPATH makes `cd foo` land somewhere this guard cannot predict from the text alone.
# It is never set here; if it ever is, that is not evidence of safety.
if os.environ.get('CDPATH'):
    deny('CDPATH is set, so a relative `cd` cannot be resolved from the command text')

if not base.strip():
    deny('the hook supplied no working directory and CLAUDE_PROJECT_DIR is unset, '
         'so there is no tree to judge')

cwd = resolve(os.getcwd(), base)
text = cmd.strip()

# 1) The policed script must be named exactly once. Naming it twice is the `cd sprint &&
#    archive ; cd main && archive` shape, where reading only the first invocation is a lie.
named = sum(text.count(s) for s in SCRIPTS)
if named != 1:
    deny('it names an archive/publish script %d times; run one archive per command'
         % named)

# 2) No construct whose runtime behaviour this guard cannot predict. `&&` is the single
#    exception, and only as the separator of the one optional leading `cd`.
AND = '\x00'
probe = text.replace('&&', AND)
for token, what in (
    ('`', 'a backtick command substitution'),
    ('$(', 'a $(...) command substitution'),
    ('<(', 'a process substitution'),
    ('>(', 'a process substitution'),
    ('(', 'a subshell'),
    (')', 'a subshell'),
    ('{', 'a brace group'),
    ('}', 'a brace group'),
    ('|', 'a pipe or ||'),
    ('&', 'a background & or an &-redirection'),
    ('<', 'an input redirection'),
    ('>', 'an output redirection'),
):
    if token in probe:
        deny('it contains %s, which this guard cannot evaluate' % what)

# 3) At most two commands: an optional `cd`, then the archive invocation.
segs = [s.strip() for s in re.split('[' + AND + ';\n]', probe)]
segs = [s for s in segs if s]
if len(segs) > 2:
    deny('it runs %d separate commands; the guard reads at most a leading `cd` plus the '
         'archive itself' % len(segs))

tree = cwd
if len(segs) == 2:
    m = re.match(r'^cd\s+("[^"]*"|\'[^\']*\'|[^\s]+)$', segs[0])
    if not m:
        deny('the command before the archive is %r, not a plain `cd <dir>`' % segs[0][:60])
    tree = resolve(cwd, m.group(1).strip('"\''))
    # A `;`/newline separator does not require the cd to have succeeded, so demand a
    # directory that exists: then the cd cannot fail and drop the archive back into cwd.
    if not os.path.isdir(tree):
        deny('the leading `cd` targets %s, which is not a directory' % tree)

# 4) The last command must BE the archive, not merely mention it. A leading VAR=value
#    prefix is allowed -- it can neither change directory nor run anything, and
#    `VERIFY_FIX=1 ./scripts/ios-archive.sh --upload -y` is the documented recovery
#    incantation for a version-drift abort.
inv = segs[-1]
# 4a) One wrapper is accepted: scripts/bounded.sh (a wall clock, added 2026-09-27 for the
#     run-limits hook). Shape: [VAR=x ...] [bash|sh|zsh] <dir>/bounded.sh <minutes> -- <archive>.
#     bounded.sh runs its command in the same directory, so the trees do not change. It must
#     sit in the SAME directory as the archive script, so the wrapper that runs is the
#     committed one next to the script under judgement, not a file at some other path.
bm = re.match(
    r'^((?:[A-Za-z_][A-Za-z_0-9]*=(?:"[^"]*"|\'[^\']*\'|[^\s]*)\s+)*)'
    r'(?:(?:bash|sh|zsh)\s+)?("[^"]*"|\'[^\']*\'|[^\s]*bounded\.sh)\s+\d+\s+--\s+(.*)$', inv)
bounded_dir = None
if bm:
    bpath = bm.group(2).strip('"\'')
    if os.path.basename(bpath) != 'bounded.sh':
        deny('the wrapper %r is not scripts/bounded.sh' % bpath[:60])
    bounded_dir = resolve(tree, os.path.dirname(bpath) or '.')
    inv = bm.group(1) + bm.group(3)
m = re.match(
    r'^(?:[A-Za-z_][A-Za-z_0-9]*=(?:"[^"]*"|\'[^\']*\'|[^\s]*)\s+)*'
    r'(?:(?:bash|sh|zsh)\s+)?("[^"]*"|\'[^\']*\'|[^\s]+)(?:\s.*)?$', inv)
tok = m.group(1).strip('"\'') if m else ''
if not any(s in tok for s in SCRIPTS):
    deny('the archive/publish script is named but is not the command being run '
         '(command word: %r)' % (tok[:60] or inv[:60]))

# 5) Both candidate trees. ios-archive.sh reads the process cwd; android-archive.sh reads
#    its own directory. Hand back both and let the caller deny on either.
cands = [tree]
script_dir = resolve(tree, os.path.dirname(tok)) if '/' in tok else tree
if script_dir != tree:
    cands.append(script_dir)
if bounded_dir is not None and bounded_dir != script_dir:
    deny('scripts/bounded.sh (%s) and the archive script (%s) are not in the same directory'
         % (bounded_dir, script_dir))
emit(*['TREE|' + c for c in cands])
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

  # A command that merely READS or STAGES one of those scripts is not a publish.
  # Deliberately narrow: ONE simple invocation of a command that cannot execute its
  # argument, with no chaining, redirection or substitution, so it cannot reach an
  # executing archive. (Second half of issue #391.) The `git` verbs are listed one by
  # one — `git bisect run <script>` and `git submodule foreach` DO execute, so a bare
  # `git` prefix would be a hole. Without them a sprint that edits the archive scripts
  # cannot `git add` its own work, which is exactly the shape of PR #395/#397.
  read_only_mention='^[[:space:]]*((grep|rg|cat|head|tail|wc|ls|stat|file|nl)|(sed[[:space:]]+-n)|(git[[:space:]]+(add|diff|show|log|status|blame|restore|checkout|stash|grep)))([[:space:]][^;&|<>`$()]*)?$'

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
    # #397: and judge EVERY tree the command could build in, not the one that looks best.
    verdict="$(resolve_build_tree "$cmd" "$hook_cwd")"

    case "$verdict" in
      DENY\|*)
        deny "AUTONOMOUS MODE: refusing an archive/publish command whose build tree cannot be read unambiguously -- ${verdict#DENY|}. Send it as: [cd <sprint worktree> &&] [bash scripts/bounded.sh <minutes> --] bash scripts/<archive script> <flags>, with no pipe, redirection, substitution or extra command. (issue #397)"
        ;;
    esac

    while IFS= read -r _line; do
      [ -z "$_line" ] && continue
      tree="${_line#TREE|}"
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
        && deny "AUTONOMOUS MODE: the archive/publish scripts auto-resolve to PRODUCTION on qariah-main, and this command reaches $tree (branch qariah-main). Autonomous runs publish beta from a sprint worktree only -- run the archive with the sprint worktree as BOTH the working directory and the script's own location, or stop the autonomous run (remove .claude/.autonomous-run) to publish deliberately."
    done <<< "$verdict"   # a here-string, NOT a pipe: `deny`'s exit must leave THIS shell
  fi
fi

exit 0
