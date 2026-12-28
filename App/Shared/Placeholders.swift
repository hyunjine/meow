import SwiftUI

// 아직 옮기지 않은 화면의 임시 모습.

struct ComingSoon: View {
    let screen: Screen
    var body: some View {
        ContentUnavailableView { Label { Text("아직 옮기는 중이에요") } icon: { screen.icon } }
    }
}

struct TokenForm: View {
    let app: AppModel
    @State private var token = ""
    @State private var error: String?

    var body: some View {
        Form {
            Section("GitHub") {
                LabeledContent("상태", value: app.settings.githubToken == nil ? "연결 안 됨" : "연결됨")
                SecureField("토큰", text: $token)
                Button("저장") {
                    do {
                        try app.saveToken(token)
                        token = ""
                        error = nil
                    } catch { self.error = error.localizedDescription }
                }
                .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
    }
}
