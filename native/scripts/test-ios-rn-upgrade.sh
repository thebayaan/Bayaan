#!/usr/bin/env bash
set -euo pipefail

# M10 Real End-to-End iOS Simulator In-Place Upgrade Parity Test
# Installs production React Native Bayaan.app (build 940) -> seeds authentic RN v2.3.0
# user data (golden SQLite DBs + MMKVCore 2.4.0 Meta v4 + RCTAsyncLocalStorage_V1 w/ MD5
# overflow + App Group UserDefaults + MP3/QCF media) -> installs Native Swift Bayaan.app
# (build 941) OVER THE EXACT SAME CONTAINER (zero uninstall) -> runs M10UpgradeParityUITests
# -> verifies Rust UserDb contents, 100% legacy SHA-256 immutability, and 2nd-launch idempotency.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NATIVE_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
IOS_DIR="${NATIVE_ROOT}/ios"

PARENT_DIR="$(cd "${NATIVE_ROOT}/.." && pwd)"
SIM_NAME="${SIM_NAME:-Bayaan iPhone 17 Pro}"
BUNDLE_ID="${BUNDLE_ID:-com.bayaan.app}"
APP_GROUP_ID="${APP_GROUP_ID:-group.com.bayaan.app}"
RN_APP="${RN_APP:-${HOME}/Library/Caches/bayaan-qa-local/DerivedData/Build/Products/Release-iphonesimulator/Bayaan.app}"
GOLDEN_DIR="${GOLDEN_DIR:-${PARENT_DIR}/test-fixtures/golden/v2.3.0}"
DERIVED_DATA="${DERIVED_DATA:-${HOME}/Library/Caches/bayaan-m10-upgrade-dd}"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bayaan_m10_upgrade.XXXXXX")"
SHA_MANIFEST="${WORK_DIR}/legacy_sha256.json"
USERDB_SNAP_1="${WORK_DIR}/userdb_snapshot_1.json"
USERDB_SNAP_2="${WORK_DIR}/userdb_snapshot_2.json"
BUILD_LOG="${WORK_DIR}/xcodebuild_build.log"
TEST_LOG="${WORK_DIR}/xcodebuild_test.log"

SIM_UDID=""
SIM_BOOTED_BY_SCRIPT=0

# Shuts down only the simulator this script booted; other running simulators stay open.
cleanup() {
  local exit_code=$?
  if [[ "${SIM_BOOTED_BY_SCRIPT}" -eq 1 && -n "${SIM_UDID}" ]]; then
    echo ">>> Shutting down simulator ${SIM_UDID}..."
    xcrun simctl shutdown "${SIM_UDID}" >/dev/null 2>&1 || true
  fi
  rm -rf "${WORK_DIR}" >/dev/null 2>&1 || true
  exit "${exit_code}"
}
trap cleanup EXIT

if [[ ! -d "${RN_APP}" ]]; then
  echo "ERROR: Production RN simulator bundle not found at: ${RN_APP}" >&2
  exit 1
fi
if [[ ! -d "${GOLDEN_DIR}" ]]; then
  echo "ERROR: Golden v2.3.0 SQLite fixtures not found at: ${GOLDEN_DIR}" >&2
  exit 1
fi

echo "=================================================================="
echo "M10 Live Simulator In-Place Upgrade Parity Test"
echo "  Simulator   : ${SIM_NAME}"
echo "  RN Bundle   : ${RN_APP}"
echo "  Golden DBs  : ${GOLDEN_DIR}"
echo "  DerivedData : ${DERIVED_DATA}"
echo "=================================================================="

# 1. Resolve simulator UDID by exact name ("iPhone 17" must not match "iPhone 17 Pro")
SIM_UDID="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
name = sys.argv[1]
devices = (d for runtime in json.load(sys.stdin)["devices"].values() for d in runtime)
print(next((d["udid"] for d in devices if d["name"] == name and d.get("isAvailable", True)), ""))
' "${SIM_NAME}")"
if [[ -z "${SIM_UDID}" ]]; then
  echo "ERROR: Simulator '${SIM_NAME}' not found." >&2
  exit 1
fi
echo ">>> Resolved simulator UDID: ${SIM_UDID}"

# 2. Regenerate Xcode project and build all 4 arm64 simulator targets with 0 warnings
echo ">>> Running xcodegen generate..."
(cd "${IOS_DIR}" && xcodegen generate)

echo ">>> Building 4-target arm64 simulator suite (Bayaan, BayaanWidgets, BayaanShareExtension, BayaanUITests)..."
xcodebuild \
  -project "${IOS_DIR}/Bayaan.xcodeproj" \
  -scheme Bayaan \
  -sdk iphonesimulator \
  -destination "platform=iOS Simulator,id=${SIM_UDID}" \
  -derivedDataPath "${DERIVED_DATA}" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  clean build-for-testing >"${BUILD_LOG}" 2>&1 || {
    echo "ERROR: xcodebuild build-for-testing failed! Errors:" >&2
    grep -E ": error:" "${BUILD_LOG}" | head -n 40 >&2 || tail -n 80 "${BUILD_LOG}" >&2
    exit 1
  }

NATIVE_APP="${DERIVED_DATA}/Build/Products/Debug-iphonesimulator/Bayaan.app"
if [[ ! -d "${NATIVE_APP}" ]]; then
  echo "ERROR: Built Native Swift app not found at: ${NATIVE_APP}" >&2
  exit 1
fi

# Verify 0 compiler warnings in our Swift/ObjC/C/C++ project sources. The build above starts
# clean, because an incremental build would not repeat the warnings of files it skips.
PROJ_WARNINGS="$(grep -E "^${NATIVE_ROOT}/.*\.(swift|m|mm|h|c|cpp):[0-9]+:[0-9]+: warning:" "${BUILD_LOG}" || true)"
if [[ -n "${PROJ_WARNINGS}" ]]; then
  echo "ERROR: Compiler warnings detected in project sources:" >&2
  echo "${PROJ_WARNINGS}" >&2
  exit 1
fi
echo ">>> 4-target arm64 simulator build succeeded with 0 project compiler warnings."

# 3. Boot simulator & install production RN Bayaan.app (clean initial state)
echo ">>> Booting simulator ${SIM_NAME} (${SIM_UDID})..."
if xcrun simctl boot "${SIM_UDID}" >/dev/null 2>&1; then
  SIM_BOOTED_BY_SCRIPT=1
fi
xcrun simctl bootstatus "${SIM_UDID}" -b

echo ">>> Removing any prior ${BUNDLE_ID} install so RN starts cleanly..."
xcrun simctl terminate "${SIM_UDID}" "${BUNDLE_ID}" >/dev/null 2>&1 || true
xcrun simctl uninstall "${SIM_UDID}" "${BUNDLE_ID}" >/dev/null 2>&1 || true

