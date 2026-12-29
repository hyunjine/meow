import SwiftUI

/// Outlook 의 일정 화면 열기. 앱이 없으면 웹 캘린더.
enum OutlookCalendar {
    enum Result { case opened, needsPermission }
    private static let web = URL(string: "https://outlook.office.com/calendar/view/week")!

    #if os(macOS)
    static func open() async -> Result {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.Outlook"),
              let outlook = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init()) else {
            NSWorkspace.shared.open(web)
            return .opened
        }
        // 처음이면 시스템이 허용 창을 띄우고 목록에 Meow 를 넣어 준다.
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else { return .needsPermission }
        // 다른 앱에 글쇠가 가지 않게 Outlook 이 앞에 온 뒤에만 누른다. ⌘2 = 일정 (구 · 새 Outlook 공통).
        for _ in 0..<20 where !outlook.isActive { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .milliseconds(400))
        guard outlook.isActive else { return .opened }
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 19, keyDown: isDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
        return .opened
    }
    #else
    static func open() async -> Result {
        if await !UIApplication.shared.open(URL(string: "ms-outlook://events")!) { await UIApplication.shared.open(web) }
        return .opened
    }
    #endif
}
