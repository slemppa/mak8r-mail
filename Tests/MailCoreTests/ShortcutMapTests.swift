import Testing
@testable import MailCore

@Suite struct ShortcutMapTests {
    @Test(arguments: [
        ("j", MailCommand.next), ("k", .previous), ("o", .open), ("\r", .open), ("u", .back), ("\u{1b}", .back),
        ("e", .archive), ("s", .star), ("#", .trash), ("U", .markUnread), ("r", .reply), ("a", .replyAll),
        ("f", .forward), ("c", .compose), ("/", .search), ("x", .toggleCheck), ("I", .markRead),
    ])
    func mapsPlainKeys(key: String, command: MailCommand) {
        #expect(ShortcutMap.command(for: key, command: false, control: false, option: false) == command)
    }

    @Test func modifiersDisableSingleKeyShortcuts() {
        #expect(ShortcutMap.command(for: "e", command: true, control: false, option: false) == nil)
        #expect(ShortcutMap.command(for: "e", command: false, control: true, option: false) == nil)
        #expect(ShortcutMap.command(for: "e", command: false, control: false, option: true) == nil)
    }

    @Test func optionDigitSwitchesView() {
        #expect(ShortcutMap.command(for: "1", command: false, control: false, option: true) == .view(1))
        #expect(ShortcutMap.command(for: "9", command: false, control: false, option: true) == .view(9))
        #expect(ShortcutMap.command(for: "0", command: false, control: false, option: true) == nil)
        #expect(ShortcutMap.command(for: "e", command: false, control: false, option: true) == nil)
    }

    @Test func commandAChecksAll() {
        #expect(ShortcutMap.command(for: "a", command: true, control: false, option: false) == .checkAll)
    }

    @Test func commandZIsUndo() {
        #expect(ShortcutMap.command(for: "z", command: true, control: false, option: false) == .undo)
    }

    @Test func unknownKeyIsIgnored() {
        #expect(ShortcutMap.command(for: "q", command: false, control: false, option: false) == nil)
        #expect(ShortcutMap.command(for: "E", command: false, control: false, option: false) == nil)
    }
}
