#!/usr/bin/env bash
# publish-to-public.sh — build the AGPL-clean OSS tree at Qariah/mobile-app.
#
# `omar-zarka/qariah-v2` is the active workspace (private, full strategy docs + real
# catalog/CDN config). `Qariah/mobile-app` is the public-bound OSS tree.
#
# This script clones the workspace, then for the OSS tree:
#   1. STRIPS workspace-only paths (strategy docs, IDE config).
#   2. STRIPS the real catalog/fallback/timestamp data files (they carry storage-origin URLs).
#   3. STRIPS the R2/storage ops scripts (migrate-*, upload-*, setup-r2, verify-*).
#   4. REDACTS any surviving storage-origin strings across ALL history (safety net).
#   5. INJECTS placeholder catalog/fallback/timestamp data so the tree still builds + runs.
#   5b. OVERLAYS the Qariah public doc set (README + SECURITY from scripts/oss-docs/) over the
#       Bayaan-inherited versions; strips the dropped/internal community + ops docs + workflows.
#   6. HARD-GATES: aborts if ANY storage-origin token, secret shape (private key, PostHog or
#      Sentry key, vendor key) or non-placeholder storage-provider host survives in history.
#
# Runtime catalog/CDN URLs are NOT in source at all — they live in EXPO_PUBLIC_* env vars
# (see .env.example). So there is nothing to redact in config/branding.js; this script's
# data/script handling is what keeps the published tree origin-free.
#
# Publishes one source line to one mirror branch: by default qariah-main -> main. A production
# release line (a release/* or hotfix/* branch, TECH_DEBT #338) goes to a mirror branch of the
# same name: --branch=hotfix/3.2.0-anr-splash. --ref=<commit> publishes the exact commit of a
# store build on that branch instead of the branch head. Sprint branches are workspace-only
# WIP and intentionally not mirrored.
#
# Requires: git-filter-repo (brew install git-filter-repo), gh CLI, jq.

set -euo pipefail

# Temporary files honour TMPDIR. macOS gives each user a private temp dir;
# a hardcoded /tmp is world-writable and is denied under the agent sandbox.
TMP_BASE="${TMPDIR:-/tmp}"; TMP_BASE="${TMP_BASE%/}"

SRC_REPO="${SRC_REPO:-omar-zarka/qariah-v2}"
DST_REPO="${DST_REPO:-Qariah/mobile-app}"
SRC_BRANCH="${SRC_BRANCH:-qariah-main}"
# Empty = the head of SRC_BRANCH. Otherwise a commit on SRC_BRANCH (the commit of a store build).
SRC_REF="${SRC_REF:-}"
# One line appended to the snapshot commit message, e.g. "Production iOS 3.2.1 (1718)".
SNAPSHOT_NOTE="${SNAPSHOT_NOTE:-}"
SRC_URL="git@github.com:${SRC_REPO}.git"
DST_URL="git@github.com:${DST_REPO}.git"
# Resolve placeholder dir from THIS script's location (workspace copy), since the cloned
# tree's copy may be mid-rewrite. A release line is an older tree, so its own copies of
# these files (and of this script) are never used.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLACEHOLDER_DIR="${SCRIPT_DIR}/oss-placeholders"
OSS_DOCS_DIR="${SCRIPT_DIR}/oss-docs"

cyan()  { printf "\033[36m%s\033[0m\n" "$*"; }
green() { printf "\033[32m%s\033[0m\n" "$*"; }
red()   { printf "\033[31m%s\033[0m\n" "$*" >&2; }
warn()  { printf "\033[33m%s\033[0m\n" "$*"; }

