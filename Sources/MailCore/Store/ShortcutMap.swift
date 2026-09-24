/// Gmail-style single-key shortcuts (spec §3.4).
public enum MailCommand: Sendable, Equatable {
    case next, previous, open, back
    case archive, star, trash, markUnread
    case reply, replyAll, forward, compose, search
    case undo
    case toggleCheck, checkAll, markRead
    /// ⌥1…9: the n-th view in the sidebar.
    case view(Int)
}

public enum ShortcutMap {
    public static func command(for characters: String, command: Bool, control: Bool, option: Bool) -> MailCommand? {
        if command {
            guard !control, !option else { return nil }
            switch characters {
            case "z": return .undo
            case "a": return .checkAll
            default: return nil
            }
        }
        if option, !control {
            // Pass the unmodified character: on a Finnish layout ⌥2 types "@".
            guard let n = Int(characters), (1...9).contains(n) else { return nil }
            return .view(n)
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
        case "x": return .toggleCheck
        case "I": return .markRead
        default: return nil
        }
    }
}
