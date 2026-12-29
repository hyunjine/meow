import SwiftUI

/// P-05 되돌리기 힘든 동작 전에 한 번 묻는 확인창.
struct Confirmation {
    let title: String
    let message: String
    let action: String
    /// 지우거나 끊는 동작이면 빨간 버튼.
    var isDestructive = true
    let perform: () -> Void
}

extension View {
    func confirm(_ confirmation: Binding<Confirmation?>) -> some View { modifier(ConfirmModifier(confirmation: confirmation)) }
}

private struct ConfirmModifier: ViewModifier {
    @Binding var confirmation: Confirmation?

    private var isPresented: Binding<Bool> {
        Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } })
    }

    #if os(macOS)
    func body(content: Content) -> some View {
        content.alert(confirmation?.title ?? "", isPresented: isPresented, presenting: confirmation) { confirmation in
            Button(confirmation.action, role: confirmation.isDestructive ? .destructive : nil, action: confirmation.perform)
            Button("취소", role: .cancel) {}
        } message: { Text($0.message) }
    }
    #else
    // 시스템 알림창은 바깥을 눌러 닫을 수 없어 직접 띄운다.
    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: isPresented) {
            if let confirmation { ConfirmDialog(confirmation: confirmation) { self.confirmation = nil } }
        }
        .transaction(value: confirmation == nil) { $0.disablesAnimations = true }
    }
    #endif
}

#if os(iOS)
private struct ConfirmDialog: View {
    let confirmation: Confirmation
    let close: () -> Void
    @State private var isShown = false

    var body: some View {
        ZStack {
            Color.black.opacity(isShown ? 0.3 : 0).ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(confirmation.title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(confirmation.message).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    button("취소", Color(.systemGray5), .primary, close)
                    button(confirmation.action, confirmation.isDestructive ? .red.opacity(0.14) : .blue, confirmation.isDestructive ? .red : .white) {
                        close()
                        confirmation.perform()
                    }
                }
                .padding(.top, 12)
            }
            .padding(20)
            .frame(maxWidth: 320)
            .background(.white, in: .rect(cornerRadius: 32))
            .padding(24)
            .scaleEffect(isShown ? 1 : 0.94)
            .opacity(isShown ? 1 : 0)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, close)
        }
        .presentationBackground(.clear)
        .onAppear { withAnimation(.snappy(duration: 0.2)) { isShown = true } }
    }

    private func button(_ label: String, _ fill: Color, _ text: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.body.weight(.semibold)).foregroundStyle(text)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(fill, in: .capsule)
        }
        .buttonStyle(.tap(in: .capsule))
    }
}
#endif
