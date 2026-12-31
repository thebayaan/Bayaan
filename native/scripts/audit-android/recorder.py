# @ai-generated
"""Collects the result of every check and prints it."""

from __future__ import annotations

import dataclasses
import sys
from typing import Any

# ---------------------------------------------------------------------------
# Audit Recorder
# ---------------------------------------------------------------------------

@dataclasses.dataclass
class CheckResult:
    section: str
    status: str
    message: str
    details: list[str] = dataclasses.field(default_factory=list)


class AuditRecorder:
    def __init__(self) -> None:
        self.results: list[CheckResult] = []
        self.telemetry: dict[str, Any] = {}
        self._section = "general"

    def section(self, title: str) -> None:
        self._section = title
        print(f"\n{title}", flush=True)

    def pass_(self, message: str) -> None:
        self.results.append(CheckResult(self._section, "PASS", message))
        print(f"  [PASS] {message}", flush=True)

    def fail(self, message: str, details: list[str] | None = None) -> None:
        clean_details = list(details or [])
        self.results.append(CheckResult(self._section, "FAIL", message, clean_details))
        print(f"  [FAIL] {message}", file=sys.stderr, flush=True)
        for item in clean_details[:25]:
            print(f"         - {item}", file=sys.stderr, flush=True)
        if len(clean_details) > 25:
            print(
                f"         ... and {len(clean_details) - 25} more",
                file=sys.stderr,
                flush=True,
            )

    def info(self, message: str) -> None:
        self.results.append(CheckResult(self._section, "INFO", message))
        print(f"  [INFO] {message}", flush=True)

    @property
    def pass_count(self) -> int:
        return sum(1 for r in self.results if r.status == "PASS")

    @property
    def violation_count(self) -> int:
        return sum(1 for r in self.results if r.status == "FAIL")

    def to_dict(self) -> dict[str, Any]:
        return {
            "ok": self.violation_count == 0,
            "passed": self.pass_count,
            "violations": self.violation_count,
            "checks": [dataclasses.asdict(r) for r in self.results],
            "telemetry": self.telemetry,
        }
