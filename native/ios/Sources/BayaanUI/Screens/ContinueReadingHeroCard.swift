import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Words on the reading hero (`SurahsHero.tsx`). The two stat labels are uppercased there by style.
enum SurahsHeroText {
    static func continueReading(engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        BayaanLocalizedText.t(
            engine,
            "home:hero.continueReading",
            language: language,
            en: "CONTINUE READING",
            ar: "متابعة القراءة"
        )
    }

    static func surahOfTheDay(engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        BayaanLocalizedText.t(
            engine,
            "home:hero.surahOfTheDay",
            language: language,
            en: "SURAH OF THE DAY",
            ar: "سورة اليوم"
        )
    }

    static func verses(engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        BayaanLocalizedText.t(engine, "home:hero.verses", language: language, en: "Verses", ar: "آيات").uppercased()
    }

    static func number(engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        BayaanLocalizedText.t(engine, "home:hero.number", language: language, en: "Number", ar: "الرقم").uppercased()
    }
}

// MARK: - ContinueReadingHero Card (`ContinueReadingHero.tsx` / `SurahsHero.tsx` 1:1)

struct ContinueReadingHeroCard: View {
    let surah: SurahMeta
    let kicker: String
    let resumePage: UInt16?
    let heroTheme: HeroColorThemeModel
    let meshPalette: BayaanMeshPalette
    let engine: any BayaanEngineProtocol
    let theme: BayaanTheme
    let language: LanguageCode
    let onTap: () -> Void
    let onPlayAudio: () -> Void

    var body: some View {
        let isDark = theme.isDarkMode
        let baseBg = Color(bayaanHex: isDark ? heroTheme.bgStart : heroTheme.bgLightStart)
        let kickerColor = Color(bayaanHex: isDark ? heroTheme.accentDim : heroTheme.accentDark)
        let titleColor = Color(bayaanHex: isDark ? heroTheme.accentLight : heroTheme.accentDark)
        let subtitleColor = Color(bayaanHex: isDark ? heroTheme.accent : heroTheme.accentDark)
        let track = BayaanTypographyRegistry.safeTracking(BayaanScale.ms(0.8), for: language)
        let displayName = M5Formatting.surahDisplayName(surah, language: language)
        let meaning = M5Formatting.surahMeaning(surah, language: language)

        SurahCardButton(
            scaleTo: 0.98,
            onTap: onTap,
            onLongPress: onPlayAudio,
            longPressActionName: BayaanLocalizedText.t(
                engine,
                "home:surahItem.a11yPlayAction",
                language: language,
                en: "Play",
                ar: "تشغيل"
            )
        ) {
            VStack(spacing: 0) {
                HStack(alignment: .center) {
                    Text(kicker)
                        .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                        .tracking(track)
                        .foregroundStyle(kickerColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)

                    Spacer(minLength: BayaanScale.ms(6))

                    BayaanIconView(
                        surah.revelationPlace == .makkah ? .makkah : .madinah,
                        size: surah.revelationPlace == .makkah ? BayaanScale.ms(20) : BayaanScale.ms(12),
                        color: titleColor,
                        secondaryColor: baseBg
                    )
                }
                .padding(.bottom, BayaanScale.ms(2))

                Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(30)))
                    .foregroundStyle(titleColor)
                    .shadow(color: .black.opacity(0.20), radius: 4, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.bottom, BayaanScale.ms(3))

                Text(displayName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                    .padding(.bottom, BayaanScale.ms(1))

                if let meaning {
                    Text(meaning)
                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                        .foregroundStyle(subtitleColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)
                        .padding(.bottom, BayaanScale.ms(3))
                }

                HStack(spacing: BayaanScale.ms(16)) {
                    HStack(spacing: BayaanScale.ms(4)) {
                        Text(M5Formatting.formatInt(Int(surah.versesCount), engine: engine))
                            .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                            .foregroundStyle(titleColor)
                            .lineLimit(1)
                        Text(SurahsHeroText.verses(engine: engine, language: language))
                            .font(BayaanFont.ui(size: BayaanScale.ms(8), weight: .medium, language: language))
                            .foregroundStyle(kickerColor)
                            .lineLimit(1)
                    }
                    HStack(spacing: BayaanScale.ms(4)) {
                        Text(M5Formatting.formatInt(Int(surah.id), engine: engine))
                            .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                            .foregroundStyle(titleColor)
                            .lineLimit(1)
                        Text(SurahsHeroText.number(engine: engine, language: language))
                            .font(BayaanFont.ui(size: BayaanScale.ms(8), weight: .medium, language: language))
                            .foregroundStyle(kickerColor)
                            .lineLimit(1)
                    }
                }
                .minimumScaleFactor(0.80)
            }
            .padding(BayaanScale.ms(10))
            .frame(maxWidth: .infinity, minHeight: BayaanScale.ms(150), alignment: .top)
            .background {
                ZStack {
                    baseBg
                    SurahGradientMesh(palette: meshPalette, isDark: isDark)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous))
        }
    }
}

