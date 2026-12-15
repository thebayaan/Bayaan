#!/usr/bin/env bash
# Stages real Bayaan databases, fonts, en/ar locale JSONs, static catalogs,
# Tilawa constants, reciter/adhkar images, ambient audio, and all 425 Adhkar MP3s
# into android/app/src/main/assets/ and generates asset-manifest.json with SHA-256
# checksums for AssetBootstrapManager.
#
# Sources deterministically from the enclosing Bayaan checkout (`..` when nested
# under `native/`), `BAYAAN_RN_DIR` / `--source`, or sibling `../Bayaan`.
# Zero unmerged branch git-show reads.
#
# Usage:
#   ./scripts/stage-android-assets.sh [options]
#
# Options:
#   --profile minimal|standard|phone|parity|full  Bundle tier to stage (default: phone)
#   --source <dir>                                Override primary develop-ref source directory
#   --fallback-source <dir>                       Override optional secondary fallback directory
#   --output <dir>                                Override output assets directory
#   --cdn-base <url>                              Optional CDN base URL for missing assets
#   --bundle-version <int>                        Manifest bundleVersion integer (default: 1)
#   --clean                                       Remove previously staged assets first
#   --dry-run                                     Print planned operations without writing
#   --allow-missing                               Exit 0 even if one or more assets are missing
#   -h, --help                                    Show this help

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ASSETS_OUT="${REPO_ROOT}/android/app/src/main/assets"
PARENT_DIR="$(cd "${REPO_ROOT}/.." && pwd)"
GRANDPARENT_DIR="$(cd "${PARENT_DIR}/.." && pwd)"
GDRIVE_OFFLOAD="${BAYAAN_ASSETS_OFFLOAD_DIR:-${HOME}/.cache/bayaan/assets-offload}"

resolve_primary_source() {
  if [[ -n "${BAYAAN_RN_DIR:-}" ]]; then
    echo "${BAYAAN_RN_DIR}"
  elif [[ -f "${PARENT_DIR}/package.json" && -d "${PARENT_DIR}/assets" ]]; then
    echo "${PARENT_DIR}"
  elif [[ -d "${PARENT_DIR}/Bayaan" ]]; then
    echo "${PARENT_DIR}/Bayaan"
  elif [[ -d "${GRANDPARENT_DIR}/Bayaan" ]]; then
    echo "${GRANDPARENT_DIR}/Bayaan"
  else
    echo "${PARENT_DIR}"
  fi
}

PRIMARY_SRC="$(resolve_primary_source)"
SECONDARY_SRC=""
CDN_BASE="${BAYAAN_ASSETS_CDN_BASE:-}"
PROFILE="phone"
BUNDLE_VERSION="1"
CLEAN=0
DRY_RUN=0
ALLOW_MISSING=0

usage() {
  sed -n '2,24p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile)
      PROFILE="${2:?missing value for --profile}"
      shift 2
      ;;
    --source)
      PRIMARY_SRC="${2:?missing value for --source}"
      shift 2
      ;;
    --fallback-source)
      SECONDARY_SRC="${2:?missing value for --fallback-source}"
      shift 2
      ;;
    --output)
      ASSETS_OUT="${2:?missing value for --output}"
      shift 2
      ;;
    --cdn-base)
      CDN_BASE="${2:?missing value for --cdn-base}"
      shift 2
      ;;
    --bundle-version)
      BUNDLE_VERSION="${2:?missing value for --bundle-version}"
      shift 2
      ;;
    --clean)
      CLEAN=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --allow-missing)
      ALLOW_MISSING=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

case "${PROFILE}" in
  parity) PROFILE="phone" ;;
  minimal|standard|phone|full) ;;
  *)
    echo "error: invalid --profile '${PROFILE}' (expected minimal, standard, phone, parity, or full)" >&2
    exit 1
    ;;
esac

