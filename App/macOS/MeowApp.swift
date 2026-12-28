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
    private var statusItem: NSStatusItem?

    func applicationWillFinishLaunching(_ notification: Notification) { Notifier.shared.start() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // N-04 아이콘만 보여 준다. 메뉴 · 클릭 동작은 없다.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(resource: .menuBarIcon)
        icon.size = NSSize(width: 22, height: 22)
        item.button?.image = icon
        item.button?.toolTip = "Meow · PR Review"
        item.button?.setAccessibilityLabel("Meow")
        statusItem = item
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
