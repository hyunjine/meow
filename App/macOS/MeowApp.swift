import AppKit
import MeowCore
import SwiftUI

@main
struct MeowApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        Window("Meow", id: "main") {
            NavigationSplitView {
                Sidebar(app: app).navigationSplitViewColumnWidth(220)
            } detail: {
                ScreenContent(app: app, screen: app.screen)
                    .navigationTitle(app.screen.title)
                    .toolbar {
                        if app.screen == .github, let dashboard = app.dashboard {
                            Button("동기화", systemImage: "arrow.clockwise") { dashboard.refresh() }
                        }
                    }
            }
            .frame(minWidth: 900, minHeight: 600)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in app.syncQuietly() }
        }
        .defaultSize(width: 1440, height: 900)

        Settings { TokenForm(app: app).frame(width: 480) }
    }
}

/// N-01 사이드바. 이동만 맡는다 (개수 · 상태를 넣지 않는다).
private struct Sidebar: View {
    let app: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(.appLogo).resizable().frame(width: 28, height: 28)
                Text("Meow").fontWeight(.semibold)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 14)

            // List 는 선택된 줄을 다시 눌러도 알려 주지 않아 버튼으로 둔다.
            ForEach(Screen.allCases) { screen in
                let selected = app.screen == screen
                Button { app.open(screen) } label: {
                    HStack(spacing: 6) {
                        screen.icon.foregroundStyle(.tint).frame(width: 20)
                        Text(screen.label).fontWeight(selected ? .semibold : .regular)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 30)
                    .background(selected ? Color.primary.opacity(0.1) : .clear, in: .rect(cornerRadius: 8))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }

            Spacer()

            HStack(spacing: 8) {
                if let viewer = app.dashboard?.snapshot?.viewer {
                    Text(viewer.initials)
                        .font(.caption2.bold())
                        .foregroundStyle(.tint)
                        .frame(width: 26, height: 26)
                        .background(.tint.opacity(0.2), in: .circle)
                    Text(viewer.login).fontWeight(.medium).lineLimit(1)
                }
                Spacer()
                SettingsLink { Image(systemName: "gearshape") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("설정")
                    .accessibilityLabel("설정")
            }
            .padding(.horizontal, 6)
        }
        .padding(10)
    }
}