if ! [[ "${BUNDLE_VERSION}" =~ ^[0-9]+$ ]] || [[ "${BUNDLE_VERSION}" -lt 1 ]]; then
  echo "error: --bundle-version must be a positive integer" >&2
  exit 1
fi

if [[ ! -d "${PRIMARY_SRC}" && -n "${SECONDARY_SRC}" && -d "${SECONDARY_SRC}" ]]; then
  PRIMARY_SRC="${SECONDARY_SRC}"
fi

if [[ ! -d "${PRIMARY_SRC}" && -d "${GDRIVE_OFFLOAD}" ]]; then
  PRIMARY_SRC="${GDRIVE_OFFLOAD}"
fi

if [[ ! -d "${PRIMARY_SRC}" && -z "${CDN_BASE}" ]]; then
  echo "error: develop-ref asset directory not found and --cdn-base not set." >&2
  echo "Checked: ${PRIMARY_SRC}, ${SECONDARY_SRC:-<none>}, ${GDRIVE_OFFLOAD}" >&2
  exit 1
fi

CDN_BASE="${CDN_BASE%/}"

echo "Staging Android assets (profile=${PROFILE}, version=${BUNDLE_VERSION}, dry_run=${DRY_RUN})"
echo "  primary source:   ${PRIMARY_SRC}"
echo "  secondary source: ${SECONDARY_SRC:-<none>}"
echo "  output directory: ${ASSETS_OUT}"

if [[ "${CLEAN}" -eq 1 ]]; then
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "  [dry-run] would clean ${ASSETS_OUT}/{databases,fonts,locales,data,licenses,audio,reciter-images,adhkar-images,asset-manifest.json}"
  else
    rm -rf \
      "${ASSETS_OUT}/databases" \
      "${ASSETS_OUT}/fonts" \
      "${ASSETS_OUT}/locales" \
      "${ASSETS_OUT}/data" \
      "${ASSETS_OUT}/licenses" \
      "${ASSETS_OUT}/audio" \
      "${ASSETS_OUT}/reciter-images" \
      "${ASSETS_OUT}/adhkar-images" \
      "${ASSETS_OUT}/asset-manifest.json"
  fi
fi

if [[ "${DRY_RUN}" -eq 0 ]]; then
  mkdir -p \
    "${ASSETS_OUT}/databases/mushaf/digitalkhatt" \
    "${ASSETS_OUT}/databases/mushaf/legacy/indopak" \
    "${ASSETS_OUT}/databases/mushaf/qcf" \
    "${ASSETS_OUT}/databases/wbw" \
    "${ASSETS_OUT}/fonts" \
    "${ASSETS_OUT}/locales" \
    "${ASSETS_OUT}/data/secondLook" \
    "${ASSETS_OUT}/data/v1" \
    "${ASSETS_OUT}/licenses" \
    "${ASSETS_OUT}/audio/ambient" \
    "${ASSETS_OUT}/audio/adhkar"
fi

STAGED_COUNT=0
STAGED_BYTES=0
MISSING_COUNT=0
OPTIONAL_SKIPPED=0
ADHKAR_MP3_COUNT=0

file_size_bytes() {
  local f="$1"
  if stat -f%z "$f" >/dev/null 2>&1; then
    stat -f%z "$f"
  else
    stat -c%s "$f"
  fi
}

