import MailCore
import QuickLook
import UIKit

/// Opens an attachment in Quick Look; its share button saves it to Files or sends it on.
@MainActor
enum AttachmentActions {
    static func perform(_ action: ThreadHTML.AttachmentAction, thread: MailThread, app: AppModel) async {
        guard let api = app.api,
              let message = thread.messages.first(where: { $0.id == action.messageID }),
              let attachment = message.attachments.first(where: { $0.partID == action.partID }) else { return }
        do {
            let data: Data
            if let inline = attachment.inlineData {
                data = inline
            } else if let id = attachment.attachmentID {
                data = try await api.attachmentData(messageID: attachment.messageID, attachmentID: id)
            } else {
                return
            }
            let dir = AppPaths.cacheDirectory.appendingPathComponent("attachments/\(attachment.messageID)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(safeFilename(attachment.filename))
            try data.write(to: url, options: .atomic)
            QuickLookPresenter.shared.show(url)
        } catch {
            app.store?.toast = "Liitteen lataus epäonnistui"
        }
    }

    static func safeFilename(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return cleaned.isEmpty ? "liite" : cleaned
    }
}

@MainActor
final class QuickLookPresenter: NSObject, QLPreviewControllerDataSource {
    static let shared = QuickLookPresenter()
    private var url: URL?

    func show(_ url: URL) {
        self.url = url
        let controller = QLPreviewController()
        controller.dataSource = self
        topViewController()?.present(controller, animated: true)
    }

    nonisolated func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    nonisolated func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        MainActor.assumeIsolated { (url ?? URL(fileURLWithPath: "/")) as NSURL }
    }

    private func topViewController() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
