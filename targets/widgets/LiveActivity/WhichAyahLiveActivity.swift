// @ai-generated
// targets/widgets/LiveActivity/WhichAyahLiveActivity.swift
import ActivityKit
import SwiftUI
import WidgetKit

/// "Which Ayah?" without opening Bayaan: the Dynamic Island and Lock Screen
/// card while it listens, then the ayah it found. Started by the control's
/// ListenForAyahIntent, updated and ended by the app
/// (WhichAyahActivityBridge). A tap on a found ayah opens it in the Mushaf;
/// otherwise it opens Which ayah? in the app.
struct WhichAyahLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: WhichAyahAttributes.self) { context in
      WhichAyahLockScreenView(state: context.state, isStale: context.isStale)
        .activityBackgroundTint(WidgetPalette.background)
        .activitySystemActionForegroundColor(.white)
        .widgetURL(whichAyahURL(context.state))
    } dynamicIsland: { context in
      let state = context.state
      let listening = state.phase == "listening" && !context.isStale
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          WhichAyahGlyph(state: state, listening: listening, size: 22)
            .padding(.leading, 8)
        }
        DynamicIslandExpandedRegion(.center) {
          WhichAyahTitles(state: state, listening: listening)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(state.verseLabel)
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.white.opacity(0.75))
            .padding(.trailing, 8)
        }
        DynamicIslandExpandedRegion(.bottom) {
          if state.isFound && !state.preview.isEmpty {
            RecitationPreview(text: state.preview, lines: 1)
              .padding(.horizontal, 8)
          }
        }
      } compactLeading: {
        WhichAyahGlyph(state: state, listening: listening, size: 14)
      } compactTrailing: {
        Text(state.isFound ? state.verseLabel : "…")
          .font(.caption2.monospacedDigit())
          .foregroundStyle(.white)
      } minimal: {
        WhichAyahGlyph(state: state, listening: listening, size: 12)
      }
      .widgetURL(whichAyahURL(state))
      .keylineTint(.white)
    }
  }
}

private func whichAyahURL(_ state: WhichAyahActivityState) -> URL? {
  state.isFound
    ? AppLinks.url("quran/\(state.surah)?ayah=\(state.ayah)")
    : AppLinks.url("which-ayah")
}

struct WhichAyahLockScreenView: View {
  let state: WhichAyahActivityState
  let isStale: Bool

  var body: some View {
    let listening = state.phase == "listening" && !isStale
    VStack(spacing: 10) {
      HStack(spacing: 12) {
        WhichAyahGlyph(state: state, listening: listening, size: 22)
        WhichAyahTitles(state: state, listening: listening)
        Text(state.verseLabel)
          .font(.title3.monospacedDigit().weight(.semibold))
          .foregroundStyle(.white)
      }
      if state.isFound && !state.preview.isEmpty {
        RecitationPreview(text: state.preview, lines: 2)
      }
    }
    .padding(14)
    .overlay(alignment: .topTrailing) {
      BayaanLogo(size: 12).padding(8)
    }
  }
}

/// English like the other activities: the extension has no string catalog.
/// The surah name comes localized from the app.
struct WhichAyahTitles: View {
  let state: WhichAyahActivityState
  let listening: Bool

  private var title: String {
    if state.isFound { return state.surahName }
    switch state.phase {
    case "notFound": return "Couldn't place that recitation"
    case "openApp": return "Open Bayaan to set up Which Ayah?"
    default: return listening ? "Listening for the ayah…" : "Which Ayah?"
    }
  }

  private var subtitle: String {
    if state.isFound {
      return state.twins > 0
        ? "Same words in \(state.twins) more places · tap to open"
        : "Tap to open in the Mushaf"
    }
    switch state.phase {
    case "notFound": return "Tap to try again in Bayaan"
    case "openApp": return "Tap to open"
    default: return "Recite, or hold your phone near the reciter"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title)
        .font(.headline)
        .foregroundStyle(.white)
        .lineLimit(1)
      Text(subtitle)
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.75))
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// A microphone while listening, a book once found.
struct WhichAyahGlyph: View {
  let state: WhichAyahActivityState
  let listening: Bool
  let size: CGFloat

  var body: some View {
    if state.isFound {
      Image(systemName: "book.fill")
        .font(.system(size: size * 0.8, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .accessibilityLabel("Found")
    } else {
      RecitationGlyph(listening: listening, size: size)
    }
  }
}

private extension WhichAyahActivityState {
  // Previews only: placeholder text, never Quran text typed by hand.
  static var previewFound: WhichAyahActivityState {
    WhichAyahActivityState(
      phase: "found", surahName: "Al-Mulk", surah: 67, ayah: 1,
      preview: "Preview text", twins: 0)
  }
}

#Preview("Lock Screen", as: .content, using: WhichAyahAttributes()) {
  WhichAyahLiveActivity()
} contentStates: {
  WhichAyahActivityState.listening
  WhichAyahActivityState.previewFound
}