stage_file_impl() {
  local is_optional="$1"
  local rel_dst="$2"
  shift 2
  local dst="${ASSETS_OUT}/${rel_dst}"
  local src=""

  for candidate in "$@"; do
    if [[ -n "${candidate}" && -f "${candidate}" && -s "${candidate}" ]]; then
      src="${candidate}"
      break
    fi
  done

  if [[ -n "${src}" ]]; then
    local sz
    sz="$(file_size_bytes "${src}")"
    STAGED_BYTES=$((STAGED_BYTES + sz))
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      echo "  [dry-run] copy ${src} -> ${rel_dst} (${sz} B)"
    else
      mkdir -p "$(dirname "${dst}")"
      cp -f "${src}" "${dst}"
    fi
    STAGED_COUNT=$((STAGED_COUNT + 1))
    return 0
  fi

  if [[ -n "${CDN_BASE}" ]]; then
    local url="${CDN_BASE}/${rel_dst}"
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      echo "  [dry-run] download ${url} -> ${rel_dst}"
      STAGED_COUNT=$((STAGED_COUNT + 1))
      return 0
    fi
    mkdir -p "$(dirname "${dst}")"
    local tmp="${dst}.part"
    if curl -fsSL --retry 3 --retry-delay 2 -o "${tmp}" "${url}" && [[ -s "${tmp}" ]]; then
      local sz
      sz="$(file_size_bytes "${tmp}")"
      STAGED_BYTES=$((STAGED_BYTES + sz))
      mv -f "${tmp}" "${dst}"
      echo "  [cdn]  ${rel_dst}"
      STAGED_COUNT=$((STAGED_COUNT + 1))
      return 0
    fi
    rm -f "${tmp}"
  fi

  if [[ "${is_optional}" -eq 1 ]]; then
    echo "  [optional-skip] ${rel_dst} (not bundled in source; fetched on demand)"
    OPTIONAL_SKIPPED=$((OPTIONAL_SKIPPED + 1))
  else
    echo "  [skip] ${rel_dst} (not found locally)"
    MISSING_COUNT=$((MISSING_COUNT + 1))
  fi
  return 0
}

stage_file() {
  stage_file_impl 0 "$@"
}

stage_optional_file() {
  stage_file_impl 1 "$@"
}

stage_directory_files() {
  local rel_dir="$1"
  shift
  local src_dir=""
  for cand in "$@"; do
    if [[ -n "${cand}" && -d "${cand}" ]]; then
      src_dir="${cand}"
      break
    fi
  done
  if [[ -z "${src_dir}" ]]; then
    echo "  [skip-dir] ${rel_dir} (not found locally)"
    MISSING_COUNT=$((MISSING_COUNT + 1))
    return 0
  fi
  echo "==> Staging ${rel_dir} from ${src_dir}..."
  while IFS= read -r -d '' f; do
    local base
    base="$(basename "$f")"
    [[ "${base}" == ".DS_Store" || "${base}" == ".gitignore" ]] && continue
    stage_file "${rel_dir}/${base}" "$f"
    if [[ "${rel_dir}" == "audio/adhkar" && "${base}" == *.mp3 ]]; then
      ADHKAR_MP3_COUNT=$((ADHKAR_MP3_COUNT + 1))
    fi
  done < <(find "${src_dir}" -maxdepth 1 -type f -print0 | sort -z)
}

# ── 1. Databases ──────────────────────────────────────────────────────────────
echo "==> Staging SQLite databases..."

# Core search & Hafs Digital Khatt Mushaf (all profiles)
stage_file "databases/quran-search-v1.db" \
  "${PRIMARY_SRC}/assets/data/quran-search-v1.db" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/data/quran-search-v1.db}" \
  "${GDRIVE_OFFLOAD}/databases/quran-search-v1.db"

stage_file "databases/mushaf/digitalkhatt/digital-khatt-15-lines.db" \
  "${PRIMARY_SRC}/data/mushaf/digitalkhatt/digital-khatt-15-lines.db" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/digitalkhatt/digital-khatt-15-lines.db}" \
  "${GDRIVE_OFFLOAD}/databases/mushaf/digitalkhatt/digital-khatt-15-lines.db"

stage_file "databases/mushaf/digitalkhatt/digital-khatt-v2.db" \
  "${PRIMARY_SRC}/data/mushaf/digitalkhatt/digital-khatt-v2.db" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/digitalkhatt/digital-khatt-v2.db}" \
  "${GDRIVE_OFFLOAD}/databases/mushaf/digitalkhatt/digital-khatt-v2.db"

