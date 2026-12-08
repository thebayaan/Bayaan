import ExpoModulesCore
import Foundation

public final class BayaanCoreModule: Module {
    public func definition() -> ModuleDefinition {
        Name("BayaanCore")

        Events(
            "onTilawaStateChange",
            "onTilawaWordUpdates",
            "onTilawaDownloadProgress"
        )

        OnCreate {
            let tilawa = BayaanTilawaSessionHost.shared
            tilawa.onStateEvent = { [weak self] payload in
                self?.sendEvent("onTilawaStateChange", payload)
            }
            tilawa.onWordUpdatesEvent = { [weak self] payload in
                self?.sendEvent("onTilawaWordUpdates", payload)
            }
            tilawa.onDownloadProgressEvent = { [weak self] payload in
                self?.sendEvent("onTilawaDownloadProgress", payload)
            }
#if targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["BAYAAN_SIM_SELF_TEST"] == "1" {
                DispatchQueue.global(qos: .userInitiated).async {
                    let host = BayaanCoreEngineHost.shared
                    let t0 = CFAbsoluteTimeGetCurrent()
                    let warm = host.warmup()
                    let warmMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
                    NSLog("[BayaanCoreSelfTest] WARMUP %.1fms -> %@", warmMs, "\(warm)")

                    let t1 = CFAbsoluteTimeGetCurrent()
                    host.searchQuranAsync(query: "الرحمن", limit: 20, offset: 0) { hits in
                        let ms = (CFAbsoluteTimeGetCurrent() - t1) * 1000.0
                        let first = hits.first?["verseKey"] as? String ?? "none"
                        let firstPage = hits.first?["pageNumber"] as? Int ?? 0
                        NSLog("[BayaanCoreSelfTest] SEARCH_AR(الرحمن) %.2fms hits=%d first=%@ page=%d", ms, hits.count, first, firstPage)
                    }

                    let t1b = CFAbsoluteTimeGetCurrent()
                    host.searchQuranTextStructuredAsync(query: "الرحمن", limit: 6236) { res in
                        let ms = (CFAbsoluteTimeGetCurrent() - t1b) * 1000.0
                        let ayahs = res["ayahCount"] as? Int ?? 0
                        let occs = res["occurrenceCount"] as? Int ?? 0
                        let kind = res["kind"] as? String ?? "?"
                        NSLog("[BayaanCoreSelfTest] SEARCH_STRUCTURED(الرحمن) %.2fms kind=%@ ayahs=%d occs=%d", ms, kind, ayahs, occs)
                    }

                    let t1c = CFAbsoluteTimeGetCurrent()
                    host.getQuranRootsAsync { roots in
                        let ms = (CFAbsoluteTimeGetCurrent() - t1c) * 1000.0
                        NSLog("[BayaanCoreSelfTest] QURAN_ROOTS %.2fms count=%d", ms, roots.count)
                        if let firstId = roots.first?["id"] as? Int {
                            let t1d = CFAbsoluteTimeGetCurrent()
                            host.searchQuranRootLemmasAsync(rootId: firstId) { lemmas in
                                let lms = (CFAbsoluteTimeGetCurrent() - t1d) * 1000.0
                                NSLog("[BayaanCoreSelfTest] ROOT_LEMMAS(id=%d) %.2fms count=%d", firstId, lms, lemmas.count)
                            }
                        }
                    }

                    let t2 = CFAbsoluteTimeGetCurrent()
                    host.searchQuranAsync(query: "mercy", limit: 20, offset: 0) { hits in
                        let ms = (CFAbsoluteTimeGetCurrent() - t2) * 1000.0
                        let first = hits.first?["verseKey"] as? String ?? "none"
                        let firstPage = hits.first?["pageNumber"] as? Int ?? 0
                        NSLog("[BayaanCoreSelfTest] SEARCH_EN(mercy) %.2fms hits=%d first=%@ page=%d", ms, hits.count, first, firstPage)
                    }

                    host.parseNavigationAsync(input: "2:255", scriptRaw: "madani_1421") { nav in
                        NSLog("[BayaanCoreSelfTest] NAV(2:255) -> %@", "\(nav ?? [:])")
                    }
                    host.parseNavigationAsync(input: "juz 30", scriptRaw: "madani_1421") { nav in
                        NSLog("[BayaanCoreSelfTest] NAV(juz 30) -> %@", "\(nav ?? [:])")
                    }

                    let tilawaSt = BayaanTilawaSessionHost.shared.getStatus()
                    NSLog("[BayaanCoreSelfTest] TILAWA_STATUS ort=%@ coreReady=%@ coreBytes=%@",
                          "\(tilawaSt["isOrtAvailable"] ?? false)",
                          "\(tilawaSt["isCoreReady"] ?? false)",
                          "\(tilawaSt["coreTotalBytes"] ?? 0)")
                }
            }
#endif
        }

