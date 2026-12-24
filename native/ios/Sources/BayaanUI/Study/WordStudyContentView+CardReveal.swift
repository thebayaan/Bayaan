import BayaanCoreModels
import SwiftUI

/// Where the word card's top edge is in the scroll view. Not observed: a scroll draws nothing again.
final class WordCardTop {
    var minY: CGFloat = 0
}

extension WordStudyContentView {
    // MARK: - Scrolling back to the card after a step (`WordStudyContent.tsx`, `revealCard`)

    private static var cardID: String { "word_study_card" }
    private static var scrollSpace: String { "word_study_scroll" }

    var trackedWordCard: some View {
        focusedWordCard
            .background(
                GeometryReader { geometry in
                    Color.clear.onChange(of: geometry.frame(in: .named(Self.scrollSpace)).minY, initial: true) { _, top in
                        cardTop.minY = top
                    }
                }
            )
            .id(Self.cardID)
    }

    /// Another word's card starts at the top when the card's top edge was scrolled away.
    func cardRevealing<Content: View>(_ scroll: Content) -> some View {
        ScrollViewReader { proxy in
            scroll
                .coordinateSpace(.named(Self.scrollSpace))
                .onChange(of: store.selectedWordPosition) { _, _ in revealCard(proxy) }
                .onChange(of: store.verseKey) { _, _ in revealCard(proxy) }
        }
    }

    private func revealCard(_ proxy: ScrollViewProxy) {
        guard cardTop.minY < 0 else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            proxy.scrollTo(Self.cardID, anchor: .top)
        }
    }
}
