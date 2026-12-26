# @ai-generated
"""Sections 5 and 6: compiled APKs and AABs, and the extra debug APK and R8 mapping."""

from __future__ import annotations

import hashlib
import os
import re
import tempfile
import zipfile
from pathlib import Path

from constants import (
    ALLOWED_ABIS, ALLOWED_DEX_STRINGS, BAYAAN_APPLICATION, BAYAAN_ENGINE_CLASS, BAYAAN_MEDIA_SERVICE,
    CAR_ARTWORK_PROVIDER, FORBIDDEN_ARCHIVE_ENTRY_RE, MAIN_ACTIVITY, MIN_OKHTTP_VERSION, MIN_VERSION_CODE,
    OKHTTP_USER_AGENT_RE, REQUIRED_ABIS, REQUIRED_GLANCE_ACTION_CALLBACKS, REQUIRED_GLANCE_WIDGET_RECEIVERS,
    REQUIRED_LEGAL_LICENSES, REQUIRED_WIDGET_CONFIG_ACTIVITIES, REQUIRED_WIDGET_INFRA_RECEIVERS,
    REQUIRED_WORKMANAGER_WORKERS, WIDGET_COMMAND_ACTIVITY, build_forbidden_dex_regex,
    build_forbidden_dex_string_regex, build_forbidden_mapping_regex, build_forbidden_so_regex,
)
from recorder import AuditRecorder
from tools import find_readelf_tool, find_sdk_tool, parse_semver, run_tool
from binaries import (
    check_readelf_16kb, inspect_apk_zip_16kb_offsets, inspect_elf_load_segments, parse_dex_descriptors,
)
from manifest_parsers import parse_aab_proto_manifest, parse_aapt2_xmltree, parse_apk_axml_manifest
from manifest_checks import verify_manifest_info

# ---------------------------------------------------------------------------
# Sections 5–6: Compiled Release APK & Play Store Release AAB Audits
# ---------------------------------------------------------------------------

def _audit_bundled_licenses_in_zip(rec: AuditRecorder, zf: zipfile.ZipFile, label: str, prefix: str) -> None:
    names = set(zf.namelist())
    missing: list[str] = []
    bad_hash: list[str] = []
    for lic_name, (exp_size, exp_sha) in REQUIRED_LEGAL_LICENSES.items():
        candidates = (
            f"{prefix}assets/licenses/{lic_name}",
            f"{prefix}assets/bayaan_data/licenses/{lic_name}",
        )
        hit = next((c for c in candidates if c in names), None)
        if hit is None:
            missing.append(f"{prefix}assets/licenses/{lic_name}")
            continue
        raw = zf.read(hit)
        sha = hashlib.sha256(raw).hexdigest()
        if len(raw) != exp_size or sha != exp_sha:
            bad_hash.append(f"{hit}: expected ({exp_size}B, {exp_sha[:12]}), got ({len(raw)}B, {sha[:12]})")
    if not missing and not bad_hash:
        rec.pass_(f"{label}: all {len(REQUIRED_LEGAL_LICENSES)} bundled legal licenses present with exact SHA-256 parity")
    else:
        rec.fail(
            f"{label}: bundled legal license verification failed (stage licenses/*.txt into android/app/src/main/assets/licenses/)",
            [f"missing: {m}" for m in missing] + bad_hash,
        )