        OnDestroy {
            let tilawa = BayaanTilawaSessionHost.shared
            tilawa.stopSession()
            tilawa.onStateEvent = nil
            tilawa.onWordUpdatesEvent = nil
            tilawa.onDownloadProgressEvent = nil
        }

        Function("isAvailable") { () -> Bool in
            BayaanCoreEngineHost.shared.isDataBundlePresent
        }

        AsyncFunction("warmup") { (promise: Promise) in
            DispatchQueue.global(qos: .userInitiated).async {
                let report = BayaanCoreEngineHost.shared.warmup()
                promise.resolve(report)
            }
        }

        AsyncFunction("warmupMushaf") { (
            pages: [Int],
            script: String,
            rewayah: String,
            widthPx: Double,
            fontSizePx: Double,
            darkMode: Bool,
            tajweedEnabled: Bool,
            promise: Promise
        ) in
            let parsedScript = BayaanCoreEngineHost.parseScript(script)
            let parsedRewayah = BayaanCoreEngineHost.parseRewayah(rewayah)
            let maxPage = parsedScript == .indoPak ? 610 : 604
            let clampedPages = pages.map { UInt16(max(1, min(maxPage, $0))) }
            DispatchQueue.global(qos: .userInitiated).async {
                let report = BayaanCoreEngineHost.shared.warmupMushaf(
                    pages: clampedPages,
                    script: parsedScript,
                    rewayah: parsedRewayah,
                    widthPx: Float(max(100, widthPx)),
                    fontSizePx: Float(max(12, fontSizePx)),
                    darkMode: darkMode,
                    tajweedEnabled: tajweedEnabled
                )
                promise.resolve(report)
            }
        }

        Function("prefetchPages") { (
            pageNumber: Int,
            script: String,
            rewayah: String,
            widthPx: Double,
            fontSizePx: Double,
            darkMode: Bool,
            tajweedEnabled: Bool
        ) in
            let parsedScript = BayaanCoreEngineHost.parseScript(script)
            let parsedRewayah = BayaanCoreEngineHost.parseRewayah(rewayah)
            let maxPage = parsedScript == .indoPak ? 610 : 604
            let page = UInt16(max(1, min(maxPage, pageNumber)))
            BayaanCoreEngineHost.shared.prefetchNeighbors(
                around: page,
                script: parsedScript,
                rewayah: parsedRewayah,
                widthPx: Float(max(100, widthPx)),
                fontSizePx: Float(max(12, fontSizePx)),
                darkMode: darkMode,
                tajweedEnabled: tajweedEnabled
            )
        }

        AsyncFunction("searchQuran") { (query: String, limit: Int, offset: Int, promise: Promise) in
            BayaanCoreEngineHost.shared.searchQuranAsync(query: query, limit: limit, offset: offset) { hits in
                promise.resolve(hits)
            }
        }

        AsyncFunction("getQuranRoots") { (promise: Promise) in
            BayaanCoreEngineHost.shared.getQuranRootsAsync { roots in
                promise.resolve(roots)
            }
        }

        AsyncFunction("searchQuranRootLemmas") { (rootId: Int, promise: Promise) in
            BayaanCoreEngineHost.shared.searchQuranRootLemmasAsync(rootId: rootId) { lemmas in
                promise.resolve(lemmas)
            }
        }

        AsyncFunction("searchQuranTextStructured") { (query: String, limit: Int, promise: Promise) in
            BayaanCoreEngineHost.shared.searchQuranTextStructuredAsync(query: query, limit: limit) { result in
                promise.resolve(result)
            }
        }

        AsyncFunction("parseNavigation") { (input: String, script: String, promise: Promise) in
            BayaanCoreEngineHost.shared.parseNavigationAsync(input: input, scriptRaw: script) { result in
                promise.resolve(result)
            }
        }

        // MARK: - Tilawa v2.1 Follow-Along

        AsyncFunction("tilawaGetStatus") { () -> [String: Any] in
            BayaanTilawaSessionHost.shared.getStatus()
        }

