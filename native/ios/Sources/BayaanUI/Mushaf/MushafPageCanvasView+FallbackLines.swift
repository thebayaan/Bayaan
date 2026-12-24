import BayaanCoreModels
import SwiftUI

extension MushafPageCanvasView {
    @ViewBuilder
    func fallbackSwiftUILines(
        size: CGSize,
        outerInset: CGFloat,
        innerInset: CGFloat,
        verticalInset: CGFloat,
        contentWidth: CGFloat,
        lineHeight: CGFloat,
        baseFontSize: CGFloat,
        mushafFont: Font,
        lines: [MushafLine]
    ) -> some View {
        ZStack {
            if showInnerPageBorder {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(themeSpec.border.opacity(0.65), lineWidth: 1.25)
                    .padding(outerInset)
            }

            if pageHasBookmark {
                BookmarkRibbonShape()
                    .fill(themeSpec.bookmarkRibbon.opacity(0.88))
                    .frame(width: 14, height: 24)
                    .position(x: size.width - 21, y: 12)
            }

            if isHizbStartPage && pageLayout.pageNumber > 2 {
                RubMarginStarView(color: themeSpec.ayahOrnament.opacity(0.75))
                    .frame(width: 12, height: 12)
                    .position(
                        x: pageLayout.pageNumber % 2 == 1 ? size.width - 10 : 10,
                        y: verticalInset + 14
                    )
            }

            VStack(spacing: 0) {
                if isShortCenteredPage { Spacer(minLength: 0) }
                ForEach(lines) { line in
                    lineView(
                        line: line,
                        lineHeight: lineHeight,
                        contentWidth: contentWidth,
                        baseFontSize: baseFontSize,
                        mushafFont: mushafFont
                    )
                    .frame(width: contentWidth, height: lineHeight)
                }
                if isShortCenteredPage { Spacer(minLength: 0) }
            }
            .padding(.horizontal, innerInset)
            .padding(.vertical, verticalInset)
        }
        .onTapGesture {
            onToggleChrome?()
        }
    }

    @ViewBuilder
    private func lineView(
        line: MushafLine,
        lineHeight: CGFloat,
        contentWidth: CGFloat,
        baseFontSize: CGFloat,
        mushafFont: Font
    ) -> some View {
        switch line.lineType {
        case .surahName:
            OrnamentalSurahBannerView(
                surahNumber: line.surahNumber,
                surahs: surahs,
                bannerDescriptor: decorations?.surahBanners.first { $0.lineNumber == line.lineNumber },
                lineHeight: lineHeight,
                contentWidth: contentWidth,
                baseFontSize: baseFontSize,
                mushafFont: mushafFont,
                themeSpec: themeSpec
            )

        case .basmallah:
            let resolvedBasmala = decorations?.basmalaMarkers.first(where: { $0.lineNumber == line.lineNumber })?.text
                ?? basmalaText
                ?? mushafBasmallahText
            BasmallahLineView(
                text: resolvedBasmala,
                font: mushafFont,
                lineHeight: lineHeight,
                themeSpec: themeSpec,
                isRecited: playingBasmalaSurah != nil && line.surahNumber == playingBasmalaSurah
            )

        case .ayah:
            ayahLineView(
                line: line,
                lineHeight: lineHeight,
                baseFontSize: baseFontSize,
                mushafFont: mushafFont
            )
        }
    }