stage_file "databases/mushaf/digitalkhatt/dk_readings.db" \
  "${PRIMARY_SRC}/data/mushaf/digitalkhatt/dk_readings.db" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/digitalkhatt/dk_readings.db}" \
  "${GDRIVE_OFFLOAD}/databases/mushaf/digitalkhatt/dk_readings.db"

if [[ "${PROFILE}" == "standard" || "${PROFILE}" == "phone" || "${PROFILE}" == "full" ]]; then
  for db in gharib-v1.db rasm-v1.db matching-ayah.db mutashabihat.db ayah-themes.db irab-v2.db; do
    stage_file "databases/${db}" \
      "${PRIMARY_SRC}/assets/data/${db}" \
      "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/data/${db}}" \
      "${GDRIVE_OFFLOAD}/databases/${db}"
  done

  stage_file "databases/wbw/wbw-en.db" \
    "${PRIMARY_SRC}/data/wbw/wbw-en.db" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/wbw/wbw-en.db}" \
    "${GDRIVE_OFFLOAD}/databases/wbw/wbw-en.db"
fi

if [[ "${PROFILE}" == "phone" || "${PROFILE}" == "full" ]]; then
  for rdb in \
    dk_words_warsh.db \
    dk_words_qaloon.db \
    dk_words_doori.db \
    dk_words_soosi.db \
    dk_words_shouba.db \
    dk_words_qumbul.db \
    dk_words_bazzi.db; do
    stage_file "databases/mushaf/digitalkhatt/${rdb}" \
      "${PRIMARY_SRC}/data/mushaf/digitalkhatt/${rdb}" \
      "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/digitalkhatt/${rdb}}" \
      "${GDRIVE_OFFLOAD}/databases/mushaf/digitalkhatt/${rdb}"
  done

  # All 7 non-Hafs Rewayah diff & Basmala overlays (origin/develop parity)
  for rprefix in warsh qaloon doori soosi shouba qumbul bazzi; do
    for suffix in diff.json basmala.json; do
      overlay="${rprefix}-${suffix}"
      stage_file "databases/mushaf/digitalkhatt/${overlay}" \
        "${PRIMARY_SRC}/data/mushaf/digitalkhatt/${overlay}" \
        "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/digitalkhatt/${overlay}}" \
        "${GDRIVE_OFFLOAD}/databases/mushaf/digitalkhatt/${overlay}"
    done
  done

  stage_file "databases/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db" \
    "${PRIMARY_SRC}/data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db}" \
    "${GDRIVE_OFFLOAD}/databases/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db"

  stage_file "databases/mushaf/legacy/indopak/indopak-nastaleeq.db" \
    "${PRIMARY_SRC}/data/mushaf/legacy/indopak/indopak-nastaleeq.db" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/legacy/indopak/indopak-nastaleeq.db}" \
    "${GDRIVE_OFFLOAD}/databases/mushaf/legacy/indopak/indopak-nastaleeq.db"

  for qdb in qpc-mushaf-layout.db qpc-quran-script.db; do
    stage_file "databases/mushaf/qcf/${qdb}" \
      "${PRIMARY_SRC}/data/mushaf/qcf/${qdb}" \
      "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/qcf/${qdb}}" \
      "${GDRIVE_OFFLOAD}/databases/mushaf/qcf/${qdb}"
  done

  # Optional offline timestamps DB (origin/develop fetches timestamps_v5.db on demand).
  stage_optional_file "databases/timestamps.db" \
    "${PRIMARY_SRC}/assets/data/timestamps.db" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/data/timestamps.db}" \
    "${GDRIVE_OFFLOAD}/databases/timestamps.db"
fi

# ── 2. Fonts (single deduplicated source under assets/fonts/) ─────────────────
echo "==> Staging UI & Mushaf fonts..."