echo ">>> Installing production RN Bayaan.app (build 940)..."
xcrun simctl install "${SIM_UDID}" "${RN_APP}"

echo ">>> Launching RN Bayaan.app once to initialize real iOS sandbox & App Group container..."
xcrun simctl launch "${SIM_UDID}" "${BUNDLE_ID}" >/dev/null
sleep 4
xcrun simctl terminate "${SIM_UDID}" "${BUNDLE_ID}" >/dev/null 2>&1 || true
sleep 1

DATA_CONTAINER="$(xcrun simctl get_app_container "${SIM_UDID}" "${BUNDLE_ID}" data)"
APP_GROUP_CONTAINER="$(xcrun simctl get_app_container "${SIM_UDID}" "${BUNDLE_ID}" groups | awk -v g="${APP_GROUP_ID}" '$1 == g { print $2; exit }')"

if [[ -z "${DATA_CONTAINER}" || ! -d "${DATA_CONTAINER}" ]]; then
  echo "ERROR: Could not resolve live app data container for ${BUNDLE_ID}" >&2
  exit 1
fi
if [[ -z "${APP_GROUP_CONTAINER}" || ! -d "${APP_GROUP_CONTAINER}" ]]; then
  echo "ERROR: Could not resolve live App Group container for ${APP_GROUP_ID}" >&2
  exit 1
fi

echo ">>> Live RN data container      : ${DATA_CONTAINER}"
echo ">>> Live App Group container    : ${APP_GROUP_CONTAINER}"

# 4. Seed authentic RN v2.3.0 user data & record SHA-256 of EVERY legacy file
echo ">>> Seeding authentic RN v2.3.0 user data into live simulator container..."
python3 - "${DATA_CONTAINER}" "${APP_GROUP_CONTAINER}" "${GOLDEN_DIR}" "${SHA_MANIFEST}" "${SIM_UDID}" "${APP_GROUP_ID}" <<'PYEOF'
import datetime
import hashlib
import json
import os
import shutil
import sqlite3
import struct
import subprocess
import sys
import zlib

data_dir, app_group_dir, golden_dir, sha_manifest_path, sim_udid, app_group_id = sys.argv[1:7]

MERGED_FROM_ID = "37761060-bd83-4b46-8fec-e71627eb0531"
MERGED_TO_ID = "b5312425-cc6b-4e53-b862-5b389c5dea94"
MERGED_REWAYAT_ID = "13e951aa-4d66-436d-8d83-e539b6518aa3"
ALAFASY_ID = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"
ALAFASY_REWAYAT_ID = "88109f4e-81e8-40fe-9b1e-662f7fc82663"

docs_dir = os.path.join(data_dir, "Documents")
sqlite_dir = os.path.join(docs_dir, "SQLite")
async_dir = os.path.join(data_dir, "Library", "Application Support", "com.bayaan.app", "RCTAsyncLocalStorage_V1")
legacy_mmkv_dir = os.path.join(docs_dir, "mmkv")
qcf_dir = os.path.join(docs_dir, "qcf-fonts")
uploads_dir = os.path.join(docs_dir, "user-recitations")

for d in (docs_dir, sqlite_dir, async_dir, legacy_mmkv_dir, qcf_dir, uploads_dir):
    os.makedirs(d, exist_ok=True)

tracked_legacy_files = []

# 4a. Copy all 6 golden v2.3.0 SQLite DBs verbatim (clearing any RN first-launch WAL/SHM sidecars)
golden_dbs = [
    "verse-annotations.db",
    "playlists.db",
    "adhkar.db",
    "uploads.db",
    "tafaseer.db",
    "translations.db",
]
for db_name in golden_dbs:
    dst = os.path.join(sqlite_dir, db_name)
    for suffix in ("", "-wal", "-shm"):
        p = dst + suffix
        if os.path.exists(p):
            os.remove(p)
    shutil.copy2(os.path.join(golden_dir, db_name), dst)
    tracked_legacy_files.append(dst)

# 4b. Create authentic recitation-log.db (PRAGMA user_version = 4)
recitation_db = os.path.join(sqlite_dir, "recitation-log.db")
for suffix in ("", "-wal", "-shm"):
    if os.path.exists(recitation_db + suffix):
        os.remove(recitation_db + suffix)
con = sqlite3.connect(recitation_db)
con.executescript("""
PRAGMA user_version = 4;
CREATE TABLE takes (
    id TEXT PRIMARY KEY,
    purpose TEXT NOT NULL,
    started_at INTEGER NOT NULL,
    ended_at INTEGER NOT NULL,
    hidden INTEGER NOT NULL,
    stop_reason TEXT NOT NULL,
    ayat_count INTEGER NOT NULL,
    flag_count INTEGER NOT NULL,
    peek_count INTEGER NOT NULL,
    stall_count INTEGER NOT NULL,
    payload TEXT NOT NULL
);
CREATE TABLE take_ayat (
    take_id TEXT NOT NULL,
    ordinal INTEGER NOT NULL,
    surah INTEGER NOT NULL,
    ayah INTEGER NOT NULL,
    recited INTEGER NOT NULL,
    hidden INTEGER NOT NULL,
    flags INTEGER NOT NULL,
    peeks INTEGER NOT NULL,
    stalls INTEGER NOT NULL,
    recited_at INTEGER NOT NULL,
    PRIMARY KEY (take_id, ordinal)
);
CREATE TABLE word_results (
    take_id TEXT NOT NULL,
    surah INTEGER NOT NULL,
    ayah INTEGER NOT NULL,
    word INTEGER NOT NULL,
    result TEXT NOT NULL,
    kind TEXT,
    hidden INTEGER NOT NULL,
    at INTEGER NOT NULL,
    added INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (take_id, surah, ayah, word, added)
);
CREATE TABLE dismissed_flags (
    key TEXT PRIMARY KEY,
    kind TEXT NOT NULL,
    surah INTEGER NOT NULL,
    ayah INTEGER NOT NULL,
    word INTEGER NOT NULL,
    dismissed_at INTEGER NOT NULL
);
INSERT INTO takes VALUES (
    'rn-take-1', 'practice', 1730004000000, 1730004060000, 1, 'completed', 2, 1, 0, 0,
    '{"id":"rn-take-1","purpose":"practice","startedAt":1730004000000,"endedAt":1730004060000}'
);
INSERT INTO take_ayat VALUES ('rn-take-1', 0, 1, 1, 1, 1, 1, 0, 0, 1730004010000);
INSERT INTO take_ayat VALUES ('rn-take-1', 1, 1, 2, 1, 1, 0, 0, 0, 1730004020000);
INSERT INTO word_results VALUES ('rn-take-1', 1, 1, 1, 'ok', NULL, 1, 1730004011000, 0);
INSERT INTO word_results VALUES ('rn-take-1', 1, 1, 1, 'flag', 'addition', 1, 1730004012000, 1);
INSERT INTO dismissed_flags VALUES ('1:1:1:addition', 'addition', 1, 1, 1, 1730004020000);
""")
con.commit()
con.close()
tracked_legacy_files.append(recitation_db)

