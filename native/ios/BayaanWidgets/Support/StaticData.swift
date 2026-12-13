// Support/StaticData.swift
import Foundation

/// `surahs.json` and `ayat.json` bundled in the extension.
enum StaticData {
  static let surahs: [StaticSurah] = load("surahs")
  static let ayat: [StaticAyah] = load("ayat")

  static func surah(_ id: Int) -> StaticSurah? {
    guard id >= 1, id <= surahs.count, surahs[id - 1].id == id else {
      return surahs.first { $0.id == id }
    }
    return surahs[id - 1]
  }

  static func ayahOfTheDay(_ date: Date) -> StaticAyah? {
    let index = WidgetLogic.ayahIndex(date, count: ayat.count)
    return index >= 0 ? ayat[index] : nil
  }

  private static func load<T: Decodable>(_ name: String) -> [T] {
    guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
          let data = try? Data(contentsOf: url),
          let list = try? JSONDecoder().decode([T].self, from: data) else { return [] }
    return list
  }
}
