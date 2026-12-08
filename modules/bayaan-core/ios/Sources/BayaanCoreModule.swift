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
    }
}
