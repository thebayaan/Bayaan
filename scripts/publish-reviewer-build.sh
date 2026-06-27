#!/usr/bin/env bash
# publish-reviewer-build.sh — build a PRIVATE, reviewer-shareable, QF-buildable tree.
#
# Sibling to publish-to-public.sh, but a DIFFERENT product:
#
#   publish-to-public.sh   → the eventual-PUBLIC AGPL mirror. STRIPS the real catalog
#                            and ships a placeholder (so storage-origin URLs never go
#                            public). Not runnable as a real app out of the box.
#
#   publish-reviewer-build.sh (this) → a PRIVATE repo for a couple of trusted reviewers
#                            to actually build + USE the app. SHIPS THE REAL BUNDLED
#                            CATALOG so the app works against QF with no Qariah-backend
#                            dependency beyond the public read-only audio CDN. Keeps the
#                            public CDN URLs (they aren't secrets — any installed app
#                            exposes them). STILL strips credentials, ops/R2 tooling, and
#                            private strategy docs, and HARD-GATES on credential leakage.
#
# What "buildable against QF with the cached catalog" means in practice:
#   - EXPO_PUBLIC_CATALOG_URL unset  → the app reads the bundled assets/data/catalog.json
#     (offline-capable; the `bundleFirstCatalog` flag seeds from the bundle). No external
#     catalog endpoint dependency. ← the "locally cached catalogue vs hosted externally" ask.
#   - Reciter audio streams from the public read-only CDN URLs in that catalog. No account.
#   - Quran text/translations come from the public content API + bundled mushaf. No account.
#   - Sign-in / favorites-sync is the ONLY gated feature (needs a QF OAuth client; we ship
#     NO secret). The app runs fully anonymously without it. README explains this.
#
# Requires: git-filter-repo, gh CLI, jq.

set -euo pipefail

SRC_REPO="${SRC_REPO:-omar-zarka/qariah-v2}"
# Default target: a dedicated `reviewer` branch on the org's app repo so this NEVER
# clobbers the AGPL-clean placeholder mirror (publish-to-public.sh's `main`). The
# orchestrator/owner confirms the final target before any real push.
DST_REPO="${DST_REPO:-Qariah/mobile-app}"
DST_BRANCH="${DST_BRANCH:-reviewer}"
SRC_BRANCH="${SRC_BRANCH:-qariah-main}"
SRC_URL="git@github.com:${SRC_REPO}.git"
DST_URL="git@github.com:${DST_REPO}.git"
WORK_DIR="${WORK_DIR:-/tmp/qariah-reviewer-build}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cyan()  { printf "\033[36m%s\033[0m\n" "$*"; }
green() { printf "\033[32m%s\033[0m\n" "$*"; }
red()   { printf "\033[31m%s\033[0m\n" "$*" >&2; }
warn()  { printf "\033[33m%s\033[0m\n" "$*"; }

usage() {
  cat <<EOF
Usage:
  $0 --dry-run      Clone, strip, gate. Leaves the built tree at ${WORK_DIR}. NO push.
  $0                Same, then force-push ${SRC_BRANCH} -> ${DST_REPO}@${DST_BRANCH}.

This ships the REAL bundled catalog (usable app). It is for a PRIVATE reviewer repo only.
Do NOT point DST at a repo you intend to make public — use publish-to-public.sh for that.
EOF
}

DRY=0
for arg in "$@"; do
  case "${arg}" in
    --dry-run) DRY=1 ;;
    -h|--help) usage; exit 0 ;;
    *) red "Unknown arg: ${arg}"; usage; exit 1 ;;
  esac
done

# ── Path lists ────────────────────────────────────────────────────────────────
# Workspace-only (private strategy / IDE / personal) — ALWAYS stripped:
STRIP_WORKSPACE=(
  "planning/" ".claude/" ".planning/"
  "CLAUDE.md" "HANDOFF.md" "DIVERGENCE_LEDGER.md" "TECH_DEBT.md"
  "CONTRIBUTING-REPLIT.md" "COLLABORATORS.md"
  ".env.local" ".env.local.pre-promote.bak" ".cursorignore" ".vscode/"
)

# NOTE: unlike publish-to-public.sh we do NOT strip assets/data/catalog.json,
# data/reciters-fallback.json, or the timestamp manifests — shipping the real
# bundled catalog is the whole point (the app must be usable).

# Always-strip extra scripts (the placeholder helper dir + a token-less ops sibling):
STRIP_SCRIPTS_STATIC=(
  "scripts/oss-placeholders/"
  "scripts/v1-recitations-backfill-apply.mjs"
)

