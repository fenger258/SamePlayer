import SwiftUI

enum PXThemeColor: String, CaseIterable, Identifiable, Codable {
    case blue, cyan, mint, green, lime, yellow, amber, orange, coral, red,
         pink, magenta, mauve, purple, indigo, slate, gray, mintDeep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blue: return "蓝色"
        case .cyan: return "青色"
        case .mint: return "薄荷"
        case .green: return "绿色"
        case .lime: return "黄绿"
        case .yellow: return "黄色"
        case .amber: return "琥珀"
        case .orange: return "橙色"
        case .coral: return "珊瑚"
        case .red: return "红色"
        case .pink: return "粉红"
        case .magenta: return "玫红"
        case .mauve: return "浅紫"
        case .purple: return "紫色"
        case .indigo: return "靛蓝"
        case .slate: return "石板"
        case .gray: return "灰色"
        case .mintDeep: return "天蓝"
        }
    }

    var hex: String {
        switch self {
        case .blue: return "#2F6BFF"
        case .cyan: return "#00B4C8"
        case .mint: return "#19B58A"
        case .green: return "#2FA84F"
        case .lime: return "#8CBF1F"
        case .yellow: return "#E0A800"
        case .amber: return "#F59E0B"
        case .orange: return "#F97316"
        case .coral: return "#FF6F61"
        case .red: return "#E5484D"
        case .pink: return "#EC5D8B"
        case .magenta: return "#D6336C"
        case .mauve: return "#9B72CF"
        case .purple: return "#7C4DFF"
        case .indigo: return "#4356C0"
        case .slate: return "#5A6B7B"
        case .gray: return "#6B7280"
        case .mintDeep: return "#1FA2E0"
        }
    }

    var color: Color { Color(hex: hex) }
}

enum PXAppearance: String, CaseIterable, Identifiable, Codable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
