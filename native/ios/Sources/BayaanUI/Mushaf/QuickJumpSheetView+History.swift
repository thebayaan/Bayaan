import BayaanCoreModels
import SwiftUI

extension QuickJumpSheetView {
    // MARK: - Recent searches

    func recentSearches(theme: MushafReadingThemeSpec) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(t("reader:search.recentSearches", fallbackEn: "Recent searches", fallbackAr: "عمليات البحث الأخيرة"))
                    .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: activeLanguage))
                    .foregroundStyle(theme.text)
                Spacer()
                Button(action: clearSearchHistory) {
                    Text(t("common:actions.clear", fallbackEn: "Clear", fallbackAr: "مسح"))
                        .font(BayaanFont.ui(size: 12.5, weight: .medium, language: activeLanguage))
                        .foregroundStyle(theme.textSecondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("quick_jump_clear_history")
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(searchHistory.enumerated()), id: \.offset) { index, item in
                        historyChip(item, index: index, theme: theme)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func historyChip(
        _ item: MushafSearchHistoryItem,
        index: Int,
        theme: MushafReadingThemeSpec
    ) -> some View {
        Button {
            openHistoryItem(item)
            dismiss()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "clock")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.textSecondary)
                Text(historyLabel(item))
                    .font(BayaanFont.ui(size: 12, weight: .medium, language: activeLanguage))
                    .foregroundStyle(theme.text)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.sheetCardBackground, in: Capsule())
            .overlay(Capsule().stroke(theme.sheetCardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quick_jump_history_\(index)")
    }

    private func historyLabel(_ item: MushafSearchHistoryItem) -> String {
        let label = localizedDigits(item.label)
        guard item.needsHafsLabel(shown: store.rewayah) else { return label }
        return "\(label) · \(store.localizedShortRewayahLabel(.hafs))"
    }

    private func openHistoryItem(_ item: MushafSearchHistoryItem) {
        let anchorUnits = item.anchorSurah.map { self.units(forSurah: $0) } ?? []
        switch item.destination(rewayah: store.rewayah, units: anchorUnits) {
        case .verse(let verseKey):
            openFoundVerse(verseKey, words: item.flashWords(of: verseKey))
        case .target(let target):
            store.openSearchTarget(target)
        case .pageOfVerse(let verseKey):
            store.jumpToVerse(verseKey)
        case .page(let page):
            store.jumpToPage(page)
        case .surah(let surahId):
            store.jumpToSurah(surahId)
        case nil:
            break
        }
    }

    /// Flashes a verse with the words a search matched in it, as when it was found.
    private func openFoundVerse(_ verseKey: VerseKey, words: [UInt16]) {
        guard let first = words.first else {
            store.highlightSearchResult(verseKey: verseKey)
            return
        }
        store.flashVerse(verseKey, word: first, flashWords: words, units: units(forSurah: verseKey.surah))
    }

    private static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    /// Reads the saved list again: another window may have added to it.
    private func remember(_ item: MushafSearchHistoryItem) {
        let saved = MushafSearchHistoryItem.load(from: store.engine)
        searchHistory = MushafSearchHistoryItem.adding(item, to: saved)
        MushafSearchHistoryItem.save(searchHistory, to: store.engine, now: item.timestamp)
    }

    private func clearSearchHistory() {
        searchHistory = []
        MushafSearchHistoryItem.save([], to: store.engine, now: Self.nowMs())
    }

    private func historyItem(for result: QuickJumpResult) -> MushafSearchHistoryItem? {
        let label = localizedResultLabels(for: result).primary
        let now = Self.nowMs()
        switch result {
        case .surah(let surah, _, _, _):
            let name = localizedSurahName(surah)
            return MushafSearchHistoryItem(type: .surah, label: name, surahId: Int(surah.id), timestamp: now)
        case .verse:
            guard let target = navigationVerseTarget else { return nil }
            let name = target.rewayah == .hafs
                ? label
                : "\(label) · \(store.localizedShortRewayahLabel(target.rewayah))"
            return MushafSearchHistoryItem(target: target, label: name, timestamp: now)
        case .page(let page, _, _):
            return MushafSearchHistoryItem(type: .page, label: label, page: Int(page), timestamp: now)
        case .juz(let juz, let startPage, _, _):
            return MushafSearchHistoryItem(
                type: .juz,
                label: label,
                page: Int(startPage),
                juz: Int(juz),
                timestamp: now
            )
        case .hizb(_, let startPage, _, _):
            return MushafSearchHistoryItem(type: .page, label: label, page: Int(startPage), timestamp: now)
        }
    }

    func openHit(_ hit: SearchHit) {
        let target = MushafSearchVerses.hitTarget(
            verseKey: hit.verseKey,
            position: hit.matchedPositions.first ?? 1,
            rewayah: store.rewayah,
            units: units(forSurah: hit.verseKey.surah)
        )
        // Without a verse to name (its verses still load) there is nothing to list.
        if let target {
            let flash = MushafSearchHistoryItem.Flash(
                verseKey: hit.verseKey.keyString,
                positions: hit.matchedPositions
            )
            remember(MushafSearchHistoryItem(
                target: target,
                label: hitLabel(hit),
                flash: flash,
                timestamp: Self.nowMs()
            ))
        }
        openFoundVerse(hit.verseKey, words: hit.matchedPositions.compactMap { UInt16(exactly: $0) })
    }

    func applyResult(_ result: QuickJumpResult) {
        if let item = historyItem(for: result) { remember(item) }
        switch result {
        case .surah(let surah, _, _, _):
            store.jumpToSurah(surah.id)
        case .verse(let vk, _, _, _):
            if let target = navigationVerseTarget {
                store.openSearchTarget(target)
            } else {
                store.highlightSearchResult(verseKey: vk)
            }
        case .page(let p, _, _):
            store.jumpToPage(p)
        case .juz(let j, _, _, _):
            store.jumpToJuz(j)
        case .hizb(let h, _, _, _):
            store.jumpToHizb(h)
        }
    }
}