# 4c. Create authentic timestamps_v5.db (with orphan surah 2 excluded by INNER JOIN cached_surahs)
ts_db = os.path.join(sqlite_dir, "timestamps_v5.db")
for suffix in ("", "-wal", "-shm"):
    if os.path.exists(ts_db + suffix):
        os.remove(ts_db + suffix)
con = sqlite3.connect(ts_db)
con.executescript("""
CREATE TABLE cached_surahs (
    rewayat_id TEXT NOT NULL,
    surah_number INTEGER NOT NULL,
    source TEXT NOT NULL,
    fetched_at INTEGER NOT NULL,
    data_version INTEGER NOT NULL DEFAULT 5,
    PRIMARY KEY (rewayat_id, surah_number)
);
CREATE TABLE ayah_timestamps (
    rewayat_id TEXT NOT NULL,
    surah_number INTEGER NOT NULL,
    ayah_number INTEGER NOT NULL,
    timestamp_from INTEGER NOT NULL,
    timestamp_to INTEGER NOT NULL,
    duration_ms INTEGER NOT NULL,
    PRIMARY KEY (rewayat_id, surah_number, ayah_number)
);
INSERT INTO cached_surahs VALUES ('88109f4e-81e8-40fe-9b1e-662f7fc82663', 1, 'r2', 1730005000000, 5);
INSERT INTO ayah_timestamps VALUES ('88109f4e-81e8-40fe-9b1e-662f7fc82663', 1, 0, 0, 4200, 4200);
INSERT INTO ayah_timestamps VALUES ('88109f4e-81e8-40fe-9b1e-662f7fc82663', 1, 1, 4200, 9100, 4900);
INSERT INTO ayah_timestamps VALUES ('88109f4e-81e8-40fe-9b1e-662f7fc82663', 2, 1, 0, 3000, 3000);
""")
con.commit()
con.close()
tracked_legacy_files.append(ts_db)

# 4d. Seed authentic RCTAsyncLocalStorage_V1 (inline manifest.json + UTF-16 >1024 MD5 external overflow)
recent_pages = [
    {
        "page": p,
        "surahName": f"Surah Overflow Padding Entry {p} — Verifying UTF-16 > 1024 External MD5 File",
        "timestamp": 1730000000000 + p * 1000,
    }
    for p in range(1, 26)
]
mushaf_settings_json = json.dumps({
    "state": {
        "rewayah": "hafs",
        "mushafRenderer": "dk_indopak",
        "arabicFontSize": 30,
        "translationFontSize": 22,
        "transliterationFontSize": 18,
        "viewMode": "mushaf",
        "scrollDirection": "horizontal",
        "pageLayout": "book",
        "showTajweed": True,
        "showThemes": False,
        "showWBW": True,
        "showAllahNameHighlight": True,
        "allahNameHighlightColor": "gold",
        "selectedTranslationId": "saheeh",
        "lightThemeId": "sand",
        "darkThemeId": "dark-amber",
        "readingAidsByLanguage": {
            "en": {"showTranslation": True, "showTransliteration": False, "wbwShowTranslation": True, "wbwShowTransliteration": False},
            "ar": {"showTranslation": False, "showTransliteration": False, "wbwShowTranslation": False, "wbwShowTransliteration": False},
        },
        "recentPages": recent_pages,
    },
    "version": 22,
}, ensure_ascii=False)
assert len(mushaf_settings_json.encode("utf-16-le")) // 2 > 1024, "mushaf-settings must exceed 1024 UTF-16 code units"

overflow_name = hashlib.md5(b"mushaf-settings").hexdigest()
overflow_path = os.path.join(async_dir, overflow_name)
with open(overflow_path, "w", encoding="utf-8") as f:
    f.write(mushaf_settings_json)
tracked_legacy_files.append(overflow_path)