# A scripts/ file is "ops/infra" (→ strip) if it references any of these. This is the
# CREDENTIAL/INFRA safety strip and is identical in spirit to publish-to-public.sh's —
# it removes every script that touches storage creds, SDK handles, or the DB so no
# tooling that could carry/derive a secret ships. (We KEEP the catalog DATA; we strip
# the SCRIPTS that mutate storage.)
SCRIPT_OPS_TOKENS='qariah-storage|qariah-audio|r2\.dev|b862a6da5618|pub-df67a0b98f|CF_ACCESS|CF_SECRET|aws4fetch|S3Client|PutObjectCommand|MONGO_URL|mongodb'

# ── The credential hard-gate ──────────────────────────────────────────────────
# Reviewer mode ALLOWS public read-only endpoints any installed app already exposes:
#   - the audio/catalog CDN (qariah-storage.xyz / qariah-audio / r2.dev) — needed to play audio;
#   - the v1-restore PUBLIC bucket (pub-df67a0b98f…r2.dev) — hardcoded in app source
#     (services/userState/v1Restore.ts) + needed for v1 favorites-restore; it is an
#     intentionally-public, email-hash-keyed bucket (TECH_DEBT #137), not a secret, and it
#     ships in every installed binary already. Stripping it would break a real app feature
#     ("nearly zero changes" → ship the real source).
# It HARD-GATES only on ACTUAL secret VALUES + non-public infra fingerprints — high-signal
# patterns that don't false-positive on legitimate source:
#   - the CF ACCOUNT id (b862a6da…) — only ever in ops scripts (stripped); a hit in app
#     source would be a real leak.
#   - We deliberately do NOT match `KEY=value` env-assignment shapes. Build tooling that
#     SHIPS (e.g. ios-archive.sh: `export EXPO_PUBLIC_QF_CLIENT_SECRET="$QF_PROD_SECRET"`)
#     references secret env vars BY NAME with no value in source — correct, secure practice,
#     not a leak. Likewise `.env.example` ships empty placeholders. The real secret VALUES
#     live only in gitignored `.env.local` (never cloned) + the stripped ops scripts.
CRED_GATE_TOKENS='b862a6da5618daa318a0f624ee3b606c|-----BEGIN [A-Z ]*PRIVATE KEY-----|AKIA[0-9A-Z]{16}|mongodb(\+srv)?://[^ "'"'"']*:[^ "'"'"']*@'

# ── Pre-flight ────────────────────────────────────────────────────────────────
command -v git-filter-repo >/dev/null 2>&1 || { red "Install git-filter-repo: brew install git-filter-repo"; exit 1; }
command -v jq >/dev/null 2>&1 || { red "jq required."; exit 1; }
if [[ ${DRY} -eq 0 ]]; then
  gh auth status >/dev/null 2>&1 || { red "gh not authenticated."; exit 1; }
  gh repo view "${DST_REPO}" >/dev/null 2>&1 || { red "Destination ${DST_REPO} missing."; exit 1; }
  # Refuse to push to a PUBLIC repo — this build ships real CDN URLs and is private-only.
  VIS="$(gh repo view "${DST_REPO}" --json visibility --jq '.visibility' 2>/dev/null || echo unknown)"
  if [[ "${VIS}" != "PRIVATE" && "${VIS}" != "private" ]]; then
    red "❌ ${DST_REPO} visibility is '${VIS}', not private. The reviewer build ships real CDN URLs and must stay private. Aborting."
    exit 1
  fi
fi

cyan "==> publish-reviewer-build.sh"
cyan "    src: ${SRC_REPO}@${SRC_BRANCH}  ->  dst: ${DST_REPO}@${DST_BRANCH} (PRIVATE)"
[[ ${DRY} -eq 1 ]] && cyan "    mode: --dry-run (no push)"
echo

# ── 1. Clone ──────────────────────────────────────────────────────────────────
cyan "==> Cloning ${SRC_URL} (${SRC_BRANCH})"
rm -rf "${WORK_DIR}"
git clone --single-branch --branch "${SRC_BRANCH}" "${SRC_URL}" "${WORK_DIR}"
cd "${WORK_DIR}"

# ── 2. Discover ops scripts (credential/infra strip) ──────────────────────────
cyan "==> Discovering ops scripts to strip"
STRIP_SCRIPTS_DYNAMIC=()
while IFS= read -r f; do
  if [[ -n "${f}" ]]; then STRIP_SCRIPTS_DYNAMIC+=("${f}"); fi
done < <(git grep -lIE "${SCRIPT_OPS_TOKENS}" -- 'scripts/*' 2>/dev/null || true)
green "    ${#STRIP_SCRIPTS_DYNAMIC[@]} ops scripts flagged for removal"
if [[ "${#STRIP_SCRIPTS_DYNAMIC[@]}" -lt 5 ]]; then
  red "❌ Ops-script discovery found only ${#STRIP_SCRIPTS_DYNAMIC[@]} (expected ~20+). Discovery is broken — aborting rather than risk leaking ops tooling."
  exit 1
fi