def _audit_native_libs_in_zip(
    rec: AuditRecorder,
    zf: zipfile.ZipFile,
    label: str,
    lib_prefix: str,
    *,
    allow_recitation: bool,
    readelf_bin: str | None,
    require_sdk_tools: bool,
) -> dict[str, dict[str, int]]:
    forbidden_so_re = build_forbidden_so_regex(allow_recitation)
    so_entries = sorted(
        (info for info in zf.infolist() if info.filename.startswith(lib_prefix) and info.filename.endswith(".so")),
        key=lambda info: info.filename,
    )
    any_so_entries = sorted(info.filename for info in zf.infolist() if info.filename.lower().endswith(".so"))

    bad_sos = [name for name in any_so_entries if forbidden_so_re.search(os.path.basename(name))]
    if not bad_sos:
        rec.pass_(
            f"{label}: ZERO forbidden native .so libraries (RN/Hermes/JSI/FBJNI/Skia/Reanimated/Worklets/Yoga/MMKV"
            + ("" if allow_recitation else "/ONNX")
            + ")"
        )
    else:
        rec.fail(f"{label}: forbidden native .so library(ies) detected", bad_sos)

    present_names = {info.filename for info in so_entries}
    missing_core = [
        f"{lib_prefix}{abi}/libbayaan_ffi.so"
        for abi in REQUIRED_ABIS
        if f"{lib_prefix}{abi}/libbayaan_ffi.so" not in present_names
    ]
    if not missing_core:
        rec.pass_(f"{label}: required Rust native libraries present ({', '.join(REQUIRED_ABIS)}/libbayaan_ffi.so)")
    else:
        rec.fail(f"{label}: missing required Rust native library(ies)", missing_core)

    found_abis: set[str] = set()
    sizes_by_abi: dict[str, dict[str, int]] = {}
    for info in so_entries:
        rel = info.filename[len(lib_prefix) :]
        parts = rel.split("/")
        if len(parts) >= 2:
            abi = parts[0]
            found_abis.add(abi)
            sizes_by_abi.setdefault(abi, {})[parts[-1]] = info.file_size

    if found_abis == ALLOWED_ABIS:
        rec.pass_(f"{label}: strict ABI set verified ({sorted(found_abis)})")
    else:
        rec.fail(f"{label}: unexpected/incomplete ABI set under {lib_prefix} (expected {sorted(ALLOWED_ABIS)}, got {sorted(found_abis)})")

    if len(so_entries) < 2:
        rec.fail(f"{label}: expected >= 2 native .so entries under {lib_prefix}, found {len(so_entries)}")
        return sizes_by_abi

    elf_failures: list[str] = []
    readelf_failures: list[str] = []
    if require_sdk_tools and readelf_bin is None:
        rec.fail(f"{label}: readelf/llvm-readelf not found on PATH (--require-sdk-tools)")

    with tempfile.TemporaryDirectory(prefix="bayaan_elf_") as tmp_dir:
        tmp_root = Path(tmp_dir)
        for info in so_entries:
            rel = info.filename[len(lib_prefix) :]
            abi = rel.split("/")[0] if "/" in rel else None
            raw_so = zf.read(info.filename)
            py_rep = inspect_elf_load_segments(raw_so, expected_abi=abi)
            if not py_rep.valid:
                elf_failures.append(f"{info.filename}: {py_rep.error}")
            if readelf_bin is not None:
                out_so = tmp_root / rel.replace("/", "_")
                out_so.write_bytes(raw_so)
                ok_re, msg_re = check_readelf_16kb(readelf_bin, out_so)
                if not ok_re:
                    readelf_failures.append(f"{info.filename}: {msg_re}")

    if not elf_failures:
        rec.pass_(f"{label}: 100% 16 KB ELF PT_LOAD alignment verified across all {len(so_entries)} native .so file(s) (pure-Python)")
    else:
        rec.fail(f"{label}: 16 KB ELF PT_LOAD alignment violation(s)", elf_failures)

    if readelf_bin is not None:
        if not readelf_failures:
            rec.pass_(f"{label}: 100% 16 KB ELF PT_LOAD alignment cross-verified via {os.path.basename(readelf_bin)} -lW ({len(so_entries)} .so files)")
        else:
            rec.fail(f"{label}: readelf -lW 16 KB ELF alignment violation(s)", readelf_failures)
    elif not require_sdk_tools:
        rec.info(f"{label}: readelf not installed on host; pure-Python ELF verifier covered 100% of PT_LOAD segments")

    return sizes_by_abi


