"""Puts the probe and the switches of the lab into this checkout. Only the lab job runs it."""
import re, shutil
from pathlib import Path

here = Path(__file__).parent
ios = here.parents[1] / "ios"


def change(name, *pairs):
    path = ios / name
    text = path.read_text()
    for old, new in pairs:
        assert text.count(old) == 1, (name, old[:70], text.count(old))
        text = text.replace(old, new)
    path.write_text(text)


def has(flag):
    return f'ProcessInfo.processInfo.arguments.contains("-lab-{flag}")'


shutil.copy(here / "LabProbe.swift", ios / "BayaanApp/LabProbe.swift")
change(
    "BayaanApp/BayaanAppMain.swift",
    ("hydrationRevision: coordinator.hydrationRevision,", 'hydrationRevision: LabProbe.on("nohydration") ? 0 : coordinator.hydrationRevision,'),
    ("                .environment(coordinator.upgradeCoordinator)\n", "                .environment(coordinator.upgradeCoordinator)\n                .task { await LabProbe.run() }\n"),
)
change(
    "Sources/BayaanUI/Screens/HomeView.swift",
    ("                        if let feed {\n", f"                        if let feed, !{has('emptyhome')} {{\n"),
    ("ForEach(feed.shelves) { shelf in", f"ForEach({has('noshelves')} ? [] : feed.shelves) {{ shelf in"),
    ("isScreenActive: isOnScreen,\n                                engine: engine,\n                                browseZoomSourceID", f"isScreenActive: isOnScreen && !{has('stillhero')},\n                                engine: engine,\n                                browseZoomSourceID"),
)
change(
    "Sources/BayaanUI/Screens/BayaanRootView+Types.swift",
    ("if #available(iOS 18.0, *), let id, let namespace {", f"if #available(iOS 18.0, *), let id, let namespace, !{has('nozoom')} {{"),
)
change(
    "Sources/BayaanUI/Shell/BayaanKeyboardShortcuts.swift",
    ("              !commands.isEmpty\n", f"              !commands.isEmpty, !{has('nomenu')}\n"),
)
change(
    "Sources/BayaanUI/Screens/BayaanRootView+Shells.swift",
    ("        } else if tab == .home {\n            homeStack(windowWidth: width, isTabletShell: true)\n",
     f"        }} else if tab == .home, {has('oldstack')} {{\n            NavigationStack {{\n                tabContent(for: tab, windowWidth: width, isTabletShell: true)\n            }}\n"
     "            .environment(\\.collectionWindowWidth, width)\n"
     "        } else if tab == .home {\n            homeStack(windowWidth: width, isTabletShell: true)\n"),
)
