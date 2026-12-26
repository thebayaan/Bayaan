// Support/ContentChrome.swift
import AppIntents
import SwiftUI
import WidgetKit

/// Shelf title row: optional leading control, title and detail.
struct ShelfHeader<Leading: View>: View {
  let title: String
  var detail: String? = nil
  @ViewBuilder var leading: () -> Leading

  var body: some View {
    HStack(spacing: 8) {
      leading()
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.subheadline.weight(.heavy)).lineLimit(1)
        if let detail {
          Text(detail).font(.caption2.weight(.medium)).foregroundStyle(WidgetPalette.secondary).lineLimit(1)
        }
      }
      Spacer(minLength: 0)
    }
  }
}

extension ShelfHeader where Leading == EmptyView {
  init(title: String, detail: String? = nil) {
    self.init(title: title, detail: detail) { EmptyView() }
  }
}

/// A surah card that runs an intent when tapped, with an optional caption.
struct SurahTileButton<I: AppIntent>: View {
  let surahId: Int
  let size: CGFloat
  let intent: I
  var caption: String? = nil
  var playing: Bool = false

  var body: some View {
    // While this tile's track plays, a tap pauses it and a pause badge shows.
    PlayOrPauseButton(playing: playing, play: intent, label: StaticData.surah(surahId)?.name ?? "") { playing in
      VStack(spacing: 3) {
        SurahCard(surah: StaticData.surah(surahId), size: size)
          .overlay { if playing { PlayingTileOverlay(size: size) } }
        if let caption, !(caption == StaticData.surah(surahId)?.name && SurahCard.showsName(StaticData.surah(surahId))) {
          Text(caption)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(WidgetPalette.secondary)
            .lineLimit(1)
            .frame(width: size)
        }
      }
    }
  }
}

/// Centered message for empty and unavailable states.
struct ContentMessage: View {
  let title: String
  var detail: String? = nil

  var body: some View {
    VStack(spacing: 4) {
      BayaanLogo(size: 18)
      Text(title).font(.caption.weight(.bold)).multilineTextAlignment(.center)
      if let detail {
        Text(detail).font(.caption2).foregroundStyle(WidgetPalette.secondary).multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding(12)
  }
}

/// Dhikr and Arabic labels in Scheherazade New (not Quran text).
struct DhikrText: View {
  let text: String
  let size: CGFloat
  let lines: Int
  var alignment: TextAlignment = .center

  var body: some View {
    Text(text)
      .font(WidgetFonts.dhikr(size))
      .multilineTextAlignment(alignment)
      .lineLimit(lines)
      .minimumScaleFactor(0.5)
      .environment(\.layoutDirection, .rightToLeft)
  }
}

/// Sendable mirror of `TimelineEntryRelevance` so Swift 6 `TimelineEntry` types
/// remain strictly `Sendable` without `@unchecked Sendable` or `@preconcurrency`.
struct EntryRelevance: Hashable, Sendable {
  let score: Float
  let duration: TimeInterval

  var widgetRelevance: TimelineEntryRelevance {
    TimelineEntryRelevance(score: score, duration: duration)
  }

  /// Relevance that lasts until the next entry (one hour when there is none).
  static func scored(_ score: Float, from date: Date, until next: Date?) -> EntryRelevance {
    EntryRelevance(
      score: score,
      duration: max(60, (next ?? date.addingTimeInterval(3_600)).timeIntervalSince(date)))
  }
}

extension TimelineEntryRelevance {
  /// Relevance that lasts until the next entry (one hour when there is none).
  static func scored(_ score: Float, from date: Date, until next: Date?) -> TimelineEntryRelevance {
    EntryRelevance.scored(score, from: date, until: next).widgetRelevance
  }
}