def _audit_dex_in_zip(
    rec: AuditRecorder,
    zf: zipfile.ZipFile,
    label: str,
    dex_pattern: re.Pattern[str],
    *,
    allow_recitation: bool,
    verify_r8_survival: bool,
    dexdump_bin: str | None,
    require_sdk_tools: bool,
) -> dict[str, int]:
    dex_entries = sorted(
        (info for info in zf.infolist() if dex_pattern.match(info.filename)),
        key=lambda info: info.filename,
    )
    dex_sizes = {info.filename: info.file_size for info in dex_entries}
    if not dex_entries:
        rec.fail(f"{label}: zero DEX files found matching {dex_pattern.pattern}")
        return dex_sizes

    forbidden_re = build_forbidden_dex_regex(allow_recitation)
    forbidden_str_re = build_forbidden_dex_string_regex(allow_recitation)
    all_class_defs: set[str] = set()
    py_hits: list[str] = []
    dex_str_hits: list[str] = []
    dexdump_hits: list[str] = []
    okhttp_user_agents: set[str] = set()

    if require_sdk_tools and dexdump_bin is None:
        rec.fail(f"{label}: dexdump not found on PATH / ANDROID_SDK_ROOT (--require-sdk-tools)")

    with tempfile.TemporaryDirectory(prefix="bayaan_dex_") as tmp_dir:
        tmp_root = Path(tmp_dir)
        for info in dex_entries:
            raw_dex = zf.read(info.filename)
            try:
                cdefs, tids, str_pool = parse_dex_descriptors(raw_dex)
            except Exception as exc:
                rec.fail(f"{label}: failed to parse {info.filename}: {exc}")
                continue
            all_class_defs.update(cdefs)
            for desc in sorted(cdefs | tids):
                if forbidden_re.search(desc):
                    py_hits.append(f"{info.filename}: {desc}")
            for s in str_pool:
                if OKHTTP_USER_AGENT_RE.match(s):
                    okhttp_user_agents.add(s)
                if s in ALLOWED_DEX_STRINGS:
                    continue
                if forbidden_str_re.search(s):
                    dex_str_hits.append(f"{info.filename}: string={s[:120]!r}")

            if dexdump_bin is not None:
                dex_file = tmp_root / info.filename.replace("/", "_")
                dex_file.write_bytes(raw_dex)
                rc, out, err = run_tool([dexdump_bin, "-f", str(dex_file)])
                if rc != 0 or not out.strip():
                    dexdump_hits.append(f"{info.filename}: dexdump failed (rc={rc}): {err.strip()[:200]}")
                else:
                    jvm_desc_re = re.compile(r"L[A-Za-z0-9_/$]+;")
                    for line in out.splitlines():
                        stripped = line.strip()
                        # Cross-check all JVM class/type descriptors (Class descriptor, Superclass,
                        # Interfaces, field/method/local types) plus source_file_idx filenames,
                        # without false-positiving on local-variable or field identifier names
                        # (e.g. `reg=5 tajweedRules Ljava/util/List;` or `name : 'homeSections'`).
                        if stripped.startswith("source_file_idx"):
                            if forbidden_re.search(stripped):
                                dexdump_hits.append(f"{info.filename}: {stripped}")
                            continue
                        for desc_m in jvm_desc_re.finditer(stripped):
                            if forbidden_re.search(desc_m.group(0)):
                                dexdump_hits.append(f"{info.filename}: {stripped}")
                                break

    _check_packaged_okhttp_version(rec, label, okhttp_user_agents)

    if not py_hits:
        rec.pass_(f"{label}: DEX class/type scan CLEAN across {len(dex_entries)} DEX file(s)")
    else:
        rec.fail(f"{label}: forbidden DEX class/type reference(s) detected", py_hits)

    if not dex_str_hits:
        rec.pass_(f"{label}: DEX string pool forensic scan CLEAN across {len(dex_entries)} DEX file(s)")
    else:
        rec.fail(f"{label}: forbidden string literal(s) detected in DEX string pool", dex_str_hits)

    if dexdump_bin is not None:
        if not dexdump_hits:
            rec.pass_(f"{label}: dexdump -f cross-check CLEAN across {len(dex_entries)} DEX file(s)")
        else:
            rec.fail(f"{label}: dexdump -f detected forbidden class(es)", dexdump_hits)
    elif not require_sdk_tools:
        rec.info(f"{label}: dexdump not installed on host; pure-Python DEX parser scanned 100% of class_defs, type_ids & string_ids")

    if verify_r8_survival:
        required_surviving = (
            list(REQUIRED_GLANCE_WIDGET_RECEIVERS)
            + list(REQUIRED_WIDGET_CONFIG_ACTIVITIES)
            + list(REQUIRED_WIDGET_INFRA_RECEIVERS)
            + list(REQUIRED_GLANCE_ACTION_CALLBACKS)
            + list(REQUIRED_WORKMANAGER_WORKERS)
            + [
                WIDGET_COMMAND_ACTIVITY,
                CAR_ARTWORK_PROVIDER,
                BAYAAN_MEDIA_SERVICE,
                BAYAAN_APPLICATION,
                MAIN_ACTIVITY,
                BAYAAN_ENGINE_CLASS,
            ]
        )
        missing_in_dex = [
            fqcn for fqcn in required_surviving if ("L" + fqcn.replace(".", "/") + ";") not in all_class_defs
        ]
        if not missing_in_dex:
            rec.pass_(
                f"{label}: R8 survival verified for all {len(required_surviving)} critical classes "
                "(12 Glance receivers, 5 configs, CarArtworkProvider, BayaanMediaService, BayaanEngine)"
            )
        else:
            rec.fail(f"{label}: critical manifest/engine class(es) missing from compiled DEX", missing_in_dex)

    return dex_sizes


