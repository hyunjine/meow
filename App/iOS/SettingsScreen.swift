import MeowCore
import SwiftUI

/// P-01 설정 탭.
struct SettingsScreen: View {
    let app: AppModel
    @State private var editor: SettingsEditor
    @State private var confirmation: Confirmation?

    init(app: AppModel, showGitHub: @escaping () -> Void) {
        self.app = app
        let editor = SettingsEditor(app: app)
        editor.onGitHubChange = showGitHub
        _editor = State(initialValue: editor)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                gitHub
                microsoft
                supabase
                note("토큰 · 키는 이 아이폰의 키체인에만 저장돼요 (백업 · 다른 기기로 옮겨지지 않음).").padding(.horizontal, 4)
            }
            .padding(Metric.pageMargin)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(.systemGroupedBackground))
        .confirm($confirmation)
    }

    private var gitHub: some View {
        section("GitHub", icon: Image(.gitHubMark)) {
            StatusLine(text: editor.gitHubStatus, isOn: editor.hasToken)
            note("Personal Access Token 을 붙여 넣어 주세요.\n저장 전에 토큰으로 내 GitHub 계정을 확인해요.")
            note(SettingsEditor.classicScopes)
            note(editor.fineGrainedScopes)
            Link("GitHub 에서 토큰 만들기 ↗", destination: SettingsEditor.newTokenURL).font(.footnote.weight(.semibold)).touchTarget()
            SecureField(editor.tokenPlaceholder, text: $editor.token).onSubmit(editor.saveToken).inputBox()
            if let error = editor.tokenError { ErrorText(error) }
            HStack(spacing: 8) {
                WideButton(title: editor.isChecking ? "확인하는 중" : "확인 후 저장", isPrimary: true, isBusy: editor.isChecking, action: editor.saveToken)
                    .disabled(!editor.canSaveToken)
                if editor.hasToken { WideButton(title: "연결 해제") { confirmation = editor.disconnectGitHub } }
            }
        }
    }

    private var microsoft: some View {
        let state = app.microsoft.state
        return section("Microsoft 계정", icon: Image(systemName: "link")) {
            switch state {
            case .connected(let email): StatusLine(text: "연결됨 · \(email)", isOn: true)
            case .failed(let message): StatusLine(text: message, isOn: false, isError: true)
            case .connecting: StatusLine(text: "연결하는 중이에요 · 열린 로그인 창에서 마쳐 주세요", isOn: false)
            case .notConnected: StatusLine(text: "연결 안 됨", isOn: false)
            }
            note(SettingsEditor.microsoftGuide)
            switch state {
            case .connected: WideButton(title: "로그아웃") { confirmation = app.signOutConfirmation }
            case .failed: WideButton(title: "다시 시도", isPrimary: true, action: app.signIn)
            case .connecting, .notConnected:
                WideButton(title: "Microsoft 계정 연결", isPrimary: true, isBusy: state == .connecting, action: app.signIn).disabled(state == .connecting)
            }
        }
    }

    private var supabase: some View {
        section("실시간 알림 (Supabase)", icon: Image(systemName: "bolt.fill")) {
            StatusLine(text: editor.supabaseStatus, isOn: editor.supabase != nil)
            note("맥의 ~/.config/meow/supabase_url · supabase_anon 과 같은 값을 넣으면 리뷰 요청 · 댓글이 바로 반영돼요. 비워 두면 새로고침할 때만 바뀌어요.")
            TextField("https://xxxx.supabase.co", text: $editor.supabaseURL).keyboardType(.URL).textContentType(.URL).inputBox()
                .accessibilityLabel("Supabase 주소")
            SecureField(editor.keyPlaceholder, text: $editor.supabaseKey).onSubmit(editor.saveSupabase).inputBox()
            if let error = editor.supabaseError { ErrorText(error) }
            HStack(spacing: 8) {
                WideButton(title: "저장", isPrimary: true, action: editor.saveSupabase).disabled(!editor.canSaveSupabase)
                if editor.supabase != nil { WideButton(title: "지우기") { confirmation = editor.clearSupabase } }
            }
        }
    }

    private func section(_ title: String, icon: Image, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                icon.accessibilityHidden(true)
                Text(title).accessibilityAddTraits(.isHeader)
            }
            .font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 10, content: content).card()
        }
    }

    private func note(_ text: String) -> some View { Text(text).font(.footnote).foregroundStyle(.secondary) }
}

private struct StatusLine: View {
    let text: String
    let isOn: Bool
    var isError = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle().fill(isOn ? .green : .gray).frame(width: 8, height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(isError ? .red : .primary).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ErrorText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.footnote).foregroundStyle(.red).textSelection(.enabled) }
}

/// 카드 폭을 채우는 캡슐 버튼.
struct WideButton: View {
    let title: String
    var isPrimary = false
    var isBusy = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        // 진행 중에는 누를 수 없어도 파란 바탕을 유지한다.
        let isFilled = isPrimary && (isEnabled || isBusy)
        Button(action: action) {
            HStack(spacing: 6) {
                if isBusy { ProgressView().tint(.white) }
                Text(title)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(isFilled ? .white : isEnabled ? .primary : .secondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isFilled ? Color.blue : Color(.systemGray6), in: .capsule)
        }
        .buttonStyle(.tap(in: .capsule, cover: isFilled ? Cover.filled : Cover.row))
        .accessibilityLabel(isBusy ? "\(title), 진행 중" : title)
    }
}

private extension View {
    /// 자동 수정 · 대문자화를 끈 회색 입력칸.
    func inputBox() -> some View {
        textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(Color(.systemGray6), in: .rect(cornerRadius: 14))
    }
}