UI_FONTS=(
  "Manrope-ExtraLight.ttf"
  "Manrope-Light.ttf"
  "Manrope-Regular.ttf"
  "Manrope-Medium.ttf"
  "Manrope-SemiBold.ttf"
  "Manrope-Bold.ttf"
  "Manrope-ExtraBold.ttf"
  "IBMPlexSansArabic-ExtraLight.ttf"
  "IBMPlexSansArabic-Light.ttf"
  "IBMPlexSansArabic-Regular.ttf"
  "IBMPlexSansArabic-Medium.ttf"
  "IBMPlexSansArabic-SemiBold.ttf"
  "IBMPlexSansArabic-Bold.ttf"
)

for font in "${UI_FONTS[@]}"; do
  stage_file "fonts/${font}" \
    "${PRIMARY_SRC}/assets/fonts/${font}" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/fonts/${font}}" \
    "${GDRIVE_OFFLOAD}/fonts/${font}"
done

# Mushaf & Quran calligraphy fonts
stage_file "fonts/DigitalKhattQuranicV1.otf" \
  "${PRIMARY_SRC}/data/mushaf/legacy/DigitalKhattQuranicV1.otf" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/legacy/DigitalKhattQuranicV1.otf}" \
  "${GDRIVE_OFFLOAD}/fonts/DigitalKhattQuranicV1.otf"

stage_file "fonts/DigitalKhattFont.otf" \
  "${PRIMARY_SRC}/data/mushaf/digitalkhatt/DigitalKhattFont.otf" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/digitalkhatt/DigitalKhattFont.otf}" \
  "${GDRIVE_OFFLOAD}/fonts/DigitalKhattFont.otf"

stage_file "fonts/UthmanicHafs1Ver18.ttf" \
  "${PRIMARY_SRC}/assets/fonts/UthmanicHafs1Ver18.ttf" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/fonts/UthmanicHafs1Ver18.ttf}" \
  "${GDRIVE_OFFLOAD}/fonts/UthmanicHafs1Ver18.ttf"

stage_file "fonts/quran-common.ttf" \
  "${PRIMARY_SRC}/data/mushaf/quran-common.ttf" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/quran-common.ttf}" \
  "${GDRIVE_OFFLOAD}/fonts/quran-common.ttf"

stage_file "fonts/surah-name-qcf.ttf" \
  "${PRIMARY_SRC}/data/mushaf/surah-name-qcf.ttf" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/surah-name-qcf.ttf}" \
  "${GDRIVE_OFFLOAD}/fonts/surah-name-qcf.ttf"

stage_file "fonts/surah_names.ttf" \
  "${PRIMARY_SRC}/assets/fonts/surah_names.ttf" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/fonts/surah_names.ttf}" \
  "${GDRIVE_OFFLOAD}/fonts/surah_names.ttf"

stage_file "fonts/ScheherazadeNew-Regular.ttf" \
  "${PRIMARY_SRC}/assets/fonts/ScheherazadeNew-Regular.ttf" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/fonts/ScheherazadeNew-Regular.ttf}" \
  "${GDRIVE_OFFLOAD}/fonts/ScheherazadeNew-Regular.ttf"

stage_file "fonts/surah-name-v4.ttf" \
  "${PRIMARY_SRC}/data/mushaf/surah-name-v4.ttf" \
  "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/surah-name-v4.ttf}" \
  "${GDRIVE_OFFLOAD}/fonts/surah-name-v4.ttf"