def _check_packaged_okhttp_version(rec: AuditRecorder, label: str, user_agents: set[str]) -> None:
    """OkHttp ships no version file, but its default user agent `okhttp/<version>` is in the DEX."""
    if not user_agents:
        rec.fail(
            f"{label}: no `okhttp/<version>` constant in the DEX string pool, "
            "so the packaged OkHttp version cannot be verified"
        )
        return
    too_old = sorted(
        agent
        for agent in user_agents
        if (parse_semver(agent.removeprefix("okhttp/")) or (0, 0, 0)) < MIN_OKHTTP_VERSION
    )
    if too_old:
        rec.fail(f"{label}: packaged OkHttp violates the >= 4.12.1 floor", too_old)
    else:
        rec.pass_(f"{label}: packaged OkHttp is {', '.join(sorted(user_agents))} (>= 4.12.1)")


def audit_release_apk(
    rec: AuditRecorder,
    apk_path: Path,
    *,
    allow_recitation: bool,
    require_sdk_tools: bool,
    skip_bundled_assets: bool,
) -> None:
    label = f"APK({apk_path.name})"
    rec.section(f"[5/6] Auditing compiled Release APK: {apk_path}")

    if not apk_path.is_file() or apk_path.stat().st_size == 0:
        rec.fail(f"{label}: Release APK missing or empty: {apk_path}")
        return

    zipalign_bin = find_sdk_tool("zipalign")
    aapt2_bin = find_sdk_tool("aapt2")
    dexdump_bin = find_sdk_tool("dexdump")
    readelf_bin = find_readelf_tool()

    if zipalign_bin is not None:
        rc, out, err = run_tool([zipalign_bin, "-c", "-P", "16", "4", str(apk_path)])
        if rc == 0:
            rec.pass_(f"{label}: zipalign -c -P 16 4 PASS")
        else:
            rec.fail(f"{label}: zipalign -c -P 16 4 FAILED (rc={rc})", [l for l in (out + "\n" + err).splitlines() if l.strip()][:20])
    elif require_sdk_tools:
        rec.fail(f"{label}: zipalign not found on PATH / ANDROID_SDK_ROOT (--require-sdk-tools)")
    else:
        rec.info(f"{label}: zipalign not installed on host; running pure-Python 16 KB local-header offset check")

    ok_offsets, offset_errors = inspect_apk_zip_16kb_offsets(apk_path)
    if ok_offsets and not offset_errors:
        rec.pass_(f"{label}: all {len(ok_offsets)} APK lib/*/*.so entries stored uncompressed at exact 16 KB (0x4000) offsets")
    else:
        rec.fail(f"{label}: APK uncompressed 16 KB .so zip alignment check failed", offset_errors or ["Zero lib/*/*.so entries found in APK"])

    try:
        zf = zipfile.ZipFile(apk_path, "r")
    except zipfile.BadZipFile as exc:
        rec.fail(f"{label}: corrupt ZIP/APK archive: {exc}")
        return

    with zf:
        bad_entries = [name for name in sorted(zf.namelist()) if FORBIDDEN_ARCHIVE_ENTRY_RE.search(name)]
        if not bad_entries:
            rec.pass_(f"{label}: ZERO index.android.bundle / .jsbundle / .hbc / .hermes / expo-* / node_modules / widget_ayat.json / .js entries")
        else:
            rec.fail(f"{label}: forbidden RN/Expo/JS/legacy archive entry(ies) found", bad_entries)

        so_sizes = _audit_native_libs_in_zip(
            rec, zf, label, "lib/", allow_recitation=allow_recitation, readelf_bin=readelf_bin, require_sdk_tools=require_sdk_tools
        )

        if aapt2_bin is not None:
            rc_b, badging, err_b = run_tool([aapt2_bin, "dump", "badging", str(apk_path)])
            if rc_b != 0 or not badging.strip():
                rec.fail(f"{label}: aapt2 dump badging failed (rc={rc_b}): {err_b.strip()}")
            else:
                b_errors: list[str] = []
                if not re.search(r"package: name='com\.bayaan\.app'", badging):
                    b_errors.append("applicationId is NOT com.bayaan.app")
                if not re.search(r"(?:sdkVersion|minSdkVersion):'24'", badging):
                    b_errors.append("minSdk is NOT 24")
                if not re.search(r"targetSdkVersion:'36'", badging):
                    b_errors.append("targetSdk is NOT 36")
                m_vc = re.search(r"versionCode='(\d+)'", badging)
                vc = int(m_vc.group(1)) if m_vc else 0
                if vc < MIN_VERSION_CODE:
                    b_errors.append(f"versionCode={vc} must be >= {MIN_VERSION_CODE}")
                if "application-debuggable" in badging:
                    b_errors.append("application-debuggable present in Release APK!")
                if not b_errors:
                    rec.pass_(f"{label}: aapt2 badging verified (com.bayaan.app, minSdk=24, targetSdk=36, versionCode={vc}, non-debuggable)")
                else:
                    rec.fail(f"{label}: aapt2 badging identity failure", b_errors)

            rc_p, perms, err_p = run_tool([aapt2_bin, "dump", "permissions", str(apk_path)])
            if rc_p != 0 or not perms.strip():
                rec.fail(f"{label}: aapt2 dump permissions failed (rc={rc_p}): {err_p.strip()}")
            else:
                forb_perm_re = (
                    r"SYSTEM_ALERT_WINDOW|SCHEDULE_EXACT_ALARM|USE_EXACT_ALARM"
                    if allow_recitation
                    else r"SYSTEM_ALERT_WINDOW|SCHEDULE_EXACT_ALARM|USE_EXACT_ALARM|RECORD_AUDIO"
                )
                perm_hits = [ln.strip() for ln in perms.splitlines() if re.search(forb_perm_re, ln)]
                if "android.permission.INTERNET" not in perms:
                    rec.fail(f"{label}: aapt2 permissions missing android.permission.INTERNET")
                elif perm_hits:
                    rec.fail(f"{label}: aapt2 permissions contains forbidden permission(s)", perm_hits)
                else:
                    rec.pass_(f"{label}: aapt2 permissions verified (zero forbidden permissions)")

            rc_x, xmltree, err_x = run_tool([aapt2_bin, "dump", "xmltree", str(apk_path), "--file", "AndroidManifest.xml"])
            if rc_x != 0 or not xmltree.strip():
                rec.fail(f"{label}: aapt2 dump xmltree failed (rc={rc_x}): {err_x.strip()}")
            else:
                verify_manifest_info(
                    rec, parse_aapt2_xmltree(xmltree), f"{label}[aapt2-xmltree]", is_compiled=True, allow_recitation=allow_recitation
                )
        else:
            if require_sdk_tools:
                rec.fail(f"{label}: aapt2 not found on PATH / ANDROID_SDK_ROOT (--require-sdk-tools)")
            else:
                rec.info(f"{label}: aapt2 not installed on host; verifying compiled AndroidManifest.xml via pure-Python AXML parser")
            if "AndroidManifest.xml" not in zf.namelist():
                rec.fail(f"{label}: AndroidManifest.xml missing from APK")
            else:
                try:
                    verify_manifest_info(
                        rec, parse_apk_axml_manifest(zf.read("AndroidManifest.xml")), f"{label}[axml]", is_compiled=True, allow_recitation=allow_recitation
                    )
                except Exception as exc:
                    rec.fail(f"{label}: pure-Python AXML manifest parsing failed: {exc}")

        if not skip_bundled_assets:
            _audit_bundled_licenses_in_zip(rec, zf, label, prefix="")
        else:
            rec.info(f"{label}: skipped bundled legal licenses check (--skip-bundled-assets)")

        dex_sizes = _audit_dex_in_zip(
            rec, zf, label, re.compile(r"^classes\d*\.dex$"), allow_recitation=allow_recitation, verify_r8_survival=True, dexdump_bin=dexdump_bin, require_sdk_tools=require_sdk_tools
        )

        apk_bytes = apk_path.stat().st_size
        rec.telemetry.setdefault("apks", {})[str(apk_path)] = {
            "total_bytes": apk_bytes,
            "native_libs_by_abi": so_sizes,
            "dex_bytes": dex_sizes,
        }
        rec.info(
            f"{label}: size={apk_bytes / (1024 * 1024):.2f} MiB, dex_files={len(dex_sizes)} ({sum(dex_sizes.values()) / (1024 * 1024):.2f} MiB)"
        )


