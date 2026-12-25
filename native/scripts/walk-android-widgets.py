#!/usr/bin/env python3
# @ai-generated
"""Uses the widgets on the home screen. The flows stand in walk-android-devotion.py; both walks together take
longer than one may.

Prerequisites and output: as for walk-android-devotion.py.

Usage:
  ./scripts/walk-android-widgets.py <output-dir> [flow ...]
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from walk_android_phone import load  # noqa: E402

devotion = load("walk-android-devotion")

if __name__ == "__main__":
    sys.exit(devotion.main(devotion.WIDGET_FLOWS))
