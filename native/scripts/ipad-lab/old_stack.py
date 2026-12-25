"""Brings back, behind the launch argument "oldstack", the iPad stack that did not open pages."""
from pathlib import Path

path = Path(__file__).parents[2] / "ios/Sources/BayaanUI/Screens/BayaanRootView+Shells.swift"
source = path.read_text()
new = """        } else if tab == .home {
            homeStack(windowWidth: width, isTabletShell: true)
"""
assert source.count(new) == 1
path.write_text(source.replace(new, """        } else if tab == .home, ProcessInfo.processInfo.arguments.contains("oldstack") {
            NavigationStack {
                tabContent(for: tab, windowWidth: width, isTabletShell: true)
            }
            .environment(\\.collectionWindowWidth, width)
""" + new))