if [[ "${PROFILE}" == "standard" || "${PROFILE}" == "phone" || "${PROFILE}" == "full" ]]; then
  stage_file "fonts/DigitalKhattIndoPak.otf" \
    "${PRIMARY_SRC}/data/mushaf/indopak/DigitalKhattIndoPak.otf" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/indopak/DigitalKhattIndoPak.otf}" \
    "${GDRIVE_OFFLOAD}/fonts/DigitalKhattIndoPak.otf"

  for mfont in \
    ScheherazadeNew-Medium.ttf \
    ScheherazadeNew-SemiBold.ttf \
    ScheherazadeNew-Bold.ttf \
    Uthmani.otf \
    surah_names_2.ttf; do
    stage_file "fonts/${mfont}" \
      "${PRIMARY_SRC}/assets/fonts/${mfont}" \
      "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/fonts/${mfont}}" \
      "${GDRIVE_OFFLOAD}/fonts/${mfont}"
  done

  stage_file "fonts/surah-name-v2.ttf" \
    "${PRIMARY_SRC}/data/mushaf/surah-name-v2.ttf" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/surah-name-v2.ttf}" \
    "${GDRIVE_OFFLOAD}/fonts/surah-name-v2.ttf"
fi

# ── 3. Static JSON Catalogs & Tilawa / QCF / Media Bundled Data ───────────────
echo "==> Staging JSON data catalogs, images & bundled audio..."

for catalog in \
  adhkar.json \
  changelog.json \
  reciters-fallback.json \
  reciterNamesAr.json \
  surahData.json \
  surahInfo.json \
  rewayat-slugs.json \
  quran-themes.json \
  quran-themes.ar.json; do
  stage_file "data/${catalog}" \
    "${PRIMARY_SRC}/data/${catalog}" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/${catalog}}" \
    "${GDRIVE_OFFLOAD}/data/${catalog}"
done

# ── 3a. Legal License Texts (bundled unconditionally across ALL profiles) ─────
echo "==> [3a/4] Staging legal license texts..."
for license_file in \
  NPL-1.2.txt \
  quran-asr-small-MIT.txt \
  NoorBayan-Quranic-MIT.txt \
  quranic-arabic-corpus-notice.txt \
  GPL-3.0.txt; do
  stage_file "licenses/${license_file}" \
    "${REPO_ROOT}/licenses/${license_file}" \
    "${PRIMARY_SRC}/licenses/${license_file}" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/licenses/${license_file}}" \
    "${GDRIVE_OFFLOAD}/licenses/${license_file}"
done

if [[ "${PROFILE}" == "standard" || "${PROFILE}" == "phone" || "${PROFILE}" == "full" ]]; then
  stage_file "data/saheeh.json" \
    "${PRIMARY_SRC}/data/SaheehInternational.translation-with-footnote-tags.json" \
    "${PRIMARY_SRC}/data/saheeh.json" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/SaheehInternational.translation-with-footnote-tags.json}" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/saheeh.json}" \
    "${GDRIVE_OFFLOAD}/data/saheeh.json"

  stage_file "data/clear-quran.json" \
    "${PRIMARY_SRC}/data/clear-quran-translation.json" \
    "${PRIMARY_SRC}/data/clear-quran.json" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/clear-quran-translation.json}" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/clear-quran.json}" \
    "${GDRIVE_OFFLOAD}/data/clear-quran.json"

  for offline_data in \
    quran.json \
    transliteration.json \
    ibn-kathir-tafseer-compact.json; do
    stage_file "data/${offline_data}" \
      "${PRIMARY_SRC}/data/${offline_data}" \
      "${SECONDARY_SRC:+${SECONDARY_SRC}/data/${offline_data}}" \
      "${GDRIVE_OFFLOAD}/data/${offline_data}"
  done

  stage_file "data/qpc-hafs-tajweed.json" \
    "${PRIMARY_SRC}/data/QPC Hafs Tajweed 2.json" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/QPC Hafs Tajweed 2.json}" \
    "${GDRIVE_OFFLOAD}/data/qpc-hafs-tajweed.json"
fi

