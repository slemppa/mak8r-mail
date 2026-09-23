import Foundation

public struct MailView: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var query: String

    public init(id: UUID = UUID(), name: String, query: String) {
        self.id = id
        self.name = name
        self.query = query
    }
}

public enum AppPaths {
    public static var supportDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Mak8rMail", isDirectory: true)
    }

    public static var cacheDirectory: URL {
        URL.cachesDirectory.appendingPathComponent("Mak8rMail", isDirectory: true)
    }
}

public struct ViewsConfigStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static var defaultURL: URL { AppPaths.supportDirectory.appendingPathComponent("views.json") }

    public static var defaults: [MailView] {
        [
            MailView(name: "Inbox", query: "in:inbox"),
            MailView(name: "Tärkeät", query: "in:inbox is:important -category:promotions -category:social"),
            MailView(name: "Uutiskirjeet", query: "category:promotions OR category:updates"),
            MailView(name: "Tähdellä", query: "is:starred"),
            MailView(name: "Lähetetyt", query: "in:sent"),
            MailView(name: "Kaikki", query: "in:anywhere -in:trash -in:spam"),
        ]
    }

    public func load() -> [MailView] {
        let fm = FileManager.default
        if let data = try? Data(contentsOf: fileURL) {
            if let views = try? JSONDecoder().decode([MailView].self, from: data) {
                return views
            }
            let backup = fileURL.appendingPathExtension("broken")
            try? fm.removeItem(at: backup)
            try? fm.moveItem(at: fileURL, to: backup)
        }
        let views = Self.defaults
        try? save(views)
        return views
    }

    public func save(_ views: [MailView]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(views).write(to: fileURL, options: .atomic)
    }
}
