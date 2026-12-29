import AppKit
import MeowCore
import OSLog
import UserNotifications

/// X-01 맥 알림. 누르면 GitHub 주소를 기본 브라우저로 연다.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private nonisolated static let urlKey = "url"
    private static let log = Logger(subsystem: "com.aivn.meow", category: "notifications")

    /// 앱이 뜨기 전에 불러야 꺼져 있을 때 누른 알림도 받는다.
    func start() { UNUserNotificationCenter.current().delegate = self }

    func post(_ notices: [Notice]) {
        let messages = NoticeMessage.messages(for: notices)
        Task {
            let center = UNUserNotificationCenter.current()
            // 처음 한 번만 허용을 묻는다. 거절해도 앱 안의 목록은 그대로 동작한다.
            do {
                guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }
            } catch {
                Self.log.error("알림 허용을 받지 못함: \(error, privacy: .public)")
                return
            }
            for message in messages {
                let content = UNMutableNotificationContent()
                (content.title, content.body, content.sound) = (message.title, message.body, .default)
                if let url = message.url { content.userInfo = [Self.urlKey: url] }
                try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
            }
        }
    }

    /// 앱을 보고 있을 때도 배너를 띄운다.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let url = (response.notification.request.content.userInfo[Self.urlKey] as? String).flatMap(URL.init)
        if let url, response.actionIdentifier == UNNotificationDefaultActionIdentifier { Task { @MainActor in NSWorkspace.shared.open(url) } }
        completionHandler()
    }
}
