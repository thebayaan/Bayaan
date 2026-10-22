#!/usr/bin/env bash
# check-url-leaks.sh — fail if a real storage-origin URL leaked into OSS-bound source.
#
# Companion to scripts/publish-to-public.sh. That script builds the public mirror
# (Qariah/mobile-app) by STRIPPING workspace docs / ops scripts / real data, then
# REDACTING any surviving storage tokens across all history. The redaction is a SILENT
# safety net: a hardcoded R2 URL that creeps into app source would be quietly rewritten to
# cdn.example.com at publish time, NOT flagged. That hides the mistake instead of fixing it
# — the runtime URL is supposed to come from an EXPO_PUBLIC_* env var, never source.
#
# This check surfaces such leaks so they become a deliberate env-var decision, not a
# silent rewrite. It runs at sprint close (/qariah-post-sprint Step 12). It also runs in
# CI on every pull request and every push to qariah-main
# (.github/workflows/url-leak-guard.yml, TECH_DEBT #189), because docs and ops state files
# change outside a sprint.
#
# Scope = exactly the files that SURVIVE publish-to-public.sh: every tracked + untracked
# (gitignored excluded) file MINUS the publish strip set — planning/ + .claude/ + workspace
# .md, the real catalog/fallback/timestamp data, and any scripts/ file that touches a
# storage/infra token (those are stripped, so a token there never reaches OSS).
#
# Exit 0 = clean. Exit 1 = leak found (prints the offending lines + the fix).
#
# ⚠️  GATE_TOKENS, GATE_SECRET_PATTERNS, GATE_STORAGE_HOST_RE, GATE_STORAGE_HOST_ALLOW,
#     storage_host_leaks, SCRIPT_OPS_TOKENS and the strip lists are MIRRORED from
#     publish-to-public.sh. If you change one, change the other. (They are intentionally
#     duplicated rather than sourced so each script stays independently runnable.)
#     scripts/__tests__/check-url-leaks.test.mjs fails when the two copies differ.

set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

# Real storage origins that must never ship in OSS source (mirror of publish GATE_TOKENS):
GATE_TOKENS='qariah-storage|qariah-audio|r2\.dev|b862a6da5618|pub-df67a0b98f'

# TECH_DEBT #181: the gate must not depend on the literal list above. A future hardcoded
# secret or storage host would pass a list that does not name it. Two more checks make the
# gate self-enforcing. MIRRORED in publish-to-public.sh (a test keeps the two copies equal:
# scripts/__tests__/check-url-leaks.test.mjs).
#
# 1. Secret shapes. DETECT-ONLY: no redaction rule can rewrite a secret that nobody knows
#    yet, so a match aborts the publish. A private key header, a PostHog project key
#    (phc_), a Sentry DSN, and the vendor key formats AWS, GitHub, Slack, Anthropic, Stripe.
GATE_SECRET_PATTERNS='-----BEGIN [A-Z ]*PRIVATE KEY-----(\\n|\\r|[[:space:]]*$)|phc_[A-Za-z0-9]{30,}|https://[0-9a-f]{16,}@[A-Za-z0-9.-]*sentry\.io|AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{30,}|xox[baprs]-[A-Za-z0-9-]{10,}|sk-ant-[A-Za-z0-9_-]{20,}|sk_live_[A-Za-z0-9]{16,}'
# 2. A host on a storage provider. It is a leak unless it is on the allow list below.
#    (r2.dev is not here: GATE_TOKENS blocks it, even for a placeholder name.)
GATE_STORAGE_HOST_RE='https?://[A-Za-z0-9._-]+\.(r2\.cloudflarestorage\.com|wasabisys\.com|amazonaws\.com|backblazeb2\.com|digitaloceanspaces\.com|blob\.core\.windows\.net|storage\.googleapis\.com)'
# Not a leak, and tested against the host only: (a) the provider's own generic endpoint,
# the same for every customer (s3.wasabisys.com, s3.us-east-1.amazonaws.com); (b) an
# explicit placeholder name. Add a name here ONLY when it is a placeholder.
GATE_STORAGE_HOST_ALLOW='^(s3([.-][a-z0-9-]+)*\.(wasabisys|amazonaws)\.com|(your-|YOUR_|example|placeholder|my-bucket|bucket-name)[A-Za-z0-9_.-]*)$'

# Print each URL on a storage-provider host that is not on the allow list, as
# `<git grep location>:<url>`. The arguments go to `git grep` after the pattern:
# revisions, then `--`, then pathspecs.
storage_host_leaks() {
  local line host
  git grep -nIoE -e "${GATE_STORAGE_HOST_RE}" "$@" 2>/dev/null | while IFS= read -r line; do
    host="${line##*://}"
    [[ "${host}" =~ ${GATE_STORAGE_HOST_ALLOW} ]] || printf '%s\n' "${line}"
  done || true
}

