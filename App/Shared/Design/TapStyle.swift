import SwiftUI

/// 직접 그린 버튼의 반응. 맥은 올리면 검정 4% · 손 모양, 아이폰은 누르면 흐려지거나 덮는다.
struct TapStyle<S: Shape>: ButtonStyle {
    let shape: S
    /// 누르는 동안 덮는 검정의 진하기. 0 이면 대신 50% 투명하게 한다.
    let cover: Double

    func makeBody(configuration: Configuration) -> some View { TapBody(style: self, configuration: configuration) }

    private struct TapBody: View {
        let style: TapStyle
        let configuration: Configuration
        @State private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .overlay { style.shape.fill(.black.opacity(shade)).allowsHitTesting(false) }
                .opacity(configuration.isPressed && style.cover == 0 ? 0.5 : 1)
                #if os(macOS)
                .onHover { isHovered = $0 }
                .pointerStyle(isEnabled ? .link : nil)
                #endif
        }

        private var shade: Double {
            if configuration.isPressed, style.cover > 0 { return style.cover }
            return isHovered && isEnabled ? 0.04 : 0
        }
    }
}

extension ButtonStyle {
    static func tap<S: Shape>(in shape: S, cover: Double = 0) -> TapStyle<S> where Self == TapStyle<S> { TapStyle(shape: shape, cover: cover) }
}

/// 누르는 동안 덮는 진하기.
enum Cover {
    static let row = 0.06, filled = 0.15
}
