import Foundation

/// Unsent drafts kept locally so nothing typed is lost.
public struct DraftStore: Sendable {
    public let directory: URL
    /// Copies of attached files the app made itself (iOS), one subdirectory per draft.
    public let outgoingDirectory: URL

    /// - Parameter outgoingDirectory: defaults to `outgoing` next to `directory`.
    public init(directory: URL, outgoingDirectory: URL? = nil) {
        self.directory = directory
        self.outgoingDirectory = outgoingDirectory
            ?? directory.deletingLastPathComponent().appendingPathComponent("outgoing", isDirectory: true)
    }

    public static var defaultDirectory: URL { AppPaths.supportDirectory.appendingPathComponent("drafts", isDirectory: true) }

    /// Where the app copies files attached to the draft; removed with the draft.
    public func attachmentDirectory(for id: UUID) -> URL {
        outgoingDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    public func save(_ draft: Draft) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(draft).write(to: url(for: draft.id), options: .atomic)
    }

    /// Removes the draft and the attachment copies made for it. Call only once nothing will
    /// send it any more: after Gmail accepted it, or when it is discarded.
    public func delete(id: UUID) {
        try? FileManager.default.removeItem(at: url(for: id))
        try? FileManager.default.removeItem(at: attachmentDirectory(for: id))
    }

    public func all() -> [Draft] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Draft.self, from: Data(contentsOf: $0)) }
            .map(relocated)
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// iOS moves the app container on update or reinstall, so a saved absolute path to a copy in
    /// `outgoing/<draft id>/` can go stale; it is re-rooted in the current outgoing directory.
    /// Files picked from elsewhere (macOS) are left as they are.
    func relocated(_ draft: Draft) -> Draft {
        var draft = draft
        draft.attachments = draft.attachments.map { item in
            guard case .file(let url) = item, !FileManager.default.fileExists(atPath: url.path) else { return item }
            let parts = url.pathComponents
            guard let index = parts.lastIndex(of: draft.id.uuidString), index > 0, parts[index - 1] == "outgoing" else { return item }
            let moved = parts[(index + 1)...].reduce(attachmentDirectory(for: draft.id)) { $0.appendingPathComponent($1) }
            return FileManager.default.fileExists(atPath: moved.path) ? .file(moved) : item
        }
        return draft
    }

    private func url(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }
}
