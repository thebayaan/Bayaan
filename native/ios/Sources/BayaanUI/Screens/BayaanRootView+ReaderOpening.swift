import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension BayaanRootView {
    /// Call before `currentPage` changes to `page`.
    func rememberAskedSurah(_ surahId: UInt16, page: UInt16?) {
        let startPage = try? engine.pageForVerse(script: script, verseKey: VerseKey(surah: surahId, ayah: 1))
        guard let page, page == startPage else {
            askedSurah = nil
            return
        }
        askedSurah = AskedSurah(surahId: surahId, page: page)
        // An open reader that stays on its page reports no page change.
        if showMushafModal, page == currentPage {
            saveLastRead(page: page)
        }
    }

    func saveLastRead(page: UInt16) {
        if askedSurah?.page != page {
            askedSurah = nil
        }
        let kept = settingsStore.lastReadPage == page ? settingsStore.lastReadSurahId : nil
        let surahId = askedSurah?.surahId ?? kept ?? engine.lastReadSurahForPage(page, savedSurahId: nil)
        settingsStore.setLastRead(page: page, surahId: surahId)
    }

    func jumpToVerse(_ verseKey: VerseKey) {
        openVerse(verseKey, savedRewayah: nil)
    }

    func openSavedVerse(_ request: SavedVerseOpenRequest) {
        openVerse(request.verseKey, savedRewayah: request.rewayahId)
    }

    /// Opens the first page of a surah without marking a verse.
    func openSurah(_ surahId: UInt16) {
        openVerse(VerseKey(surah: surahId, ayah: 1), savedRewayah: nil, asSurahStart: true)
    }

    private func openVerse(_ verseKey: VerseKey, savedRewayah: RewayahId?, asSurahStart: Bool = false) {
        if !showMushafModal {
            transientDeepLinkTheme = nil
            transientDeepLinkRewayah = nil
        }
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        let resolvedPage = try? engine.pageForVerse(script: script, verseKey: verseKey)
        rememberAskedSurah(verseKey.surah, page: resolvedPage)
        if let resolvedPage {
            currentPage = resolvedPage
        }
        mushafDeepLinkTarget = MushafDeepLinkTarget(
            page: resolvedPage,
            verseKey: RootLinks.readerVerse(
                verseKey,
                asSurahStart: asSurahStart,
                page: resolvedPage,
                readingMode: settingsStore.readingMode
            ),
            focusWord: nil,
            rewayahHint: savedRewayah
        )
        showMushafModal = true
    }
}