        AsyncFunction("tilawaDownloadModels") { (includeJudge: Bool) async -> [String: Any] in
            await BayaanTilawaSessionHost.shared.downloadModels(includeJudge: includeJudge)
        }

        Function("tilawaCancelDownload") {
            BayaanTilawaSessionHost.shared.cancelDownload()
        }

        AsyncFunction("tilawaDeleteModels") { () -> [String: Any] in
            BayaanTilawaSessionHost.shared.deleteModels()
        }

        AsyncFunction("tilawaStartPageSession") { (pageNumber: Int, script: String, rewayah: String) async -> [String: Any] in
            await BayaanTilawaSessionHost.shared.startPageSession(
                pageNumber: pageNumber,
                scriptRaw: script,
                rewayahRaw: rewayah
            )
        }

        AsyncFunction("tilawaStopSession") { () in
            BayaanTilawaSessionHost.shared.stopSession()
        }

        // MARK: - Native Rust+ORT V1Engine Bridge (for RecitationTrackingService)

        AsyncFunction("tilawaLoadNativeV1") { (modelPath: String, refPath: String, judgePath: String?) async -> [String: Any] in
            await BayaanTilawaSessionHost.shared.loadNativeV1Engine(
                modelPath: modelPath,
                refPath: refPath,
                judgePath: judgePath
            )
        }

        AsyncFunction("tilawaStartNativeV1Range") { (fromSurah: Int, fromAyah: Int, toSurah: Int, toAyah: Int) async -> [String: Any] in
            await BayaanTilawaSessionHost.shared.startNativeV1Range(
                fromSurah: fromSurah,
                fromAyah: fromAyah,
                toSurah: toSurah,
                toAyah: toAyah
            )
        }

        AsyncFunction("tilawaFeedNativeV1PcmBase64") { (pcmBase64: String) async -> [String: Any] in
            await BayaanTilawaSessionHost.shared.feedNativeV1PcmBase64(pcmBase64)
        }

        AsyncFunction("tilawaFinishNativeV1Range") { () async -> [[String: Any]] in
            await BayaanTilawaSessionHost.shared.finishNativeV1Range()
        }

        AsyncFunction("tilawaUnloadNativeV1") { () async in
            await BayaanTilawaSessionHost.shared.unloadNativeV1Engine()
        }

        // MARK: - Native HarfBuzz CoreGraphics Mushaf View

