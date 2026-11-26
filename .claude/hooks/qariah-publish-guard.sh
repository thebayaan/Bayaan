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


# Is this command one of the exact public-beta publish commands? (2026-11-01, the Promoter.)
# Prints "CMD|<script>" (and "BUILD|<n>" for the TestFlight step) when it is, or nothing. The
# shapes are a closed list, because an approval admits only what it names: an iOS public-beta
# upload, the QF-production AAB (no upload flag, so it publishes nothing by itself), a Play
# upload to the beta track, and the TestFlight group step. Every other shape falls through to
# the old deny.
promotion_command() {
  QP_CMD="$1" QP_CWD="$2" QP_PROJ="${CLAUDE_PROJECT_DIR:-}" python3 - <<'PY'
import os, re, shlex
cmd = os.environ.get('QP_CMD', '').strip()
# A glob (* ? [) makes bash run a file other than the text names, so refuse it too (#1066).
# 2026-11-26 (review of D5): a bare `$` too. `--notes-file=/x$IFS--fraction=1` is one token to
# shlex, and two words to bash, so it smuggled a second flag past the shape check. Also `\`, `~`
# and `!` (history and home expansion), as auditor_lab_command refuses them.
if any(t in cmd for t in ('`', '$', '\\', '~', '!', '<', '>', '|', ';', '\n', '(', ')', '{', '}', '*', '?', '[')):
    raise SystemExit(0)
# [cd <dir> &&] [bash scripts/bounded.sh <m> --] [VERIFY_FIX=1] [bash] <script> <args>
parts = cmd.split('&&')
if len(parts) > 2:
    raise SystemExit(0)
inv = parts[-1].strip()
if '&' in inv:
    raise SystemExit(0)
if len(parts) == 2 and not re.match(r'^\s*cd\s+\S+\s*$', parts[0]):
    raise SystemExit(0)
try:
    toks = shlex.split(inv)
except ValueError:
    raise SystemExit(0)
# `VERIFY_FIX=1` is the documented recovery for a version-drift abort. It may stand before
# bounded.sh or before the script.
if toks and toks[0] == 'VERIFY_FIX=1':
    toks = toks[1:]
if len(toks) >= 2 and toks[0] in ('bash', 'sh', 'zsh') and toks[1].endswith('bounded.sh'):
    toks = toks[1:]
if toks and toks[0].endswith('bounded.sh'):
    if len(toks) < 3 or not toks[1].isdigit() or toks[2] != '--':
        raise SystemExit(0)
    toks = toks[3:]
if toks and toks[0] == 'VERIFY_FIX=1':
    toks = toks[1:]
if toks and toks[0] in ('bash', 'sh', 'zsh', 'node'):
    toks = toks[1:]
if not toks:
    raise SystemExit(0)
script, args = os.path.basename(toks[0]), toks[1:]
ok = False
build = None
shape = None
if script == 'ios-archive.sh':
    if sorted(args) == sorted(['--upload', '--public-beta', '-y']):
        ok, shape = True, 'pb-ios'
    elif sorted(args) == sorted(['--upload', '--prod', '-y']):
        # Production on iOS (D5 A): a clean-icon "Qariah" archive. The public-beta binary
        # carries the PB icon and "Qariah PB", so it cannot go to the App Store.
        ok, shape = True, 'prod-ios'
elif script == 'android-archive.sh':
    ok = sorted(args) == sorted(['--bundle', '--prod'])
    shape = 'pb-aab' if ok else None
elif script == 'android-upload-play.sh':
    # No path: the script then takes the AAB of its own tree, the one that was just built.
    ok = args == ['--track=beta']
    shape = 'pb-play' if ok else None
def project_script():
    # It must be the committed script of the project, not a file of the same name, and the
    # command must be one part (no cd in front).
    proj = os.environ.get('QP_PROJ', '')
    cwd = os.environ.get('QP_CWD', '') or proj
    real = os.path.realpath(os.path.join(cwd, toks[0]))
    return len(parts) == 1 and bool(proj) and \
        real == os.path.realpath(os.path.join(proj, 'scripts', script))
if script == 'testflight-public-beta.mjs':
    m = [a for a in args if re.fullmatch(r'--build=\d+', a)]
    rest = [a for a in args if a not in m and a != '--apply' and not a.startswith('--whats-new-file=')]
    ok = '--apply' in args and len(m) == 1 and not rest and project_script()
    if ok:
        build, shape = m[0].split('=')[1], 'pb-tf'
elif script == 'asc-submit-release.mjs':
    # Weekly production, iOS (Graph v2, D5 A): submit the approved TestFlight build as a new
    # App Store version with a phased release. Exactly --build, --whats-new-file (an absolute
    # path) and --apply.
    m = [a for a in args if re.fullmatch(r'--build=\d+', a)]
    wn = [a for a in args if re.fullmatch(r'--whats-new-file=/[A-Za-z0-9._/-]+', a)]
    ok = sorted(args) == sorted(m + wn + ['--apply']) and len(m) == 1 and len(wn) == 1 and project_script()
    if ok:
        build, shape = m[0].split('=')[1], 'prod-asc'
elif script == 'play-rollout-mirror.mjs':
    # Weekly production, Android: put the approved public-beta version code from the beta
    # track on production at 1 %. Exactly these words; the mirror then follows the iOS rung.
    m = [a for a in args if re.fullmatch(r'--version-code=\d+', a)]
    nf = [a for a in args if re.fullmatch(r'--notes-file=/[A-Za-z0-9._/-]+', a)]
    want = ['promote', '--from=beta', '--fraction=0.01', '--apply']
    ok = len(args) == 6 and args[:1] == ['promote'] and len(m) == 1 and len(nf) == 1 and \
        sorted(args) == sorted(want + m + nf) and project_script()
    if ok:
        build, shape = m[0].split('=')[1], 'prod-play'
if build:
    print('BUILD|' + build)
if ok and shape:
    print('SHAPE|' + shape)
    print('CMD|' + script)
PY
}

