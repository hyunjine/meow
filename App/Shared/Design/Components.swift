import MeowCore
import SwiftUI

struct ChipView: View {
    let chip: Chip
    /// 정하면 넘치는 글자를 줄인다.
    var maxWidth: CGFloat? = 160

    init(_ chip: Chip, maxWidth: CGFloat? = 160) {
        self.chip = chip
        self.maxWidth = maxWidth
    }

    var body: some View {
        HStack(spacing: 4) {
            if chip.hasDot { Circle().fill(chip.tint.fill).frame(width: 6, height: 6) }
            Text(chip.text).lineLimit(1)
        }
        .font(Metric.chip)
        .foregroundStyle(chip.tint.text)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(chip.tint.fill.opacity(0.14), in: .capsule)
        .modifier(ShrinkToFit(max: maxWidth))
    }
}

/// 짧으면 내용만큼, 길면 `max` 까지만.
private struct ShrinkToFit: ViewModifier {
    let max: CGFloat?
    func body(content: Content) -> some View {
        if let max { WidthCap(max: max) { content } } else { content }
    }
}

private struct WidthCap: Layout {
    let max: CGFloat
    private func proposal(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: min(proposal.width ?? max, max), height: proposal.height)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(self.proposal(proposal)) ?? .zero
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// 폭이 모자라면 다음 줄로 넘기는 가로 배치.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var alignment: HorizontalAlignment = .leading
    /// 자리가 남아도 이보다 넓어지지 않는다.
    var maxWidth: CGFloat = .infinity

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(min(proposal.width ?? .infinity, maxWidth), subviews)
        return CGSize(width: rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            var x = alignment == .trailing ? bounds.maxX - row.width : bounds.minX
            for (index, size) in row.items {
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [(Int, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            if size.width > width { size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            // 반올림 오차로 줄이 하나 더 생기지 않게 조금 여유를 둔다.
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + spacing + size.width > width + 0.5 { rows.append(Row()) }
            var row = rows.removeLast()
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append((index, size))
            rows.append(row)
        }
        return rows
    }
}

/// 프로필 사진. `url` 이 없거나 못 받으면 이니셜 원.
struct Avatar: View {
    let login: String
    var url: String?
    var tint: Tint = .blue
    var size: CGFloat = 26

    var body: some View {
        RemoteImage(url: url) { phase in
            if case .loaded(let image, _) = phase {
                image.resizable().scaledToFill().accessibilityLabel("GitHub 아바타")
            } else {
                Text(initials(login: login))
                    .font(.system(size: size * 0.38, weight: .bold))
                    .foregroundStyle(tint.text)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(tint.fill.opacity(0.18))
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
    }
}

extension EnvironmentValues {
    @Entry var imageLoader = ImageLoader(token: nil)
}

enum ImagePhase {
    case loading, failed
    /// 이미지와 픽셀 크기.
    case loaded(Image, CGSize)
}

struct RemoteImage<Content: View>: View {
    let url: String?
    @ViewBuilder let content: (ImagePhase) -> Content
    @State private var phase = ImagePhase.loading
    @Environment(\.imageLoader) private var loader

    var body: some View {
        content(phase).task(id: url) {
            phase = .loading
            guard let url else { return }
            let data = await loader.data(url)
            if Task.isCancelled { return }
            phase = data.flatMap(Self.decode) ?? .failed
        }
    }

    private static func decode(_ data: Data) -> ImagePhase? {
        #if os(macOS)
        guard let image = NSImage(data: data), let rep = image.representations.first else { return nil }
        let size = rep.pixelsWide > 0 ? CGSize(width: rep.pixelsWide, height: rep.pixelsHigh) : image.size
        return .loaded(Image(nsImage: image), size)
        #else
        guard let image = UIImage(data: data) else { return nil }
        return .loaded(Image(uiImage: image), CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale))
        #endif
    }
}

/// 목록 위에 끼어드는 안내.
struct Banner: View {
    enum Kind { case error, warning }

    let kind: Kind
    let title: String
    let message: String
    var retry: (() -> Void)?
    var close: (() -> Void)?

    private var fill: Color { kind == .error ? .red : .orange }

    var body: some View {
        HStack(alignment: close == nil ? .center : .top, spacing: 10) {
            Image(systemName: kind == .error ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(kind == .error ? .red : .orangeText)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold).foregroundStyle(kind == .error ? .red : .orangeText)
                Text(message).lineLimit(kind == .error ? 2 : nil)
            }
            .font(Metric.meta)
            .textSelection(.enabled)
            Spacer(minLength: 0)
            if let retry {
                Button("다시 시도", action: retry).buttonStyle(.borderless).font(Metric.meta.weight(.semibold))
            }
            if let close {
                Button("배너 닫기", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly).buttonStyle(.tap(in: .circle)).foregroundStyle(.secondary)
                    .touchTarget()
            }
        }
        .padding(12)
        .background(fill.opacity(0.08), in: .rect(cornerRadius: Metric.bannerRadius))
        .overlay { RoundedRectangle(cornerRadius: Metric.bannerRadius).strokeBorder(fill.opacity(0.4)) }
    }
}

extension View {
    /// 보이는 크기는 그대로 두고 누르는 영역만 44 로 넓힌다.
    func touchTarget() -> some View {
        #if os(iOS)
        contentShape(.rect.inset(by: -12))
        #else
        contentShape(.rect)
        #endif
    }
}

/// 가운데 스피너 + 문구.
struct LoadingLabel: View {
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(text).font(Metric.body).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
