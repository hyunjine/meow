import CoreGraphics

/// 맥 본문 기둥. 사이드바를 뺀 자리의 80% 를 쓰되, 한눈에 들어오는 폭을 넘지 않고 너무 좁아지지도 않는다.
public enum PageColumn {
    static let ratio: CGFloat = 0.8
    static let maxWidth: CGFloat = 1360
    static let minWidth: CGFloat = 900
    /// 창이 좁아 기둥이 꽉 찰 때 남기는 좌우 여백.
    public static let minInset: CGFloat = 24

    public static func width(in available: CGFloat) -> CGFloat {
        let full = max(available - minInset * 2, 0)
        return min(maxWidth, full, max(minWidth, available * ratio)).rounded()
    }

    /// 기둥을 가운데 두었을 때의 좌우 여백.
    public static func inset(in available: CGFloat) -> CGFloat {
        max((available - width(in: available)) / 2, 0)
    }
}
