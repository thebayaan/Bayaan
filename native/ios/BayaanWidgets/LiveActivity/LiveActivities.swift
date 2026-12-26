// LiveActivity/LiveActivities.swift
import SwiftUI
import WidgetKit

/// Live Activities bundle, nested because a `WidgetBundleBuilder` takes at most 10 children.
struct LiveActivities: WidgetBundle {
  var body: some Widget {
    NowPlayingLiveActivity()
    #if !BAYAAN_NO_FEATURE_ADHKAR
    AdhkarSessionLiveActivity()
    #endif
  }
}