struct ContinueListeningHeroCard: View {
    let entry: ListeningHistoryRecord
    let reciter: CatalogReciter
    let surah: SurahMeta
    let isCurrentTrack: Bool
    let isPlaying: Bool
    let timeClock: PlaybackTimeClock
    let engine: any BayaanEngineProtocol
    let theme: BayaanTheme
    let language: LanguageCode
    let onTap: () -> Void

    var body: some View {
        let isDark = theme.isDarkMode
        let kicker = BayaanLocalizedText.t(
            engine,
            "home:hero.continueListening",
            language: language,
            en: "CONTINUE LISTENING",
            ar: "متابعة الاستماع"
        )
        let surahName = M5Formatting.surahDisplayName(surah, language: language)
        let reciterName = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)

        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                Text(kicker)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(BayaanScale.ms(0.8), for: language))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)

                Spacer(minLength: BayaanScale.ms(6))

                recitationRow(surahName: surahName, reciterName: reciterName)

                Spacer(minLength: BayaanScale.ms(6))

                ContinueListeningProgressBar(
                    savedPositionMs: entry.positionMs,
                    savedDurationMs: entry.durationMs,
                    isCurrentTrack: isCurrentTrack,
                    timeClock: timeClock,
                    fillColor: theme.text,
                    trackColor: isDark ? Color.white.opacity(0.15) : Color.black.opacity(0.10)
                )
            }
            .padding(BayaanScale.ms(14))
            .frame(maxWidth: .infinity, minHeight: BayaanScale.ms(150))
            .background {
                ZStack {
                    Color(bayaanHex: isDark ? "#111118" : "#f0eff5")
                    FWRibbonBackgroundCanvas(isDark: isDark)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous))
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.98))
        .accessibilityLabel("\(kicker): \(surahName), \(reciterName)")
    }

    private var labelColor: Color {
        theme.isDarkMode ? Color.white.opacity(0.50) : Color.black.opacity(0.45)
    }

    private func recitationRow(surahName: String, reciterName: String) -> some View {
        HStack(spacing: BayaanScale.ms(12)) {
            HomeReciterPortraitView(
                reciterId: reciter.id,
                slug: reciter.slug,
                name: reciter.name,
                imageUrl: reciter.imageUrl
            )
            .frame(width: BayaanScale.ms(56), height: BayaanScale.ms(56))
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                Text(surahName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.isDarkMode ? Color.white : Color(bayaanHex: "#1a1a2e"))
                    .lineLimit(1)
                Text(reciterName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            BayaanIconView(
                isPlaying ? .pause : .play,
                size: BayaanScale.ms(18),
                color: theme.background
            )
            .frame(width: BayaanScale.ms(48), height: BayaanScale.ms(48))
            .background(theme.text, in: Circle())
        }
    }
}

/// How much of the recitation has been heard: the saved position, or the live one while it is in
/// the player. A view of its own, so that playback ticks redraw only the bar.
private struct ContinueListeningProgressBar: View {
    let savedPositionMs: UInt64
    let savedDurationMs: UInt64
    let isCurrentTrack: Bool
    let timeClock: PlaybackTimeClock
    let fillColor: Color
    let trackColor: Color

    @State private var liveFraction: Double?
    @State private var clockToken: UUID?

    var body: some View {
        let fraction = liveFraction ?? SurahsListeningHero.progressFraction(
            positionMs: savedPositionMs,
            durationMs: savedDurationMs
        )
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(trackColor)
                Capsule().fill(fillColor)
                    .frame(width: geo.size.width * fraction)
            }
        }
        .frame(height: BayaanScale.ms(4))
        .onAppear { followClockIfCurrent() }
        .onDisappear { stopFollowingClock() }
        .onChange(of: isCurrentTrack) { _, _ in followClockIfCurrent() }
    }

    private func followClockIfCurrent() {
        guard isCurrentTrack else {
            stopFollowingClock()
            liveFraction = nil
            return
        }
        guard clockToken == nil else { return }
        clockToken = timeClock.addObserver { positionMs, durationMs in
            guard durationMs > 0 else { return }
            // Whole percents only: the clock ticks several times a second.
            let fraction = SurahsListeningHero.progressFraction(positionMs: positionMs, durationMs: durationMs)
            let rounded = (fraction * 100).rounded() / 100
            if liveFraction != rounded {
                liveFraction = rounded
            }
        }
    }

    private func stopFollowingClock() {
        if let token = clockToken {
            timeClock.removeObserver(token)
            clockToken = nil
        }
    }
}
