"""Puts the probe and the switches of the lab into this checkout. Only the lab job runs it."""
import shutil
from pathlib import Path

here = Path(__file__).parent
ios = here.parents[1] / "ios"
ui = "Sources/BayaanUI/"


def change(name, *pairs):
    path = ios / name
    text = path.read_text()
    for old, new in pairs:
        assert text.count(old) == 1, (name, old[:80], text.count(old))
        text = text.replace(old, new)
    path.write_text(text)


shutil.copy(here / "LabProbe.swift", ios / "BayaanApp/LabProbe.swift")
shutil.copy(here / "LabFlags.swift", ios / "Sources/BayaanUI/LabFlags.swift")

change(
    "BayaanApp/BayaanAppMain.swift",
    (
        "    var body: some View {\n        #if os(iOS)\n        // A root view there could take a link from the window that stays.\n",
        """    var body: some View {
        labContent.task { await LabProbe.run() }
    }

    @ViewBuilder
    private var labContent: some View {
        if let name = LabFlags.value("try") {
            if name == "objects", let runtime = coordinator.runtime {
                LabObjects(runtime: runtime)
            } else {
                LabTry(name: name)
            }
        } else {
            originalBody
        }
    }

    @ViewBuilder
    private var originalBody: some View {
        #if os(iOS)
        // A root view there could take a link from the window that stays.
""",
    ),
)
change(
    ui + "Screens/BayaanRootView.swift",
    ("    @State var rootSafeAreaTop: CGFloat = BayaanRootView.initialWindowSafeTop()\n",
     "    @State var rootSafeAreaTop: CGFloat = LabFlags.off(\"insets\") ? 0 : BayaanRootView.initialWindowSafeTop()\n"),
    ("    public var body: some View {\n        let activeTheme = BayaanTheme(readingThemeID: readingThemeID, primaryAccent: primaryAccent)\n",
     """    public var body: some View {
        if LabFlags.on("bare") {
            LabStack()
        } else {
            labFullBody
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("lab.step"))) { note in
                    labStep(note.object as? String ?? "")
                }
        }
    }

    private func labStep(_ step: String) {
        switch step {
        case "reader-open":
            currentPage = 3
            showMushafModal = true
        case "sheet-open":
            mushafSheetCoordinator.present(
                .verseActions(verseKey: VerseKey(surah: 2, ayah: 10), pageNumber: 3, studyService: studyService)
            )
        case "sheet-close":
            mushafSheetCoordinator.dismissAll()
        case "reader-close":
            showMushafModal = false
        case "collection":
            selectedTab = .collection
        case "home":
            selectedTab = .home
            homeRoute = .adhkar(categoryId: nil, dhikrId: nil, openSaved: false)
        default:
            break
        }
    }

    private var labFullBody: some View {
        let activeTheme = BayaanTheme(readingThemeID: readingThemeID, primaryAccent: primaryAccent)
"""),
)
change(
    ui + "Components/BayaanActionSheetContainer.swift",
    ("        #if os(iOS)\n        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }\n        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first\n",
     "        #if os(iOS)\n        if LabFlags.off(\"sheetinsets\") { return (fallbackHeight, 62, fallbackBottomSafe) }\n        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }\n        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first\n"),
)
change(
    ui + "Shell/BayaanSheetHost.swift",
    ("                    .preferredColorScheme(theme.isDarkMode ? .dark : .light)\n",
     "                    .preferredColorScheme(LabFlags.off(\"scheme\") ? nil : (theme.isDarkMode ? .dark : .light))\n"),
)
change(
    ui + "Screens/CollectionView.swift",
    ("        .navigationDestination(item: $activeRoute) { route in\n",
     "        .onReceive(NotificationCenter.default.publisher(for: Notification.Name(\"lab.push\"))) { _ in\n            activeRoute = .category(.bookmarks)\n        }\n        .navigationDestination(item: $activeRoute) { route in\n"),
)