usage() {
  cat <<EOF
Usage:
  $0 [--branch=NAME] [--ref=COMMIT] [--note=TEXT] [--dry-run]

  (no flag)         Publish qariah-main -> mirror main: clone, strip, redact, inject
                    placeholders, gate, push (a fast-forward snapshot, never a force-push).
  --branch=NAME     Publish source branch NAME (env SRC_BRANCH). A branch other than
                    qariah-main goes to the mirror branch of the same name (env DST_BRANCH
                    overrides it). Use it for a release/* or hotfix/* production line.
  --ref=COMMIT      Publish this commit of NAME instead of its head (env SRC_REF): the commit
                    a store build came from. It must be on NAME.
  --note=TEXT       Add one line to the snapshot commit message (env SNAPSHOT_NOTE), for
                    example "Production iOS 3.2.1 (1718)".
  --dry-run         Do everything EXCEPT the final push. Leaves the built tree in
                    \$TMPDIR/qariah-mobile-app-oss[-<branch>] (env WORK_DIR) and prints the
                    clean-gate result.

To flip Qariah/mobile-app public: GitHub UI -> Settings -> Change visibility.
EOF
}

DRY=0
for arg in "$@"; do
  case "${arg}" in
    --dry-run) DRY=1 ;;
    --branch=*) SRC_BRANCH="${arg#--branch=}" ;;
    --ref=*) SRC_REF="${arg#--ref=}" ;;
    --note=*) SNAPSHOT_NOTE="${arg#--note=}" ;;
    -h|--help) usage; exit 0 ;;
    *) red "Unknown arg: ${arg}"; usage; exit 1 ;;
  esac
done
case "${SRC_BRANCH}" in
  qariah-main|release/*|hotfix/*) ;;
  *) red "Refusing to publish '${SRC_BRANCH}': only qariah-main and the release/* and hotfix/* production lines go to the mirror."; exit 1 ;;
esac

# qariah-main -> main (the mirror's default branch); any other line -> the same name.
if [[ "${SRC_BRANCH}" == "qariah-main" ]]; then
  DST_BRANCH="${DST_BRANCH:-main}"
  WORK_DIR="${WORK_DIR:-$TMP_BASE/qariah-mobile-app-oss}"
else
  DST_BRANCH="${DST_BRANCH:-${SRC_BRANCH}}"
  WORK_DIR="${WORK_DIR:-$TMP_BASE/qariah-mobile-app-oss-${SRC_BRANCH//\//-}}"
fi

# ── Path lists ────────────────────────────────────────────────────────────────

# Workspace-only (strategy / IDE / personal):
STRIP_WORKSPACE=(
  "planning/" ".claude/" ".planning/"
  "CLAUDE.md" "HANDOFF.md" "DIVERGENCE_LEDGER.md" "TECH_DEBT.md" "TECH_DEBT_ARCHIVE.md"
  "CONTRIBUTING-CLAUDE-CLOUD.md" "COLLABORATORS.md"
  # Bayaan-inherited community docs: README + SECURITY are REPLACED by the OSS doc set
  # (step 4b); CONTRIBUTING / CODE_OF_CONDUCT / GOVERNANCE are DROPPED (the README folds in
  # a short "Contributing & feedback" section). Plus Qariah-internal docs:
  "CONTRIBUTING.md" "CODE_OF_CONDUCT.md" "GOVERNANCE.md"
  "CONTRIBUTING-QARIAH.md" "ONBOARDING.md" "DISASTER_RECOVERY.md" "REVIEWERS.md"
  # Internal process / audit / research docs (engineering docs under docs/ — architecture,
  # features, deployment, contributing, development, testing, rfcs — are KEPT):
  "docs/operations/" "docs/plans/" "docs/research/" "docs/superpowers/"
  "docs/android-perf/" "docs/android-performance-audit.md" "docs/download-systems-analysis.md"
  # ALL GitHub Actions workflows — a force-pushed, read-only mirror has nothing to CI:
  # the source is already validated in qariah-v2 before merge, the placeholder catalog
  # makes the catalog-contract jest test fail, and the mirror carries no secrets → every
  # run goes red. (Actions is also disabled in the Qariah/mobile-app repo settings.)
  ".github/workflows/"
  # CODEOWNERS would auto-request reviews from internal handles, and a PR template is
  # misleading on a read-only mirror (README points contributors to upstream Bayaan, not
  # to open PRs here). ISSUE_TEMPLATE is kept — the mirror does take bug reports.
  ".github/CODEOWNERS"
  ".github/PULL_REQUEST_TEMPLATE.md"
  ".env.local.pre-promote.bak" ".cursorignore" ".vscode/"
)

# Real catalog / data (carry storage-origin URLs; replaced by placeholders):
STRIP_DATA=(
  "assets/data/catalog.json"
  "data/reciters-fallback.json"
  "assets/data/timestampManifest.json"
  "data/timestampManifest.json"
)

# Ops scripts are stripped DYNAMICALLY (computed from the cloned tree at run time, in
# step 2) — every scripts/ file that references a storage/infra token is removed, so the
# list never drifts as new ops scripts land. Only the always-strip extras are static:
STRIP_SCRIPTS_STATIC=(
  "scripts/oss-placeholders/"   # implementation detail; not needed in OSS tree
  "scripts/oss-docs/"           # OSS doc overrides; injected at publish (step 4b) then stripped
  # Ops scripts with NO storage token (so dynamic discovery skips them) but which are
  # still internal tooling — listed explicitly so the OSS tree doesn't ship them orphaned
  # from their stripped siblings:
  "scripts/v1-recitations-backfill-apply.mjs"  # audit+bundle siblings are token-flagged
  # Retired from the tip (so the tip-based dynamic ops-script discovery can no longer see it),
  # but it carries storage tokens in HISTORY (its own gate-token definitions) — strip statically
  # so filter-repo removes it from ALL commits, not just the tip. (Gate 4 caught this otherwise.)
  "scripts/publish-reviewer-build.sh"
  # Fork-to-upstream leak check: it reads check-url-leaks.sh, which the mirror
  # strips, so it cannot run there.
  "scripts/rfc-leak-check.sh"
  "scripts/__tests__/rfc-leak-check.test.mjs"
  # The test of scripts/catalog-r2-mutate.mjs (an ops script, stripped by the
  # dynamic discovery). Without the script the test cannot run.
  "scripts/__tests__/catalog-r2-mutate.test.mjs"
  # One-off migration and audit scripts deleted from the tip on 2026-10-04 (repo audit).
  # Each one carries storage tokens in HISTORY, and the tip-based discovery can no
  # longer see a deleted file, so strip each one statically from ALL commits.
  "scripts/add-missing-reciters.mjs"
  "scripts/backfill-catalog-slugs.ts"
  "scripts/cache-bust-reciter-photos.mjs"
  "scripts/fix-codec-mismatches.mjs"
  "scripts/fix-safa-formats.mjs"
  "scripts/migrate-reciter-images-to-r2.ts"
  "scripts/migrate-translation-reciters-to-r2.ts"
  "scripts/migrate-wasabi-photos-to-r2.mjs"
  "scripts/r2-binding-test.mjs"
  "scripts/sprint11-concierge-query.ts"
  "scripts/transcode-elizaveta-114.ts"
  "scripts/v1-recitation-audit.mjs"
  "scripts/v1-recitation-joinability.mjs"
  "scripts/v1-recitation-stats.mjs"
  "scripts/v1-recitations-backfill-audit.mjs"
  "scripts/v1-recitations-backfill-bundle.mjs"
  "scripts/verify-v1-migration.ts"
)

# Tokens that mark a scripts/ file as "ops/infra" (→ strip it). Broader than GATE_TOKENS
# because a script can reveal infra via creds/SDK/DB handles without a literal CDN URL.
SCRIPT_OPS_TOKENS='qariah-storage|qariah-audio|r2\.dev|b862a6da5618|pub-df67a0b98f|CF_ACCESS|CF_SECRET|aws4fetch|S3Client|PutObjectCommand|MONGO_URL|mongodb'

# Tokens that must NOT survive anywhere in the published history (the hard gate):
GATE_TOKENS='qariah-storage|qariah-audio|r2\.dev|b862a6da5618|pub-df67a0b98f'

# TECH_DEBT #181: the gate must not depend on the literal list above. A future hardcoded
# secret or storage host would pass a list that does not name it. Two more checks make the
# gate self-enforcing. MIRRORED in check-url-leaks.sh (a test keeps the two copies equal:
# scripts/__tests__/check-url-leaks.test.mjs).
#
# 1. Secret shapes. DETECT-ONLY: no redaction rule can rewrite a secret that nobody knows
#    yet, so a match aborts the publish. A private key header (also a PGP block, a base64
#    copy, and a header with the key text on the same line), a PostHog key (phc_, phx_), a
#    Sentry DSN or auth token, and the vendor key formats AWS, GitHub, Slack, Anthropic, Stripe.
GATE_SECRET_PATTERNS='-----BEGIN [A-Z ]*PRIVATE KEY( BLOCK)?-----([[:space:]]*$|\\n|\\r|[[:space:]]*[A-Za-z0-9+/=]{20,})|LS0tLS1CRUdJTi|0tLS0tQkVHSU4g|tLS0tLUJFR0lOI|phc_[A-Za-z0-9]{30,}|phx_[A-Za-z0-9]{30,}|https://[0-9a-f]{16,}@[A-Za-z0-9.-]*sentry\.io|sntry[su]_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{30,}|xox[baprs]-[A-Za-z0-9-]{10,}|sk-ant-[A-Za-z0-9_-]{20,}|sk_live_[A-Za-z0-9]{16,}'
# 2. A host on a storage provider. It is a leak unless it is on the allow list below.
#    (r2.dev is not here: GATE_TOKENS blocks it, even for a placeholder name.)
GATE_STORAGE_HOST_RE='https?://[A-Za-z0-9._-]+\.(r2\.cloudflarestorage\.com|wasabisys\.com|amazonaws\.com|backblazeb2\.com|digitaloceanspaces\.com|blob\.core\.windows\.net|storage\.googleapis\.com)'
# Not a leak, and tested against the host only: (a) the provider's own generic endpoint,
# the same for every customer (s3.wasabisys.com, s3.us-east-1.amazonaws.com); (b) a
# placeholder. The FIRST label of the host must be a whole placeholder label: your-<x>,
# YOUR_<X>, example, example-bucket, placeholder, my-bucket or bucket-name. A longer name
# does not pass (examplecorp-media, my-bucket-prod). Add a label here ONLY when it is a
# placeholder.
GATE_STORAGE_HOST_ALLOW='^(s3([.-][a-z0-9-]+)*\.(wasabisys|amazonaws)\.com|(your-[a-z0-9-]+|YOUR_[A-Z0-9_]+|example|example-bucket|placeholder|my-bucket|bucket-name)\.[A-Za-z0-9_.-]+)$'

# Run `git grep` and keep its exit code honest. Exit 0: print the matches. Exit 1: no match,
# print nothing. Any other exit (2 = a bad pattern or option, 128 = a git error) is an error.
# Print a message and return that code, so the caller can stop the gate. A scan that failed
# must never read as a clean scan. Call it as `X="$(gate_grep ...)" || exit 2`.
gate_grep() {
  local out rc=0
  out="$(git grep "$@")" || rc=$?
  if [[ ${rc} -gt 1 ]]; then
    printf 'ERROR: git grep failed (exit %s). The leak gate cannot decide, so it fails.\n' "${rc}" >&2
    return "${rc}"
  fi
  if [[ ${rc} -eq 0 ]]; then printf '%s\n' "${out}"; fi
  return 0
}

# Print each URL on a storage-provider host that is not on the allow list, as
# `<git grep location>:<url>`. The arguments go to `git grep` after the pattern:
# revisions, then `--`, then pathspecs.
storage_host_leaks() {
  local found line host
  found="$(gate_grep -nIoE -e "${GATE_STORAGE_HOST_RE}" "$@")" || return $?
  [[ -n "${found}" ]] || return 0
  while IFS= read -r line; do
    host="${line##*://}"
    [[ "${host}" =~ ${GATE_STORAGE_HOST_ALLOW} ]] || printf '%s\n' "${line}"
  done <<< "${found}"
}

# ── Pre-flight ────────────────────────────────────────────────────────────────
command -v git-filter-repo >/dev/null 2>&1 || { red "Install git-filter-repo: brew install git-filter-repo"; exit 1; }
command -v jq >/dev/null 2>&1 || { red "jq required."; exit 1; }
if [[ ${DRY} -eq 0 ]]; then
  gh auth status >/dev/null 2>&1 || { red "gh not authenticated."; exit 1; }
  gh repo view "${DST_REPO}" >/dev/null 2>&1 || { red "Destination ${DST_REPO} missing. Create: gh repo create ${DST_REPO} --private"; exit 1; }
fi
for f in catalog.json reciters-fallback.json timestampManifest.json; do
  [[ -f "${PLACEHOLDER_DIR}/${f}" ]] || { red "Missing placeholder: ${PLACEHOLDER_DIR}/${f}"; exit 1; }
done
for f in README.md SECURITY.md; do
  [[ -f "${OSS_DOCS_DIR}/${f}" ]] || { red "Missing OSS doc override: ${OSS_DOCS_DIR}/${f}"; exit 1; }
done

# The mirror's main holds qariah-main only. A release line on main would put the trunk's
# next snapshot on top of an older tree.
if [[ "${SRC_BRANCH}" != "qariah-main" && "${DST_BRANCH}" == "main" ]]; then
  red "Refusing to publish ${SRC_BRANCH} to the mirror's main. Leave DST_BRANCH unset."; exit 1
fi

cyan "==> publish-to-public.sh"
cyan "    src: ${SRC_REPO}@${SRC_BRANCH}${SRC_REF:+ (commit ${SRC_REF})}  ->  dst: ${DST_REPO}@${DST_BRANCH}"
[[ ${DRY} -eq 1 ]] && cyan "    mode: --dry-run (no push)"
echo

# Snapshot placeholders before we touch the work dir (work dir gets wiped).
TMP_PH="$(mktemp -d)"
cp "${PLACEHOLDER_DIR}/catalog.json" "${PLACEHOLDER_DIR}/reciters-fallback.json" "${PLACEHOLDER_DIR}/timestampManifest.json" "${TMP_PH}/"
# Snapshot the OSS doc overrides too (resolved from the workspace copy, like placeholders).
TMP_DOCS="$(mktemp -d)"
cp "${OSS_DOCS_DIR}/README.md" "${OSS_DOCS_DIR}/SECURITY.md" "${TMP_DOCS}/"

# ── 1. Clone (single primary branch + tags) ───────────────────────────────────
cyan "==> Cloning ${SRC_URL} (${SRC_BRANCH})"
rm -rf "${WORK_DIR}"
git clone --single-branch --branch "${SRC_BRANCH}" "${SRC_URL}" "${WORK_DIR}"
cd "${WORK_DIR}"
if [[ -n "${SRC_REF}" ]]; then
  # Publish the exact commit of a store build: move the local branch back to it, so that
  # filter-repo, the ops-script discovery and the snapshot all see that tree. (filter-repo
  # runs with --force below, so the extra reflog entry does not trip its fresh-clone check.)
  git rev-parse -q --verify "${SRC_REF}^{commit}" >/dev/null \
    || { red "❌ --ref ${SRC_REF} is not a commit in ${SRC_BRANCH}'s history. Aborting."; exit 1; }
  git merge-base --is-ancestor "${SRC_REF}" HEAD \
    || { red "❌ --ref ${SRC_REF} is not on ${SRC_BRANCH}. Aborting."; exit 1; }
  git checkout -q -B "${SRC_BRANCH}" "${SRC_REF}"
fi
SRC_COMMIT="$(git rev-parse --short=8 HEAD)"
green "    source commit: ${SRC_COMMIT}"

# ── 2. Redaction rules (safety net) ───────────────────────────────────────────
REPLACE_FILE="$(mktemp)"
# Order matters: longest/most-specific first, then the bare-token catch-alls so no
# residual `r2.dev` / `qariah-audio` survives in older history comments. Every literal
# in GATE_TOKENS must be reachable by a rule here.
cat > "${REPLACE_FILE}" <<'RULES'
new.qariah-storage.xyz==>cdn.example.com
qariah-storage.xyz==>example.com
qariah-audio==>your-audio-bucket
pub-df67a0b98f1544aa8e8ba5530478dbd4.r2.dev==>your-bucket.r2.example
b862a6da5618daa318a0f624ee3b606c==>YOUR_CF_ACCOUNT_ID
pub-df67a0b98f1544aa8e8ba5530478dbd4==>your-public-bucket
pub-xxx.r2.dev==>your-bucket.example
.r2.dev==>.r2.example
r2.dev==>r2.example
RULES

# ── 3. filter-repo: strip paths + redact strings across ALL history ───────────
# Dynamically discover ops scripts (any tracked scripts/ file matching an infra token)
# so the strip list never drifts as new scripts land.
cyan "==> Discovering ops scripts to strip"
# Use `git grep -l` (single invocation over the pathspec) rather than a per-file grep
# loop: a per-file `grep` returns exit 1 on the first non-matching file, which under
# `set -e` aborts the loop and silently yields 0 matches. `|| true` absorbs git grep's
# exit-1-on-no-match. The `if` guard (not `&&`) keeps the read loop set-e-safe.
STRIP_SCRIPTS_DYNAMIC=()
while IFS= read -r f; do
  if [[ -n "${f}" ]]; then STRIP_SCRIPTS_DYNAMIC+=("${f}"); fi
done < <(git grep -lIE "${SCRIPT_OPS_TOKENS}" -- 'scripts/*' 2>/dev/null || true)
green "    ${#STRIP_SCRIPTS_DYNAMIC[@]} ops scripts flagged for removal"
if [[ "${#STRIP_SCRIPTS_DYNAMIC[@]}" -lt 5 ]]; then
  red "❌ Ops-script discovery found only ${#STRIP_SCRIPTS_DYNAMIC[@]} (expected ~20+). Discovery is broken — aborting rather than risk leaking ops tooling."
  exit 1
fi

cyan "==> Stripping workspace docs, real data, ops scripts; redacting strings"
PATH_ARGS=()
for p in "${STRIP_WORKSPACE[@]}" "${STRIP_DATA[@]}" "${STRIP_SCRIPTS_STATIC[@]}" "${STRIP_SCRIPTS_DYNAMIC[@]}"; do
  PATH_ARGS+=(--path "${p}")
done
git filter-repo --force --invert-paths "${PATH_ARGS[@]}" --replace-text "${REPLACE_FILE}"

# ── 4. Inject placeholder data at tip ─────────────────────────────────────────
cyan "==> Injecting placeholder catalog/fallback/timestamp data"
mkdir -p assets/data data
cp "${TMP_PH}/catalog.json"           assets/data/catalog.json
cp "${TMP_PH}/reciters-fallback.json" data/reciters-fallback.json
cp "${TMP_PH}/timestampManifest.json" data/timestampManifest.json
cp "${TMP_PH}/timestampManifest.json" assets/data/timestampManifest.json
git add assets/data/catalog.json data/reciters-fallback.json data/timestampManifest.json assets/data/timestampManifest.json
git commit -m "chore(oss): ship placeholder catalog for public mirror

Real catalog/fallback/timestamp data + storage-origin config live only in the
private workspace. The OSS tree ships placeholders; set EXPO_PUBLIC_CATALOG_URL
(see .env.example) or replace these files to point at your own catalog." >/dev/null
green "    placeholders committed"

# ── 4b. Overlay the Qariah public doc set ─────────────────────────────────────
# README + SECURITY replace the Bayaan-inherited versions. (LICENSE, DATA-LICENSE.md,
# TRADEMARKS.md, TRADEMARKS-QARIAH.md, THIRD_PARTY_LICENSES.md are already Qariah-correct
# and ship as-is; CONTRIBUTING / CODE_OF_CONDUCT / GOVERNANCE are stripped, folded into README.)
cyan "==> Overlaying Qariah public docs (README, SECURITY)"
cp "${TMP_DOCS}/README.md"   README.md
cp "${TMP_DOCS}/SECURITY.md" SECURITY.md
# One README serves every mirror branch, and each line pins its own stack (a release line
# can be a whole Expo SDK behind qariah-main). So the README names its versions as
# {{TOKENS}}, filled here from this tree's package.json. An unreadable version aborts.
stack_version() { # $1 = dependency name, $2 = 1 (major) or 2 (major.minor)
  local raw
  raw="$(jq -r --arg d "$1" '.dependencies[$d] // .devDependencies[$d] // empty' package.json | sed -E 's/^[^0-9]*//')"
  [[ "${raw}" =~ ^[0-9]+\.[0-9]+ ]] || { red "❌ Cannot read the $1 version from package.json ('${raw}'). Aborting."; exit 1; }
  printf '%s' "${raw}" | cut -d. -f1-"$2"
}
V_REACT="$(stack_version react 1)"
V_RN="$(stack_version react-native 2)"
V_EXPO="$(stack_version expo 1)"
V_TS="$(stack_version typescript 2)"
sed -i.bak -e "s/{{REACT}}/${V_REACT}/g" -e "s/{{REACT_NATIVE}}/${V_RN}/g" \
  -e "s/{{EXPO_SDK}}/${V_EXPO}/g" -e "s/{{TYPESCRIPT}}/${V_TS}/g" README.md && rm -f README.md.bak