# ── 3. filter-repo: strip workspace docs + ops scripts across ALL history ──────
cyan "==> Stripping workspace docs + ops scripts (catalog DATA is kept)"
PATH_ARGS=()
for p in "${STRIP_WORKSPACE[@]}" "${STRIP_SCRIPTS_STATIC[@]}" "${STRIP_SCRIPTS_DYNAMIC[@]}"; do
  PATH_ARGS+=(--path "${p}")
done
git filter-repo --force --invert-paths "${PATH_ARGS[@]}"

# ── 4. HARD GATES ─────────────────────────────────────────────────────────────
# 4a. Non-emptiness.
TRACKED_COUNT="$(git ls-files | wc -l | tr -d ' ')"
cyan "==> Gate 1/4: tree non-empty (${TRACKED_COUNT} tracked files)"
[[ "${TRACKED_COUNT}" -ge 800 ]] || { red "❌ Only ${TRACKED_COUNT} tracked files — filter-repo produced a broken result. Aborting."; exit 1; }

# 4b. Required files present + catalog is the REAL one (NOT the placeholder).
cyan "==> Gate 2/4: required files present + REAL catalog"
REQUIRED=(package.json app.config.ts config/branding.js assets/data/catalog.json data/reciters-fallback.json LICENSE)
for f in "${REQUIRED[@]}"; do
  git ls-files --error-unmatch "${f}" >/dev/null 2>&1 || { red "❌ Required file missing: ${f}. Aborting."; exit 1; }
done
if grep -q "Example Reciter" assets/data/catalog.json; then
  red "❌ assets/data/catalog.json is the PLACEHOLDER — reviewer build needs the real catalog. Aborting."; exit 1
fi
RECITER_COUNT="$(jq 'length' assets/data/catalog.json 2>/dev/null || echo 0)"
[[ "${RECITER_COUNT}" -ge 50 ]] || { red "❌ Catalog has only ${RECITER_COUNT} reciters — expected the full bundled catalog (~67). Aborting."; exit 1; }
green "    ✓ required files present; real catalog (${RECITER_COUNT} reciters)"

# 4c. Strip-listed paths gone (spot-check).
cyan "==> Gate 3/4: strip-listed paths removed"
STRIP_PROBE=(CLAUDE.md DIVERGENCE_LEDGER.md TECH_DEBT.md planning .claude COLLABORATORS.md \
             scripts/migrate-v3-to-r2.ts scripts/upload-catalog.mjs \
             scripts/extract-v1-migration.ts scripts/publish-to-public.sh)
for f in "${STRIP_PROBE[@]}"; do
  if git ls-files --error-unmatch "${f}" >/dev/null 2>&1; then
    red "❌ Strip-listed path SURVIVED: ${f}. Aborting."; exit 1
  fi
done
green "    ✓ private strategy docs + ops scripts stripped"

# 4d. No CREDENTIAL token anywhere in history (authoritative leak check).
cyan "==> Gate 4/4: no credential/secret token in ANY commit"
LEAKS="$(git grep -nIE "${CRED_GATE_TOKENS}" $(git rev-list --all) -- 2>/dev/null || true)"
if [[ -n "${LEAKS}" ]]; then
  LEAK_LINES="$(printf '%s\n' "${LEAKS}" | wc -l | tr -d ' ')"
  red "❌ CREDENTIAL LEAK: a secret/infra token survived in history (${LEAK_LINES} lines, first 30 shown). Aborting — nothing pushed."
  printf '%s\n' "${LEAKS}" | head -30
  exit 1
fi
green "    ✓ no credential/secret tokens in any commit (public CDN URLs are allowed + retained)"

if [[ ${DRY} -eq 1 ]]; then
  green "==> Dry-run complete. Built reviewer tree at ${WORK_DIR}"
  green "    Inspect: cd ${WORK_DIR} && git log --oneline | head ; jq 'length' assets/data/catalog.json"
  exit 0
fi

# ── 5. Push (private only — enforced in pre-flight) ───────────────────────────
cyan "==> Pushing ${SRC_BRANCH} -> ${DST_REPO}@${DST_BRANCH} (force, PRIVATE) + tags"
git remote add dst "${DST_URL}"
git push --force dst "HEAD:${DST_BRANCH}"
git push --force --tags dst

green "==> Reviewer build published (private): https://github.com/${DST_REPO}/tree/${DST_BRANCH}"
cat <<EOF

Next:
  1. Invite reviewers to ${DST_REPO} (owner action; keep the repo PRIVATE).
  2. Reviewers: cp .env.example .env.local (no QF secret needed for anonymous use),
     npm install, npm run ios / npm run android. Catalog is bundled; audio streams
     from the public CDN. Sign-in needs your own QF OAuth client (optional).
  3. Re-run after each release to refresh the reviewer branch.
EOF
rm -rf "${WORK_DIR}"
