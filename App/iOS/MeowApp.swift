import SwiftUI

@main
struct MeowApp: App {
    @State private var app = AppModel()
    @State private var tab: RootTab?
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            // 같은 탭을 다시 눌러도 set 이 불려 새로고침된다.
            TabView(selection: Binding(get: { tab ?? .screen(app.screen) }, set: { select($0) })) {
                ForEach(Screen.allCases) { screen in
                    Tab(value: RootTab.screen(screen)) {
                        page(screen.title) { ScreenContent(app: app, screen: screen) }
                    } label: {
                        Label { Text(screen.label) } icon: { screen.icon }
                    }
                }
                Tab("설정", systemImage: "gearshape", value: RootTab.settings) {
                    page("설정") { TokenForm(app: app) }
                }
            }
        }
        .onChange(of: scenePhase) { old, new in
            if new == .active, old != .active { app.syncQuietly() }
        }
    }

    private func select(_ tab: RootTab) {
        self.tab = tab
        if case .screen(let screen) = tab { app.open(screen) }
    }

    private func page(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        NavigationStack {
            content().navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        }
    }
}

private enum RootTab: Hashable {
    case screen(Screen)
    case settings
}
