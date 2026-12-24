import BayaanCoreModels
import Foundation

// MARK: - Full M9 iOS CarPlay Scene Delegate (`CarPlaySceneDelegate.swift` + `CarTemplateBuilder.swift` + `CarNowPlaying.swift`)

#if os(iOS) && canImport(CarPlay)
import CarPlay
import CoreMedia
import MediaPlayer
import UIKit

@MainActor
public final class BayaanCarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver {
    public static weak var sharedEngine: (any BayaanEngineProtocol)?
    public static weak var sharedPlayer: BayaanAudioPlayer? {
        didSet {
            if isConnectedToCarPlay {
                sharedPlayer?.setCarMode(true)
            }
        }
    }
    public static weak var sharedController: BayaanCarSnapshotController?

    public private(set) static var isConnectedToCarPlay: Bool = false

    /// `sharedPlayer` is set when the phone UI is built, which does not happen when the app is
    /// launched from the car. The app-wide car controller has the same player from launch on.
    private static var activePlayer: BayaanAudioPlayer? {
        sharedPlayer ?? (sharedController ?? BayaanCarSnapshotController.shared)?.player
    }

    private static let maxTemplateDepth = 5
    /// Exact rates cycled in CarPlay (`CarNowPlaying.swift:30` & Rust `carNextPlaybackRate`).
    private static let supportedPlaybackRates: [NSNumber] = [0.75, 1, 1.25, 1.5]

    private var interfaceController: CPInterfaceController?
    private var ownedController: BayaanCarSnapshotController?
    private var isDarkStyle: Bool = true
    private var rootTabBar: CPTabBarTemplate?
    private var homeTemplate: CPListTemplate?
    private var libraryTemplate: CPListTemplate?
    private var recitersTemplate: CPListTemplate?
    private var surahsTemplate: CPListTemplate?
    private var searchTemplate: CPListTemplate?
    /// What each tab was last built from (`BayaanCarTabSignature`).
    private var tabSignatures: [ObjectIdentifier: String] = [:]
    private var upNextTemplate: CPListTemplate?
    private var upNextKey: String?
    private var lovedShown: Bool?
    private var rateShown: Double?
    private var observers: [NSObjectProtocol] = []
    private let remoteCleanup = CarPlayRemoteCleanupBox()

    private final class CarPlayRemoteCleanupBox: @unchecked Sendable {
        var nextTarget: Any?
        var previousTarget: Any?
        deinit {
            let center = MPRemoteCommandCenter.shared()
            if let nextTarget {
                center.nextTrackCommand.removeTarget(nextTarget)
            }
            if let previousTarget {
                center.previousTrackCommand.removeTarget(previousTarget)
            }
        }
    }

    private var activeController: BayaanCarSnapshotController? {
        if let injected = Self.sharedController ?? BayaanCarSnapshotController.shared {
            return injected
        }
        if let ownedController {
            return ownedController
        }
        guard let engine = Self.sharedEngine else { return nil }
        let created = BayaanCarSnapshotController(engine: engine, player: Self.sharedPlayer)
        ownedController = created
        return created
    }

    // MARK: - CPTemplateApplicationSceneDelegate Lifecycle

    public func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController
        self.isDarkStyle = templateApplicationScene.contentStyle == .dark
        Self.isConnectedToCarPlay = true

        Self.activePlayer?.setCarMode(true)
        activeController?.setCarConnected(true)

        installCarPlayTrackCommandTargets()
        installObservers()

        CPNowPlayingTemplate.shared.add(self)
        configureNowPlayingTemplate()

