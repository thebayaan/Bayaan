import BayaanCoreModels
import Foundation

#if os(iOS) && canImport(CarPlay)
import CarPlay
import CoreMedia
import UIKit

extension BayaanCarPlaySceneDelegate {
    // MARK: - Drill-Down Navigation (Respecting Apple's Max Template Stack Depth = 5)

    func makeListItem(from model: CarItemModel, snapshot: CarSnapshotModel) -> CPListItem {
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

    func handleCarItemSelection(_ item: CarItemModel, snapshot builtSnapshot: CarSnapshotModel) {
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

    func pushReciter(_ builtReciter: CarReciterModel, snapshot builtSnapshot: CarSnapshotModel) {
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

    func pushSurahReciters(surahId: UInt16, snapshot builtSnapshot: CarSnapshotModel) {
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
}
#endif