manifest = {
    "mushaf-settings": None,  # External MD5 overflow file!
    "theme-storage": json.dumps({
        "state": {"themeMode": "light", "primaryColor": "Green"},
        "version": 0,
    }),
    "player-store": json.dumps({
        "state": {
            "settings": {"sleepTimerInterval": None},
            "playback": {"state": "paused", "position": 0, "duration": 0, "rate": 1.5, "buffering": False},
        },
        "version": 0,
    }),
    "settings-storage": json.dumps({
        "state": {
            "askEveryTime": False,
            "defaultReciterSelection": "useDefault",
            "browseViewMode": "list",
            "browseSortOption": "revelation",
            "reciterProfileViewMode": "card",
            "reciterProfileSortOption": "desc",
            "reciterPreferences": {MERGED_FROM_ID: MERGED_REWAYAT_ID},
            "recitersViewOpenCount": 6,
        },
        "version": 0,
    }),
    "adhkar-session-v1": json.dumps({
        "listId": "saved",
        "listTitle": "Saved Adhkar",
        "mode": "all",
        "loop": False,
        "dhikrId": "1",
        "positionSec": 4.5,
        "durationSec": 18.0,
        "lastActiveAt": int(datetime.datetime.now(datetime.timezone.utc).timestamp() * 1000),
    }),
    "player-favorite-reciters-storage": json.dumps({
        "state": {
            "favoriteReciterIds": [MERGED_FROM_ID, ALAFASY_ID],
            "favoriteReciters": {
                MERGED_FROM_ID: {"id": MERGED_FROM_ID, "name": "Yaser Salamah", "favoritedAt": 1730001000000},
                ALAFASY_ID: {"id": ALAFASY_ID, "name": "Mishary Alafasi", "favoritedAt": 1730001001000},
            },
        },
        "version": 0,
    }),
    "loved-tracks-store": json.dumps({
        "state": {
            "tracks": [
                {
                    "reciterId": MERGED_FROM_ID,
                    "surahId": 18,
                    "rewayatId": MERGED_REWAYAT_ID,
                    "timestamp": 1730001500000,
                },
                {
                    "reciterId": ALAFASY_ID,
                    "surahId": 36,
                    "rewayatId": ALAFASY_REWAYAT_ID,
                    "timestamp": 1730001600000,
                },
            ],
            "lastSynced": 1730001600000,
        },
        "version": 0,
    }),
    "player-recently-played-storage": json.dumps({
        "state": {
            "recentTracks": [
                {
                    "reciter": {"id": MERGED_FROM_ID, "name": "Yaser Salamah"},
                    "surah": {"id": 18, "name": "Al-Kahf"},
                    "rewayatId": MERGED_REWAYAT_ID,
                    "progress": 0.5,
                    "duration": 200.0,
                    "timestamp": 1730002000000,
                }
            ]
        },
        "version": 0,
    }),
    "downloads-store": json.dumps({
        "state": {
            "downloads": [
                {
                    "reciterId": MERGED_FROM_ID,
                    "surahId": 1,
                    "rewayatId": MERGED_REWAYAT_ID,
                    "filePath": f"file:///var/mobile/Documents/001_{MERGED_FROM_ID}_hafs.mp3",
                    "fileSize": 0,
                    "downloadDate": 1730003000000,
                    "status": "completed",
                }
            ],
            "playlists": [],
        },
        "version": 0,
    }),
    "adhkar-settings": json.dumps({
        "state": {
            "readingAidsByLanguage": {"en": {"showTranslation": True, "showTransliteration": False}},
            "arabicFontSize": 26,
            "translationFontSize": 15,
            "transliterationFontSize": 14,
        },
        "version": 1,
    }),
    "ambient-store": json.dumps({
        "state": {"currentSound": "rain", "volume": 0.55},
        "version": 0,
    }),
    "analytics-consent-store": json.dumps({
        "state": {"analyticsEnabled": True},
        "version": 0,
    }),
    "tafseer-store": json.dumps({
        "state": {"selectedTafseerId": "169"},
        "version": 3,
    }),
    "mushaf-search-history": json.dumps(["الرحمن", "الكرسي"], ensure_ascii=False),
    "recentSearches": json.dumps([
        {"type": "verse", "verseKey": "2:255", "positions": [0], "timestamp": 1730003500000}
    ]),
    "@Bayaan:hasRated": "true",
    "@bayaan_last_seen_version": "2.3.0",
    "bayaan:lastSeenCatalogVersion": "42",
}
manifest_path = os.path.join(async_dir, "manifest.json")
with open(manifest_path, "w", encoding="utf-8") as f:
    json.dump(manifest, f, ensure_ascii=False, sort_keys=True)
tracked_legacy_files.append(manifest_path)

# 4e. Seed authentic MMKVCore 2.4.0 Meta v4 stores (App Group root primary + Documents/mmkv fallback)
def encode_varint32(val: int) -> bytes:
    out = bytearray()
    while val >= 0x80:
        out.append((val & 0x7F) | 0x80)
        val >>= 7
    out.append(val)
    return bytes(out)

def write_mmkv_v4(directory: str, store_id: str, entries: list[tuple[str, str, object]]) -> tuple[str, str]:
    os.makedirs(directory, exist_ok=True)
    payload = bytearray(encode_varint32(0))  # leading dummy varint32 at file offset 4
    for key, kind, val in entries:
        kb = key.encode("utf-8")
        payload.extend(encode_varint32(len(kb)))
        payload.extend(kb)
        if kind == "string":
            sb = str(val).encode("utf-8")
            raw = encode_varint32(len(sb)) + sb
        elif kind == "bool":
            raw = b"\x01" if val else b"\x00"
        elif kind == "double":
            raw = struct.pack("<d", float(val))
        else:
            raise ValueError(f"Unsupported MMKV kind: {kind}")
        payload.extend(encode_varint32(len(raw)))
        payload.extend(raw)

    # Meta v4: data[0..4] = 0x00000000, authoritative m_actualSize at .crc[28..32]
    data_bytes = b"\x00\x00\x00\x00" + bytes(payload)
    crc_digest = zlib.crc32(payload) & 0xFFFFFFFF
    crc_bytes = bytearray(112)
    struct.pack_into("<I", crc_bytes, 0, crc_digest)
    struct.pack_into("<I", crc_bytes, 4, 4)              # m_version = 4
    struct.pack_into("<I", crc_bytes, 8, 1)              # m_sequence = 1
    struct.pack_into("<I", crc_bytes, 28, len(payload))  # m_actualSize

    data_path = os.path.join(directory, store_id)
    crc_path = os.path.join(directory, f"{store_id}.crc")
    with open(data_path, "wb") as f:
        f.write(data_bytes)
    with open(crc_path, "wb") as f:
        f.write(crc_bytes)
    return data_path, crc_path

for p in write_mmkv_v4(app_group_dir, "i18n", [("language_preference", "string", "ar")]):
    tracked_legacy_files.append(p)

for p in write_mmkv_v4(app_group_dir, "mushaf-session", [
    ("lastScreenWasMushaf", "bool", False),
    ("lastReadPage", "double", 293.0),
    ("lastReadSurahId", "double", 18.0),
    ("lastReadSurahPage", "double", 293.0),
]):
    tracked_legacy_files.append(p)

for p in write_mmkv_v4(app_group_dir, "analytics", [
    ("device_id", "string", "11111111-2222-4333-8444-555555555555"),
]):
    tracked_legacy_files.append(p)

daily_agg = json.dumps({
    "date": "2026-12-11",
    "listeningMs": 600000,
    "meaningfulListens": 3,
    "pagesOpened": 8,
    "pagesRead": 5,
    "adhkarSessions": 2,
    "tasbeehCount": 33,
    "surahs": {"18": 600000},
    "reciters": {MERGED_FROM_ID: 600000},
})
khatmah_cur = json.dumps({
    "id": "khatmah-rn-1",
    "startedAt": "2026-11-01T00:00:00.000Z",
    "surahsCompleted": ["1", "18", "36"],
})
for p in write_mmkv_v4(app_group_dir, "analytics-aggregation", [
    ("analytics:daily:2026-12-11", "string", daily_agg),
    ("analytics:khatmah:current", "string", khatmah_cur),
    ("analytics:goal", "string", "15"),
]):
    tracked_legacy_files.append(p)

for p in write_mmkv_v4(app_group_dir, "timing-set-rewayah", [
    ("rw-shubah-sim", "string", "shouba"),
]):
    tracked_legacy_files.append(p)

# Disposable MMKV cache (verifies skipped, never deleted)
for p in write_mmkv_v4(app_group_dir, "mushaf-layouts", [("dk_schema_version", "double", 11.0)]):
    tracked_legacy_files.append(p)

# Pre-App-Group fallback store under Documents/mmkv/
for p in write_mmkv_v4(legacy_mmkv_dir, "tablet-sidebar", [("collapsed", "bool", True)]):
    tracked_legacy_files.append(p)

