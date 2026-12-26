import BayaanCoreModels
import SwiftUI

enum QuickJumpTab: String, CaseIterable, Identifiable {
    case surahs = "Surah"
    case page = "Page"
    case juz = "Juz"
    case hizb = "Hizb / Rub'"
    case ayah = "Ayah"

    var id: String { rawValue }

    var accessibilityId: String {
        switch self {
        case .surahs: return "quick_jump_tab_surah"
        case .page: return "quick_jump_tab_page"
        case .juz: return "quick_jump_tab_juz"
        case .hizb: return "quick_jump_tab_hizb"
        case .ayah: return "quick_jump_tab_ayah"
        }
    }
}