if [[ "${PROFILE}" == "phone" || "${PROFILE}" == "full" ]]; then
  stage_file "data/qcf-pages.json" \
    "${PRIMARY_SRC}/data/mushaf/qcf/qcf-pages.json" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/data/mushaf/qcf/qcf-pages.json}" \
    "${GDRIVE_OFFLOAD}/data/qcf-pages.json"

  stage_file "data/secondLook/alternatives.json" \
    "${PRIMARY_SRC}/services/recitation/secondLook/alternatives.json" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/services/recitation/secondLook/alternatives.json}" \
    "${GDRIVE_OFFLOAD}/data/secondLook/alternatives.json"

  stage_file "data/v1/constants.json" \
    "${PRIMARY_SRC}/services/recitation/v1/constants.json" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/services/recitation/v1/constants.json}" \
    "${GDRIVE_OFFLOAD}/data/v1/constants.json"

  stage_file "data/followerConstants.npl.json" \
    "${PRIMARY_SRC}/services/recitation/followerConstants.npl.json" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/services/recitation/followerConstants.npl.json}" \
    "${GDRIVE_OFFLOAD}/data/followerConstants.npl.json"

  stage_directory_files "reciter-images" \
    "${PRIMARY_SRC}/assets/reciter-images" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/reciter-images}" \
    "${GDRIVE_OFFLOAD}/reciter-images"

  stage_directory_files "adhkar-images" \
    "${PRIMARY_SRC}/assets/images/adhkar" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/images/adhkar}" \
    "${GDRIVE_OFFLOAD}/adhkar-images"

  stage_directory_files "audio/ambient" \
    "${PRIMARY_SRC}/assets/audio/ambient" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/audio/ambient}" \
    "${GDRIVE_OFFLOAD}/audio/ambient"

  stage_directory_files "audio/adhkar" \
    "${PRIMARY_SRC}/assets/audio/adhkar" \
    "${SECONDARY_SRC:+${SECONDARY_SRC}/assets/audio/adhkar}" \
    "${GDRIVE_OFFLOAD}/audio/adhkar"

  if [[ "${ADHKAR_MP3_COUNT}" -ne 425 && "${ALLOW_MISSING}" -eq 0 ]]; then
    echo "error: expected 425 bundled Adhkar MP3s in audio/adhkar (origin/develop parity), staged ${ADHKAR_MP3_COUNT}." >&2
    exit 1
  fi
fi

# ── 4. Localization Bundles (strict origin/develop en/ar from checked-out tree)
echo "==> Staging locale JSON bundles from ${PRIMARY_SRC}/i18n/locales..."

LOCALES=(en ar)
NAMESPACES=(collection common content home player reader settings sheets)

for lang in "${LOCALES[@]}"; do
  for ns in "${NAMESPACES[@]}"; do
    stage_file "locales/${lang}/${ns}.json" \
      "${PRIMARY_SRC}/i18n/locales/${lang}/${ns}.json" \
      "${SECONDARY_SRC:+${SECONDARY_SRC}/i18n/locales/${lang}/${ns}.json}" \
      "${GDRIVE_OFFLOAD}/locales/${lang}/${ns}.json"
  done
done

# ── 5. Generate asset-manifest.json with SHA-256 Checksums ────────────────────
if [[ "${DRY_RUN}" -eq 1 ]]; then
  DRY_RUN_MB="$(awk -v b="${STAGED_BYTES}" 'BEGIN { printf "%.1f", b / (1024 * 1024) }')"
  echo "==> [dry-run] would generate ${ASSETS_OUT}/asset-manifest.json: ${STAGED_COUNT} files (${DRY_RUN_MB} MB), adhkar_mp3s=${ADHKAR_MP3_COUNT}, skipped_required=${MISSING_COUNT}, skipped_optional=${OPTIONAL_SKIPPED}"
  if [[ "${MISSING_COUNT}" -gt 0 && "${ALLOW_MISSING}" -eq 0 ]]; then
    echo "error: ${MISSING_COUNT} required asset(s) missing (pass --allow-missing to override)." >&2
    exit 1
  fi
  exit 0
fi

if [[ "${MISSING_COUNT}" -gt 0 && "${ALLOW_MISSING}" -eq 0 ]]; then
  echo "error: ${MISSING_COUNT} required asset(s) missing (pass --allow-missing to override)." >&2
  exit 1
