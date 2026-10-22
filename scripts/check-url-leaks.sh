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
# ⚠️  GATE_TOKENS, SCRIPT_OPS_TOKENS and the strip lists are MIRRORED from
#     publish-to-public.sh. If you change one, change the other. (They are intentionally
#     duplicated rather than sourced so each script stays independently runnable.)

set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

# Real storage origins that must never ship in OSS source (mirror of publish GATE_TOKENS):
GATE_TOKENS='qariah-storage|qariah-audio|r2\.dev|b862a6da5618|pub-df67a0b98f'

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

if [[ -n "${LEAKS}" ]]; then
  LINES="$(printf '%s\n' "${LEAKS}" | wc -l | tr -d ' ')"
  printf '\033[31m❌ URL-leak check: %s storage-origin token(s) in OSS-bound source:\033[0m\n' "${LINES}" >&2
  printf '%s\n' "${LEAKS}" >&2
  printf '\033[31m\nFix: move the URL to an EXPO_PUBLIC_* env var (real value in .env.local,\n' >&2
  printf '     placeholder in .env.example), OR if it is doc/example text use a\n' >&2
  printf '     cdn.example.com / your-*-bucket placeholder. Do not rely on the publish\n' >&2
  printf '     redaction net — it rewrites silently and hides the mistake.\033[0m\n' >&2
  exit 1
fi

printf '\033[32m✓ URL-leak check: no storage-origin tokens in OSS-bound source\033[0m\n'
exit 0
