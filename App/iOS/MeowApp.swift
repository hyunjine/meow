import SwiftUI

@main
struct MeowApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup { RootView(app: app) }
            .onChange(of: scenePhase) { old, new in
                if new == .active, old != .active { app.syncQuietly() }
            }
    }
}

enum RootTab: Hashable {
    case screen(Screen)
    case settings
}

struct RootView: View {
    let app: AppModel
    @State private var showsSettings = false

    var body: some View {
        // 같은 탭을 다시 눌러도 set 이 불려 새로고침된다.
        TabView(selection: Binding(get: { showsSettings ? .settings : .screen(app.screen) }, set: { select($0) })) {
            ForEach(Screen.allCases) { screen in
                Tab(value: RootTab.screen(screen)) {
                    NavigationStack { page(screen).navigationTitle(screen.title).titleCapsule(screen.title) }
                } label: {
                    Label { Text(screen.label) } icon: { screen.icon }
                }
            }
            Tab("설정", systemImage: "gearshape", value: RootTab.settings) {
                NavigationStack { TokenForm(app: app).navigationTitle("설정").titleCapsule("설정") }
            }
        }
    }

    @ViewBuilder private func page(_ screen: Screen) -> some View {
        switch screen {
        case .github: GitHubScreen(app: app) { showsSettings = true }
        case .weeklyReport, .attendance, .cafeteria: ComingSoon(screen: screen)
        }
    }

    private func select(_ tab: RootTab) {
        showsSettings = tab == .settings
        if case .screen(let screen) = tab { app.open(screen) }
    }
}
