import MeowCore
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// 머지 버튼 바탕. 시스템 초록은 흰 글자 대비가 낮아 쓰지 않는다.
    static let mergeGreen = Color(hex: 0x0F7A4F)
    // 옅은 바탕 위 글자용 짙은 색.
    static let greenText = Color(hex: 0x0C6B45)
    static let orangeText = Color(hex: 0x9C4500)
    static let tealText = Color(hex: 0x00697A)
    static let hairline = Color.black.opacity(0.1)
}

extension Tint {
    var fill: Color {
        switch self {
        case .blue: .blue
        case .purple: .purple
        case .teal: .teal
        case .orange: .orange
        case .green: .green
        case .gray: .gray
        case .red: .red
        case .rgb(let r, let g, let b): Color(.sRGB, red: r, green: g, blue: b)
        }
    }

    var text: Color {
        switch self {
        case .teal: .tealText
        case .orange: .orangeText
        case .green: .greenText
        case .gray: .secondary
        case .rgb(let r, let g, let b):
            // 노랑 · 하늘색처럼 밝은 라벨은 흰 바탕에서 읽히지 않아 같은 색조로 어둡게 한다.
            {
                let luminance = 0.299 * r + 0.587 * g + 0.114 * b
                let scale = luminance > 0.45 ? 0.45 / luminance : 1
                return Color(.sRGB, red: r * scale, green: g * scale, blue: b * scale)
            }()
        default: fill
        }
    }
}

/// 플랫폼마다 다른 글자 크기 · 여백.
enum Metric {
    #if os(macOS)
    static let chip = Font.system(size: 12, weight: .semibold)
    static let meta = Font.system(size: 13)
    static let rowTitle = Font.system(size: 16, weight: .semibold)
    static let heading = Font.system(size: 19, weight: .bold)
    static let detailTitle = Font.system(size: 22, weight: .bold)
    static let body = Font.system(size: 15)
    static let code = Font.system(size: 13, design: .monospaced)
    /// 본문 왼쪽 목록 (즐겨찾기 · 주차) 폭.
    static let sideListWidth: CGFloat = 260
    static let pageMargin: CGFloat = 24
    static let sidebarWidth: CGFloat = 240
    static let bannerRadius: CGFloat = 12
    #else
    static let chip = Font.system(size: 12, weight: .semibold)
    static let meta = Font.system(size: 13)
    static let rowTitle = Font.system(size: 17, weight: .semibold)
    static let heading = Font.system(size: 17, weight: .bold)
    static let detailTitle = Font.system(size: 20, weight: .semibold)
    static let body = Font.system(size: 15)
    static let code = Font.system(size: 12, design: .monospaced)
    static let pageMargin: CGFloat = 16
    static let bannerRadius: CGFloat = 22
    #endif
}