def audit_release_aab(
    rec: AuditRecorder,
    aab_path: Path,
    *,
    allow_recitation: bool,
    require_sdk_tools: bool,
    skip_bundled_assets: bool,
) -> None:
    label = f"AAB({aab_path.name})"
    rec.section(f"[6/6] Auditing compiled Play Store Release AAB: {aab_path}")

    if not aab_path.is_file() or aab_path.stat().st_size == 0:
        rec.fail(f"{label}: Release AAB missing or empty: {aab_path}")
        return

    dexdump_bin = find_sdk_tool("dexdump")
    readelf_bin = find_readelf_tool()

    try:
        zf = zipfile.ZipFile(aab_path, "r")
    except zipfile.BadZipFile as exc:
        rec.fail(f"{label}: corrupt ZIP/AAB archive: {exc}")
        return

    with zf:
        bad_entries = [name for name in sorted(zf.namelist()) if FORBIDDEN_ARCHIVE_ENTRY_RE.search(name)]
        if not bad_entries:
            rec.pass_(f"{label}: ZERO index.android.bundle / .jsbundle / .hbc / .hermes / expo-* / node_modules / widget_ayat.json / .js entries")
        else:
            rec.fail(f"{label}: forbidden RN/Expo/JS/legacy archive entry(ies) found", bad_entries)

        so_sizes = _audit_native_libs_in_zip(
            rec, zf, label, "base/lib/", allow_recitation=allow_recitation, readelf_bin=readelf_bin, require_sdk_tools=require_sdk_tools
        )

        manifest_entry = "base/manifest/AndroidManifest.xml"
        if manifest_entry not in zf.namelist():
            rec.fail(f"{label}: missing {manifest_entry} inside AAB")
        else:
            try:
                verify_manifest_info(
                    rec, parse_aab_proto_manifest(zf.read(manifest_entry)), f"{label}[proto-manifest]", is_compiled=True, allow_recitation=allow_recitation
                )
            except Exception as exc:
                rec.fail(f"{label}: failed to decode protobuf {manifest_entry}: {exc}")

        if not skip_bundled_assets:
            _audit_bundled_licenses_in_zip(rec, zf, label, prefix="base/")
        else:
            rec.info(f"{label}: skipped bundled legal licenses check (--skip-bundled-assets)")

        dex_sizes = _audit_dex_in_zip(
            rec, zf, label, re.compile(r"^base/dex/classes\d*\.dex$"), allow_recitation=allow_recitation, verify_r8_survival=True, dexdump_bin=dexdump_bin, require_sdk_tools=require_sdk_tools
        )

        aab_bytes = aab_path.stat().st_size
        rec.telemetry.setdefault("aabs", {})[str(aab_path)] = {
            "total_bytes": aab_bytes,
            "native_libs_by_abi": so_sizes,
            "dex_bytes": dex_sizes,
        }
        rec.info(
            f"{label}: size={aab_bytes / (1024 * 1024):.2f} MiB, dex_files={len(dex_sizes)} ({sum(dex_sizes.values()) / (1024 * 1024):.2f} MiB)"
        )


