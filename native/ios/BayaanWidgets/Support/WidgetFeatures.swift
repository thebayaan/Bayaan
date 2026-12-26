// Support/WidgetFeatures.swift

/// Compile-time feature flags for optional widget cards.
/// All features are enabled by default in production builds.
enum WidgetFeatures {
  /// Bayaan Now's morning and evening adhkar cards.
  #if BAYAAN_NO_FEATURE_ADHKAR
  static let adhkar = false
  #else
  static let adhkar = true
  #endif

  /// Bayaan Now's bedtime card.
  #if BAYAAN_NO_FEATURE_SLEEP_TIMER
  static let sleepTimer = false
  #else
  static let sleepTimer = true
  #endif
}