# The scripts that a publish in the project (main) checkout runs must be the trunk's: the named
# script, owner-reply.mjs (the guard's own verify) and scripts/lib/, each equal to
# origin/qariah-main in the working tree, and no untracked file under scripts/ (review of D5,
# 2026-11-26). Fails closed when origin/qariah-main is not there.
proj_scripts_on_trunk() { # $@ = paths under scripts/
  local proj="${CLAUDE_PROJECT_DIR:-}" p
  [ -n "$proj" ] || return 1
  git -C "$proj" rev-parse -q --verify refs/remotes/origin/qariah-main >/dev/null 2>&1 || return 1
  for p in "$@"; do
    git -C "$proj" diff --quiet origin/qariah-main -- "scripts/$p" 2>/dev/null || return 1
  done
  [ -z "$(git -C "$proj" ls-files --others --exclude-standard -- scripts 2>/dev/null)" ] || return 1
}

# Ask GitHub, through the committed script, for the started publish. Prints
# "<action> <build> <sha>" on success. Fails closed: no script, no network, no approval.
verified_promotion() {
  local proj="${CLAUDE_PROJECT_DIR:-}"
  [ -n "$proj" ] && [ -f "$proj/scripts/owner-reply.mjs" ] || return 1
  # A hook that hangs can count as a non-blocking error, so end the check here and deny.
  perl -e 'alarm shift; exec @ARGV' 45 node "$proj/scripts/owner-reply.mjs" promotion verify 2>/dev/null
}