green "    stack: React ${V_REACT}, React Native ${V_RN}, Expo SDK ${V_EXPO}, TypeScript ${V_TS}"
git add README.md SECURITY.md
git commit -m "chore(oss): apply Qariah public docs (README, SECURITY)

The public mirror ships Qariah-branded README + SECURITY (scripts/oss-docs/) in place of
the Bayaan-inherited versions. CONTRIBUTING / CODE_OF_CONDUCT / GOVERNANCE and the internal
ops docs, audits, and workflows are stripped before publish." >/dev/null
green "    Qariah docs applied"

# ── 4c. Collapse to a single snapshot commit ─────────────────────────────────
# The mirror is a published SNAPSHOT of corresponding source (AGPL), NOT a development
# history — the full per-commit history lives in the private workspace (omar-zarka/qariah-v2).
# Flatten to ONE orphan commit and drop every other ref/tag so: (a) no internal commit
# messages / sprint + PR metadata ship; (b) the gates below (esp. Gate 4's all-history scan)
# validate exactly the one published tree — instant + authoritative; (c) the "a token leaked
# in an OLD commit" class cannot exist (no old commits — it bit us once with the reviewer script).
# Step 6 then puts this tree on top of the mirror's current head as one new commit (no force-push),
# so the public mirror is a series of snapshots, one for each publish.
cyan "==> Collapsing to a single snapshot commit"
git checkout --orphan _oss_snapshot >/dev/null 2>&1
git add -A
SNAPSHOT_SOURCE="Source line: ${SRC_BRANCH}, commit ${SRC_COMMIT}."
[[ -n "${SNAPSHOT_NOTE}" ]] && SNAPSHOT_SOURCE="${SNAPSHOT_SOURCE}
${SNAPSHOT_NOTE}"
git commit -q -m "Qariah — public AGPL source mirror

