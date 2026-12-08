import ExpoModulesCore
import Foundation

public final class BayaanCoreModule: Module {
    public func definition() -> ModuleDefinition {
        Name("BayaanCore")

        Events(
            "onTilawaStateChange",
            "onTilawaWordUpdates",
            "onTilawaDownloadProgress",
            "onNativeVerseAction",
            "onNativeMushafSearchAction",
            "onNativeReadingOptionEvent",
            "onNativePlayerOptionEvent",
            "onNativeAudioStateEvent",
            "onNativeRecitationSheetEvent",
            "onNativeTranslationsSettingsEvent",
            "onNativeMushafClosed"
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
            Task { @MainActor [weak self] in
                BayaanVerseActionsHost.shared.onActionEvent = { [weak self] payload in
                    self?.sendEvent("onNativeVerseAction", payload)
                }
                BayaanMushafSearchHost.shared.onSearchAction = { [weak self] payload in
                    self?.sendEvent("onNativeMushafSearchAction", payload)
                }
                BayaanReadingOptionsHost.shared.onOptionEvent = { [weak self] payload in
                    self?.sendEvent("onNativeReadingOptionEvent", payload)
                }
                BayaanMushafPlayerOptionsHost.shared.onPlayerOptionEvent = { [weak self] payload in
                    self?.sendEvent("onNativePlayerOptionEvent", payload)
                }
                BayaanMushafAudioEngine.shared.onStateEvent = { [weak self] payload in
                    self?.sendEvent("onNativeAudioStateEvent", payload)
                }
                BayaanRecitationSheetsHost.shared.onRecitationSheetEvent = { [weak self] payload in
                    self?.sendEvent("onNativeRecitationSheetEvent", payload)
                }
                BayaanTranslationsSettingsHost.shared.onSettingsEvent = { [weak self] payload in
                    self?.sendEvent("onNativeTranslationsSettingsEvent", payload)
                }
                BayaanMushafScreenHost.shared.onClosed = { [weak self] payload in
                    self?.sendEvent("onNativeMushafClosed", payload)
                }
            }
#if targetEnvironment(simulator)
            if let demoMode = ProcessInfo.processInfo.environment["BAYAAN_SIM_OPEN_DEMO"], !demoMode.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
                    Task { @MainActor in
                        switch demoMode {
                        case "mushaf":
                            BayaanMushafScreenHost.shared.present(raw: [
                                "page": 1,
                                "surahId": 1,
                            ])
                        case "mushaf_p3":
                            BayaanMushafScreenHost.shared.present(raw: [
                                "page": 3,
                                "surahId": 2,
                            ])
                        case "verse_actions":
                            BayaanVerseActionsHost.shared.present(raw: [
                                "verseKey": "2:44",
                                "surahNumber": 2,
                                "ayahNumber": 44,
                                "verseKeys": ["2:44"],
                                "surahName": "Al-Baqarah",
                                "verseRefText": "2:44",
                                "rewayah": "hafs",
                                "isDarkMode": false,
                                "textColor": "#1A1A1A",
                                "textSecondary": "#666666",
                                "accentColor": "#2E7D32",
                            ])
                        case "word_study":
                            BayaanVerseActionsHost.shared.present(raw: [
                                "verseKey": "1:4",
                                "surahNumber": 1,
                                "ayahNumber": 4,
                                "verseKeys": ["1:4"],
                                "surahName": "Al-Fatihah",
                                "verseRefText": "1:4",
                                "rewayah": "hafs",
                                "initialScreen": "words",
                                "isDarkMode": false,
                                "textColor": "#1A1A1A",
                                "textSecondary": "#666666",
                                "accentColor": "#2E7D32",
                            ])
                        case "search":
                            BayaanMushafSearchHost.shared.present(raw: [
                                "autoFocus": false,
                                "rewayah": "hafs",
                                "isDarkMode": false,
                                "textColor": "#1A1A1A",
                                "textSecondary": "#666666",
                                "accentColor": "#2E7D32",
                                "recentReads": [
                                    ["surahId": 1, "surahName": "Al-Fatihah", "page": 1],
                                    ["surahId": 2, "surahName": "Al-Baqarah", "page": 4],
                                ],
                                "bookmarks": [
                                    ["verseKey": "2:255", "surahName": "Al-Baqarah", "page": 42],
                                ],
                            ])
                        case "reading_options":
                            BayaanReadingOptionsHost.shared.present(raw: [
                                "context": "mushaf",
                                "viewMode": "mushaf",
                                "scrollDirection": "horizontal",
                                "pageLayout": "book",
                                "themeMode": "light",
                                "lightThemeId": "default",
                                "darkThemeId": "dark-default",
                                "arabicTextWeight": "normal",
                                "showTranslation": true,
                                "showTajweed": false,
                                "mushafRenderer": "dk_v2",
                                "rewayah": "hafs",
                                "accentColor": "#2B6CB0",
                                "translationLabel": "Saheeh International",
                            ])
                        case "player_options":
                            BayaanMushafPlayerOptionsHost.shared.present(raw: [
                                "currentPage": 6,
                                "pageStartSurah": 2,
                                "pageStartAyah": 30,
                                "pageEndSurah": 2,
                                "pageEndAyah": 37,
                                "rangeStartSurah": 2,
                                "rangeStartAyah": 30,
                                "rangeEndSurah": 2,
                                "rangeEndAyah": 37,
                                "selectedRewayatId": "demo-mishary",
                                "reciters": [
                                    [
                                        "rewayatId": "demo-mishary",
                                        "reciterId": "mishary",
                                        "reciterName": "Mishary Rashid Alafasy",
                                        "rewayahName": "Hafs",
                                        "style": "Murattal",
                                        "serverUrl": "https://server8.mp3quran.net/afs",
                                        "isFavorite": true,
                                    ],
                                ],
                                "verseRepeat": 1,
                                "rangeRepeat": 1,
                                "rate": 1.0,
                                "isDarkMode": false,
                            ])
                        case "share_verse":
                            BayaanVerseActionsHost.shared.present(raw: [
                                "verseKey": "2:30",
                                "surahNumber": 2,
                                "ayahNumber": 30,
                                "verseKeys": ["2:30"],
                                "surahName": "Al-Baqarah",
                                "verseRefText": "2:30",
                                "rewayah": "hafs",
                                "initialScreen": "share",
                                "isDarkMode": false,
                            ])
                        case "recitation_summary":
                            BayaanRecitationSheetsHost.shared.present(kind: "recitation-summary", raw: [
                                "rangeLabel": "Al-Baqarah 30–37",
                                "marks": [
                                    [
                                        "surah": 2,
                                        "ayah": 31,
                                        "word": 3,
                                        "totalWords": 13,
                                        "kind": "wrong",
                                        "status": "mistake",
                                        "surahName": "Al-Baqarah",
                                        "page": 6,
                                    ],
                                ],
                                "flags": [
                                    [
                                        "id": "f-1",
                                        "surah": 2,
                                        "ayah": 34,
                                        "kind": "skippedWord",
                                        "surahName": "Al-Baqarah",
                                        "page": 6,
                                    ],
                                ],
                                "isDarkMode": false,
                            ])
                        case "translations_settings":
                            BayaanTranslationsSettingsHost.shared.present(raw: [
                                "initialTab": "translations",
                                "selectedTranslationId": "saheeh",
                                "selectedTafseerId": "169",
                                "isDarkMode": false,
                            ])
                        default:
                            break
                        }
                    }
                }
            }
#endif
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
            Task { @MainActor in
                BayaanVerseActionsHost.shared.onActionEvent = nil
                BayaanMushafSearchHost.shared.onSearchAction = nil
                BayaanReadingOptionsHost.shared.onOptionEvent = nil
                BayaanMushafPlayerOptionsHost.shared.onPlayerOptionEvent = nil
                BayaanMushafAudioEngine.shared.onStateEvent = nil
                BayaanRecitationSheetsHost.shared.onRecitationSheetEvent = nil
                BayaanTranslationsSettingsHost.shared.onSettingsEvent = nil
                BayaanMushafScreenHost.shared.onClosed = nil
            }
        }

        Function("isAvailable") { () -> Bool in
#if targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["BAYAAN_FORCE_PURE_RN"] == "1" {
                return false
            }