# Is this command the Release Auditor's telemetry-off sideload build? (#1066.) The command must
# be exactly: [cd <dir> &&] [bash <dir>/bounded.sh <m> --] [bash] <dir>/android-archive.sh with
# --lab and at most --prod and --clean. android-archive.sh refuses --lab together with --bundle or
# --upload, so this shape builds an APK and uploads nothing. No VAR= prefix, no other command, no
# substitution: every other shape gets the normal checks. Prints
# "OK|<tree>|<script>|<bounded.sh or ->", each a real path, for auditor_lab_admitted to judge.
# A script word without a `/` is refused: bash then searches PATH, so the file is unknown.
auditor_lab_command() {
  QP_CMD="$1" QP_CWD="$2" QP_PROJ="${CLAUDE_PROJECT_DIR:-}" python3 - <<'PY'
import os, re, shlex
cmd = os.environ.get('QP_CMD', '').strip()
# A glob (* ? [) makes bash run a file other than the text names, so refuse it too.
if any(t in cmd for t in ('`', '$', '<', '>', '|', ';', '\n', '(', ')', '{', '}', '\\', '*', '?', '[')):
    raise SystemExit(0)
base =os.environ.get('QP_CWD', '') or os.environ.get('QP_PROJ', '')
if not base or not os.path.isabs(base):
    raise SystemExit(0)
parts = cmd.split('&&')
if len(parts) > 2:
    raise SystemExit(0)
tree = base
if len(parts) == 2:
    m = re.match(r'^\s*cd\s+(\S+)\s*$', parts[0])
    if not m:
        raise SystemExit(0)
    try:
        d = shlex.split(m.group(1))
    except ValueError:
        raise SystemExit(0)
    if len(d) != 1:
        raise SystemExit(0)
    # A `..` after a symlink: realpath() resolves the link first, but `cd` applies `..` to the
    # logical path, so the two name different trees (#1066 review). Refuse any `..` segment.
    if '..' in os.path.expanduser(d[0]).split('/'):
        raise SystemExit(0)
    tree = os.path.join(base, os.path.expanduser(d[0]))
if not os.path.isdir(tree):
    raise SystemExit(0)
tree = os.path.realpath(tree)
inv = parts[-1].strip()
if '&' in inv:
    raise SystemExit(0)
try:
    toks = shlex.split(inv)
except ValueError:
    raise SystemExit(0)


def real(tok):
    # The file that runs, from the text: a word with no `/` is a PATH search, so refuse it.
    if '/' not in tok:
        raise SystemExit(0)
    path = os.path.realpath(os.path.join(tree, os.path.expanduser(tok)))
    if not os.path.isfile(path):
        raise SystemExit(0)
    return path


shells = ('bash', 'sh', 'zsh')
bounded = '-'
if len(toks) >= 2 and toks[0] in shells and os.path.basename(toks[1]) == 'bounded.sh':
    toks = toks[1:]
if toks and os.path.basename(toks[0]) == 'bounded.sh':
    if len(toks) < 3 or not toks[1].isdigit() or toks[2] != '--':
        raise SystemExit(0)
    bounded = real(toks[0])
    toks = toks[3:]
if toks and toks[0] in shells:
    toks = toks[1:]
if not toks or os.path.basename(toks[0]) != 'android-archive.sh':
    raise SystemExit(0)
script = real(toks[0])
args = toks[1:]
if '--lab' in args and set(args) <= {'--lab', '--prod', '--clean'} and len(args) == len(set(args)):
    print('OK|%s|%s|%s' % (tree, script, bounded))
PY
}

# Are the scripts of a tree the committed ones? (#1066 review.) Every git call fails closed: an
# error, such as a broken index, is a "no". `git status` does not see a file marked skip-worktree
# or assume-unchanged, so refuse any index entry that is not a plain "H", and compare each named
# file under scripts/ with its blob in HEAD.
tree_scripts_pristine() { # $1=top of the tree  $2...=file names under scripts/
  local top="$1" out f disk blob
  shift
  out="$(git -C "$top" status --porcelain -- scripts .claude 2>/dev/null)" || return 1
  [ -z "$out" ] || return 1
  out="$(git -C "$top" ls-files -v -- scripts .claude 2>/dev/null)" || return 1
  [ -n "$out" ] || return 1
  printf '%s\n' "$out" | grep -qv '^H ' && return 1
  for f in "$@"; do
    disk="$(git -C "$top" hash-object -- "$top/scripts/$f" 2>/dev/null)" || return 1
    blob="$(git -C "$top" rev-parse --verify -q "HEAD:scripts/$f" 2>/dev/null)" || return 1
    [ -n "$disk" ] && [ "$disk" = "$blob" ] || return 1
  done
  return 0
}

