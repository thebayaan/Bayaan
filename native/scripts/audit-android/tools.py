# @ai-generated
"""Finds the SDK and binutils tools, runs them, and reads versions and source lines."""

from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path

# ---------------------------------------------------------------------------
# SDK / Binutils Discovery & Semver Helpers
# ---------------------------------------------------------------------------

def _version_sort_key(name: str) -> tuple[int, ...]:
    nums = re.findall(r"\d+", name)
    return tuple(int(n) for n in nums) if nums else (0,)


def find_sdk_tool(name: str) -> str | None:
    direct = shutil.which(name)
    if direct:
        return direct
    for env_key in ("ANDROID_SDK_ROOT", "ANDROID_HOME"):
        root = os.environ.get(env_key)
        if not root:
            continue
        bt_dir = Path(root) / "build-tools"
        if not bt_dir.is_dir():
            continue
        versions = sorted(
            (p for p in bt_dir.iterdir() if p.is_dir()),
            key=lambda p: _version_sort_key(p.name),
            reverse=True,
        )
        for ver_dir in versions:
            cand = ver_dir / name
            if cand.is_file() and os.access(cand, os.X_OK):
                return str(cand)
    return None


def find_readelf_tool() -> str | None:
    for cand in ("readelf", "llvm-readelf", "greadelf"):
        found = shutil.which(cand)
        if found:
            return found
    return None


def run_tool(cmd: list[str]) -> tuple[int, str, str]:
    proc = subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    return proc.returncode, proc.stdout, proc.stderr


def parse_semver(version: str) -> tuple[int, ...] | None:
    m = re.match(r"^\s*(\d+)(?:\.(\d+))?(?:\.(\d+))?", version.strip())
    if not m:
        return None
    return (int(m.group(1)), int(m.group(2) or 0), int(m.group(3) or 0))


def strip_trailing_line_comment(line: str) -> str:
    """Drop a trailing `// comment`, but keep a `//` inside a string literal or a URL."""
    in_string = False
    idx = 0
    while idx < len(line):
        char = line[idx]
        if in_string and char == "\\":
            idx += 2
            continue
        if not in_string and line.startswith("'\"'", idx):
            idx += 3
            continue
        if char == '"':
            in_string = not in_string
        elif not in_string and line.startswith("//", idx) and (idx == 0 or line[idx - 1] != ":"):
            return line[:idx]
        idx += 1
    return line


def parse_resolved_okhttp_versions(gradle_deps_text: str) -> list[str]:
    resolved: set[str] = set()
    arrow_re = re.compile(
        r"com\.squareup\.okhttp3:okhttp(?::[^\s]+)?\s+->\s+([0-9]+(?:\.[0-9]+)+)"
    )
    direct_re = re.compile(r"com\.squareup\.okhttp3:okhttp:([0-9]+(?:\.[0-9]+)+)")
    for raw_line in gradle_deps_text.splitlines():
        if "(c)" in raw_line:
            continue
        m_arrow = arrow_re.search(raw_line)
        if m_arrow:
            resolved.add(m_arrow.group(1))
            continue
        m_direct = direct_re.search(raw_line)
        if m_direct:
            resolved.add(m_direct.group(1))
    return sorted(resolved)