        View(BayaanMushafPageExpoView.self) {
            Events(
                "onTapEmpty",
                "onVerseDragStart",
                "onVerseDragUpdate",
                "onVerseDragEnd",
                "onPageReady"
            )

            Prop("pageNumber") { (view: BayaanMushafPageExpoView, value: Int) in
                view.setPageNumber(value)
            }
            Prop("script") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setScript(value)
            }
            Prop("rewayah") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setRewayah(value)
            }
            Prop("textColor") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setTextColor(value)
            }
            Prop("dividerColor") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setDividerColor(value)
            }
            Prop("backgroundColorHex") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setBackgroundColorHex(value)
            }
            Prop("darkMode") { (view: BayaanMushafPageExpoView, value: Bool) in
                view.setDarkMode(value)
            }
            Prop("tajweedEnabled") { (view: BayaanMushafPageExpoView, value: Bool) in
                view.setTajweedEnabled(value)
            }
            Prop("arabicTextWeight") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setArabicTextWeight(value)
            }
            Prop("disableShortPageCentering") { (view: BayaanMushafPageExpoView, value: Bool) in
                view.setDisableShortPageCentering(value)
            }
            Prop("contentWidth") { (view: BayaanMushafPageExpoView, value: Double) in
                view.setContentWidth(value)
            }
            Prop("contentHeight") { (view: BayaanMushafPageExpoView, value: Double) in
                view.setContentHeight(value)
            }
            Prop("contentMarginLeft") { (view: BayaanMushafPageExpoView, value: Double) in
                view.setContentMarginLeft(value)
            }
            Prop("paddingTop") { (view: BayaanMushafPageExpoView, value: Double) in
                view.setPaddingTop(value)
            }
            Prop("paddingHorizontal") { (view: BayaanMushafPageExpoView, value: Double) in
                view.setPaddingHorizontal(value)
            }
            Prop("baseLineHeight") { (view: BayaanMushafPageExpoView, value: Double) in
                view.setBaseLineHeight(value)
            }
            Prop("selectedVerseKeys") { (view: BayaanMushafPageExpoView, value: [String]?) in
                view.setSelectedVerseKeys(value)
            }
            Prop("activePlayingVerseKey") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setActivePlayingVerseKey(value)
            }
            Prop("activeWordPosition") { (view: BayaanMushafPageExpoView, value: Int?) in
                view.setActiveWordPosition(value)
            }
            Prop("highlightsJson") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setHighlightsJson(value)
            }
            Prop("lineCharColorsJson") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setLineCharColorsJson(value)
            }
            Prop("lineHighlightsJson") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setLineHighlightsJson(value)
            }
            Prop("wordBackgroundsJson") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setWordBackgroundsJson(value)
            }
            Prop("recitationWordStatusesJson") { (view: BayaanMushafPageExpoView, value: String?) in
                view.setRecitationWordStatusesJson(value)
            }

            OnViewDidUpdateProps { (view: BayaanMushafPageExpoView) in
                view.didFinishUpdatingProps()
            }
        }

        // MARK: - 120Hz Native UIKit Horizontal Mushaf Pager

        View(BayaanMushafPagerExpoView.self) {
            ViewName("BayaanMushafPager")

            Events(
                "onPageChanged",
                "onTapEmpty",
                "onVerseDragStart",
                "onVerseDragUpdate",
                "onVerseDragEnd",
                "onPageReady"
            )

            Prop("initialPage") { (view: BayaanMushafPagerExpoView, value: Int) in
                view.setInitialPage(value)
            }
            Prop("targetPage") { (view: BayaanMushafPagerExpoView, value: Int) in
                view.setTargetPage(value)
            }
            Prop("scrollNonce") { (view: BayaanMushafPagerExpoView, value: Int) in
                view.setScrollNonce(value)
            }
            Prop("scrollAnimated") { (view: BayaanMushafPagerExpoView, value: Bool) in
                view.setScrollAnimated(value)
            }
            Prop("script") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setScript(value)
            }
            Prop("rewayah") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setRewayah(value)
            }
            Prop("darkMode") { (view: BayaanMushafPagerExpoView, value: Bool) in
                view.setDarkMode(value)
            }
            Prop("tajweedEnabled") { (view: BayaanMushafPagerExpoView, value: Bool) in
                view.setTajweedEnabled(value)
            }
            Prop("arabicTextWeight") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setArabicTextWeight(value)
            }
            Prop("isBookLayout") { (view: BayaanMushafPagerExpoView, value: Bool) in
                view.setIsBookLayout(value)
            }
            Prop("symmetricEdges") { (view: BayaanMushafPagerExpoView, value: Bool) in
                view.setSymmetricEdges(value)
            }
            Prop("centerShortPages") { (view: BayaanMushafPagerExpoView, value: Bool) in
                view.setCenterShortPages(value)
            }
            Prop("textColor") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setTextColor(value)
            }
            Prop("dividerColor") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setDividerColor(value)
            }
            Prop("labelColor") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setLabelColor(value)
            }
            Prop("borderColor") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setBorderColor(value)
            }
            Prop("cardColor") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setCardColor(value)
            }
            Prop("bgColor") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setBgColor(value)
            }
            Prop("edgeStripOuterColor") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setEdgeStripOuterColor(value)
            }
            Prop("edgeStripInnerColor") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setEdgeStripInnerColor(value)
            }
            Prop("pageWidth") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setPageWidth(value)
            }
            Prop("pageOffsetX") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setPageOffsetX(value)
            }
            Prop("contentWidth") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setContentWidth(value)
            }
            Prop("contentHeight") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setContentHeight(value)
            }
            Prop("baseLineHeight") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setBaseLineHeight(value)
            }
            Prop("paddingHorizontal") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setPaddingHorizontal(value)
            }
            Prop("paddingTop") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setPaddingTop(value)
            }
            Prop("safeAreaTop") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setSafeAreaTop(value)
            }
            Prop("labelTop") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setLabelTop(value)
            }
            Prop("pageNumberBottom") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setPageNumberBottom(value)
            }
            Prop("pageLabelsJson") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setPageLabelsJson(value)
            }
            Prop("pageOverlaysJson") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setPageOverlaysJson(value)
            }

            OnViewDidUpdateProps { (view: BayaanMushafPagerExpoView) in
                view.didFinishUpdatingProps()
            }
        }
    }
}