# Admit the Auditor's --lab build in its own audit tree (#1066). The Auditor builds in
# ../qariah-v2-audit-<sha>, detached at the qariah-main commit, so the branch check below reads
# it as qariah-main, and publish_re reads its --prod as a production publish. All must hold:
#   - the marker holds "auditor" (the Auditor writes it with `printf auditor`);
#   - the command is the --lab shape of auditor_lab_command, and resolve_build_tree reads it;
#   - the command runs in the TOP of a worktree named qariah-v2-audit-*, in the directory that
#     holds the project, and a worktree of this same repository;
#   - the script is <top>/scripts/android-archive.sh, and bounded.sh (if any) is
#     <top>/scripts/bounded.sh: not a file of the same name in a subdirectory or on PATH;
#   - the tree has no changed file under scripts/ or .claude/, as on the promotion path.
auditor_lab_admitted() {
  local proj="${CLAUDE_PROJECT_DIR:-}"
  [ -n "$proj" ] && [ -f "$proj/.claude/.autonomous-run" ] || return 1
  [ "$(tr -d '[:space:]' < "$proj/.claude/.autonomous-run")" = auditor ] || return 1
  local parsed _ok tree script bounded verdict parent common top tcommon
  parsed="$(auditor_lab_command "$cmd" "$hook_cwd")"
  case "$parsed" in OK\|*) ;; *) return 1 ;; esac
  IFS='|' read -r _ok tree script bounded <<< "$parsed"
  verdict="$(resolve_build_tree "$cmd" "$hook_cwd")"
  case "$verdict" in DENY\|*|'') return 1 ;; esac
  parent="$(cd "$proj/.." 2>/dev/null && pwd -P)" || return 1
  common="$(git -C "$proj" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  common="$(cd "$common" 2>/dev/null && pwd -P)" || return 1
  top="$(git -C "$tree" rev-parse --show-toplevel 2>/dev/null)" || return 1
  top="$(cd "$top" 2>/dev/null && pwd -P)" || return 1
  [ "$tree" = "$top" ] || return 1
  case "$(basename "$top")" in qariah-v2-audit-?*) ;; *) return 1 ;; esac
  [ "$(dirname "$top")" = "$parent" ] || return 1
  tcommon="$(git -C "$top" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  tcommon="$(cd "$tcommon" 2>/dev/null && pwd -P)" || return 1
  [ "$tcommon" = "$common" ] || return 1
  [ "$script" = "$top/scripts/android-archive.sh" ] || return 1
  [ "$bounded" = - ] || [ "$bounded" = "$top/scripts/bounded.sh" ] || return 1
  if [ "$bounded" = - ]; then
    tree_scripts_pristine "$top" android-archive.sh || return 1
  else
    tree_scripts_pristine "$top" android-archive.sh bounded.sh || return 1
  fi
  return 0
}

deny() { echo "BLOCKED by qariah-publish-guard: $1" >&2; exit 2; }

# 1) Always-banned, every mode.
# grep reads one line at a time, so a `\` + newline split a command over two lines and its
# flag escaped every deny below (2026-11-26, reproduced on qariah-main). Every deny reads the
# command as ONE line: cmd_one turns each newline into a space.
cmd_one="$(printf '%s' "$cmd" | tr '\n\r' '  ')"
printf '%s' "$cmd_one" | grep -Eq -- '(^|[[:space:]])--no-verify([[:space:]]|$)' \
  && deny "--no-verify is banned (hard-rule #7). A pre-commit failure means the commit didn't happen — fix it and make a NEW commit."
printf '%s' "$cmd_one" | grep -Eq -- 'git[[:space:]]+commit([[:space:]].*)?--amend' \
  && deny "git commit --amend is banned (hard-rule #8). Always a new commit."
printf '%s' "$cmd_one" | grep -Eq -- 'git[[:space:]]+push([[:space:]].*)?(--force([[:space:]]|=|$)|--force-with-lease|[[:space:]]-f([[:space:]]|$))' \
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
  # Added 2026-11-01: --track=beta and --upload=beta. The Play beta track IS the public beta
  # on Android, so the old ceiling let an autonomous run publish it with no approval.
  # Also the TestFlight step that puts a build in front of the external group.
  # `play-rollout-mirror.mjs mirror --apply` too (review of D5): it raises the Android production
  # fraction to the iOS rung, also after a `hold prod`. The launch agent runs it outside any
  # Claude session, so the hook never sees that run. `halt --apply` (a stop) stays allowed.
  # Added 2026-11-26 (Graph v2, D5 A): the two production writes of the weekly path, an App
  # Store version submit and a Play promote with --apply. Before this, an autonomous run could
  # run `play-rollout-mirror.mjs promote --apply` with no approval.
  publish_re='--public-beta|(^|[[:space:]])--prod([[:space:]]|=|$)|promote-beta-to-prod|--track[[:space:]=](production|prod|beta)([[:space:]]|$)|--upload[[:space:]=](production|prod|beta)([[:space:]]|$)|asc-phased-release\.mjs([[:space:]]+[^[:space:]]+)*[[:space:]]+(complete|resume)([[:space:]]|$)|release-cadence\.sh|testflight-public-beta\.mjs[^;&|]*--apply|asc-submit-release\.mjs[^;&|]*--apply|play-rollout-mirror\.mjs[^;&|]*(promote|mirror)[^;&|]*--apply|play-rollout-mirror\.mjs[^;&|]*--apply[^;&|]*(promote|mirror)'

  # The shell removes quotes and backslashes, and these greps read text. So read the text
  # with them removed too: `--public-'beta'` is `--public-beta` when it runs.
  # One line (see cmd_one), with quotes and backslashes removed.
  cmd_flat="$(printf '%s' "$cmd_one" | tr -d "'\"\\\\")"

  # A glob in the name of a production script (`testflight-public-beta.m?s --apply`) runs that
  # script, but no pattern below reads its name. Refuse a word with a glob character that looks
  # like a path or a file name (it has a `/`, or a `.` and letters), in a command with a publish
  # flag. `ls scripts/*.sh` with no publish flag stays allowed.
  if printf '%s' "$cmd_flat" | grep -Eq -- '--apply|--prod|--public-beta|--track|--upload|(^|[[:space:]])(promote|complete|resume)([[:space:]]|$)' \
     && QG_CMD="$cmd_one" python3 -c '