# 4f. Seed on-disk media artifacts (downloaded MP3 + QCF v4 fonts + tracked user-recitations)
mp3_path = os.path.join(docs_dir, f"001_{MERGED_FROM_ID}_hafs.mp3")
with open(mp3_path, "wb") as f:
    f.write(b"\xFF\xFB\x90\x00" + (b"\xAA" * 4092))
tracked_legacy_files.append(mp3_path)

for page in (1, 2):
    qcf_path = os.path.join(qcf_dir, f"p{page}-v4.ttf")
    with open(qcf_path, "wb") as f:
        f.write(f"QCF-V4-FONT-PAGE-{page}".encode("utf-8"))
    tracked_legacy_files.append(qcf_path)

for uid in ("user-recitation-1.mp3", "user-recitation-2.mp3", "user-recitation-3.mp3"):
    up_path = os.path.join(uploads_dir, uid)
    with open(up_path, "wb") as f:
        f.write(b"\xFF\xFB\x90\x00" + uid.encode("utf-8") + (b"\xBB" * 512))
    tracked_legacy_files.append(up_path)

# 4g. Seed App Group UserDefaults (group.com.bayaan.app) via simulator `defaults` so cfprefsd syncs live
today_ymd = datetime.date.today().strftime("%Y-%m-%d")
prefs_dir = os.path.join(app_group_dir, "Library", "Preferences")
os.makedirs(prefs_dir, exist_ok=True)
app_group_plist = os.path.join(prefs_dir, f"{app_group_id}.plist")

app_group_string_kv = {
    "widgets.pendingTasbeeh": json.dumps([{"dhikrId": "1", "count": 11, "day": today_ymd, "reset": False}]),
    "widgets.adhkarSession": json.dumps({"period": "morning", "day": today_ymd, "index": 1, "remaining": 2, "completed": False}),
    "widgets.pendingEvents": json.dumps([{"name": "widget_tap", "props": {"kind": "tasbeeh"}, "completedAtMs": 1730005000000}]),
    "widgets.artworkRequests": json.dumps({"surahIds": [1, 18], "reciterIds": [MERGED_TO_ID]}),
    "widgets.adhkarPlaybackOverride": json.dumps({"isPlaying": False, "at": 1730005000000}),
    "widgets.playbackOverride": json.dumps({"isPlaying": False, "at": 1730005000000}),
    "widgets.commandQueue": "[]",
    "bayaanShareKey": json.dumps([{"path": "/nonexistent/pending-share.mp3", "mimeType": "audio/mpeg", "fileName": "pending-share.mp3"}]),
}
for k, v in app_group_string_kv.items():
    subprocess.run(
        ["xcrun", "simctl", "spawn", sim_udid, "defaults", "write", app_group_plist, k, "-string", v],
        check=True,
    )
subprocess.run(
    ["xcrun", "simctl", "spawn", sim_udid, "defaults", "write", app_group_plist, "widgets.commandsHandledThrough", "-float", "1730005000000"],
    check=True,
)

# 4h. Record pre-upgrade SHA-256 of EVERY legacy RN file using container-relative paths
# (iOS MobileInstallation rotates the Data container UUID during real in-place upgrades while preserving 100% of files).
manifest_entries = []
for p in sorted(set(tracked_legacy_files)):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        h.update(f.read())
    if p.startswith(data_dir + os.sep):
        scope, rel = "data", os.path.relpath(p, data_dir)
    elif p.startswith(app_group_dir + os.sep):
        scope, rel = "group", os.path.relpath(p, app_group_dir)
    else:
        raise ValueError(f"Unexpected path outside app/group containers: {p}")
    manifest_entries.append({"scope": scope, "rel": rel, "sha256": h.hexdigest()})

with open(sha_manifest_path, "w", encoding="utf-8") as f:
    json.dump({"today_ymd": today_ymd, "files": manifest_entries}, f, indent=2, sort_keys=True)

print(f">>> Seeded {len(manifest_entries)} tracked legacy RN files (today={today_ymd}).")
PYEOF

# 5. Install Native Swift Bayaan.app OVER THE EXACT SAME SIMULATOR CONTAINER (ZERO uninstall!)
echo ">>> Installing Native Swift Bayaan.app (build 941) IN-PLACE over RN build 940 (zero uninstall)..."
xcrun simctl install "${SIM_UDID}" "${NATIVE_APP}"

DATA_CONTAINER_AFTER="$(xcrun simctl get_app_container "${SIM_UDID}" "${BUNDLE_ID}" data)"
APP_GROUP_AFTER="$(xcrun simctl get_app_container "${SIM_UDID}" "${BUNDLE_ID}" groups | awk -v g="${APP_GROUP_ID}" '$1 == g { print $2; exit }')"
if [[ "${APP_GROUP_AFTER}" != "${APP_GROUP_CONTAINER}" ]]; then
  echo "ERROR: App Group container UUID changed across in-place upgrade!" >&2
  echo "  Before: ${APP_GROUP_CONTAINER}" >&2
  echo "  After : ${APP_GROUP_AFTER}" >&2
  exit 1
fi
if [[ ! -f "${DATA_CONTAINER_AFTER}/Documents/SQLite/verse-annotations.db" ]]; then
  echo "ERROR: Seeded RN data did not survive in-place upgrade at ${DATA_CONTAINER_AFTER}!" >&2
  exit 1
fi
echo ">>> Confirmed RN sandbox data & App Group container preserved across in-place upgrade (data=${DATA_CONTAINER_AFTER})."

# 6. Run live simulator UI parity suite (Launch 1 migrates + verifies full UI; Launch 2 & 3 verify idempotency + Adhkar + Mushaf)
echo ">>> Running M10UpgradeParityUITests on ${SIM_NAME}..."
xcodebuild \
  -project "${IOS_DIR}/Bayaan.xcodeproj" \
  -scheme Bayaan \
  -sdk iphonesimulator \
  -destination "platform=iOS Simulator,id=${SIM_UDID}" \
  -derivedDataPath "${DERIVED_DATA}" \
  -only-testing:BayaanUITests/M10UpgradeParityUITests \
  test-without-building >"${TEST_LOG}" 2>&1 || {
    echo "ERROR: M10UpgradeParityUITests failed! Tail of test log:" >&2
    tail -n 100 "${TEST_LOG}" >&2
    exit 1
  }
grep -E "Test Case '.*M10UpgradeParityUITests.*' (passed|failed)|Test Suite 'M10UpgradeParityUITests'" "${TEST_LOG}" || true

# Ensure app is terminated cleanly before inspecting WAL UserDb
xcrun simctl terminate "${SIM_UDID}" "${BUNDLE_ID}" >/dev/null 2>&1 || true
sleep 1

