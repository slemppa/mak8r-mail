import AppKit
import MailCore
import Quartz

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
            switch action.kind {
            case .preview:
                let dir = AppPaths.cacheDirectory.appendingPathComponent("attachments/\(attachment.messageID)", isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let url = dir.appendingPathComponent(safeFilename(attachment.filename))
                try data.write(to: url, options: .atomic)
                QuickLook.shared.show(url)
            case .save:
                let panel = NSSavePanel()
                panel.nameFieldStringValue = safeFilename(attachment.filename)
                panel.directoryURL = URL.downloadsDirectory
                if panel.runModal() == .OK, let url = panel.url {
                    try data.write(to: url, options: .atomic)
                }
            }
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
final class QuickLook: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLook()
    private var url: URL?

    func show(_ url: URL) {
        self.url = url
        guard let panel = QLPreviewPanel.shared() else {
            NSWorkspace.shared.open(url)
            return
        }
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { 1 }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { url as NSURL? }
    }
}
