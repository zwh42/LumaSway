import SwiftUI

enum StudioAppearance: String, CaseIterable {
    case system, light, dark

    var nativeAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    func title(_ language: AppLanguage) -> String {
        switch self {
        case .system: language == .zhCN ? "跟随系统" : "Follow System"
        case .light: language == .zhCN ? "浅色" : "Light"
        case .dark: language == .zhCN ? "深色" : "Dark"
        }
    }
}
