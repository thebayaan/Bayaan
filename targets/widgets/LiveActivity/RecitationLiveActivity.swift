// @ai-generated
// targets/widgets/LiveActivity/RecitationLiveActivity.swift
import ActivityKit
import SwiftUI
import WidgetKit

/// "Follow my recitation" Live Activity: Lock Screen (also StandBy) and
/// Dynamic Island, while Bayaan follows a recitation with the phone locked.
/// Started and updated once per ayah by the app (RecitationActivityBridge),
/// never per word. No buttons; a tap opens the mushaf at the ayah.
struct RecitationLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RecitationAttributes.self) { context in
      RecitationLockScreenView(state: context.state, isStale: context.isStale)
        .activityBackgroundTint(WidgetPalette.background)
        .activitySystemActionForegroundColor(.white)
        .widgetURL(recitationURL(context.state))
    } dynamicIsland: { context in
      let state = context.state
      let listening = !state.isPaused && !context.isStale
      let dim = recitationStaleOpacity(context.isStale)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          RecitationGlyph(listening: listening, size: 22).padding(.leading, 8)
        }
        DynamicIslandExpandedRegion(.center) {
          RecitationTitles(state: state, listening: listening)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(state.verseLabel)
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.white.opacity(0.75))
            .padding(.trailing, 8)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(spacing: 6) {
            RecitationPreview(text: state.preview, lines: 1)
            RecitationProgress(fraction: state.fraction)
          }
          .opacity(dim)
          .padding(.horizontal, 8)
        }
      } compactLeading: {
        RecitationGlyph(listening: listening, size: 14)
      } compactTrailing: {
        Text(state.verseLabel)
          .font(.caption2.monospacedDigit())
          .foregroundStyle(.white)
          .opacity(dim)
      } minimal: {
        RecitationGlyph(listening: listening, size: 12)
      }
      .widgetURL(recitationURL(state))
      .keylineTint(.white)
    }
  }
}

private func recitationURL(_ state: RecitationActivityState) -> URL? {
  AppLinks.url("quran/\(state.surah)?ayah=\(state.ayah)")
}

/// Opacity of the text and progress once the activity is stale.
func recitationStaleOpacity(_ isStale: Bool) -> Double {
  isStale ? 0.6 : 1
}

struct RecitationLockScreenView: View {
  let state: RecitationActivityState
  let isStale: Bool

  var body: some View {
    // Past its stale date the app stopped refreshing it: never claim it is
    // still listening.
    let listening = !state.isPaused && !isStale
    VStack(spacing: 10) {
      HStack(spacing: 12) {
        RecitationGlyph(listening: listening, size: 22)
        RecitationTitles(state: state, listening: listening)
        Text(state.verseLabel)
          .font(.title3.monospacedDigit().weight(.semibold))
          .foregroundStyle(.white)
      }
      RecitationPreview(text: state.preview, lines: 2)
        .opacity(recitationStaleOpacity(isStale))
      RecitationProgress(fraction: state.fraction)
        .opacity(recitationStaleOpacity(isStale))
    }
    .padding(14)
    .overlay(alignment: .topTrailing) {
      BayaanLogo(size: 12).padding(8)
    }
  }
}

/// Surah name and what Bayaan is doing. English like the other activities:
/// the extension has no string catalog.
struct RecitationTitles: View {
  let state: RecitationActivityState
  let listening: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(state.surahName)
        .font(.headline)
        .foregroundStyle(.white)
        .lineLimit(1)
      Text(listening ? "Following your recitation" : "Paused")
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.75))
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The ayah's opening, right to left, in the dhikr font of the other surfaces.
struct RecitationPreview: View {
  let text: String
  let lines: Int

  var body: some View {
    Text(text)
      .font(WidgetFonts.dhikr(18))
      .foregroundStyle(.white)
      .lineLimit(lines)
      .truncationMode(.tail)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      // Leading is the right edge here.
      .environment(\.layoutDirection, .rightToLeft)
  }
}

/// How far into the surah.
struct RecitationProgress: View {
  let fraction: Double

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(.white.opacity(0.2))
        Capsule().fill(.white).frame(width: geo.size.width * fraction)
      }
    }
    .frame(height: 4)
    .accessibilityHidden(true)
  }
}

/// A microphone: solid while listening, dimmed while paused.
struct RecitationGlyph: View {
  let listening: Bool
  let size: CGFloat

  var body: some View {
    Image(systemName: listening ? "mic.fill" : "mic.slash.fill")
      .font(.system(size: size * 0.8, weight: .semibold))
      .foregroundStyle(.white.opacity(listening ? 1 : 0.45))
      .frame(width: size, height: size)
      .accessibilityLabel(listening ? "Listening" : "Paused")
  }
}

private extension RecitationActivityState {
  // Previews only: placeholder text, never Quran text typed by hand.
  static var previewListening: RecitationActivityState {
    RecitationActivityState(
      surahName: "Al-Kahf", surah: 18, ayah: 10, ayahCount: 110,
      preview: "Preview text", recited: 3, isPaused: false)
  }

  static var previewPaused: RecitationActivityState {
    RecitationActivityState(
      surahName: "Al-Kahf", surah: 18, ayah: 110, ayahCount: 110,
      preview: "Preview text", recited: 12, isPaused: true)
  }
}

#Preview("Lock Screen", as: .content, using: RecitationAttributes()) {
  RecitationLiveActivity()
} contentStates: {
  RecitationActivityState.previewListening
  RecitationActivityState.previewPaused
}

#Preview("Compact", as: .dynamicIsland(.compact), using: RecitationAttributes()) {
  RecitationLiveActivity()
} contentStates: {
  RecitationActivityState.previewListening
}
