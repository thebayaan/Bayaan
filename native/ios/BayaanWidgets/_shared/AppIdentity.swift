// _shared/AppIdentity.swift
import Foundation

/// Deep links into the app. The scheme comes from the `BayaanURLScheme` Info.plist key
/// configured in both the app and widget extension targets.
enum AppLinks {
  /// Used only when the Info.plist key is missing, unexpanded, or invalid.
  static let fallbackScheme = "bayaan"

  static var scheme: String {
    let raw = Bundle.main.object(forInfoDictionaryKey: "BayaanURLScheme") as? String
    let value = raw?.trimmingCharacters(in: .whitespaces) ?? ""
    if isValidScheme(value) { return value }
    #if DEBUG
    NSLog("[AppLinks] BayaanURLScheme is missing or invalid (\"%@\"); using \"%@\"", value, fallbackScheme)
    #endif
    return fallbackScheme
  }

  /// `path` has no leading slash: "player", "quran/18?ayah=10", or "" for the app root.
  static func url(_ path: String) -> URL? {
    URL(string: "\(scheme)://\(path)")
  }

  private static func isValidScheme(_ value: String) -> Bool {
    guard let first = value.unicodeScalars.first, CharacterSet.letters.contains(first) else { return false }
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "+-."))
    return value.unicodeScalars.allSatisfy { $0.isASCII && allowed.contains($0) }
  }
}

/// The user-visible app name resolved from the bundle's `CFBundleDisplayName`,
/// then `CFBundleName`, falling back to `"Bayaan"`.
enum AppBrand {
  /// Used only when neither Info.plist key has a value.
  static let fallbackName = "Bayaan"

  static var name: String {
    for key in ["CFBundleDisplayName", "CFBundleName"] {
      if let value = Bundle.main.object(forInfoDictionaryKey: key) as? String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty && !trimmed.hasPrefix("$(") { return trimmed }
      }
    }
    return fallbackName
  }
}