import os, re, sys
for w in os.environ["QG_CMD"].split():
    if re.search(r"[*?\[]", w) and ("/" in w or re.search(r"\.[A-Za-z*?\[]", w)):
        sys.exit(0)
sys.exit(1)'; then
    deny "AUTONOMOUS MODE: a glob in a script name, in a command with a publish flag. Name the script in full."
  fi

  # A session must not write Omar's approval. This stops an accident or an injected
  # instruction. It does not stop a determined forger: see scripts/lib/promotion-approval.mjs.
  printf '%s' "$cmd_flat" | grep -Eqi -- 'owner-reply:[[:space:]]*go[[:space:]]|(^|[^a-z-])go[[:space:]]+(public-beta|prod)[[:space:]]+[0-9]+' \
    && deny "AUTONOMOUS MODE: only Omar writes a release approval. Do not put the text of one in a command."
  # 2026-11-26 (D5 A): the weekly path reads the Auditor's and the Promoter's record lines as
  # its approval, so a command must not write one by hand either. The scripts build these
  # lines in code (release-audit.mjs post, owner-reply.mjs promotion, weekly-prod.mjs plan).
  printf '%s' "$cmd_flat" | grep -Eqi -- 'promotion:[[:space:]]*(PLANNED|STARTED|DONE|FAILED)[[:space:]]|release-audit:[[:space:]]*(NOT[[:space:]]+)?READY[[:space:]]' \
    && deny "AUTONOMOUS MODE: only the scripts write a release record line (READY, PLANNED, STARTED, DONE). Do not put the text of one in a command."

  # The one way through: the exact publish commands, with a started publish that GitHub
  # confirms, in a tree whose HEAD is the commit that the READY line named. Public beta: the
  # four shapes of promotion_command. Production (D5 A, 2026-11-26): the two store writes of
  # the weekly path, for the approved build, in the main checkout.
  promo_admitted=0
  if printf '%s' "$cmd_flat" | grep -Eq -- "$publish_re"; then
    promo="$(promotion_command "$cmd" "$hook_cwd")"
    if [ -n "$promo" ]; then
      approved="$(verified_promotion)" \
        || deny "AUTONOMOUS MODE: no started publish that GitHub confirms. Run 'owner-reply.mjs promotion next --action=public-beta|prod --write', then 'promotion start'. Only Omar's reply, or for production the weekly rule (D5 A), makes one."
      read -r appr_action appr_build appr_sha <<<"$approved"
      promo_script="$(printf '%s\n' "$promo" | sed -n 's/^CMD|//p')"
      promo_shape="$(printf '%s\n' "$promo" | sed -n 's/^SHAPE|//p')"
      # Each approval admits only its own shapes (2026-11-26, D5 A). A public-beta approval
      # admits the four public-beta shapes. A production approval (an owner `go prod` reply or
      # the weekly path) admits three: the iOS --prod archive in a tree that is ONE records
      # commit on the approved commit (so its build is the approved build + 1), the App Store
      # submit of that build, and the Play promote of the approved version code from the beta
      # track at 1 %. No phased-release change, no Play production upload.
      case "$appr_action:$promo_shape" in
        public-beta:pb-ios | public-beta:pb-aab | public-beta:pb-play | public-beta:pb-tf) ;;
        prod:prod-ios | prod:prod-asc | prod:prod-play) ;;
        *) deny "AUTONOMOUS MODE: the started publish is $appr_action $appr_build; it does not admit this $promo_script command." ;;
      esac
      want_build="$appr_build"
      [ "$promo_shape" = prod-asc ] && want_build=$((appr_build + 1))
      if [ "$promo_shape" = pb-tf ] || [ "$promo_shape" = prod-asc ] || [ "$promo_shape" = prod-play ]; then
        proj_scripts_on_trunk "$promo_script" owner-reply.mjs lib \
          || deny "AUTONOMOUS MODE: scripts/$promo_script, scripts/owner-reply.mjs or scripts/lib/ in the project checkout differ from origin/qariah-main, so they are not the approved scripts."
        [ "$(printf '%s\n' "$promo" | sed -n 's/^BUILD|//p')" = "$want_build" ] \
          || deny "AUTONOMOUS MODE: the command names another build than the approved build $want_build."
      else
        verdict="$(resolve_build_tree "$cmd" "$hook_cwd")"
        case "$verdict" in
          DENY\|*) deny "AUTONOMOUS MODE: refusing a public-beta command whose build tree cannot be read -- ${verdict#DENY|}." ;;
        esac
        while IFS= read -r _line; do
          [ -z "$_line" ] && continue
          tree="${_line#TREE|}"
          if [ "$promo_shape" = prod-ios ]; then
            # One records commit on the approved commit: HEAD's only parent is the approved
            # commit, and HEAD changes files under planning/ only. The code is the code that
            # the Auditor marked READY; only the build number moves (+1).
            [ "$(git -C "$tree" rev-parse HEAD^ 2>/dev/null)" = "$appr_sha" ] \
              && ! git -C "$tree" rev-parse -q --verify HEAD^2 >/dev/null 2>&1 \
              || deny "AUTONOMOUS MODE: an iOS production archive needs a tree that is one records commit on the approved commit $appr_sha."
            _changed="$(git -C "$tree" diff --name-only --no-renames HEAD^ HEAD 2>/dev/null)" \
              || deny "AUTONOMOUS MODE: cannot read the records commit of $tree."
            [ -n "$_changed" ] && ! printf '%s\n' "$_changed" | grep -qv '^planning/' \
              || deny "AUTONOMOUS MODE: the commit on top of $appr_sha in $tree must change files under planning/ only."
            # No tracked file may differ from HEAD anywhere in the tree: the archive must build
            # the committed code, which is the audited code.
            [ -z "$(git -C "$tree" status --porcelain --untracked-files=no 2>/dev/null)" ] \
              && git -C "$tree" status --porcelain >/dev/null 2>&1 \
              || deny "AUTONOMOUS MODE: $tree has changed tracked files, so its code is not the approved commit."
          else
            [ "$(git -C "$tree" rev-parse HEAD 2>/dev/null)" = "$appr_sha" ] \
              || deny "AUTONOMOUS MODE: $tree is not at the approved commit $appr_sha."
          fi
          # A publish changes version files in the tree, so those may differ. The scripts may not.
          _top="$(git -C "$tree" rev-parse --show-toplevel 2>/dev/null)" && [ -n "$_top" ] \
            || deny "AUTONOMOUS MODE: cannot read the git tree of $tree."
          _files="$promo_script"
          printf '%s' "$cmd" | grep -q 'bounded\.sh' && _files="$_files bounded.sh"
          # shellcheck disable=SC2086 # two plain file names, split on purpose
          tree_scripts_pristine "$_top" $_files \
            || deny "AUTONOMOUS MODE: $tree has changed, hidden or unreadable files under scripts/ or .claude/, so it is not the approved commit."
        done <<< "$verdict"
      fi
      promo_admitted=1
    fi
  fi
  [ "$promo_admitted" = 1 ] && exit 0

  # The Auditor's telemetry-off sideload APK in its audit tree uploads nothing (#1066).
  auditor_lab_admitted && exit 0

  printf '%s' "$cmd_flat" | grep -Eq -- "$publish_re" \
    && deny "AUTONOMOUS MODE: public-beta / production publishing needs human approval. An autonomous sprint may publish to internal TestFlight + Play internal ONLY. The wrapper stops at the final gate for you to promote wider."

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