        let tabBar = buildRootTabBar()
        self.rootTabBar = tabBar
        interfaceController.setRootTemplate(tabBar, animated: true, completion: nil)
    }

    public func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        CPNowPlayingTemplate.shared.remove(self)
        removeObservers()
        removeCarPlayTrackCommandTargets()

        self.interfaceController = nil
        self.rootTabBar = nil
        self.homeTemplate = nil
        self.libraryTemplate = nil
        self.recitersTemplate = nil
        self.surahsTemplate = nil
        self.searchTemplate = nil
        self.tabSignatures.removeAll()
        self.upNextTemplate = nil
        self.upNextKey = nil
        self.lovedShown = nil
        self.rateShown = nil
        Self.isConnectedToCarPlay = false

        activeController?.setCarConnected(false)
        Self.activePlayer?.setCarMode(false)
    }

    public func contentStyleDidChange(_ contentStyle: UIUserInterfaceStyle) {
        let nextDark = contentStyle == .dark
        guard nextDark != isDarkStyle else { return }
        isDarkStyle = nextDark
        refreshVisibleTemplates()
    }

    public func sceneDidBecomeActive(_ scene: UIScene) {
        if let carScene = scene as? CPTemplateApplicationScene {
            isDarkStyle = carScene.contentStyle == .dark
        }
        if Self.isConnectedToCarPlay {
            // The controller may be newer than the connection.
            activeController?.setCarConnected(true)
        }
        _ = activeController?.refreshSnapshot(forceNotify: false)
        refreshVisibleTemplates()
        configureNowPlayingTemplate()
    }

    // MARK: - Observers

    private func installObservers() {
        removeObservers()
        let snapshotToken = NotificationCenter.default.addObserver(
            forName: BayaanCarPlayNotifications.snapshotDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshVisibleTemplates()
            }
        }
        let playbackToken = NotificationCenter.default.addObserver(
            forName: BayaanCarPlayNotifications.playbackStateDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.configureNowPlayingTemplate()
                self?.refreshUpNextIfVisible()
            }
        }
        observers = [snapshotToken, playbackToken]
    }

    private func removeObservers() {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()
    }

    // MARK: - Remote Command Targets (CarPlay Next/Prev Override)

    private nonisolated static func addCarPlayRemoteTarget(
        _ command: MPRemoteCommand,
        _ handler: @escaping @Sendable (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
    ) -> Any {
        command.addTarget(handler: handler)
    }

    private func installCarPlayTrackCommandTargets() {
        removeCarPlayTrackCommandTargets()
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        if let player = Self.activePlayer, player.lockScreen != nil {
            center.nextTrackCommand.isEnabled = player.capabilities.canNext
            center.previousTrackCommand.isEnabled = player.capabilities.canPrevious
        } else {
            center.nextTrackCommand.isEnabled = true
            center.previousTrackCommand.isEnabled = true
        }
        remoteCleanup.nextTarget = Self.addCarPlayRemoteTarget(center.nextTrackCommand) { _ in
            Task { @MainActor in
                guard let player = Self.activePlayer else { return }
                if !player.skipMushafVerseIfHeld(forward: true) {
                    player.dispatch(.skipNext)
                }
            }
            return .success
        }
        remoteCleanup.previousTarget = Self.addCarPlayRemoteTarget(center.previousTrackCommand) { _ in
            Task { @MainActor in
                guard let player = Self.activePlayer else { return }
                if !player.skipMushafVerseIfHeld(forward: false) {
                    player.dispatch(.skipPrevious)
                }
            }
            return .success
        }
        // `AVFoundationAudioBackend` already owns the authoritative targets on
        // `changeRepeatModeCommand` and `changePlaybackRateCommand` — configure CarPlay's
        // narrower 4-step rate list & enabled flags WITHOUT registering duplicate or no-op targets.
        center.changeRepeatModeCommand.isEnabled = true
        center.changePlaybackRateCommand.supportedPlaybackRates = Self.supportedPlaybackRates
        center.changePlaybackRateCommand.isEnabled = true
    }

    private func removeCarPlayTrackCommandTargets() {
        let center = MPRemoteCommandCenter.shared()
        if let token = remoteCleanup.nextTarget {
            center.nextTrackCommand.removeTarget(token)
            remoteCleanup.nextTarget = nil
        }
        if let token = remoteCleanup.previousTarget {
            center.previousTrackCommand.removeTarget(token)
            remoteCleanup.previousTarget = nil
        }
        // Restore all 7 phone playback speeds immediately on CarPlay disconnect.
        center.changePlaybackRateCommand.supportedPlaybackRates =
            BayaanPlaybackConstants.playbackSpeeds.map { NSNumber(value: $0) }
        // Only disable remote commands when no active phone playback holds the Lock Screen;
        // otherwise `Self.activePlayer?.setCarMode(false)` restores phone remote command state.
        if Self.activePlayer?.lockScreen == nil {
            center.nextTrackCommand.isEnabled = false
            center.previousTrackCommand.isEnabled = false
            center.changeRepeatModeCommand.isEnabled = false
            center.changePlaybackRateCommand.isEnabled = false
        }
    }

    // MARK: - Exact 4 Titled Tabs + Detached Search Tab (`carResolveTabBar`)

    private func buildRootTabBar() -> CPTabBarTemplate {
        let controller = activeController

        let siriEnabled = BayaanCarSiriHandler.isSiriEnabled
        let maxTabs = UInt32(max(4, CPTabBarTemplate.maximumTabCount))
        let plan = controller?.resolveTabBar(siriEnabled: siriEnabled, maxTabCount: maxTabs)
            ?? CarPlayTabBarPlanModel(
                titledTabs: [.home, .library, .reciters, .surahs],
                detachedSearchTabEnabled: siriEnabled && maxTabs >= 5
            )

        var templates: [CPTemplate] = []
        for tab in plan.titledTabs {
            switch tab {
            case .home:
                let tmpl = buildHomeTemplate()
                self.homeTemplate = tmpl
                templates.append(tmpl)
            case .library:
                let tmpl = buildLibraryTemplate()
                self.libraryTemplate = tmpl
                templates.append(tmpl)
            case .reciters:
                let tmpl = buildRecitersTemplate()
                self.recitersTemplate = tmpl
                templates.append(tmpl)
            case .surahs:
                let tmpl = buildSurahsTemplate()
                self.surahsTemplate = tmpl
                templates.append(tmpl)
            }
        }

        if plan.detachedSearchTabEnabled {
            let tmpl = buildSearchTemplate()
            self.searchTemplate = tmpl
            templates.append(tmpl)
        }

        refreshVisibleTemplates()
        return CPTabBarTemplate(templates: templates)
    }

    private func refreshVisibleTemplates() {
        let controller = activeController
        let snapshot = controller?.latestSnapshot ?? controller?.refreshSnapshot(forceNotify: false)
        updateTab(homeTemplate, signature: BayaanCarTabSignature.home(snapshot)) {
            makeHomeSections(snapshot: snapshot)
        }
        updateTab(libraryTemplate, signature: BayaanCarTabSignature.library(snapshot)) {
            makeLibrarySections(snapshot: snapshot)
        }
        updateTab(recitersTemplate, signature: BayaanCarTabSignature.reciters(snapshot)) {
            makeRecitersSections(snapshot: snapshot)
        }
        updateTab(surahsTemplate, signature: BayaanCarTabSignature.surahs(snapshot)) {
            makeSurahsSections(snapshot: snapshot)
        }
        updateTab(searchTemplate, signature: BayaanCarTabSignature.search(snapshot?.searchRecents ?? [])) {
            makeSearchSections(snapshot: snapshot)
        }
    }

    private func updateTab(
        _ template: CPListTemplate?,
        signature: String,
        sections: () -> [CPListSection]
    ) {
        guard let template else { return }
        let key = ObjectIdentifier(template)
        let shown = "\(signature)#\(isDarkStyle ? "dark" : "light")#\(carLanguage.rawValue)"
        guard tabSignatures[key] != shown else { return }
        tabSignatures[key] = shown
        template.updateSections(sections())
    }

    /// Rows outlive the snapshot they were built from, so a tap looks things up in the newest one.
    private func currentSnapshot(_ built: CarSnapshotModel) -> CarSnapshotModel {
        activeController?.latestSnapshot ?? built
    }

    private var carEngine: (any BayaanEngineProtocol)? {
        activeController?.engine ?? Self.sharedEngine
    }

    private var carLanguage: LanguageCode {
        if let engine = carEngine {
            return engine.currentLanguage()
        }
        return Locale.preferredLanguages.first?.hasPrefix("ar") == true ? .ar : .en
    }

    private func t(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: carEngine, language: carLanguage, en: en, ar: ar)
    }

    private func tPlural(
        _ key: String,
        count: Int,
        enOne: String,
        enOther: String,
        arZero: String? = nil,
        arOne: String,
        arTwo: String,
        arFew: String,
        arMany: String? = nil,
        arOther: String
    ) -> String {
        BayaanPlayerStudyL10n.tPlural(
            key,
            count: count,
            engine: carEngine,
            language: carLanguage,
            enOne: enOne,
            enOther: enOther,
            arZero: arZero,
            arOne: arOne,
            arTwo: arTwo,
            arFew: arFew,
            arMany: arMany,
            arOther: arOther
        )
    }

    // MARK: - Tab 1: Home (`house.fill`)

    private func buildHomeTemplate() -> CPListTemplate {
        let title = t("common:tabs.home", en: "Home", ar: "الرئيسية")
        let template = CPListTemplate(title: title, sections: [])
        template.tabTitle = title
        template.tabImage = UIImage(systemName: "house.fill")
        template.emptyViewTitleVariants = [BayaanPlayerStudyL10n.appName(language: carLanguage)]
        template.emptyViewSubtitleVariants = [
            carLanguage == .ar
                ? "ابدأ الاستماع إلى سورة لتظهر الاختيارات السريعة هنا."
                : "Start listening to a surah to see quick picks here.",
        ]
        return template
    }

    private func makeHomeSections(snapshot: CarSnapshotModel?) -> [CPListSection] {
        guard let snapshot, !snapshot.homeSections.isEmpty else {
            return []
        }

        return snapshot.homeSections.compactMap { section -> CPListSection? in
            guard !section.items.isEmpty else { return nil }
            switch section.style {
            case .rows:
                let items = section.items.map { makeListItem(from: $0, snapshot: snapshot) }
                return CPListSection(items: items, header: section.title, sectionIndexTitle: nil)

            case .cards, .circles:
                let rowItem = makeHomeImageRow(section, snapshot: snapshot)
                return CPListSection(items: [rowItem], header: nil, sectionIndexTitle: nil)
            }
        }
    }

    /// From iOS 26 a shelf shows cards or round portraits with their names; before that, pictures only.
    private func makeHomeImageRow(_ section: CarSectionModel, snapshot: CarSnapshotModel) -> CPListImageRowItem {
        let shown = Array(section.items.prefix(CPMaximumNumberOfGridImages))
        let artwork = HomeRowArtwork()
        let images = shown.enumerated().map { index, item in
            BayaanCarArtworkCache.shared.image(
                for: item.artwork,
                isDark: isDarkStyle,
                controller: activeController,
                reciterName: BayaanCarSnapshotController.reciterPhotoName(of: item)
            ) { loaded in
                artwork.show(loaded, at: index)
            }
        }

        let row: CPListImageRowItem
        if #available(iOS 26.0, *) {
            row = Self.makeElementRow(section, items: shown, images: images)
        } else {
            row = CPListImageRowItem(text: section.title, images: images)
        }
        artwork.row = row

        row.listImageRowHandler = { [weak self] _, index, completion in
            if let self, shown.indices.contains(index) {
                self.handleCarItemSelection(shown[index], snapshot: snapshot)
            }
            completion()
        }
        // The shelf title is not a button.
        row.handler = { _, completion in completion() }
        return row
    }

    @available(iOS 26.0, *)
    private static func makeElementRow(
        _ section: CarSectionModel,
        items: [CarItemModel],
        images: [UIImage]
    ) -> CPListImageRowItem {
        if section.style == .circles {
            let elements = zip(items, images).map { item, image in
                CPListImageRowItemImageGridElement(
                    image: image,
                    imageShape: .circular,
                    title: item.title,
                    accessorySymbolName: nil
                )
            }
            return CPListImageRowItem(text: section.title, imageGridElements: elements, allowsMultipleLines: false)
        }
        let elements = zip(items, images).map { item, image in
            CPListImageRowItemCardElement(
                image: image,
                showsImageFullHeight: false,
                title: item.title,
                subtitle: item.subtitle,
                tintColor: nil
            )
        }
        return CPListImageRowItem(text: section.title, cardElements: elements, allowsMultipleLines: false)
    }

    /// Puts loaded artwork on a Home row, once for all pictures that arrive together.
    @MainActor
    private final class HomeRowArtwork {
        weak var row: CPListImageRowItem?
        private var pending: [Int: UIImage] = [:]

        func show(_ image: UIImage, at index: Int) {
            pending[index] = image
            guard pending.count == 1 else { return }
            Task { @MainActor in self.flush() }
        }

        private func flush() {
            let loaded = pending
            pending.removeAll()
            guard let row else { return }
            if #available(iOS 26.0, *) {
                // Setting an element's image does not redraw the row, and `update(_:)` is
                // unsupported on iOS 26; assigning the elements again does redraw it.
                let elements = row.elements
                for (index, image) in loaded where elements.indices.contains(index) {
                    elements[index].image = image
                }
                row.elements = elements
            } else {
                var images = row.gridImages
                for (index, image) in loaded where images.indices.contains(index) {
                    images[index] = image
                }
                row.update(images)
            }
        }
    }

    // MARK: - Tab 2: Library (`books.vertical.fill`)

    private func buildLibraryTemplate() -> CPListTemplate {
        let title = t("common:tabs.collection", en: "Collection", ar: "مكتبتي")
        let template = CPListTemplate(title: title, sections: [])
        template.tabTitle = title
        template.tabImage = UIImage(systemName: "books.vertical.fill")
        template.emptyViewTitleVariants = [title]
        template.emptyViewSubtitleVariants = [
            carLanguage == .ar
                ? "تظهر هنا التلاوات المحبّبة وقوائم التشغيل والتنزيلات."
                : "Loved recitations, playlists, and downloads appear here.",
        ]
        return template
    }

    private func makeLibrarySections(snapshot: CarSnapshotModel?) -> [CPListSection] {
        guard let snapshot else { return [] }
        let items = snapshot.libraryItems.map { makeListItem(from: $0, snapshot: snapshot) }
        guard !items.isEmpty else { return [] }
        return [CPListSection(items: items)]
    }

    // MARK: - Tab 3: Reciters (`person.2.fill`, Favorites-First, Capped <= 250 in Rust)

    private func buildRecitersTemplate() -> CPListTemplate {
        let title = t("common:terms.reciters", en: "Reciters", ar: "القرّاء")
        let template = CPListTemplate(title: title, sections: [])
        template.tabTitle = title
        template.tabImage = UIImage(systemName: "person.2.fill")
        template.emptyViewTitleVariants = [title]
        template.emptyViewSubtitleVariants = [
            carLanguage == .ar
                ? "سيظهر القرّاء بمجرد تحميل الفهرس."
                : "Reciters will appear once the catalog loads.",
        ]
        return template
    }

    private func makeRecitersSections(snapshot: CarSnapshotModel?) -> [CPListSection] {
        guard let snapshot else { return [] }
        let favorites = snapshot.reciters.filter(\.isFavorite)
        let others = snapshot.reciters.filter { !$0.isFavorite }

        var sections: [CPListSection] = []
        if !favorites.isEmpty {
            let favItems = favorites.map { makeReciterListItem($0, snapshot: snapshot) }
            sections.append(
                CPListSection(
                    items: favItems,
                    header: t("common:terms.favorites", en: "Favorites", ar: "المفضلة"),
                    sectionIndexTitle: "★"
                )
            )
        }
        if !others.isEmpty {
            let otherItems = others.map { makeReciterListItem($0, snapshot: snapshot) }
            sections.append(
                CPListSection(
                    items: otherItems,
                    header: favorites.isEmpty
                        ? nil
                        : t("home:browseAllHero.labels.allReciters", en: "All Reciters", ar: "جميع القرّاء"),
                    sectionIndexTitle: nil
                )
            )
        }
        return sections
    }

    private func makeReciterListItem(_ reciter: CarReciterModel, snapshot: CarSnapshotModel) -> CPListItem {
        let subtitle: String? = {
            if reciter.rewayat.count > 1 {
                return tPlural(
                    "player:reciterProfile.rewayatCount",
                    count: reciter.rewayat.count,
                    enOne: "{{count}} rewayah",
                    enOther: "{{count}} rewayat",
                    arZero: "{{count}} رواية",
                    arOne: "رواية واحدة",
                    arTwo: "روايتان",
                    arFew: "{{count}} روايات",
                    arMany: "{{count}} رواية",
                    arOther: "{{count}} رواية"
                )
            }
            return reciter.rewayat.first?.name
        }()
        let item = CPListItem(text: reciter.name, detailText: subtitle)
        item.accessoryType = .disclosureIndicator
        let initialImg = BayaanCarArtworkCache.shared.image(
            for: reciter.artwork,
            isDark: isDarkStyle,
            controller: activeController,
            reciterName: reciter.name
        ) { [weak item] loaded in
            item?.setImage(loaded)
        }
        item.setImage(initialImg)
        item.handler = { [weak self] _, completion in
            self?.pushReciter(reciter, snapshot: snapshot)
            completion()
        }
        return item
    }

    // MARK: - Tab 4: Surahs (`list.number`, one section per juz in which a surah starts)

    private func buildSurahsTemplate() -> CPListTemplate {
        let title = t("common:terms.surahs", en: "Surahs", ar: "السور")
        let template = CPListTemplate(title: title, sections: [])
        template.tabTitle = title
        template.tabImage = UIImage(systemName: "list.number")
        return template
    }

    private func makeSurahsSections(snapshot: CarSnapshotModel?) -> [CPListSection] {
        guard let snapshot else { return [] }
        let groups = BayaanCarSnapshotController.surahTabGroups(snapshot)
        let surahById = Dictionary(uniqueKeysWithValues: snapshot.surahs.map { ($0.id, $0) })
        let lang = carLanguage

        return groups.compactMap { group -> CPListSection? in
            let items: [CPListItem] = group.surahIds.compactMap { surahId in
                guard let surah = surahById[surahId] else { return nil }
                let versesLabel = tPlural(
                    "home:surahItem.verses",
                    count: Int(surah.versesCount),
                    enOne: "{{count}} verse",
                    enOther: "{{count}} verses",
                    arZero: "لا توجد آيات",
                    arOne: "آية واحدة",
                    arTwo: "آيتان",
                    arFew: "{{count}} آيات",
                    arMany: "{{count}} آيةً",
                    arOther: "{{count}} آية"
                )
                let detail: String
                if lang == .ar {
                    detail = versesLabel
                } else {
                    detail = surah.translation.isEmpty
                        ? "\(surah.nameArabic) · \(versesLabel)"
                        : "\(surah.translation) · \(versesLabel)"
                }
                let title = BayaanCarSnapshotController.surahRowTitle(surah, language: lang)
                let item = CPListItem(text: title, detailText: detail)
                item.accessoryType = .disclosureIndicator
                let img = BayaanCarArtworkCache.shared.image(
                    for: .surah(surahId: surah.id),
                    isDark: isDarkStyle,
                    controller: activeController
                ) { [weak item] loaded in
                    item?.setImage(loaded)
                }
                item.setImage(img)
                item.handler = { [weak self] _, completion in
                    self?.pushSurahReciters(surahId: surah.id, snapshot: snapshot)
                    completion()
                }
                return item
            }
            guard !items.isEmpty else { return nil }
            let indexLabel = ListeningFormatting.localizeDigits("\(group.number)", language: lang)
            return CPListSection(items: items, header: group.title, sectionIndexTitle: indexLabel)
        }
    }

    // MARK: - Tab 5: Detached Search Tab (Siri Assistant + 6 Search Recents)

    private func buildSearchTemplate() -> CPListTemplate {
        let template = CPListTemplate(
            title: t("common:tabs.search", en: "Search", ar: "بحث"),
            sections: []
        )
        template.tabSystemItem = .search
        template.assistantCellConfiguration = CPAssistantCellConfiguration(
            position: .top,
            visibility: .always,
            assistantAction: .playMedia
        )
        template.emptyViewTitleVariants = [carLanguage == .ar ? "اسأل Siri" : "Ask Siri"]
        template.emptyViewSubtitleVariants = [
            carLanguage == .ar
                ? "قل «شغّل سورة الكهف على بيان» أو اختر من عمليات البحث الأخيرة."
                : "Say \"Play Surah Al-Kahf on Bayaan\" or pick a recent search.",
        ]
        return template
    }

    private func makeSearchSections(snapshot: CarSnapshotModel?) -> [CPListSection] {
        guard let snapshot, !snapshot.searchRecents.isEmpty else { return [] }
        let items = snapshot.searchRecents.map { makeListItem(from: $0, snapshot: snapshot) }
        return [
            CPListSection(
                items: items,
                header: t("home:search.recentSearches", en: "Recent searches", ar: "عمليات البحث الأخيرة"),
                sectionIndexTitle: nil
            ),
        ]
    }

    // MARK: - Drill-Down Navigation (Respecting Apple's Max Template Stack Depth = 5)

    private func makeListItem(from model: CarItemModel, snapshot: CarSnapshotModel) -> CPListItem {
        let detail: String? = {
            if model.isDownloaded {
                if let sub = model.subtitle, !sub.isEmpty {
                    return "↓ \(sub)"
                }
                return t("common:status.downloaded", en: "Downloaded", ar: "تم التنزيل")
            }
            return model.subtitle
        }()

        let item = CPListItem(text: model.title, detailText: detail)
        if let progress = model.progress, progress > 0 {
            item.playbackProgress = CGFloat(min(1.0, max(0.0, progress)))
            // `playbackProgress` alone draws no bar on iOS 26 devices. The symbols need the 26.4 SDK.
            #if compiler(>=6.3)
            if #available(iOS 26.4, *), let duration = model.duration, duration > 0 {
                item.playbackConfiguration = CPPlaybackConfiguration(
                    preferredPresentation: .audio,
                    playbackAction: .play,
                    elapsedTime: CMTime(seconds: min(1.0, progress) * duration, preferredTimescale: 600),
                    duration: CMTime(seconds: duration, preferredTimescale: 600)
                )
            }
            #endif
        }
        switch model.action {
        case .browse:
            item.accessoryType = .disclosureIndicator
        case .play:
            item.accessoryType = .none
        }

        let initialImg = BayaanCarArtworkCache.shared.image(
            for: model.artwork,
            isDark: isDarkStyle,
            controller: activeController,
            reciterName: BayaanCarSnapshotController.reciterPhotoName(of: model)
        ) { [weak item] loaded in
            item?.setImage(loaded)
        }
        item.setImage(initialImg)

        item.handler = { [weak self] _, completion in
            self?.handleCarItemSelection(model, snapshot: snapshot)
            completion()
        }
        return item
    }

    private func handleCarItemSelection(_ item: CarItemModel, snapshot builtSnapshot: CarSnapshotModel) {
        let snapshot = currentSnapshot(builtSnapshot)
        switch item.action {
        case let .play(request):
            activeController?.execute(playRequest: request)
            pushNowPlayingTemplate()

        case let .browse(target):
            switch target {
            case let .list(listId):
                pushCarList(listId: listId, fallbackTitle: item.title, snapshot: snapshot)
            case let .reciter(reciterId):
                if let reciter = snapshot.reciters.first(where: { $0.id == reciterId }) {
                    pushReciter(reciter, snapshot: snapshot)
                }
            case let .surahReciters(surahId):
                pushSurahReciters(surahId: surahId, snapshot: snapshot)
            }
        }
    }

    private func pushCarList(listId: String, fallbackTitle: String, snapshot: CarSnapshotModel) {
        let list = snapshot.lists.first(where: { $0.id == listId })
        let items = (list?.items ?? []).map { makeListItem(from: $0, snapshot: snapshot) }
        let template = CPListTemplate(
            title: list?.title ?? fallbackTitle,
            sections: items.isEmpty ? [] : [CPListSection(items: items)]
        )
        template.emptyViewTitleVariants = [list?.title ?? fallbackTitle]
        template.emptyViewSubtitleVariants = [t("common:status.empty", en: "Nothing here yet", ar: "لا يوجد شيء هنا بعد")]
        pushSafely(template)
    }

    private func pushReciter(_ builtReciter: CarReciterModel, snapshot builtSnapshot: CarSnapshotModel) {
        let snapshot = currentSnapshot(builtSnapshot)
        let reciter = snapshot.reciters.first(where: { $0.id == builtReciter.id }) ?? builtReciter
        if reciter.rewayat.count > 1 {
            let items = reciter.rewayat.map { rewayah -> CPListItem in
                let surahsCount = tPlural(
                    "common:counts.surahs",
                    count: rewayah.surahIds.count,
                    enOne: "{{count}} surah",
                    enOther: "{{count}} surahs",
                    arZero: "لا توجد سور",
                    arOne: "سورة واحدة",
                    arTwo: "سورتان",
                    arFew: "{{count}} سور",
                    arMany: "{{count}} سورة",
                    arOther: "{{count}} سورة"
                )
                let detail = rewayah.style.isEmpty
                    ? surahsCount
                    : "\(rewayah.style) · \(surahsCount)"
                let item = CPListItem(text: rewayah.name, detailText: detail)
                item.accessoryType = .disclosureIndicator
                item.handler = { [weak self] _, completion in
                    self?.pushReciterSurahs(reciter: reciter, rewayah: rewayah, snapshot: snapshot)
                    completion()
                }
                return item
            }
            let template = CPListTemplate(title: reciter.name, sections: [CPListSection(items: items)])
            pushSafely(template)
        } else if let onlyRewayah = reciter.rewayat.first {
            pushReciterSurahs(reciter: reciter, rewayah: onlyRewayah, snapshot: snapshot)
        }
    }

    private func pushReciterSurahs(
        reciter: CarReciterModel,
        rewayah: CarRewayahModel,
        snapshot builtSnapshot: CarSnapshotModel
    ) {
        let snapshot = currentSnapshot(builtSnapshot)
        let downloadedSet = Set(snapshot.downloadedKeys)
        let surahById = Dictionary(uniqueKeysWithValues: snapshot.surahs.map { ($0.id, $0) })
        let surahIds = rewayah.surahIds.isEmpty ? snapshot.surahs.map(\.id) : rewayah.surahIds
        let lang = carLanguage
        let downloadedLabel = t("common:status.downloaded", en: "Downloaded", ar: "تم التنزيل")

        var items: [CPListItem] = surahIds.compactMap { surahId in
            guard let surah = surahById[surahId] else { return nil }
            let dlKey = activeController?.downloadKey(
                reciterId: reciter.id,
                rewayatId: rewayah.id,
                surahId: surah.id
            ) ?? "\(reciter.id):\(rewayah.id):\(surah.id)"
            let isDl = downloadedSet.contains(dlKey)
            let item = CPListItem(
                text: BayaanCarSnapshotController.surahRowTitle(surah, language: lang),
                detailText: BayaanCarSnapshotController.reciterSurahDetail(
                    surah,
                    isDownloaded: isDl,
                    downloadedLabel: downloadedLabel,
                    language: lang
                )
            )
            let img = BayaanCarArtworkCache.shared.image(
                for: .surah(surahId: surah.id),
                isDark: isDarkStyle,
                controller: activeController
            ) { [weak item] loaded in
                item?.setImage(loaded)
            }
            item.setImage(img)
            item.handler = { [weak self] _, completion in
                guard let self else {
                    completion()
                    return
                }
                let req = CarPlayRequestModel.surah(
                    reciterId: reciter.id,
                    rewayatId: rewayah.id,
                    surahId: surah.id,
                    startAt: nil
                )
                self.activeController?.execute(playRequest: req)
                self.pushNowPlayingTemplate()
                completion()
            }
            return item
        }
        if !items.isEmpty {
            items.insert(makeReciterCard(reciter, rewayah: rewayah), at: 0)
        }
        let template = CPListTemplate(title: reciter.name, sections: [CPListSection(items: items)])
        pushSafely(template)
    }

    /// Who is being listed, with picture and rewayah. Not a button.
    private func makeReciterCard(_ reciter: CarReciterModel, rewayah: CarRewayahModel) -> CPListItem {
        let card = CPListItem(text: reciter.name, detailText: rewayah.name)
        let img = BayaanCarArtworkCache.shared.image(
            for: reciter.artwork,
            isDark: isDarkStyle,
            controller: activeController,
            reciterName: reciter.name
        ) { [weak card] loaded in
            card?.setImage(loaded)
        }
        card.setImage(img)
        card.handler = { _, completion in completion() }
        return card
    }

    private func pushSurahReciters(surahId: UInt16, snapshot builtSnapshot: CarSnapshotModel) {
        let snapshot = currentSnapshot(builtSnapshot)
        let matchedSurah = snapshot.surahs.first(where: { $0.id == surahId })
        let surahTitle: String = {
            if let matchedSurah {
                return (carLanguage == .ar && !matchedSurah.nameArabic.isEmpty) ? matchedSurah.nameArabic : matchedSurah.name
            }
            return BayaanPlayerStudyL10n.surahNumberLabel(surahId, engine: carEngine, language: carLanguage)
        }()
        let downloadedSet = Set(snapshot.downloadedKeys)

        let matching = snapshot.reciters.filter { reciter in
            reciter.rewayat.contains { $0.surahIds.isEmpty || $0.surahIds.contains(surahId) }
        }
        let candidates = matching.isEmpty ? snapshot.reciters : matching

        let items: [CPListItem] = candidates.compactMap { reciter -> CPListItem? in
            guard let rewayah = reciter.rewayat.first(where: {
                $0.surahIds.isEmpty || $0.surahIds.contains(surahId)
            }) ?? reciter.rewayat.first else { return nil }

            let dlKey = activeController?.downloadKey(
                reciterId: reciter.id,
                rewayatId: rewayah.id,
                surahId: surahId
            ) ?? "\(reciter.id):\(rewayah.id):\(surahId)"
            let isDl = downloadedSet.contains(dlKey)
            let detail = isDl ? "↓ \(rewayah.name)" : rewayah.name

            let item = CPListItem(text: reciter.name, detailText: detail)
            let img = BayaanCarArtworkCache.shared.image(
                for: reciter.artwork,
                isDark: isDarkStyle,
                controller: activeController,
                reciterName: reciter.name
            ) { [weak item] loaded in
                item?.setImage(loaded)
            }
            item.setImage(img)
            playSurahOnTap(item, reciterId: reciter.id, rewayatId: rewayah.id, surahId: surahId)
            return item
        }

        var sections: [CPListSection] = []
        if let shortcut = BayaanCarSnapshotController.surahShortcut(surahId: surahId, in: snapshot) {
            let row = makeShortcutItem(shortcut, surahId: surahId, downloaded: downloadedSet)
            sections.append(CPListSection(items: [row]))
        }
        if !items.isEmpty {
            sections.append(
                CPListSection(
                    items: items,
                    header: t("sheets:selectReciter.title", en: "Select Reciter", ar: "اختيار القارئ"),
                    sectionIndexTitle: nil
                )
            )
        }
        let template = CPListTemplate(title: surahTitle, sections: sections)
        pushSafely(template)
    }

    private func makeShortcutItem(
        _ shortcut: (reciter: CarReciterModel, rewayah: CarRewayahModel),
        surahId: UInt16,
        downloaded: Set<String>
    ) -> CPListItem {
        let reciterId = shortcut.reciter.id
        let rewayatId = shortcut.rewayah.id
        let title = BayaanPlayerStudyL10n.tWith(
            "native:car.playWith",
            params: [TranslationParam(key: "name", value: shortcut.reciter.name)],
            engine: carEngine,
            language: carLanguage,
            en: "Play with {{name}}",
            ar: "تشغيل بصوت {{name}}"
        )
        let dlKey = activeController?.downloadKey(reciterId: reciterId, rewayatId: rewayatId, surahId: surahId)
            ?? "\(reciterId):\(rewayatId):\(surahId)"
        let name = shortcut.rewayah.name
        let detail = downloaded.contains(dlKey) ? "↓ \(name)" : name
        let item = CPListItem(text: title, detailText: detail, image: UIImage(systemName: "play.circle.fill"))
        playSurahOnTap(item, reciterId: reciterId, rewayatId: rewayatId, surahId: surahId)
        return item
    }

    private func playSurahOnTap(_ item: CPListItem, reciterId: String, rewayatId: String, surahId: UInt16) {
        item.handler = { [weak self] _, completion in
            guard let self else {
                completion()
                return
            }
            let req = CarPlayRequestModel.surah(
                reciterId: reciterId,
                rewayatId: rewayatId,
                surahId: surahId,
                startAt: nil
            )
            self.activeController?.execute(playRequest: req)
            self.pushNowPlayingTemplate()
            completion()
        }
    }

    private func pushNowPlayingTemplate() {
        configureNowPlayingTemplate()
        guard let interfaceController else { return }
        // CarPlay raises when a template that is already in the stack is pushed again.
        if interfaceController.templates.contains(where: { $0 === CPNowPlayingTemplate.shared }) {
            popToNowPlaying()
            return
        }
        if interfaceController.templates.count >= Self.maxTemplateDepth {
            interfaceController.popToRootTemplate(animated: false) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.interfaceController?.pushTemplate(CPNowPlayingTemplate.shared, animated: true) { _, _ in }
                }
            }
        } else {
            // Without a completion handler a failed push (a quick second tap) raises.
            interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true) { _, _ in }
        }
    }

    private func pushSafely(_ template: CPTemplate) {
        guard let interfaceController else { return }
        if interfaceController.templates.count >= Self.maxTemplateDepth {
            interfaceController.popTemplate(animated: false) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.interfaceController?.pushTemplate(template, animated: true, completion: nil)
                }
            }
        } else {
            interfaceController.pushTemplate(template, animated: true, completion: nil)
        }
    }

    // MARK: - CPNowPlayingTemplate & Observer (Rate via Rust, Repeat, Dynamic Heart, Up Next, Reciter Drilldown)

    private func configureNowPlayingTemplate() {
        let nowPlaying = CPNowPlayingTemplate.shared
        let center = MPRemoteCommandCenter.shared()
        let player = Self.activePlayer
        let currentTrack = player?.playbackState.currentTrack
        let isLoved = currentTrack.map { player?.isTrackLoved($0.id) ?? false } ?? false

        // Keep CarPlay remote command state synchronized (`CarNowPlaying.swift:103-141`).
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        if !center.nextTrackCommand.isEnabled {
            center.nextTrackCommand.isEnabled = true
        }
        if !center.previousTrackCommand.isEnabled {
            center.previousTrackCommand.isEnabled = true
        }
        center.changePlaybackRateCommand.supportedPlaybackRates = Self.supportedPlaybackRates
        center.changePlaybackRateCommand.isEnabled = true

        let mpRepeat: MPRepeatType = switch player?.playbackState.repeatMode ?? .off {
        case .one: .one
        case .all: .all
        case .off, .ayahRange: .off
        }
        center.changeRepeatModeCommand.currentRepeatType = mpRepeat
        center.changeRepeatModeCommand.isEnabled = true

        if let playbackRate = player.map({ Double($0.playbackState.playbackRate) }),
           playbackRate > 0,
           playbackRate != rateShown
        {
            rateShown = playbackRate
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = playbackRate
            if player?.isActivelyPlaying == true {
                info[MPNowPlayingInfoPropertyPlaybackRate] = playbackRate
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }

        nowPlaying.isUpNextButtonEnabled = !(player?.queueTracks.isEmpty ?? true)
        nowPlaying.upNextTitle = t("player:queue.upNext", en: "Up Next", ar: "التالي")
        nowPlaying.isAlbumArtistButtonEnabled = !(currentTrack?.reciterId ?? "").isEmpty

        guard lovedShown != isLoved else { return }
        lovedShown = isLoved

        let rateButton = CPNowPlayingPlaybackRateButton { [weak self] _ in
            guard let self, let player = Self.activePlayer else { return }
            let currentRate = Double(player.playbackState.playbackRate)
            let nextRate = self.activeController?.nextPlaybackRate(currentRate) ?? 1.0
            player.setPlaybackRate(Float(nextRate))
            self.rateShown = nil
            self.configureNowPlayingTemplate()
        }

        let repeatButton = CPNowPlayingRepeatButton { [weak self] _ in
            Self.activePlayer?.cycleRepeatMode()
            self?.configureNowPlayingTemplate()
        }

        let heartName = isLoved ? "heart.fill" : "heart"
        let heartImage = (UIImage(systemName: heartName) ?? UIImage()).withRenderingMode(.alwaysTemplate)
        let loveButton = CPNowPlayingImageButton(image: heartImage) { [weak self] _ in
            Self.activePlayer?.toggleLoveCurrentTrack()
            self?.lovedShown = nil
            self?.configureNowPlayingTemplate()
        }

        nowPlaying.updateNowPlayingButtons([rateButton, repeatButton, loveButton])
    }

    public nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        Task { @MainActor [weak self] in
            self?.handleNowPlayingUpNextTapped()
        }
    }

    public nonisolated func nowPlayingTemplateAlbumArtistButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        Task { @MainActor [weak self] in
            self?.handleNowPlayingAlbumArtistTapped()
        }
    }

    private func handleNowPlayingUpNextTapped() {
        guard let interfaceController, let player = Self.activePlayer else { return }
        if let existing = upNextTemplate,
           interfaceController.templates.contains(where: { $0 === existing })
        {
            return
        }
        let sections = buildUpNextSections(player: player)
        let upNext = CPListTemplate(title: t("player:queue.upNext", en: "Up Next", ar: "التالي"), sections: sections)
        upNextKey = Self.makeUpNextKey(player: player)
        upNextTemplate = upNext

        if interfaceController.templates.count + 1 > Self.maxTemplateDepth {
            interfaceController.popToRootTemplate(animated: false) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self, let ic = self.interfaceController else { return }
                    ic.pushTemplate(CPNowPlayingTemplate.shared, animated: false) { [weak self] _, _ in
                        Task { @MainActor [weak self] in
                            self?.interfaceController?.pushTemplate(upNext, animated: true, completion: nil)
                        }
                    }
                }
            }
        } else {
            interfaceController.pushTemplate(upNext, animated: true, completion: nil)
        }
    }

    private func refreshUpNextIfVisible() {
        guard let template = upNextTemplate,
              let player = Self.activePlayer,
              interfaceController?.templates.contains(where: { $0 === template }) == true
        else {
            return
        }
        let nextKey = Self.makeUpNextKey(player: player)
        guard nextKey != upNextKey else { return }
        upNextKey = nextKey
        template.updateSections(buildUpNextSections(player: player))
    }

    private static func makeUpNextKey(player: BayaanAudioPlayer) -> String {
        let tracksSig = player.queueTracks.map { "\($0.id)|\($0.title)|\($0.artist)" }.joined(separator: "\n")
        return "\(tracksSig)#\(player.playbackState.queueIndex)"
    }

    /// Two-section Up Next template matching `CarNowPlaying.swift:203-226` ("Now playing" + "Next",
    /// clamped to `CPListTemplate.maximumItemCount` with `.trailing` playing indicator & surah artwork).
    private func buildUpNextSections(player: BayaanAudioPlayer) -> [CPListSection] {
        let queue = player.queueTracks
        guard !queue.isEmpty else {
            let emptyLabel = t("common:status.empty", en: "Nothing here yet", ar: "لا يوجد شيء هنا بعد")
            return [CPListSection(items: [CPListItem(text: emptyLabel, detailText: nil)])]
        }
        let current = min(max(Int(player.playbackState.queueIndex), 0), queue.count - 1)
        let end = min(queue.count, current + CPListTemplate.maximumItemCount)

        func makeRow(_ index: Int) -> CPListItem {
            let track = queue[index]
            let title = BayaanPlayerStudyL10n.localizedTrackTitle(track, engine: carEngine, language: carLanguage)
            let artist = BayaanPlayerStudyL10n.localizedTrackArtist(track, engine: carEngine, language: carLanguage)
            let item = CPListItem(text: title, detailText: artist)
            if let surahId = track.surah {
                let initialImg = BayaanCarArtworkCache.shared.image(
                    for: .surah(surahId: surahId),
                    isDark: isDarkStyle,
                    controller: activeController
                ) { [weak item] loaded in
                    item?.setImage(loaded)
                }
                item.setImage(initialImg)
            }
            item.isPlaying = (index == current)
            item.playingIndicatorLocation = .trailing
            item.handler = { [weak self] _, completion in
                player.jumpToQueueIndex(index, autoPlay: true)
                self?.popToNowPlaying()
                completion()
            }
            return item
        }

        var sections = [
            CPListSection(
                items: [makeRow(current)],
                header: t("player:queue.nowPlaying", en: "Now Playing", ar: "قيد التشغيل"),
                sectionIndexTitle: nil
            ),
        ]
        if current + 1 < end {
            let nextItems = ((current + 1) ..< end).map(makeRow)
            sections.append(
                CPListSection(
                    items: nextItems,
                    header: t("player:queue.upNext", en: "Up Next", ar: "التالي"),
                    sectionIndexTitle: nil
                )
            )
        }
        return sections
    }

    private func popToNowPlaying() {
        guard let interfaceController else { return }
        let nowPlaying = CPNowPlayingTemplate.shared
        guard interfaceController.templates.contains(where: { $0 === nowPlaying }),
              interfaceController.topTemplate !== nowPlaying
        else { return }
        interfaceController.pop(to: nowPlaying, animated: true) { _, _ in }
    }

    private func handleNowPlayingAlbumArtistTapped() {
        guard let interfaceController,
              let reciterId = Self.activePlayer?.playbackState.currentTrack?.reciterId,
              let snapshot = activeController?.latestSnapshot ?? activeController?.refreshSnapshot(forceNotify: false),
              let reciter = snapshot.reciters.first(where: { $0.id == reciterId })
        else { return }
        if let existing = interfaceController.templates.first(where: { ($0 as? CPListTemplate)?.title == reciter.name }) {
            interfaceController.pop(to: existing, animated: true, completion: nil)
            return
        }
        pushReciter(reciter, snapshot: snapshot)
    }
}
#endif