def audit_debug_apk_dex(rec: AuditRecorder, debug_apk: Path, *, allow_recitation: bool, require_sdk_tools: bool) -> None:
    label = f"DebugAPK({debug_apk.name})"
    if not debug_apk.is_file() or debug_apk.stat().st_size == 0:
        rec.fail(f"{label}: Debug APK missing or empty: {debug_apk}")
        return
    dexdump_bin = find_sdk_tool("dexdump")
    with zipfile.ZipFile(debug_apk, "r") as zf:
        _audit_dex_in_zip(
            rec, zf, label, re.compile(r"^classes\d*\.dex$"), allow_recitation=allow_recitation, verify_r8_survival=False, dexdump_bin=dexdump_bin, require_sdk_tools=require_sdk_tools
        )


def audit_r8_mapping(rec: AuditRecorder, mapping_path: Path, *, allow_recitation: bool) -> None:
    label = f"R8Mapping({mapping_path.name})"
    if not mapping_path.is_file() or mapping_path.stat().st_size == 0:
        rec.fail(f"{label}: Release R8 mapping.txt missing or empty: {mapping_path}")
        return
    forbidden_re = build_forbidden_mapping_regex(allow_recitation)
    hits: list[str] = []
    class_count = 0
    with mapping_path.open("r", encoding="utf-8", errors="replace") as fh:
        for lineno, line in enumerate(fh, 1):
            if not line or line[0].isspace() or line.startswith("#"):
                continue
            if " -> " in line and line.rstrip().endswith(":"):
                class_count += 1
                orig = line.split(" -> ", 1)[0].strip()
                if forbidden_re.search(orig):
                    hits.append(f"line {lineno}: {orig}")
    if class_count == 0:
        rec.fail(f"{label}: R8 mapping.txt contains zero class mappings")
    elif not hits:
        rec.pass_(f"{label}: R8 pre-obfuscation symbol audit CLEAN ({class_count} classes scanned)")
    else:
        rec.fail(f"{label}: forbidden pre-obfuscation class(es) found in R8 mapping.txt", hits)
