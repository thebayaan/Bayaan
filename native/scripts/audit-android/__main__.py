# @ai-generated
"""Runs the audit: reads the arguments that the shell script passes on and prints the result."""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path

from recorder import AuditRecorder
from source_tree import audit_repo_source_tree
from packages import audit_debug_apk_dex, audit_r8_mapping, audit_release_aab, audit_release_apk


def main(argv: list[str]) -> int:
    p = argparse.ArgumentParser(prog="-", add_help=False)
    p.add_argument("--repo", type=Path, required=True)
    p.add_argument("--apk", type=Path, action="append", default=[])
    p.add_argument("--aab", type=Path, action="append", default=[])
    p.add_argument("--debug-apk", type=Path, default=None)
    p.add_argument("--mapping", type=Path, default=None)
    p.add_argument("--gradle-deps", type=Path, default=None)
    p.add_argument("--allow-recitation", action="store_true")
    p.add_argument("--require-sdk-tools", action="store_true")
    p.add_argument("--allow-pure-python-fallback", action="store_true")
    p.add_argument("--skip-bundled-assets", action="store_true")
    p.add_argument("--json-out", type=Path, default=None)
    args = p.parse_args(argv)

    require_sdk_tools = args.require_sdk_tools or (
        not args.allow_pure_python_fallback
        and (
            sys.platform.startswith("linux")
            or bool(os.environ.get("ANDROID_SDK_ROOT"))
            or bool(os.environ.get("ANDROID_HOME"))
        )
    )

    rec = AuditRecorder()
    print("============================================================================")
    print(" Bayaan Native Android — Zero-RN / Zero-Expo / 16 KB ELF Certification Audit")
    print(f" Repo: {args.repo}")
    print(
        f" Mode: recitation={'OPT-IN' if args.allow_recitation else 'OFF (default Release)'}, "
        f"sdk_tools={'REQUIRED' if require_sdk_tools else 'AUTO+PURE-PYTHON'}"
    )
    print("============================================================================")

    if not args.repo.is_dir():
        rec.fail(f"--repo directory does not exist: {args.repo}")
    else:
        audit_repo_source_tree(
            rec,
            args.repo.resolve(),
            allow_recitation=args.allow_recitation,
            gradle_deps_file=args.gradle_deps,
        )

    if not args.apk:
        print("\n[5/6] No --apk provided (source-only audit). Pass --apk <app-release.apk> to audit Release APK.")
    else:
        for apk_path in args.apk:
            audit_release_apk(
                rec,
                apk_path,
                allow_recitation=args.allow_recitation,
                require_sdk_tools=require_sdk_tools,
                skip_bundled_assets=args.skip_bundled_assets,
            )

    if not args.aab:
        print("\n[6/6] No --aab provided (source-only audit). Pass --aab <app-release.aab> to audit Play Store Release AAB.")
    else:
        for aab_path in args.aab:
            audit_release_aab(
                rec,
                aab_path,
                allow_recitation=args.allow_recitation,
                require_sdk_tools=require_sdk_tools,
                skip_bundled_assets=args.skip_bundled_assets,
            )

    if args.debug_apk is not None:
        rec.section(f"[Extra] Auditing unminified Debug APK DEX: {args.debug_apk}")
        audit_debug_apk_dex(rec, args.debug_apk, allow_recitation=args.allow_recitation, require_sdk_tools=require_sdk_tools)

    if args.mapping is not None:
        rec.section(f"[Extra] Auditing Release R8 mapping.txt: {args.mapping}")
        audit_r8_mapping(rec, args.mapping, allow_recitation=args.allow_recitation)

    if args.json_out is not None:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(rec.to_dict(), indent=2) + "\n", encoding="utf-8")

    print("")
    print("============================================================================")
    print(f" Audit Result: {rec.pass_count} passed, {rec.violation_count} violation(s)")
    print("============================================================================")
    return 0 if rec.violation_count == 0 else 1


sys.exit(main(sys.argv[1:]))
