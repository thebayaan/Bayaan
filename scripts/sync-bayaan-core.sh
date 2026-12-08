#!/usr/bin/env bash
# Syncs prebuilt Rust (`BayaanCore.xcframework`), ONNX Runtime (`onnxruntime.xcframework`),
# UniFFI Swift/C bindings, ONNX C++ bridge, and compact Mushaf/Search data into
# `modules/bayaan-core/ios/` (all gitignored binary/generated dirs).
#
# IMPORTANT: All 8 Digital Khatt Mushaf DBs (`digital-khatt-15-lines.db`, `digital-khatt-v2.db`,
# and all `dk_words_*.db`) are copied from THIS repo's `data/mushaf/digitalkhatt/` first so
# every `hotfix/rewayat-db-data-integrity` fix is guaranteed 1:1 identical with shipped Bayaan.
#
# Usage:
#   ./scripts/sync-bayaan-core.sh

set -euo pipefail

BAYAAN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NATIVE_ROOT="${BAYAAN_NATIVE_ROOT:-$(cd "${BAYAAN_ROOT}/../bayaan-native" && pwd)}"
MODULE_IOS="${BAYAAN_ROOT}/modules/bayaan-core/ios"

if [[ ! -d "${NATIVE_ROOT}/ios/Frameworks/BayaanCore.xcframework" ]]; then
  echo "ERROR: Missing ${NATIVE_ROOT}/ios/Frameworks/BayaanCore.xcframework" >&2
  echo "Run: cd ../bayaan-native && IPHONEOS_DEPLOYMENT_TARGET=15.1 ./scripts/build-xcframework.sh" >&2
  exit 1
fi

echo "==> Syncing XCFrameworks -> modules/bayaan-core/ios/Frameworks/"
mkdir -p "${MODULE_IOS}/Frameworks"
rm -rf "${MODULE_IOS}/Frameworks/BayaanCore.xcframework" "${MODULE_IOS}/Frameworks/onnxruntime.xcframework"
cp -R "${NATIVE_ROOT}/ios/Frameworks/BayaanCore.xcframework" "${MODULE_IOS}/Frameworks/"
# NOTE: onnxruntime-c (1.24.3) is supplied via CocoaPods (shared with onnxruntime-react-native)
# so we do NOT vendor a duplicate onnxruntime.xcframework here.

echo "==> Syncing UniFFI C/Swift bindings & ONNX C++ bridge -> modules/bayaan-core/ios/Sources/Generated/"
mkdir -p "${MODULE_IOS}/Sources/Headers" "${MODULE_IOS}/Sources/Generated"
cp "${NATIVE_ROOT}/ios/Sources/BayaanFFIInternal/include/BayaanFFIFFI.h" "${MODULE_IOS}/Sources/Headers/"
cp "${NATIVE_ROOT}/ios/Sources/BayaanFFIInternal/include/BayaanModelsFFI.h" "${MODULE_IOS}/Sources/Headers/"
cp "${NATIVE_ROOT}/ios/BayaanApp/BayaanOrtBridge.h" "${MODULE_IOS}/Sources/Headers/"
cp "${NATIVE_ROOT}/ios/BayaanApp/BayaanOrtBridge.mm" "${MODULE_IOS}/Sources/Generated/"
cp "${NATIVE_ROOT}/ios/Sources/BayaanFFI/BayaanFFI.swift" "${MODULE_IOS}/Sources/Generated/"
cp "${NATIVE_ROOT}/ios/Sources/BayaanFFI/BayaanModels.swift" "${MODULE_IOS}/Sources/Generated/"

echo "==> Syncing Mushaf + Tajweed + FTS5 Search data -> modules/bayaan-core/ios/Resources/bayaan_core_data/"
DATA_SRC="${NATIVE_ROOT}/ios/BayaanApp/Resources/bayaan_data"
BAYAAN_DK_SRC="${BAYAAN_ROOT}/data/mushaf/digitalkhatt"
DATA_DST="${MODULE_IOS}/Resources/bayaan_core_data"
rm -rf "${DATA_DST}"
mkdir -p "${DATA_DST}/databases/mushaf/digitalkhatt" "${DATA_DST}/data" "${DATA_DST}/fonts"

# 1. Start with IndoPak / readings helper DBs from bayaan-native
cp "${DATA_SRC}/databases/mushaf/digitalkhatt/"*.db "${DATA_DST}/databases/mushaf/digitalkhatt/"

