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

    /// A reading theme picked in a sheet. It is set before the mode, which else picks a theme of its own.
    func syncReadingTheme(_ nextTheme: BayaanReadingTheme) {
        transientDeepLinkTheme = nil
        if settingsStore.readingTheme != nextTheme {
            settingsStore.readingTheme = nextTheme
        }
        if themeMode != nextTheme.themeMode {
            themeMode = nextTheme.themeMode
        }
    }

    func jumpToVerse(_ verseKey: VerseKey) {
        openVerse(verseKey, savedRewayah: nil)
    }

    /// An ayah found by its text; `positions` are the 1-based positions of its matched words.
    func openQuranHit(_ verseKey: VerseKey, positions: [UInt32]) {
        openVerse(verseKey, savedRewayah: nil, flashWords: positions.compactMap { UInt16(exactly: $0) })
    }

    /// Repeat on a verse of the full player: the reader opens there with its playback options, for the
    /// reciter of the player's track. `unitKey` is the verse's number in the track's rewayah.
    func openMushafPlayerOptions(at verseKey: VerseKey, unitKey: String?) {
        let track = player.playbackState.currentTrack
        openVerse(
            verseKey,
            savedRewayah: nil,
            playerOptions: MushafPlayerOptionsRequest(
                reciterId: track?.reciterId,
                rewayahId: track?.rewayahId,
                unitKey: unitKey
            )
        )
    }

    /// Play from Here in Which Ayah with no reciter chosen for the reader: its playback options ask for one.
    func chooseReciterToPlay(from verseKey: VerseKey) {
        openVerse(
            verseKey,
            savedRewayah: nil,
            playerOptions: MushafPlayerOptionsRequest(reciterId: nil, rewayahId: nil)
        )
    }

    func openSavedVerse(_ request: SavedVerseOpenRequest) {
        openVerse(request.verseKey, savedRewayah: request.rewayahId, savedAnchor: request.anchor)
    }

    /// Opens the first page of a surah without marking a verse.
    func openSurah(_ surahId: UInt16) {
        openVerse(VerseKey(surah: surahId, ayah: 1), savedRewayah: nil, asSurahStart: true)
    }

    private func openVerse(
        _ verseKey: VerseKey,
        savedRewayah: RewayahId?,
        savedAnchor: String? = nil,
        flashWords: [UInt16] = [],
        asSurahStart: Bool = false,
        playerOptions: MushafPlayerOptionsRequest? = nil
    ) {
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
        mushafDeepLinkTarget = RootLinks.readerTarget(
            verseKey,
            page: resolvedPage,
            readingMode: settingsStore.readingMode,
            savedRewayah: savedRewayah,
            savedAnchor: savedAnchor,
            flashWords: flashWords,
            asSurahStart: asSurahStart,
            playerOptions: playerOptions
        )
        showMushafModal = true
    }
}
