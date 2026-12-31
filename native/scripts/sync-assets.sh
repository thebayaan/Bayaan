#!/usr/bin/env bash
# Creates read-only symlinks into ./assets-linked/ pointing at Bayaan's
# real SQLite DBs, fonts, data catalogs, recitation constants, audio, and locales
# in the enclosing Bayaan checkout (`..` when nested under `native/`),
# `BAYAAN_RN_DIR`, or sibling `../Bayaan`.
#
# Never modifies the source checkout. The few files that checkout no longer carries are kept in
# vendor-data/ and linked from there.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PARENT_DIR="$(cd "${REPO_ROOT}/.." && pwd)"

if [[ -n "${BAYAAN_RN_DIR:-}" ]]; then
  RN_DIR="${BAYAAN_RN_DIR}"
elif [[ -f "${PARENT_DIR}/package.json" && -d "${PARENT_DIR}/assets" ]]; then
  RN_DIR="${PARENT_DIR}"
else
  RN_DIR="${PARENT_DIR}/Bayaan"
fi

FALLBACK_DIR=""
if [[ "${RN_DIR}" != "${PARENT_DIR}/Bayaan" && -d "${PARENT_DIR}/Bayaan" ]]; then
  FALLBACK_DIR="${PARENT_DIR}/Bayaan"
fi

OUT_DIR="${REPO_ROOT}/assets-linked"

if [[ ! -d "${RN_DIR}" ]]; then
  echo "error: Bayaan reference checkout not found at ${RN_DIR}." >&2
  echo "Set BAYAAN_RN_DIR to your local Bayaan origin/develop checkout." >&2
  exit 1
fi
# The links live in assets-linked/<sub>/, so a relative source would dangle there.
RN_DIR="$(cd -- "${RN_DIR}" >/dev/null && pwd)"

mkdir -p \
  "${OUT_DIR}/db" \
  "${OUT_DIR}/mushaf" \
  "${OUT_DIR}/wbw" \
  "${OUT_DIR}/catalogs" \
  "${OUT_DIR}/data/secondLook" \
  "${OUT_DIR}/data/v1" \
  "${OUT_DIR}/audio" \
  "${OUT_DIR}/fonts" \
  "${OUT_DIR}/locales"

link_if_exists() {
  local src="$1"
  local dst="$2"
  if [[ -n "${src}" && -e "${src}" ]]; then
    ln -sfn "${src}" "${dst}"
    echo "  linked $(basename "${dst}") -> ${src}"
    return 0
  fi
  return 1
}

echo "Syncing read-only Bayaan assets from ${RN_DIR} into ${OUT_DIR} ..."

# Core SQLite databases
CORE_DBS=(
  "quran-search-v1.db"
  "irab-v2.db"
  "gharib-v1.db"
  "rasm-v1.db"
  "matching-ayah.db"
  "mutashabihat.db"
  "ayah-themes.db"
)

for db in "${CORE_DBS[@]}"; do
  if ! link_if_exists "${RN_DIR}/assets/data/${db}" "${OUT_DIR}/db/${db}"; then
    if [[ -n "${FALLBACK_DIR}" ]] && link_if_exists "${FALLBACK_DIR}/assets/data/${db}" "${OUT_DIR}/db/${db}"; then
      :
    else
      echo "  [skip] ${db} not found"
    fi
  fi
done

# WBW database
link_if_exists "${RN_DIR}/data/wbw/wbw-en.db" "${OUT_DIR}/wbw/wbw-en.db" || true

# Mushaf directories (Digital Khatt DBs + overlays, IndoPak, QCF, legacy)
VENDOR_DIR="${REPO_ROOT}/vendor-data"
for sub in digitalkhatt indopak qcf legacy; do
  src="${RN_DIR}/data/mushaf/${sub}"
  dst="${OUT_DIR}/mushaf/${sub}"
  [[ -L "${dst}" ]] && rm "${dst}"
  if [[ ! -d "${VENDOR_DIR}/data/mushaf/${sub}" ]]; then
    link_if_exists "${src}" "${dst}" || true
    continue
  fi
  # Some of this folder's files are kept in vendor-data/: the folder is made here, with a link for each file.
  mkdir -p "${dst}"
  for file in "${VENDOR_DIR}/data/mushaf/${sub}"/* "${src}"/*; do
    link_if_exists "${file}" "${dst}/$(basename "${file}")" || true
  done
done
for ttf in quran-common.ttf surah-name-qcf.ttf surah-name-v2.ttf surah-name-v4.ttf; do
  link_if_exists "${RN_DIR}/data/mushaf/${ttf}" "${OUT_DIR}/mushaf/${ttf}" || true
done

# Static JSON catalogs
for catalog in \
  surahData.json \
  adhkar.json \
  reciters-fallback.json \
  reciterNamesAr.json \
  rewayat-slugs.json \
  surahInfo.json \
  transliteration.json \
  quran-themes.json \
  quran-themes.ar.json; do
  link_if_exists "${RN_DIR}/data/${catalog}" "${OUT_DIR}/catalogs/${catalog}" || true
done

# Recitation / Tilawa bundled constants & secondLook alternatives
link_if_exists "${RN_DIR}/services/recitation/secondLook/alternatives.json" "${OUT_DIR}/data/secondLook/alternatives.json" || true
link_if_exists "${RN_DIR}/services/recitation/v1/constants.json" "${OUT_DIR}/data/v1/constants.json" || true
link_if_exists "${RN_DIR}/services/recitation/followerConstants.npl.json" "${OUT_DIR}/data/followerConstants.npl.json" || true

# Bundled Adhkar & Ambient audio
link_if_exists "${RN_DIR}/assets/audio/adhkar" "${OUT_DIR}/audio/adhkar" || true
link_if_exists "${RN_DIR}/assets/audio/ambient" "${OUT_DIR}/audio/ambient" || true

# App fonts & UI locales (en/ar from origin/develop)
link_if_exists "${RN_DIR}/assets/fonts" "${OUT_DIR}/fonts/app-fonts" || true
link_if_exists "${RN_DIR}/i18n/locales" "${OUT_DIR}/locales/i18n-locales" || true

echo "Done. Linked assets live in ${OUT_DIR} (git-ignored)."