#endif
            return BayaanCoreEngineHost.shared.isDataBundlePresent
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

        Function("tilawaHoldSession") { () in
            BayaanTilawaSessionHost.shared.holdSession()
        }

        Function("tilawaReleaseSession") { () in
            BayaanTilawaSessionHost.shared.releaseSession()
        }

        Function("tilawaSetMistakeHaptics") { (enabled: Bool) in
            BayaanTilawaSessionHost.shared.setMistakeHapticsEnabled(enabled)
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

        // MARK: - Pure Native SwiftUI Verse Actions, Word Study & Search Sheets

        Function("presentNativeVerseActions") { (payload: [String: Any]) -> Void in
            Task { @MainActor in
                BayaanVerseActionsHost.shared.present(raw: payload)
            }
        }

        Function("dismissNativeVerseActions") { () -> Void in
            Task { @MainActor in
                BayaanVerseActionsHost.shared.dismiss()
            }
        }

        Function("presentNativeMushafSearch") { (payload: [String: Any]) -> Void in
            Task { @MainActor in
                BayaanMushafSearchHost.shared.present(raw: payload)
            }
        }

        Function("dismissNativeMushafSearch") { () -> Void in
            Task { @MainActor in
                BayaanMushafSearchHost.shared.dismiss()
            }
        }

        // MARK: - Pure Native Reading Options, Audio Player, Share, Recitation & Translations Sheets

        Function("presentNativeReadingOptions") { (payload: [String: Any]) -> Void in
            Task { @MainActor in
                BayaanReadingOptionsHost.shared.present(raw: payload)
            }
        }

        Function("dismissNativeReadingOptions") { () -> Void in
            Task { @MainActor in
                BayaanReadingOptionsHost.shared.dismiss()
            }
        }

        Function("presentNativePlayerOptions") { (payload: [String: Any]) -> Void in
            Task { @MainActor in
                BayaanMushafPlayerOptionsHost.shared.present(raw: payload)
            }
        }

        Function("dismissNativePlayerOptions") { () -> Void in
            Task { @MainActor in
                BayaanMushafPlayerOptionsHost.shared.dismiss()
            }
        }

        Function("nativeAudioStart") { (payload: [String: Any]) -> Void in
            Task { @MainActor in
                let rewayatId = (payload["rewayatId"] as? String) ?? "hafs"
                let reciterName = (payload["reciterName"] as? String) ?? ""
                let serverUrl = (payload["serverUrl"] as? String) ?? ""
                let surah = (payload["surah"] as? Int) ?? 1
                let startAyah = (payload["startAyah"] as? Int) ?? 1
                let verseRepeat = (payload["verseRepeat"] as? Int) ?? 1
                let rangeRepeat = (payload["rangeRepeat"] as? Int) ?? 1
                let rate = Float((payload["rate"] as? Double) ?? 1.0)
                let rangeStart: BayaanVerseEndpoint? = {
                    if let s = payload["rangeStartSurah"] as? Int, let a = payload["rangeStartAyah"] as? Int {
                        return BayaanVerseEndpoint(surah: s, ayah: a)
                    }
                    return nil
                }()
                let rangeEnd: BayaanVerseEndpoint? = {
                    if let s = payload["rangeEndSurah"] as? Int, let a = payload["rangeEndAyah"] as? Int {
                        return BayaanVerseEndpoint(surah: s, ayah: a)
                    }
                    return nil
                }()
                BayaanMushafAudioEngine.shared.startPlayback(
                    rewayatId: rewayatId,
                    reciterName: reciterName,
                    serverUrl: serverUrl,
                    surah: surah,
                    startAyah: startAyah,
                    rangeStart: rangeStart,
                    rangeEnd: rangeEnd,
                    verseRepeat: verseRepeat,
                    rangeRepeat: rangeRepeat,
                    rate: rate
                )
            }
        }

        Function("nativeAudioPause") { () -> Void in
            Task { @MainActor in
                BayaanMushafAudioEngine.shared.pause()
            }
        }

        Function("nativeAudioResume") { () -> Void in
            Task { @MainActor in
                BayaanMushafAudioEngine.shared.resume()
            }
        }

        Function("nativeAudioStop") { () -> Void in
            Task { @MainActor in
                BayaanMushafAudioEngine.shared.stop()
            }
        }

        Function("nativeAudioSetRate") { (rate: Double) -> Void in
            Task { @MainActor in
                BayaanMushafAudioEngine.shared.setRate(Float(rate))
            }
        }

        Function("nativeAudioNextVerse") { () -> Void in
            Task { @MainActor in
                BayaanMushafAudioEngine.shared.nextVerse()
            }
        }

        Function("nativeAudioPreviousVerse") { () -> Void in
            Task { @MainActor in
                BayaanMushafAudioEngine.shared.previousVerse()
            }
        }

        Function("shareMushafPageNative") { (page: Int, isDarkMode: Bool) -> Void in
            Task { @MainActor in
                BayaanShareCardRenderer.shareMushafPageUrl(page: page, isDarkMode: isDarkMode)
            }
        }

        Function("presentNativeRecitationSheet") { (kind: String, payload: [String: Any]) -> Void in
            Task { @MainActor in
                BayaanRecitationSheetsHost.shared.present(kind: kind, raw: payload)
            }
        }

        Function("updateNativeRecitationPractice") { (payload: [String: Any]) -> Void in
            Task { @MainActor in
                BayaanRecitationSheetsHost.shared.updatePracticeState(raw: payload)
            }
        }

        Function("updateNativeWhichAyah") { (payload: [String: Any]) -> Void in
            Task { @MainActor in
                BayaanRecitationSheetsHost.shared.updateWhichAyahState(raw: payload)
            }
        }

        Function("dismissNativeRecitationSheet") { () -> Void in
            Task { @MainActor in
                BayaanRecitationSheetsHost.shared.dismiss()
            }
        }

        Function("presentNativeTranslationsSettings") { (payload: [String: Any]) -> Void in
            Task { @MainActor in
                BayaanTranslationsSettingsHost.shared.present(raw: payload)
            }
        }

        Function("updateNativeTranslationsProgress") { (
            kind: String,
            id: String,
            progress: Int,
            done: Bool,
            failed: Bool
        ) -> Void in
            Task { @MainActor in
                BayaanTranslationsSettingsHost.shared.updateProgress(
                    kind: kind,
                    id: id,
                    progress: progress,
                    done: done,
                    failed: failed
                )
            }
        }

        Function("dismissNativeTranslationsSettings") { () -> Void in
            Task { @MainActor in
                BayaanTranslationsSettingsHost.shared.dismiss()
            }
        }

        // MARK: - Standalone Zero-RN Native Mushaf Mini-App Entry Point

        Function("presentNativeMushaf") { (payload: [String: Any]) -> Void in
            Task { @MainActor in
                BayaanMushafScreenHost.shared.present(raw: payload)
            }
        }

        Function("dismissNativeMushaf") { () -> Void in
            Task { @MainActor in
                BayaanMushafScreenHost.shared.dismiss()
            }
        }

        Function("isNativeMushafPresented") { () -> Bool in
            if Thread.isMainThread {
                return MainActor.assumeIsolated { BayaanMushafScreenHost.shared.isPresented }
            }
            return DispatchQueue.main.sync {
                MainActor.assumeIsolated { BayaanMushafScreenHost.shared.isPresented }
            }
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
            Prop("scrollDirection") { (view: BayaanMushafPagerExpoView, value: String?) in
                view.setScrollDirection(value)
            }
            Prop("facingPages") { (view: BayaanMushafPagerExpoView, value: Bool) in
                view.setFacingPages(value)
            }
            Prop("facingGap") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setFacingGap(value)
            }
            Prop("contentTopInset") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setContentTopInset(value)
            }
            Prop("contentBottomInset") { (view: BayaanMushafPagerExpoView, value: Double) in
                view.setContentBottomInset(value)
            }

            OnViewDidUpdateProps { (view: BayaanMushafPagerExpoView) in
                view.didFinishUpdatingProps()
            }
        }

        // MARK: - Pure Native CoreGraphics QCF 1440 Mushaf Page View

        View(BayaanQCFPageExpoView.self) {
            ViewName("BayaanQCFPage")

            Events(
                "onTapEmpty",
                "onLongPressVerse",
                "onPageReady"
            )

            Prop("pageNumber") { (view: BayaanQCFPageExpoView, value: Int) in
                view.canvasView.pageNumber = max(1, min(604, value))
            }
            Prop("darkMode") { (view: BayaanQCFPageExpoView, value: Bool) in
                view.canvasView.darkMode = value
            }
            Prop("tajweedEnabled") { (view: BayaanQCFPageExpoView, value: Bool) in
                view.canvasView.tajweedEnabled = value
            }
            Prop("textColor") { (view: BayaanQCFPageExpoView, value: String?) in
                if let c = BayaanColorParser.parse(value) { view.canvasView.textColor = c }
            }
            Prop("dividerColor") { (view: BayaanQCFPageExpoView, value: String?) in
                if let c = BayaanColorParser.parse(value) { view.canvasView.dividerColor = c }
            }
            Prop("arabicTextWeight") { (view: BayaanQCFPageExpoView, value: String?) in
                view.canvasView.arabicTextWeight = value ?? "normal"
            }
            Prop("contentWidth") { (view: BayaanQCFPageExpoView, value: Double) in
                view.canvasView.contentWidth = CGFloat(max(120, value))
            }
            Prop("contentHeight") { (view: BayaanQCFPageExpoView, value: Double) in
                view.canvasView.contentHeight = CGFloat(max(80, value))
            }
            Prop("contentMarginLeft") { (view: BayaanQCFPageExpoView, value: Double) in
                view.canvasView.contentMarginLeft = CGFloat(max(0, value))
            }
            Prop("paddingTop") { (view: BayaanQCFPageExpoView, value: Double) in
                view.canvasView.paddingTop = CGFloat(max(0, value))
            }
            Prop("baseLineHeight") { (view: BayaanQCFPageExpoView, value: Double) in
                view.canvasView.baseLineHeight = CGFloat(max(16, value))
            }
            Prop("centerOpeningPages") { (view: BayaanQCFPageExpoView, value: Bool) in
                view.canvasView.centerOpeningPages = value
            }
            Prop("selectedVerseKeys") { (view: BayaanQCFPageExpoView, value: [String]?) in
                view.canvasView.selectedVerseKeys = Set(value ?? [])
            }
            Prop("activePlayingVerseKey") { (view: BayaanQCFPageExpoView, value: String?) in
                view.canvasView.activePlayingVerseKey = value
            }
            Prop("highlightsJson") { (view: BayaanQCFPageExpoView, value: String?) in
                view.setHighlightsJson(value)
            }
        }

        // MARK: - 120Hz Native UIKit Reading / List View

        View(BayaanReadingListExpoView.self) {
            ViewName("BayaanReadingList")

            Events(
                "onPageChanged",
                "onTapEmpty",
                "onOpenVerseActions"
            )

            Prop("scrollDirection") { (view: BayaanReadingListExpoView, value: String?) in
                view.setScrollDirection(value)
            }
            Prop("initialPage") { (view: BayaanReadingListExpoView, value: Int) in
                view.setInitialPage(value)
            }
            Prop("currentPage") { (view: BayaanReadingListExpoView, value: Int) in
                view.setCurrentPage(value)
            }
            Prop("targetPage") { (view: BayaanReadingListExpoView, value: Int) in
                view.setTargetPage(value)
            }
            Prop("scrollNonce") { (view: BayaanReadingListExpoView, value: Int) in
                view.setScrollNonce(value)
            }
            Prop("darkMode") { (view: BayaanReadingListExpoView, value: Bool) in
                view.setDarkMode(value)
            }
            Prop("isBookLayout") { (view: BayaanReadingListExpoView, value: Bool) in
                view.setIsBookLayout(value)
            }
            Prop("rewayah") { (view: BayaanReadingListExpoView, value: String?) in
                view.setRewayah(value)
            }
            Prop("script") { (view: BayaanReadingListExpoView, value: String?) in
                view.setScript(value)
            }
            Prop("selectedTranslationId") { (view: BayaanReadingListExpoView, value: String?) in
                view.setSelectedTranslationId(value)
            }
            Prop("showTranslation") { (view: BayaanReadingListExpoView, value: Bool) in
                view.setShowTranslation(value)
            }
            Prop("showTransliteration") { (view: BayaanReadingListExpoView, value: Bool) in
                view.setShowTransliteration(value)
            }
            Prop("showWBW") { (view: BayaanReadingListExpoView, value: Bool) in
                view.setShowWBW(value)
            }
            Prop("wbwShowTranslation") { (view: BayaanReadingListExpoView, value: Bool) in
                view.setWBWShowTranslation(value)
            }
            Prop("wbwShowTransliteration") { (view: BayaanReadingListExpoView, value: Bool) in
                view.setWBWShowTransliteration(value)
            }
            Prop("arabicFontSize") { (view: BayaanReadingListExpoView, value: Double) in
                view.setArabicFontSize(value)
            }
            Prop("translationFontSize") { (view: BayaanReadingListExpoView, value: Double) in
                view.setTranslationFontSize(value)
            }
            Prop("transliterationFontSize") { (view: BayaanReadingListExpoView, value: Double) in
                view.setTransliterationFontSize(value)
            }
            Prop("activePlayingVerseKey") { (view: BayaanReadingListExpoView, value: String?) in
                view.setActivePlayingVerseKey(value)
            }
            Prop("textColor") { (view: BayaanReadingListExpoView, value: String?) in
                view.setTextColor(value)
            }
            Prop("labelColor") { (view: BayaanReadingListExpoView, value: String?) in
                view.setLabelColor(value)
            }
            Prop("borderColor") { (view: BayaanReadingListExpoView, value: String?) in
                view.setBorderColor(value)
            }
            Prop("cardColor") { (view: BayaanReadingListExpoView, value: String?) in
                view.setCardColor(value)
            }
            Prop("bgColor") { (view: BayaanReadingListExpoView, value: String?) in
                view.setBgColor(value)
            }
            Prop("topInset") { (view: BayaanReadingListExpoView, value: Double) in
                view.setTopInset(value)
            }
            Prop("bottomInset") { (view: BayaanReadingListExpoView, value: Double) in
                view.setBottomInset(value)
            }
        }
    }
}
