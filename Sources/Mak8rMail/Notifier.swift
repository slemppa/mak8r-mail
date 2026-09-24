import AppKit
import MailCore
import UserNotifications

/// Posts new-mail notifications and routes clicks back to the app.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    var onOpenThread: ((String) -> Void)?

    override init() {
        super.init()
        center.delegate = self
    }

    func requestPermission() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func post(_ events: [NewMailEvent]) {
        for event in events {
            let content = UNMutableNotificationContent()
            content.sound = .default
            content.threadIdentifier = "new-mail"
            let id: String
            switch event {
            case .single(let thread):
                content.title = thread.sender
                content.subtitle = thread.subject
                content.body = thread.snippet
                content.userInfo = ["threadID": thread.id]
                id = "thread-\(thread.id)"
            case .summary(let count):
                content.title = "Mak8r Mail"
                content.body = "\(count) uutta viestiä"
                id = "summary-\(UUID().uuidString)"
            }
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let threadID = response.notification.request.content.userInfo["threadID"] as? String
        await MainActor.run {
            NSApp.activate()
            if let threadID { self.onOpenThread?(threadID) } else { self.onOpenThread?("") }
        }
    }
}