Flattened snapshot of the Qariah mobile-app source (AGPL-3.0-or-later), published as the
corresponding source for the distributed app. This is a published snapshot, not a
development history. The placeholder catalog stands in for the real data (see
DATA-LICENSE.md). Built on Bayaan (https://github.com/thebayaan/Bayaan).

${SNAPSHOT_SOURCE}"
# Drop every other ref (the filter-repo branch + all tags) so the orphan commit is the ONLY
# reachable history; then gc the now-unreachable objects.
OTHER_REFS="$(git for-each-ref --format='%(refname)' refs/heads refs/tags | grep -vx 'refs/heads/_oss_snapshot' || true)"
if [[ -n "${OTHER_REFS}" ]]; then
  printf '%s\n' "${OTHER_REFS}" | while read -r ref; do
    [[ -n "${ref}" ]] && git update-ref -d "${ref}" 2>/dev/null || true
  done
fi
git reflog expire --expire=now --all >/dev/null 2>&1 || true
git gc --prune=now --quiet >/dev/null 2>&1 || true
green "    collapsed to 1 commit; prior refs/tags dropped"

# ── 5. HARD GATES ─────────────────────────────────────────────────────────────
# A broken/empty filter-repo result would make a naive token scan pass VACUOUSLY
# (nothing to scan = "clean"). So gate order is: assert tree is real → assert required
# files present → assert strip-listed paths gone → THEN scan for tokens.

# 5a. Non-emptiness.
TRACKED_COUNT="$(git ls-files | wc -l | tr -d ' ')"
cyan "==> Gate 1/4: tree non-empty (${TRACKED_COUNT} tracked files)"
if [[ "${TRACKED_COUNT}" -lt 800 ]]; then
  red "❌ Built tree has only ${TRACKED_COUNT} tracked files — filter-repo produced a broken result. Aborting."
  exit 1
fi

# 5b. Required files present + catalog is the placeholder.
cyan "==> Gate 2/4: required files present"
REQUIRED=(package.json app.config.ts config/branding.js assets/data/catalog.json data/reciters-fallback.json LICENSE)
for f in "${REQUIRED[@]}"; do
  if ! git ls-files --error-unmatch "${f}" >/dev/null 2>&1; then
    red "❌ Required file missing from built tree: ${f}. Aborting."; exit 1
  fi
done
if ! grep -q "Example Reciter" assets/data/catalog.json; then
  red "❌ assets/data/catalog.json is not the placeholder. Aborting."; exit 1
fi
# README must be the Qariah OSS override, never the inherited Bayaan one.
if head -1 README.md | grep -q "^# Bayaan"; then
  red "❌ README.md is still the Bayaan-inherited version — OSS doc overlay didn't apply. Aborting."; exit 1
fi
grep -q "Qariah" README.md || { red "❌ README.md does not mention Qariah. Aborting."; exit 1; }
if grep -q '{{' README.md; then
  red "❌ README.md still has an unfilled {{TOKEN}}: $(grep -o '{{[A-Z_]*}}' README.md | sort -u | tr '\n' ' ')Aborting."; exit 1
fi
green "    ✓ required files present; catalog is placeholder; README is the Qariah OSS doc"

# 5c. Strip-listed paths gone (spot-check).
cyan "==> Gate 3/4: strip-listed paths removed"
STRIP_PROBE=(CLAUDE.md DIVERGENCE_LEDGER.md planning .claude COLLABORATORS.md \
             REVIEWERS.md CONTRIBUTING-QARIAH.md GOVERNANCE.md ONBOARDING.md \
             scripts/oss-docs docs/operations \
             scripts/migrate-v3-to-r2.ts scripts/upload-catalog.mjs \
             scripts/extract-v1-migration.ts scripts/r2-binding-test.mjs)
for f in "${STRIP_PROBE[@]}"; do
  if git ls-files --error-unmatch "${f}" >/dev/null 2>&1; then
    red "❌ Strip-listed path SURVIVED in built tree: ${f}. Aborting."; exit 1
  fi
done
green "    ✓ workspace docs + ops scripts stripped"

# 5d. No storage-origin token anywhere in history (authoritative leak check).
# Capture to a variable — do NOT pipe `git grep` into `head` inside the `if`: with
# `pipefail`, grep getting SIGPIPE from an early-closing head makes the pipeline report
# non-zero and the `if` wrongly take the clean branch, masking a real leak.
cyan "==> Gate 4/4: no storage-origin token, secret shape or storage host in ANY commit"
# The revision list must exist: an empty list would scan the working tree and read as clean.
REVS="$(git rev-list --all)"
[[ -n "${REVS}" ]] || { red "❌ Gate 4: git rev-list found no commit to scan. Aborting."; exit 1; }
# gate_grep: exit 1 (no match) is clean; any other failure of `git grep` stops the gate
# with exit 2. A broken scan must not read as a clean scan.
LEAKS="$(gate_grep -nIE -e "${GATE_TOKENS}" ${REVS} --)" || exit 2
# Names only (-l): the value of a secret must not reach the terminal or a log. `-e` is
# required: the pattern starts with `-----BEGIN`, which git grep would read as an option.
SECRET_FILES="$(gate_grep -lIE -e "${GATE_SECRET_PATTERNS}" ${REVS} --)" || exit 2
HOST_LEAKS="$(storage_host_leaks ${REVS} --)" || exit 2
if [[ -n "${LEAKS}" ]]; then
  LEAK_LINES="$(printf '%s\n' "${LEAKS}" | wc -l | tr -d ' ')"
  red "❌ LEAK: storage-origin token survived in history (${LEAK_LINES} lines, first 30 shown). Aborting — nothing pushed."
  printf '%s\n' "${LEAKS}" | head -30
fi
if [[ -n "${SECRET_FILES}" ]]; then
  red "❌ LEAK: a secret shape survived in history (file names only, first 30 shown). Aborting — nothing pushed."
  printf '%s\n' "${SECRET_FILES}" | head -30
fi
if [[ -n "${HOST_LEAKS}" ]]; then
  red "❌ LEAK: a storage-provider host that is not a placeholder survived in history (first 30 shown). Aborting — nothing pushed."
  printf '%s\n' "${HOST_LEAKS}" | head -30
fi
if [[ -n "${LEAKS}${SECRET_FILES}${HOST_LEAKS}" ]]; then
  red "   Inspect the build at ${WORK_DIR}; fix strip/redact lists; re-run."
  exit 1
fi
green "    ✓ no storage-origin token, secret shape or storage host in any commit"

if [[ ${DRY} -eq 1 ]]; then
  green "==> Dry-run complete. Built clean tree at ${WORK_DIR}"
  green "    Inspect: cd ${WORK_DIR} && git log --oneline | head"
  rm -f "${REPLACE_FILE}"; rm -rf "${TMP_PH}" "${TMP_DOCS}"
  exit 0
fi

# ── 6. Push (one new snapshot commit on top of the mirror; no tags; never --force) ──
# Hard rule #6: no force-push, ever (2026-10-21). Each publish adds ONE snapshot commit whose
# parent is the mirror's current head, so the push is a fast-forward. Gate 4 above covered the
# new tree; each earlier snapshot passed Gate 4 when it was published, and it is public already.
cyan "==> Pushing snapshot -> ${DST_REPO}@${DST_BRANCH} (fast-forward, no force)"
git remote add dst "${DST_URL}"
SNAPSHOT_TREE="$(git rev-parse 'HEAD^{tree}')"
SNAPSHOT_MSG="$(git log -1 --format=%B HEAD)"
if git fetch -q dst "${DST_BRANCH}" 2>/dev/null; then
  MIRROR_HEAD="$(git rev-parse FETCH_HEAD)"
  if [[ "$(git rev-parse "${MIRROR_HEAD}^{tree}")" == "${SNAPSHOT_TREE}" ]]; then
    green "    the mirror already has this exact tree; nothing to push"
  else
    NEW_COMMIT="$(printf '%s\n' "${SNAPSHOT_MSG}" | git commit-tree "${SNAPSHOT_TREE}" -p "${MIRROR_HEAD}")"
    git push dst "${NEW_COMMIT}:refs/heads/${DST_BRANCH}"
  fi
else
  # First publish: the branch does not exist yet, so a plain push creates it.
  git push dst "HEAD:refs/heads/${DST_BRANCH}"
fi
# The snapshot carries no tags. Prune any tags an earlier full-history publish left on the
# mirror (they point at commits that no longer exist there).
REMOTE_TAGS="$(git ls-remote --tags dst 2>/dev/null | awk '{print $2}' | grep -v '\^{}' || true)"
if [[ -n "${REMOTE_TAGS}" ]]; then
  cyan "==> Pruning $(printf '%s\n' "${REMOTE_TAGS}" | wc -l | tr -d ' ') stale tag(s) from the mirror"
  printf '%s\n' "${REMOTE_TAGS}" | while read -r ref; do
    [[ -n "${ref}" ]] && git push dst ":${ref}" >/dev/null 2>&1 || true
  done
fi

green "==> Publish complete: https://github.com/${DST_REPO}/tree/${DST_BRANCH}"
echo
cyan "Next:"
cat <<EOF
  1. Verify in browser: https://github.com/${DST_REPO}/tree/${DST_BRANCH}
  2. Re-run at each public-beta or production release (qariah-post-sprint, "After GATE 2"):
     qariah-main for a trunk build, --branch=<line> --ref=<build commit> for a release line.
  3. To make public: GitHub UI -> Settings -> Change visibility.
EOF

rm -f "${REPLACE_FILE}"; rm -rf "${TMP_PH}" "${TMP_DOCS}"; rm -rf "${WORK_DIR}"
