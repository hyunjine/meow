import MeowCore
import SwiftUI

struct MarkdownView: View {
    private let blocks: [MarkdownBlock]

    init(_ raw: String) { blocks = MarkdownBlock.parse(raw) }

    var body: some View { MarkdownBlocks(blocks: blocks).textSelection(.enabled) }
}

private struct MarkdownBlocks: View {
    let blocks: [MarkdownBlock]
    var spacing: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in view(block) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func view(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(styled(text)).font(heading(level)).foregroundStyle(level == 6 ? .secondary : .primary).padding(.top, 4)
        case .paragraph(let text):
            Text(styled(text)).font(Metric.body).lineSpacing(3)
        case .image(let url, let alt):
            MarkdownImage(url: url, alt: alt)
        case .code(let code):
            ScrollView(.horizontal) {
                Text(code).font(Metric.code).lineSpacing(3).padding(12)
            }
            .scrollIndicators(.automatic)
            .background(.primary.opacity(0.04), in: .rect(cornerRadius: 8))
        case .quote(let inner):
            MarkdownBlocks(blocks: inner)
                .foregroundStyle(.secondary)
                .padding(.leading, 13)
                .overlay(alignment: .leading) { Capsule().fill(.primary.opacity(0.12)).frame(width: 3) }
        case .list(let items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        marker(item.marker)
                        MarkdownBlocks(blocks: item.blocks, spacing: 6)
                    }
                }
            }
        case .table(let header, let rows): table(header, rows)
        case .divider: Divider()
        }
    }

    @ViewBuilder private func marker(_ marker: MarkdownBlock.Item.Marker) -> some View {
        switch marker {
        case .bullet: Text("•").font(Metric.body).foregroundStyle(.secondary)
        case .number(let n): Text("\(n).").font(Metric.body).monospacedDigit().foregroundStyle(.secondary)
        case .task(let done):
            Image(systemName: done ? "checkmark.square.fill" : "square")
                .font(Metric.body)
                .foregroundStyle(done ? Color.blue : .secondary)
                .accessibilityLabel(done ? "완료" : "미완료")
        }
    }

    private func table(_ header: [AttributedString], _ rows: [[AttributedString]]) -> some View {
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow { ForEach(Array(header.enumerated()), id: \.offset) { cell($0.element).fontWeight(.semibold) } }
                    .background(.primary.opacity(0.04))
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    Divider()
                    GridRow { ForEach(Array(row.enumerated()), id: \.offset) { cell($0.element) } }
                }
            }
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.hairline) }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func cell(_ text: AttributedString) -> some View {
        Text(styled(text)).font(Metric.body).frame(width: 160, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 7)
    }

    private func heading(_ level: Int) -> Font {
        #if os(macOS)
        let sizes: [CGFloat] = [20, 17, 15]
        #else
        let sizes: [CGFloat] = [22, 19, 17]
        #endif
        return level <= 3 ? .system(size: sizes[level - 1], weight: .semibold) : Metric.body.weight(.semibold)
    }

    private func styled(_ text: AttributedString) -> AttributedString {
        var text = text
        for run in text.runs {
            if run.inlinePresentationIntent?.contains(.code) == true { text[run.range].backgroundColor = .primary.opacity(0.07) }
            if run.link != nil {
                text[run.range].foregroundColor = .blue
                text[run.range].inlinePresentationIntent = (run.inlinePresentationIntent ?? []).union(.stronglyEmphasized)
            }
        }
        return text
    }
}

private struct MarkdownImage: View {
    let url: String
    let alt: String

    var body: some View {
        RemoteImage(url: url) { phase in
            switch phase {
            case .loading: Color.clear.frame(height: 0)
            case .failed:
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary).accessibilityLabel("이미지를 불러오지 못했어요")
            case .loaded(let image, let size):
                image.resizable().aspectRatio(size, contentMode: .fit).frame(maxWidth: size.width, alignment: .leading).accessibilityLabel(alt)
            }
        }
    }
}
