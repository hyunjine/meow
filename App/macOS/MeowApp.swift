import AppKit
import MeowCore
import SwiftUI

@main
struct MeowApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var app = AppModel()

    var body: some Scene {
        Window("Meow", id: "main") {
            RootView(app: app)
                .frame(minWidth: 900, minHeight: 600)
                .preferredColorScheme(.light)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in app.syncQuietly() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in app.weekly.store() }
        }
        // 덧창이 도구 막대까지 덮어야 해서 도구 막대를 직접 그린다.
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)

        Settings { SettingsWindow(app: app).preferredColorScheme(.light) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
