/// Gmail-style single-key shortcuts (spec §3.4).
public enum MailCommand: String, Sendable, Equatable, Codable, CaseIterable {
    case next, previous, open, back
    case archive, star, trash, markUnread
    case reply, replyAll, forward, compose, search
    case undo
}

public enum ShortcutMap {
    public static func command(for characters: String, command: Bool, control: Bool, option: Bool) -> MailCommand? {
        if command {
            return (!control && !option && characters == "z") ? .undo : nil
        }
        guard !control, !option else { return nil }
        switch characters {
        case "j": return .next
        case "k": return .previous
        case "o", "\r": return .open
        case "u", "\u{1b}": return .back
        case "e": return .archive
        case "s": return .star
        case "#": return .trash
        case "U": return .markUnread
        case "r": return .reply
        case "a": return .replyAll
        case "f": return .forward
        case "c": return .compose
        case "/": return .search
        default: return nil
        }
    }
}

extension ShortcutMap {
    public static let defaults: [String: MailCommand] = [
        "j": .next, "k": .previous, "o": .open, "u": .back,
        "e": .archive, "s": .star, "#": .trash, "U": .markUnread,
        "r": .reply, "a": .replyAll, "f": .forward, "c": .compose, "/": .search,
    ]
}
