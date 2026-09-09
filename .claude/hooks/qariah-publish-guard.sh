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
cmd="$(printf '%s' "$raw" | python3 -c 'import sys,json
try:
    print(json.load(sys.stdin).get("tool_input",{}).get("command",""))
except Exception:
    print("")' 2>/dev/null || true)"
[ -z "$cmd" ] && cmd="$raw"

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

  if printf '%s' "$cmd" | grep -Eq -- 'ios-archive\.sh|android-archive\.sh|android-upload-play\.sh'; then
    branch="$(git -C "${CLAUDE_PROJECT_DIR:-.}" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '')"
    [ "$branch" = "qariah-main" ] \
      && deny "AUTONOMOUS MODE: the archive/publish scripts auto-resolve to PRODUCTION on qariah-main. Autonomous runs publish beta from a sprint branch only — check out the sprint branch, or stop the autonomous run (remove .claude/.autonomous-run) to publish prod under direct supervision."
  fi
fi

exit 0