    private func ayahLineView(
        line: MushafLine,
        lineHeight: CGFloat,
        baseFontSize: CGFloat,
        mushafFont: Font
    ) -> some View {
        let words = line.words
        let medallionSize = min(max(18, lineHeight * 0.62), 28)

        return HStack(spacing: line.isCentered ? 4 : 0) {
            if line.isCentered { Spacer(minLength: 0) }
            ForEach(words) { word in
                wordCell(
                    word: word,
                    lineHeight: lineHeight,
                    baseFontSize: baseFontSize,
                    medallionSize: medallionSize,
                    mushafFont: mushafFont
                )
                if !line.isCentered && word.id != words.last?.id {
                    Spacer(minLength: 2)
                }
            }
            if line.isCentered { Spacer(minLength: 0) }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchFlash: MushafSearchFlash {
        MushafSearchFlash(
            verse: searchHighlightedVerse,
            wordPosition: searchHighlightedWordPosition,
            words: searchHighlightedWords,
            wordIds: searchHighlightedWordIds
        )
    }

    @ViewBuilder
    private func wordCell(
        word: MushafWord,
        lineHeight: CGFloat,
        baseFontSize: CGFloat,
        medallionSize: CGFloat,
        mushafFont: Font
    ) -> some View {
        let isPlaying = verseBands.playing.contains(wordId: word.id, verseKey: word.verseKey)
        let isKaraoke = word.verseKey == activePlayingVerse && activeWordPosition == word.position && !word.isAyahEnd
        let isSelected = verseBands.selected.contains(wordId: word.id, verseKey: word.verseKey)
        let flash = searchFlash
        let isSearchFlash = flash.holds(wordId: word.id, verseKey: word.verseKey)
        let isSearchMatch = flash.matches(verseKey: word.verseKey, position: word.position, isAyahEnd: word.isAyahEnd)
        let highlightColor = verseBands.highlightColor(wordId: word.id, verseKey: word.verseKey)
        let isBookmarked = verseBands.bookmarked.contains(wordId: word.id, verseKey: word.verseKey)
        let isThemeZebra = themeZebraVerses.contains(word.verseKey)
        let isRewayahDiff = showRewayahDiffs && rewayah != .hafs
            && (rewayahDiffs?.wordDiffs.contains(where: { $0.wordId == word.id }) ?? false)
        let isFlaggedAyah = recitationFlaggedAyahs.contains(word.verseKey)
        let mistakeColor = themeSpec.isDark
            ? Color(.sRGB, red: 1.0, green: 0x6B / 255.0, blue: 0x6B / 255.0, opacity: 1.0)
            : Color(.sRGB, red: 0xD3 / 255.0, green: 0x2F / 255.0, blue: 0x2F / 255.0, opacity: 1.0)
        let flaggedAyahColor = mistakeColor.opacity(themeSpec.isDark ? 0.22 : 0.14)

        let recKey = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
        let recStatus = recitationWordStatuses[recKey] ?? .pending
        let wordMark = !word.isAyahEnd ? recitationMarks.first(where: {
            $0.kind != .added && $0.verseKey == word.verseKey && $0.wordPosition == word.position
        }) : nil
        let hasAddedMark = !word.isAyahEnd && recitationMarks.contains(where: {
            $0.kind == .added && $0.verseKey == word.verseKey && $0.wordPosition == word.position
        })
        // Never leak the unrecited `.current` word when `effectiveRecitationHideText == true`,
        // while keeping every word at or behind `recitationRevealedThrough` visible across pages.
        let isHidden = Self.isWordHiddenDuringRecitation(
            hideText: effectiveRecitationHideText,
            isAyahEnd: word.isAyahEnd,
            surah: word.verseKey.surah,
            ayah: word.verseKey.ayah,
            position1Based: word.position,
            revealedWords: recitationRevealedWords,
            revealedThrough: recitationRevealedThrough,
            wordStatus: recStatus
        )

        let bgColor: Color = {
            if isSelected {
                return themeSpec.selectedVerseFill
            } else if !word.isAyahEnd && recStatus == .current && !isHidden {
                return themeSpec.text.opacity(themeSpec.isDark ? 0.22 : 0.25)
            } else if !word.isAyahEnd && recStatus == .revealed {
                return themeSpec.text.opacity(themeSpec.isDark ? 0.05 : 0.06)
            } else if isKaraoke {
                return themeSpec.activeWordFill
            } else if isFlaggedAyah {
                return flaggedAyahColor
            } else if isPlaying {
                return themeSpec.activeVerseFill
            } else if isSearchFlash || isSearchMatch {
                return isSearchMatch ? themeSpec.searchMatchFill : themeSpec.selectedVerseFill
            } else if let highlightColor {
                return BayaanHighlightPalette.resolveCanvasColor(hexOrKey: highlightColor, isDark: themeSpec.isDark)
            } else if isBookmarked {
                return themeSpec.bookmarkHighlightFill
            } else if isThemeZebra {
                return themeSpec.themeZebraFill
            } else if isRewayahDiff {
                return themeSpec.rewayahDiffFill
            } else {
                return .clear
            }
        }()

        Group {
            if word.isAyahEnd {
                AyahMedallionView(
                    ayahNumber: Int(word.verseKey.ayah),
                    diameter: medallionSize,
                    isBookmarked: isBookmarked,
                    themeSpec: themeSpec
                )
            } else {
                let isMistakeActive = wordMark?.status == .mistake
                let isAllahWord = allahNameHighlightEnabled && allahNameWordKeys.contains(recKey)
                let wordColor = isMistakeActive
                    ? mistakeColor
                    : (isAllahWord ? allahNamePalette.color(isDark: themeSpec.isDark) : themeSpec.text)
                let allowTajweed = effectiveTajweedEnabled && !isAllahWord && !isMistakeActive
                let wordSpans = allowTajweed
                    ? (dataSource?.getWordTajweedSpans(
                        verseKey: word.verseKey,
                        wordPosition: word.position,
                        text: word.text,
                        darkMode: themeSpec.isDark
                    ) ?? [])
                    : []
                let attributed = TajweedSpanRenderer.attributedString(
                    text: word.text,
                    tajweedSpans: wordSpans,
                    defaultColor: wordColor,
                    isDarkMode: themeSpec.isDark,
                    tajweedEnabled: allowTajweed
                )
                Text(attributed)
                    .font(mushafFont)
                    .opacity((wordMark == nil && isHidden) ? 0 : 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, max(1, lineHeight * 0.04))
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(bgColor)
        )
        .overlay {
            if wordMark != nil || hasAddedMark {
                Canvas { context, size in
                    let dotWidth = max(1.5, baseFontSize * 0.07)
                    if wordMark != nil {
                        let y = size.height - dotWidth * 0.5
                        let startX = dotWidth
                        let endX = size.width - dotWidth
                        if endX > startX {
                            var line = Path()
                            line.move(to: CGPoint(x: startX, y: y))
                            line.addLine(to: CGPoint(x: endX, y: y))
                            context.stroke(
                                line,
                                with: .color(mistakeColor),
                                style: StrokeStyle(lineWidth: dotWidth, lineCap: .round, dash: [0.01, dotWidth * 2.2])
                            )
                        }
                    }
                    if hasAddedMark {
                        let half = baseFontSize * 0.10
                        let caretH = baseFontSize * 0.28
                        let cx = max(half, min(size.width - half, size.width - half))
                        let bottomY = size.height
                        let topY = max(0, bottomY - caretH)
                        var caret = Path()
                        caret.move(to: CGPoint(x: cx - half, y: bottomY))
                        caret.addLine(to: CGPoint(x: cx, y: topY))
                        caret.addLine(to: CGPoint(x: cx + half, y: bottomY))
                        context.stroke(
                            caret,
                            with: .color(mistakeColor),
                            style: StrokeStyle(lineWidth: dotWidth, lineCap: .round, lineJoin: .round)
                        )
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        // Exact `origin/develop` parity: single tap checks non-added mark first, then `.added`, else toggles immersive.
        .onTapGesture {
            let hit = recitationMarks.first(where: {
                $0.kind != .added && $0.verseKey == word.verseKey && $0.wordPosition == word.position
            }) ?? recitationMarks.first(where: {
                $0.kind == .added && $0.verseKey == word.verseKey && $0.wordPosition == word.position
            })
            if let mark = hit {
                onTapRecitationMark?(mark)
            } else {
                onToggleChrome?()
            }
        }
        .onLongPressGesture(minimumDuration: 0.40) {
            if let start = onDragSelectStart {
                if start(word.id, word.verseKey) {
                    onDragSelectEnd?()
                }
            } else {
                onTapWord(word.verseKey, word.position)
            }
        }
    }
}

private struct RubMarginStarView: View {
    let color: Color

    var body: some View {
        ZStack {
            Rectangle()
                .stroke(color, lineWidth: 1)
            Rectangle()
                .stroke(color, lineWidth: 1)
                .rotationEffect(.degrees(45))
            Circle()
                .fill(color)
                .frame(width: 3, height: 3)
        }
    }
}

private struct BookmarkRibbonShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let notchY = rect.maxY - rect.width * 0.45
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: notchY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
