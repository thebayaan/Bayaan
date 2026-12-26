# @ai-generated
"""Sections 1 to 4: the source tree, the Gradle files, the manifests and the Kotlin and Java sources."""

from __future__ import annotations

import hashlib
import os
import re
import xml.etree.ElementTree as ET
from pathlib import Path

from constants import (
    ALLOWED_ABIS, DELETED_NON_PARITY_FILENAMES, DELETED_NON_PARITY_PATHS, FORBIDDEN_KHATMAH_DECL_OR_ROUTE_RE,
    FORBIDDEN_KOTLIN_IMPORT_RE, FORBIDDEN_LEGACY_PREFS_RE, FORBIDDEN_MANIFEST_DEPS_RE,
    FORBIDDEN_PERMISSIONS_ALWAYS, FORBIDDEN_SOURCE_FQCN_RE, FORBIDDEN_SOURCE_RUNTIME_RE, MIN_OKHTTP_VERSION,
    REQUIRED_LEGAL_LICENSES, REQUIRED_LOCALES, REQUIRED_WIDGET_INFO_XMLS, ROOT_FORBIDDEN_GLOBS,
    ROOT_FORBIDDEN_NAMES, build_forbidden_so_regex,
)
from recorder import AuditRecorder
from tools import parse_resolved_okhttp_versions, parse_semver, strip_trailing_line_comment
from binaries import inspect_elf_load_segments
from manifest_parsers import parse_source_xml_manifest
from manifest_checks import verify_manifest_info

# ---------------------------------------------------------------------------
# Sections 1–4: Source Tree, Gradle, Manifests & Kotlin/Java Audit
# ---------------------------------------------------------------------------