# Re-resolve containers after xcodebuild test-without-building (handles iOS container UUID rotation)
DATA_CONTAINER_FINAL="$(xcrun simctl get_app_container "${SIM_UDID}" "${BUNDLE_ID}" data)"
APP_GROUP_FINAL="$(xcrun simctl get_app_container "${SIM_UDID}" "${BUNDLE_ID}" groups | awk -v g="${APP_GROUP_ID}" '$1 == g { print $2; exit }')"

# 7. Verify Rust UserDb contents & 100% SHA-256 immutability of every legacy RN file (Snapshot 1)
echo ">>> Auditing migrated Rust UserDb & verifying 100% SHA-256 immutability of legacy RN files..."
python3 - "${DATA_CONTAINER_FINAL}" "${APP_GROUP_FINAL}" "${SHA_MANIFEST}" "${USERDB_SNAP_1}" "${APP_GROUP_ID}" <<'PYEOF'
import hashlib
import json
import os
import sqlite3
import sys

data_dir, app_group_dir, sha_manifest_path, snapshot_out, app_group_id = sys.argv[1:6]
MERGED_FROM_ID = "37761060-bd83-4b46-8fec-e71627eb0531"
MERGED_TO_ID = "b5312425-cc6b-4e53-b862-5b389c5dea94"
MERGED_REWAYAT_ID = "13e951aa-4d66-436d-8d83-e539b6518aa3"

with open(sha_manifest_path, "r", encoding="utf-8") as f:
    sha_doc = json.load(f)
today_ymd = sha_doc["today_ymd"]
pre_entries = sha_doc["files"]

# 7a. Verify EVERY original legacy RN file's SHA-256 is 100% UNMODIFIED
for entry in pre_entries:
    base = data_dir if entry["scope"] == "data" else app_group_dir
    path = os.path.join(base, entry["rel"])
    expected_sha = entry["sha256"]
    assert os.path.isfile(path), f"Legacy RN file was deleted or missing: {path}"
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    actual = h.hexdigest()
    assert actual == expected_sha, f"Legacy RN file mutated: {path} (expected {expected_sha}, got {actual})"
print(f"    [OK] All {len(pre_entries)}/{len(pre_entries)} legacy RN files have 100% identical SHA-256.")

# 7b. Inspect migrated Rust UserDb
user_db_path = os.path.join(data_dir, "Library", "Application Support", "Bayaan", "user.db")
assert os.path.isfile(user_db_path), f"Rust UserDb not found at {user_db_path}"

con = sqlite3.connect(f"file:{user_db_path}?mode=ro", uri=True)
cur = con.cursor()

def table_count(table: str) -> int:
    return cur.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]

meta = dict(cur.execute("SELECT key, value FROM user_meta").fetchall())
assert meta.get("migration_v2_completed") == "1", f"migration_v2_completed != 1: {meta}"
assert meta.get("migration_v2_full_completed") == "1", f"migration_v2_full_completed != 1: {meta}"
assert meta.get("bayaan_reciter_merges_applied") == f"{MERGED_FROM_ID}>{MERGED_TO_ID}", f"merge sig mismatch: {meta}"

journal = cur.execute("SELECT stage, status FROM migration_journal ORDER BY stage ASC").fetchall()
assert len(journal) == 10, f"Expected 10 journal stages, got {len(journal)}: {journal}"
assert all(status == "completed" for _, status in journal), f"Incomplete journal stages: {journal}"

counts = {
    "bookmarks": table_count("bookmarks"),
    "verse_highlights": table_count("verse_highlights"),
    "verse_notes": table_count("verse_notes"),
    "playlists": table_count("playlists"),
    "playlist_items": table_count("playlist_items"),
    "favorite_reciters": table_count("favorite_reciters"),
    "favorite_surahs": table_count("favorite_surahs"),
    "favorite_adhkar": table_count("favorite_adhkar"),
    "tasbih_daily_counts": table_count("tasbih_daily_counts"),
    "recitation_takes": table_count("recitation_takes"),
    "recitation_take_ayat": table_count("recitation_take_ayat"),
    "recitation_word_results": table_count("recitation_word_results"),
    "recitation_dismissed_flags": table_count("recitation_dismissed_flags"),
    "custom_reciters": table_count("custom_reciters"),
    "user_uploads": table_count("user_uploads"),
    "downloaded_surahs": table_count("downloaded_surahs"),
    "listening_history": table_count("listening_history"),
    "migrated_tafseer_metadata": table_count("migrated_tafseer_metadata"),
    "migrated_tafaseer": table_count("migrated_tafaseer"),
    "migrated_translation_metadata": table_count("migrated_translation_metadata"),
    "migrated_translations": table_count("migrated_translations"),
    "migrated_cached_surahs": table_count("migrated_cached_surahs"),
    "migrated_ayah_timestamps": table_count("migrated_ayah_timestamps"),
    "khatmah_plans": table_count("khatmah_plans"),
    "share_extension_handoffs": table_count("share_extension_handoffs"),
}

assert counts["bookmarks"] == 15, f"bookmarks mismatch: {counts}"
assert counts["verse_highlights"] == 5, f"verse_highlights mismatch: {counts}"
assert counts["verse_notes"] == 6, f"verse_notes mismatch: {counts}"
assert counts["playlists"] == 2, f"playlists mismatch: {counts}"
assert counts["playlist_items"] == 6, f"playlist_items mismatch: {counts}"
assert counts["favorite_reciters"] == 2, f"favorite_reciters mismatch: {counts}"
assert counts["favorite_surahs"] == 2, f"favorite_surahs mismatch: {counts}"
assert counts["favorite_adhkar"] == 2, f"favorite_adhkar mismatch: {counts}"
assert counts["tasbih_daily_counts"] >= 3, f"tasbih_daily_counts mismatch: {counts}"
assert counts["recitation_takes"] == 1, f"recitation_takes mismatch: {counts}"
assert counts["recitation_take_ayat"] == 2, f"recitation_take_ayat mismatch: {counts}"
assert counts["recitation_word_results"] == 2, f"recitation_word_results mismatch: {counts}"
assert counts["recitation_dismissed_flags"] == 1, f"recitation_dismissed_flags mismatch: {counts}"
assert counts["custom_reciters"] == 1, f"custom_reciters mismatch: {counts}"
assert counts["user_uploads"] == 3, f"user_uploads mismatch: {counts}"
assert counts["downloaded_surahs"] == 1, f"downloaded_surahs mismatch: {counts}"
assert counts["listening_history"] == 1, f"listening_history mismatch: {counts}"
assert counts["migrated_tafseer_metadata"] == 2, f"migrated_tafseer_metadata mismatch: {counts}"
assert counts["migrated_tafaseer"] == 12, f"migrated_tafaseer mismatch: {counts}"
assert counts["migrated_translation_metadata"] == 1, f"migrated_translation_metadata mismatch: {counts}"
assert counts["migrated_translations"] == 10, f"migrated_translations mismatch: {counts}"
assert counts["migrated_cached_surahs"] == 1, f"migrated_cached_surahs mismatch: {counts}"
assert counts["migrated_ayah_timestamps"] == 2, f"migrated_ayah_timestamps mismatch (orphan surah 2 excluded): {counts}"
assert counts["khatmah_plans"] >= 1, f"khatmah_plans mismatch: {counts}"
assert counts["share_extension_handoffs"] == 1, f"share_extension_handoffs mismatch: {counts}"

