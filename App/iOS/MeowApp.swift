import SwiftUI

@main
struct MeowApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup { RootView(app: app) }
            .onChange(of: scenePhase) { old, new in
                if new == .active, old != .active { app.syncQuietly() }
                if new == .background { app.weekly.store() }
            }
    }
}

enum RootTab: Hashable {
    case screen(Screen)
    case settings
}

struct RootView: View {
    let app: AppModel
    #if DEBUG
    @State private var showsSettings = ProcessInfo.processInfo.environment["MEOW_START_SCREEN"] == "settings"
    #else
    @State private var showsSettings = false
    #endif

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
                NavigationStack {
                    // 토큰이 바뀌면 GitHub 탭으로 돌아간다.
                    SettingsScreen(app: app) {
                        app.screen = .github
                        showsSettings = false
                    }
                    .navigationTitle("설정").titleCapsule("설정")
                }
            }
        }
        .fullScreenCover(isPresented: Binding(get: { app.lightbox != nil }, set: { if !$0 { app.lightbox = nil } })) {
            if let target = app.lightbox {
                LightboxView(target: target) { app.lightbox = $0 } close: { app.lightbox = nil }.presentationBackground(.clear)
            }
        }
        .transaction(value: app.lightbox == nil) { $0.disablesAnimations = true }
        .environment(\.cafeteriaPhotos, app.cafeteriaPhotos)
    }

    @ViewBuilder private func page(_ screen: Screen) -> some View {
        switch screen {
        case .github: GitHubScreen(app: app) { showsSettings = true }
        case .attendance: ScheduleScreen(app: app)
        case .weeklyReport: WeeklyScreen(app: app)
        case .cafeteria: CafeteriaScreen(app: app)
        }
    }

    private func select(_ tab: RootTab) {
        showsSettings = tab == .settings
        if case .screen(let screen) = tab { app.open(screen) }
    }
}