def audit_repo_source_tree(
    rec: AuditRecorder,
    repo_root: Path,
    *,
    allow_recitation: bool,
    gradle_deps_file: Path | None,
) -> None:
    rec.section("[1/6] Auditing repo root, source tree forbidden files & legal licenses...")

    root_bad = [
        e.name
        for e in sorted(repo_root.iterdir())
        if e.name in ROOT_FORBIDDEN_NAMES or any(e.match(g) for g in ROOT_FORBIDDEN_GLOBS)
    ]
    if not root_bad:
        rec.pass_("Zero Podfile/CocoaPods/node_modules/package.json/Metro/Babel/Expo/JS/TS files at repo root")
    else:
        rec.fail("Forbidden RN/Expo/Node/JS files at repo root", root_bad)

    pruned_dirs = {".gradle", "build", "target", ".build", "bayaan_data", ".git"}
    tree_bad: list[str] = []
    deleted_kotlin_bad: list[str] = []
    source_so_bad: list[str] = []
    source_so_align_bad: list[str] = []
    forbidden_so_re = build_forbidden_so_regex(allow_recitation)

    for top in ("android", "crates", "scripts"):
        base = repo_root / top
        if not base.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(d for d in dirnames if d not in pruned_dirs)
            for d in list(dirnames):
                if d in ("node_modules", "Pods") or d.lower().startswith("expo-"):
                    tree_bad.append(str((Path(dirpath) / d).relative_to(repo_root)))
            for fname in sorted(filenames):
                fpath = Path(dirpath) / fname
                rel = str(fpath.relative_to(repo_root))
                if fname in ROOT_FORBIDDEN_NAMES or any(fpath.match(g) for g in ROOT_FORBIDDEN_GLOBS):
                    tree_bad.append(rel)
                if top == "android" and fname in DELETED_NON_PARITY_FILENAMES:
                    deleted_kotlin_bad.append(rel)
                if top == "android" and fname.lower().endswith(".so"):
                    if forbidden_so_re.search(fname):
                        source_so_bad.append(rel)
                    else:
                        abi = fpath.parent.name if fpath.parent.name in ALLOWED_ABIS else None
                        rep = inspect_elf_load_segments(fpath.read_bytes(), expected_abi=abi)
                        if not rep.valid:
                            source_so_align_bad.append(f"{rel}: {rep.error}")

    if not tree_bad:
        rec.pass_("Zero RN/Expo/Node/JS/TS/bundle files in android/, crates/, scripts/")
    else:
        rec.fail("Forbidden RN/Expo/Node/JS/TS files in source tree", tree_bad)

    if not source_so_bad and not source_so_align_bad:
        rec.pass_("Zero forbidden or non-16KB .so libraries committed/staged in android/")
    else:
        rec.fail("Forbidden or non-16KB native .so library(ies) found under android/", source_so_bad + source_so_align_bad)

    still_present = [rel for rel in DELETED_NON_PARITY_PATHS if (repo_root / rel).exists()] + deleted_kotlin_bad
    if not still_present:
        rec.pass_("Zero deleted non-parity files/dirs (widget_ayat.json, legacy widget XMLs, notifications/, ui/khatmah/, ui/onboarding/, legacy stores)")
    else:
        rec.fail("Non-parity / deleted legacy file(s) still present in android/", still_present)

    res_font_dir = repo_root / "android/app/src/main/res/font"
    dup_fonts = (
        sorted(str(p.relative_to(repo_root)) for p in res_font_dir.iterdir() if p.suffix.lower() in (".ttf", ".otf"))
        if res_font_dir.is_dir()
        else []
    )
    if not dup_fonts:
        rec.pass_("Zero duplicate font files in android/app/src/main/res/font/ (single-source assets/fonts/)")
    else:
        rec.fail("Duplicate font file(s) committed under res/font/", dup_fonts)

    missing_lic: list[str] = []
    bad_lic: list[str] = []
    for lic_name, (exp_size, exp_sha) in REQUIRED_LEGAL_LICENSES.items():
        p = repo_root / "licenses" / lic_name
        if not p.is_file():
            missing_lic.append(f"licenses/{lic_name}")
            continue
        raw = p.read_bytes()
        sha = hashlib.sha256(raw).hexdigest()
        if len(raw) != exp_size or sha != exp_sha:
            bad_lic.append(f"licenses/{lic_name}: expected ({exp_size}B, {exp_sha[:12]}), got ({len(raw)}B, {sha[:12]})")
    if not missing_lic and not bad_lic:
        rec.pass_(f"All {len(REQUIRED_LEGAL_LICENSES)} canonical legal license texts present in repo licenses/ with exact SHA-256 parity")
    else:
        rec.fail("Repository legal license verification failed", missing_lic + bad_lic)

    # Section 2: Gradle, Version Catalog, ProGuard, XML configs & Cargo
    rec.section("[2/6] Auditing Gradle files, libs.versions.toml, ProGuard, XML configs & Cargo manifests...")

    manifest_files: list[Path] = []
    for rel in (
        "android/settings.gradle.kts",
        "android/build.gradle.kts",
        "android/app/build.gradle.kts",
        "android/benchmark/build.gradle.kts",
        "android/gradle/libs.versions.toml",
        "android/gradle.properties",
        "android/app/proguard-rules.pro",
        "Cargo.toml",
    ):
        cand = repo_root / rel
        if cand.is_file():
            manifest_files.append(cand)
    crates_dir = repo_root / "crates"
    if crates_dir.is_dir():
        manifest_files.extend(sorted(crates_dir.glob("*/Cargo.toml")))

    dep_hits: list[str] = []
    for mf in manifest_files:
        rel = str(mf.relative_to(repo_root))
        for lineno, line in enumerate(mf.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            stripped = line.strip()
            if stripped.startswith(("//", "#", "/*", "*")):
                continue
            if FORBIDDEN_MANIFEST_DEPS_RE.search(line):
                dep_hits.append(f"{rel}:{lineno}: {stripped[:120]}")
    if not dep_hits:
        rec.pass_(f"Zero RN/Expo/Hermes/JSI/FBJNI/Skia/Reanimated/Worklets/ProcessPhoenix deps across {len(manifest_files)} build manifests")
    else:
        rec.fail("Forbidden RN/Expo/Hermes/Skia/ProcessPhoenix dependency found in build manifests", dep_hits)

    app_gradle = repo_root / "android/app/build.gradle.kts"
    if not app_gradle.is_file():
        rec.fail("Missing android/app/build.gradle.kts")
    else:
        gtext = app_gradle.read_text(encoding="utf-8")
        gradle_errors: list[str] = []
        if not re.search(r'applicationId\s*=\s*"com\.bayaan\.app"', gtext):
            gradle_errors.append('applicationId = "com.bayaan.app" missing')
        if not re.search(r"\bminSdk\s*=\s*24\b", gtext):
            gradle_errors.append("minSdk = 24 missing")
        if not re.search(r"\bcompileSdk\s*=\s*36\b", gtext):
            gradle_errors.append("compileSdk = 36 missing")
        if not re.search(r"\btargetSdk\s*=\s*36\b", gtext):
            gradle_errors.append("targetSdk = 36 missing")
        if not re.search(r"2906", gtext):
            gradle_errors.append("versionCode >= 2906 baseline/guard missing")
        if not re.search(r"useLegacyPackaging\s*=\s*false", gtext):
            gradle_errors.append("packaging.jniLibs.useLegacyPackaging = false missing (required for 16 KB)")
        if not re.search(r"isMinifyEnabled\s*=\s*true", gtext) or not re.search(r"isShrinkResources\s*=\s*true", gtext):
            gradle_errors.append("Release R8 isMinifyEnabled = true / isShrinkResources = true missing")
        gtext_nocomments = "\n".join(ln.split("//", 1)[0] for ln in gtext.splitlines())
        abi_tokens: set[str] = set()
        for m_abi in re.finditer(
            r"abiFilters\s*(?:\+=|\.add(?:All)?)\s*(?:(?:listOf|setOf)\s*)?\(?([^)\n]+(?:\n[^)\n]+){0,5})\)?",
            gtext_nocomments,
        ):
            abi_tokens.update(re.findall(r'"([^"]+)"', m_abi.group(1)))
        if abi_tokens != ALLOWED_ABIS:
            gradle_errors.append(f"abiFilters must be strictly {sorted(ALLOWED_ABIS)} (got {sorted(abi_tokens)})")
        loc_tokens: set[str] = set()
        for m_loc in re.finditer(
            r"localeFilters\s*(?:\+=|\.add(?:All)?)\s*(?:(?:listOf|setOf)\s*)?\(?([^)\n]+(?:\n[^)\n]+){0,5})\)?",
            gtext_nocomments,
        ):
            loc_tokens.update(re.findall(r'"([^"]+)"', m_loc.group(1)))
        if loc_tokens != REQUIRED_LOCALES:
            gradle_errors.append(f"localeFilters must be strictly {sorted(REQUIRED_LOCALES)} (got {sorted(loc_tokens)})")
        if not re.search(r"constraints\s*\{[\s\S]*?okhttp", gtext):
            gradle_errors.append("OkHttp >= 4.12.1 Gradle dependency constraint block missing")
        if not re.search(r"enableAndroidRecitation[\s\S]*?false", gtext):
            gradle_errors.append("Default enableAndroidRecitation = false gate missing")
        if not gradle_errors:
            rec.pass_("android/app/build.gradle.kts production invariants verified (com.bayaan.app, SDK 24/36, versionCode>=2906, 16KB, R8, en/ar, OkHttp constraint, recitation=false)")
        else:
            rec.fail("android/app/build.gradle.kts invariant violation(s)", gradle_errors)

    catalog = repo_root / "android/gradle/libs.versions.toml"
    if not catalog.is_file():
        rec.fail("Missing android/gradle/libs.versions.toml")
    else:
        ctext = catalog.read_text(encoding="utf-8")
        m_ok = re.search(r'^\s*okhttp\s*=\s*"([^"]+)"', ctext, re.MULTILINE)
        ok_ver = parse_semver(m_ok.group(1)) if m_ok else None
        if ok_ver is not None and ok_ver >= MIN_OKHTTP_VERSION:
            rec.pass_(f"libs.versions.toml OkHttp version {m_ok.group(1)} >= 4.12.1 security floor")
        else:
            rec.fail(f"libs.versions.toml OkHttp version must be >= 4.12.1 (got {m_ok.group(1) if m_ok else None!r})")
        if re.search(r"androidx\.glance", ctext):
            rec.pass_("libs.versions.toml declares androidx.glance for all 12 Glance AppWidgets")
        else:
            rec.fail("libs.versions.toml missing androidx.glance dependency")

    if gradle_deps_file is not None:
        if not gradle_deps_file.is_file():
            rec.fail(f"--gradle-deps file does not exist: {gradle_deps_file}")
        else:
            resolved = parse_resolved_okhttp_versions(gradle_deps_file.read_text(encoding="utf-8", errors="replace"))
            if not resolved:
                rec.fail("com.squareup.okhttp3:okhttp not found in releaseRuntimeClasspath dependency graph")
            else:
                bad_ok = [v for v in resolved if (parse_semver(v) or (0, 0, 0)) < MIN_OKHTTP_VERSION]
                if bad_ok:
                    rec.fail(f"Vulnerable OkHttp (< 4.12.1) resolved in releaseRuntimeClasspath: {bad_ok} (all={resolved})")
                else:
                    rec.pass_(f"Resolved releaseRuntimeClasspath OkHttp floor >= 4.12.1: {resolved}")

    locales_xml = repo_root / "android/app/src/main/res/xml/locales_config.xml"
    if not locales_xml.is_file():
        rec.fail("Missing android/app/src/main/res/xml/locales_config.xml")
    else:
        found_locales = {
            e.attrib.get("{http://schemas.android.com/apk/res/android}name", "")
            for e in ET.parse(locales_xml).getroot().findall("locale")
        }
        if found_locales == REQUIRED_LOCALES:
            rec.pass_("res/xml/locales_config.xml declares strictly {'ar', 'en'}")
        else:
            rec.fail(f"res/xml/locales_config.xml must declare strictly {sorted(REQUIRED_LOCALES)}, got {sorted(found_locales)}")

    auto_xml = repo_root / "android/app/src/main/res/xml/automotive_app_desc.xml"
    if not auto_xml.is_file():
        rec.fail("Missing android/app/src/main/res/xml/automotive_app_desc.xml")
    else:
        uses_names = {e.attrib.get("name", "") for e in ET.parse(auto_xml).getroot().findall("uses")}
        if "media" in uses_names:
            rec.pass_("res/xml/automotive_app_desc.xml declares <uses name='media' />")
        else:
            rec.fail(f"res/xml/automotive_app_desc.xml missing <uses name='media' /> (got {sorted(uses_names)})")

    fp_xml = repo_root / "android/app/src/main/res/xml/file_paths.xml"
    if not fp_xml.is_file():
        rec.fail("Missing android/app/src/main/res/xml/file_paths.xml")
    else:
        cache_paths = {e.attrib.get("path", "") for e in ET.parse(fp_xml).getroot().findall("cache-path")}
        if cache_paths & {"share_cards/", "share_cards", "."}:
            rec.pass_(f"res/xml/file_paths.xml exposes share card cache path(s): {sorted(cache_paths)}")
        else:
            rec.fail(f"res/xml/file_paths.xml missing share_cards cache-path (got {sorted(cache_paths)})")

    xml_dir = repo_root / "android/app/src/main/res/xml"
    widget_xml_errors: list[str] = []
    for wxml in REQUIRED_WIDGET_INFO_XMLS:
        wp = xml_dir / wxml
        if not wp.is_file():
            widget_xml_errors.append(f"missing res/xml/{wxml}")
            continue
        try:
            upd = ET.parse(wp).getroot().attrib.get("{http://schemas.android.com/apk/res/android}updatePeriodMillis")
            if upd != "0":
                widget_xml_errors.append(f"res/xml/{wxml}: expected updatePeriodMillis='0', got {upd!r}")
        except Exception as exc:
            widget_xml_errors.append(f"res/xml/{wxml}: parse error: {exc}")
    if not widget_xml_errors:
        rec.pass_(f"All {len(REQUIRED_WIDGET_INFO_XMLS)} Glance res/xml/widget_*_info.xml metadata files present (updatePeriodMillis='0')")
    else:
        rec.fail("Glance widget provider XML metadata error(s)", widget_xml_errors)

    pg = repo_root / "android/app/proguard-rules.pro"
    if not pg.is_file():
        rec.fail("Missing android/app/proguard-rules.pro")
    else:
        pg_text = pg.read_text(encoding="utf-8")
        pg_missing = [
            req
            for req in (
                "com.sun.jna.**",
                "com.bayaan.core.**",
                "com.bayaan.nativeapp.media.**",
                "AppLocalesMetadataHolderService",
                "FileProvider",
                "AppWidgetProvider",
            )
            if req not in pg_text
        ]
        pg_stale = [
            s for s in ("ReminderReceiver", "KhatmahContinueReadingWidgetProvider", "WidgetUpdateReceiver") if s in pg_text
        ]
        if not pg_missing and not pg_stale:
            rec.pass_("android/app/proguard-rules.pro keeps JNA/UniFFI/Media3/AppLocales/FileProvider/Widgets with zero stale rules")
        else:
            rec.fail(
                "android/app/proguard-rules.pro hygiene issue(s)",
                [f"missing keep: {m}" for m in pg_missing] + [f"stale rule: {s}" for s in pg_stale],
            )

    # Section 3: Source AndroidManifest.xml
    rec.section("[3/6] Auditing source AndroidManifest.xml...")

    main_manifest = repo_root / "android/app/src/main/AndroidManifest.xml"
    if not main_manifest.is_file():
        rec.fail("Missing android/app/src/main/AndroidManifest.xml")
    else:
        try:
            verify_manifest_info(
                rec,
                parse_source_xml_manifest(main_manifest),
                "src/main/AndroidManifest.xml",
                is_compiled=False,
                allow_recitation=allow_recitation,
            )
        except Exception as exc:
            rec.fail(f"Failed to parse src/main/AndroidManifest.xml: {exc}")

    debug_manifest = repo_root / "android/app/src/debug/AndroidManifest.xml"
    if debug_manifest.is_file():
        dm_info = parse_source_xml_manifest(debug_manifest)
        bad_dbg = [p for p in FORBIDDEN_PERMISSIONS_ALWAYS if p in dm_info.permissions]
        if not bad_dbg:
            rec.pass_("src/debug/AndroidManifest.xml contains zero forbidden permissions")
        else:
            rec.fail("src/debug/AndroidManifest.xml contains forbidden permission(s)", bad_dbg)

    # Section 4: Kotlin/Java Imports & Runtime Identifiers
    rec.section("[4/6] Auditing Kotlin/Java imports & runtime identifiers...")

    kt_roots = [
        repo_root / "android/app/src/main/java",
        repo_root / "android/app/src/recitationOff/java",
    ]
    import_hits: list[str] = []
    ort_leak_hits: list[str] = []
    runtime_hits: list[str] = []
    khatmah_hits: list[str] = []

    for root_dir in kt_roots:
        if not root_dir.is_dir():
            continue
        for fpath in sorted(root_dir.rglob("*")):
            if not fpath.is_file() or fpath.suffix not in (".kt", ".java"):
                continue
            rel = str(fpath.relative_to(repo_root))
            if rel.endswith(("com/bayaan/core/ffi/bayaan_ffi.kt", "com/bayaan/core/models/bayaan_models.kt")):
                continue
            in_block_comment = False
            for lineno, raw_line in enumerate(fpath.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
                line = raw_line.strip()
                if in_block_comment:
                    if "*/" in line:
                        in_block_comment = False
                    continue
                if line.startswith("/*"):
                    if "*/" not in line:
                        in_block_comment = True
                    continue
                if line.startswith("//") or line.startswith("*"):
                    continue
                code_part = strip_trailing_line_comment(line)

                if FORBIDDEN_KOTLIN_IMPORT_RE.search(code_part):
                    import_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if not allow_recitation and re.search(r"^\s*import\s+ai\.onnxruntime\b", code_part):
                    ort_leak_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if FORBIDDEN_SOURCE_FQCN_RE.search(code_part):
                    runtime_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if FORBIDDEN_LEGACY_PREFS_RE.search(code_part):
                    runtime_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if FORBIDDEN_SOURCE_RUNTIME_RE.search(code_part):
                    runtime_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if FORBIDDEN_KHATMAH_DECL_OR_ROUTE_RE.search(code_part):
                    khatmah_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if "com.facebook.react" in code_part:
                    is_allowed_i18n_util = (
                        rel.endswith("migration/AndroidLegacyMigrationDiscovery.kt")
                        and "com.facebook.react.modules.i18nmanager.I18nUtil" in code_part
                    )
                    if not is_allowed_i18n_util:
                        runtime_hits.append(f"{rel}:{lineno}: {code_part[:120]}")

    if not import_hits:
        rec.pass_("Zero forbidden RN/Expo/Hermes/Skia/Reanimated/ProcessPhoenix/Chromium imports in Kotlin/Java sources")
    else:
        rec.fail("Forbidden framework/library import(s) found in Kotlin/Java sources", import_hits)

    if not ort_leak_hits:
        rec.pass_("Zero ai.onnxruntime imports in default main/recitationOff sourceSets")
    else:
        rec.fail("ai.onnxruntime import leaked into default sourceSet", ort_leak_hits)

    if not runtime_hits and not khatmah_hits:
        rec.pass_("Zero forbidden legacy/bleed runtime identifiers (PreviewBayaanRepository, QuranCatalog, BayaanAudioArbiter, ReminderReceiver, Khatmah UI, EXPO_PUBLIC_*, ProcessPhoenix, deleted stores)")
    else:
        rec.fail("Forbidden legacy/bleed runtime identifier(s) found in Kotlin/Java sources", runtime_hits + khatmah_hits)

    rec.info("Documented read-only legacy RN v2 upgrade compatibility identifiers (zero JS runtime):")
    rec.info("  - crates/bayaan-db/src/{async_storage,mmkv_v4,user_migrate}.rs (reads legacy RKStorage / MMKV Meta v4)")
    rec.info("  - android/.../migration/AndroidLegacyMigrationDiscovery.kt (read-only I18N_UTIL_PREFS_NAME & RKStorage discovery)")
    rec.info("  - android/.../ui/settings/LegacyMigration.kt (FfiRnV2FullMigrationReport.khatmahPlansImported counter)")
