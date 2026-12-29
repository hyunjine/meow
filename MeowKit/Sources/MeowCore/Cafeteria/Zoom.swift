import CoreGraphics

/// 이미지 확대 배율과 옮긴 거리. 1배~5배.
public struct Zoom: Equatable, Sendable {
    public private(set) var scale: CGFloat = 1
    public var offset = CGSize.zero
    public init() {}

    public var isZoomed: Bool { scale > 1 }

    /// `point` 아래 지점이 제자리에 있게 확대 · 축소한다. `point` 는 확대 전 이미지 가운데에서 잰 거리.
    public mutating func magnify(by factor: CGFloat, around point: CGPoint) {
        let next = min(max(scale * factor, 1), 5)
        guard next != scale else { return }
        let ratio = next / scale
        offset = next == 1 ? .zero : CGSize(width: point.x - (point.x - offset.width) * ratio, height: point.y - (point.y - offset.height) * ratio)
        scale = next
    }
}