fi

echo "==> Generating ${ASSETS_OUT}/asset-manifest.json..."
python3 - "${ASSETS_OUT}" "${BUNDLE_VERSION}" <<'PYEOF'
import hashlib
import json
import os
import sys
from datetime import datetime, timezone

assets_root = sys.argv[1]
bundle_version = int(sys.argv[2])

def classify(rel_path: str):
    if rel_path.startswith("databases/"):
        category = "DATABASES"
        name = os.path.basename(rel_path)
        if name in ("quran-search-v1.db", "digital-khatt-15-lines.db", "digital-khatt-v2.db", "dk_readings.db"):
            return category, "MUSHAF_HAFS", True
        if name in ("qudratullah-indopak-15-lines.db", "indopak-nastaleeq.db", "dk_words_indopak.db"):
            return category, "MUSHAF_INDOPAK", False
        if name.startswith("dk_words_") or name.endswith("-diff.json") or name.endswith("-basmala.json"):
            return category, "MUSHAF_REWAYAT_PACK", False
        if name.startswith("qpc-"):
            return category, "MUSHAF_QCF", False
        if name == "irab-v2.db":
            return category, "WORD_STUDY_IRAB", False
        if name in ("gharib-v1.db", "rasm-v1.db", "matching-ayah.db", "mutashabihat.db", "ayah-themes.db"):
            return category, "WORD_STUDY_CORE", False
        if name == "wbw-en.db":
            return category, "WBW_ENGLISH", False
        if name == "timestamps.db":
            return category, "TIMESTAMPS", False
        return category, "CORE_BUNDLE", False
    if rel_path.startswith("fonts/"):
        category = "FONTS"
        name = os.path.basename(rel_path)
        if name.startswith("Manrope-") or name.startswith("IBMPlexSansArabic-"):
            return category, "FONTS_CORE", True
        if name == "DigitalKhattIndoPak.otf":
            return category, "MUSHAF_INDOPAK", False
        return category, "FONTS_MUSHAF", False
    if rel_path.startswith("audio/") or rel_path.startswith("reciter-images/") or rel_path.startswith("adhkar-images/"):
        return "DATA", "CORE_BUNDLE", False
    if rel_path.startswith("locales/"):
        return "LOCALES", "LOCALES_ALL", True
    return "DATA", "CORE_BUNDLE", True

entries = []
total_bytes = 0
for dirpath, dirnames, filenames in os.walk(assets_root):
    dirnames.sort()
    filenames.sort()
    for fname in filenames:
        if fname in (".gitignore", ".DS_Store", "asset-manifest.json") or fname.endswith((".part", ".tmp")):
            continue
        abs_path = os.path.join(dirpath, fname)
        rel_path = os.path.relpath(abs_path, assets_root).replace(os.sep, "/")
        h = hashlib.sha256()
        size = 0
        with open(abs_path, "rb") as f:
            while True:
                chunk = f.read(1024 * 1024)
                if not chunk:
                    break
                h.update(chunk)
                size += len(chunk)
        category, pack_id, required = classify(rel_path)
        total_bytes += size
        entries.append({
            "relativePath": rel_path,
            "category": category,
            "sha256": h.hexdigest(),
            "sizeBytes": size,
            "packId": pack_id,
            "required": required,
        })

manifest = {
    "bundleVersion": bundle_version,
    "generatedAtIso": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
    "entries": entries,
}

out_path = os.path.join(assets_root, "asset-manifest.json")
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2)
    f.write("\n")

print(f"Generated {out_path}: {len(entries)} files ({total_bytes / (1024 * 1024):.1f} MB)")
PYEOF

echo "Done! Staged=${STAGED_COUNT}, AdhkarMP3s=${ADHKAR_MP3_COUNT}, SkippedRequired=${MISSING_COUNT}, SkippedOptional=${OPTIONAL_SKIPPED}."