# 2. Override ALL shipped Hafs + Rewayah DBs directly from Bayaan's canonical data/mushaf/digitalkhatt/
#    (preserves all hotfix/rewayat-db-data-integrity fixes) and add fast SQLite lookup indexes.
for db_name in \
  digital-khatt-15-lines.db \
  digital-khatt-v2.db \
  dk_words_bazzi.db \
  dk_words_doori.db \
  dk_words_qaloon.db \
  dk_words_qumbul.db \
  dk_words_shouba.db \
  dk_words_soosi.db \
  dk_words_warsh.db; do
  if [[ -s "${BAYAAN_DK_SRC}/${db_name}" ]]; then
    cp "${BAYAAN_DK_SRC}/${db_name}" "${DATA_DST}/databases/mushaf/digitalkhatt/${db_name}"
    if [[ "${db_name}" != "digital-khatt-15-lines.db" ]]; then
      sqlite3 "${DATA_DST}/databases/mushaf/digitalkhatt/${db_name}" \
        "CREATE INDEX IF NOT EXISTS idx_words_id ON words(id); CREATE INDEX IF NOT EXISTS idx_words_sa ON words(surah, ayah);"
    fi
  fi
done

# 3. 0.2ms Rust inverted index (forms, roots, lemmas) — prefer Bayaan's canonical index
cp "${DATA_SRC}/databases/quran-search-v1.db" "${DATA_DST}/databases/"
[[ -s "${BAYAAN_ROOT}/assets/data/quran-search-v1.db" ]] && cp "${BAYAAN_ROOT}/assets/data/quran-search-v1.db" "${DATA_DST}/databases/quran-search-v1.db"

# 4. QPC 26-rule Tajweed + Arabic/English verse snippets + bundled footnote translations + QCF 1440 + Reciters
cp "${DATA_SRC}/data/qpc-hafs-tajweed.json" "${DATA_DST}/data/"
cp "${DATA_SRC}/data/quran.json" "${DATA_DST}/data/"
cp "${DATA_SRC}/data/saheeh.json" "${DATA_DST}/data/"
[[ -s "${BAYAAN_ROOT}/data/reciters-fallback.json" ]] && cp "${BAYAAN_ROOT}/data/reciters-fallback.json" "${DATA_DST}/data/reciters-fallback.json"
mkdir -p "${DATA_DST}/databases/mushaf/qcf"
[[ -s "${BAYAAN_ROOT}/data/mushaf/qcf/qcf-pages.json" ]] && cp "${BAYAAN_ROOT}/data/mushaf/qcf/qcf-pages.json" "${DATA_DST}/databases/mushaf/qcf/qcf-pages.json"
mkdir -p "${DATA_DST}/translations"
[[ -s "${BAYAAN_ROOT}/data/SaheehInternational.translation-with-footnote-tags.json" ]] && cp "${BAYAAN_ROOT}/data/SaheehInternational.translation-with-footnote-tags.json" "${DATA_DST}/translations/saheeh.json"
[[ -s "${BAYAAN_ROOT}/data/clear-quran-translation.json" ]] && cp "${BAYAAN_ROOT}/data/clear-quran-translation.json" "${DATA_DST}/translations/clear-quran.json"

# 5. Digital Khatt OpenType fonts + King Fahd Surah headers + ornamental divider
#    Prefer Bayaan's bundled DigitalKhattFont.otf / quran-common.ttf / surah-name-qcf.ttf
cp "${DATA_SRC}/fonts/DigitalKhattFont.otf" "${DATA_DST}/fonts/"
cp "${DATA_SRC}/fonts/DigitalKhattIndoPak.otf" "${DATA_DST}/fonts/"
cp "${DATA_SRC}/fonts/DigitalKhattQuranicV1.otf" "${DATA_DST}/fonts/"
cp "${DATA_SRC}/fonts/quran-common.ttf" "${DATA_DST}/fonts/"
cp "${DATA_SRC}/fonts/surah-name-qcf.ttf" "${DATA_DST}/fonts/"
[[ -s "${BAYAAN_DK_SRC}/DigitalKhattFont.otf" ]] && cp "${BAYAAN_DK_SRC}/DigitalKhattFont.otf" "${DATA_DST}/fonts/DigitalKhattFont.otf"
[[ -s "${BAYAAN_ROOT}/data/mushaf/quran-common.ttf" ]] && cp "${BAYAAN_ROOT}/data/mushaf/quran-common.ttf" "${DATA_DST}/fonts/quran-common.ttf"
[[ -s "${BAYAAN_ROOT}/data/mushaf/surah-name-qcf.ttf" ]] && cp "${BAYAAN_ROOT}/data/mushaf/surah-name-qcf.ttf" "${DATA_DST}/fonts/surah-name-qcf.ttf"

echo "==> Sync complete! Disk usage:"
du -sh "${MODULE_IOS}/Frameworks" "${DATA_DST}"