# Tokens that mark a scripts/ file as ops/infra (publish strips it → exclude from the scan,
# because a stripped file's tokens never reach OSS). Broader than GATE_TOKENS: a script can
# reveal infra via creds/SDK/DB handles without a literal CDN URL. (mirror of publish)
SCRIPT_OPS_TOKENS='qariah-storage|qariah-audio|r2\.dev|b862a6da5618|pub-df67a0b98f|CF_ACCESS|CF_SECRET|aws4fetch|S3Client|PutObjectCommand|MONGO_URL|mongodb'

# Static publish-strip set — workspace docs + real data + the OSS tooling itself (which
# legitimately carries these tokens as strip/redact rules). (mirror of publish STRIP_*)
STATIC_EXCLUDES=(
  'planning/' '.planning/' '.claude/'
  'CLAUDE.md' 'HANDOFF.md' 'DIVERGENCE_LEDGER.md' 'TECH_DEBT.md' 'TECH_DEBT_ARCHIVE.md'
  'CONTRIBUTING-CLAUDE-CLOUD.md' 'COLLABORATORS.md'
  'assets/data/catalog.json' 'data/reciters-fallback.json'
  'assets/data/timestampManifest.json' 'data/timestampManifest.json'
  'scripts/oss-placeholders/'
  'scripts/publish-to-public.sh' 'scripts/check-url-leaks.sh'
  'scripts/rfc-leak-check.sh' 'scripts/__tests__/rfc-leak-check.test.mjs'
)

# Dynamically discover ops scripts (any scripts/ file touching a storage/infra token) so the
# exclude set never drifts as new ops scripts land — and matches publish's eventual strip.
# `--untracked` so a not-yet-committed ops script is excluded too (publish would strip it
# once committed). Single `git grep -l` invocation + `|| true`: a per-file grep loop would
# abort under `set -e` on the first non-matching file and silently yield zero matches.
OPS_SCRIPTS=()
while IFS= read -r f; do
  if [[ -n "${f}" ]]; then OPS_SCRIPTS+=("${f}"); fi
done < <(git grep --untracked -lIE "${SCRIPT_OPS_TOKENS}" -- 'scripts/*' 2>/dev/null || true)

# Build the git-grep pathspec: scan everything (.), minus the strip set.
PATHSPEC=('.')
# `${OPS_SCRIPTS[@]+...}` keeps an empty array safe under `set -u` on bash 3.2
# (the macOS default). A tree with no ops script would stop here otherwise.
for p in "${STATIC_EXCLUDES[@]}" ${OPS_SCRIPTS[@]+"${OPS_SCRIPTS[@]}"}; do
  PATHSPEC+=(":(exclude)${p}")
done

# Scan. Capture to a variable — do NOT pipe `git grep` into `head` inside an `if`: under
# `pipefail`, grep getting SIGPIPE from an early-closing `head` makes the pipeline report
# non-zero and the `if` wrongly takes the clean branch, masking a real leak. `--untracked`
# catches brand-new uncommitted files; gitignored files (.env.local) stay excluded.
LEAKS="$(git grep --untracked -nIE "${GATE_TOKENS}" -- "${PATHSPEC[@]}" 2>/dev/null || true)"
# Names only (-l): the value of a secret must not reach the terminal or a log. `-e` is
# required: the pattern starts with `-----BEGIN`, which git grep would read as an option.
SECRET_FILES="$(git grep --untracked -lIE -e "${GATE_SECRET_PATTERNS}" -- "${PATHSPEC[@]}" 2>/dev/null || true)"
HOST_LEAKS="$(storage_host_leaks --untracked -- "${PATHSPEC[@]}")"

if [[ -n "${LEAKS}${SECRET_FILES}${HOST_LEAKS}" ]]; then
  if [[ -n "${LEAKS}" ]]; then
    LINES="$(printf '%s\n' "${LEAKS}" | wc -l | tr -d ' ')"
    printf '\033[31m❌ URL-leak check: %s storage-origin token(s) in OSS-bound source:\033[0m\n' "${LINES}" >&2
    printf '%s\n' "${LEAKS}" >&2
  fi
  if [[ -n "${SECRET_FILES}" ]]; then
    printf '\033[31m❌ URL-leak check: a secret shape is in these OSS-bound files (value withheld):\033[0m\n' >&2
    printf '%s\n' "${SECRET_FILES}" >&2
  fi
  if [[ -n "${HOST_LEAKS}" ]]; then
    printf '\033[31m❌ URL-leak check: a storage-provider host that is not a placeholder:\033[0m\n' >&2
    printf '%s\n' "${HOST_LEAKS}" >&2
  fi
  printf '\033[31m\nFix: move the URL to an EXPO_PUBLIC_* env var (real value in .env.local,\n' >&2
  printf '     placeholder in .env.example), OR if it is doc/example text use a\n' >&2
  printf '     cdn.example.com / your-*-bucket placeholder. Move a secret to .env.local\n' >&2
  printf '     or a secret store. Do not rely on the publish redaction net — it rewrites\n' >&2
  printf '     silently and hides the mistake.\033[0m\n' >&2
  exit 1
fi

printf '\033[32m✓ URL-leak check: no storage-origin token, secret shape or storage host in OSS-bound source\033[0m\n'
exit 0
