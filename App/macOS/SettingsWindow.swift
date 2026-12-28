import MeowCore
import SwiftUI

/// P-01 설정 창.
struct SettingsWindow: View {
    let app: AppModel
    @State private var editor: SettingsEditor
    @State private var confirmation: Confirmation?

    init(app: AppModel) {
        self.app = app
        _editor = State(initialValue: SettingsEditor(app: app))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            gitHub
            microsoft
            supabase
        }
        .font(.system(size: 13))
        .padding(20)
        .frame(width: 600)
        .fixedSize(horizontal: false, vertical: true)
        .background(.white)
        .navigationTitle("설정")
        .confirm($confirmation)
    }

    private var gitHub: some View {
        section("GitHub") {
            row {
                StatusLine(text: editor.gitHubStatus, isOn: editor.hasToken)
                if editor.hasToken { Button("연결 해제") { confirmation = editor.disconnectGitHub } }
            }
            Divider()
            row("토큰") {
                SecureField("토큰", text: $editor.token, prompt: Text(editor.tokenPlaceholder)).onSubmit(editor.saveToken)
                BusyButton(title: editor.isChecking ? "확인하는 중" : "확인 후 저장", isBusy: editor.isChecking, action: editor.saveToken)
                    .disabled(!editor.canSaveToken)
            }
            Divider()
            row("조직") {
                TextField("조직", text: $editor.org, prompt: Text(AppSettings.defaultOrg)).onSubmit(editor.saveOrg)
                Button("저장", action: editor.saveOrg).disabled(!editor.canSaveOrg)
            }
        } footer: {
            if let error = editor.tokenError { Text(error).foregroundStyle(.red) }
            Text("Personal Access Token 을 붙여 넣어 주세요. 저장 전에 토큰으로 내 GitHub 계정을 확인해요.\n\(SettingsEditor.classicScopes)\n\(editor.fineGrainedScopes)")
            Link("GitHub 에서 토큰 만들기 ↗", destination: SettingsEditor.newTokenURL).foregroundStyle(.blue).pointerStyle(.link)
        }
    }

    private var microsoft: some View {
        let state = app.microsoft.state
        return section("Microsoft 계정") {
            row {
                switch state {
                case .connected(let email):
                    StatusLine(text: "연결됨 · \(email)", isOn: true)
                    Button("로그아웃") { confirmation = app.signOutConfirmation }
                case .failed(let message):
                    StatusLine(text: message, isOn: false, isError: true)
                    Button("다시 시도", action: app.signIn).buttonStyle(.link).pointerStyle(.link)
                case .notConnected, .connecting:
                    StatusLine(text: "연결 안 됨", isOn: false)
                    BusyButton(title: "Microsoft 계정 연결", isBusy: state == .connecting, action: app.signIn).disabled(state == .connecting)
                }
            }
        } footer: {
            Text(state == .connecting ? "연결하는 중이에요 · 브라우저가 열리면 로그인을 마쳐 주세요" : SettingsEditor.microsoftGuide)
        }
    }

    private var supabase: some View {
        section("실시간 알림 (Supabase)") {
            row {
                StatusLine(text: editor.supabaseStatus, isOn: editor.supabase != nil)
                if editor.supabase != nil { Button("지우기") { confirmation = editor.clearSupabase } }
            }
            Divider()
            row("주소") {
                TextField("주소", text: $editor.supabaseURL, prompt: Text("https://xxxx.supabase.co")).onSubmit(editor.saveSupabase)
            }
            Divider()
            row("anon key") {
                SecureField("anon key", text: $editor.supabaseKey, prompt: Text(editor.keyPlaceholder)).onSubmit(editor.saveSupabase)
                BusyButton(title: "저장", isBusy: false, action: editor.saveSupabase).disabled(!editor.canSaveSupabase)
            }
        } footer: {
            if let error = editor.supabaseError { Text(error).foregroundStyle(.red) }
            Text("주소와 키를 넣으면 리뷰 요청 · 댓글이 바로 반영돼요. 비워 두면 동기화할 때만 바뀌어요.")
        }
    }

    private func section(_ title: String, @ViewBuilder rows: () -> some View, @ViewBuilder footer: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: rows)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle(radius: 6))
                .padding(.horizontal, 12)
                .background(Color.black.opacity(0.035), in: .rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 6, content: footer).font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ label: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            if let label { Text(label).fontWeight(.medium).frame(width: 75, alignment: .leading).accessibilityHidden(true) }
            content()
        }
        .frame(height: 42)
    }
}

private struct StatusLine: View {
    let text: String
    let isOn: Bool
    var isError = false

    var body: some View {
        Circle().fill(isOn ? .green : .gray).frame(width: 8, height: 8).accessibilityHidden(true)
        Text(text).foregroundStyle(isError ? .red : .primary).lineLimit(2).textSelection(.enabled)
        Spacer()
    }
}

/// 진행 중이면 흰 스피너를 단 파란 버튼.
private struct BusyButton: View {
    let title: String
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isBusy { ProgressView().controlSize(.small).tint(.white) }
                Text(title)
            }
        }
        .buttonStyle(.borderedProminent)
    }
}