# Verify RECITER_MERGES invariant: zero legacy from_id in any UserDb table
for table, col in [
    ("favorite_reciters", "reciter_id"),
    ("favorite_surahs", "reciter_id"),
    ("playlist_items", "reciter_id"),
    ("user_uploads", "reciter_id"),
    ("downloaded_surahs", "reciter_id"),
    ("listening_history", "reciter_id"),
]:
    stale = cur.execute(f"SELECT COUNT(*) FROM {table} WHERE {col} = ?", (MERGED_FROM_ID,)).fetchone()[0]
    assert stale == 0, f"Unmerged reciter {MERGED_FROM_ID} found in {table}.{col}"

# Verify downloaded_surahs recomputed fileSize == 4096 while preserving original MP3 filename
dl_row = cur.execute("SELECT reciter_id, local_path, file_size_bytes FROM downloaded_surahs LIMIT 1").fetchone()
assert dl_row[0] == MERGED_TO_ID, f"download reciter not merged: {dl_row}"
assert dl_row[1].endswith(f"001_{MERGED_FROM_ID}_hafs.mp3"), f"download filename should preserve disk basename: {dl_row}"
assert dl_row[2] == 4096, f"download file_size_bytes not recomputed from disk (expected 4096): {dl_row}"

# Verify listening_history fraction -> ms conversion (progress=0.5 * duration=200s = 100000ms)
lh_row = cur.execute("SELECT reciter_id, position_ms, duration_ms FROM listening_history LIMIT 1").fetchone()
assert lh_row == (MERGED_TO_ID, 100000, 200000), f"listening_history mismatch: {lh_row}"

# Verify pending widget tasbeeh drained ONCE (count == 11, NOT doubled to 22!)
today_tasbeeh = cur.execute(
    "SELECT count FROM tasbih_daily_counts WHERE dhikr_key = '1' AND date_ymd = ?",
    (today_ymd,),
).fetchone()
assert today_tasbeeh is not None and today_tasbeeh[0] == 11, f"Expected today's tasbeeh count == 11 (not doubled), got {today_tasbeeh}"

# Verify canonical hydrated app settings & Mushaf session & fallback MMKV prefs
prefs = dict(cur.execute("SELECT key, value_json FROM user_preferences").fetchall())
app_settings = json.loads(prefs["app:settings:v1"])
assert app_settings["language"].lower() == "ar", f"app:settings:v1 language mismatch: {app_settings}"
assert app_settings["reading_theme_id"] == "sand", f"reading_theme_id mismatch: {app_settings}"
assert app_settings["dark_reading_theme_id"] == "dark-amber", f"dark_reading_theme_id mismatch: {app_settings}"
assert app_settings["mushaf_script"].lower().replace("_", "") == "indopak", f"mushaf_script mismatch: {app_settings}"
assert app_settings["tajweed_enabled"] is True, f"tajweed_enabled mismatch: {app_settings}"
assert abs(app_settings["playback_speed"] - 1.5) < 1e-3, f"playback_speed mismatch: {app_settings}"

# Verify Gate 1 R1-M3 / Gate 2 MAJOR-2 live BayaanUI preference projections!
adhkar_v1 = json.loads(prefs["adhkar-settings-v1"])
assert adhkar_v1["arabicFontSize"] == 26.0, f"adhkar-settings-v1 mismatch: {adhkar_v1}"
assert adhkar_v1["translationFontSize"] == 15.0, f"adhkar-settings-v1 mismatch: {adhkar_v1}"
assert adhkar_v1["readingAidsByLanguage"]["en"]["showTranslation"] is True
assert adhkar_v1["readingAidsByLanguage"]["en"]["showTransliteration"] is False
assert prefs.get("settings.askEveryTime") == "0", f"askEveryTime mismatch: {prefs.get('settings.askEveryTime')}"
assert prefs.get("settings.defaultReciterSelection") == "useDefault"
assert prefs.get("browseViewMode") == "list"
assert prefs.get("browseSortOption") == "revelation"
assert prefs.get("reciterProfileViewMode") == "card"
assert prefs.get("reciterProfileSortOption") == "desc"
assert prefs.get(f"reciterPreferences:{MERGED_TO_ID}") == MERGED_REWAYAT_ID
open_count = int(prefs.get("home.reciters_view_open_count", "0"))
assert open_count >= 6, f"home.reciters_view_open_count lost migrated value 6 (got {open_count})"
assert prefs.get("ui.accentColor") == "Green", f"ui.accentColor mismatch: {prefs.get('ui.accentColor')}"
assert prefs.get("lastReadSurahId") == "18", f"lastReadSurahId mismatch: {prefs.get('lastReadSurahId')}"
assert prefs.get("analytics:daily:reading:2026-12-11") == "5", f"daily reading mismatch: {prefs.get('analytics:daily:reading:2026-12-11')}"
assert prefs.get("analytics:daily:listening:2026-12-11") == "600000", f"daily listening mismatch: {prefs.get('analytics:daily:listening:2026-12-11')}"
timing_map = json.loads(prefs["timing-set-rewayah"])
assert timing_map.get("rw-shubah-sim") == "shubah", f"timing-set-rewayah mismatch: {timing_map}"
adhkar_session = json.loads(prefs["adhkar-session-v1"])
assert adhkar_session["status"] == "paused" and adhkar_session["items"][0]["dhikrId"] == "1"

mushaf_session = json.loads(prefs["mushaf:session:v1"])
assert mushaf_session["page"] in (1, 293), f"mushaf:session:v1 page unexpected: {mushaf_session}"
assert prefs.get("tablet-sidebar.collapsed") == "true", f"fallback MMKV tablet-sidebar missing: {prefs.get('tablet-sidebar.collapsed')}"
assert "11111111-2222-4333-8444-555555555555" in prefs.get("analytics.device_id", ""), f"analytics.device_id not preserved: {prefs.get('analytics.device_id')}"
assert "mmkv.mushaf-layouts.dk_schema_version" not in prefs, "Disposable mushaf-layouts cache must not be imported"

