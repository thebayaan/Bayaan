// ContentWidgets.swift
import SwiftUI
import WidgetKit

/// Secondary widget bundle, nested because a `WidgetBundleBuilder` takes at most 10 children.
struct ContentWidgets: WidgetBundle {
  var body: some Widget {
    #if !BAYAAN_NO_WIDGET_RECENTLY_PLAYED
    RecentlyPlayedWidget()
    #endif
    #if !BAYAAN_NO_WIDGET_LIBRARY_SHELF
    LibraryShelfWidget()
    #endif
    #if !BAYAAN_NO_WIDGET_BEDTIME
    BedtimeWidget()
    #endif
    #if !BAYAAN_NO_WIDGET_RECITER_SPOTLIGHT
    ReciterSpotlightWidget()
    #endif
    #if !BAYAAN_NO_WIDGET_ADHKAR
    AdhkarWidget()
    #endif
    #if !BAYAAN_NO_WIDGET_BAYAAN_NOW
    BayaanNowWidget()
    #endif
  }
}
