import MeowCore
import SwiftUI

extension MergeController.Bar.Tone {
    var color: Color {
        switch self {
        case .ready: .greenText
        case .blocked: .orangeText
        case .neutral: .secondary
        case .error: .red
        }
    }
}

/// 내 PR 상세 아래에 고정되는 머지 바.
struct MergeBar: View {
    let session: GitHubSession
    let item: ListItem
    let confirm: () -> Void

    var body: some View {
        let bar = session.merge.bar(item.id)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(bar.title).font(Metric.body.weight(.semibold)).foregroundStyle(bar.tone.color)
                Text(bar.subtitle).font(Metric.meta).foregroundStyle(bar.tone == .error ? .red : .secondary).lineLimit(3)
            }
            .textSelection(.enabled)
            Spacer(minLength: 0)
            if !bar.isMerged { splitButton(bar).fixedSize() }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background((bar.tone == .blocked ? Color.orange : bar.tone == .error ? .red : .green).opacity(0.08), in: .rect(cornerRadius: cornerRadius))
        .task(id: Key(url: item.id, generation: session.merge.generation)) { session.merge.ensureLoaded(item.id) }
    }

    private struct Key: Hashable {
        let url: String
        let generation: Int
    }

    #if os(macOS)
    private let cornerRadius: CGFloat = 10
    private let height: CGFloat = 28
    private let shape = AnyShape(.rect(cornerRadius: 7))
    #else
    private let cornerRadius: CGFloat = 22
    private let height: CGFloat = 38
    private let shape = AnyShape(.capsule)
    #endif

    private func splitButton(_ bar: MergeController.Bar) -> some View {
        let active = bar.isEnabled || bar.isMerging
        return HStack(spacing: 0) {
            Button(action: confirm) {
                HStack(spacing: 6) {
                    if bar.isMerging {
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Image(systemName: "arrow.triangle.merge")
                    }
                    Text(bar.buttonLabel)
                }
                .padding(.leading, 14).padding(.trailing, 10)
                .frame(height: height)
                .touchTarget()
            }
            .disabled(!bar.isEnabled)
            Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: height * 0.55)
            Menu {
                MergeMethodPicker(methods: bar.methods, selection: bar.method) { session.merge.choose($0, for: item.id) }
            } label: {
                Image(systemName: "chevron.down").frame(width: height, height: height).touchTarget()
            }
            .menuIndicator(.hidden)
            .disabled(!bar.canChooseMethod)
            .accessibilityLabel("머지 방식 고르기" + (bar.method.map { ", 지금 \($0.label)" } ?? ""))
        }
        .buttonStyle(.tap(in: .rect, cover: active ? Cover.filled : 0))
        .menuStyle(.button)
        .font(Metric.body.weight(.semibold))
        .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
        .background(active ? AnyShapeStyle(Color.mergeGreen) : AnyShapeStyle(.primary.opacity(0.1)))
        .clipShape(shape)
    }
}

struct MergeMethodPicker: View {
    let methods: [MergeMethod]
    let selection: MergeMethod?
    let choose: (MergeMethod) -> Void

    var body: some View {
        Picker("머지 방식", selection: Binding(get: { selection }, set: { if let method = $0 { choose(method) } })) {
            ForEach(methods, id: \.self) { Text("\($0.label) 머지").tag(Optional($0)) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

/// 머지 확인창의 입력값. 방식을 바꾸면 손대지 않은 칸만 새 기본값으로 채운다.
@MainActor @Observable
final class MergeDraft {
    let item: ListItem
    private let controller: MergeController
    var title: String
    var message: String
    private var filled: MergeMessage

    init(item: ListItem, controller: MergeController) {
        self.item = item
        self.controller = controller
        let filled = controller.bar(item.id).method.flatMap { controller.defaultMessage($0, for: item.id) } ?? MergeMessage(title: "", body: "")
        self.filled = filled
        title = filled.title
        message = filled.body
    }

    var methods: [MergeMethod] { controller.bar(item.id).methods }
    var method: MergeMethod { controller.bar(item.id).method ?? .merge }
    var canSubmit: Bool {
        controller.bar(item.id).isEnabled && (method == .rebase || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func choose(_ method: MergeMethod) {
        controller.choose(method, for: item.id)
        guard let next = controller.defaultMessage(method, for: item.id) else { return }
        if title == filled.title { title = next.title }
        if message == filled.body { message = next.body }
        filled = next
    }

    func submit() {
        controller.merge(item.id, method: method, message: MergeMessage(title: title.trimmingCharacters(in: .whitespacesAndNewlines), body: message))
    }
}