con.close()

# 7c. Verify Gate 2 BLOCKER-2: LIVE Application Support/Bayaan/{tafaseer,translations,timestamps_v5}.db!
bayaan_dir = os.path.join(data_dir, "Library", "Application Support", "Bayaan")
live_taf_db = os.path.join(bayaan_dir, "tafaseer.db")
live_tr_db = os.path.join(bayaan_dir, "translations.db")
live_ts_db = os.path.join(bayaan_dir, "timestamps_v5.db")
for live_p in (live_taf_db, live_tr_db, live_ts_db):
    assert os.path.isfile(live_p), f"Live migrated content DB missing: {live_p}"

tcon = sqlite3.connect(f"file:{live_taf_db}?mode=ro", uri=True)
live_taf_16 = tcon.execute("SELECT verse_count FROM tafseer_metadata WHERE identifier = '16'").fetchone()
live_taf_16_rows = tcon.execute("SELECT COUNT(*) FROM tafaseer WHERE identifier = '16'").fetchone()[0]
live_taf_16_fts = tcon.execute("SELECT COUNT(*) FROM tafaseer_fts WHERE identifier = '16'").fetchone()[0]
tcon.close()
assert live_taf_16 is not None and live_taf_16[0] == 5 and live_taf_16_rows == 5 and live_taf_16_fts >= 1, (
    f"Live tafaseer.db missing migrated edition '16': meta={live_taf_16}, rows={live_taf_16_rows}, fts={live_taf_16_fts}"
)

trcon = sqlite3.connect(f"file:{live_tr_db}?mode=ro", uri=True)
live_tr_itani = trcon.execute("SELECT verse_count FROM translation_metadata WHERE identifier = 'en.itani'").fetchone()
live_tr_itani_rows = trcon.execute("SELECT COUNT(*) FROM translations WHERE identifier = 'en.itani'").fetchone()[0]
live_tr_itani_fts = trcon.execute("SELECT COUNT(*) FROM translations_fts WHERE identifier = 'en.itani'").fetchone()[0]
trcon.close()
# Golden synthetic translations.db has 1:1..1:10; Surah Al-Fatiha has 7 valid ayahs (1:1..1:7), so
# VerseKey validation cleanly imports all 7 valid verses + FTS5 rows into live translations.db.
assert live_tr_itani is not None and live_tr_itani[0] == 7 and live_tr_itani_rows == 7 and live_tr_itani_fts == 7, (
    f"Live translations.db missing migrated edition 'en.itani': meta={live_tr_itani}, rows={live_tr_itani_rows}, fts={live_tr_itani_fts}"
)

tscon = sqlite3.connect(f"file:{live_ts_db}?mode=ro", uri=True)
live_ts_cached = tscon.execute(
    "SELECT COUNT(*) FROM cached_surahs WHERE rewayat_id = '88109f4e-81e8-40fe-9b1e-662f7fc82663' AND surah_number = 1"
).fetchone()[0]
live_ts_rows = tscon.execute(
    "SELECT COUNT(*) FROM ayah_timestamps WHERE rewayat_id = '88109f4e-81e8-40fe-9b1e-662f7fc82663' AND surah_number = 1"
).fetchone()[0]
live_ts_orphan = tscon.execute(
    "SELECT COUNT(*) FROM ayah_timestamps WHERE rewayat_id = '88109f4e-81e8-40fe-9b1e-662f7fc82663' AND surah_number = 2"
).fetchone()[0]
tscon.close()
assert live_ts_cached == 1 and live_ts_rows == 2 and live_ts_orphan == 0, (
    f"Live timestamps_v5.db mismatch: cached={live_ts_cached}, rows={live_ts_rows}, orphan={live_ts_orphan}"
)
print("    [OK] Live Application Support/Bayaan/{tafaseer,translations,timestamps_v5}.db verified with FTS5 & zero orphans.")

with open(snapshot_out, "w", encoding="utf-8") as f:
    json.dump(counts, f, indent=2, sort_keys=True)

print("    [OK] Rust UserDb verified across all 25 tables, RECITER_MERGES, media sizes, settings & 10/10 journal stages.")
PYEOF

# 8. Standalone cold relaunch idempotency check (zero duplicate rows, zero legacy mutation)
echo ">>> Performing extra cold launch to prove idempotent no-op with zero duplicate rows..."
xcrun simctl launch "${SIM_UDID}" "${BUNDLE_ID}" -BayaanSkipWhatsNew >/dev/null
sleep 4
xcrun simctl terminate "${SIM_UDID}" "${BUNDLE_ID}" >/dev/null 2>&1 || true
sleep 1

python3 - "${DATA_CONTAINER_FINAL}" "${APP_GROUP_FINAL}" "${SHA_MANIFEST}" "${USERDB_SNAP_1}" "${USERDB_SNAP_2}" <<'PYEOF'
import hashlib
import json
import os
import sqlite3
import sys

data_dir, app_group_dir, sha_manifest_path, snap1_path, snap2_path = sys.argv[1:6]

with open(sha_manifest_path, "r", encoding="utf-8") as f:
    pre_entries = json.load(f)["files"]
with open(snap1_path, "r", encoding="utf-8") as f:
    snap1 = json.load(f)

user_db_path = os.path.join(data_dir, "Library", "Application Support", "Bayaan", "user.db")
con = sqlite3.connect(f"file:{user_db_path}?mode=ro", uri=True)
cur = con.cursor()
snap2 = {table: cur.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0] for table in snap1.keys()}
con.close()

with open(snap2_path, "w", encoding="utf-8") as f:
    json.dump(snap2, f, indent=2, sort_keys=True)

assert snap1 == snap2, f"Idempotency violation on subsequent cold launch!\nBefore: {snap1}\nAfter : {snap2}"

for entry in pre_entries:
    base = data_dir if entry["scope"] == "data" else app_group_dir
    path = os.path.join(base, entry["rel"])
    expected_sha = entry["sha256"]
    assert os.path.isfile(path), f"Legacy RN file missing after 2nd launch: {path}"
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    assert h.hexdigest() == expected_sha, f"Legacy RN file mutated after 2nd launch: {path}"

print(f"    [OK] Subsequent cold launch is 100% idempotent (0 duplicate rows across {len(snap2)} tables, 0 legacy mutations).")
PYEOF

echo "=================================================================="
echo "PASS: M10 Live Simulator In-Place Upgrade Parity Test SUCCEEDED!"
echo "=================================================================="
